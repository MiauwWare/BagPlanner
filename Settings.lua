-- VendorPlanner: Settings (Esc > Options > AddOns > VendorPlanner)
-- Built on Blizzard's vertical settings layout so every option shows up in the
-- Options search box. Rows are created lazily by Blizzard (only when viewed).

local _, ns = ...
local VP = ns.VP

---------------------------------------------------------------------------
-- Key capture helpers
---------------------------------------------------------------------------

local MODIFIER_KEYS = {
    LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true,
    LALT = true, RALT = true, LMETA = true, RMETA = true,
}

local function WithModifiers(key)
    local prefix = ""
    if IsAltKeyDown() then prefix = prefix .. "ALT-" end
    if IsControlKeyDown() then prefix = prefix .. "CTRL-" end
    if IsShiftKeyDown() then prefix = prefix .. "SHIFT-" end
    if IsMetaKeyDown and IsMetaKeyDown() then prefix = prefix .. "META-" end
    return prefix .. key
end

local function KeyText(key)
    if not key or key == "" then return NOT_BOUND or "Not Bound" end
    return GetBindingText and GetBindingText(key) or key
end

local function WarnIfBound(key)
    if not key or key == "" then return end
    local action = GetBindingAction and GetBindingAction(key)
    if action and action ~= "" then
        ns.Print(("%s is also bound to '%s'. While you hover a bag item, VendorPlanner takes priority."):format(
            KeyText(key), GetBindingName and GetBindingName(action) or action))
    end
end

---------------------------------------------------------------------------
-- Keybind row (mixin for VendorPlannerKeybindRowTemplate)
---------------------------------------------------------------------------

VendorPlannerKeybindRowMixin = {}
local KeyRow = VendorPlannerKeybindRowMixin

local LABEL_INSET = 37

local function StopCapture(row)
    row.capturing = false
    local button = row.Button
    -- IMPORTANT: an OnKeyDown script implicitly enables keyboard input and the frame then
    -- swallows every key press. Only attach it while capturing; always remove it here.
    button:SetScript("OnKeyDown", nil)
    button:EnableKeyboard(false)
    row:Refresh()
end

local function Capture(row, key)
    if row.data then row.data.setting:SetValue(key) end
    StopCapture(row)
end

local function OnCaptureKeyDown(button, key)
    local row = button:GetParent()
    if MODIFIER_KEYS[key] then return end
    if key == "ESCAPE" then StopCapture(row) return end
    Capture(row, WithModifiers(key))
end

local function StartCapture(row)
    row.capturing = true
    local button = row.Button
    button:SetScript("OnKeyDown", OnCaptureKeyDown)
    button:EnableKeyboard(true)
    button:SetText("Press a key...")
end

local function OnButtonClick(button, mouseButton)
    local row = button:GetParent()
    if row.capturing then
        -- Any click while capturing cancels. Mouse buttons are not accepted as keys: WoW does not
        -- fire mouse-button bindings while the cursor is over a UI frame such as a bag slot.
        StopCapture(row)
        return
    end
    if mouseButton == "RightButton" then
        if row.data then row.data.setting:SetValue("") end
    elseif mouseButton == "LeftButton" then
        StartCapture(row)
    end
end

local function OnSettingChanged(row)
    row:Refresh()
end

local function SetUpOnFirstInit(row)
    if row.cbrHandles then return end
    row.cbrHandles = Settings.CreateCallbackHandleContainer()
    Mixin(row.Tooltip, DefaultTooltipMixin)
    row.Tooltip:OnLoad()
    local button = row.Button
    button:RegisterForClicks("AnyUp")
    button:SetScript("OnClick", OnButtonClick)
    button:SetScript("OnHide", function(b)
        local r = b:GetParent()
        if r.capturing then StopCapture(r) end
    end)
end

function KeyRow:Init(initializer)
    SetUpOnFirstInit(self)
    self.data = initializer.data
    self.Text:SetText(initializer:GetName())
    self.Text:SetPoint("LEFT", self, "LEFT", LABEL_INSET, 0)
    self.Text:SetPoint("RIGHT", self, "CENTER", -85, 0)
    self.Tooltip:SetTooltipFunc(function()
        Settings.InitTooltip(initializer:GetName(), initializer:GetTooltip())
    end)
    self.cbrHandles:SetOnValueChangedCallback(self.data.setting:GetVariable(), OnSettingChanged, self)
    self:Refresh()
end

function KeyRow:Refresh()
    if self.capturing or not self.data then return end
    self.Button:SetText(KeyText(self.data.setting:GetValue()))
end

function KeyRow:Release()
    if self.capturing then StopCapture(self) end
    self.cbrHandles:Unregister()
    self.data = nil
end

---------------------------------------------------------------------------
-- Text row (credit)
---------------------------------------------------------------------------

VendorPlannerTextRowMixin = {}
function VendorPlannerTextRowMixin:Init(initializer)
    self.Text:SetText(initializer.data and initializer.data.text or "")
end

---------------------------------------------------------------------------
-- Category
---------------------------------------------------------------------------

StaticPopupDialogs["VENDORPLANNER_CLEAR_ALL"] = {
    text = "Unmark all items marked for sale by VendorPlanner?",
    button1 = YES,
    button2 = NO,
    OnAccept = function() VP:UnmarkAll() end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
}

local category

local function BuildSettings()
    if not (Settings and Settings.RegisterVerticalLayoutCategory and Settings.RegisterProxySetting) then
        return
    end
    local layout
    category, layout = Settings.RegisterVerticalLayoutCategory("VendorPlanner")

    local function Proxy(key, varType, label, onSet)
        return Settings.RegisterProxySetting(category, "VendorPlanner_" .. key, varType, label, ns.DEFAULTS[key],
            function() return ns.db[key] end,
            function(value)
                ns.db[key] = value
                if onSet then onSet(value) end
            end)
    end

    -- Marking ---------------------------------------------------------------
    layout:AddInitializer(CreateSettingsListSectionHeaderInitializer("Marking items"))

    local keybind = Proxy("keybind", Settings.VarType.String, "Mark for sale keybind", function(value)
        ns.SyncBinding()
        WarnIfBound(value)
    end)
    local keyData = Settings.CreateSettingInitializerData(keybind, nil,
        "Hover an item in your bags and press this key to mark or unmark it for sale.\n\n"
        .. "Left-click, then press a key (Alt / Ctrl / Shift combinations work). "
        .. "Escape or a click cancels, right-click unbinds.\n\n"
        .. "The key is only taken over while a bag item's tooltip is showing and you are out of combat; "
        .. "the rest of the time it keeps its normal function.")
    layout:AddInitializer(Settings.CreateSettingInitializer("VendorPlannerKeybindRowTemplate", keyData))

    Settings.CreateCheckbox(category,
        Proxy("showHint", Settings.VarType.Boolean, "Show keybind hint on tooltips"),
        "Adds a 'press <key> to mark for sale' line to tooltips of unmarked bag items.")

    Settings.CreateCheckbox(category,
        Proxy("showOverlay", Settings.VarType.Boolean, "Coin icon on marked items", ns.RefreshVisuals),
        "Shows a coin icon on marked bag slots (default bags). In Baganator, use its icon corner settings.")

    Settings.CreateCheckbox(category,
        Proxy("showMinimap", Settings.VarType.Boolean, "Show minimap button", ns.UpdateMinimapButton),
        "Left-click the minimap button to open the sell list, right-click for these settings, drag to move it.")

    -- Selling ---------------------------------------------------------------
    layout:AddInitializer(CreateSettingsListSectionHeaderInitializer("Selling"))

    Settings.CreateCheckbox(category,
        Proxy("autoSell", Settings.VarType.Boolean, "Auto-sell marked items at vendors"),
        "Sell marked items as soon as you open a vendor. When off, type /vplan sell at a vendor.")

    Settings.CreateCheckbox(category,
        Proxy("announce", Settings.VarType.Boolean, "Chat summary after selling"),
        "Print what was sold and for how much.")

    layout:AddInitializer(CreateSettingsButtonInitializer("Sell list window", "Open sell list",
        function() if ns.ToggleSellList then ns.ToggleSellList() end end,
        "Open a window listing every marked item with its vendor value and the total. "
        .. "Also: left-click the minimap button or type /vplan window.", true))

    layout:AddInitializer(CreateSettingsButtonInitializer("List marked items", "List in chat",
        function() VP:PrintList() end, "Print every marked item to chat.", true))

    layout:AddInitializer(CreateSettingsButtonInitializer("Unmark all items", "Unmark all",
        function() StaticPopup_Show("VENDORPLANNER_CLEAR_ALL") end,
        "Remove every mark on this character. Nothing is sold.", true))

    -- Updates --------------------------------------------------------------
    layout:AddInitializer(CreateSettingsListSectionHeaderInitializer("Updates"))

    Settings.CreateCheckbox(category,
        Proxy("showWhatsNew", Settings.VarType.Boolean, "Show what's new after an update"),
        "Open the What's new window once after VendorPlanner is updated. Off by default: you then get a "
        .. "single chat line after an update, and /vplan changelog opens the window.")

    layout:AddInitializer(CreateSettingsButtonInitializer("What's new / changelog", "Open changelog",
        function() if ns.ShowChangelog then ns.ShowChangelog() end end,
        "Show the changes of the latest version and of every earlier version. Also: /vplan changelog, "
        .. "or Shift-click the minimap button.", true))

    -- Credit ------------------------------------------------------------------
    layout:AddInitializer(Settings.CreateElementInitializer("VendorPlannerTextRowTemplate",
        { text = "|cffff80c0<3|r " .. ns.CREDIT }))

    Settings.RegisterAddOnCategory(category)
end

function ns.OnLoaded()
    local ok, err = pcall(BuildSettings)
    if not ok then ns.Print("Settings panel unavailable: " .. tostring(err)) end
end

function ns.OpenSettings()
    if category and Settings.OpenToCategory then
        Settings.OpenToCategory(category:GetID())
    else
        ns.RunCommand("help")
    end
end
