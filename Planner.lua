-- BagPlanner: Planner (Auto-plan)
-- Decides, for every item in the carried bags, whether to auction it, sell it, disenchant it or keep it,
-- from the player's rules. PlanList.lua shows the plan (the Auto-plan tab); Plan.Apply() makes the marks match.
--
-- The rules are ONE table, ns.PLAN_RULES: the settings page "Auto-plan" (Settings.lua) and the tab's
-- Rules view (PlanList.lua) are both drawn from it. A new rule = an entry there + a DEFAULTS value
-- (Core.lua) + its use in Decide below.
--
-- The planner owns its marks (mark entry auto = true): Apply adds the planned ones and removes its own
-- marks that the rules no longer want. Marks the player made are never touched. Plan.Undo() takes the
-- last Apply back (this session).
--
-- Leaving an item out of the plan, three reaches (right-click on the tab):
--   skip for now     this item instance, until logout / reload (sessionSkip, not saved): the item
--                    keeps its planned action, flagged skipped (the tab's unticked rows), and Apply
--                    leaves it alone
--   keep this one    this item instance, on this character, until planned again (char.planSkip;
--                    also set when the player removes one of Auto-plan's marks)
--   always keep      every copy of the item, on all characters (db.planKeepList)
-- Each removes Auto-plan's marks on what it covers at once, so a pending sale can't go through.
--
-- For each item the first step that decides wins:
--   1. always kept: items you marked yourself, your keep list (item types, all characters), your
--      hearthstone and profession tools (built-in list, can be overridden), items you kept one by one,
--      quest items, keys, ammo, bags, mounts / pets / toys, shirts and tabards, Legendary+,
--      no vendor value, item data not loaded yet
--   2. keep rules: equipment sets, items you can open, materials your professions use, possible
--      upgrades (gear)
--   3. the item's category: junk, gear, materials, consumables, recipes, other (each on/off, a max
--      quality, the auction house check: a percentage of what the item earns otherwise AND a
--      minimum profit, after the auction house's cut). Reached: marked for the auction house, or kept
--      with planAuction off. With planSellVendor off, what would be sold is kept.
-- Auctioneer.lua asks the same check (Plan.AuctionVerdict) with the real price before it lists an item.
--
-- Materials your professions use are learned from the profession windows (Compat.ProfessionWindow),
-- stored account-wide per character (db.planReagents), so an alt can keep what its main crafts with.
--
-- No frames. Events: PLAYER_LOGIN (old skip entries and stale auto marks dropped), MERCHANT_SHOW (does
-- nothing unless planOnVendor is on), the profession windows' show / update / close (a read only
-- while one is open). Plans are only built on demand: the tab while shown, Apply, the vendor.

local _, ns = ...

local Plan = {}
ns.Plan = Plan

local floor = math.floor
local GetContainerNumSlots = C_Container.GetContainerNumSlots
local GetContainerItemInfo = C_Container.GetContainerItemInfo
local GetContainerItemID = C_Container.GetContainerItemID
local GetQuestInfo = C_Container.GetContainerItemQuestInfo
local GetSlotSetInfo = C_Container.GetContainerItemEquipmentSetInfo
local EquipmentSet = C_EquipmentSet
local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GetItemInfoInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
local GetDetailedItemLevelInfo = (C_Item and C_Item.GetDetailedItemLevelInfo) or GetDetailedItemLevelInfo
local RequestLoadItemDataByID = C_Item and C_Item.RequestLoadItemDataByID
local GetBagItemTooltip = C_TooltipInfo and C_TooltipInfo.GetBagItem
local GetToyInfo = C_ToyBox and C_ToyBox.GetToyInfo
local CoinText = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or GetCoinTextureString

-- The auction house keeps 5% of a sale (the faction auction house on Forever, every one on Retail).
local AH_CUT = 0.05

---------------------------------------------------------------------------
-- The rules (settings page + the tab's Rules view)
---------------------------------------------------------------------------
-- { section = title } starts a group. A rule: key (in ns.db, default in ns.DEFAULTS), type ("bool",
-- "quality", "number"), label (settings page, also what the Options search finds), short (the tab's
-- Rules view, where the section says the rest; default label), tooltip, parent (only applies while
-- that bool is on), min / max / step / unit (number: a whole number, unit = text shown after it),
-- joins (another rule's key: the tab's Rules view puts this box on that rule's row, after its box;
-- the settings page keeps a row for each).

local GOLD_ICON = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t"
local SILVER_ICON = "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t"
ns.GOLD_ICON, ns.SILVER_ICON = GOLD_ICON, SILVER_ICON
ns.COPPER_ICON = "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t"

local QUALITY_NAMES = { [0] = "Poor", "Common", "Uncommon", "Rare", "Epic" }
ns.PLAN_QUALITY_NAMES = QUALITY_NAMES
ns.PLAN_QUALITY_MIN, ns.PLAN_QUALITY_MAX = 1, 4

-- "Rare" in the Rare color.
function ns.PlanQualityText(q)
    local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    return (color and color.hex or "|cffffffff") .. (QUALITY_NAMES[q] or "?") .. "|r"
end

ns.PLAN_RULES = {
    { section = "What to plan" },
    { key = "planSellVendor", type = "bool", label = "Sell to vendors", short = "Sell to vendors",
        tooltip = "Mark items for sale at your next vendor. Turn this off to keep everything that would go to a "
            .. "vendor: the plan then only uses the auction house and disenchanting." },
    { key = "planJunk", type = "bool", label = "Plan junk (grey items)", short = "Junk (grey items)",
        tooltip = "Sell grey items." },
    { key = "planGear", type = "bool", label = "Plan gear (weapons and armor)", short = "Gear (weapons and armor)",
        tooltip = "Sell or disenchant gear, whichever earns more (the vendor-or-disenchant advice), or auction "
            .. "it when that pays well enough (see Auction house). With disenchant planning off or without "
            .. "Auctionator, gear is sold." },
    { key = "planGearMaxQuality", type = "quality", parent = "planGear", label = "Plan gear up to", short = "Up to",
        tooltip = "Better gear than this is kept." },
    { key = "planMaterials", type = "bool", label = "Plan materials (trade goods, reagents, gems)",
        short = "Materials (trade goods, reagents, gems)",
        tooltip = "Sell materials the auction house doesn't pay well for (see Auction house)." },
    { key = "planMaterialsMaxQuality", type = "quality", parent = "planMaterials", label = "Plan materials up to",
        short = "Up to", tooltip = "Better materials than this are kept." },
    { key = "planConsumables", type = "bool", label = "Plan consumables (food, drinks, potions)",
        short = "Consumables (food, drinks, potions)", tooltip = "Sell consumables." },
    { key = "planConsumablesOutleveled", type = "bool", parent = "planConsumables",
        label = "Only consumables 10+ levels below you", short = "Only ones 10+ levels below you",
        tooltip = "Only sell consumables whose required level is at least 10 below yours." },
    { key = "planRecipes", type = "bool", label = "Plan recipes", short = "Recipes", tooltip = "Sell recipes." },
    { key = "planRecipesKnownOnly", type = "bool", parent = "planRecipes", label = "Only recipes you already know",
        short = "Only ones you already know", tooltip = "Only sell recipes this character has already learned." },
    { key = "planOther", type = "bool", label = "Plan other items", short = "Other items",
        tooltip = "Everything else that isn't always kept (miscellaneous items and odds and ends): sell the "
            .. "ones the auction house doesn't pay well for." },
    { key = "planOtherMaxQuality", type = "quality", parent = "planOther", label = "Plan other items up to",
        short = "Up to", tooltip = "Better items than this are kept." },

    { section = "Keep" },
    { key = "planKeepSets", type = "bool", label = "Keep items in an equipment set", short = "Items in an equipment set",
        tooltip = "Never plan an item that is in one of your Equipment Manager sets (nor other copies of it)." },
    { key = "planKeepUpgrades", type = "bool", label = "Keep possible upgrades", short = "Possible upgrades",
        tooltip = "Keep gear you can wear now with a higher item level than what you have equipped in that slot. "
            .. "Armor lighter than what you wear there doesn't count: in mail, a cloth or leather piece is no upgrade." },
    { key = "planKeepOpenable", type = "bool", label = "Keep items you can open (clams, lockboxes, bags of loot)",
        short = "Items you can open (clams, lockboxes, loot)",
        tooltip = "Never plan an item that still holds something: open it first. Locked boxes are kept too "
            .. "(a rogue can pick them open)." },
    { key = "planKeepProfMats", type = "bool", label = "Keep materials your professions use",
        short = "Materials your professions use",
        tooltip = "Keep items a recipe you know needs (thread, cloth, herbs, vials...). BagPlanner learns your "
            .. "recipes when you open a profession window: open each of your professions once, and again after "
            .. "learning new recipes." },
    { key = "planKeepProfMatsAlts", type = "bool", parent = "planKeepProfMats",
        label = "Also materials my other characters' professions use", short = "Also for my other characters (this realm)",
        tooltip = "Also keep what the professions of your other characters on this realm use, so you can mail "
            .. "it to them. Each of them must have opened its profession windows once with BagPlanner." },

    { section = "Auction house" },
    { key = "planCheckAH", type = "bool", label = "Compare with the auction house",
        short = "Compare with the auction house",
        tooltip = "Look for items the auction house pays well for: its price (after the auction house's 5% cut) "
            .. "must reach the percentage AND earn the minimum profit below. Compared with a vendor's price; for "
            .. "gear, with whatever pays more, a vendor or disenchanting. Uses Auctionator's latest scan. "
            .. "Soulbound items can't be auctioned, so they are never compared.\n\nThe Auctions tab uses the same "
            .. "two limits with the real price, right before it lists an item." },
    { key = "planAuction", type = "bool", parent = "planCheckAH", label = "Mark items worth more there for the auction house",
        short = "Mark them for the auction house",
        tooltip = "Items the auction house pays well enough for are marked for it: the Auctions tab lists them "
            .. "when you are there, or mails them to your auction character. When off, they are only kept." },
    { key = "planAHPercent", type = "number", unit = "%", parent = "planCheckAH", min = 100, max = 1000, step = 10,
        label = "Worth more from (% of vendor price)", short = "From (% of vendor price)",
        tooltip = "An item whose auction price, after the 5% cut, is at least this percentage of its vendor "
            .. "price goes to the auction house (if it also earns the minimum profit). 200% = the auction house pays twice what "
            .. "a vendor does. For gear that disenchants for more than a vendor pays, the disenchant value "
            .. "counts instead." },
    { key = "planAHMinProfitGold", type = "number", unit = GOLD_ICON, parent = "planCheckAH", min = 0, max = 1000,
        step = 1, label = "Minimum auction house profit (gold)", short = "And earns at least",
        tooltip = "Only use the auction house for an item when it earns at least this much more there, after "
            .. "the 5% cut (gold and silver together, for the whole stack), than at a vendor, or for gear, than "
            .. "the better of a vendor and disenchanting. Smaller gains are sold or disenchanted: not worth the "
            .. "trip. 0 gold 0 silver = no minimum." },
    { key = "planAHMinProfitSilver", type = "number", unit = SILVER_ICON, parent = "planCheckAH", min = 0, max = 99,
        step = 1, joins = "planAHMinProfitGold", label = "Minimum auction house profit (silver)",
        tooltip = "The silver part of the minimum profit (see the gold row): an item goes to the "
            .. "auction house only when it earns at least that much more there." },
    { key = "planSellNoPrice", type = "bool", parent = "planCheckAH",
        label = "Sell materials and other items without an auction price", short = "Sell items without a price",
        tooltip = "Materials and other items Auctionator has no price for are kept by default (you may be "
            .. "able to auction them). Turn this on to sell them. Without Auctionator, every item has no price." },

    { section = "Automation" },
    { key = "planOnVendor", type = "bool", label = "Auto-plan my bags when I open a vendor",
        short = "Plan my bags when I open a vendor",
        tooltip = "Apply the plan by itself each time you talk to a vendor, then sell (with auto-sell on). "
            .. "Fully hands-off: check the Auto-plan tab now and then." },
    { key = "planVendorMaxGold", type = "number", unit = GOLD_ICON, parent = "planOnVendor", min = 0, max = 1000,
        step = 1, label = "At a vendor, only plan items worth up to (gold)", short = "Only items worth up to",
        tooltip = "Hands-off selling doesn't ask, and a vendor's buyback only holds your last 12 items. Items "
            .. "(whole stacks) worth more than this (gold and silver together) aren't planned at the vendor: "
            .. "they wait for you on the Auto-plan tab. 0 gold 0 silver = no limit." },
    { key = "planVendorMaxSilver", type = "number", unit = SILVER_ICON, parent = "planOnVendor", min = 0, max = 99,
        step = 1, joins = "planVendorMaxGold", label = "At a vendor, only plan items worth up to (silver)",
        tooltip = "The silver part of the limit (see the gold row)." },
}

-- A rule changed (settings page or the tab): the tab shows the new plan.
function ns.OnPlanRulesChanged()
    if ns.ListWindow then ns.ListWindow:QueueRefresh() end
end

-- Copper from a gold + a silver rule.
local function Money(db, goldKey, silverKey)
    return (tonumber(db[goldKey]) or 0) * 10000 + (tonumber(db[silverKey]) or 0) * 100
end

---------------------------------------------------------------------------
-- Session state
---------------------------------------------------------------------------

local sessionSkip = {}   -- [guid] = true: "skip for now" (until logout / reload)
local openableCache = {} -- [guid] = "open" / "locked" / false: what the item's tooltip said
local lastApply          -- for Undo: { added = { [guid] = { kind, prevKind, prevEntry } }, removed = { [guid] = { kind, entry } } }

---------------------------------------------------------------------------
-- Always kept
---------------------------------------------------------------------------

-- Hearthstone and profession tools (Classic item IDs; Retail tools are their own item class). The
-- player can plan one anyway (keep list = false).
local BUILTIN_KEEP = {
    [6948] = true,  -- Hearthstone
    [2901] = true,  -- Mining Pick
    [7005] = true,  -- Skinning Knife
    [5956] = true,  -- Blacksmith Hammer
    [6219] = true,  -- Arclight Spanner
    [10498] = true, -- Gyromatic Micro-Adjustor
    [9149] = true,  -- Philosopher's Stone
    [4471] = true,  -- Flint and Tinder
    [6218] = true, [6339] = true, [11130] = true, [11145] = true, [16207] = true, -- Runed enchanting rods
    [6256] = true, [6365] = true, [6366] = true, [6367] = true, [12225] = true, [19022] = true,
    [19970] = true, -- fishing poles
    [6265] = true,  -- Soul Shard
}

local CLASS = Enum.ItemClass or {}
local C_CONSUMABLE = CLASS.Consumable or 0
local C_WEAPON = CLASS.Weapon or 2
local C_ARMOR = CLASS.Armor or 4
local C_RECIPE = CLASS.Recipe or 9
local C_MISC = CLASS.Miscellaneous or 15

-- Item classes that are always kept, with the reason shown.
local KEEP_CLASS = {
    [CLASS.Container or 1] = "bag",
    [CLASS.Projectile or 6] = "ammo",
    [CLASS.Quiver or 11] = "quiver",
    [CLASS.Questitem or 12] = "quest item",
    [CLASS.Key or 13] = "key",
    [CLASS.Glyph or 16] = "glyph",
    [CLASS.Battlepet or 17] = "pet",
    [CLASS.WoWToken or 18] = "token",
    [CLASS.Profession or 19] = "profession tool",
}
local MISC = Enum.ItemMiscellaneousSubclass or {}
local KEEP_MISC = {
    [MISC.CompanionPet or 2] = "pet",
    [MISC.Holiday or 3] = "holiday item",
    [MISC.Mount or 5] = "mount",
    [MISC.MountEquipment or 6] = "mount item",
}
local KEEP_EQUIP_LOC = { INVTYPE_BODY = "shirt", INVTYPE_TABARD = "tabard" }

local MATERIAL_CLASS = {
    [CLASS.Gem or 3] = true, [CLASS.Reagent or 5] = true,
    [CLASS.Tradegoods or 7] = true, [CLASS.ItemEnhancement or 8] = true,
}

local function IsToy(itemID)
    if not GetToyInfo then return false end
    local ok, toy = pcall(GetToyInfo, itemID)
    return ok and toy ~= nil
end

local function IsQuestItem(bag, slot)
    if not GetQuestInfo then return false end
    local ok, q = pcall(GetQuestInfo, bag, slot)
    return ok and type(q) == "table" and (q.isQuestItem or q.questID) and true or false
end

-- Is this item kept by the keep list / the built-in list? Returns the reason or nil.
local function KeepListReason(itemID)
    local entry = ns.db.planKeepList[itemID]
    if entry == true then return "on your keep list" end
    if entry ~= false and BUILTIN_KEEP[itemID] then return "always kept (tool)" end
    return nil
end

---------------------------------------------------------------------------
-- Keep rules
---------------------------------------------------------------------------

-- { [itemID] = true } for every item in any equipment set. The sets store item IDs per inventory
-- slot (0 = empty, 1 = ignored slot), so this protects every copy of such an item: the safe side.
local function EquipmentSetItemIDs()
    local ids = {}
    if not (EquipmentSet and EquipmentSet.GetEquipmentSetIDs and EquipmentSet.GetItemIDs) then return ids end
    local ok, setIDs = pcall(EquipmentSet.GetEquipmentSetIDs)
    if not (ok and type(setIDs) == "table") then return ids end
    for _, setID in pairs(setIDs) do
        local okItems, items = pcall(EquipmentSet.GetItemIDs, setID)
        if okItems and type(items) == "table" then
            for _, itemID in pairs(items) do -- pairs: the list can have holes
                if type(itemID) == "number" and itemID > 1 then ids[itemID] = true end
            end
        end
    end
    return ids
end

local function InEquipmentSet(bag, slot, itemID, setItemIDs)
    if setItemIDs[itemID] then return true end
    if GetSlotSetInfo then
        local ok, inSet = pcall(GetSlotSetInfo, bag, slot)
        if ok and inSet then return true end
    end
    return false
end

-- Items you can open. The container info says when an item holds loot; a locked box only says so on
-- its tooltip ("Locked"), as do some openable items ("<Right Click to Open>"). An item's answer
-- doesn't change while it exists (a picked box only goes from locked to openable: kept either way),
-- so the tooltip is read once per item instance. Returns "open", "locked" or false.
local OPEN_LINES = {}
if type(ITEM_OPENABLE) == "string" and ITEM_OPENABLE ~= "" then OPEN_LINES[ITEM_OPENABLE] = "open" end
if type(LOCKED) == "string" and LOCKED ~= "" then OPEN_LINES[LOCKED] = "locked" end

local function Openable(e, info)
    if info.hasLoot then return "open" end
    local cached = openableCache[e.guid]
    if cached ~= nil then return cached end
    if not GetBagItemTooltip then return false end
    local data = GetBagItemTooltip(e.bag, e.slot)
    if not (data and data.lines) then return false end -- no tooltip data yet: ask again next time
    local found = false
    for _, line in ipairs(data.lines) do
        found = line.leftText and OPEN_LINES[line.leftText] or false
        if found then break end
    end
    openableCache[e.guid] = found
    return found
end

-- Inventory slots an equip location goes into.
local EQUIP_SLOTS = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 },
    INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 },
    INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 }, INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 },
    INVTYPE_CLOAK = { 15 }, INVTYPE_WEAPON = { 16, 17 }, INVTYPE_2HWEAPON = { 16 },
    INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_SHIELD = { 17 },
    INVTYPE_HOLDABLE = { 17 }, INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 },
    INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 },
}

local ARMOR_SUB = Enum.ItemArmorSubclass or {}
local ARMOR_CLOTH, ARMOR_PLATE = ARMOR_SUB.Cloth or 1, ARMOR_SUB.Plate or 4

-- The armor type as a weight, 1 (cloth) .. 4 (plate), or nil: not body armor (rings, necks,
-- trinkets, shields, relics are "miscellaneous" or their own subclass and have no weight). Cloaks are
-- cloth for every class, so they never count.
local function ArmorWeight(link, equipLoc)
    if equipLoc == "INVTYPE_CLOAK" then return nil end
    local _, _, _, _, _, classID, subClassID = GetItemInfoInstant(link)
    if classID == C_ARMOR and type(subClassID) == "number" and subClassID >= ARMOR_CLOTH and subClassID <= ARMOR_PLATE then
        return subClassID
    end
    return nil
end

local function IsRed(c)
    return c ~= nil and type(c.r) == "number" and c.r > 0.95 and c.g < 0.2 and c.b < 0.2
end

-- Can this character wear the item now? The item tooltip shows what it can't (armor or weapon type,
-- class, level) in red. Unknown = yes: the safe side (the item is kept).
local function CanWear(bag, slot)
    if not GetBagItemTooltip then return true end
    local data = GetBagItemTooltip(bag, slot)
    if not (data and data.lines) then return true end
    for _, line in ipairs(data.lines) do
        if IsRed(line.leftColor) or IsRed(line.rightColor) then return false end
    end
    return true
end

-- Item level of the item, and of the lowest one equipped where it would go (0 = a slot is empty),
-- when it is a possible upgrade; else nil. A slot whose equipped piece is heavier armor than this one
-- doesn't count (a warrior in mail can wear cloth, but it is no upgrade).
local function PossibleUpgrade(bag, slot, link, equipLoc)
    local slots = EQUIP_SLOTS[equipLoc]
    local level = slots and GetDetailedItemLevelInfo and GetDetailedItemLevelInfo(link)
    if not level then return nil end
    local weight = ArmorWeight(link, equipLoc)
    local lowest
    for _, invSlot in ipairs(slots) do
        local worn = GetInventoryItemLink("player", invSlot)
        local wornWeight = weight and worn and ArmorWeight(worn, equipLoc)
        if not (wornWeight and weight < wornWeight) then
            local wornLevel = worn and GetDetailedItemLevelInfo(worn) or 0
            if not lowest or wornLevel < lowest then lowest = wornLevel end
        end
    end
    if not lowest or level <= lowest or not CanWear(bag, slot) then return nil end
    return level, lowest
end

---------------------------------------------------------------------------
-- Materials your professions use
---------------------------------------------------------------------------

-- { [itemID] = "your Tailoring" / "Name's Tailoring" } for the plan: this character's professions,
-- plus (rule) those of the other characters on this realm. nil when the rule is off.
local function ProfessionMaterials(db)
    if not db.planKeepProfMats then return nil end
    local all, me = db.planReagents, ns.CharKey()
    local realmSuffix = "-" .. ns.RealmKey()
    local map = {}
    local function Add(data, who)
        if type(data) ~= "table" then return end
        for profession, items in pairs(data) do
            if type(items) == "table" then
                local label = who and (who .. "'s " .. profession) or ("your " .. profession)
                for itemID in pairs(items) do
                    if not map[itemID] then map[itemID] = label end
                end
            end
        end
    end
    Add(all[me], nil) -- first, so this character's own professions name the material
    if db.planKeepProfMatsAlts then
        for key, data in pairs(all) do
            if key ~= me and key:sub(-#realmSuffix) == realmSuffix then
                Add(data, key:sub(1, -#realmSuffix - 1))
            end
        end
    end
    return map
end

-- What was learned, for the Rules view: this character's profession names (sorted), and the number of
-- other characters on this realm with professions learned.
function Plan.ProfessionSummary()
    local names, others = {}, 0
    local db = ns.db
    if not db then return names, others end
    local me = ns.CharKey()
    local realmSuffix = "-" .. ns.RealmKey()
    for key, data in pairs(db.planReagents) do
        if key == me then
            for profession in pairs(data) do names[#names + 1] = profession end
        elseif key:sub(-#realmSuffix) == realmSuffix and next(data) then
            others = others + 1
        end
    end
    table.sort(names)
    return names, others
end

-- Forgets what this character's professions use (to learn it again: open the profession windows).
function Plan.ForgetProfessions()
    if not ns.db then return end
    ns.db.planReagents[ns.CharKey()] = nil
    ns.OnPlanRulesChanged()
end

---------------------------------------------------------------------------
-- Deciding
---------------------------------------------------------------------------

local MARK_WORDS = { sell = "for sale", disenchant = "for disenchanting", bank = "for the bank",
    auction = "for the auction house" }
local AH_GROUP = "worth more on the auction house" -- the Kept group of every "AH n%" item

-- Does this auction price (for ONE) pay enough, against base = what one of the item earns otherwise? The
-- player's limits: planAHPercent % of base, and the minimum profit for the whole stack, both after the
-- auction house's cut. With planCheckAH off only "not less than base" counts. Returns "ok", "below" (it
-- earns more elsewhere), "percent" or "profit" (that limit isn't reached); then the price after the cut,
-- its percentage of base (nil without a base) and the whole stack's profit.
function Plan.AuctionVerdict(price, base, count)
    local db = ns.db
    local net = floor(price * (1 - AH_CUT))
    local profit = (net - base) * count
    local pct = base > 0 and floor(net * 100 / base + 0.5) or nil
    local verdict = "ok"
    if net < base then
        verdict = "below"
    elseif db.planCheckAH then
        if net < base * (tonumber(db.planAHPercent) or 200) / 100 then
            verdict = "percent"
        elseif profit < Money(db, "planAHMinProfitGold", "planAHMinProfitSilver") then
            verdict = "profit"
        end
    end
    return verdict, net, pct, profit
end

-- The vendor-or-disenchant advice for gear in the bags, and what one of it earns that way (base;
-- baseWords names it when it isn't the vendor price). canDE: disenchanting was considered at all.
local function GearAdvice(bag, slot, link, count, quality, vendor, info)
    local canDE = ns.IsDisenchantEnabled() and ns.HasDisenchantPrices() and ns.IsDisenchantableLink(link, quality)
    local best, de
    if canDE then best, de = ns.GetBagAdvice(bag, slot, link, count, quality) end
    local deOK = best == "disenchant" and ns.CheckDisenchantable(bag, slot, info)
    if deOK then return math.max(vendor, floor(de / count)), "the disenchant value", canDE, best, de, true end
    return vendor, nil, canDE, best, de, false
end

-- What ONE of the item in this bag slot earns without the auction house (Auctioneer.lua): the vendor
-- price, or for gear the disenchant value when that is higher (then baseWords names it).
function Plan.AuctionBase(bag, slot, info)
    local link = info.hyperlink
    local vendor = info.hasNoValue and 0 or ns.GetSellPrice(link)
    local base, baseWords = GearAdvice(bag, slot, link, info.stackCount or 1, info.quality, vendor, info)
    return base, baseWords
end

-- The auction house check, against base = what ONE of the item earns otherwise (> 0): the vendor
-- price, or for gear that disenchants for more, the disenchant value (baseWords names it). The
-- auction price counts after the auction house's cut. The item is kept when that is at least
-- planAHPercent % of base AND the whole stack earns at least the minimum profit more there. Returns
--   "pays", note, detail, net    worth more on the auction house (net: for one, after the cut)
--   "lowprofit", nil, detail     the percentage is reached, the profit is not (the item may go)
--   "noprice"                    Auctionator has no price
--   nil                          it may go; also for bound items (they can't be auctioned)
local function AuctionCheck(ctx, e, base, bound, baseWords)
    if not ctx.checkAH or bound then return nil end
    local stats = ctx.stats
    stats.ahAsked = stats.ahAsked + 1
    local ah = ns.GetAuctionPrice(e.link, e.itemID)
    if not ah then return "noprice" end
    stats.ahFound = stats.ahFound + 1
    local verdict, net, pct, profit = Plan.AuctionVerdict(ah, base, e.count)
    if verdict == "below" or verdict == "percent" then return nil end
    local each = ("The auction house pays %s each (%s after its %d%% cut): %d%% of %s (%s)"):format(
        CoinText(ah), CoinText(net), floor(AH_CUT * 100 + 0.5), pct, baseWords or "the vendor price", CoinText(base))
    if verdict == "profit" then
        return "lowprofit", nil, ("%s, but that is %s, less than your minimum profit (%s)."):format(
            each, profit > 0 and ("only " .. CoinText(profit) .. " more") or "no more", CoinText(ctx.minProfit))
    end
    return "pays", ("AH %d%%"):format(pct), each .. ".", net
end

-- An item the auction house pays enough for: marked for it, or kept (planAuction off). Decide's returns.
local function ToAuction(ctx, e, note, detail, net)
    if ctx.planAuction then return "auction", net * e.count, nil, detail end
    return nil, nil, note, detail, AH_GROUP
end

-- Materials and other items: the auction house decides. Returns action, value, note, detail, group.
local function SellUnlessAuction(ctx, e, vendor, bound)
    local verdict, note, detail, net = AuctionCheck(ctx, e, vendor, bound)
    if verdict == "pays" then return ToAuction(ctx, e, note, detail, net) end
    if verdict == "noprice" and not ctx.sellNoPrice then
        return nil, nil, "no AH price", "Auctionator has no price for it, so you may be able to auction it. "
            .. "(Rules: Sell items without a price.)"
    end
    return "sell", vendor * e.count, nil, detail
end

-- Joins two optional detail texts.
local function Details(a, b)
    if a and b then return a .. " " .. b end
    return a or b
end

local function AboveMax(quality, max)
    return quality > max, "above " .. (QUALITY_NAMES[max] or "?"),
        ("Better than %s: kept (Rules)."):format(QUALITY_NAMES[max] or "?")
end

local function DecideGear(ctx, e, info, vendor, bound, equipLoc)
    local db, stats = ctx.db, ctx.stats
    if not db.planGear then return nil, nil, "gear is off", "Gear isn't planned (Rules)." end
    local above, note, detail = AboveMax(e.quality, db.planGearMaxQuality)
    if above then return nil, nil, note, detail end
    if db.planKeepUpgrades then
        local level, worn = PossibleUpgrade(e.bag, e.slot, e.link, equipLoc)
        if level then
            return nil, nil, "possible upgrade", ("Item level %d: higher than %s where it goes."):format(level,
                worn > 0 and ("the %d you wear"):format(worn) or "nothing, the slot is empty")
        end
    end
    local sellValue = vendor * e.count
    -- The vendor-or-disenchant advice comes first: the auction house is compared with whatever the
    -- item earns otherwise, so gear that disenchants for more isn't kept for a smaller auction price.
    local base, baseWords, canDE, best, de, deOK = GearAdvice(e.bag, e.slot, e.link, e.count, e.quality, vendor, info)
    if canDE and (de or best ~= "vendor") then -- (a soulbound item on a "tradable only" character asks for no price)
        stats.deAsked = stats.deAsked + 1
        if de then stats.deFound = stats.deFound + 1 end
    end
    local verdict, ahNote, ahDetail, net = AuctionCheck(ctx, e, base, bound, baseWords)
    -- (With an unknown disenchant value nobody can say the auction house pays more: kept, below.)
    if verdict == "pays" and not (ctx.planAuction and canDE and best == nil) then
        return ToAuction(ctx, e, ahNote, ahDetail, net)
    end
    if not canDE then
        if not ns.IsDisenchantEnabled() and ns.IsDisenchantableLink(e.link, e.quality) then
            stats.deOffGear = stats.deOffGear + 1
        end
        return "sell", sellValue, nil, ahDetail
    end
    if best == "disenchant" then
        if deOK then
            return "disenchant", de, nil, Details(("Disenchanting earns more: ~%s (a vendor pays %s)."):format(
                CoinText(de), CoinText(sellValue)), ahDetail)
        end
        return "sell", sellValue, nil, Details("It can't be disenchanted, so it is sold.", ahDetail)
    elseif best == "vendor" then
        return "sell", sellValue, nil, Details(de and ("A vendor pays more than disenchanting (~%s)."):format(CoinText(de))
            or "Soulbound: this character can't disenchant it or mail it to your enchanter.", ahDetail)
    end
    return nil, nil, "no DE price", "Auctionator has no price yet for what it disenchants into: scan the auction house."
end

local function DecideByRules(ctx, e, info)
    local db = ctx.db
    if e.mark and e.by then
        return nil, nil, "marked by " .. e.by, ("%s marked it %s: Auto-plan leaves it alone."):format(e.by, MARK_WORDS[e.mark] or "")
    elseif e.mark and not e.auto then
        return nil, nil, "marked by you", ("You marked it %s yourself: Auto-plan leaves it alone."):format(MARK_WORDS[e.mark] or "")
    end
    local listed = KeepListReason(e.itemID)
    if listed then return nil, nil, listed, "Every copy is kept, on all your characters. Right-click to change it." end
    if ctx.skip[e.guid] then
        return nil, nil, "you kept this one", "You chose to keep this item (or removed Auto-plan's mark from it). "
            .. "Other copies are still planned. Right-click to plan it again."
    end
    local _, _, _, equipLoc, _, classID, subClassID = GetItemInfoInstant(e.itemID)
    local always = KEEP_CLASS[classID] or (classID == C_MISC and KEEP_MISC[subClassID]) or KEEP_EQUIP_LOC[equipLoc]
        or (IsToy(e.itemID) and "toy") or (IsQuestItem(e.bag, e.slot) and "quest item")
    if always then return nil, nil, always, "Always kept." end
    if info.hasNoValue then return nil, nil, "no vendor value", "A vendor won't buy it." end
    local vendor = select(11, GetItemInfo(e.link))
    if vendor == nil then
        if RequestLoadItemDataByID then RequestLoadItemDataByID(e.itemID) end
        return nil, nil, "loading...", "The game hasn't sent this item's details yet."
    end
    if vendor <= 0 then return nil, nil, "no vendor value", "A vendor won't buy it." end
    if e.quality >= 5 then return nil, nil, "always kept", "Legendary and better items are always kept." end
    if db.planKeepSets and InEquipmentSet(e.bag, e.slot, e.itemID, ctx.setItemIDs) then
        return nil, nil, "equipment set", "It is in one of your equipment sets."
    end
    local gear = classID == C_WEAPON or classID == C_ARMOR
    if not gear then
        if db.planKeepOpenable then
            local open = Openable(e, info)
            if open == "locked" then
                return nil, nil, "locked box", "Locked: pick it or have it picked open first. (Rules: Keep items you can open.)"
            elseif open then
                return nil, nil, "can be opened", "It still holds something: open it first. (Rules: Keep items you can open.)"
            end
        end
        local usedBy = e.quality > 0 and ctx.materials and ctx.materials[e.itemID]
        if usedBy then
            return nil, nil, "profession material", ("A recipe of %s uses it. (Rules: Keep materials your professions use.)"):format(usedBy)
        end
    end
    local bound = info.isBound
    if bound == nil then bound = not ns.IsBagItemMailable(e.bag, e.slot, e.link) end
    bound = bound or not ns.IsBagItemAuctionable(e.bag, e.slot, e.link) -- (account-bound: mailable, not auctionable)

    if e.quality == 0 then
        if not db.planJunk then return nil, nil, "junk is off", "Junk isn't planned (Rules)." end
        return "sell", vendor * e.count
    end
    if gear then
        return DecideGear(ctx, e, info, vendor, bound, equipLoc)
    end
    if MATERIAL_CLASS[classID] then
        if not db.planMaterials then return nil, nil, "materials are off", "Materials aren't planned (Rules)." end
        local above, note, detail = AboveMax(e.quality, db.planMaterialsMaxQuality)
        if above then return nil, nil, note, detail end
        return SellUnlessAuction(ctx, e, vendor, bound)
    end
    if classID == C_CONSUMABLE then
        if not db.planConsumables then return nil, nil, "consumables are off", "Consumables aren't planned (Rules)." end
        if db.planConsumablesOutleveled then
            local required = select(5, GetItemInfo(e.link)) or 0
            if required <= 0 or required + 10 > ctx.level then
                return nil, nil, "not outleveled", "Only consumables 10+ levels below you are planned (Rules)."
            end
        end
        local verdict, note, detail, net = AuctionCheck(ctx, e, vendor, bound)
        if verdict == "pays" then return ToAuction(ctx, e, note, detail, net) end
        return "sell", vendor * e.count, nil, detail
    end
    if classID == C_RECIPE then
        if not db.planRecipes then return nil, nil, "recipes are off", "Recipes aren't planned (Rules)." end
        if db.planRecipesKnownOnly and not ns.TooltipHasBagLine(e.bag, e.slot, ITEM_SPELL_KNOWN) then
            return nil, nil, "not known yet", "Only recipes you already know are planned (Rules)."
        end
        local verdict, note, detail, net = AuctionCheck(ctx, e, vendor, bound)
        if verdict == "pays" then return ToAuction(ctx, e, note, detail, net) end
        return "sell", vendor * e.count, nil, detail
    end
    if not db.planOther then return nil, nil, "other items are off", "Other items aren't planned (Rules)." end
    local above, note, detail = AboveMax(e.quality, db.planOtherMaxQuality)
    if above then return nil, nil, note, detail end
    return SellUnlessAuction(ctx, e, vendor, bound)
end

-- Returns action ("auction" / "sell" / "disenchant" / nil = keep), value (copper, for an action; for an
-- auction after the cut), note (short, the row's right column, for a kept item), detail (tooltip), group
-- (the Kept group, when it isn't the note itself: notes like "AH 240%" differ per item).
local function Decide(ctx, e, info)
    local action, value, note, detail, group = DecideByRules(ctx, e, info)
    if action == "sell" and not ctx.db.planSellVendor then
        return nil, nil, "selling to vendors is off", Details("It would be sold, but selling to vendors is off (Rules).", detail)
    end
    return action, value, note, detail, group
end

---------------------------------------------------------------------------
-- The plan
---------------------------------------------------------------------------

local SETS -- kind -> mark set, filled on first use (the sets exist; Core.lua loads first)
local function Sets()
    SETS = SETS or { sell = ns.SellMarks, disenchant = ns.DisenchantMarks, bank = ns.BankMarks,
        auction = ns.AuctionMarks }
    return SETS
end

-- The mark on this GUID now: kind, auto, by (the addon that set it through API.lua).
local function CurrentMark(guid)
    for kind, set in pairs(Sets()) do
        local mark = set.count > 0 and set.marks[guid]
        if mark then return kind, mark.auto == true, mark.by end
    end
    return nil, false
end

-- { [guid] = true } for every item in the carried bags.
local function CarriedGUIDs()
    local present = {}
    for _, bag in ipairs(ns.CARRIED_BAGS) do
        for slot = 1, GetContainerNumSlots(bag) do
            if GetContainerItemID(bag, slot) then
                local guid = ns.GetGUID(bag, slot)
                if guid then present[guid] = true end
            end
        end
    end
    return present
end

-- One pass over the carried bags. Returns
--   { entries = { e, ... }, byGUID = { [guid] = e }, sell = n, disenchant = n, auction = n, sellValue,
--     deValue, aucValue,
--     skipped = n, adds = n, removes = n, stats = { ahAsked, ahFound, deAsked, deFound, deOffGear } }
-- e: guid, bag, slot, link, itemID, count, quality, icon, name, inBags, mark (kind or nil), auto,
--    action ("auction" / "sell" / "disenchant" / nil), value, note, detail, group (kept items: the Kept group),
--    skipped (planned, but skipped for now: not counted, not marked), change ("add" / "remove" / nil).
-- sell / disenchant / auction / the values / adds count only what Apply would act on.
-- stats: auction prices asked for / found, disenchant values asked for / found, gear sold only
-- because disenchant planning is off (PlanList.lua's notices).
function Plan.Build()
    local stats = { ahAsked = 0, ahFound = 0, deAsked = 0, deFound = 0, deOffGear = 0 }
    local plan = { entries = {}, byGUID = {}, sell = 0, disenchant = 0, auction = 0, sellValue = 0, deValue = 0,
        aucValue = 0, skipped = 0, adds = 0, removes = 0, stats = stats }
    local db, char = ns.db, ns.char
    if not (db and char) then return plan end
    local ctx = {
        db = db,
        stats = stats,
        skip = char.planSkip,
        checkAH = db.planCheckAH,
        planAuction = db.planAuction and ns.Compat.HasAuctionHouse(),
        sellNoPrice = db.planSellNoPrice,
        -- copper the whole stack must earn more on the auction house to be kept for it
        minProfit = Money(db, "planAHMinProfitGold", "planAHMinProfitSilver"),
        level = UnitLevel("player") or 1,
        setItemIDs = db.planKeepSets and EquipmentSetItemIDs() or {},
        materials = ProfessionMaterials(db),
    }
    for _, bag in ipairs(ns.CARRIED_BAGS) do
        for slot = 1, GetContainerNumSlots(bag) do
            local info = GetContainerItemInfo(bag, slot)
            local guid = info and info.itemID and info.hyperlink and ns.GetGUID(bag, slot)
            if guid then
                local e = {
                    guid = guid, bag = bag, slot = slot, link = info.hyperlink, itemID = info.itemID,
                    count = info.stackCount or 1, quality = info.quality or 1, icon = info.iconFileID,
                    name = info.hyperlink:match("%[(.-)%]") or "", inBags = true,
                }
                e.mark, e.auto, e.by = CurrentMark(guid)
                local group
                e.action, e.value, e.note, e.detail, group = Decide(ctx, e, info)
                if e.action and sessionSkip[guid] then
                    e.skipped = true
                    e.note = "skipped"
                    plan.skipped = plan.skipped + 1
                    if e.auto then
                        e.change = "remove" -- (skipping drops Auto-plan's mark at once; this is a safety net)
                        plan.removes = plan.removes + 1
                    end
                elseif e.action then
                    plan[e.action] = plan[e.action] + 1
                    if e.action == "sell" then plan.sellValue = plan.sellValue + (e.value or 0)
                    elseif e.action == "auction" then plan.aucValue = plan.aucValue + (e.value or 0)
                    else plan.deValue = plan.deValue + (e.value or 0) end
                    if not (e.auto and e.mark == e.action) then
                        e.change = "add"
                        plan.adds = plan.adds + 1
                    end
                else
                    e.group = group or e.note
                    if e.auto then
                        e.change = "remove" -- one of Auto-plan's marks the rules don't want any more
                        plan.removes = plan.removes + 1
                    end
                end
                plan.entries[#plan.entries + 1] = e
                plan.byGUID[guid] = e
            end
        end
    end
    return plan
end

-- Makes the marks follow the plan. quiet: no chat line when nothing changed. maxSellValue: items
-- (stacks) planned for sale worth more than this copper are not marked (the vendor limit); they wait
-- for an Apply from the tab. Returns the number of marks added and removed.
function Plan.Apply(quiet, maxSellValue)
    if not ns.char then return 0, 0 end
    local plan = Plan.Build()
    local sets = Sets()
    local added, removed, failed, waiting, firstReason = { sell = 0, disenchant = 0, auction = 0 }, 0, 0, 0, nil
    local undo = { added = {}, removed = {} }
    for _, e in ipairs(plan.entries) do
        if e.change == "add" then
            if maxSellValue and e.action == "sell" and (e.value or 0) > maxSellValue then
                waiting = waiting + 1
            else
                -- moving one of Auto-plan's marks to another set: Undo puts the old one back
                local prevEntry = e.mark and e.auto and sets[e.mark].marks[e.guid] or nil
                local ok, reason = sets[e.action]:Mark(e.bag, e.slot, true)
                if ok then
                    added[e.action] = added[e.action] + 1
                    undo.added[e.guid] = { kind = e.action, prevKind = prevEntry and e.mark, prevEntry = prevEntry }
                else
                    failed = failed + 1
                    firstReason = firstReason or reason
                end
            end
        elseif e.change == "remove" then
            local entry = sets[e.mark].marks[e.guid]
            if sets[e.mark]:Unmark(e.guid) then
                removed = removed + 1
                undo.removed[e.guid] = { kind = e.mark, entry = entry }
            end
        end
    end
    local nAdded = added.sell + added.disenchant + added.auction
    if not quiet and ns.db then ns.db.planHelpSeen = true end -- the tab's "how it works" line has done its job
    if nAdded + removed > 0 then
        lastApply = undo
        local parts = {}
        if added.auction > 0 then parts[#parts + 1] = added.auction .. " for the auction house" end
        if added.sell > 0 then parts[#parts + 1] = added.sell .. " for sale" end
        if added.disenchant > 0 then parts[#parts + 1] = added.disenchant .. " for disenchanting" end
        local text = nAdded > 0 and ("marked " .. table.concat(parts, ", ")) or ""
        if removed > 0 then
            text = text .. (text ~= "" and "; " or "") .. ("removed %d mark%s it no longer plans"):format(removed, removed == 1 and "" or "s")
        end
        -- (quiet = at a vendor: what was marked for sale is sold next, so no undo hint there)
        ns.Print("Auto-plan: " .. text .. "." .. (quiet and "" or " (/bplan plan undo takes it back.)"))
    elseif not quiet and waiting == 0 then
        ns.Print("Auto-plan: your bags already follow the plan.")
    end
    if waiting > 0 then
        ns.Print(("Auto-plan: %d item%s worth more than %s wait%s for you on the Auto-plan tab (/bplan plan)."):format(
            waiting, waiting == 1 and "" or "s", CoinText(maxSellValue), waiting == 1 and "s" or ""))
    end
    if failed > 0 then
        ns.Print(("Auto-plan: %d item%s could not be marked%s."):format(failed, failed == 1 and "" or "s",
            firstReason and (" (" .. firstReason .. ")") or ""))
    end
    return nAdded, removed
end

---------------------------------------------------------------------------
-- Undo (the last Apply, this session)
---------------------------------------------------------------------------

-- How many of the last Apply's changes Undo would take back now: marks it added that are still
-- Auto-plan's, and marks it removed whose item is still in the bags, unmarked. plan (optional): a
-- plan just built, to know what is in the bags without another scan.
function Plan.UndoCount(plan)
    if not lastApply then return 0 end
    local sets, n = Sets(), 0
    for guid, a in pairs(lastApply.added) do
        local mark = sets[a.kind].marks[guid]
        if mark and mark.auto then n = n + 1 end
    end
    if next(lastApply.removed) then
        local present = plan and plan.byGUID or CarriedGUIDs()
        for guid in pairs(lastApply.removed) do
            if present[guid] and not CurrentMark(guid) then n = n + 1 end
        end
    end
    return n
end

-- Takes the last Apply back: removes the marks it added (when they are still Auto-plan's), puts back
-- the ones it moved or removed (when the item is still in the bags and unmarked). Items sold since are
-- gone (a vendor's buyback can still return them). Returns the number of changes taken back.
function Plan.Undo()
    if not (lastApply and ns.char) then
        ns.Print("Auto-plan: nothing to undo.")
        return 0
    end
    local sets, present, undone = Sets(), CarriedGUIDs(), 0
    for guid, a in pairs(lastApply.added) do
        local set = sets[a.kind]
        local mark = set.marks[guid]
        if mark and mark.auto then
            set:Unmark(guid)
            undone = undone + 1
            if a.prevKind and present[guid] and not CurrentMark(guid) then sets[a.prevKind]:Restore(guid, a.prevEntry) end
        end
    end
    for guid, r in pairs(lastApply.removed) do
        if present[guid] and not CurrentMark(guid) then
            sets[r.kind]:Restore(guid, r.entry)
            undone = undone + 1
        end
    end
    lastApply = nil
    if undone > 0 then
        ns.Print(("Auto-plan: took back the last Apply (%d change%s)."):format(undone, undone == 1 and "" or "s"))
    else
        ns.Print("Auto-plan: nothing left to undo (the items were sold or changed since).")
    end
    ns.OnPlanRulesChanged()
    return undone
end

---------------------------------------------------------------------------
-- Leaving items out: skip for now, keep this one, keep list (right-click in the tab)
---------------------------------------------------------------------------

-- Removes Auto-plan's own marks (never the player's) on one item instance / on every copy of an item.
local function DropAutoMark(guid)
    for _, set in pairs(Sets()) do
        local mark = set.count > 0 and set.marks[guid]
        if mark and mark.auto then set:Unmark(guid) end
    end
end

local function DropAutoMarksOf(itemID)
    for _, set in pairs(Sets()) do
        if set.count > 0 then
            local drop = {}
            for guid, mark in pairs(set.marks) do
                if mark.auto and mark.itemID == itemID then drop[#drop + 1] = guid end
            end
            for _, guid in ipairs(drop) do set:Unmark(guid) end
        end
    end
end

-- Skips (true) or plans again (false) these item instances for now (until logout / reload): the
-- tab's checkboxes. Skipping drops Auto-plan's marks on them at once.
function Plan.SetSkippedForNow(guids, skipped)
    for _, guid in ipairs(guids) do
        if skipped then
            sessionSkip[guid] = true
            DropAutoMark(guid)
        else
            sessionSkip[guid] = nil
        end
    end
    ns.OnPlanRulesChanged()
end

-- Leave this item instance out of the plan until logout / reload.
function Plan.SkipForNow(guid)
    if guid then Plan.SetSkippedForNow({ guid }, true) end
end

-- Leave this item instance out of the plan on this character, until it is planned again.
function Plan.KeepThisOne(guid)
    if not (guid and ns.char) then return end
    ns.char.planSkip[guid] = time()
    sessionSkip[guid] = nil
    DropAutoMark(guid)
    ns.OnPlanRulesChanged()
end

function Plan.IsSkippedForNow(guid) return sessionSkip[guid] == true end
function Plan.IsKeptOne(guid) return ns.char ~= nil and ns.char.planSkip[guid] ~= nil end
function Plan.IsSkipped(guid) return Plan.IsSkippedForNow(guid) or Plan.IsKeptOne(guid) end

-- Plan an item again that was skipped for now or kept by itself.
function Plan.Unskip(guid)
    sessionSkip[guid] = nil
    if ns.char then ns.char.planSkip[guid] = nil end
    ns.OnPlanRulesChanged()
end

-- Plan every skipped / kept item again.
function Plan.ClearSkips()
    wipe(sessionSkip)
    if ns.char then wipe(ns.char.planSkip) end
    ns.OnPlanRulesChanged()
end

-- Items in the bags skipped for now / kept one by one (plan: a plan just built).
function Plan.SkipCounts(plan)
    local forNow, kept = 0, 0
    if not (plan and ns.char) then return forNow, kept end
    for guid in pairs(plan.byGUID) do
        if sessionSkip[guid] then forNow = forNow + 1
        elseif ns.char.planSkip[guid] then kept = kept + 1 end
    end
    return forNow, kept
end

-- The keep list state of an item: "kept" (on the list), "builtin" (a built-in tool, kept), "planned"
-- (a built-in tool the player chose to plan anyway), or nil (not on any list).
function Plan.KeepState(itemID)
    local entry = ns.db.planKeepList[itemID]
    if entry == true then return "kept" end
    if BUILTIN_KEEP[itemID] then return entry == false and "planned" or "builtin" end
    return nil
end

-- Toggles "always keep" for an item type (every copy, all characters). A built-in one (hearthstone,
-- tools) is switched off with false. Keeping it removes Auto-plan's marks on its copies at once (on
-- other characters: at their next login).
function Plan.ToggleKeep(itemID)
    local list = ns.db.planKeepList
    local current = list[itemID]
    if current == true then
        list[itemID] = nil
    elseif current == false then
        list[itemID] = nil -- the built-in keep again
    elseif BUILTIN_KEEP[itemID] then
        list[itemID] = false
    else
        list[itemID] = true
    end
    if KeepListReason(itemID) then DropAutoMarksOf(itemID) end
    ns.OnPlanRulesChanged()
end

-- Is this item type kept (keep list or built-in)?
function Plan.IsKept(itemID) return KeepListReason(itemID) ~= nil end

function Plan.ClearKeepList()
    wipe(ns.db.planKeepList)
    ns.OnPlanRulesChanged()
end

---------------------------------------------------------------------------
-- Learning what the professions use
---------------------------------------------------------------------------

local Compat = ns.Compat
local profOpen = {}    -- kind -> true while that profession window is open
local readQueued = {}  -- kind -> a read is waiting (debounce: the windows send many updates)
local readDone = {}    -- kind -> profession name read completely while this window was open

local function LearnProfession(kind)
    local db = ns.db
    if not (db and profOpen[kind]) then return end
    local name, read = Compat.ProfessionWindow(kind)
    if not name or readDone[kind] == name then return end
    local items, n = {}, 0
    local complete = read(function(itemID)
        if not items[itemID] then
            items[itemID] = true
            n = n + 1
        end
    end)
    local me = ns.CharKey()
    local mine = db.planReagents[me] or {}
    if complete then
        readDone[kind] = name
        mine[name] = n > 0 and items or nil -- the full list: what was read replaces what was known
    elseif n > 0 then
        local known = mine[name] or {}
        for itemID in pairs(items) do known[itemID] = true end -- part of the list: added
        mine[name] = known
    end
    db.planReagents[me] = next(mine) and mine or nil
    ns.OnPlanRulesChanged()
end

local function QueueLearn(kind, delay)
    if readQueued[kind] then return end
    readQueued[kind] = true
    C_Timer.After(delay, function()
        readQueued[kind] = nil
        LearnProfession(kind)
    end)
end

for _, window in ipairs(Compat.PROFESSION_WINDOWS) do
    local kind = window.kind
    if Compat.IsEventValid(window.show) then
        ns.RegisterEvent(window.show, function()
            profOpen[kind] = true
            readDone[kind] = nil
            QueueLearn(kind, 0.5) -- the recipe list may not be filled in yet
        end)
        if Compat.IsEventValid(window.close) then
            ns.RegisterEvent(window.close, function() profOpen[kind] = nil end)
        end
        for _, event in ipairs(window.update) do
            if Compat.IsEventValid(event) then
                ns.RegisterEvent(event, function()
                    if not profOpen[kind] then return end
                    if event == "NEW_RECIPE_LEARNED" then readDone[kind] = nil end
                    QueueLearn(kind, 1)
                end)
            end
        end
    end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local SKIP_DAYS = 90 -- a skipped item that long gone (or kept that long) is forgotten

ns.RegisterEvent("PLAYER_LOGIN", function()
    local char, db = ns.char, ns.db
    if not (char and db) then return end
    local skip = char.planSkip
    local cutoff = time() - SKIP_DAYS * 86400
    for guid, at in pairs(skip) do
        if type(at) ~= "number" or at < cutoff then skip[guid] = nil end
    end
    -- Auto-plan's marks on items kept since (keep list changed on another character, or a kept
    -- instance): removed before a vendor can sell them.
    for _, set in pairs(Sets()) do
        if set.count > 0 then
            local drop = {}
            for guid, mark in pairs(set.marks) do
                if mark.auto and (skip[guid] or (mark.itemID and KeepListReason(mark.itemID))) then
                    drop[#drop + 1] = guid
                end
            end
            for _, guid in ipairs(drop) do set:Unmark(guid) end
        end
    end
end)

-- Hands-off mode: plan at every vendor, then sell. Seller.lua's own MERCHANT_SHOW ran first (it loads
-- earlier) and only starts when something was marked already, so the sale is started here too
-- (Seller:Start ignores a second start). Items worth more than the vendor limit wait for the tab.
ns.RegisterEvent("MERCHANT_SHOW", function()
    local db = ns.db
    if not (db and db.planOnVendor and ns.char) then return end
    local limit = Money(db, "planVendorMaxGold", "planVendorMaxSilver")
    Plan.Apply(true, limit > 0 and limit or nil)
    if db.autoSell and ns.VP:HasMarks() and ns.Seller then
        C_Timer.After(0.3, function() ns.Seller:Start(false) end)
    end
end)
