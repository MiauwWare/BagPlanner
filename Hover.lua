-- BagPlanner: Hover + keybinds
-- Tracks which bag item (by GUID) the GameTooltip is showing, and binds the configured keys
-- (mark for sale; mark for disenchant, when disenchant planning is on; mark for the bank or for the
-- auction house, for an item you carry) ONLY while such a tooltip is visible (override bindings, out of combat). Outside
-- of that the keys keep their normal function.

local _, ns = ...
local VP = ns.VP

local GameTooltip = GameTooltip
local InCombatLockdown = InCombatLockdown
local GetItemLocation = C_Item.GetItemLocation

local hoverGUID = nil
local hoverCarried = false -- the hovered item is in a carried bag (not the bank)

-- Insecure buttons the override bindings click. Not secure actions. Each owns its own binding.
local markButton = CreateFrame("Button", "BagPlannerMarkButton", UIParent)
markButton:Hide()
local deMarkButton = CreateFrame("Button", "BagPlannerDisenchantMarkButton", UIParent)
deMarkButton:Hide()
local bankMarkButton = CreateFrame("Button", "BagPlannerBankMarkButton", UIParent)
bankMarkButton:Hide()
local ahMarkButton = CreateFrame("Button", "BagPlannerAuctionMarkButton", UIParent)
ahMarkButton:Hide()

local boundKey, boundDEKey, boundBankKey, boundAHKey = nil, nil, nil, nil -- keys currently held as override bindings

-- Points button's override binding at want (nil = none). Returns the key now bound.
local function SyncOne(button, current, want)
    if want == current then return current end
    ClearOverrideBindings(button)
    if want then SetOverrideBindingClick(button, true, want, button:GetName(), "LeftButton") end
    return want
end

-- Bring the override bindings in line with the hover state.
function ns.SyncBinding()
    if InCombatLockdown() then return end -- bindings are protected in combat
    local want, wantDE, wantBank, wantAH = nil, nil, nil, nil
    if hoverGUID and ns.db then
        local key = ns.db.keybind
        if key and key ~= "" then want = key end
        local deKey = ns.db.deKeybind
        if deKey and deKey ~= "" and deKey ~= want and ns.IsDisenchantEnabled() then wantDE = deKey end
        -- An item in the bank is there already: its tooltip leaves the bank key alone.
        local bankKey = ns.db.bankKeybind
        if hoverCarried and bankKey and bankKey ~= "" and bankKey ~= want and bankKey ~= wantDE then
            wantBank = bankKey
        end
        local ahKey = ns.db.ahKeybind
        if hoverCarried and ahKey and ahKey ~= "" and ahKey ~= want and ahKey ~= wantDE and ahKey ~= wantBank
            and ns.Compat.HasAuctionHouse() then
            wantAH = ahKey
        end
    end
    boundKey = SyncOne(markButton, boundKey, want)
    boundDEKey = SyncOne(deMarkButton, boundDEKey, wantDE)
    boundBankKey = SyncOne(bankMarkButton, boundBankKey, wantBank)
    boundAHKey = SyncOne(ahMarkButton, boundAHKey, wantAH)
end

-- Deferred one frame so the clear -> refill on every tooltip refresh does not churn bindings.
local syncQueued = false
local function RunQueuedSync()
    syncQueued = false
    ns.SyncBinding()
end
local function QueueSync()
    if syncQueued then return end
    syncQueued = true
    C_Timer.After(0, RunQueuedSync)
end

-- Returns bag, slot if guid is an item in the player's bags (or bank, when open).
local function LocateBagItem(guid)
    if GetItemLocation then
        local ok, loc = pcall(GetItemLocation, guid)
        if ok and loc then
            if loc:IsBagAndSlot() then return loc:GetBagAndSlot() end
            return nil -- known item, but not in a bag (equipped etc.)
        end
    end
    return VP:FindInBags(guid, ns.bankOpen)
end
ns.LocateBagItem = LocateBagItem

-- Called for every item the real GameTooltip displays (initial + refreshes).
-- Returns true for an item in the bags (marks, hint, keybinds), false for any other item.
local function OnGameTooltipItem(guid)
    if not guid then return false end
    local bag, slot = LocateBagItem(guid)
    if not bag then return false end
    local carried = ns.IsCarriedBag(bag)
    if hoverGUID ~= guid or hoverCarried ~= carried then
        hoverGUID, hoverCarried = guid, carried
        QueueSync()
    end
    ns.DecorateTooltip(GameTooltip, guid, bag, slot)
    return true
end

local function ClearHover()
    if hoverGUID then
        hoverGUID, hoverCarried = nil, false
        QueueSync()
    end
end

-- Tooltips that show an item to the player: the game's own, chat links, the item tooltip embedded
-- in GameTooltip (world quest rewards), and addon tooltips named "NotGameTooltip..." (the
-- convention Auctionator and Syndicator decorate too). Hidden scanning tooltips
-- (Baganator/Syndicator etc.) are ignored on purpose: nobody sees them.
local function IsDisplayTooltip(tooltip)
    if tooltip == GameTooltip or tooltip == ItemRefTooltip or tooltip == GameTooltipTooltip then return true end
    if tooltip:IsForbidden() then return false end
    local name = tooltip:GetName()
    return name ~= nil and name:find("^NotGameTooltip") ~= nil
end

local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GetItemInfoInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant

-- The link of the item a tooltip shows. data.hyperlink can name another item than data.id
-- (a recipe can carry its product's link): then the shown item's own link.
local function ShownItemLink(tooltip, data)
    local link = data.hyperlink
    if not link and tooltip.GetItem then link = select(2, tooltip:GetItem()) end
    if data.id and not (link and GetItemInfoInstant(link) == data.id) then
        link = select(2, GetItemInfo(data.id))
    end
    return link
end

-- Any item that is not in the bags: trade window, profession window, loot, mail, merchant,
-- quest rewards, equipped items, chat links... Only the disenchant info: there is nothing to mark.
local function OnOtherItem(tooltip, data)
    if not ns.ShowsDisenchantInfo() then return end
    local info = tooltip.GetPrimaryTooltipInfo and tooltip:GetPrimaryTooltipInfo()
    if info and info.excludeLines then return end -- a reduced tooltip; Auctionator/Syndicator skip it too
    ns.DecorateItemTooltip(tooltip, ShownItemLink(tooltip, data), data.guid)
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
        if not (data and IsDisplayTooltip(tooltip)) then return end
        if tooltip == GameTooltip and OnGameTooltipItem(data.guid) then return end
        OnOtherItem(tooltip, data)
    end)
else
    -- Legacy fallback: no tooltip data system (both supported clients have it).
    hooksecurefunc(GameTooltip, "SetBagItem", function(_, bag, slot)
        OnGameTooltipItem(ns.GetGUID(bag, slot))
    end)
    local function OnOtherSetter(tooltip)
        if ns.ShowsDisenchantInfo() then ns.DecorateItemTooltip(tooltip, select(2, tooltip:GetItem())) end
    end
    for _, method in ipairs({ "SetHyperlink", "SetItemByID", "SetInventoryItem", "SetMerchantItem",
        "SetBuybackItem", "SetLootItem", "SetLootRollItem", "SetQuestItem", "SetQuestLogItem",
        "SetTradePlayerItem", "SetTradeTargetItem", "SetTradeSkillItem", "SetCraftItem", "SetInboxItem",
        "SetSendMailItem", "SetAuctionItem", "SetGuildBankItem" }) do
        if GameTooltip[method] then hooksecurefunc(GameTooltip, method, OnOtherSetter) end
    end
    hooksecurefunc(ItemRefTooltip, "SetHyperlink", OnOtherSetter)
end

-- Every (re)build clears the tooltip first; the post-call above refills hover.
GameTooltip:HookScript("OnTooltipCleared", ClearHover)
GameTooltip:HookScript("OnHide", ClearHover)

local function ToggleHoveredIn(set)
    local guid = hoverGUID
    if not (guid and GameTooltip:IsShown()) then return end
    local bag, slot = LocateBagItem(guid)
    if not bag or ns.GetGUID(bag, slot) ~= guid then return end
    local state, reason = set:Toggle(bag, slot)
    if state == nil then
        ns.Print(reason)
        return
    end
    -- Rebuild the tooltip so the "Marked for ..." line appears/disappears.
    if GameTooltip.RefreshData then
        GameTooltip:RefreshData()
    else
        GameTooltip:SetBagItem(bag, slot)
    end
    return state
end

function ns.ToggleHovered() ToggleHoveredIn(ns.SellMarks) end
function ns.ToggleHoveredDisenchant()
    if ns.IsDisenchantEnabled() then ToggleHoveredIn(ns.DisenchantMarks) end
end
function ns.ToggleHoveredBank()
    -- Marked while standing at the bank: it goes in right away (Depositor.lua decides).
    if ToggleHoveredIn(ns.BankMarks) and ns.Depositor then ns.Depositor:OnItemMarked() end
end
function ns.ToggleHoveredAuction()
    if ns.Compat.HasAuctionHouse() then ToggleHoveredIn(ns.AuctionMarks) end
end

markButton:SetScript("OnClick", ns.ToggleHovered)
deMarkButton:SetScript("OnClick", ns.ToggleHoveredDisenchant)
bankMarkButton:SetScript("OnClick", ns.ToggleHoveredBank)
ahMarkButton:SetScript("OnClick", ns.ToggleHoveredAuction)

ns.RegisterEvent("PLAYER_REGEN_DISABLED", function()
    -- Fires just before lockdown: drop the overrides so they can't get stuck.
    ClearOverrideBindings(markButton)
    ClearOverrideBindings(deMarkButton)
    ClearOverrideBindings(bankMarkButton)
    ClearOverrideBindings(ahMarkButton)
    boundKey, boundDEKey, boundBankKey, boundAHKey = nil, nil, nil, nil
end)
ns.RegisterEvent("PLAYER_REGEN_ENABLED", ns.SyncBinding)
