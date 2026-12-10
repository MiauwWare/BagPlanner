-- BagPlanner: Depositor
-- Puts the items marked for the bank (by GUID) into the character's bank while the bank is open,
-- throttled, and removes each mark once its item has left the bags (one-shot, like a sale).
--
-- How an item moves: it is picked up from its bag slot and put down on a chosen bank slot
-- (C_Container.PickupContainerItem twice, then ClearCursor), the way Baganator moves items to the bank.
-- Deliberately NOT UseContainerItem: with another window open (trade, mail...) that would trade, mail,
-- use or equip the item. Here the worst case is that the bank refuses it, and ClearCursor puts it back.
-- Rules:
--   * Moves happen only while the bank is open (BANKFRAME_OPENED / _CLOSED), out of combat, while the
--     cursor is empty (an item the player is dragging is never disturbed) and while no spell waits for
--     a target (picking an item up would then cast that spell on it). Never relax these.
--   * Only from the carried bags, only into the character's own bank (Compat.DEPOSIT_BAGS; never the
--     warband bank). A stack goes onto a bank stack of the same item where it fits whole, else into an
--     empty slot, else onto a bank stack with some room (the rest stays in the bags, still marked).
--   * A mark is removed when its item leaves the carried bags while the bank is open (deposited by us
--     or by hand). "Gone" is the test, not "found in the bank": a stack merged onto a bank stack loses
--     its GUID. Marks on items found in the bank when it opens or closes are removed too (put there by
--     hand on an earlier visit).
--   * Like the Seller: a ticker only during a session, a few moves per pass, a re-send after ~1s when
--     the server dropped a move, a stop when nothing has moved for ~8s. A full bank ends it at once.

local _, ns = ...
local BankMarks = ns.BankMarks

local Depositor = {}
ns.Depositor = Depositor

local TICK = 0.2         -- seconds between passes
local PER_TICK = 4       -- moves per pass
local RETRY_TICKS = 5    -- wait ~1s before re-sending an item that is still in the bags
local MAX_ATTEMPTS = 10  -- per item per visit (the bank really refuses it)
local STALL_TICKS = 40   -- ~8s in which nothing left the bags -> stop
local MAX_TICKS = 1500   -- absolute safety stop (~5 min)
local START_DELAY = 0.3  -- after the bank opens: let its contents arrive and other bag addons settle

local floor = math.floor
local DEPOSIT_BAGS = ns.Compat.DEPOSIT_BAGS
local BANK_BAGS = ns.Compat.BANK_BAGS
local GetContainerNumSlots = C_Container.GetContainerNumSlots
local GetContainerNumFreeSlots = C_Container.GetContainerNumFreeSlots
local GetContainerItemID = C_Container.GetContainerItemID
local GetContainerItemInfo = C_Container.GetContainerItemInfo
local PickupContainerItem = C_Container.PickupContainerItem
local GetItemMaxStackSizeByID = C_Item and C_Item.GetItemMaxStackSizeByID
local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local InCombatLockdown = InCombatLockdown

local session = nil

function Depositor:IsRunning() return session ~= nil end

-- The Banking tab shows the button state (bank open, depositing): refresh it when that changes.
local function RefreshList()
    local window = ns.ListWindow
    if window and window:IsShown("bank") then window:QueueRefresh() end
end

local function IsTargeting()
    return SpellIsTargeting ~= nil and SpellIsTargeting() and true or false
end

local function MaxStack(itemID)
    local n = GetItemMaxStackSizeByID and GetItemMaxStackSizeByID(itemID)
    if not n and itemID then n = select(8, GetItemInfo(itemID)) end
    return n or 1
end

-- Marks on items that are in the bank already (put there by hand): done, drop them.
local function DropBanked()
    if BankMarks.count == 0 then return end
    local marks = BankMarks.marks
    for i = 1, #BANK_BAGS do
        local bag = BANK_BAGS[i]
        for slot = 1, GetContainerNumSlots(bag) do
            local guid = ns.GetGUID(bag, slot)
            if guid and marks[guid] then BankMarks:Unmark(guid) end
        end
    end
end

---------------------------------------------------------------------------
-- Where items can go
---------------------------------------------------------------------------

-- Free room in the character bank this pass: empty slots (bag*1000+slot, bank order) and, for the
-- stackable items waiting (stackable[itemID] = max stack), bank stacks of the same item with room
-- left. A slot a move was just sent to is skipped until that move has had time to land.
local function CollectTargets(s, tick, stackable)
    local t = { empty = {}, partial = {}, slots = 0 }
    for i = 1, #DEPOSIT_BAGS do
        local bag = DEPOSIT_BAGS[i]
        local n = GetContainerNumSlots(bag)
        if n > 0 then
            t.slots = t.slots + n
            -- A special bag (herbs, ...) only takes its own kind of item: its empty slots are not used.
            local _, family = GetContainerNumFreeSlots(bag)
            local general = (family or 0) == 0
            for slot = 1, n do
                local key = bag * 1000 + slot
                local busyUntil = s.reserved[key]
                if not busyUntil or busyUntil <= tick then
                    local id = GetContainerItemID(bag, slot)
                    if not id then
                        if general then t.empty[#t.empty + 1] = key end
                    elseif stackable[id] then
                        local info = GetContainerItemInfo(bag, slot)
                        local room = (info and not info.isLocked) and (stackable[id] - (info.stackCount or 0)) or 0
                        if room > 0 then
                            local list = t.partial[id]
                            if not list then
                                list = {}
                                t.partial[id] = list
                            end
                            list[#list + 1] = { key = key, room = room }
                        end
                    end
                end
            end
        end
    end
    return t
end

-- The best slot for `count` of itemID, taken out of t (one move per slot per pass): a bank stack it
-- fits on whole, else an empty slot, else a bank stack with some room. Returns bag*1000+slot or nil.
local function PickTarget(t, itemID, count)
    local list = t.partial[itemID]
    if list then
        for i = 1, #list do
            if list[i].room >= count then return table.remove(list, i).key end
        end
    end
    if #t.empty > 0 then return table.remove(t.empty, 1) end
    if list and #list > 0 then return table.remove(list, 1).key end
    return nil
end

-- Picks the item up and puts it down on the bank slot. Anything left on the cursor (an item the
-- bank refused, the rest of a stack) goes back to where it came from.
local function Move(bag, slot, key)
    PickupContainerItem(bag, slot)
    PickupContainerItem(floor(key / 1000), key % 1000)
    ClearCursor()
end

---------------------------------------------------------------------------
-- Session
---------------------------------------------------------------------------

local function Finish()
    if not session then return end
    if session.ticker then session.ticker:Cancel() end
    local s = session
    session = nil

    -- Anything that left the bags by now went into the bank; drop the mark.
    local index = BankMarks:IndexInBags()
    local inFlight = {} -- moved by us and still locked: the server has not answered yet
    for guid, e in pairs(s.pending) do
        local pos = index[guid]
        if not pos then
            BankMarks:Unmark(guid)
            s.done[#s.done + 1] = e
            s.pending[guid] = nil
        elseif e.attempts > 0 then
            local info = GetContainerItemInfo(floor(pos / 1000), pos % 1000)
            if info and info.isLocked then inFlight[guid] = true end
        end
    end
    -- The bank closed while a move was still in flight: re-check shortly after.
    if next(inFlight) then
        C_Timer.After(1.5, function()
            local after = BankMarks:IndexInBags()
            for guid in pairs(inFlight) do
                if not after[guid] then BankMarks:Unmark(guid) end
            end
        end)
    end
    RefreshList()

    if #s.done > 0 and ns.db and ns.db.announceDeposit then
        ns.Print(("Put %d marked item(s) in your bank."):format(#s.done))
    end
    -- Problems are always reported, chat summary or not: the items are still in the bags.
    local left = 0
    for guid in pairs(s.pending) do
        if BankMarks:IsMarked(guid) and not inFlight[guid] then left = left + 1 end
    end
    if left == 0 then return end
    if s.full or s.bankSlots == 0 then
        ns.Print(("No room left in your bank: %d marked item(s) stay in your bags, still marked."):format(left))
    elseif not ns.bankOpen then
        ns.Print(("The bank closed before %d marked item(s) were put in it. They stay marked."):format(left))
    else
        ns.Print(("%d marked item(s) could not be put in your bank this visit and stay marked."):format(left))
    end
end

local function Step()
    local s = session
    if not s then return end
    if not ns.bankOpen then Finish() return end -- never move items without the bank open
    local tick = s.ticks + 1
    s.ticks = tick

    local index = BankMarks:IndexInBags() -- one pass over the carried bags
    -- Items marked during this visit join the running deposit.
    for guid in pairs(index) do
        if not s.pending[guid] then
            local mark = BankMarks.marks[guid]
            s.pending[guid] = { itemID = mark.itemID, link = mark.link, count = mark.count, attempts = 0, nextTry = 0 }
        end
    end

    -- SAFETY: never while a spell waits for a target: picking an item up then is a click on it, which
    -- would cast that spell (Disenchant, an enchant...) on the marked item. Never with an item on the cursor.
    local canMove = not InCombatLockdown() and not GetCursorInfo() and not IsTargeting()
    local ready -- items to move this pass
    local active = 0
    for guid, e in pairs(s.pending) do
        local pos = index[guid]
        if not pos then
            -- Gone from the bags while the bank is open: deposited (by us or by hand).
            s.pending[guid] = nil
            s.done[#s.done + 1] = e
            s.lastProgress = tick
            BankMarks:Unmark(guid)
        else
            local bag, slot = floor(pos / 1000), pos % 1000
            local info = GetContainerItemInfo(bag, slot)
            if info then
                e.link = info.hyperlink or e.link
                e.count = info.stackCount or e.count
                e.itemID = info.itemID or e.itemID
            end
            if info and info.isLocked then
                active = active + 1 -- a move in flight (or the item is on the cursor): wait
            elseif e.attempts < MAX_ATTEMPTS then -- else: refused repeatedly; stays marked
                active = active + 1
                if canMove and tick >= e.nextTry then
                    e.bag, e.slot = bag, slot
                    ready = ready or {}
                    ready[#ready + 1] = e
                end
            end
        end
    end

    if ready then
        local stackable = {}
        for i = 1, #ready do
            local id = ready[i].itemID
            if id and not stackable[id] then
                local max = MaxStack(id)
                if max > 1 then stackable[id] = max end
            end
        end
        local t = CollectTargets(s, tick, stackable)
        s.bankSlots = t.slots
        local sent, noRoom = 0, 0
        for i = 1, #ready do
            if sent >= PER_TICK then break end
            local e = ready[i]
            local key = PickTarget(t, e.itemID, e.count or 1)
            if key then
                Move(e.bag, e.slot, key)
                s.reserved[key] = tick + RETRY_TICKS
                e.attempts = e.attempts + 1
                e.nextTry = tick + RETRY_TICKS
                sent = sent + 1
            else
                noRoom = noRoom + 1
            end
        end
        -- Every item still to go has no room, and nothing is on its way: the bank is full.
        -- (A bank whose slots read 0 may still be loading: that waits for the stall stop instead.)
        if sent == 0 and noRoom == active and t.slots > 0 then
            s.full = true
            Finish()
            return
        end
    end

    if active == 0 or tick - s.lastProgress >= STALL_TICKS or tick >= MAX_TICKS then Finish() end
end

-- manual = started from the Banking tab's button or /bplan deposit (also works with auto-deposit off)
function Depositor:Start(manual)
    if session then return end
    if not ns.bankOpen then
        if manual then ns.Print("Open your bank first.") end
        return
    end
    if not BankMarks:HasMarks() then
        if manual then ns.Print("No items are marked for the bank.") end
        return
    end
    if not next(BankMarks:IndexInBags()) then
        if manual then ns.Print("None of the items marked for the bank are in your bags.") end
        return
    end
    -- Step() picks up every marked item in the bags (now and on each later pass).
    session = { pending = {}, done = {}, reserved = {}, ticks = 0, lastProgress = 0 }
    session.ticker = C_Timer.NewTicker(TICK, Step)
    RefreshList()
    Step()
end

-- An item was just marked for the bank (Hover.lua). At the bank with auto-deposit on, it goes in now.
function Depositor:OnItemMarked()
    if ns.bankOpen and ns.db and ns.db.autoDeposit and not session then self:Start(false) end
end

ns.RegisterEvent("BANKFRAME_OPENED", function()
    RefreshList()
    if BankMarks.count == 0 then return end
    C_Timer.After(START_DELAY, function()
        if not ns.bankOpen then return end
        DropBanked()
        if ns.db and ns.db.autoDeposit then Depositor:Start(false) end
    end)
end)

ns.RegisterEvent("BANKFRAME_CLOSED", function()
    DropBanked() -- the bank may still be readable here; if not, this finds nothing
    Finish()
    RefreshList()
end)
