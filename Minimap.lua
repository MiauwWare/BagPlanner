-- BagPlanner: Minimap button
-- Left-click: list window (last tab). Ctrl-click: its Disenchanting tab. Alt-click: its Banking tab.
-- Right-click: settings. Shift-click: what's new. Drag: move around the minimap.
-- No libraries; same look and placement maths as the common minimap button library.
-- OnUpdate exists only while dragging.

local _, ns = ...

local ICON = "Interface\\AddOns\\BagPlanner\\media\\logo"
local RADIUS_PAD = 5

local rad, deg, cos, sin, sqrt, max, min = math.rad, math.deg, math.cos, math.sin, math.sqrt, math.max, math.min
local atan2 = math.atan2 or atan2

-- Per quadrant: true = round edge there, false = square corner.
local SHAPES = {
    ROUND = { true, true, true, true },
    SQUARE = { false, false, false, false },
    ["CORNER-TOPLEFT"] = { false, false, false, true },
    ["CORNER-TOPRIGHT"] = { false, false, true, false },
    ["CORNER-BOTTOMLEFT"] = { false, true, false, false },
    ["CORNER-BOTTOMRIGHT"] = { true, false, false, false },
    ["SIDE-LEFT"] = { false, true, false, true },
    ["SIDE-RIGHT"] = { true, false, true, false },
    ["SIDE-TOP"] = { false, false, true, true },
    ["SIDE-BOTTOM"] = { true, true, false, false },
    ["TRICORNER-TOPLEFT"] = { false, true, true, true },
    ["TRICORNER-TOPRIGHT"] = { true, false, true, true },
    ["TRICORNER-BOTTOMLEFT"] = { true, true, false, true },
    ["TRICORNER-BOTTOMRIGHT"] = { true, true, true, false },
}

local button

local function UpdatePosition()
    local angle = rad(ns.db.minimapAngle or 225)
    local x, y, q = cos(angle), sin(angle), 1
    if x < 0 then q = q + 1 end
    if y > 0 then q = q + 2 end
    local shape = SHAPES[GetMinimapShape and GetMinimapShape() or "ROUND"] or SHAPES.ROUND
    local w = Minimap:GetWidth() / 2 + RADIUS_PAD
    local h = Minimap:GetHeight() / 2 + RADIUS_PAD
    if shape[q] then
        x, y = x * w, y * h
    else
        x = max(-w, min(x * (sqrt(2 * w * w) - 10), w))
        y = max(-h, min(y * (sqrt(2 * h * h) - 10), h))
    end
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

local function OnDragUpdate()
    local mx, my = Minimap:GetCenter()
    local scale = Minimap:GetEffectiveScale()
    local px, py = GetCursorPosition()
    ns.db.minimapAngle = deg(atan2(py / scale - my, px / scale - mx)) % 360
    UpdatePosition()
end

local function OnEnter(self)
    if self.dragging then return end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("BagPlanner")
    local coins = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or GetCoinTextureString
    local marked, inBags, total = ns.GetSellSummary()
    if marked == 0 then
        GameTooltip:AddLine("Nothing is marked for sale.", 1, 1, 1)
    else
        GameTooltip:AddDoubleLine(("%d item(s) to sell"):format(inBags), coins(total), 1, 1, 1, 1, 1, 1)
        if marked > inBags then
            GameTooltip:AddLine(("%d more marked but not in your bags"):format(marked - inBags), 0.6, 0.6, 0.6)
        end
    end
    local deOn = ns.IsDisenchantEnabled()
    if deOn then
        local deMarked, deInBags, deTotal = ns.GetDisenchantSummary()
        if deMarked == 0 then
            GameTooltip:AddLine("Nothing is marked for disenchanting.", 1, 1, 1)
        else
            GameTooltip:AddDoubleLine((ns.KnowsDisenchant() and "%d item(s) to disenchant"
                or "%d item(s) to mail to your disenchanter"):format(deInBags),
                deTotal > 0 and ("~" .. coins(deTotal)) or "", 1, 1, 1, 1, 1, 1)
            if deMarked > deInBags then
                GameTooltip:AddLine(("%d more marked but not in your bags"):format(deMarked - deInBags), 0.6, 0.6, 0.6)
            end
        end
    end
    local ahMarked, ahInBags = ns.GetAuctionSummary()
    if ahMarked > 0 then
        GameTooltip:AddLine(("%d item(s) for the auction house"):format(ahInBags), 1, 1, 1)
        if ahMarked > ahInBags then
            GameTooltip:AddLine(("%d more marked but not in your bags"):format(ahMarked - ahInBags), 0.6, 0.6, 0.6)
        end
    end
    local bankMarked, bankInBags = ns.GetBankSummary()
    if bankMarked > 0 then -- no "nothing marked" line: most players never bank-plan
        GameTooltip:AddLine(("%d item(s) to put in the bank"):format(bankInBags), 1, 1, 1)
        if bankMarked > bankInBags then
            GameTooltip:AddLine(("%d more marked but not in your bags"):format(bankMarked - bankInBags), 0.6, 0.6, 0.6)
        end
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("|cffffd200Left-click|r  list window", 1, 1, 1)
    if deOn then GameTooltip:AddLine("|cffffd200Ctrl-click|r  disenchanting tab", 1, 1, 1) end
    GameTooltip:AddLine("|cffffd200Alt-click|r  banking tab", 1, 1, 1)
    GameTooltip:AddLine("|cffffd200Right-click|r  settings", 1, 1, 1)
    GameTooltip:AddLine("|cffffd200Shift-click|r  what's new", 1, 1, 1)
    GameTooltip:AddLine("|cffffd200Drag|r  move button", 1, 1, 1)
    GameTooltip:Show()
end

local function Create()
    button = CreateFrame("Button", "BagPlannerMinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local bg = button:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetSize(20, 20)
    bg:SetPoint("TOPLEFT", 7, -5)

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(ICON)
    icon:SetSize(17, 17)
    icon:SetPoint("TOPLEFT", 7, -6)
    icon:SetTexCoord(0.06, 0.94, 0.06, 0.94)
    button.icon = icon

    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")

    button:SetScript("OnClick", function(_, mouseButton)
        GameTooltip:Hide()
        if mouseButton == "RightButton" then
            if ns.OpenSettings then ns.OpenSettings() end
        elseif IsShiftKeyDown() then
            if ns.ToggleChangelog then ns.ToggleChangelog() end
        elseif IsControlKeyDown() then
            if ns.ToggleDisenchantList then ns.ToggleDisenchantList() end
        elseif IsAltKeyDown() then
            if ns.ToggleBankList then ns.ToggleBankList() end
        elseif ns.ToggleListWindow then
            ns.ToggleListWindow()
        end
    end)
    button:SetScript("OnMouseDown", function() icon:SetPoint("TOPLEFT", 8, -7) end)
    button:SetScript("OnMouseUp", function() icon:SetPoint("TOPLEFT", 7, -6) end)
    button:SetScript("OnEnter", OnEnter)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    button:SetScript("OnDragStart", function(self)
        self.dragging = true
        self:LockHighlight()
        GameTooltip:Hide()
        self:SetScript("OnUpdate", OnDragUpdate)
    end)
    button:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
        self.dragging = false
        self:UnlockHighlight()
        icon:SetPoint("TOPLEFT", 7, -6)
    end)

    UpdatePosition()
end

-- Shows/hides the button per the "showMinimap" setting (created the first time it is needed).
function ns.UpdateMinimapButton()
    if not ns.db then return end
    if ns.db.showMinimap then
        if not button then Create() end
        button:Show()
    elseif button then
        button:Hide()
    end
end

ns.RegisterEvent("PLAYER_LOGIN", ns.UpdateMinimapButton)
