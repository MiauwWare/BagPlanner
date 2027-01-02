-- BagPlanner: API
-- What other addons may use: BagPlanner.API.v1. Documented in docs/API.md, keep the two the same.
--
-- Rules (see AGENTS.md > Public API):
--   * v1 never breaks: functions, arguments, return values and the names of the kinds stay as they are. New
--     functions may be added; a change that breaks an addon goes into a v2 next to it.
--   * It only marks. Selling, listing, disenchanting and banking stay with BagPlanner and the player's clicks.
--   * A mark the player made is never changed or removed.
--   * Nothing here runs by itself: no events, no frames.

local _, ns = ...

local KINDS = { "sell", "auction", "disenchant", "bank" }
local SETS = {
    sell = ns.SellMarks,
    auction = ns.AuctionMarks,
    disenchant = ns.DisenchantMarks,
    bank = ns.BankMarks,
}
local BY_PLAYER, BY_AUTO_PLAN = "player", "auto-plan"

local API = {}

-- Mistakes in the calling code are errors, in the line that made the call. Everything that can happen to a
-- player is a return value.
local function CheckCaller(caller)
    if type(caller) ~= "string" or caller == "" then
        error("BagPlanner.API.v1: the first argument is the name of your addon", 3)
    end
end

local function CheckSlot(bag, slot)
    if type(bag) ~= "number" or type(slot) ~= "number" then
        error("BagPlanner.API.v1: bag and slot have to be numbers", 3)
    end
end

local function CheckKind(kind)
    if not SETS[kind] then
        error('BagPlanner.API.v1: kind has to be "' .. table.concat(KINDS, '", "') .. '"', 3)
    end
end

-- The mark on this item now: its kind and entry, or nil.
local function Find(guid)
    for i = 1, #KINDS do
        local set = SETS[KINDS[i]]
        if set:IsMarked(guid) then return KINDS[i], set.marks[guid] end
    end
end

local function Owner(mark)
    return mark.auto and BY_AUTO_PLAN or mark.by or BY_PLAYER
end

-- Everything that is checked before marking. Returns true, or false + reason; then whether the item has
-- this mark already.
local function Check(caller, bag, slot, kind)
    if not ns.char then return false, "BagPlanner is not loaded yet" end
    local guid = ns.GetGUID(bag, slot)
    local info = guid and C_Container.GetContainerItemInfo(bag, slot)
    if not info then return false, "there is no item in that slot" end
    if not ns.IsCarriedBag(bag) then return false, "only items in your bags can be marked" end
    local current, mark = Find(guid)
    if current then
        local owner = Owner(mark)
        if current == kind and owner ~= BY_AUTO_PLAN then return true, nil, true end
        if owner == BY_PLAYER then return false, "you marked it yourself" end
        if owner ~= BY_AUTO_PLAN and owner ~= caller then return false, "it is marked by " .. owner end
    end
    if kind == "disenchant" and not ns.IsDisenchantEnabled() then
        return false, "disenchanting is turned off in BagPlanner's settings"
    end
    local validate = SETS[kind].validate
    if validate then return validate(bag, slot, info) end
    return true
end

function API.CanMark(caller, bag, slot, kind)
    CheckCaller(caller)
    CheckSlot(bag, slot)
    CheckKind(kind)
    local ok, reason = Check(caller, bag, slot, kind)
    if ok then return true end
    return false, reason
end

function API.Mark(caller, bag, slot, kind)
    CheckCaller(caller)
    CheckSlot(bag, slot)
    CheckKind(kind)
    local ok, reason, already = Check(caller, bag, slot, kind)
    if not ok then return false, reason end
    if already then return true end
    ok, reason = SETS[kind]:Mark(bag, slot, nil, caller)
    if not ok then return false, reason end
    -- Like the player's own key: marked while the bank is open, it goes in right away (if that is on).
    if kind == "bank" and ns.Depositor then ns.Depositor:OnItemMarked() end
    return true
end

function API.GetMark(caller, bag, slot)
    CheckCaller(caller)
    CheckSlot(bag, slot)
    local guid = ns.char and ns.GetGUID(bag, slot)
    if not guid then return nil end
    local kind, mark = Find(guid)
    if not kind then return nil end
    return kind, Owner(mark)
end

function API.Unmark(caller, bag, slot)
    CheckCaller(caller)
    CheckSlot(bag, slot)
    local guid = ns.char and ns.GetGUID(bag, slot)
    local kind, mark
    if guid then kind, mark = Find(guid) end
    if not kind then return false, "it is not marked" end
    if Owner(mark) ~= caller then return false, "it is not marked by " .. caller end
    return SETS[kind]:Unmark(guid)
end

function API.RegisterForMarksChanged(caller, fn)
    CheckCaller(caller)
    if type(fn) ~= "function" then error("BagPlanner.API.v1: the second argument has to be a function", 2) end
    ns.OnMarksChanged(function()
        -- An error in the other addon is shown as usual, but doesn't stop BagPlanner's own refresh.
        xpcall(fn, geterrorhandler())
    end)
end

function API.OpenWindow(caller, kind)
    CheckCaller(caller)
    if kind ~= nil then CheckKind(kind) end
    ns.ListWindow:Open(kind)
end

ns.VP.API = { v1 = API }
