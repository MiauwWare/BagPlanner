-- BagPlanner: Settings (Esc > Options > AddOns > BagPlanner)
-- Built on Blizzard's vertical settings layout so every option shows up in the
-- Options search box. Rows are created lazily by Blizzard (only when viewed).
-- One main page (general options, updates, credit) and a page per plan below it in the AddOns list
-- (vertical layout subcategories, just as searchable): Vendoring, Auction house, Disenchanting, Banking, Auto-plan.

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
        ns.Print(("%s is also bound to '%s'. While you hover a bag item, BagPlanner takes priority."):format(
            KeyText(key), GetBindingName and GetBindingName(action) or action))
    end
end

---------------------------------------------------------------------------
-- Keybind row (mixin for BagPlannerKeybindRowTemplate)
---------------------------------------------------------------------------

BagPlannerKeybindRowMixin = {}
local KeyRow = BagPlannerKeybindRowMixin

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

-- The mark keys (sale, disenchant, bank, auction house) must all differ. data.others: the other keys' settings,
-- { { key = name in ns.db, name = "mark for ..." }, ... }.
local function TakenBy(data, key)
    if not (data.others and ns.db) then return nil end
    for _, other in ipairs(data.others) do
        if ns.db[other.key] == key then return other.name end
    end
    return nil
end

local function Capture(row, key)
    local data = row.data
    if data then
        local other = TakenBy(data, key)
        if other then
            ns.Print(("%s is already your %s key."):format(KeyText(key), other))
        else
            data.setting:SetValue(key)
        end
    end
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
-- Text input row (mixin for BagPlannerEditRowTemplate): saves on Enter and when focus leaves,
-- Escape puts the saved value back.
---------------------------------------------------------------------------

BagPlannerEditRowMixin = {}
local EditRow = BagPlannerEditRowMixin

local function EditSave(box)
    local row = box:GetParent()
    if row.data then row.data.setting:SetValue(box:GetText() or "") end
    row:Refresh()
end

local function SetUpEditOnFirstInit(row)
    if row.cbrHandles then return end
    row.cbrHandles = Settings.CreateCallbackHandleContainer()
    Mixin(row.Tooltip, DefaultTooltipMixin)
    row.Tooltip:OnLoad()
    local box = row.EditBox
    box:SetScript("OnEnterPressed", function(b) b:ClearFocus() end) -- saves in OnEditFocusLost
    box:SetScript("OnEscapePressed", function(b)
        b.cancel = true
        b:ClearFocus()
    end)
    box:SetScript("OnEditFocusLost", function(b)
        if b.cancel then
            b.cancel = nil
            b:GetParent():Refresh()
        else
            EditSave(b)
        end
    end)
end

function EditRow:Init(initializer)
    SetUpEditOnFirstInit(self)
    self.data = initializer.data
    self.Text:SetText(initializer:GetName())
    self.Text:SetPoint("LEFT", self, "LEFT", LABEL_INSET, 0)
    self.Text:SetPoint("RIGHT", self, "CENTER", -85, 0)
    self.Tooltip:SetTooltipFunc(function()
        Settings.InitTooltip(initializer:GetName(), initializer:GetTooltip())
    end)
    self.cbrHandles:SetOnValueChangedCallback(self.data.setting:GetVariable(), function(row) row:Refresh() end, self)
    self:Refresh()
end

function EditRow:Refresh()
    if not self.data or self.EditBox:HasFocus() then return end
    self.EditBox:SetText(self.data.setting:GetValue() or "")
    self.EditBox:SetCursorPosition(0)
end

function EditRow:Release()
    self.EditBox.cancel = true
    self.EditBox:ClearFocus()
    self.EditBox.cancel = nil
    self.cbrHandles:Unregister()
    self.data = nil
end

---------------------------------------------------------------------------
-- Text row (credit)
---------------------------------------------------------------------------

BagPlannerTextRowMixin = {}
function BagPlannerTextRowMixin:Init(initializer)
    self.Text:SetText(initializer.data and initializer.data.text or "")
end

---------------------------------------------------------------------------
-- Category
---------------------------------------------------------------------------

StaticPopupDialogs["BAGPLANNER_CLEAR_ALL"] = {
    text = "Unmark all items marked by BagPlanner (for sale, for the auction house, for disenchanting and for the bank) on this character?",
    button1 = YES,
    button2 = NO,
    OnAccept = function() VP:ClearAll() end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
}

-- The mark keys, in settings order. Each keybind row refuses the others' keys.
local MARK_KEYS = {
    { key = "keybind", name = "mark for sale" },
    { key = "deKeybind", name = "mark for disenchant" },
    { key = "bankKeybind", name = "mark for bank" },
    { key = "ahKeybind", name = "mark for auction house" },
}

local function OtherMarkKeys(dbKey)
    local list = {}
    for _, k in ipairs(MARK_KEYS) do
        if k.key ~= dbKey then list[#list + 1] = k end
    end
    return list
end

local KEY_HOW = "Left-click, then press a key (Alt / Ctrl / Shift combinations work). "
    .. "Escape or a click cancels, right-click unbinds."

local category

-- The Auction house page. Page, Proxy, KeybindRow: BuildSettings' helpers.
local function BuildAuctionPage(Page, Proxy, KeybindRow)
    local ah, ahLayout = Page("Auction house")
    local VarType = Settings.VarType
    local CreateDropdown = Settings.CreateDropdown or Settings.CreateDropDown
    local function Changed() if ns.ListWindow then ns.ListWindow:QueueRefresh() end end

    KeybindRow(ah, ahLayout, "ahKeybind", "Mark for auction house keybind",
        "Hover an item in your bags and press this key to mark or unmark it for the auction house. The Auctions "
        .. "tab lists the marked items when you are there. Marking it for the auction house removes any other mark, "
        .. "and the other way around. Soulbound items can't be marked.\n\n"
        .. KEY_HOW .. " It must differ from your other BagPlanner keys.\n\n"
        .. "Like those, it is only taken over while the tooltip of an item you carry is showing and you are "
        .. "out of combat.")

    local mailTo = Settings.RegisterProxySetting(ah, "BagPlanner_aucMailTo", VarType.String,
        "Auction character (mail to)", "",
        function() return ns.GetAuctioneer() or "" end, ns.SetAuctioneer)
    ahLayout:AddInitializer(Settings.CreateSettingInitializer("BagPlannerEditRowTemplate",
        Settings.CreateSettingInitializerData(mailTo, nil,
            "Does one character do all your selling? Type its name here. Your other characters can then mail it "
            .. "everything they marked for the auction house: open a mailbox, then the Send Mail tab, and click the "
            .. "button below the mail window (or on the Auctions tab). The items are marked again when your auction "
            .. "character takes them out of the mail. Empty: every character lists its own.\n\n"
            .. "Type the full name and press Enter: on WoW Forever the first name and the surname, with the "
            .. "space (e.g. Vystery Smith); on Retail Name-Realm for a connected realm. Saved per realm, for all "
            .. "your characters there. Also: /bplan ahto Name.")))

    CreateDropdown(ah, Proxy(ah, "ahUndercutType", VarType.String, "Undercut by", Changed), function()
        local container = Settings.CreateControlTextContainer()
        container:Add("fixed", "A fixed amount")
        container:Add("percent", "A percentage")
        return container:GetData()
    end, "How far below the cheapest listing of someone else your items are listed: always the same amount, or a "
        .. "percentage of that price. Your own listings are never undercut: they get the same price.")

    local function Slider(key, label, tooltip, maxValue, unit, kind)
        if not (Settings.CreateSlider and Settings.CreateSliderOptions) then return end
        local options = Settings.CreateSliderOptions(0, maxValue, 1)
        if options.SetLabelFormatter and MinimalSliderWithSteppersMixin and MinimalSliderWithSteppersMixin.Label then
            options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(value)
                return math.floor(value + 0.5) .. unit
            end)
        end
        local init = Settings.CreateSlider(ah, Proxy(ah, key, VarType.Number, label, Changed), options, tooltip)
        init:Indent() -- (not SetParentInitializer: see the Auto-plan page)
        init:AddModifyPredicate(function() return ns.db.ahUndercutType == kind end)
        init:AddEvaluateStateCVar("BagPlanner_ahUndercutType")
    end
    local together = "Gold, silver and copper count together. All three on 0: the same price as the cheapest listing."
    Slider("ahUndercutGold", "Undercut amount (gold)", "For one item. " .. together, 100, ns.GOLD_ICON, "fixed")
    Slider("ahUndercutSilver", "Undercut amount (silver)", "For one item. " .. together, 99, ns.SILVER_ICON, "fixed")
    Slider("ahUndercutCopper", "Undercut amount (copper)", "For one item. " .. together .. "\n\nWhere the auction "
        .. "house only takes whole silver, the price is rounded down to it.", 99, ns.COPPER_ICON, "fixed")
    Slider("ahUndercutPercent", "Undercut percentage", "This much below the cheapest listing. 0% = the same price.",
        50, "%", "percent")

    CreateDropdown(ah, Proxy(ah, "ahDuration", VarType.Number, "Auction duration"), function()
        local container = Settings.CreateControlTextContainer()
        container:Add(1, AUCTION_DURATION_ONE or "12 hours")
        container:Add(2, AUCTION_DURATION_TWO or "24 hours")
        container:Add(3, AUCTION_DURATION_THREE or "48 hours")
        return container:GetData()
    end, "How long your items stay on the auction house. Longer costs a higher deposit.")

    Settings.CreateCheckbox(ah, Proxy(ah, "announceAuctions", VarType.Boolean, "Chat summary after listing"),
        "Print how many auctions you listed, and for how much, when you leave the auction house. Problems are "
        .. "always reported.")

    ahLayout:AddInitializer(ns.CreateSettingsButton(ah, "Auction list (Auctions tab)", "Open auction list",
        function() if ns.ToggleAuctionList then ns.ToggleAuctionList() end end,
        "Open the list window on its Auctions tab: every item marked for the auction house. Its button looks up the "
        .. "prices and lists them, one auction per click. How much an item must earn there is set on the Auto-plan "
        .. "page. Also: /bplan auction."))
end

local function BuildSettings()
    if not (Settings and Settings.RegisterVerticalLayoutCategory and Settings.RegisterProxySetting) then
        return
    end
    local layout
    category, layout = Settings.RegisterVerticalLayoutCategory("BagPlanner")
    local hasPages = Settings.RegisterVerticalLayoutSubcategory ~= nil

    -- A page of its own below BagPlanner in the AddOns list. Without subcategories (not expected on
    -- the supported clients) it becomes a section of the main page instead.
    local function Page(name)
        if hasPages then
            local page, pageLayout = Settings.RegisterVerticalLayoutSubcategory(category, name)
            if page and pageLayout then return page, pageLayout end
            hasPages = false
        end
        layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(name))
        return category, layout
    end

    local function Proxy(page, key, varType, label, onSet)
        return Settings.RegisterProxySetting(page, "BagPlanner_" .. key, varType, label, ns.DEFAULTS[key],
            function() return ns.db[key] end,
            function(value)
                ns.db[key] = value
                if onSet then onSet(value) end
            end)
    end

    local function KeybindRow(page, pageLayout, dbKey, label, tooltip)
        local setting = Proxy(page, dbKey, Settings.VarType.String, label, function(value)
            ns.SyncBinding()
            WarnIfBound(value)
        end)
        local data = Settings.CreateSettingInitializerData(setting, nil, tooltip)
        data.others = OtherMarkKeys(dbKey)
        pageLayout:AddInitializer(Settings.CreateSettingInitializer("BagPlannerKeybindRowTemplate", data))
    end

    -- Main page: General ---------------------------------------------------
    layout:AddInitializer(CreateSettingsListSectionHeaderInitializer("General"))

    if hasPages then
        layout:AddInitializer(Settings.CreateElementInitializer("BagPlannerTextRowTemplate",
            { text = "Keybinds and options for each plan are on their own pages: expand BagPlanner in the "
                .. "list on the left (Vendoring, Auction house, Disenchanting, Banking, Auto-plan)." }))
    end

    Settings.CreateCheckbox(category,
        Proxy(category, "showHint", Settings.VarType.Boolean, "Show keybind hint on tooltips"),
        "Adds a 'press <key> to mark' line to tooltips of unmarked bag items.")

    Settings.CreateCheckbox(category,
        Proxy(category, "showOverlay", Settings.VarType.Boolean, "Icons on marked items", ns.RefreshVisuals),
        "Shows a coin on bag slots marked for sale, the auctioneer's icon on slots marked for the auction house, "
        .. "the Disenchant icon on slots marked for disenchanting, and a purse on slots marked for the bank (default bags). In Baganator, use its icon corner settings.")

    Settings.CreateCheckbox(category,
        Proxy(category, "showMinimap", Settings.VarType.Boolean, "Show minimap button", ns.UpdateMinimapButton),
        "Left-click the minimap button to open the list window, right-click for these settings, drag to move it.")

    layout:AddInitializer(ns.CreateSettingsButton(category, "BagPlanner window", "Open window",
        function() if ns.ToggleListWindow then ns.ToggleListWindow() end end,
        "Open the list window: every marked item, with a tab per plan (Vendoring, Auctions, Disenchanting, Banking), "
        .. "and the Auto-plan tab. "
        .. "Also: left-click the minimap button or type /bplan."))

    layout:AddInitializer(ns.CreateSettingsButton(category, "Unmark all items", "Unmark all",
        function() StaticPopup_Show("BAGPLANNER_CLEAR_ALL") end,
        "Remove every mark on this character: for sale, for the auction house, for disenchanting and for the bank. "
        .. "Nothing is sold, listed, disenchanted or moved."))

    -- Vendoring page --------------------------------------------------------
    local sell, sellLayout = Page("Vendoring")

    KeybindRow(sell, sellLayout, "keybind", "Mark for sale keybind",
        "Hover an item in your bags and press this key to mark or unmark it for sale.\n\n"
        .. KEY_HOW .. "\n\n"
        .. "The key is only taken over while a bag item's tooltip is showing and you are out of combat; "
        .. "the rest of the time it keeps its normal function.")

    Settings.CreateCheckbox(sell,
        Proxy(sell, "autoSell", Settings.VarType.Boolean, "Auto-sell marked items at vendors"),
        "Sell marked items as soon as you open a vendor. When off, type /bplan sell at a vendor.")

    Settings.CreateCheckbox(sell,
        Proxy(sell, "sellTradeable", Settings.VarType.Boolean, "Sell tradeable items without asking"),
        "Marked items you can still trade with your group (loot trade timer) are sold like any other "
        .. "marked item. When off, BagPlanner asks you first with a popup for each one: Sell or Keep "
        .. "(a kept item stays marked).")

    Settings.CreateCheckbox(sell,
        Proxy(sell, "announce", Settings.VarType.Boolean, "Chat summary after selling"),
        "Print what was sold and for how much.")

    sellLayout:AddInitializer(ns.CreateSettingsButton(sell, "Sell list (Vendoring tab)", "Open sell list",
        function() if ns.ToggleSellList then ns.ToggleSellList() end end,
        "Open the list window on its Vendoring tab: every item marked for sale with its vendor value and "
        .. "the total. Also: left-click the minimap button or type /bplan vendor."))

    -- Auction house page ----------------------------------------------------
    if ns.Compat.HasAuctionHouse() then BuildAuctionPage(Page, Proxy, KeybindRow) end

    -- Disenchanting page ----------------------------------------------------
    local de, deLayout = Page("Disenchanting")

    -- Per character, and its default follows the profession (Disenchant.lua). Spells are not
    -- always known yet while the addon loads, so the default is looked up when it is needed.
    local deMode = Settings.RegisterProxySetting(de, "BagPlanner_disenchantMode", Settings.VarType.String,
        "Disenchant planning (this character)", ns.GetDefaultDisenchantMode(),
        ns.GetDisenchantMode, ns.SetDisenchantMode)
    if type(deMode.GetDefaultValue) == "function" then
        function deMode:GetDefaultValue() return ns.GetDefaultDisenchantMode() end
    end
    local CreateDropdown = Settings.CreateDropdown or Settings.CreateDropDown
    CreateDropdown(de, deMode, function()
        local container = Settings.CreateControlTextContainer()
        container:Add("all", "All items")
        container:Add("tradable", "Tradable items only")
        container:Add("off", "Off")
        return container:GetData()
    end,
        "Which items get disenchant planning on this character: the mark-for-disenchant key, the "
        .. "vendor-or-disenchant advice and the disenchant breakdown on tooltips.\n\n"
        .. "All items: every disenchantable item.\n"
        .. "Tradable items only: only items this character can mail (not soulbound). For characters that "
        .. "mail their disenchanting to your enchanter: the advice shows what is worth sending. Soulbound "
        .. "items (this character can't disenchant or mail them) are advised for the vendor.\n"
        .. "Off: none of it.\n\n"
        .. "Saved per character. Default: All items for characters that know Enchanting, Tradable items only "
        .. "for the others.")

    local mailTo = Settings.RegisterProxySetting(de, "BagPlanner_deMailTo", Settings.VarType.String,
        "Disenchanter (mail to)", "",
        function() return ns.GetDisenchanter() or "" end, ns.SetDisenchanter)
    deLayout:AddInitializer(Settings.CreateSettingInitializer("BagPlannerEditRowTemplate",
        Settings.CreateSettingInitializerData(mailTo, nil,
            "The character that disenchants for you. On characters that can't disenchant, items marked for "
            .. "disenchanting are mailed there: open a mailbox, then the Send Mail tab, and click the button "
            .. "below the mail window (or on the Disenchanting tab). When your disenchanter takes them out of "
            .. "the mail, they are marked for disenchanting there.\n\n"
            .. "Type the full name and press Enter: on WoW Forever the first name and the surname, with the "
            .. "space (e.g. Vystery Smith); on Retail Name-Realm for a connected realm. Saved per realm, for all "
            .. "your characters there. Also: /bplan mailto Name.")))

    KeybindRow(de, deLayout, "deKeybind", "Mark for disenchant keybind",
        "Hover an item in your bags and press this key to mark or unmark it for disenchanting. "
        .. "Marking it for disenchanting removes a mark for sale or for the bank, and the other way around.\n\n"
        .. KEY_HOW .. " It must differ from your other BagPlanner keys.\n\n"
        .. "Like those, it is only taken over while a bag item's tooltip is showing and you are out of "
        .. "combat, and only while disenchant planning is on. With Tradable items only, soulbound items "
        .. "can't be marked.")

    Settings.CreateCheckbox(de,
        Proxy(de, "showAdvice", Settings.VarType.Boolean, "Vendor or disenchant advice on tooltips"),
        "On disenchantable items, adds a line saying which earns more: selling it to a "
        .. "vendor, or disenchanting it and selling the materials.\n\n"
        .. "Disenchant values are Auctionator's estimate, based on its latest auction house scan. Without "
        .. "Auctionator, or before you have scanned, there is no advice.\n\n"
        .. "Which items get it: Disenchant planning above (all items, tradable items only, or off).")

    Settings.CreateCheckbox(de,
        Proxy(de, "showBreakdown", Settings.VarType.Boolean, "Show what items disenchant into"),
        "On disenchantable items, lists the materials disenchanting gives: how many, the "
        .. "chance of getting each, what each is worth on average, and the expected disenchant value.\n\n"
        .. "Chances and prices come from Auctionator (its disenchant tables and latest scan).")

    deLayout:AddInitializer(ns.CreateSettingsButton(de, "Disenchant list (Disenchanting tab)", "Open disenchant list",
        function() if ns.ToggleDisenchantList then ns.ToggleDisenchantList() end end,
        "Open the list window on its Disenchanting tab: every item marked for disenchanting with its "
        .. "estimated value. Its button disenchants them one per click. Also: Ctrl-click the minimap button "
        .. "or type /bplan disenchant."))

    -- Banking page ----------------------------------------------------------
    local bank, bankLayout = Page("Banking")

    KeybindRow(bank, bankLayout, "bankKeybind", "Mark for bank keybind",
        "Hover an item in your bags and press this key to mark or unmark it for the bank. The next time "
        .. "you open your bank, it is put in your character's bank (on Retail: not the warband bank). "
        .. "Marking it for the bank removes a mark for sale or for disenchanting, and the other way around.\n\n"
        .. KEY_HOW .. " It must differ from your other BagPlanner keys.\n\n"
        .. "Like those, it is only taken over while the tooltip of an item you carry is showing and you are "
        .. "out of combat.")

    Settings.CreateCheckbox(bank,
        Proxy(bank, "autoDeposit", Settings.VarType.Boolean, "Auto-deposit marked items at the bank"),
        "Put marked items in your bank as soon as you open it, and items you mark while it is open right "
        .. "away. When off, click Deposit on the Banking tab, or type /bplan deposit at the bank.")

    Settings.CreateCheckbox(bank,
        Proxy(bank, "announceDeposit", Settings.VarType.Boolean, "Chat summary after depositing"),
        "Print how many marked items were put in your bank. A full bank is always reported.")

    bankLayout:AddInitializer(ns.CreateSettingsButton(bank, "Bank list (Banking tab)", "Open bank list",
        function() if ns.ToggleBankList then ns.ToggleBankList() end end,
        "Open the list window on its Banking tab: every item marked for the bank. Its button deposits them "
        .. "while your bank is open. Also: Alt-click the minimap button or type /bplan bank."))

    -- Auto-plan page ---------------------------------------------------------
    -- Drawn from ns.PLAN_RULES (Planner.lua), like the Auto-plan tab's Rules view: a rule added there
    -- shows up in both places.
    local planPage, planLayout = Page("Auto-plan")

    planLayout:AddInitializer(ns.CreateSettingsButton(planPage, "Auto-plan (window tab)", "Open Auto-plan",
        function() if ns.TogglePlanList then ns.TogglePlanList() end end,
        "Open the list window on its Auto-plan tab: what these rules do with the items in your bags, and "
        .. "the button that applies it (marks them for the auction house, for sale or for disenchanting). Also: /bplan plan."))

    local CreatePlanDropdown = Settings.CreateDropdown or Settings.CreateDropDown
    for _, rule in ipairs(ns.PLAN_RULES) do
        local init
        if rule.section then
            planLayout:AddInitializer(CreateSettingsListSectionHeaderInitializer(rule.section))
        elseif rule.type == "bool" then
            init = Settings.CreateCheckbox(planPage,
                Proxy(planPage, rule.key, Settings.VarType.Boolean, rule.label, ns.OnPlanRulesChanged), rule.tooltip)
        elseif rule.type == "quality" and CreatePlanDropdown then
            init = CreatePlanDropdown(planPage,
                Proxy(planPage, rule.key, Settings.VarType.Number, rule.label, ns.OnPlanRulesChanged),
                function()
                    local container = Settings.CreateControlTextContainer()
                    for q = ns.PLAN_QUALITY_MIN, ns.PLAN_QUALITY_MAX do container:Add(q, ns.PlanQualityText(q)) end
                    return container:GetData()
                end, rule.tooltip)
        elseif rule.type == "number" and Settings.CreateSlider and Settings.CreateSliderOptions then
            local options = Settings.CreateSliderOptions(rule.min, rule.max, rule.step)
            if options.SetLabelFormatter and MinimalSliderWithSteppersMixin and MinimalSliderWithSteppersMixin.Label then
                local unit = rule.unit or ""
                options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(value)
                    return math.floor(value + 0.5) .. unit
                end)
            end
            init = Settings.CreateSlider(planPage,
                Proxy(planPage, rule.key, Settings.VarType.Number, rule.label, ns.OnPlanRulesChanged),
                options, rule.tooltip)
        end
        if init and rule.parent then
            -- Indented, and greyed out while the option it belongs to is off. Not with SetParentInitializer: the Options
            -- search reads that field unprotected, which taints the search ("IsUserOAuthed()" error, see AGENTS.md).
            local parentKey = rule.parent
            init:Indent()
            init:AddModifyPredicate(function() return ns.db[parentKey] end)
            init:AddEvaluateStateCVar("BagPlanner_" .. parentKey) -- (takes any setting: look again when that one changes)
        end
    end

    planLayout:AddInitializer(ns.CreateSettingsButton(planPage, "Auto-plan keep list", "Empty keep list",
        function() StaticPopup_Show("BAGPLANNER_CLEAR_KEEPLIST") end,
        "Items you chose to always keep (right-click an item on the Auto-plan tab). Emptying the list lets "
        .. "Auto-plan plan them again. Your hearthstone and profession tools stay kept."))

    -- Main page: Updates ----------------------------------------------------
    layout:AddInitializer(CreateSettingsListSectionHeaderInitializer("Updates"))

    Settings.CreateCheckbox(category,
        Proxy(category, "showWhatsNew", Settings.VarType.Boolean, "Show what's new after an update"),
        "Open the What's new window once after BagPlanner is updated.\n\nWhen off, you get a single chat "
        .. "line instead, and /bplan changelog opens the window.")

    layout:AddInitializer(ns.CreateSettingsButton(category, "What's new / changelog", "Open changelog",
        function() if ns.ShowChangelog then ns.ShowChangelog() end end,
        "Show the changes of the latest version and of every earlier version. Also: /bplan changelog, "
        .. "or Shift-click the minimap button."))

    -- About ------------------------------------------------------------------
    layout:AddInitializer(CreateSettingsListSectionHeaderInitializer("About"))

    layout:AddInitializer(ns.CreateSupportButton(category, "/bplan kofi"))

    -- Credit (last row of the main page) --------------------------------------
    layout:AddInitializer(Settings.CreateElementInitializer("BagPlannerTextRowTemplate",
        { text = "|cffff80c0<3|r " .. ns.CREDIT }))

    Settings.RegisterAddOnCategory(category) -- the pages come with it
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
