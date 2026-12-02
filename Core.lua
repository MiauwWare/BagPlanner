-- VendorPlanner: Core
-- Saved data, item-instance identity (GUID) helpers, and the mark/unmark API.
-- See CLAUDE.md for the design rules this file must keep.

local ADDON, ns = ...

local VP = {}
ns.VP = VP
_G.VendorPlanner = VP -- public handle (debugging / other addons)

ns.CREDIT = "Made with love by Miauwware"

ns.DEFAULTS = {
    -- WoW binding string, e.g. "V", "ALT-J", "CTRL-SHIFT-X"; "" = disabled. Keyboard only: mouse-button
    -- bindings never fire while the cursor is over a UI frame (bag slots). A bare key is fine because
    -- the binding only exists while a bag item's tooltip is shown (Hover.lua).
    keybind = "V",
    autoSell = true,    -- sell marked items automatically when a merchant opens
    announce = true,    -- chat summary after selling
    showOverlay = true, -- coin icon on marked bag slots
    showHint = false,   -- "press <key> to mark" line on unmarked bag tooltips
    showMinimap = true, -- minimap button (left-click: sell list, right-click: settings)
    minimapAngle = 225, -- degrees around the minimap
    listWindow = {},    -- sell list window: point, relPoint, x, y, height
    showWhatsNew = false,   -- opt-in: open the What's new window once after an update (else a chat line)
    changelogWindow = {},   -- What's new window: point, relPoint, x, y, height
    -- lastSeenVersion (no default): the addon version the player last logged in with
}

ns.CHAR_DEFAULTS = {
    marks = {}, -- [itemGUID] = { itemID, link, count, markedAt }
}

-- Cached globals (hot paths)
local C_Container, C_Item = C_Container, C_Item
local GetContainerNumSlots = C_Container.GetContainerNumSlots
local GetContainerItemID = C_Container.GetContainerItemID
local GetItemGUID = C_Item.GetItemGUID
local pairs = pairs

---------------------------------------------------------------------------
-- Utilities
---------------------------------------------------------------------------

function ns.Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99VendorPlanner|r: " .. tostring(msg))
end

local function ApplyDefaults(target, defaults)
    for k, v in pairs(defaults) do
        if target[k] == nil then
            target[k] = type(v) == "table" and CopyTable(v) or v
        end
    end
    return target
end

-- Bags that are sold from: backpack (0) + equipped bags (1..NUM_BAG_SLOTS).
local CARRIED_BAGS = {}
for bag = 0, (NUM_BAG_SLOTS or 4) do CARRIED_BAGS[#CARRIED_BAGS + 1] = bag end
ns.CARRIED_BAGS = CARRIED_BAGS

-- Bank bags (only readable while the bank is open).
local BANK_BAGS = { (Enum and Enum.BagIndex and Enum.BagIndex.Bank) or BANK_CONTAINER or -1 }
do
    local first = (NUM_BAG_SLOTS or 4) + 1
    for bag = first, first + (NUM_BANKBAGSLOTS or 6) - 1 do BANK_BAGS[#BANK_BAGS + 1] = bag end
end
ns.BANK_BAGS = BANK_BAGS

-- One reusable location object: no table garbage per lookup.
local scratchLoc = (ItemLocation and ItemLocation.CreateFromBagAndSlot)
    and ItemLocation:CreateFromBagAndSlot(0, 1) or { bagID = 0, slotIndex = 1 }

-- Unique, persistent identity of the item instance (or stack) in bag/slot.
local function GetGUID(bag, slot)
    if not GetContainerItemID(bag, slot) then return nil end -- cheap empty-slot check
    if scratchLoc.SetBagAndSlot then
        scratchLoc:SetBagAndSlot(bag, slot)
    else
        scratchLoc.bagID, scratchLoc.slotIndex = bag, slot
    end
    return GetItemGUID(scratchLoc)
end
ns.GetGUID = GetGUID

function ns.GetSellPrice(itemIDOrLink)
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not (getInfo and itemIDOrLink) then return 0 end
    return select(11, getInfo(itemIDOrLink)) or 0
end

---------------------------------------------------------------------------
-- Change notification (visuals, Baganator)
---------------------------------------------------------------------------

-- Coalesced: any number of mark changes in one frame (a keypress, a selling pass that unmarks
-- many items) cause ONE refresh on the next frame, never one per change.
local listeners = {}
local changeQueued = false
local function FlushMarksChanged()
    changeQueued = false
    for i = 1, #listeners do listeners[i]() end
end
function ns.OnMarksChanged(fn) listeners[#listeners + 1] = fn end
function ns.FireMarksChanged()
    if changeQueued then return end
    changeQueued = true
    C_Timer.After(0, FlushMarksChanged)
end

---------------------------------------------------------------------------
-- Mark API
---------------------------------------------------------------------------

local markCount = 0
local function Recount()
    markCount = 0
    if ns.char then for _ in pairs(ns.char.marks) do markCount = markCount + 1 end end
end

function VP:Count() return markCount end
function VP:HasMarks() return markCount > 0 end

function VP:IsMarked(guid)
    return guid ~= nil and markCount > 0 and ns.char.marks[guid] ~= nil
end

function VP:IsSlotMarked(bag, slot)
    if markCount == 0 then return false end
    local guid = GetGUID(bag, slot)
    return guid ~= nil and ns.char.marks[guid] ~= nil
end

local function ScanFor(guid, bags)
    for i = 1, #bags do
        local bag = bags[i]
        for slot = 1, GetContainerNumSlots(bag) do
            if GetGUID(bag, slot) == guid then return bag, slot end
        end
    end
end

-- Returns bag, slot of the item instance with this GUID (carried bags, plus bank if asked).
function VP:FindInBags(guid, includeBank)
    if not guid then return nil end
    local bag, slot = ScanFor(guid, CARRIED_BAGS)
    if not bag and includeBank then bag, slot = ScanFor(guid, BANK_BAGS) end
    return bag, slot
end

-- One pass over the carried bags: { [guid] = bag * 1000 + slot } for marked items only.
function VP:IndexMarkedInBags()
    local index = {}
    if markCount == 0 then return index end
    local marks = ns.char.marks
    for i = 1, #CARRIED_BAGS do
        local bag = CARRIED_BAGS[i]
        for slot = 1, GetContainerNumSlots(bag) do
            local guid = GetGUID(bag, slot)
            if guid and marks[guid] then index[guid] = bag * 1000 + slot end
        end
    end
    return index
end

-- Marks the item in bag/slot. Returns true on success, or false + reason.
function VP:Mark(bag, slot)
    if not ns.char then return false, "not loaded yet" end
    local guid = GetGUID(bag, slot)
    if not guid then return false, "could not identify that item" end
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if not info then return false, "empty slot" end
    if info.hasNoValue then
        return false, (info.hyperlink or "That item") .. " has no vendor value and cannot be sold"
    end
    if not ns.char.marks[guid] then markCount = markCount + 1 end
    ns.char.marks[guid] = {
        itemID = info.itemID,
        link = info.hyperlink,
        count = info.stackCount or 1,
        markedAt = time(),
    }
    ns.FireMarksChanged()
    return true
end

function VP:Unmark(guid)
    if ns.char and guid and ns.char.marks[guid] then
        ns.char.marks[guid] = nil
        markCount = markCount - 1
        ns.FireMarksChanged()
        return true
    end
    return false
end

function VP:UnmarkAll()
    if not ns.char then return end
    wipe(ns.char.marks)
    markCount = 0
    ns.FireMarksChanged()
end

-- Toggles the mark on bag/slot. Returns newState (true = marked), or nil + reason.
function VP:Toggle(bag, slot)
    local guid = GetGUID(bag, slot)
    if not guid then return nil, "could not identify that item" end
    if self:IsMarked(guid) then
        self:Unmark(guid)
        return false
    end
    local ok, reason = self:Mark(bag, slot)
    if not ok then return nil, reason end
    return true
end

-- Removes marks whose item is no longer in your bags (or bank, if it is open).
-- Returns number removed.
function VP:Prune()
    if markCount == 0 then return 0 end
    local present = {}
    local function Collect(bags)
        for i = 1, #bags do
            local bag = bags[i]
            for slot = 1, GetContainerNumSlots(bag) do
                local guid = GetGUID(bag, slot)
                if guid then present[guid] = true end
            end
        end
    end
    Collect(CARRIED_BAGS)
    if ns.bankOpen then Collect(BANK_BAGS) end
    local removed = 0
    for guid in pairs(ns.char.marks) do
        if not present[guid] then
            ns.char.marks[guid] = nil
            removed = removed + 1
        end
    end
    if removed > 0 then
        Recount()
        ns.FireMarksChanged()
    end
    return removed
end

function VP:PrintList()
    if markCount == 0 then ns.Print("No items are marked for sale.") return end
    local index = self:IndexMarkedInBags()
    ns.Print(("%d item(s) marked for sale:"):format(markCount))
    for guid, e in pairs(ns.char.marks) do
        local where = index[guid] and "" or " |cff999999(not in bags)|r"
        if index[guid] then
            local pos = index[guid]
            local info = C_Container.GetContainerItemInfo(math.floor(pos / 1000), pos % 1000)
            if info then e.link, e.count = info.hyperlink or e.link, info.stackCount or e.count end
        end
        ns.Print(("  %s x%d%s"):format(e.link or ("item:" .. tostring(e.itemID)), e.count or 1, where))
    end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local events = CreateFrame("Frame")
local handlers = {}

function ns.RegisterEvent(event, fn)
    local list = handlers[event]
    if not list then
        list = {}
        handlers[event] = list
        events:RegisterEvent(event)
    end
    list[#list + 1] = fn
end

events:SetScript("OnEvent", function(_, event, ...)
    local list = handlers[event]
    for i = 1, #list do list[i](event, ...) end
end)

ns.RegisterEvent("ADDON_LOADED", function(_, name)
    if name ~= ADDON then return end
    events:UnregisterEvent("ADDON_LOADED")
    ns.isNewInstall = VendorPlannerDB == nil -- no "what's new" on a first install
    VendorPlannerDB = ApplyDefaults(VendorPlannerDB or {}, ns.DEFAULTS)
    -- One-time: move pre-release installs off the old default (ALT-J) and off mouse buttons, which
    -- cannot work over bag slots.
    if not VendorPlannerDB.keyMigrated then
        local key = VendorPlannerDB.keybind
        if key == "ALT-J" or (key and key:find("BUTTON%d")) then VendorPlannerDB.keybind = ns.DEFAULTS.keybind end
        VendorPlannerDB.keyMigrated = true
    end
    VendorPlannerCharDB = ApplyDefaults(VendorPlannerCharDB or {}, ns.CHAR_DEFAULTS)
    ns.db = VendorPlannerDB
    ns.char = VendorPlannerCharDB
    Recount()
    if ns.OnLoaded then ns.OnLoaded() end
    ns.FireMarksChanged()
end)

ns.RegisterEvent("BANKFRAME_OPENED", function() ns.bankOpen = true end)
ns.RegisterEvent("BANKFRAME_CLOSED", function() ns.bankOpen = false end)

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------

function ns.RunCommand(msg)
    local cmd = strlower(strtrim(msg or ""))
    if cmd == "" or cmd == "config" or cmd == "options" then
        if ns.OpenSettings then ns.OpenSettings() end
    elseif cmd == "list" then
        VP:PrintList()
    elseif cmd == "window" or cmd == "show" then
        if ns.ToggleSellList then ns.ToggleSellList() end
    elseif cmd == "changelog" or cmd == "whatsnew" or cmd == "news" or cmd == "changes" then
        if ns.ToggleChangelog then ns.ToggleChangelog() end
    elseif cmd == "sell" then
        if ns.Seller and ns.Seller:IsMerchantOpen() then ns.Seller:Start(true)
        else ns.Print("Open a vendor first.") end
    elseif cmd == "prune" or cmd == "prune force" then
        if not ns.bankOpen and cmd ~= "prune force" then
            ns.Print("Open your bank first so marks on banked items are kept, or use '/vplan prune force'.")
            return
        end
        local removed = VP:Prune()
        ns.Print(("Removed %d mark(s) for items no longer in your bags%s."):format(removed,
            ns.bankOpen and " or bank" or ""))
    elseif cmd == "clear" then
        VP:UnmarkAll()
        ns.Print("All marks cleared.")
    else
        ns.Print("Commands: /vplan [config] | window | changelog | list | sell | prune | clear")
    end
end

SLASH_VENDORPLANNER1 = "/vendorplanner"
SLASH_VENDORPLANNER2 = "/vplan"
SlashCmdList.VENDORPLANNER = ns.RunCommand
