-- VendorPlanner: Visuals
-- Tooltip line, coin overlay on default Blizzard bag slots, Baganator corner widget.
-- Performance: when nothing is marked, no GUID lookups happen at all.

local _, ns = ...
local VP = ns.VP

local COIN_ICON = "Interface\\Buttons\\UI-GroupLoot-Coin-Up"
local MARKED_LINE = "|T" .. COIN_ICON .. ":0|t |cffff7f3fMarked for sale (VendorPlanner)|r"

---------------------------------------------------------------------------
-- Tooltip (called from Hover.lua for bag items shown in GameTooltip)
---------------------------------------------------------------------------

local function KeyText(key)
    return GetBindingText and GetBindingText(key) or key
end

function ns.DecorateTooltip(tooltip, guid)
    local db = ns.db
    if not db then return end
    local key = db.keybind
    local hasKey = key and key ~= ""
    if VP:IsMarked(guid) then
        tooltip:AddLine(MARKED_LINE)
        if hasKey then tooltip:AddLine("Press " .. KeyText(key) .. " to unmark", 0.6, 0.6, 0.6) end
        tooltip:Show()
    elseif db.showHint and hasKey then
        tooltip:AddLine("VendorPlanner: press " .. KeyText(key) .. " to mark for sale", 0.6, 0.6, 0.6)
        tooltip:Show()
    end
end

---------------------------------------------------------------------------
-- Default Blizzard bags
---------------------------------------------------------------------------

local shown = {} -- [button] = true while its overlay is visible

local function UpdateButton(button, bag, slot)
    if bag and bag >= 0 and VP:IsSlotMarked(bag, slot) then
        local tex = button.VendorPlannerMark
        if not tex then
            tex = button:CreateTexture(nil, "OVERLAY", nil, 7)
            tex:SetTexture(COIN_ICON)
            tex:SetSize(16, 16)
            tex:SetPoint("TOPLEFT", button, "TOPLEFT", 1, -1)
            button.VendorPlannerMark = tex
        end
        tex:Show()
        shown[button] = true
    elseif shown[button] then
        button.VendorPlannerMark:Hide()
        shown[button] = nil
    end
end

local function HideAll()
    for button in pairs(shown) do
        button.VendorPlannerMark:Hide()
        shown[button] = nil
    end
end

local function UpdateContainerFrame(frame)
    if not (frame and frame:IsShown()) then return end
    if not (ns.db and ns.db.showOverlay and VP:HasMarks()) then
        if next(shown) then HideAll() end
        return
    end
    if frame.EnumerateValidItems then
        for _, button in frame:EnumerateValidItems() do
            local bag = button.GetBagID and button:GetBagID() or button:GetParent():GetID()
            UpdateButton(button, bag, button:GetID())
        end
        return
    end
    local name = frame:GetName()
    if not name then return end
    for i = 1, (frame.size or 36) do
        local button = _G[name .. "Item" .. i]
        if button then UpdateButton(button, button:GetParent():GetID(), button:GetID()) end
    end
end

local NUM_FRAMES = NUM_CONTAINER_FRAMES or 13

local function UpdateAllContainerFrames()
    if not (ns.db and ns.db.showOverlay and VP:HasMarks()) then
        if next(shown) then HideAll() end
        return
    end
    for i = 1, NUM_FRAMES do
        UpdateContainerFrame(_G["ContainerFrame" .. i])
    end
end

-- Blizzard already re-renders open bags on every bag change; piggy-back on that
-- instead of listening to BAG_UPDATE ourselves.
local function HookContainerFrames()
    for i = 1, NUM_FRAMES do
        local frame = _G["ContainerFrame" .. i]
        if frame then
            frame:HookScript("OnShow", UpdateContainerFrame)
            if type(frame.UpdateItems) == "function" then
                hooksecurefunc(frame, "UpdateItems", UpdateContainerFrame)
            end
        end
    end
    if type(ContainerFrame_Update) == "function" then
        hooksecurefunc("ContainerFrame_Update", UpdateContainerFrame)
    end
end

---------------------------------------------------------------------------
-- Baganator
---------------------------------------------------------------------------

local baganator = Baganator and Baganator.API

local function RegisterBaganator()
    if not (baganator and baganator.RegisterCornerWidget) then return end
    baganator.RegisterCornerWidget("VendorPlanner: marked for sale", "vendorplanner_marked",
        function(_, details)
            if not (details and VP:HasMarks()) then return false end
            return VP:IsMarked(details.guid)
        end,
        function(itemButton)
            local tex = itemButton:CreateTexture(nil, "OVERLAY")
            tex:SetTexture(COIN_ICON)
            tex:SetSize(16, 16)
            return tex
        end,
        { corner = "top_right", priority = 1 })
end

---------------------------------------------------------------------------
-- Wiring
---------------------------------------------------------------------------

function ns.RefreshVisuals()
    UpdateAllContainerFrames()
    if baganator and baganator.RequestItemButtonsRefresh then
        -- Widgets only. The default reason also includes "Searches", which makes Baganator's
        -- category view re-categorize and re-layout every item: the hitch on each keypress.
        local reasons = Baganator.Constants and Baganator.Constants.RefreshReason
        baganator.RequestItemButtonsRefresh(reasons and reasons.ItemWidgets and { reasons.ItemWidgets } or nil)
    end
end

ns.OnMarksChanged(ns.RefreshVisuals)

HookContainerFrames()
RegisterBaganator()
