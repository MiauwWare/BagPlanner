-- BagPlanner: Auto-plan tab of the list window
-- A live preview of what the rules (Planner.lua) do with the items in your bags, grouped:
--   Sell (23)                         4g 12s      <- planned for sale, with the vendor value
--   Disenchant (3)                    ~2g 10s     <- planned for disenchanting (or mailing to the enchanter)
--   No longer planned (1)                         <- Auto-plan's own marks that Apply removes
--   Kept (41)                   click to show     <- folded; each row says why it is kept
-- A gold bar marks the rows Apply changes. Apply (footer) makes the marks follow the plan; Rules
-- shows the rules in place of the list (drawn from ns.PLAN_RULES, like the settings page). Right-click
-- an item: always keep that item type (keep list, all characters), or plan it again.
-- Built on first show; the plan is rebuilt on each refresh while the tab shows (bag events only while
-- the window is open, ListWindow.lua).

local _, ns = ...
local window = ns.ListWindow

local FOOTER_H = 34
local ICON = "Interface\\AddOns\\BagPlanner\\media\\logo"
local INDENT = 22
local DE_COLOR = "|cffc080ff"
local CoinText = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or GetCoinTextureString

local plan              -- the plan shown (last refresh)
local showKept = false  -- the Kept group unfolded
local showRules = false -- the Rules view in place of the list
local applyButton, rulesButton, rulesScroll
local controls = {}     -- Rules view widgets: { rule, widget, label }
local keepListLine, clearKeepButton

---------------------------------------------------------------------------
-- The preview
---------------------------------------------------------------------------

local function ByValue(a, b)
    local av, bv = a.value or 0, b.value or 0
    if av ~= bv then return av > bv end
    return a.name < b.name
end

local function ByNote(a, b)
    if a.note ~= b.note then return (a.note or "") < (b.note or "") end
    return a.name < b.name
end

local function Collect(out)
    plan = ns.Plan.Build()
    local sell, de, remove, kept = {}, {}, {}, {}
    for _, e in ipairs(plan.entries) do
        if e.action == "sell" then sell[#sell + 1] = e
        elseif e.action == "disenchant" then de[#de + 1] = e
        elseif e.change == "remove" then remove[#remove + 1] = e
        else kept[#kept + 1] = e end
    end
    table.sort(sell, ByValue)
    table.sort(de, ByValue)
    table.sort(remove, ByNote)
    table.sort(kept, ByNote)
    local function Add(list)
        for _, e in ipairs(list) do out[#out + 1] = e end
    end
    if #sell > 0 then
        out[#out + 1] = { header = true, text = ("Sell (%d)"):format(#sell), value = plan.sellValue,
            tooltip = "Marked for sale: sold at your next vendor (Vendoring tab)." }
        Add(sell)
    end
    if #de > 0 then
        local enchanter = ns.KnowsDisenchant()
        out[#out + 1] = { header = true, value = plan.deValue,
            text = (enchanter and "Disenchant (%d)" or "Disenchant: mail to your enchanter (%d)"):format(#de),
            tooltip = enchanter and "Marked for disenchanting: the Disenchanting tab disenchants them one per click."
                or "Marked for disenchanting: mailed to your enchanter from the Disenchanting tab or the mail window." }
        Add(de)
    end
    if #remove > 0 then
        out[#out + 1] = { header = true, text = ("No longer planned (%d)"):format(#remove), note = "unmarked on Apply",
            tooltip = "Auto-plan marked these earlier, but the rules keep them now. Apply removes those marks." }
        Add(remove)
    end
    if #kept > 0 then
        out[#out + 1] = { header = true, kind = "kept", text = ("Kept (%d)"):format(#kept),
            note = showKept and "click to hide" or "click to show",
            tooltip = "Items the rules keep, each with the reason. Right-click one to always keep it, or to plan it again." }
        if showKept then Add(kept) end
    end
    return plan.sellValue
end

local function TotalText()
    if not plan then return "" end
    local text = CoinText(plan.sellValue)
    if plan.deValue > 0 then text = text .. "  " .. DE_COLOR .. "+|r ~" .. CoinText(plan.deValue) end
    return text
end

local function TooltipLines(e, tooltip)
    tooltip:AddLine(" ")
    if e.action then
        tooltip:AddLine(e.action == "sell" and "Auto-plan: sell" or (DE_COLOR .. "Auto-plan: disenchant|r"), 1, 0.82, 0)
        if e.detail then tooltip:AddLine(e.detail, 1, 1, 1, true) end
        tooltip:AddLine(e.change == "add" and "Marked when you click Apply." or "Already marked by Auto-plan.",
            0.6, 0.6, 0.6, true)
    else
        tooltip:AddLine("Auto-plan: keep (" .. (e.note or "") .. ")", 1, 0.82, 0)
        if e.detail then tooltip:AddLine(e.detail, 1, 1, 1, true) end
        if e.change == "remove" then
            tooltip:AddLine("Auto-plan's mark on it is removed when you click Apply.", 0.6, 0.6, 0.6, true)
        end
    end
    local hint
    if ns.Plan.IsSkipped(e.guid) then
        hint = "Right-click: plan it again"
    elseif ns.Plan.IsKept(e.itemID) then
        hint = "Right-click: stop always keeping this item"
    else
        hint = "Right-click: always keep this item (every copy, on all your characters)"
    end
    tooltip:AddLine(hint, 0.6, 0.6, 0.6, true)
end

local function OnRightClick(e)
    if ns.Plan.IsSkipped(e.guid) then
        ns.Plan.Unskip(e.guid)
    else
        ns.Plan.ToggleKeep(e.itemID)
    end
end

local function OnHeaderClick(e)
    if e.kind == "kept" then
        showKept = not showKept
        window:Refresh()
    end
end

-- Gold bar: Apply changes this row (marks it, or removes Auto-plan's mark).
local function DecorateRow(row, e)
    row:SetMarker(e.change ~= nil)
end

---------------------------------------------------------------------------
-- Footer: Rules + Apply
---------------------------------------------------------------------------

local function SyncButtons()
    if not applyButton then return end
    rulesButton:SetText(showRules and "Show plan" or "Rules")
    local adds, removes = plan and plan.adds or 0, plan and plan.removes or 0
    if adds + removes == 0 then
        applyButton:SetText("Your bags follow the plan")
        applyButton:SetEnabled(false)
    else
        local parts = {}
        if adds > 0 then parts[#parts + 1] = "mark " .. adds end
        if removes > 0 then parts[#parts + 1] = "unmark " .. removes end
        applyButton:SetText("Apply: " .. table.concat(parts, ", "))
        applyButton:SetEnabled(true)
    end
end

local function ApplyOnEnter(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Apply the plan", 1, 1, 1)
    GameTooltip:AddLine("Marks the planned items (gold bar) for sale or for disenchanting, and removes "
        .. "Auto-plan's marks the rules no longer want. Marks you made yourself are never touched.",
        0.6, 0.6, 0.6, true)
    if ns.db and ns.db.planOnVendor then
        GameTooltip:AddLine("Also done by itself each time you open a vendor (Rules).", 0.6, 0.6, 0.6, true)
    end
    GameTooltip:Show()
end

---------------------------------------------------------------------------
-- Rules view
---------------------------------------------------------------------------

local function KeepListCount()
    local n = 0
    for _, kept in pairs(ns.db.planKeepList) do
        if kept == true then n = n + 1 end
    end
    return n
end

local function SyncRules()
    if not rulesScroll then return end
    local db = ns.db
    for _, c in ipairs(controls) do
        local rule = c.rule
        local enabled = not rule.parent or db[rule.parent] and true or false
        local value = db[rule.key]
        if rule.type == "bool" then
            c.widget:SetChecked(value and true or false)
        elseif rule.type == "quality" then
            c.widget:SetText(ns.PlanQualityText(value))
        elseif rule.type == "number" and not c.widget:HasFocus() then
            c.widget:SetText(tostring(value))
        end
        c.widget:SetEnabled(enabled)
        c.label:SetTextColor(enabled and 1 or 0.5, enabled and 1 or 0.5, enabled and 1 or 0.5)
    end
    local n = KeepListCount()
    keepListLine:SetText(("Your keep list: %d item%s. Right-click an item in the plan to add or remove one.")
        :format(n, n == 1 and "" or "s"))
    clearKeepButton:SetEnabled(n > 0 or next(ns.db.planKeepList) ~= nil)
end

local function RulesChanged()
    SyncRules()
    ns.OnPlanRulesChanged()
end

local function RuleOnEnter(self)
    local rule = self.rule
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(rule.label, 1, 1, 1)
    if rule.tooltip then GameTooltip:AddLine(rule.tooltip, 0.8, 0.8, 0.8, true) end
    if rule.type == "quality" then GameTooltip:AddLine("Click: higher, right-click: lower.", 0.6, 0.6, 0.6) end
    GameTooltip:Show()
end

local function SaveNumber(box)
    local rule = box.rule
    local v = tonumber(box:GetText())
    if v then
        v = math.max(rule.min, math.min(rule.max, math.floor(v + 0.5)))
        ns.db[rule.key] = v
    end
    RulesChanged()
end

StaticPopupDialogs["BAGPLANNER_CLEAR_KEEPLIST"] = {
    text = "Empty your Auto-plan keep list? Items you chose to always keep can be planned again. "
        .. "(The hearthstone and profession tools stay kept.)",
    button1 = YES,
    button2 = NO,
    OnAccept = function() ns.Plan.ClearKeepList() end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

local function BuildRules(frame)
    rulesScroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    rulesScroll:SetPoint("TOPLEFT", frame.Scroll, "TOPLEFT")
    rulesScroll:SetPoint("BOTTOMRIGHT", frame.Scroll, "BOTTOMRIGHT")
    local content = CreateFrame("Frame", nil, rulesScroll)
    content:SetSize(math.max(200, frame.Scroll:GetWidth()), 1)
    rulesScroll:SetScrollChild(content)
    rulesScroll:SetScript("OnSizeChanged", function(_, w) content:SetWidth(w) end)

    local y = -2
    for _, rule in ipairs(ns.PLAN_RULES) do
        if rule.section then
            if y < -2 then y = y - 8 end
            local title = content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            title:SetPoint("TOPLEFT", 2, y)
            title:SetText(rule.section)
            y = y - 20
        else
            local x = rule.parent and INDENT or 0
            local label = content:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            label:SetJustifyH("LEFT")
            label:SetText(rule.short or rule.label)
            local widget
            if rule.type == "bool" then
                widget = CreateFrame("CheckButton", nil, content, "UICheckButtonTemplate")
                widget:SetSize(24, 24)
                widget:SetPoint("TOPLEFT", x, y + 2)
                widget:SetScript("OnClick", function(self)
                    ns.db[rule.key] = self:GetChecked() and true or false
                    RulesChanged()
                end)
                label:SetPoint("LEFT", widget, "RIGHT", 2, 0)
                label:SetPoint("RIGHT", content, "RIGHT", -4, 0)
            elseif rule.type == "quality" then
                widget = CreateFrame("Button", nil, content, "UIPanelButtonTemplate")
                widget:SetSize(96, 20)
                widget:SetPoint("TOPRIGHT", content, "TOPRIGHT", -4, y)
                widget:RegisterForClicks("LeftButtonUp", "RightButtonUp")
                widget:SetScript("OnClick", function(_, mouseButton)
                    local v = (ns.db[rule.key] or 1) + (mouseButton == "RightButton" and -1 or 1)
                    if v > ns.PLAN_QUALITY_MAX then v = ns.PLAN_QUALITY_MIN end
                    if v < ns.PLAN_QUALITY_MIN then v = ns.PLAN_QUALITY_MAX end
                    ns.db[rule.key] = v
                    RulesChanged()
                end)
                label:SetPoint("TOPLEFT", x + 26, y - 3)
                label:SetPoint("RIGHT", widget, "LEFT", -6, 0)
            elseif rule.type == "number" then
                widget = CreateFrame("EditBox", nil, content, "InputBoxTemplate")
                widget:SetSize(44, 20)
                widget:SetPoint("TOPRIGHT", content, "TOPRIGHT", -18, y)
                widget:SetAutoFocus(false)
                widget:SetNumeric(true)
                widget:SetMaxLetters(4)
                widget:SetJustifyH("RIGHT")
                widget:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
                widget:SetScript("OnEscapePressed", function(self)
                    self.cancel = true
                    self:ClearFocus()
                end)
                widget:SetScript("OnEditFocusLost", function(self)
                    if self.cancel then
                        self.cancel = nil
                        SyncRules()
                    else
                        SaveNumber(self)
                    end
                end)
                local unit = content:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
                unit:SetPoint("LEFT", widget, "RIGHT", 3, 0)
                unit:SetText(rule.unit or "")
                label:SetPoint("TOPLEFT", x + 26, y - 3)
                label:SetPoint("RIGHT", widget, "LEFT", -8, 0)
            end
            widget.rule = rule
            widget:SetScript("OnEnter", RuleOnEnter)
            widget:SetScript("OnLeave", GameTooltip_Hide)
            if widget.SetMotionScriptsWhileDisabled then widget:SetMotionScriptsWhileDisabled(true) end
            controls[#controls + 1] = { rule = rule, widget = widget, label = label }
            y = y - 24
        end
    end

    y = y - 8
    keepListLine = content:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    keepListLine:SetPoint("TOPLEFT", 2, y)
    keepListLine:SetPoint("RIGHT", content, "RIGHT", -4, 0)
    keepListLine:SetJustifyH("LEFT")
    y = y - 30
    clearKeepButton = CreateFrame("Button", nil, content, "UIPanelButtonTemplate")
    clearKeepButton:SetSize(150, 22)
    clearKeepButton:SetPoint("TOPLEFT", 0, y)
    clearKeepButton:SetText("Empty keep list")
    clearKeepButton:SetScript("OnClick", function() StaticPopup_Show("BAGPLANNER_CLEAR_KEEPLIST") end)
    y = y - 26
    local note = content:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    note:SetPoint("TOPLEFT", 2, y - 4)
    note:SetPoint("RIGHT", content, "RIGHT", -4, 0)
    note:SetJustifyH("LEFT")
    note:SetText("Always kept: items you marked yourself, quest items, keys, ammo, bags, mounts, pets, toys, "
        .. "shirts and tabards, your hearthstone and profession tools. Also in Options > AddOns > BagPlanner > Auto-plan.")
    content:SetHeight(-y + 50)
end

local function SetRulesShown(frame, shown)
    showRules = shown
    if shown and not rulesScroll then BuildRules(frame) end
    if rulesScroll then rulesScroll:SetShown(shown) end
    SyncRules()
    SyncButtons()
end

---------------------------------------------------------------------------
-- The tab
---------------------------------------------------------------------------

local function Create(frame)
    rulesButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    rulesButton:SetSize(96, 24)
    rulesButton:SetPoint("BOTTOMLEFT", 12, 8)
    rulesButton:SetScript("OnClick", function()
        SetRulesShown(frame, not showRules)
        window:Refresh()
    end)

    applyButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    applyButton:SetHeight(24)
    applyButton:SetPoint("BOTTOMLEFT", rulesButton, "BOTTOMRIGHT", 6, 0)
    applyButton:SetPoint("BOTTOMRIGHT", -26, 8) -- clear of the resize grip
    applyButton:SetScript("OnClick", function() ns.Plan.Apply() end) -- the list refreshes (OnMarksChanged)
    applyButton:SetScript("OnEnter", ApplyOnEnter)
    applyButton:SetScript("OnLeave", GameTooltip_Hide)
    if applyButton.SetMotionScriptsWhileDisabled then applyButton:SetMotionScriptsWhileDisabled(true) end
    SyncButtons()
end

window:AddTab({
    key = "plan",
    label = "Auto-plan",
    icon = ICON,
    collect = Collect,
    count = function() return nil end, -- no number on the tab (it would need a plan on every refresh)
    totalLabel = "Planned",
    totalText = TotalText,
    emptyText = "Your bags are empty.",
    footerHeight = FOOTER_H,
    onCreate = Create,
    onSelect = function(frame)
        rulesButton:Show()
        applyButton:Show()
        if rulesScroll then rulesScroll:SetShown(showRules) end
    end,
    onDeselect = function()
        if rulesButton then rulesButton:Hide() end
        if applyButton then applyButton:Hide() end
        if rulesScroll then rulesScroll:Hide() end
    end,
    onEntries = function()
        SyncButtons()
        if showRules then SyncRules() end
    end,
    decorateRow = DecorateRow,
    tooltipLines = TooltipLines,
    onRightClick = OnRightClick,
    onHeaderClick = OnHeaderClick,
    coversList = function() return showRules end,
})

-- Toggles the window on the Auto-plan tab.
function ns.TogglePlanList() window:Toggle("plan") end
