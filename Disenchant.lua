-- VendorPlanner: Disenchant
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

local CALLER = "VendorPlanner"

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
