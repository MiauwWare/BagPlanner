-- BagPlanner: Seller
-- Sells marked items (by GUID) while a merchant is open, throttled, and removes
-- each mark once its item has left the bags. A mark is never left behind for an
-- item that was sold, so nothing is ever sold "again".
--
-- Items that can still be traded (loot trade timer) make the game ask before it sells them: the
-- item goes on the cursor, MERCHANT_CONFIRM_TRADE_TIMER_REMOVAL fires and Blizzard's popup calls
-- SellCursorItem() on OK. BagPlanner asks first with its own popup (one item at a time) and, on
-- "Sell", sends the sale and answers the game's question itself; with the sellTradeable setting
-- the loop sends them like any other item and answers it straight away.

local _, ns = ...
local VP = ns.VP

local Seller = {}
ns.Seller = Seller

-- The server silently drops sell requests that arrive too fast: the item unlocks and simply stays
-- in the bag. So the loop keeps passing over whatever is still marked, re-sending each leftover
-- after a pause, until every marked item has left the bags or selling clearly stalls.
local TICK = 0.2         -- seconds between passes
local PER_TICK = 4       -- UseContainerItem calls per pass
local RETRY_TICKS = 5    -- wait ~1s before re-sending an item that is still in the bags
local MAX_ATTEMPTS = 10  -- per item per visit (the vendor really refuses it)
local STALL_TICKS = 40   -- ~8s in which nothing left the bags -> stop
local MAX_TICKS = 1500   -- absolute safety stop (~5 min)

local floor = math.floor
local GetSellBlockReason = ns.Compat.GetSellBlockReason
local merchantOpen = false
local session = nil

local POPUP = "BAGPLANNER_SELL_TRADEABLE"
local EXPECT_SECONDS = 2 -- how long a tradeable sale we sent waits for the game's question
-- A tradeable sale we sent: { itemID, untilTime }. While it is live nothing else is sent, so the
-- cursor only ever holds that item when the game asks.
local expect = nil
local confirmQueue = {} -- tradeable marked items waiting for the player's answer: { guid, itemID, link }
local asking = nil      -- the entry our popup shows now

function Seller:IsMerchantOpen() return merchantOpen end

local function Expecting()
    return expect ~= nil and GetTime() <= expect.untilTime
end

-- Nothing may be sent while the cursor holds an item or a tradeable sale waits for the game's question.
local function CanSend()
    return not Expecting() and not CursorHasItem()
end

-- Sell a tradeable item: the game puts it on the cursor and asks; the event handler below answers.
local function SendTradeable(bag, slot, itemID)
    expect = { itemID = itemID, untilTime = GetTime() + EXPECT_SECONDS }
    C_Container.UseContainerItem(bag, slot)
end

-- Gone from the carried bags while the merchant was open (or just after): sold, drop the mark.
local function CheckSold(guid, link, triesLeft)
    C_Timer.After(1.5, function()
        if not VP:IsMarked(guid) then return end
        if not VP:IndexMarkedInBags()[guid] then
            VP:Unmark(guid)
            if ns.db and ns.db.announce then ns.Print(("Sold %s."):format(link or "a marked item")) end
        elseif triesLeft > 1 then
            CheckSold(guid, link, triesLeft - 1)
        end
    end)
end

local AskNext

-- The player answered our popup for entry e (sell = true: "Sell").
local function SellConfirmed(e)
    if not merchantOpen then return end -- never UseContainerItem without a merchant
    local pos = VP:IndexMarkedInBags()[e.guid]
    if not pos then
        -- Already gone from the bags during this visit (sold by hand): one-shot, drop the mark.
        VP:Unmark(e.guid)
        return
    end
    local bag, slot = floor(pos / 1000), pos % 1000
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if not info or info.isLocked or not CanSend() or (SpellIsTargeting and SpellIsTargeting()) then
        ns.Print(("%s could not be sold right now (an item or spell is on your cursor, or a sale is still on its way). It stays marked: /bplan sell to try again.")
            :format(e.link or "A marked item"))
        return
    end
    SendTradeable(bag, slot, info.itemID or e.itemID)
    CheckSold(e.guid, info.hyperlink or e.link, 3)
end

local function OnPopupHidden(e, sell)
    if asking ~= e then return end
    asking = nil
    if not merchantOpen then return end
    if sell then
        SellConfirmed(e)
    else
        ns.Print(("%s was not sold; it stays marked."):format(e.link or "A marked item"))
    end
    -- Next question once this sale has been answered.
    C_Timer.After(0.3, AskNext)
end

StaticPopupDialogs[POPUP] = {
    text = "BagPlanner: %s is marked for sale, but you can still trade it with your group.\n\n"
        .. "Sell it anyway? Once sold, it can no longer be traded.",
    button1 = "Sell",
    button2 = "Keep",
    OnAccept = function(_, data) if data then data.answer = true end end,
    OnCancel = function(_, data) if data then data.answer = false end end,
    -- Every way the popup goes away (button, Escape, replaced by another popup) ends here.
    OnHide = function(dialog, data)
        local e = data or (dialog and dialog.data)
        if e then OnPopupHidden(e, e.answer == true) end
    end,
    timeout = 0,
    whileDead = false,
    hideOnEscape = true,
    showAlert = true,
}

function AskNext()
    if asking or not merchantOpen then return end
    if Expecting() then C_Timer.After(0.3, AskNext) return end
    local e
    repeat e = table.remove(confirmQueue, 1) until not e or VP:IsMarked(e.guid)
    if not e then return end
    asking = e
    if not StaticPopup_Show(POPUP, e.link or "An item", nil, e) then
        asking = nil
        ns.Print(("%s can still be traded, so it was not sold (the confirmation could not be shown). It stays marked: /bplan sell to try again.")
            :format(e.link or "A marked item"))
        C_Timer.After(0.3, AskNext)
    end
end

local function QueueConfirm(guid, e)
    for _, q in ipairs(confirmQueue) do
        if q.guid == guid then return end
    end
    if asking and asking.guid == guid then return end
    confirmQueue[#confirmQueue + 1] = { guid = guid, itemID = e.itemID, link = e.link }
    AskNext()
end

-- The game asks before selling a tradeable item. Answer only for the sale we just sent ourselves
-- (same item on the cursor); for the player's own sales Blizzard's popup asks as usual. Its popup
-- hides itself once the cursor is empty, so it is never touched here.
ns.RegisterEvent("MERCHANT_CONFIRM_TRADE_TIMER_REMOVAL", function()
    local e = expect
    expect = nil
    if not (e and merchantOpen and GetTime() <= e.untilTime) then return end
    local kind, cursorID = GetCursorInfo()
    if kind ~= "item" or cursorID ~= e.itemID then return end
    SellCursorItem()
end)

local function Finish()
    if not session then return end
    if session.ticker then session.ticker:Cancel() end
    local s = session
    session = nil

    -- Anything we attempted that is gone by now was sold; drop the mark.
    local index = VP:IndexMarkedInBags()
    local inFlight = {}
    for guid, e in pairs(s.pending) do
        if e.attempts > 0 then
            if not index[guid] then
                VP:Unmark(guid)
                s.sold[#s.sold + 1] = e
                s.pending[guid] = nil
            else
                inFlight[guid] = true
            end
        end
    end
    -- Merchant closed while a sale was still in flight: re-check shortly after.
    if next(inFlight) then
        C_Timer.After(1.5, function()
            local after = VP:IndexMarkedInBags()
            for guid in pairs(inFlight) do
                if not after[guid] then VP:Unmark(guid) end
            end
        end)
    end

    if not (ns.db and ns.db.announce) then return end
    if #s.sold > 0 then
        local total = 0
        for _, e in ipairs(s.sold) do total = total + (ns.GetSellPrice(e.link or e.itemID) * (e.count or 1)) end
        local coins = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or GetCoinTextureString
        ns.Print(("Sold %d marked item(s) for %s."):format(#s.sold, coins(total)))
    end
    for _, e in ipairs(s.skipped) do
        ns.Print(("%s has no vendor value; it stays marked. Unmark it or /bplan prune."):format(e.link or "An item"))
    end
    for _, e in ipairs(s.blocked) do
        ns.Print(("%s is still %s, so it was not sold automatically (the vendor would ask to confirm). It stays marked: sell it by hand, or it is sold once the refund timer runs out.")
            :format(e.link or "An item", e.block))
    end
    local stuck = 0
    for guid in pairs(s.pending) do
        if VP:IsMarked(guid) and not inFlight[guid] then stuck = stuck + 1 end
    end
    if stuck > 0 then
        ns.Print(("%d marked item(s) could not be sold this visit and stay marked."):format(stuck))
    end
end

local function Step()
    local s = session
    if not s then return end
    if not merchantOpen then Finish() return end -- never UseContainerItem without a merchant
    local tick = s.ticks + 1
    s.ticks = tick
    local canSend = CanSend()
    local sellTradeable = ns.db and ns.db.sellTradeable

    local index = VP:IndexMarkedInBags() -- one bag pass per tick
    -- Items marked during this visit join the running sale.
    for guid in pairs(index) do
        if not s.pending[guid] and not s.dropped[guid] then
            local mark = ns.char.marks[guid]
            s.pending[guid] = { itemID = mark.itemID, link = mark.link, count = mark.count, attempts = 0, nextTry = 0 }
        end
    end

    local active, sent = 0, 0
    for guid, e in pairs(s.pending) do
        local pos = index[guid]
        if not pos then
            -- Gone from the bags during this visit: sold (by us, by hand, or another addon).
            s.pending[guid] = nil
            s.sold[#s.sold + 1] = e
            s.lastProgress = tick
            VP:Unmark(guid)
        else
            local bag, slot = floor(pos / 1000), pos % 1000
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info then
                e.link = info.hyperlink or e.link
                e.count = info.stackCount or e.count
            end
            -- Checked once per item per visit: selling these opens a confirmation popup (Compat.lua).
            if e.block == nil then e.block = GetSellBlockReason(bag, slot) or false end
            if info and info.hasNoValue then
                s.pending[guid] = nil
                s.dropped[guid] = true
                s.skipped[#s.skipped + 1] = e
            elseif e.block == "tradeable" and not sellTradeable then
                -- Still tradeable: the player decides, in our popup (one at a time).
                s.pending[guid] = nil
                s.dropped[guid] = true
                QueueConfirm(guid, e)
            elseif e.block and e.block ~= "tradeable" then
                s.pending[guid] = nil
                s.dropped[guid] = true
                s.blocked[#s.blocked + 1] = e
            elseif info and info.isLocked then
                active = active + 1 -- sale in flight (or item on cursor); wait
            elseif e.attempts >= MAX_ATTEMPTS then
                -- vendor refused it repeatedly; leave marked, stop trying this visit
            else
                active = active + 1
                if canSend and tick >= e.nextTry and sent < PER_TICK then
                    if e.block == "tradeable" then
                        -- sellTradeable: answer the game's question ourselves. Alone in its pass, and
                        -- nothing else goes until it is answered (CanSend).
                        SendTradeable(bag, slot, info and info.itemID or e.itemID)
                        canSend = false
                    else
                        C_Container.UseContainerItem(bag, slot)
                    end
                    e.attempts = e.attempts + 1
                    e.nextTry = tick + RETRY_TICKS
                    sent = sent + 1
                end
            end
        end
    end

    if active == 0 or tick - s.lastProgress >= STALL_TICKS or tick >= MAX_TICKS then Finish() end
end

-- manual = started from /bplan sell (also works with auto-sell disabled)
function Seller:Start(manual)
    if session or not merchantOpen or not VP:HasMarks() then
        if manual and not VP:HasMarks() then ns.Print("No items are marked for sale.") end
        return
    end
    if not next(VP:IndexMarkedInBags()) then
        if manual then ns.Print("No marked items in your bags.") end
        return
    end
    -- Step() picks up every marked item in the bags (now and on each later pass).
    session = { pending = {}, dropped = {}, sold = {}, skipped = {}, blocked = {}, ticks = 0, lastProgress = 0 }
    session.ticker = C_Timer.NewTicker(TICK, Step)
    Step()
end

ns.RegisterEvent("MERCHANT_SHOW", function()
    merchantOpen = true
    if ns.db and ns.db.autoSell and VP:HasMarks() then
        -- Small delay: let the merchant frame / other vendor addons settle.
        C_Timer.After(0.3, function() Seller:Start(false) end)
    end
end)

ns.RegisterEvent("MERCHANT_CLOSED", function()
    merchantOpen = false
    expect = nil
    wipe(confirmQueue)
    -- OnHide sees the merchant closed and leaves the item marked without a note.
    if asking then StaticPopup_Hide(POPUP) end
    asking = nil
    Finish()
end)
