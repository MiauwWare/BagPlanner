-- BagPlanner: Disenchant
-- The non-UI half of disenchant planning:
--   * is it on for this character (per-character setting; by default: does the character know Disenchant)
--   * can an item be disenchanted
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

-- Per character. nil = automatic: on when this character knows Disenchant (so it follows the
-- profession when it is learned or dropped); true / false = the player's own choice.
function ns.IsDisenchantEnabled()
    local char = ns.char
    if not char then return false end
    if char.disenchant == nil then return ns.KnowsDisenchant() end
    return char.disenchant
end

function ns.SetDisenchantEnabled(value)
    if not ns.char then return end
    value = value and true or false
    -- Only a choice that differs from the automatic value is stored, so ticking the box back to
    -- what the profession says returns the character to "automatic".
    if value == ns.KnowsDisenchant() then
        ns.char.disenchant = nil
    else
        ns.char.disenchant = value
    end
    if ns.SyncBinding then ns.SyncBinding() end
    ns.FireMarksChanged() -- overlays, Baganator, list windows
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
