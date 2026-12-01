-- VendorPlanner: Hover + keybind
-- Tracks which bag item (by GUID) the GameTooltip is showing, and binds the
-- configured key ONLY while such a tooltip is visible (override binding, out of
-- combat). Outside of that the key keeps its normal function.

local _, ns = ...
local VP = ns.VP

local GameTooltip = GameTooltip
local InCombatLockdown = InCombatLockdown
local GetItemLocation = C_Item.GetItemLocation

local hoverGUID = nil

-- Insecure button the override binding clicks. Not a secure action.
local markButton = CreateFrame("Button", "VendorPlannerMarkButton", UIParent)
markButton:Hide()

local boundKey = nil -- key currently held as an override binding

-- Bring the override binding in line with the hover state.
function ns.SyncBinding()
    if InCombatLockdown() then return end -- bindings are protected in combat
    local want = nil
    if hoverGUID and ns.db then
        local key = ns.db.keybind
        if key and key ~= "" then want = key end
    end
    if want == boundKey then return end
    ClearOverrideBindings(markButton)
    boundKey = nil
    if want then
        SetOverrideBindingClick(markButton, true, want, "VendorPlannerMarkButton", "LeftButton")
        boundKey = want
    end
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
-- Scanning tooltips (Baganator/Syndicator etc.) are ignored on purpose.
local function OnGameTooltipItem(guid)
    if guid and LocateBagItem(guid) then
        if hoverGUID ~= guid then
            hoverGUID = guid
            QueueSync()
        end
        ns.DecorateTooltip(GameTooltip, guid)
    end
end

local function ClearHover()
    if hoverGUID then
        hoverGUID = nil
        QueueSync()
    end
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
        if tooltip == GameTooltip and data then OnGameTooltipItem(data.guid) end
    end)
else
    -- Legacy fallback: no tooltip data system.
    hooksecurefunc(GameTooltip, "SetBagItem", function(_, bag, slot)
        OnGameTooltipItem(ns.GetGUID(bag, slot))
    end)
end

-- Every (re)build clears the tooltip first; the post-call above refills hover.
GameTooltip:HookScript("OnTooltipCleared", ClearHover)
GameTooltip:HookScript("OnHide", ClearHover)

function ns.ToggleHovered()
    local guid = hoverGUID
    if not (guid and GameTooltip:IsShown()) then return end
    local bag, slot = LocateBagItem(guid)
    if not bag or ns.GetGUID(bag, slot) ~= guid then return end
    local state, reason = VP:Toggle(bag, slot)
    if state == nil then
        ns.Print(reason)
        return
    end
    -- Rebuild the tooltip so the "Marked for sale" line appears/disappears.
    if GameTooltip.RefreshData then
        GameTooltip:RefreshData()
    else
        GameTooltip:SetBagItem(bag, slot)
    end
end

markButton:SetScript("OnClick", ns.ToggleHovered)

ns.RegisterEvent("PLAYER_REGEN_DISABLED", function()
    -- Fires just before lockdown: drop the override so it can't get stuck.
    ClearOverrideBindings(markButton)
    boundKey = nil
end)
ns.RegisterEvent("PLAYER_REGEN_ENABLED", ns.SyncBinding)
