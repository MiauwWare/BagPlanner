-- BagPlanner: Planner (Auto-plan)
-- Decides, for every item in the carried bags, whether to sell it, disenchant it or keep it, from the
-- player's rules. PlanList.lua shows the plan (the Auto-plan tab); Plan.Apply() makes the marks match.
--
-- The rules are ONE table, ns.PLAN_RULES: the settings page "Auto-plan" (Settings.lua) and the tab's
-- Rules view (PlanList.lua) are both drawn from it. A new rule = an entry there + a DEFAULTS value
-- (Core.lua) + its use in Decide below.
--
-- The planner owns its marks (mark entry auto = true): Apply adds the planned ones and removes its own
-- marks that the rules no longer want. Marks the player made are never touched, and an item whose
-- Auto-plan mark the player removed is left alone (char.planSkip, per item instance).
--
-- For each item the first step that decides wins:
--   1. always kept: items you marked yourself, your keep list (item types, all characters), your
--      hearthstone and profession tools (built-in list, can be overridden), items you unmarked from
--      the plan, quest items, keys, ammo, bags, mounts / pets / toys, shirts and tabards, Legendary+,
--      no vendor value, item data not loaded yet
--   2. keep rules: equipment sets, possible upgrades
--   3. the item's category: junk, gear, materials, consumables, recipes, other (each on/off, a max
--      quality, the auction house check: a percentage of what the item earns otherwise AND a
--      minimum profit)
-- No frames. Events: PLAYER_LOGIN (old skip entries dropped), MERCHANT_SHOW (does nothing unless
-- planOnVendor is on). Plans are only built on demand: the tab while shown, Apply, the vendor.

local _, ns = ...

local Plan = {}
ns.Plan = Plan

local floor = math.floor
local GetContainerNumSlots = C_Container.GetContainerNumSlots
local GetContainerItemInfo = C_Container.GetContainerItemInfo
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

---------------------------------------------------------------------------
-- The rules (settings page + the tab's Rules view)
---------------------------------------------------------------------------
-- { section = title } starts a group. A rule: key (in ns.db, default in ns.DEFAULTS), type ("bool",
-- "quality", "number"), label (settings page, also what the Options search finds), short (the tab's
-- Rules view, where the section says the rest; default label), tooltip, parent (only applies while
-- that bool is on), min / max / step / unit (number: a whole number, unit = text shown after it).

local GOLD_ICON = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t"
local SILVER_ICON = "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t"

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
    { key = "planJunk", type = "bool", label = "Plan junk (grey items)", short = "Junk (grey items)",
        tooltip = "Sell grey items." },
    { key = "planGear", type = "bool", label = "Plan gear (weapons and armor)", short = "Gear (weapons and armor)",
        tooltip = "Sell or disenchant gear, whichever earns more (the vendor-or-disenchant advice). With "
            .. "disenchant planning off or without Auctionator, gear is sold." },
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
        tooltip = "Keep gear you can wear now with a higher item level than what you have equipped in that slot." },

    { section = "Auction house" },
    { key = "planCheckAH", type = "bool", label = "Keep items worth more on the auction house",
        short = "Keep items worth more there",
        tooltip = "Keep items the auction house pays well for, so you can sell them there: its price must "
            .. "reach the percentage AND earn the minimum profit below. Compared with a vendor's price; for "
            .. "gear, with whatever pays more, a vendor or disenchanting. Uses Auctionator's latest scan. "
            .. "Soulbound items can't be auctioned, so this never keeps them." },
    { key = "planAHPercent", type = "number", unit = "%", parent = "planCheckAH", min = 100, max = 1000, step = 10,
        label = "Worth more from (% of vendor price)", short = "From (% of vendor price)",
        tooltip = "An item whose auction price is at least this percentage of its vendor price is kept "
            .. "(if it also earns the minimum profit). 200% = the auction house pays twice what a vendor does. "
            .. "For gear that disenchants for more than a vendor pays, the disenchant value counts instead." },
    { key = "planAHMinProfitGold", type = "number", unit = GOLD_ICON, parent = "planCheckAH", min = 0, max = 1000,
        step = 1, label = "Minimum auction house profit (gold)", short = "And earns at least (gold)",
        tooltip = "Only keep an item for the auction house when it earns at least this much more there "
            .. "(gold and silver together, for the whole stack) than at a vendor, or for gear, than the "
            .. "better of a vendor and disenchanting. Smaller gains are sold or disenchanted: not worth the "
            .. "trip and the auction fees. 0 gold 0 silver = no minimum." },
    { key = "planAHMinProfitSilver", type = "number", unit = SILVER_ICON, parent = "planCheckAH", min = 0, max = 99,
        step = 1, label = "Minimum auction house profit (silver)", short = "And earns at least (silver)",
        tooltip = "The silver part of the minimum profit (see the gold row): an item is kept for the "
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
}

-- A rule changed (settings page or the tab): the tab shows the new plan.
function ns.OnPlanRulesChanged()
    if ns.ListWindow then ns.ListWindow:QueueRefresh() end
end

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
-- when it is a possible upgrade; else nil.
local function PossibleUpgrade(bag, slot, link, equipLoc)
    local slots = EQUIP_SLOTS[equipLoc]
    local level = slots and GetDetailedItemLevelInfo and GetDetailedItemLevelInfo(link)
    if not level then return nil end
    local lowest
    for _, invSlot in ipairs(slots) do
        local worn = GetInventoryItemLink("player", invSlot)
        local wornLevel = worn and GetDetailedItemLevelInfo(worn) or 0
        if not lowest or wornLevel < lowest then lowest = wornLevel end
    end
    if level <= lowest or not CanWear(bag, slot) then return nil end
    return level, lowest
end

---------------------------------------------------------------------------
-- Deciding
---------------------------------------------------------------------------

local MARK_WORDS = { sell = "for sale", disenchant = "for disenchanting", bank = "for the bank" }

-- The auction house check, against base = what ONE of the item earns otherwise (> 0): the vendor
-- price, or for gear that disenchants for more, the disenchant value (baseWords names it). The item
-- is kept when the auction price is at least planAHPercent % of base AND the whole stack earns at
-- least the minimum profit more there. Returns
--   "keep", note, detail      worth more on the auction house
--   "lowprofit", nil, detail  the percentage is reached, the profit is not (the item may go)
--   "noprice"                 Auctionator has no price
--   nil                       it may go; also for bound items (they can't be auctioned)
local function AuctionCheck(ctx, e, base, bound, baseWords)
    if not ctx.checkAH or bound then return nil end
    local ah = ns.GetAuctionPrice(e.link, e.itemID)
    if not ah then return "noprice" end
    if ah < base * ctx.factor then return nil end
    local pct = floor(ah * 100 / base + 0.5)
    local profit = (ah - base) * e.count
    local each = ("The auction house pays %s each: %d%% of %s (%s)"):format(CoinText(ah), pct,
        baseWords or "the vendor price", CoinText(base))
    if profit < ctx.minProfit then
        return "lowprofit", nil, ("%s, but that is %s, less than your minimum profit (%s)."):format(
            each, profit > 0 and ("only " .. CoinText(profit) .. " more") or "no more", CoinText(ctx.minProfit))
    end
    return "keep", ("AH %d%%"):format(pct), each .. "."
end

-- Materials and other items: the auction house decides. Returns action, value, note, detail.
local function SellUnlessAuction(ctx, e, vendor, bound)
    local verdict, note, detail = AuctionCheck(ctx, e, vendor, bound)
    if verdict == "keep" then return nil, nil, note, detail end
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
    local db = ctx.db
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
    local canDE = ns.IsDisenchantEnabled() and ns.HasDisenchantPrices() and ns.IsDisenchantableLink(e.link, e.quality)
    local best, de
    if canDE then best, de = ns.GetBagAdvice(e.bag, e.slot, e.link, e.count, e.quality) end
    local deOK = best == "disenchant" and ns.CheckDisenchantable(e.bag, e.slot, info)
    local base, baseWords = vendor, nil
    if deOK then base, baseWords = math.max(vendor, floor(de / e.count)), "the disenchant value" end
    local verdict, ahNote, ahDetail = AuctionCheck(ctx, e, base, bound, baseWords)
    if verdict == "keep" then return nil, nil, ahNote, ahDetail end
    if not canDE then return "sell", sellValue, nil, ahDetail end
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

-- Returns action ("sell" / "disenchant" / nil = keep), value (copper, for an action), note (short,
-- the row's right column, for a kept item), detail (tooltip).
local function Decide(ctx, e, info)
    local db = ctx.db
    if e.mark and not e.auto then
        return nil, nil, "marked by you", ("You marked it %s yourself: Auto-plan leaves it alone."):format(MARK_WORDS[e.mark] or "")
    end
    local listed = KeepListReason(e.itemID)
    if listed then return nil, nil, listed, "Right-click to plan it again." end
    if ctx.skip[e.guid] then
        return nil, nil, "you unmarked it", "You removed Auto-plan's mark from it. Right-click to plan it again."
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
    local bound = info.isBound
    if bound == nil then bound = not ns.IsBagItemMailable(e.bag, e.slot, e.link) end

    if e.quality == 0 then
        if not db.planJunk then return nil, nil, "junk is off", "Junk isn't planned (Rules)." end
        return "sell", vendor * e.count
    end
    if classID == C_WEAPON or classID == C_ARMOR then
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
        local verdict, note, detail = AuctionCheck(ctx, e, vendor, bound)
        if verdict == "keep" then return nil, nil, note, detail end
        return "sell", vendor * e.count, nil, detail
    end
    if classID == C_RECIPE then
        if not db.planRecipes then return nil, nil, "recipes are off", "Recipes aren't planned (Rules)." end
        if db.planRecipesKnownOnly and not ns.TooltipHasBagLine(e.bag, e.slot, ITEM_SPELL_KNOWN) then
            return nil, nil, "not known yet", "Only recipes you already know are planned (Rules)."
        end
        local verdict, note, detail = AuctionCheck(ctx, e, vendor, bound)
        if verdict == "keep" then return nil, nil, note, detail end
        return "sell", vendor * e.count, nil, detail
    end
    if not db.planOther then return nil, nil, "other items are off", "Other items aren't planned (Rules)." end
    local above, note, detail = AboveMax(e.quality, db.planOtherMaxQuality)
    if above then return nil, nil, note, detail end
    return SellUnlessAuction(ctx, e, vendor, bound)
end

---------------------------------------------------------------------------
-- The plan
---------------------------------------------------------------------------

local SETS -- kind -> mark set, filled on first use (the sets exist; Core.lua loads first)
local function Sets()
    SETS = SETS or { sell = ns.SellMarks, disenchant = ns.DisenchantMarks, bank = ns.BankMarks }
    return SETS
end

-- The mark on this GUID now: kind, auto.
local function CurrentMark(guid)
    for kind, set in pairs(Sets()) do
        local mark = set.count > 0 and set.marks[guid]
        if mark then return kind, mark.auto == true end
    end
    return nil, false
end

-- One pass over the carried bags. Returns
--   { entries = { e, ... }, sell = n, disenchant = n, sellValue, deValue, adds = n, removes = n }
-- e: guid, bag, slot, link, itemID, count, quality, icon, name, inBags, mark (kind or nil), auto,
--    action ("sell" / "disenchant" / nil), value, note, detail, change ("add" / "remove" / nil).
function Plan.Build()
    local plan = { entries = {}, sell = 0, disenchant = 0, sellValue = 0, deValue = 0, adds = 0, removes = 0 }
    local db, char = ns.db, ns.char
    if not (db and char) then return plan end
    local ctx = {
        db = db,
        skip = char.planSkip,
        checkAH = db.planCheckAH,
        factor = (tonumber(db.planAHPercent) or 200) / 100,
        sellNoPrice = db.planSellNoPrice,
        -- copper the whole stack must earn more on the auction house to be kept for it
        minProfit = (tonumber(db.planAHMinProfitGold) or 0) * 10000 + (tonumber(db.planAHMinProfitSilver) or 0) * 100,
        level = UnitLevel("player") or 1,
        setItemIDs = db.planKeepSets and EquipmentSetItemIDs() or {},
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
                e.mark, e.auto = CurrentMark(guid)
                e.action, e.value, e.note, e.detail = Decide(ctx, e, info)
                if e.action then
                    plan[e.action] = plan[e.action] + 1
                    if e.action == "sell" then plan.sellValue = plan.sellValue + (e.value or 0)
                    else plan.deValue = plan.deValue + (e.value or 0) end
                    if not (e.auto and e.mark == e.action) then
                        e.change = "add"
                        plan.adds = plan.adds + 1
                    end
                elseif e.auto then
                    e.change = "remove" -- one of Auto-plan's marks the rules don't want any more
                    plan.removes = plan.removes + 1
                end
                plan.entries[#plan.entries + 1] = e
            end
        end
    end
    return plan
end

-- Makes the marks follow the plan. quiet: no chat line when nothing changed. Returns the number of
-- marks added and removed.
function Plan.Apply(quiet)
    if not ns.char then return 0, 0 end
    local plan = Plan.Build()
    local sets = Sets()
    local added, removed, failed, firstReason = { sell = 0, disenchant = 0 }, 0, 0, nil
    for _, e in ipairs(plan.entries) do
        if e.change == "add" then
            local ok, reason = sets[e.action]:Mark(e.bag, e.slot, true)
            if ok then
                added[e.action] = added[e.action] + 1
            else
                failed = failed + 1
                firstReason = firstReason or reason
            end
        elseif e.change == "remove" then
            if sets[e.mark]:Unmark(e.guid) then removed = removed + 1 end
        end
    end
    local nAdded = added.sell + added.disenchant
    if nAdded + removed > 0 then
        local parts = {}
        if added.sell > 0 then parts[#parts + 1] = added.sell .. " for sale" end
        if added.disenchant > 0 then parts[#parts + 1] = added.disenchant .. " for disenchanting" end
        local text = nAdded > 0 and ("marked " .. table.concat(parts, " and ")) or ""
        if removed > 0 then
            text = text .. (text ~= "" and "; " or "") .. ("removed %d mark%s it no longer plans"):format(removed, removed == 1 and "" or "s")
        end
        ns.Print("Auto-plan: " .. text .. ".")
    elseif not quiet then
        ns.Print("Auto-plan: your bags already follow the plan.")
    end
    if failed > 0 then
        ns.Print(("Auto-plan: %d item%s could not be marked%s."):format(failed, failed == 1 and "" or "s",
            firstReason and (" (" .. firstReason .. ")") or ""))
    end
    return nAdded, removed
end

---------------------------------------------------------------------------
-- Keep list and skip list (right-click in the tab)
---------------------------------------------------------------------------

-- Toggles "always keep" for an item type. A built-in one (hearthstone, tools) is switched off with false.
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
    ns.OnPlanRulesChanged()
end

-- Is this item type kept (keep list or built-in)?
function Plan.IsKept(itemID) return KeepListReason(itemID) ~= nil end

function Plan.IsSkipped(guid) return ns.char ~= nil and ns.char.planSkip[guid] ~= nil end

-- Plan an item again whose Auto-plan mark you removed.
function Plan.Unskip(guid)
    if ns.char then ns.char.planSkip[guid] = nil end
    ns.OnPlanRulesChanged()
end

function Plan.ClearKeepList()
    wipe(ns.db.planKeepList)
    ns.OnPlanRulesChanged()
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local SKIP_DAYS = 90 -- a skipped item that long gone (or kept that long) is forgotten

ns.RegisterEvent("PLAYER_LOGIN", function()
    local skip = ns.char and ns.char.planSkip
    if not skip then return end
    local cutoff = time() - SKIP_DAYS * 86400
    for guid, at in pairs(skip) do
        if type(at) ~= "number" or at < cutoff then skip[guid] = nil end
    end
end)

-- Hands-off mode: plan at every vendor, then sell. Seller.lua's own MERCHANT_SHOW ran first (it loads
-- earlier) and only starts when something was marked already, so the sale is started here too
-- (Seller:Start ignores a second start).
ns.RegisterEvent("MERCHANT_SHOW", function()
    local db = ns.db
    if not (db and db.planOnVendor and ns.char) then return end
    Plan.Apply(true)
    if db.autoSell and ns.VP:HasMarks() and ns.Seller then
        C_Timer.After(0.3, function() ns.Seller:Start(false) end)
    end
end)
