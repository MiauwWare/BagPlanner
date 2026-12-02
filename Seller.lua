-- VendorPlanner: Seller
-- Sells marked items (by GUID) while a merchant is open, throttled, and removes
-- each mark once its item has left the bags. A mark is never left behind for an
-- item that was sold, so nothing is ever sold "again".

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

function Seller:IsMerchantOpen() return merchantOpen end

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
        ns.Print(("%s has no vendor value; it stays marked. Unmark it or /vplan prune."):format(e.link or "An item"))
    end
    for _, e in ipairs(s.blocked) do
        ns.Print(("%s is still %s, so it was not sold automatically (the vendor would ask to confirm). It stays marked: sell it by hand, or it is sold once the timer runs out.")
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
            elseif e.block then
                s.pending[guid] = nil
                s.dropped[guid] = true
                s.blocked[#s.blocked + 1] = e
            elseif info and info.isLocked then
                active = active + 1 -- sale in flight (or item on cursor); wait
            elseif e.attempts >= MAX_ATTEMPTS then
                -- vendor refused it repeatedly; leave marked, stop trying this visit
            else
                active = active + 1
                if tick >= e.nextTry and sent < PER_TICK then
                    C_Container.UseContainerItem(bag, slot)
                    e.attempts = e.attempts + 1
                    e.nextTry = tick + RETRY_TICKS
                    sent = sent + 1
                end
            end
        end
    end

    if active == 0 or tick - s.lastProgress >= STALL_TICKS or tick >= MAX_TICKS then Finish() end
end

-- manual = started from /vplan sell (also works with auto-sell disabled)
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
    Finish()
end)
