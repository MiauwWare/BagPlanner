-- BagPlanner: Disenchant
-- The non-UI half of disenchant planning:
--   * is it on for this character, and for which items (per-character mode: all / tradable only / off;
--     by default: all for enchanters, tradable only for the others, who mail theirs to an enchanter)
--   * can an item be disenchanted, can it be mailed
--   * what is it worth disenchanted (Auctionator's estimate from its latest auction house scan)
--   * the advice: which earns more, the vendor or disenchanting
-- No frames, no events. The window and its secure Disenchant button live in DisenchantList.lua.

local _, ns = ...

local DISENCHANT_SPELL = 13262 -- the same spell ID on Forever and Retail
ns.DISENCHANT_SPELL = DISENCHANT_SPELL

local floor = math.floor
local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GetItemInfoInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
local GetBagItemTooltip = C_TooltipInfo and C_TooltipInfo.GetBagItem
local IsSpellKnown = (C_SpellBook and C_SpellBook.IsSpellKnown) or IsPlayerSpell
local GetSpellName = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo

local CLASS_WEAPON = Enum.ItemClass and Enum.ItemClass.Weapon or 2
local CLASS_ARMOR = Enum.ItemClass and Enum.ItemClass.Armor or 4
local ARMOR_COSMETIC = Enum.ItemArmorSubclass and Enum.ItemArmorSubclass.Cosmetic -- retail only
local QUALITY_UNCOMMON, QUALITY_EPIC = 2, 4  -- green .. purple can be disenchanted
local NEVER_DISENCHANTABLE = { INVTYPE_BODY = true, INVTYPE_TABARD = true } -- shirts, tabards

---------------------------------------------------------------------------
-- Profession + setting
---------------------------------------------------------------------------

function ns.KnowsDisenchant()
    return IsSpellKnown and IsSpellKnown(DISENCHANT_SPELL) and true or false
end

-- Localized spell name for the secure button (nil if the client does not know the spell at all).
function ns.GetDisenchantSpellName()
    return GetSpellName and GetSpellName(DISENCHANT_SPELL) or nil
end

-- Disenchant planning mode, per character:
--   "all"       every disenchantable item: advice, breakdown, marking
--   "tradable"  only items this character can mail (not soulbound): for an alt that mails its
--               disenchanting to an enchanter (Mailer.lua). Soulbound items get no advice and can't be marked.
--   "off"       nothing
-- char.disenchant: nil = automatic ("all" when this character knows Disenchant, else "tradable"; it
-- follows the profession when it is learned or dropped), or the player's own choice. Saved true / false
-- (before the modes existed) read as "all" / "off".
local MODES = { all = true, tradable = true, off = true }

function ns.GetDefaultDisenchantMode()
    return ns.KnowsDisenchant() and "all" or "tradable"
end

function ns.GetDisenchantMode()
    local char = ns.char
    if not char then return "off" end
    local v = char.disenchant
    if v == true then return "all" end
    if v == false then return "off" end
    if MODES[v] then return v end
    return ns.GetDefaultDisenchantMode()
end

function ns.SetDisenchantMode(mode)
    if not (ns.char and MODES[mode]) then return end
    -- Only a choice that differs from the automatic value is stored, so picking what the profession
    -- says returns the character to "automatic".
    ns.char.disenchant = mode ~= ns.GetDefaultDisenchantMode() and mode or nil
    if ns.SyncBinding then ns.SyncBinding() end
    ns.FireMarksChanged() -- overlays, Baganator, list windows, mail button
end

function ns.IsDisenchantEnabled() return ns.GetDisenchantMode() ~= "off" end
function ns.IsTradableOnly() return ns.GetDisenchantMode() == "tradable" end

---------------------------------------------------------------------------
-- Can it be mailed (the "tradable" mode, Mailer.lua)
---------------------------------------------------------------------------
-- Mailable = not bound to this character. Account-bound items (Retail) count as mailable: they can
-- go to your own characters, and the server refuses anyone else. Bound items with a loot trade timer
-- can be traded but not mailed, so "bound" is the test.

local IsBound = C_Item and C_Item.IsBound
local GetItemLocationByGUID = C_Item and C_Item.GetItemLocation
local ItemBind = Enum.ItemBind or {}
local BIND_ON_PICKUP = ItemBind.OnAcquire or 1
local BIND_QUEST = ItemBind.Quest or 4
local ACCOUNT_BIND = {
    [ItemBind.ToWoWAccount or 7] = true,
    [ItemBind.ToBnetAccount or 8] = true,
    [ItemBind.ToBnetAccountUntilEquipped or 9] = true,
}

local function BindType(link)
    return link and select(14, GetItemInfo(link)) or nil
end

local function IsLocationMailable(loc, link)
    local ok, bound = pcall(IsBound, loc)
    if not ok then return nil end -- unknown: the caller falls back to the item's bind type
    return not bound or ACCOUNT_BIND[BindType(link) or -1] == true
end

local bagLoc = ItemLocation and ItemLocation.CreateFromBagAndSlot and ItemLocation:CreateFromBagAndSlot(0, 1)

-- An item in the bags (or bank): can this character mail it?
function ns.IsBagItemMailable(bag, slot, link)
    if IsBound and bagLoc and bagLoc.SetBagAndSlot then
        bagLoc:SetBagAndSlot(bag, slot)
        local mailable = IsLocationMailable(bagLoc, link)
        if mailable ~= nil then return mailable end
    end
    local bind = BindType(link)
    return bind ~= BIND_ON_PICKUP and bind ~= BIND_QUEST
end

-- An item in the bags: can it go on the auction house? Not bound in any way (an account-bound item can
-- be mailed, but not auctioned) and not a quest item. Conjured items, used charges and the like are
-- refused by the auction house itself when it gets there (Auctioneer.lua).
function ns.IsBagItemAuctionable(bag, slot, link)
    local bind = BindType(link)
    if bind == BIND_QUEST or ACCOUNT_BIND[bind or -1] then return false end
    if IsBound and bagLoc and bagLoc.SetBagAndSlot then
        bagLoc:SetBagAndSlot(bag, slot)
        local ok, bound = pcall(IsBound, bagLoc)
        if ok then return not bound end
    end
    return bind ~= BIND_ON_PICKUP
end

-- The validate function of ns.AuctionMarks: an item you carry that can be auctioned.
function ns.CheckAuctionable(bag, slot, info)
    local link = info.hyperlink
    if not ns.Compat.HasAuctionHouse() then return false, "this game has no auction house BagPlanner can use" end
    if not ns.IsCarriedBag(bag) then
        return false, (link or "That item") .. " is in your bank: take it out first"
    end
    if not ns.IsBagItemAuctionable(bag, slot, link) then
        return false, (link or "That item") .. " is soulbound or a quest item, so it can't be auctioned"
    end
    return true
end
ns.AuctionMarks.validate = ns.CheckAuctionable

-- Any other item (equipped, loot, quest reward, trade window, chat link...). With its GUID, the bound
-- state of that very item; without (most windows), its bind type: bind on pickup and quest items
-- can't be mailed once you have them, bind on equip and unbound items can.
function ns.IsItemMailable(link, guid)
    if guid and IsBound and GetItemLocationByGUID then
        local ok, loc = pcall(GetItemLocationByGUID, guid)
        if ok and loc then
            local mailable = IsLocationMailable(loc, link)
            if mailable ~= nil then return mailable end
        end
    end
    local bind = BindType(link)
    return bind ~= BIND_ON_PICKUP and bind ~= BIND_QUEST
end

---------------------------------------------------------------------------
-- Which items
---------------------------------------------------------------------------

-- Quick check from the link alone (no tooltip scan; fine on hot paths): a weapon or armor piece,
-- uncommon to epic, not a shirt / tabard / cosmetic. quality is looked up when not given.
function ns.IsDisenchantableLink(link, quality)
    if not link then return false end
    quality = quality or select(3, GetItemInfo(link))
    if not quality or quality < QUALITY_UNCOMMON or quality > QUALITY_EPIC then return false end
    local _, _, _, equipLoc, _, classID, subClassID = GetItemInfoInstant(link)
    if classID ~= CLASS_WEAPON and classID ~= CLASS_ARMOR then return false end
    if NEVER_DISENCHANTABLE[equipLoc] then return false end
    if classID == CLASS_ARMOR and ARMOR_COSMETIC and subClassID == ARMOR_COSMETIC then return false end
    return true
end

local function TooltipHasLine(bag, slot, text)
    if not (GetBagItemTooltip and type(text) == "string" and text ~= "") then return false end
    local data = GetBagItemTooltip(bag, slot)
    if not (data and data.lines) then return false end
    for _, line in ipairs(data.lines) do
        if line.leftText == text then return true end
    end
    return false
end
ns.TooltipHasBagLine = TooltipHasLine -- Planner.lua: "Already known" on recipes

-- Full check when an item is marked (the validate function of ns.DisenchantMarks): the quick
-- check plus the item tooltip's own "Cannot be disenchanted" line. Returns true, or false + reason.
-- The enchanting skill an item needs is not checked here: a too-hard item fails its cast, and the
-- disenchant list then skips it with a chat note.
function ns.CheckDisenchantable(bag, slot, info)
    local link = info.hyperlink
    if not ns.IsDisenchantableLink(link, info.quality)
        or TooltipHasLine(bag, slot, ITEM_DISENCHANT_NOT_DISENCHANTABLE) then
        return false, (link or "That item") .. " can't be disenchanted"
    end
    if ns.IsTradableOnly() and not ns.IsBagItemMailable(bag, slot, link) then
        return false, (link or "That item") .. " is soulbound, and this character plans disenchanting for "
            .. "tradable items only (BagPlanner settings, Disenchanting page)"
    end
    return true
end
ns.DisenchantMarks.validate = ns.CheckDisenchantable

---------------------------------------------------------------------------
-- Prices (Auctionator)
---------------------------------------------------------------------------
-- Auctionator's public API (Source/API/v1) estimates a disenchant from its probability tables and
-- the latest scanned price of each material: Classic tables on Forever, per-expansion tables on Retail
-- (Warlords of Draenor and later). Looked up lazily, so load order does not matter.

local CALLER = "BagPlanner"

local function PriceAPI()
    local atr = Auctionator
    local api = atr and atr.API and atr.API.v1
    return api and api.GetDisenchantPriceByItemLink and api or nil
end

-- True when a price source is installed (the settings tooltip and the list say so otherwise).
function ns.HasDisenchantPrices()
    return PriceAPI() ~= nil
end

-- Estimated copper from disenchanting ONE of this item, or nil when unknown: no Auctionator, its
-- materials not scanned yet, or an item Auctionator has no table for.
function ns.GetDisenchantValue(link)
    local api = link and PriceAPI()
    if not api then return nil end
    local ok, value = pcall(api.GetDisenchantPriceByItemLink, CALLER, link)
    if ok and type(value) == "number" and value > 0 then return floor(value) end
    return nil
end

-- Copper ONE of this item fetched at its latest Auctionator scan, or nil when unknown. By link first
-- (gear can differ per item level), then by item ID.
function ns.GetAuctionPrice(link, itemID)
    local api = PriceAPI()
    if not api then return nil end
    local price
    if link and api.GetAuctionPriceByItemLink then
        local ok, value = pcall(api.GetAuctionPriceByItemLink, CALLER, link)
        if ok and type(value) == "number" and value > 0 then price = value end
    end
    if not price and itemID and api.GetAuctionPriceByItemID then
        local ok, value = pcall(api.GetAuctionPriceByItemID, CALLER, itemID)
        if ok and type(value) == "number" and value > 0 then price = value end
    end
    return price and floor(price) or nil
end

---------------------------------------------------------------------------
-- What an item disenchants into (Auctionator's tables)
---------------------------------------------------------------------------
-- The public API only returns the total; the probability tables behind it are internal, so they are
-- read defensively: anything unexpected means no breakdown (the total still shows).
--   Classic (Forever): Auctionator.Constants.DisenchantingProbability[classID][quality] = list of
--     { lowItemLevel, highItemLevel, chance%, quantity, itemID, chance%, quantity, itemID, ... }
--     A "lesser" essence is valued at a third of its "greater" form when that is cheaper
--     (Auctionator.Constants.DisenchantingMatMapping), as Auctionator does.
--   Retail: Auctionator.Enchant.DE_TABLE[expansionID][quality] = { ["itemID"] = { chance of 1, of 2, ... } }
--     (chances 0-1; only Warlords of Draenor and later).

local GetDetailedItemLevelInfo = (C_Item and C_Item.GetDetailedItemLevelInfo) or GetDetailedItemLevelInfo

local function MaterialPrice(api, itemID)
    if not api.GetAuctionPriceByItemID then return nil end
    local ok, price = pcall(api.GetAuctionPriceByItemID, CALLER, itemID)
    price = ok and type(price) == "number" and price > 0 and price or nil
    local consts = Auctionator.Constants
    local greaterID = consts and type(consts.DisenchantingMatMapping) == "table" and consts.DisenchantingMatMapping[itemID]
    if price and greaterID then
        local ok2, greater = pcall(api.GetAuctionPriceByItemID, CALLER, greaterID)
        if ok2 and type(greater) == "number" and greater > 0 and greater / 3 < price then
            price = floor(greater / 3)
        end
    end
    return price
end

local function ClassicDrops(byClass, link, quality, add)
    local classID = select(6, GetItemInfoInstant(link))
    local entries = classID and type(byClass[classID]) == "table" and byClass[classID][quality]
    local level = GetDetailedItemLevelInfo and GetDetailedItemLevelInfo(link)
    if type(entries) ~= "table" or type(level) ~= "number" then return end
    for _, e in pairs(entries) do
        if type(e) == "table" and type(e[1]) == "number" and type(e[2]) == "number"
            and level >= e[1] and level <= e[2] then
            for i = 3, #e - 2, 3 do add(e[i + 2], e[i + 1], e[i]) end
            return
        end
    end
end

local function RetailDrops(byXpac, link, quality, add)
    local xpac = select(15, GetItemInfo(link))
    local reagents = xpac and type(byXpac[xpac]) == "table" and byXpac[xpac][quality]
    if type(reagents) ~= "table" then return end
    for key, chances in pairs(reagents) do
        if type(chances) == "table" then
            for quantity, chance in ipairs(chances) do
                if type(chance) == "number" then add(tonumber(key), quantity, chance * 100) end
            end
        end
    end
end

local function ByChance(a, b)
    if a.chance ~= b.chance then return a.chance > b.chance end
    return a.itemID < b.itemID
end

local function BuildBreakdown(link, quality)
    local atr = Auctionator
    local consts, enchant = atr.Constants, atr.Enchant
    local list, byID = {}, {}
    local function add(itemID, quantity, chance)
        if type(itemID) ~= "number" or type(quantity) ~= "number" or type(chance) ~= "number"
            or chance <= 0 then return end
        local d = byID[itemID]
        if not d then
            d = { itemID = itemID, chance = 0, min = quantity, max = quantity, expected = 0 }
            byID[itemID] = d
            list[#list + 1] = d
        end
        d.chance = d.chance + chance
        d.expected = d.expected + quantity * chance / 100
        if quantity < d.min then d.min = quantity end
        if quantity > d.max then d.max = quantity end
    end
    if consts and type(consts.DisenchantingProbability) == "table" then
        ClassicDrops(consts.DisenchantingProbability, link, quality, add)
    elseif enchant and type(enchant.DE_TABLE) == "table" then
        RetailDrops(enchant.DE_TABLE, link, quality, add)
    end
    if #list == 0 then return nil end
    local api = PriceAPI()
    for _, d in ipairs(list) do
        d.price = api and MaterialPrice(api, d.itemID) -- copper for one, or nil (not scanned)
        d.value = d.price and floor(d.expected * d.price) or nil -- its share of the expected value
    end
    table.sort(list, ByChance)
    return list
end

-- What ONE of this item disenchants into, most likely first, or nil when unknown (no Auctionator, or
-- no table for it). Each entry: itemID, chance (percent that it drops at all), min / max quantity,
-- price (auction price of one, or nil), value (its share of the expected value, or nil).
function ns.GetDisenchantBreakdown(link, quality)
    if not (Auctionator and ns.IsDisenchantableLink(link, quality)) then return nil end
    local ok, list = pcall(BuildBreakdown, link, quality)
    return ok and list or nil
end

-- Which earns more: "disenchant" or "vendor", then the disenchant and vendor values (for count
-- items). nil when the item can't be disenchanted or its disenchant value is unknown. A tie goes
-- to the vendor: that gold is certain, materials still have to sell.
function ns.GetAdvice(link, count, quality)
    if not ns.IsDisenchantableLink(link, quality) then return nil end
    local de = ns.GetDisenchantValue(link)
    if not de then return nil end
    count = count or 1
    local vendor = ns.GetSellPrice(link) * count
    de = de * count
    return de > vendor and "disenchant" or "vendor", de, vendor
end

-- The advice for an item in the bags, as this character sees it. Like ns.GetAdvice, plus: with
-- "tradable items only", an item this character can't mail (soulbound) is not disenchanted here and
-- can't go to the enchanter, so a vendor is where it goes ("vendor", no disenchant value), unless it
-- has no vendor value. Fourth return: bound = it can't be mailed, so it can't be auctioned either.
-- The caller has checked that disenchant planning is on.
function ns.GetBagAdvice(bag, slot, link, count, quality)
    if not ns.IsDisenchantableLink(link, quality) then return nil end
    local bound = not ns.IsBagItemMailable(bag, slot, link)
    if bound and ns.IsTradableOnly() then
        local vendor = ns.GetSellPrice(link) * (count or 1)
        if vendor <= 0 then return nil end
        return "vendor", nil, vendor, true
    end
    local best, de, vendor = ns.GetAdvice(link, count, quality)
    return best, de, vendor, bound
end
