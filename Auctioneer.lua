-- BagPlanner: Auctioneer
-- Lists the items marked for the auction house: looks up what others ask, works out a price, and posts
-- them. AuctionList.lua draws it (the Auctions tab) and owns the button; this file draws nothing but the
-- small "n to list" button below the auction house window.
--
-- THE GAME'S LIMIT: posting (C_AuctionHouse.PostItem / PostCommodity and their Confirm versions) only works
-- in the player's own click or key press, one auction per press. So every post starts in Auctioneer:ListNext,
-- called from the button's click or mouse wheel, never from a timer or an event. Searching has no such limit
-- (100 per minute), so one click looks up every price.
--
-- Listings ("groups"): all marked stacks of one commodity together (they share one price and one auction),
-- or one item that isn't a commodity (gear).
--
-- The price of ONE, first match wins (Auctioneer.Price and Evaluate):
--   1. typed by the player (kept until logout / reload)
--   2. your own listing is the cheapest: the same price, you never undercut yourself
--   3. the cheapest listing of someone else minus the undercut (settings); gear only compares with the
--      same item level and suffix; auctions without a buyout don't count
--   4. nobody lists it: Auctionator's last known price, no undercut
--   5. unknown: the player is asked
-- A search that got no answer is "failed", NEVER "nobody lists it": that would list at an old price.
--
-- An item whose price doesn't reach the Auto-plan limits, or earns less than a vendor (gear: or
-- disenchanting), is skipped and stays marked (Plan.AuctionVerdict), unless the player typed the price or
-- chose "List anyway".
--
-- SAFETY, never relax: ListNext checks again right before posting that the same item (GUID) is in that slot,
-- still marked, not locked, accepted by the auction house (IsSellItemValid), that the cursor is empty, the
-- price is fresh and the deposit can be paid. One post at a time. The game's "are you sure" is only answered
-- by another click, never by the wheel.
-- A mark is removed once the game says the auction was created, or when its item left the bags while the
-- auction house was open (listed by hand). Errors and timeouts keep it.
-- Events are only listened to while the auction house is open.

local _, ns = ...
local AuctionMarks = ns.AuctionMarks
local window = ns.ListWindow
local Compat = ns.Compat

local Auctioneer = {}
ns.Auctioneer = Auctioneer

local FRESH_SECONDS = 300  -- a looked-up price older than this is looked up again
local SEARCH_TIMEOUT = 6   -- seconds without an answer to a search
local SEARCH_TRIES = 2
local MAX_PAGES = 10       -- "more results" asked for, per gear search
local MAX_ROWS = 500
local POST_TIMEOUT = 10    -- seconds without an answer to a post
local SILVER = 100

local floor, ceil, max, min = math.floor, math.ceil, math.max, math.min
local GetContainerItemInfo = C_Container.GetContainerItemInfo
local CoinText = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or GetCoinTextureString
local STATUS = Enum.ItemCommodityStatus or { Unknown = 0, Item = 1, Commodity = 2 }
local SORT = Enum.AuctionHouseSortOrder or { Bid = 3, Buyout = 4 }
-- The sort orders Blizzard's own pages use. Commodities always come cheapest first.
local ITEM_SORTS = { { sortOrder = SORT.Buyout, reverseSort = false }, { sortOrder = SORT.Bid, reverseSort = false } }
local COMMODITY_SORTS = {}
local ERROR = Enum.AuctionHouseError or {}

local isOpen = false
local results = {}  -- [searchID] = { at, status = "ok" / "failed", rows = { { price, own, other, level, suffix } } }
local typed = {}    -- [priceKey] = copper for one
local forced = {}   -- [priceKey] = true: "list anyway", until the auction house closes
local refused = {}  -- [guid] = why the auction house won't take it, until it closes
local wasInBags = {} -- [guid] = true: marked items seen in the bags this visit
local search        -- { queue, done, total, current = { id, itemKey, itemID, commodity, equipment, tries, pages, sent } }
local pending       -- the post on its way: { guids, id, count, price, link, confirm (args to confirm), wheel }
local token = 0     -- bumped with pending: invalidates its timeout
local searchToken = 0
local listed, listedValue = 0, 0 -- this visit, for the chat summary
local wheelBlocked = false       -- the game refused a post from the mouse wheel: clicks only from now on
local listener, houseButton

local function Changed()
    if window then window:QueueRefresh() end
end

function Auctioneer:IsOpen() return isOpen end
function Auctioneer:IsPosting() return pending ~= nil end

---------------------------------------------------------------------------
-- The price
---------------------------------------------------------------------------

-- The setting, as { type = "fixed" / "percent", fixed = copper, percent = n }.
function Auctioneer.Undercut()
    local db = ns.db
    return {
        type = db.ahUndercutType,
        fixed = (tonumber(db.ahUndercutGold) or 0) * 10000 + (tonumber(db.ahUndercutSilver) or 0) * 100
            + (tonumber(db.ahUndercutCopper) or 0),
        percent = tonumber(db.ahUndercutPercent) or 0,
    }
end

-- Down to what the auction house takes (whole silver, unless it takes copper), never to zero.
local function Rounded(price, takesCopper)
    local unit = takesCopper and 1 or SILVER
    return max(unit, floor(price / unit) * unit)
end

-- The price for one item. other / own: the cheapest listing of someone else / of the player (nil = none).
-- Returns copper and "own" or "undercut"; nil when nobody lists it. No game calls: testable.
function Auctioneer.Price(other, own, undercut, takesCopper)
    if own and (not other or own <= other) then return own, "own" end
    if not other then return nil end
    local cut = undercut.type == "percent" and ceil(other * undercut.percent / 100) or undercut.fixed
    return min(other, Rounded(other - max(0, cut), takesCopper)), "undercut"
end

-- The cheapest listing of someone else, and of the player, among these search rows. level / suffix: only
-- rows of that variant (gear), nil = all.
function Auctioneer.Cheapest(rows, level, suffix)
    local other, own
    for _, row in ipairs(rows) do
        if level == nil or (row.level == level and row.suffix == suffix) then
            if row.own and (not own or row.price < own) then own = row.price end
            if row.other and (not other or row.price < other) then other = row.price end
        end
    end
    return other, own
end

---------------------------------------------------------------------------
-- The marked items, as listings
---------------------------------------------------------------------------

local function LocationOf(bag, slot)
    return ItemLocation:CreateFromBagAndSlot(bag, slot)
end

-- What the auction house calls this item: fills e.searchID (one search serves all its variants),
-- e.priceKey (one price), e.commodity, e.itemKey, e.level, e.suffix. False = not known yet (loading).
local function Identify(e)
    local AH = C_AuctionHouse
    local loc = LocationOf(e.bag, e.slot)
    local okStatus, status = pcall(AH.GetItemCommodityStatus, loc)
    if not okStatus or status == nil or status == STATUS.Unknown then return false end
    e.commodity = status == STATUS.Commodity
    if e.commodity then
        e.searchID = "c" .. e.itemID
        e.priceKey = e.searchID
        e.itemKey = AH.MakeItemKey(e.itemID)
        return true
    end
    local okKey, key = pcall(AH.GetItemKeyFromItem, loc)
    if not (okKey and type(key) == "table") then return false end
    local info = AH.GetItemKeyInfo(key)
    if not info then return false end -- (asked for: ITEM_KEY_ITEM_INFO_RECEIVED refreshes the tab)
    e.itemKey, e.equipment = key, info.isEquipment == true
    local species = key.battlePetSpeciesID or 0
    e.searchID = ("i%d:%d"):format(key.itemID, species)
    e.priceKey = e.searchID
    if e.equipment then
        e.level, e.suffix = key.itemLevel or 0, key.itemSuffix or 0
        e.priceKey = ("%s:%d:%d"):format(e.searchID, e.level, e.suffix)
    end
    return true
end

local function IsFresh(r) return r ~= nil and GetTime() - r.at <= FRESH_SECONDS end

-- Works out g.price, g.source ("typed" / "own" / "undercut" / "last" / "estimate") and g.state:
--   "list"     ready to be listed
--   "skip"     it earns too little (g.note short, g.why in full)
--   "ask"      no price known: the player types one
--   "search"   its price must be looked up (again)
--   "failed"   the search got no answer
--   "refused"  the auction house won't take it
--   "loading"  the game hasn't sent the item's details yet
--   "away"     not at the auction house: g.price is an estimate (Auctionator), or nil
local function Evaluate(g)
    local first = g.items[1]
    if not isOpen then
        g.state = "away"
        g.price, g.source = ns.GetAuctionPrice(first.link, first.itemID), "estimate"
        return
    end
    for _, e in ipairs(g.items) do
        if refused[e.guid] then
            g.state, g.note, g.why = "refused", "can't be auctioned", refused[e.guid]
            return
        end
    end
    if not g.priceKey then
        g.state, g.note = "loading", "loading..."
        return
    end
    local takesCopper = Compat.AuctionTakesCopper()
    local r = results[g.searchID]
    if typed[g.priceKey] then
        g.price, g.source, g.state = typed[g.priceKey], "typed", "list"
        return
    end
    if not IsFresh(r) then
        g.state, g.note = "search", "price not looked up"
        return
    end
    if r.status == "failed" then
        g.state, g.note = "failed", "no answer"
        g.why = "The auction house didn't answer. Look it up again, or right-click to set your own price."
        return
    end
    local other, own = Auctioneer.Cheapest(r.rows, g.level, g.suffix)
    g.other, g.own = other, own
    g.price, g.source = Auctioneer.Price(other, own, Auctioneer.Undercut(), takesCopper)
    if not g.price then
        local last = ns.GetAuctionPrice(first.link, first.itemID)
        if not last then
            g.state, g.note = "ask", "no price known"
            g.why = "Nobody is selling it now, and Auctionator has no earlier price. Set a price yourself."
            return
        end
        g.price, g.source = Rounded(last, takesCopper), "last"
    end
    g.state = "list"
    if forced[g.priceKey] then
        g.forced = true
        return
    end
    local info = GetContainerItemInfo(first.bag, first.slot)
    if not info then return end
    local base, baseWords = ns.Plan.AuctionBase(first.bag, first.slot, info)
    local verdict, net, pct, profit = ns.Plan.AuctionVerdict(g.price, base, g.count)
    if verdict == "ok" then return end
    g.state = "skip"
    local what = baseWords and "disenchanting it" or "a vendor"
    if verdict == "below" then
        g.note = baseWords and "disenchant pays more" or "vendor pays more"
        g.why = ("After the auction house's cut it would bring %s each; %s brings %s."):format(CoinText(net), what,
            CoinText(base))
    elseif verdict == "percent" then
        g.note = ("only %d%%"):format(pct)
        g.why = ("After the auction house's cut it would bring %s each: %d%% of what %s brings (%s). Your limit is %d%% (Auto-plan rules).")
            :format(CoinText(net), pct, what, CoinText(base), ns.db.planAHPercent)
    else
        g.note = "too little profit"
        g.why = ("It would earn %s more than %s: less than your minimum profit (Auto-plan rules)."):format(
            CoinText(max(0, profit)), what)
    end
end

local STATE_ORDER = { list = 1, ask = 2, search = 3, loading = 4, failed = 5, skip = 6, refused = 7, away = 1 }

local function GroupBefore(a, b)
    local sa, sb = STATE_ORDER[a.state] or 9, STATE_ORDER[b.state] or 9
    if sa ~= sb then return sa < sb end
    local va, vb = (a.price or 0) * a.count, (b.price or 0) * b.count
    if va ~= vb then return va > vb end
    if a.name ~= b.name then return a.name < b.name end
    return a.items[1].guid < b.items[1].guid
end

-- The marked items in the bags as listings, in the order they will be listed. Also returns the entries
-- of marked items that aren't in the bags. A group: items (list window entries), count, name, link, itemID,
-- what Identify and Evaluate found.
function Auctioneer:Groups()
    local entries, groups, elsewhere, byKey = {}, {}, {}, {}
    window.MarkEntries(AuctionMarks, entries)
    for _, e in ipairs(entries) do
        if not e.inBags then
            elsewhere[#elsewhere + 1] = e
        else
            local known = isOpen and Identify(e)
            local g = known and e.commodity and not refused[e.guid] and byKey[e.priceKey]
            if g then
                g.items[#g.items + 1] = e
                g.count = g.count + e.count
            else
                g = { items = { e }, count = e.count, name = e.name, link = e.link, itemID = e.itemID,
                    commodity = e.commodity, equipment = e.equipment, itemKey = e.itemKey, searchID = e.searchID,
                    priceKey = e.priceKey, level = e.level, suffix = e.suffix }
                groups[#groups + 1] = g
                if known and e.commodity and not refused[e.guid] then byKey[e.priceKey] = g end
            end
        end
    end
    for _, g in ipairs(groups) do
        table.sort(g.items, function(a, b)
            if a.count ~= b.count then return a.count > b.count end
            return a.guid < b.guid
        end)
        Evaluate(g)
    end
    table.sort(groups, GroupBefore)
    return groups, elsewhere
end

-- What the button does next, from groups just built: "busy" (text), "confirm", "list" (group),
-- "search" (number of listings), "ask" (group), or nil (nothing to do).
function Auctioneer:NextStep(groups)
    if pending then
        if pending.confirm then return "confirm", pending end
        return "busy", "Listing..."
    end
    if search then return "busy", ("Looking up prices (%d of %d)..."):format(search.done, search.total) end
    local first, count = {}, {}
    for _, g in ipairs(groups) do
        first[g.state] = first[g.state] or g
        count[g.state] = (count[g.state] or 0) + 1
    end
    if first.list then return "list", first.list, count.list end
    if first.search then return "search", count.search end
    if first.ask then return "ask", first.ask end
    if first.failed then return "search", count.failed end
    return nil
end

---------------------------------------------------------------------------
-- The player's choices (right-click, the price popup)
---------------------------------------------------------------------------

function Auctioneer:SetPrice(priceKey, copper)
    copper = tonumber(copper)
    typed[priceKey] = copper and copper > 0 and Rounded(copper, Compat.AuctionTakesCopper()) or nil
    Changed()
end

function Auctioneer:HasOwnPrice(priceKey) return typed[priceKey] ~= nil end

function Auctioneer:ListAnyway(priceKey)
    forced[priceKey] = true
    Changed()
end

---------------------------------------------------------------------------
-- Looking up prices
---------------------------------------------------------------------------

local Pump -- defined below

local function StoreResult(c, status, rows)
    results[c.id] = { at = GetTime(), status = status, rows = rows or {} }
    search.done = search.done + 1
    search.current = nil
    searchToken = searchToken + 1
    Changed()
    Pump()
end

local function StartSearchTimeout(c)
    searchToken = searchToken + 1
    local t = searchToken
    C_Timer.After(SEARCH_TIMEOUT, function()
        if t ~= searchToken or not (search and search.current == c) then return end
        c.sent = false
        if c.tries >= SEARCH_TRIES then StoreResult(c, "failed") else Pump() end
    end)
end

local function SendSearch(c)
    c.sent = true
    c.tries, c.pages = c.tries + 1, 0
    StartSearchTimeout(c)
    if c.equipment then
        -- Every item level and suffix at once, as Blizzard's own sell page does.
        C_AuctionHouse.SendSellSearchQuery(c.itemKey, ITEM_SORTS, false)
    else
        C_AuctionHouse.SendSearchQuery(c.itemKey, c.commodity and COMMODITY_SORTS or ITEM_SORTS, false)
    end
end

-- Sends the next search, when the auction house is ready for one.
function Pump()
    if not search then return end
    if not search.current then
        search.current = table.remove(search.queue, 1)
        if not search.current then
            search = nil
            Changed()
            return
        end
    end
    if search.current.sent then return end
    local AH = C_AuctionHouse
    if AH.IsThrottledMessageSystemReady and not AH.IsThrottledMessageSystemReady() then
        -- AUCTION_HOUSE_THROTTLED_SYSTEM_READY calls again; the timer is for when it was missed.
        local s = search
        if not s.waiting then
            s.waiting = true
            C_Timer.After(1, function()
                s.waiting = nil
                if search == s then Pump() end
            end)
        end
        return
    end
    SendSearch(search.current)
end

-- Looks up every price that is missing or old. Failed ones are tried again when nothing else is left.
function Auctioneer:LookUp(groups)
    if search or pending or not isOpen then return end
    groups = groups or self:Groups()
    local queue, seen = {}, {}
    local function Add(state)
        for _, g in ipairs(groups) do
            if g.state == state and not seen[g.searchID] then
                seen[g.searchID] = true
                local key = g.itemKey
                if g.equipment then key = C_AuctionHouse.MakeItemKey(key.itemID, 0, 0, 0) end
                queue[#queue + 1] = { id = g.searchID, itemKey = key, itemID = key.itemID, commodity = g.commodity,
                    equipment = g.equipment, tries = 0, pages = 0 }
            end
        end
    end
    Add("search")
    if #queue == 0 then Add("failed") end
    if #queue == 0 then return end
    search = { queue = queue, done = 0, total = #queue }
    Changed()
    Pump()
end

-- Forgets this price, so that it is looked up again at once.
function Auctioneer:LookUpAgain(g)
    if search or pending then return end
    typed[g.priceKey], forced[g.priceKey] = nil, nil
    results[g.searchID] = nil
    self:LookUp()
end

local function ReadCommodity(c)
    local AH, rows = C_AuctionHouse, {}
    for i = 1, min(AH.GetNumCommoditySearchResults(c.itemID) or 0, MAX_ROWS) do
        local r = AH.GetCommoditySearchResultInfo(c.itemID, i)
        if r and r.unitPrice and r.unitPrice > 0 then
            local mine = r.containsOwnerItem or r.containsAccountItem
            rows[#rows + 1] = { price = r.unitPrice, own = mine, other = not mine or (r.totalNumberOfOwners or 1) > 1 }
        end
    end
    return rows
end

local function ReadItem(c)
    local AH, rows = C_AuctionHouse, {}
    for i = 1, min(AH.GetNumItemSearchResults(c.itemKey) or 0, MAX_ROWS) do
        local r = AH.GetItemSearchResultInfo(c.itemKey, i)
        if r and r.buyoutAmount and r.buyoutAmount > 0 then
            local mine = r.containsOwnerItem or r.containsAccountItem
            local key = r.itemKey or {}
            rows[#rows + 1] = { price = r.buyoutAmount, own = mine, other = not mine or (r.totalNumberOfOwners or 1) > 1,
                level = key.itemLevel or 0, suffix = key.itemSuffix or 0 }
        end
    end
    return rows
end

local function OnCommodityResults(itemID)
    local c = search and search.current
    if c and c.sent and c.commodity and c.itemID == itemID then StoreResult(c, "ok", ReadCommodity(c)) end
end

local function OnItemResults(itemKey)
    local c = search and search.current
    if not (c and c.sent and not c.commodity and type(itemKey) == "table" and itemKey.itemID == c.itemID) then return end
    local AH = C_AuctionHouse
    -- Gear: the variant we sell may be on a later page.
    if c.equipment and c.pages < MAX_PAGES and AH.HasFullItemSearchResults and not AH.HasFullItemSearchResults(c.itemKey) then
        c.pages = c.pages + 1
        StartSearchTimeout(c)
        if not AH.RequestMoreItemSearchResults(c.itemKey) then return end -- ITEM_SEARCH_RESULTS_ADDED comes next
    end
    StoreResult(c, "ok", ReadItem(c))
end

---------------------------------------------------------------------------
-- Listing
---------------------------------------------------------------------------

local function ClearPending()
    pending = nil
    token = token + 1
    Changed()
end

-- Marked items that left the bags since the auction house opened: listed (by us or by hand).
local function DropGone()
    if AuctionMarks.count == 0 then return end
    local index = AuctionMarks:IndexInBags()
    for guid in pairs(wasInBags) do
        if not index[guid] then
            AuctionMarks:Unmark(guid)
            wasInBags[guid] = nil
        end
    end
end

local function OnListed(p)
    for _, guid in ipairs(p.guids) do
        AuctionMarks:Unmark(guid)
        wasInBags[guid] = nil
    end
    listed = listed + 1
    listedValue = listedValue + p.price * p.count
    -- The next copy of it gets the same price: our own listing is now there too.
    local r = results[p.searchID]
    if r and r.status == "ok" then
        r.rows[#r.rows + 1] = { price = p.price, own = true, other = false, level = p.level, suffix = p.suffix }
    end
    ClearPending()
end

local function StartTimeout()
    token = token + 1
    local t = token
    C_Timer.After(POST_TIMEOUT, function()
        if t ~= token or not pending then return end
        local p, index = pending, AuctionMarks:IndexInBags()
        local gone = true
        for _, guid in ipairs(p.guids) do gone = gone and not index[guid] end
        if gone then
            OnListed(p)
        else
            ClearPending()
            ns.Print(("The auction house did not answer for %s. It stays marked; check your auctions before you try again.")
                :format(p.link or "an item"))
        end
    end)
end

local function Send(p, confirming)
    local AH = C_AuctionHouse
    local loc = LocationOf(p.bag, p.slot)
    StartTimeout()
    if p.commodity then
        if confirming then return AH.ConfirmPostCommodity(loc, p.duration, p.count, p.price) end
        return AH.PostCommodity(loc, p.duration, p.count, p.price)
    end
    if confirming then return AH.ConfirmPostItem(loc, p.duration, p.count, nil, p.price) end
    return AH.PostItem(loc, p.duration, p.count, nil, p.price)
end

-- Is this listing still what it was when the list was drawn? Returns nil, or why not.
local function Changes(p)
    for i, guid in ipairs(p.guids) do
        local at = p.slots[i]
        local info = GetContainerItemInfo(at.bag, at.slot)
        if not info or ns.GetGUID(at.bag, at.slot) ~= guid or not AuctionMarks:IsMarked(guid) then return "moved" end
        if info.isLocked or (info.stackCount or 1) ~= at.count then return "moved" end
    end
    return nil
end

local function Deposit(p)
    local AH, ok, deposit = C_AuctionHouse, nil, nil
    if p.commodity then
        ok, deposit = pcall(AH.CalculateCommodityDeposit, p.itemID, p.duration, p.count)
    else
        ok, deposit = pcall(AH.CalculateItemDeposit, LocationOf(p.bag, p.slot), p.duration, p.count)
    end
    return ok and tonumber(deposit) or 0
end

-- Posts ONE listing. Only ever call this from the player's own click or wheel step. shown: the listing the
-- button showed; when the next one isn't that any more (bags or prices changed), nothing is posted and the
-- tab refreshes. Returns whether a post was sent.
function Auctioneer:ListNext(shown, byWheel)
    if not isOpen or search or (pending and not pending.confirm) then return false end
    if byWheel and wheelBlocked then return false end
    if GetCursorInfo() or (SpellIsTargeting and SpellIsTargeting()) then
        if not byWheel then ns.Print("Put down what is on your cursor first.") end
        return false
    end
    local AH = C_AuctionHouse
    if AH.IsThrottledMessageSystemReady and not AH.IsThrottledMessageSystemReady() then return false end

    if pending then -- the game asked "are you sure": only a click answers
        if byWheel then return false end
        local p = pending
        if Changes(p) then
            ClearPending()
            return false
        end
        p.confirm = nil
        Send(p, true)
        Changed()
        return true
    end

    local step, g = self:NextStep(self:Groups()) -- from the bags and prices as they are right now
    if step ~= "list" or not shown or shown.items[1].guid ~= g.items[1].guid or shown.price ~= g.price
        or shown.count ~= g.count then
        Changed()
        return false
    end
    local first = g.items[1]
    local p = { guids = {}, slots = {}, bag = first.bag, slot = first.slot, itemID = g.itemID, link = g.link,
        count = g.count, price = g.price, commodity = g.commodity, searchID = g.searchID, level = g.level,
        suffix = g.suffix, duration = tonumber(ns.db.ahDuration) or 2, wheel = byWheel }
    for i, e in ipairs(g.items) do
        p.guids[i] = e.guid
        p.slots[i] = { bag = e.bag, slot = e.slot, count = e.count }
    end
    if Changes(p) then
        Changed()
        return false
    end
    local loc = LocationOf(p.bag, p.slot)
    if not AH.IsSellItemValid(loc, false) then
        for _, guid in ipairs(p.guids) do refused[guid] = "The auction house doesn't take this item." end
        Changed()
        return false
    end
    if AH.GetAvailablePostCount and (AH.GetAvailablePostCount(loc) or 0) < p.count then
        return false -- part of it is locked or on its way: the next click tries again
    end
    local deposit = Deposit(p)
    if deposit > GetMoney() then
        ns.Print(("You can't pay the deposit for %s (%s)."):format(p.link or "this item", CoinText(deposit)))
        return false
    end
    pending = p -- before posting: the answer may come at once
    local needsConfirmation = Send(p, false)
    if pending == p and needsConfirmation then
        p.confirm = true
        token = token + 1 -- waits for the player: no timeout
    end
    Changed()
    return true
end

-- "No, don't list that one": the game asked, and the player right-clicked or closed.
function Auctioneer:CancelConfirm()
    if pending and pending.confirm then ClearPending() end
end

local RETRY_ERRORS = {}
for _, name in ipairs({ "NotEnoughMoney", "IsBusy", "Unavailable", "DatabaseError", "ItemHasQuote" }) do
    if ERROR[name] ~= nil then RETRY_ERRORS[ERROR[name]] = true end
end

local function OnPostError(code)
    local p = pending
    if not p then return end
    -- (Blizzard shows the error text itself, in red.) Some errors pass; the others are about the item.
    if not (code ~= nil and RETRY_ERRORS[code]) then
        for _, guid in ipairs(p.guids) do
            refused[guid] = "The auction house refused it this time. Close and open the auction house to try again."
        end
        ns.Print(("%s could not be listed. It stays marked."):format(p.link or "An item"))
    end
    ClearPending()
end

---------------------------------------------------------------------------
-- The button below the auction house window
---------------------------------------------------------------------------

local function UpdateHouseButton()
    if not houseButton then return end
    local n = 0
    if isOpen and AuctionMarks.count > 0 then
        for guid in pairs(AuctionMarks:IndexInBags()) do
            n = n + 1
            wasInBags[guid] = true -- (DropGone)
        end
    end
    houseButton:SetShown(n > 0)
    if n == 0 then return end
    houseButton:SetText(("BagPlanner: %d to list"):format(n))
    houseButton:SetWidth(houseButton:GetFontString():GetStringWidth() + 24)
end

local function CreateHouseButton()
    if houseButton or not AuctionHouseFrame then return end
    houseButton = CreateFrame("Button", "BagPlannerAuctionButton", AuctionHouseFrame, "UIPanelButtonTemplate")
    houseButton:SetHeight(22)
    houseButton:SetPoint("TOPRIGHT", AuctionHouseFrame, "BOTTOMRIGHT", 0, -2)
    houseButton:SetScript("OnClick", function() window:Toggle("auction") end)
    houseButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Items marked for the auction house (BagPlanner)", 1, 1, 1)
        GameTooltip:AddLine("Opens the Auctions tab: look up the prices, then list everything with one button.",
            0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    houseButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

ns.OnMarksChanged(function() if isOpen then UpdateHouseButton() end end)

---------------------------------------------------------------------------
-- Auction house open / closed
---------------------------------------------------------------------------

local EVENTS = {
    "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_ADDED",
    "ITEM_KEY_ITEM_INFO_RECEIVED", "AUCTION_HOUSE_THROTTLED_SYSTEM_READY", "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED",
    "AUCTION_HOUSE_AUCTION_CREATED", "AUCTION_HOUSE_SHOW_ERROR", "AUCTION_HOUSE_POST_ERROR",
    "AUCTION_HOUSE_POST_WARNING", "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN",
}

local function OnEvent(_, event, arg1)
    if event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
        OnCommodityResults(arg1)
    elseif event == "ITEM_SEARCH_RESULTS_UPDATED" or event == "ITEM_SEARCH_RESULTS_ADDED" then
        OnItemResults(arg1)
    elseif event == "ITEM_KEY_ITEM_INFO_RECEIVED" then
        if AuctionMarks.count > 0 then Changed() end
    elseif event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
        Pump()
    elseif event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" then
        local c = search and search.current
        if c and c.sent and c.tries < SEARCH_TRIES then c.sent = false end -- (sent again when the system is ready)
    elseif event == "AUCTION_HOUSE_AUCTION_CREATED" then
        if pending and not pending.confirm then OnListed(pending) end
        C_Timer.After(1, DropGone) -- listed by hand
    elseif event == "AUCTION_HOUSE_SHOW_ERROR" then
        OnPostError(arg1)
    elseif event == "AUCTION_HOUSE_POST_ERROR" then
        OnPostError(nil)
    elseif event == "AUCTION_HOUSE_POST_WARNING" then
        -- Blizzard's popup only confirms what its own sell page posted. Ours is confirmed on our button.
        if pending then
            C_Timer.After(0, function()
                if StaticPopup_Hide then StaticPopup_Hide("AUCTION_HOUSE_POST_WARNING") end
            end)
        end
    elseif arg1 == "BagPlanner" and pending then -- ADDON_ACTION_BLOCKED / FORBIDDEN
        if pending.wheel then
            wheelBlocked = true
            ns.Print("The game doesn't allow listing with the mouse wheel. Click the button instead.")
        end
        ClearPending()
    end
end

ns.RegisterEvent("AUCTION_HOUSE_SHOW", function()
    if not Compat.HasAuctionHouse() then return end
    isOpen = true
    listed, listedValue = 0, 0
    wipe(wasInBags)
    if not listener then
        listener = CreateFrame("Frame")
        listener:SetScript("OnEvent", OnEvent)
    end
    for _, event in ipairs(EVENTS) do
        if Compat.IsEventValid(event) then listener:RegisterEvent(event) end
    end
    C_Timer.After(0, function() -- Blizzard's window is loaded and placed by then
        if not isOpen then return end
        CreateHouseButton()
        UpdateHouseButton()
        Changed()
    end)
end)

ns.RegisterEvent("AUCTION_HOUSE_CLOSED", function()
    if not isOpen then return end -- can fire twice
    isOpen = false
    listener:UnregisterAllEvents()
    search = nil
    searchToken = searchToken + 1
    if pending and pending.confirm then ClearPending() end -- (a post on its way: its timeout looks in the bags)
    if listed > 0 and ns.db.announceAuctions then
        ns.Print(("Listed %d auction%s for %s in total."):format(listed, listed == 1 and "" or "s", CoinText(listedValue)))
    end
    wipe(results)
    wipe(forced)
    wipe(refused)
    UpdateHouseButton()
    Changed()
end)
