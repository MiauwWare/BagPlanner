-- BagPlanner: Core
-- Saved data, item-instance identity (GUID) helpers, and the mark/unmark API.
-- See AGENTS.md for the design rules this file must keep.

local ADDON, ns = ...

local VP = {}
ns.VP = VP
_G.BagPlanner = VP -- public handle (debugging / other addons)

ns.CREDIT = "Made with love by Miauwware"

ns.DEFAULTS = {
    -- WoW binding string, e.g. "V", "ALT-J", "CTRL-SHIFT-X"; "" = disabled. Keyboard only: mouse-button
    -- bindings never fire while the cursor is over a UI frame (bag slots). A bare key is fine because
    -- the binding only exists while a bag item's tooltip is shown (Hover.lua).
    keybind = "V",
    -- Mark-for-disenchant key, same rules. Not "D": that is a movement key (turn right), and the hover
    -- override would take it away mid-move. "X" (sit / move down) is rarely pressed over a bag item.
    deKeybind = "X",
    -- Mark-for-bank key, same rules. Not "B": that opens / closes the bags, and is pressed while the
    -- cursor is still over a bag item. "N" (talents) is rarely pressed there.
    bankKeybind = "N",
    -- Mark-for-the-auction-house key, same rules. "G" for gold: next to the others, no movement key.
    ahKeybind = "G",
    autoSell = true,    -- sell marked items automatically when a merchant opens
    announce = true,    -- chat summary after selling
    -- Sell marked items that can still be traded (loot trade timer) without asking. Off: BagPlanner
    -- asks with a popup for each one (Seller.lua).
    sellTradeable = false,
    autoDeposit = true,     -- put marked items in the bank automatically when the bank opens
    announceDeposit = true, -- chat summary after depositing (problems are always reported)
    -- Selling on the auction house (Auctioneer.lua).
    ahUndercutType = "fixed",   -- below the cheapest listing of someone else: "fixed" or "percent"
    ahUndercutGold = 0,         -- fixed: this much less, each
    ahUndercutSilver = 1,
    ahUndercutCopper = 0,
    ahUndercutPercent = 1,      -- percent: this much less
    ahDuration = 2,             -- 1 = 12 hours, 2 = 24, 3 = 48 (what C_AuctionHouse.PostItem takes)
    announceAuctions = true,    -- chat summary after listing (problems are always reported)
    showOverlay = true, -- coin / disenchant / bank / auction icon on marked bag slots
    showHint = false,   -- "press <key> to mark" line on unmarked bag tooltips
    showAdvice = true,  -- "Best: vendor / disenchant" line on disenchantable bag items (needs Auctionator)
    showBreakdown = true, -- what a disenchantable bag item disenchants into, with chances and values
    -- Auto-plan (Planner.lua: the rules; PlanList.lua: the window tab). Account-wide rules.
    planJunk = true,                 -- grey items: sell
    planGear = true,                 -- weapons / armor: vendor or disenchant, whichever earns more
    planGearMaxQuality = 3,          -- ...up to Rare
    planMaterials = true,            -- trade goods, reagents, gems: sell when the AH pays too little
    planMaterialsMaxQuality = 2,     -- ...up to Uncommon
    planConsumables = false,         -- food, potions...
    planConsumablesOutleveled = true, -- ...only ones 10+ levels below you
    planRecipes = false,             -- recipes...
    planRecipesKnownOnly = true,     -- ...only ones you already know
    planSellVendor = true,           -- sell to vendors at all (off: what would be sold is kept)
    planOther = true,                -- everything else that isn't always kept: sell when the AH pays too little
    planOtherMaxQuality = 1,         -- ...up to Common
    planKeepSets = true,             -- keep items in an equipment set
    planKeepUpgrades = true,         -- keep gear you can wear with a higher item level than yours (same armor type or heavier)
    planKeepOpenable = true,         -- keep items you can open (clams, loot bags) and locked boxes
    planKeepProfMats = true,         -- keep materials a recipe of this character uses (planReagents)
    planKeepProfMatsAlts = true,     -- ...and those of this player's other characters on this realm
    planCheckAH = true,              -- compare with the AH: does it pay at least planAHPercent % of the vendor price?
    planAuction = true,              -- ...then mark the item for the auction house (off: keep it)
    planAHPercent = 200,             -- (gear: of the better of vendor and disenchant value)
    planAHMinProfitGold = 0,         -- ...and that earn at least this much more there (whole stack;
    planAHMinProfitSilver = 0,       --    0 + 0 = no minimum)
    planSellNoPrice = false,         -- materials / other items without an auction price: sell (else keep)
    planOnVendor = false,            -- plan the bags by themselves when a vendor opens (then sell)
    planVendorMaxGold = 0,           -- ...only items (stacks) worth up to this much; pricier ones wait
    planVendorMaxSilver = 0,         --    for Apply (0 + 0 = no limit)
    -- Item types always kept (true) or, for a built-in one (hearthstone, tools), not kept (false).
    planKeepList = {},
    -- What the professions of each character use, learned from its profession windows (Planner.lua):
    -- [charKey "Full Name-Realm"] = { [profession name] = { [itemID] = true } }.
    planReagents = {},
    -- Mailing disenchanting to an enchanter (Mailer.lua). Per realm: [realm] = the full name
    -- ("First Surname" on WoW Forever, "Name" or "Name-Realm" on Retail).
    deMailTo = {},
    -- The auction character: same, for items marked for the auction house.
    aucMailTo = {},
    -- Items mailed for disenchanting or for the auction house, still on their way: [itemGUID] = { itemID,
    -- link, to, from, at, kind } (kind: "auction", or nil = disenchanting). The character that takes one
    -- out of the mail marks it again. Dropped after 31 days.
    deMailed = {},
    showMinimap = true, -- minimap button (left-click: list window, right-click: settings)
    minimapAngle = 225, -- degrees around the minimap
    listWindow = {},    -- list window: point, relPoint, x, y, height
    listTab = "sell",   -- list window tab last shown: "sell", "auction", "disenchant", "bank" or "plan"
    showWhatsNew = true,    -- open the What's new window once after an update (off: a chat line)
    changelogWindow = {},   -- What's new window: point, relPoint, x, y, tall (height, once resized)
    -- lastSeenVersion (no default): the addon version the player last logged in with
    -- whatsNewTurnedOn (no default): showWhatsNew was turned on once, for everyone
}

ns.CHAR_DEFAULTS = {
    marks = {},     -- marked for sale:          [itemGUID] = { itemID, link, count, markedAt }
    deMarks = {},   -- marked for disenchanting: same shape
    bankMarks = {}, -- marked for the bank:      same shape
    aucMarks = {},  -- marked for the auction house: same shape. An item is in at most one of the four.
    -- A mark made by Auto-plan has auto = true in its entry (Planner.lua owns those: it adds and removes
    -- them; marks you make yourself are never touched by it). One made by another addon (API.lua) has that
    -- addon's name in by; everything but the tooltip and the API treats it like your own.
    planSkip = {},  -- [itemGUID] = time: "keep this one" (or you removed Auto-plan's mark): not planned again
    -- disenchant (no default): nil = follow the profession ("all" if this character knows Disenchant,
    -- else "tradable"), or the player's own choice "all" / "tradable" / "off" (Disenchant.lua; older
    -- saved data: true / false).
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

-- This realm, and this character as "Full Name-Realm": keys of account-wide data per realm / per
-- character (the full name: see Compat.PlayerFullName).
function ns.RealmKey()
    return (GetNormalizedRealmName and GetNormalizedRealmName()) or (GetRealmName and GetRealmName()) or "?"
end

function ns.CharKey()
    return (ns.Compat.PlayerFullName() or "?") .. "-" .. ns.RealmKey()
end

function ns.Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99BagPlanner|r: " .. tostring(msg))
end

local function ApplyDefaults(target, defaults)
    for k, v in pairs(defaults) do
        if target[k] == nil then
            target[k] = type(v) == "table" and CopyTable(v) or v
        end
    end
    return target
end

-- Bag layout differs per client (Forever / Retail): see Compat.lua.
-- Carried bags are the only bags ever sold from; bank bags are only readable while the bank is open.
local CARRIED_BAGS = ns.Compat.CARRIED_BAGS
local BANK_BAGS = ns.Compat.BANK_BAGS
ns.CARRIED_BAGS = CARRIED_BAGS
ns.BANK_BAGS = BANK_BAGS

local isCarried = {}
for i = 1, #CARRIED_BAGS do isCarried[CARRIED_BAGS[i]] = true end
-- Is this bag one the player carries (not a bank bag)?
function ns.IsCarriedBag(bag) return bag ~= nil and isCarried[bag] == true end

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
-- Change notification (visuals, Baganator, list windows)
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
-- Mark sets
---------------------------------------------------------------------------
-- Four sets of marks per character, same rules (per GUID, persistent, one-shot):
--   ns.SellMarks        (ns.char.marks)      sold at the next vendor (Seller.lua)
--   ns.DisenchantMarks  (ns.char.deMarks)    disenchanted from the disenchant list (DisenchantList.lua)
--   ns.BankMarks        (ns.char.bankMarks)  put in the bank at the next bank visit (Depositor.lua)
--   ns.AuctionMarks     (ns.char.aucMarks)   listed on the auction house (Auctioneer.lua), or mailed there
-- An item instance is in at most one set: marking it in one removes it from the others.
-- Each set caches its count, so every hot path returns at once when the set is empty.

local MarkSet = {}
MarkSet.__index = MarkSet
local allSets = {}

-- validate(bag, slot, containerInfo) -> true, or false + reason. May be set later (Disenchant.lua).
local function NewMarkSet(kind, field, validate)
    local set = setmetatable({ kind = kind, field = field, validate = validate, count = 0 }, MarkSet)
    allSets[#allSets + 1] = set
    return set
end

-- Called once the saved variables are loaded. The table is kept (wiped, never replaced).
function MarkSet:Attach(char)
    self.marks = char[self.field]
    self:Recount()
end

function MarkSet:Recount()
    local n = 0
    if self.marks then for _ in pairs(self.marks) do n = n + 1 end end
    self.count = n
end

function MarkSet:Count() return self.count end
function MarkSet:HasMarks() return self.count > 0 end

function MarkSet:IsMarked(guid)
    return guid ~= nil and self.count > 0 and self.marks[guid] ~= nil
end

function MarkSet:IsSlotMarked(bag, slot)
    if self.count == 0 then return false end
    local guid = GetGUID(bag, slot)
    return guid ~= nil and self.marks[guid] ~= nil
end

-- One pass over the carried bags: { [guid] = bag * 1000 + slot } for this set's marks only.
function MarkSet:IndexInBags()
    local index = {}
    if self.count == 0 then return index end
    local marks = self.marks
    for i = 1, #CARRIED_BAGS do
        local bag = CARRIED_BAGS[i]
        for slot = 1, GetContainerNumSlots(bag) do
            local guid = GetGUID(bag, slot)
            if guid and marks[guid] then index[guid] = bag * 1000 + slot end
        end
    end
    return index
end

-- Marks the item in bag/slot (and unmarks it in every other set). Returns true, or false + reason.
-- auto: the mark is Auto-plan's (Planner.lua), not the player's. by: the name of the addon that set it (API.lua).
function MarkSet:Mark(bag, slot, auto, by)
    if not self.marks then return false, "not loaded yet" end
    local guid = GetGUID(bag, slot)
    if not guid then return false, "could not identify that item" end
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if not info then return false, "empty slot" end
    if self.validate then
        local ok, reason = self.validate(bag, slot, info)
        if not ok then return false, reason end
    end
    for i = 1, #allSets do
        if allSets[i] ~= self then allSets[i]:Unmark(guid) end
    end
    if not self.marks[guid] then self.count = self.count + 1 end
    self.marks[guid] = {
        itemID = info.itemID,
        link = info.hyperlink,
        count = info.stackCount or 1,
        markedAt = time(),
        auto = auto or nil,
        by = by or nil,
    }
    ns.FireMarksChanged()
    return true
end

-- Puts back a mark entry removed earlier (Planner.lua's Undo), unmarking the item in the other sets.
-- The caller checked that the item is still in the bags.
function MarkSet:Restore(guid, entry)
    if not (self.marks and guid and type(entry) == "table") then return false end
    for i = 1, #allSets do
        if allSets[i] ~= self then allSets[i]:Unmark(guid) end
    end
    if not self.marks[guid] then self.count = self.count + 1 end
    self.marks[guid] = entry
    ns.FireMarksChanged()
    return true
end

function MarkSet:Unmark(guid)
    if self.marks and guid and self.marks[guid] then
        self.marks[guid] = nil
        self.count = self.count - 1
        ns.FireMarksChanged()
        return true
    end
    return false
end

-- The player removes a mark (key, list window). Removing one of Auto-plan's marks tells it to leave
-- that item alone from now on.
function MarkSet:UnmarkByUser(guid)
    local mark = self.marks and guid and self.marks[guid]
    if mark and mark.auto and ns.char then ns.char.planSkip[guid] = time() end
    return self:Unmark(guid)
end

function MarkSet:UnmarkAll()
    if not self.marks then return end
    wipe(self.marks)
    self.count = 0
    ns.FireMarksChanged()
end

-- Toggles the mark on bag/slot. Returns newState (true = marked), or nil + reason.
function MarkSet:Toggle(bag, slot)
    local guid = GetGUID(bag, slot)
    if not guid then return nil, "could not identify that item" end
    if self:IsMarked(guid) then
        self:UnmarkByUser(guid)
        return false
    end
    local ok, reason = self:Mark(bag, slot)
    if not ok then return nil, reason end
    return true
end

-- Drops marks whose GUID is not in `present`. Returns the number removed (no change event).
function MarkSet:PruneMissing(present)
    if self.count == 0 then return 0 end
    local removed = 0
    for guid in pairs(self.marks) do
        if not present[guid] then
            self.marks[guid] = nil
            removed = removed + 1
        end
    end
    if removed > 0 then self:Recount() end
    return removed
end

local function CanSell(_, _, info)
    if info.hasNoValue then
        return false, (info.hyperlink or "That item") .. " has no vendor value and cannot be sold"
    end
    return true
end

-- Only items you carry can be marked for the bank (one in the bank is there already).
local function CanDeposit(bag, _, info)
    if not isCarried[bag] then
        return false, (info.hyperlink or "That item") .. " is already in your bank"
    end
    return true
end

local SellMarks = NewMarkSet("sell", "marks", CanSell)
local DisenchantMarks = NewMarkSet("disenchant", "deMarks") -- validate: ns.CheckDisenchantable
local BankMarks = NewMarkSet("bank", "bankMarks", CanDeposit)
local AuctionMarks = NewMarkSet("auction", "aucMarks") -- validate: ns.CheckAuctionable
ns.SellMarks, ns.DisenchantMarks, ns.BankMarks = SellMarks, DisenchantMarks, BankMarks
VP.SellMarks, VP.DisenchantMarks, VP.BankMarks = SellMarks, DisenchantMarks, BankMarks
ns.AuctionMarks, VP.AuctionMarks = AuctionMarks, AuctionMarks

-- "sell", "bank", "auction", "disenchant" or nil for bag/slot, with one GUID lookup (bag overlays).
-- includeDisenchant = false ignores disenchant marks (disenchant planning is off).
function ns.GetSlotMark(bag, slot, includeDisenchant)
    local de = includeDisenchant and DisenchantMarks.count > 0
    if SellMarks.count == 0 and BankMarks.count == 0 and AuctionMarks.count == 0 and not de then return nil end
    local guid = GetGUID(bag, slot)
    if not guid then return nil end
    if SellMarks.count > 0 and SellMarks.marks[guid] then return "sell" end
    if BankMarks.count > 0 and BankMarks.marks[guid] then return "bank" end
    if AuctionMarks.count > 0 and AuctionMarks.marks[guid] then return "auction" end
    if de and DisenchantMarks.marks[guid] then return "disenchant" end
    return nil
end

---------------------------------------------------------------------------
-- Mark API (sell marks; the original public API, used by Seller.lua and the sell list)
---------------------------------------------------------------------------

function VP:Count() return SellMarks.count end
function VP:HasMarks() return SellMarks.count > 0 end
function VP:IsMarked(guid) return SellMarks:IsMarked(guid) end
function VP:IsSlotMarked(bag, slot) return SellMarks:IsSlotMarked(bag, slot) end
function VP:IndexMarkedInBags() return SellMarks:IndexInBags() end
function VP:Mark(bag, slot) return SellMarks:Mark(bag, slot) end
function VP:Unmark(guid) return SellMarks:Unmark(guid) end
function VP:UnmarkAll() SellMarks:UnmarkAll() end
function VP:Toggle(bag, slot) return SellMarks:Toggle(bag, slot) end

-- Unmarks everything on this character: every set.
function VP:ClearAll()
    for i = 1, #allSets do allSets[i]:UnmarkAll() end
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

-- Removes marks (every set) whose item is no longer in your bags (or bank, if it is open).
-- Returns number removed.
function VP:Prune()
    local any = 0
    for i = 1, #allSets do any = any + allSets[i].count end
    if any == 0 then return 0 end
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
    for i = 1, #allSets do removed = removed + allSets[i]:PruneMissing(present) end
    if removed > 0 then ns.FireMarksChanged() end
    return removed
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

---------------------------------------------------------------------------
-- Renamed from VendorPlanner
---------------------------------------------------------------------------
-- WoW keeps saved variables per addon folder, so BagPlanner can't see VendorPlanner's files. The
-- download therefore also ships a "VendorPlanner" stub folder (Legacy/VendorPlanner, moved to the top
-- level by .pkgmeta): no code, it only keeps loading the old saved variables, before us (OptionalDeps).
-- Installing it also replaces the old addon's TOC, so the old code can't run any more.
-- The old data is taken over once (per account, and per character at each character's first login),
-- then emptied, so the stub's files shrink to nothing.

local OLD_NAME = "VendorPlanner"
local GetAddOnMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
local IsAddOnLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
local DisableAddOn = (C_AddOns and C_AddOns.DisableAddOn) or DisableAddOn

-- Adds the old marks this character's data doesn't have yet. Needed when BagPlanner already ran once
-- without the stub (disabled or missing), so new data exists next to the old. Marks are keyed by GUID,
-- so nothing clashes; an item already marked in any set keeps its current mark.
local MARK_FIELDS = { "marks", "deMarks", "bankMarks", "aucMarks" }
local function IsMarkedIn(char, guid)
    for _, field in ipairs(MARK_FIELDS) do
        local marks = char[field]
        if type(marks) == "table" and marks[guid] then return true end
    end
    return false
end

local function MergeOldMarks(into, from)
    for _, field in ipairs(MARK_FIELDS) do
        if type(from[field]) == "table" then
            if type(into[field]) ~= "table" then into[field] = {} end
            for guid, entry in pairs(from[field]) do
                if not IsMarkedIn(into, guid) then into[field][guid] = entry end
            end
        end
    end
end

local function ImportOldName()
    local oldDB, oldCharDB = VendorPlannerDB, VendorPlannerCharDB
    VendorPlannerDB, VendorPlannerCharDB = nil, nil -- written back empty at logout
    if type(oldDB) == "table" and BagPlannerDB == nil then
        BagPlannerDB = oldDB
        ns.importedOldName = true
    end
    -- (Old account settings next to existing BagPlanner ones are dropped: the current ones are newer.)
    if type(oldCharDB) == "table" then
        if BagPlannerCharDB == nil then
            BagPlannerCharDB = oldCharDB
        elseif type(BagPlannerCharDB) == "table" then
            MergeOldMarks(BagPlannerCharDB, oldCharDB)
        end
    end
end

-- The old, full addon still loaded next to us (a manual install that kept its folder): everything ran
-- twice this session. Turn it off for THIS character only. The enabled state is stored per folder name,
-- so turning it off for everyone would also switch off the stub later, and the other characters'
-- marks (in their own VendorPlanner files) would never come over. Each character imports, then turns
-- the old addon off for itself, at its first login.
local function DisableOldAddon()
    if not (DisableAddOn and IsAddOnLoaded and IsAddOnLoaded(OLD_NAME) and GetAddOnMetadata)
        or GetAddOnMetadata(OLD_NAME, "X-BagPlanner-Stub") then
        return false
    end
    local character = UnitName("player")
    if not character then return false end
    DisableAddOn(OLD_NAME, character)
    return true
end

ns.RegisterEvent("PLAYER_LOGIN", function()
    if DisableOldAddon() then
        ns.Print("The old VendorPlanner addon is still installed next to BagPlanner, so everything ran "
            .. "twice this session. It is now turned off for this character: type /reload. (Installing the "
            .. "complete BagPlanner download replaces it with a small helper that keeps your old data.)")
    elseif ns.importedOldName then
        ns.Print("VendorPlanner is now called BagPlanner. Your marks and settings came along; /bplan settings "
            .. "opens the settings.")
    end
end)

ns.RegisterEvent("ADDON_LOADED", function(_, name)
    if name ~= ADDON then return end
    events:UnregisterEvent("ADDON_LOADED")
    ImportOldName()
    ns.isNewInstall = BagPlannerDB == nil -- no "what's new" on a first install
    BagPlannerDB = ApplyDefaults(BagPlannerDB or {}, ns.DEFAULTS)
    -- showWhatsNew was off by default at first, and that "off" is saved for everyone who has the addon.
    -- Turn it on once; a player who turns it off after this keeps it off.
    if not BagPlannerDB.whatsNewTurnedOn then BagPlannerDB.whatsNewTurnedOn, BagPlannerDB.showWhatsNew = true, true end
    -- One-time: move pre-release installs off the old default (ALT-J) and off mouse buttons, which
    -- cannot work over bag slots.
    BagPlannerDB.deListWindow = nil -- the disenchant list became a tab of the list window
    -- Dev builds only (never released): the apply-advice button that became Auto-plan.
    BagPlannerDB.autoPlanButton, BagPlannerDB.autoPlanSkipAH, BagPlannerDB.autoPlanAHPercent = nil, nil, nil
    if not BagPlannerDB.keyMigrated then
        local key = BagPlannerDB.keybind
        if key == "ALT-J" or (key and key:find("BUTTON%d")) then BagPlannerDB.keybind = ns.DEFAULTS.keybind end
        BagPlannerDB.keyMigrated = true
    end
    -- Installs from before disenchant / bank / auction planning may already use X, N or G for another
    -- BagPlanner key: the newer key gets no default then (the keys must all differ).
    if BagPlannerDB.deKeybind == BagPlannerDB.keybind then BagPlannerDB.deKeybind = "" end
    local bankKey = BagPlannerDB.bankKeybind
    if bankKey ~= "" and (bankKey == BagPlannerDB.keybind or bankKey == BagPlannerDB.deKeybind) then
        BagPlannerDB.bankKeybind = ""
    end
    local ahKey = BagPlannerDB.ahKeybind
    if ahKey ~= "" and (ahKey == BagPlannerDB.keybind or ahKey == BagPlannerDB.deKeybind
        or ahKey == BagPlannerDB.bankKeybind) then
        BagPlannerDB.ahKeybind = ""
    end
    BagPlannerCharDB = ApplyDefaults(BagPlannerCharDB or {}, ns.CHAR_DEFAULTS)
    ns.db = BagPlannerDB
    ns.char = BagPlannerCharDB
    for i = 1, #allSets do allSets[i]:Attach(ns.char) end
    if ns.OnLoaded then ns.OnLoaded() end
    ns.FireMarksChanged()
end)

ns.RegisterEvent("BANKFRAME_OPENED", function() ns.bankOpen = true end)
ns.RegisterEvent("BANKFRAME_CLOSED", function() ns.bankOpen = false end)

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------

function ns.RunCommand(msg)
    msg = strtrim(msg or "")
    local cmd = strlower(msg)
    local word, rest = msg:match("^(%S+)%s*(.-)$")
    if word and strlower(word) == "mailto" then -- keeps the name's case
        if rest ~= "" then ns.SetDisenchanter(rest) end
        local name = ns.GetDisenchanter()
        ns.Print(name and ("Items marked for disenchanting are mailed to %s. ('/bplan mailto none' clears it.)"):format(name)
            or "No disenchanter set on this realm. Type /bplan mailto Name.")
        return
    end
    if word and strlower(word) == "ahto" then
        if rest ~= "" then ns.SetAuctioneer(rest) end
        local name = ns.GetAuctioneer()
        ns.Print(name and ("Items marked for the auction house can be mailed to %s. ('/bplan ahto none' clears it.)"):format(name)
            or "No auction character set on this realm. Type /bplan ahto Name.")
        return
    end
    if cmd == "settings" or cmd == "config" or cmd == "options" then
        if ns.OpenSettings then ns.OpenSettings() end
    elseif cmd == "" or cmd == "window" or cmd == "show" then
        if ns.ToggleListWindow then ns.ToggleListWindow() end
    elseif cmd == "vendor" or cmd == "selllist" then
        if ns.ToggleSellList then ns.ToggleSellList() end
    elseif cmd == "de" or cmd == "disenchant" then
        if ns.ToggleDisenchantList then ns.ToggleDisenchantList() end
    elseif cmd == "bank" or cmd == "banklist" then
        if ns.ToggleBankList then ns.ToggleBankList() end
    elseif cmd == "auction" or cmd == "auctions" or cmd == "ah" then
        if ns.ToggleAuctionList then ns.ToggleAuctionList() end
    elseif cmd == "changelog" or cmd == "whatsnew" or cmd == "news" or cmd == "changes" then
        if ns.ToggleChangelog then ns.ToggleChangelog() end
    elseif cmd == "kofi" or cmd == "ko-fi" then
        ns.ShowSupport()
    elseif cmd == "sell" then
        if ns.Seller and ns.Seller:IsMerchantOpen() then ns.Seller:Start(true)
        else ns.Print("Open a vendor first.") end
    elseif cmd == "deposit" then
        if ns.Depositor then ns.Depositor:Start(true) end
    elseif cmd == "mail" then
        if ns.Mailer then ns.Mailer:StartAll() end
    elseif cmd == "plan" or cmd == "autoplan" then
        if ns.TogglePlanList then ns.TogglePlanList() end
    elseif cmd == "plan apply" or cmd == "apply" then
        if ns.Plan then ns.Plan.Apply() end
    elseif cmd == "plan undo" or cmd == "undo" then
        if ns.Plan then ns.Plan.Undo() end
    elseif cmd == "prune" or cmd == "prune force" then
        if not ns.bankOpen and cmd ~= "prune force" then
            ns.Print("Open your bank first so marks on banked items are kept, or use '/bplan prune force'.")
            return
        end
        local removed = VP:Prune()
        ns.Print(("Removed %d mark(s) for items no longer in your bags%s."):format(removed,
            ns.bankOpen and " or bank" or ""))
    elseif cmd == "clear" then
        VP:ClearAll()
        ns.Print("All marks cleared.")
    else
        ns.Print("Commands: /bplan [window] | settings | vendor | auction | disenchant | bank | changelog | plan | plan apply | plan undo | sell | deposit | mail | mailto Name | ahto Name | prune | clear | kofi")
        ns.Print(("Running on WoW %s (interface %d)."):format(ns.Compat.flavor, ns.Compat.interface))
    end
end

SLASH_BAGPLANNER1 = "/bagplanner"
SLASH_BAGPLANNER2 = "/bplan"
SlashCmdList.BAGPLANNER = ns.RunCommand
