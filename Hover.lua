-- BagPlanner: Hover + keybinds
-- Tracks which bag item (by GUID) the GameTooltip is showing, and binds the configured keys
-- (mark for sale; mark for disenchant, when disenchant planning is on) ONLY while such a tooltip
-- is visible (override bindings, out of combat). Outside of that the keys keep their normal function.

local _, ns = ...
local VP = ns.VP

local GameTooltip = GameTooltip
local InCombatLockdown = InCombatLockdown
local GetItemLocation = C_Item.GetItemLocation

local hoverGUID = nil

-- Insecure buttons the override bindings click. Not secure actions. Each owns its own binding.
local markButton = CreateFrame("Button", "BagPlannerMarkButton", UIParent)
markButton:Hide()
local deMarkButton = CreateFrame("Button", "BagPlannerDisenchantMarkButton", UIParent)
deMarkButton:Hide()

local boundKey, boundDEKey = nil, nil -- keys currently held as override bindings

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
    local want, wantDE = nil, nil
    if hoverGUID and ns.db then
        local key = ns.db.keybind
        if key and key ~= "" then want = key end
        local deKey = ns.db.deKeybind
        if deKey and deKey ~= "" and deKey ~= want and ns.IsDisenchantEnabled() then wantDE = deKey end
    end
    boundKey = SyncOne(markButton, boundKey, want)
    boundDEKey = SyncOne(deMarkButton, boundDEKey, wantDE)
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
    if not guid then return end
    local bag, slot = LocateBagItem(guid)
    if not bag then return end
    if hoverGUID ~= guid then
        hoverGUID = guid
        QueueSync()
    end
    ns.DecorateTooltip(GameTooltip, guid, bag, slot)
end

local function ClearHover()
    if hoverGUID then
        hoverGUID = nil
        QueueSync()
    end
end

-- Quest rewards have no GUID; the getter that built the tooltip tells them apart
-- (SetQuestItem = quest giver window, SetQuestLogItem = quest log / map). Same names on both clients.
local QUEST_REWARD_GETTERS = { GetQuestItem = true, GetQuestLogItem = true }

local function OnQuestRewardTooltip()
    local _, link = GameTooltip:GetItem()
    ns.DecorateRewardTooltip(GameTooltip, link)
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
        if tooltip ~= GameTooltip or not data then return end
        if data.guid then
            OnGameTooltipItem(data.guid)
        else
            local info = tooltip.GetPrimaryTooltipInfo and tooltip:GetPrimaryTooltipInfo()
            if info and QUEST_REWARD_GETTERS[info.getterName] then OnQuestRewardTooltip() end
        end
    end)
else
    -- Legacy fallback: no tooltip data system.
    hooksecurefunc(GameTooltip, "SetBagItem", function(_, bag, slot)
        OnGameTooltipItem(ns.GetGUID(bag, slot))
    end)
    hooksecurefunc(GameTooltip, "SetQuestItem", OnQuestRewardTooltip)
    hooksecurefunc(GameTooltip, "SetQuestLogItem", OnQuestRewardTooltip)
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
end

function ns.ToggleHovered() ToggleHoveredIn(ns.SellMarks) end
function ns.ToggleHoveredDisenchant()
    if ns.IsDisenchantEnabled() then ToggleHoveredIn(ns.DisenchantMarks) end
end

markButton:SetScript("OnClick", ns.ToggleHovered)
deMarkButton:SetScript("OnClick", ns.ToggleHoveredDisenchant)

ns.RegisterEvent("PLAYER_REGEN_DISABLED", function()
    -- Fires just before lockdown: drop the overrides so they can't get stuck.
    ClearOverrideBindings(markButton)
    ClearOverrideBindings(deMarkButton)
    boundKey, boundDEKey = nil, nil
end)
ns.RegisterEvent("PLAYER_REGEN_ENABLED", ns.SyncBinding)
