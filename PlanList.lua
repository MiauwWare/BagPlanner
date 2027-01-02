-- BagPlanner: Auto-plan tab of the list window
-- A live preview of what the rules (Planner.lua) do with the items in your bags, grouped:
--   How it works: ...                              <- until the first Apply (or clicked away)
--   No auction prices yet: ...                     <- notices, only when prices are missing
--   [-][x] Auction house (5)          9g 30s      <- planned for the auction house, with the value after its cut
--   [-][x] Sell (20 of 23)            4g 12s      <- planned for sale, with the vendor value
--   [-][x] Disenchant (3)             ~2g 10s     <- planned for disenchanting (or mailing to the enchanter)
--   [-] No longer planned (1)                     <- Auto-plan's own marks that Apply removes
--   [+] Kept (41)                                 <- folded; unfolded it lists the reasons:
--       [+] Possible upgrade (6)                  <-   one foldable group per reason
-- Every group folds (+/-). Planned rows have a checkbox: untick = skipped for now (the row stays,
-- faded, out of the totals and of Apply); a group's checkbox ticks / unticks all of it. A gold bar
-- marks the rows Apply changes. Footer: Rules (the rules in place of the list, drawn from
-- ns.PLAN_RULES like the settings page), Undo (the last Apply, while there is something to take back),
-- Apply. Right-click an item: a menu to leave it out of the plan for now / this one for good / every
-- copy on all characters (keep list), or to plan it again.
-- Built on first show; the plan is rebuilt on each refresh while the tab shows (bag events only while
-- the window is open, ListWindow.lua).

local _, ns = ...
local window = ns.ListWindow
local Compat = ns.Compat

local FOOTER_H = 34
local ICON = "Interface\\AddOns\\BagPlanner\\media\\logo"
local INDENT = 22
local DE_COLOR = "|cffc080ff"
local AH_COLOR = "|cffffd24d"
local WARN_COLOR = "|cffff9933"
local NOTE_COLOR = "|cffa0a0a0"
local GROUP_COLOR = "|cffe6e6e6"
local OPEN_ALL_KEPT = 10 -- with this few kept items, their groups start unfolded
local CoinText = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or GetCoinTextureString

local plan              -- the plan shown (last refresh)
local folded = { auction = false, sell = false, disenchant = false, remove = false, kept = true } -- groups (this session)
local openGroups = {}   -- [reason] = true / false: a Kept group unfolded / folded by the player
local showRules = false -- the Rules view in place of the list
local applyButton, undoButton, rulesButton, rulesScroll
local controls = {}     -- Rules view widgets: { rule, widget, label }
local keepListLine, clearKeepButton, skipLine, clearSkipButton, profLine, forgetProfButton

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

local function ByName(a, b)
    if a.name ~= b.name then return a.name < b.name end
    return a.guid < b.guid
end

local function Capitalized(text)
    return (text:gsub("^%l", string.upper))
end

-- Lines at the top: how the tab works (until the first Apply), and when the plan works without prices
-- it would normally use.
local function AddNotices(out, stats)
    if not ns.db.planHelpSeen then
        out[#out + 1] = { header = true, kind = "intro", note = "got it",
            text = "|cff80c0ffHow it works: untick what you want to keep, then Apply|r",
            tooltip = "This list is what your rules would do with your bags. Nothing is marked until you click "
                .. "Apply; your next vendor visit then sells, the Auctions tab lists, and the Disenchanting tab "
                .. "disenchants.\n\n"
                .. "Untick an item to leave it out for now. Hover an item to see why it is planned or kept, "
                .. "right-click it for more choices, and change what gets planned with Rules.\n\nClick to hide "
                .. "this line." }
    end
    if not ns.HasDisenchantPrices() then
        out[#out + 1] = { header = true, kind = "notice",
            text = WARN_COLOR .. "No prices: Auctionator isn't installed|r",
            tooltip = "Without Auctionator, Auto-plan can't compare with the auction house or with disenchanting: "
                .. "gear is sold, and materials and other items are kept (they have no price; Rules: Sell items "
                .. "without a price)." }
    elseif stats.ahAsked > 0 and stats.ahFound == 0 then
        out[#out + 1] = { header = true, kind = "notice",
            text = WARN_COLOR .. "No auction prices yet: scan the auction house|r",
            tooltip = "Auctionator has no price for anything in your bags yet. Open the auction house and run a "
                .. "scan with Auctionator. Until then nothing is planned for the auction house, gear isn't "
                .. "compared with disenchanting, and materials and other items are kept (no price)." }
    elseif stats.deAsked > 0 and stats.deFound == 0 then
        out[#out + 1] = { header = true, kind = "notice",
            text = WARN_COLOR .. "No disenchant prices yet: scan the auction house|r",
            tooltip = "Auctionator has no prices yet for what your gear disenchants into (dusts, essences, "
                .. "shards), so that gear is kept (no DE price). A full Auctionator scan fixes it." }
    end
    if stats.deOffGear > 0 then
        out[#out + 1] = { header = true, kind = "notice",
            text = NOTE_COLOR .. "Disenchant planning is off: gear is sold|r",
            tooltip = "Disenchant planning is off on this character (BagPlanner settings, Disenchanting page), "
                .. "so gear that could be disenchanted is sold instead." }
    end
end

-- Kept items, one foldable group per reason (biggest first).
local function AddKeptGroups(out, kept)
    local groups, order = {}, {}
    for _, e in ipairs(kept) do
        local reason = e.group or e.note or "kept"
        local list = groups[reason]
        if not list then
            list = {}
            groups[reason] = list
            order[#order + 1] = reason
        end
        list[#list + 1] = e
    end
    table.sort(order, function(a, b)
        if #groups[a] ~= #groups[b] then return #groups[a] > #groups[b] end
        return a < b
    end)
    local openByDefault = #kept <= OPEN_ALL_KEPT
    for _, reason in ipairs(order) do
        local list = groups[reason]
        table.sort(list, ByName)
        local open = openGroups[reason]
        if open == nil then open = openByDefault end
        out[#out + 1] = { header = true, kind = "keptGroup", reason = reason, open = open, indent = INDENT,
            foldable = true, folded = not open,
            text = GROUP_COLOR .. Capitalized(reason) .. (" (%d)|r"):format(#list),
            tooltip = "Click to show or hide these items. Hover an item to see why it is kept." }
        if open then
            for _, e in ipairs(list) do out[#out + 1] = e end
        end
    end
end

local function Collect(out)
    plan = ns.Plan.Build()
    local auction, sell, de, remove, kept = {}, {}, {}, {}, {}
    for _, e in ipairs(plan.entries) do
        if e.action == "auction" then auction[#auction + 1] = e
        elseif e.action == "sell" then sell[#sell + 1] = e
        elseif e.action == "disenchant" then de[#de + 1] = e
        elseif e.change == "remove" then remove[#remove + 1] = e
        else kept[#kept + 1] = e end
    end
    table.sort(auction, ByValue)
    table.sort(sell, ByValue)
    table.sort(de, ByValue)
    table.sort(remove, ByNote)
    local function Add(list)
        for _, e in ipairs(list) do out[#out + 1] = e end
    end
    if #plan.entries > 0 then AddNotices(out, plan.stats) end
    -- A planned group: header (fold, checkbox for all of it, "n of m" when some are unticked), rows.
    local function AddPlanned(key, list, value, label, tooltip)
        if #list == 0 then return end
        local guids, active = {}, 0
        for _, e in ipairs(list) do
            guids[#guids + 1] = e.guid
            if not e.skipped then active = active + 1 end
            e.dim = e.skipped
        end
        local count = active == #list and tostring(#list) or ("%d of %d"):format(active, #list)
        out[#out + 1] = { header = true, kind = "group", key = key, foldable = true, folded = folded[key],
            checkGroup = true, guids = guids, allChecked = active == #list, value = value,
            text = label:format(count), tooltip = tooltip }
        if not folded[key] then Add(list) end
    end
    local to = ns.Mailer:OtherRecipient("auction")
    AddPlanned("auction", auction, plan.aucValue, to and "Auction house: mail to your auction character (%s)"
        or "Auction house (%s)",
        "Marked for the auction house when you click Apply: " .. (to and ("mailed to %s from the Auctions tab or the "
            .. "mail window."):format(to) or "listed from the Auctions tab when you are there.")
            .. " The value is after the auction house's cut. Untick an item to leave it out for now.")
    AddPlanned("sell", sell, plan.sellValue, "Sell (%s)",
        "Marked for sale when you click Apply: sold at your next vendor (Vendoring tab). Untick an item to "
            .. "leave it out for now.")
    local enchanter = ns.KnowsDisenchant()
    AddPlanned("disenchant", de, plan.deValue, enchanter and "Disenchant (%s)" or "Disenchant: mail to your enchanter (%s)",
        (enchanter and "Marked for disenchanting when you click Apply: the Disenchanting tab disenchants them one per click."
            or "Marked for disenchanting when you click Apply: mailed to your enchanter from the Disenchanting tab or the mail window.")
            .. " Untick an item to leave it out for now.")
    if #remove > 0 then
        out[#out + 1] = { header = true, kind = "group", key = "remove", foldable = true, folded = folded.remove,
            text = ("No longer planned (%d)"):format(#remove), note = "unmarked on Apply",
            tooltip = "Auto-plan marked these earlier, but the rules keep them now. Apply removes those marks." }
        if not folded.remove then Add(remove) end
    end
    if #kept > 0 then
        out[#out + 1] = { header = true, kind = "group", key = "kept", foldable = true, folded = folded.kept,
            text = ("Kept (%d)"):format(#kept),
            tooltip = "Items the rules keep, grouped by the reason. Right-click an item for more choices." }
        if not folded.kept then AddKeptGroups(out, kept) end
    end
    return plan.sellValue
end

local function TotalText()
    if not plan then return "" end
    local text = CoinText(plan.sellValue)
    if plan.aucValue > 0 then text = AH_COLOR .. "AH|r ~" .. CoinText(plan.aucValue) .. "  +  " .. text end
    if plan.deValue > 0 then text = text .. "  " .. DE_COLOR .. "+|r ~" .. CoinText(plan.deValue) end
    return text
end

local ACTION_LINES = {
    auction = AH_COLOR .. "Auto-plan: auction house|r",
    sell = "Auto-plan: sell",
    disenchant = DE_COLOR .. "Auto-plan: disenchant|r",
}

local function TooltipLines(e, tooltip)
    tooltip:AddLine(" ")
    if e.action then
        tooltip:AddLine(ACTION_LINES[e.action]
            .. (e.skipped and " (skipped for now)" or ""), 1, 0.82, 0)
        if e.detail then tooltip:AddLine(e.detail, 1, 1, 1, true) end
        if e.skipped then
            tooltip:AddLine("Not marked when you click Apply, until you log out. Tick it to plan it again.",
                0.6, 0.6, 0.6, true)
        else
            tooltip:AddLine(e.change == "add" and "Marked when you click Apply." or "Already marked by Auto-plan.",
                0.6, 0.6, 0.6, true)
        end
    else
        tooltip:AddLine("Auto-plan: keep (" .. (e.note or "") .. ")", 1, 0.82, 0)
        if e.detail then tooltip:AddLine(e.detail, 1, 1, 1, true) end
        if e.change == "remove" then
            tooltip:AddLine("Auto-plan's mark on it is removed when you click Apply.", 0.6, 0.6, 0.6, true)
        end
    end
    local Plan = ns.Plan
    local hint
    if Plan.IsKeptOne(e.guid) then
        hint = "Right-click: plan it again, or always keep it"
    elseif e.skipped then
        hint = "Right-click: keep this one, or always keep it"
    elseif Plan.IsKept(e.itemID) then
        hint = "Right-click: stop always keeping it"
    elseif e.mark and not e.auto then
        hint = "Right-click: always keep it"
    else
        hint = e.action and "Right-click: skip it for now, keep this one, or always keep it"
            or "Right-click: keep this one, or always keep it"
    end
    tooltip:AddLine(hint, 0.6, 0.6, 0.6, true)
end

-- The right-click menu: what to do with this item, from the shortest reach to the widest.
local function OnRightClick(e, owner)
    local Plan = ns.Plan
    local name = e.name ~= "" and e.name or "this item"
    local guid, itemID = e.guid, e.itemID
    local items = {}
    local function Add(text, func, tooltip) items[#items + 1] = { text = text, func = func, tooltip = tooltip } end

    if Plan.IsSkippedForNow(guid) then
        Add("Plan it again", function() Plan.Unskip(guid) end,
            "You skipped it for now. Let Auto-plan plan it again right away (the same as ticking it).")
        Add("Keep this one", function() Plan.KeepThisOne(guid) end,
            "Keep this exact item (this stack) out of the plan on this character, also after you log out, "
                .. "until you plan it again. Other copies are still planned.")
    elseif Plan.IsKeptOne(guid) then
        Add("Plan it again", function() Plan.Unskip(guid) end,
            "You kept this one. Let Auto-plan plan it again.")
    elseif not (e.mark and not e.auto) and not Plan.IsKept(itemID) then
        if e.action then
            Add("Skip for now", function() Plan.SkipForNow(guid) end,
                "Leave this item out of the plan until you log out or reload (the same as unticking it). "
                    .. (e.auto and "Auto-plan's mark on it is removed now." or "Nothing is saved."))
        end
        Add("Keep this one", function() Plan.KeepThisOne(guid) end,
            "Keep this exact item (this stack) out of the plan on this character, until you plan it again. "
                .. "Other copies are still planned." .. (e.auto and " Auto-plan's mark on it is removed now." or ""))
    end

    local state = Plan.KeepState(itemID)
    if state == "kept" then
        Add("Stop always keeping " .. name, function() Plan.ToggleKeep(itemID) end,
            "Take it off your keep list: Auto-plan can plan every copy again, on all your characters.")
    elseif state == "builtin" then
        Add("Plan " .. name .. " anyway", function() Plan.ToggleKeep(itemID) end,
            "Your hearthstone and profession tools are always kept. This lets Auto-plan plan this one like any "
                .. "other item, on all your characters.")
    elseif state == "planned" then
        Add("Always keep " .. name .. " again", function() Plan.ToggleKeep(itemID) end,
            "Kept again on all your characters, like the other built-in tools.")
    else
        Add("Always keep " .. name, function() Plan.ToggleKeep(itemID) end,
            "Every copy, on all your characters, until you change it (keep list). Auto-plan's marks on them "
                .. "are removed now.")
    end
    Compat.ShowContextMenu(owner, e.link or name, items)
end

local function OnHeaderClick(e)
    if e.kind == "group" then
        folded[e.key] = not folded[e.key]
        window:Refresh()
    elseif e.kind == "keptGroup" then
        openGroups[e.reason] = not e.open
        window:Refresh()
    elseif e.kind == "intro" then
        ns.db.planHelpSeen = true
        window:Refresh()
    end
end

-- Checkboxes: planned rows, and a planned group's header (all of it). Ticked = Apply acts on it.
local function Checkable(e)
    if e.header then return e.checkGroup == true end
    return e.action ~= nil
end

local function IsChecked(e)
    if e.header then return e.allChecked end
    return not e.skipped
end

local function OnCheck(e, checked)
    if e.header then
        ns.Plan.SetSkippedForNow(e.guids, not checked)
    else
        ns.Plan.SetSkippedForNow({ e.guid }, not checked)
    end
end

local function CheckTooltip(e)
    if e.header then
        return e.allChecked and "Untick to leave this whole group out of the plan for now."
            or "Tick to plan the whole group again."
    end
    return e.skipped and "Tick to plan it again." or "Untick to leave it out of the plan for now (until you log out)."
end

-- Gold bar: Apply changes this row (marks it, or removes Auto-plan's mark).
local function DecorateRow(row, e)
    row:SetMarker(e.change ~= nil)
end

---------------------------------------------------------------------------
-- Footer: Rules, Undo, Apply
---------------------------------------------------------------------------

local function SyncButtons()
    if not applyButton then return end
    rulesButton:SetText(showRules and "Show plan" or "Rules")
    local undoCount = ns.Plan.UndoCount(plan)
    undoButton.count = undoCount
    undoButton:SetShown(undoCount > 0)
    applyButton:ClearAllPoints()
    applyButton:SetPoint("BOTTOMLEFT", undoCount > 0 and undoButton or rulesButton, "BOTTOMRIGHT", 6, 0)
    applyButton:SetPoint("BOTTOMRIGHT", -26, 8) -- clear of the resize grip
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
    GameTooltip:AddLine("Marks the planned items (gold bar) for the auction house, for sale or for disenchanting, and removes "
        .. "Auto-plan's marks the rules no longer want. Marks you made yourself are never touched. Undo takes "
        .. "it back.", 0.6, 0.6, 0.6, true)
    if ns.db and ns.db.planOnVendor then
        GameTooltip:AddLine("Also done by itself each time you open a vendor (Rules).", 0.6, 0.6, 0.6, true)
    end
    GameTooltip:Show()
end

local function UndoOnEnter(self)
    local n = self.count or 0
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Undo the last Apply", 1, 1, 1)
    GameTooltip:AddLine(("Takes back %d change%s: removes the marks it added and puts back the ones it moved or "
        .. "removed. Items sold since can't come back this way (a vendor's buyback can)."):format(n, n == 1 and "" or "s"),
        0.6, 0.6, 0.6, true)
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

local function Plural(n, word)
    return n .. " " .. word .. (n == 1 and "" or "s")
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
    keepListLine:SetText(("Always kept (keep list, all characters): %s."):format(Plural(n, "item")))
    clearKeepButton:SetEnabled(n > 0 or next(db.planKeepList) ~= nil)

    local forNow, kept = ns.Plan.SkipCounts(plan)
    skipLine:SetText(("In your bags: %s skipped for now (until you log out), %s kept one by one.")
        :format(Plural(forNow, "item"), Plural(kept, "item")))
    clearSkipButton:SetEnabled(forNow + kept > 0)

    local names, others = ns.Plan.ProfessionSummary()
    local text
    if #names == 0 then
        text = "Profession materials: nothing learned on this character yet. Open each of your profession "
            .. "windows once."
    else
        text = ("Profession materials: learned from %s. Open a profession window again after learning recipes.")
            :format(table.concat(names, ", "))
    end
    if others > 0 then text = text .. (" Also known: %s on this realm."):format(Plural(others, "other character")) end
    profLine:SetText(text)
    forgetProfButton:SetEnabled(#names > 0)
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
    if rule.type == "quality" then GameTooltip:AddLine("Click to choose.", 0.6, 0.6, 0.6) end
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
    text = "Empty your Auto-plan keep list? Items you chose to always keep can be planned again, on all your "
        .. "characters. (The hearthstone and profession tools stay kept.)",
    button1 = YES,
    button2 = NO,
    OnAccept = function() ns.Plan.ClearKeepList() end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

-- A number box with its unit after it, its right edge (unit included) at x pixels left of anchor's
-- left edge, on the anchor's row (anchor = content: x from its right edge, at y). Returns the box.
local function NumberBox(content, rule, anchor, x, y)
    local letters = #tostring(rule.max)
    local box = CreateFrame("EditBox", nil, content, "InputBoxTemplate")
    box:SetSize(letters <= 2 and 30 or 44, 20)
    if anchor == content then
        box:SetPoint("TOPRIGHT", content, "TOPRIGHT", -(x + 18), y)
    else
        box:SetPoint("TOPRIGHT", anchor, "TOPLEFT", -(x + 18), 0) -- on the anchor's row
    end
    box:SetAutoFocus(false)
    box:SetNumeric(true)
    box:SetMaxLetters(letters)
    box:SetJustifyH("RIGHT")
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEscapePressed", function(self)
        self.cancel = true
        self:ClearFocus()
    end)
    box:SetScript("OnEditFocusLost", function(self)
        if self.cancel then
            self.cancel = nil
            SyncRules()
        else
            SaveNumber(self)
        end
    end)
    local unit = content:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    unit:SetPoint("LEFT", box, "RIGHT", 3, 0)
    unit:SetText(rule.unit or "")
    return box
end

local function AddControl(widget, rule, label)
    widget.rule = rule
    widget:SetScript("OnEnter", RuleOnEnter)
    widget:SetScript("OnLeave", GameTooltip_Hide)
    if widget.SetMotionScriptsWhileDisabled then widget:SetMotionScriptsWhileDisabled(true) end
    controls[#controls + 1] = { rule = rule, widget = widget, label = label }
end

-- A grey line of text (up to two lines) and a button below it, at y. Returns line, button, the y below.
local function InfoBlock(content, y, buttonText, onClick, tooltipTitle, tooltipText)
    local line = content:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    line:SetPoint("TOPLEFT", 2, y)
    line:SetPoint("RIGHT", content, "RIGHT", -4, 0)
    line:SetHeight(26)
    line:SetJustifyH("LEFT")
    line:SetJustifyV("TOP")
    local button = CreateFrame("Button", nil, content, "UIPanelButtonTemplate")
    button:SetSize(150, 22)
    button:SetPoint("TOPLEFT", 0, y - 28)
    button:SetText(buttonText)
    button:SetScript("OnClick", onClick)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(tooltipTitle, 1, 1, 1)
        GameTooltip:AddLine(tooltipText, 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", GameTooltip_Hide)
    if button.SetMotionScriptsWhileDisabled then button:SetMotionScriptsWhileDisabled(true) end
    return line, button, y - 58
end

local function BuildRules(frame)
    rulesScroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    rulesScroll:SetPoint("TOPLEFT", frame.Scroll, "TOPLEFT")
    rulesScroll:SetPoint("BOTTOMRIGHT", frame.Scroll, "BOTTOMRIGHT")
    local content = CreateFrame("Frame", nil, rulesScroll)
    content:SetSize(math.max(200, frame.Scroll:GetWidth()), 1)
    rulesScroll:SetScrollChild(content)
    rulesScroll:SetScript("OnSizeChanged", function(_, w) content:SetWidth(w) end)

    local joinedBy = {} -- key -> the rule whose box goes on that rule's row (rule.joins)
    for _, rule in ipairs(ns.PLAN_RULES) do
        if rule.joins then joinedBy[rule.joins] = rule end
    end

    local y = -2
    for _, rule in ipairs(ns.PLAN_RULES) do
        if rule.joins then
            -- drawn on the row of the rule it joins
        elseif rule.section then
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
                widget:SetScript("OnClick", function(self)
                    local choices = {}
                    for q = ns.PLAN_QUALITY_MIN, ns.PLAN_QUALITY_MAX do
                        choices[#choices + 1] = { text = ns.PlanQualityText(q), checked = ns.db[rule.key] == q,
                            func = function()
                                ns.db[rule.key] = q
                                RulesChanged()
                            end }
                    end
                    Compat.ShowContextMenu(self, rule.label, choices)
                end)
                label:SetPoint("TOPLEFT", x + 26, y - 3)
                label:SetPoint("RIGHT", widget, "LEFT", -6, 0)
            elseif rule.type == "number" then
                local joiner = joinedBy[rule.key]
                if joiner then
                    -- e.g. [ 5 ]g [ 50 ]s: the joining box at the right edge, this one before it
                    local after = NumberBox(content, joiner, content, 0, y)
                    AddControl(after, joiner, label)
                    widget = NumberBox(content, rule, after, 8, y)
                else
                    widget = NumberBox(content, rule, content, 0, y)
                end
                label:SetPoint("TOPLEFT", x + 26, y - 3)
                label:SetPoint("RIGHT", widget, "LEFT", -8, 0)
            end
            AddControl(widget, rule, label)
            y = y - 24
        end
    end

    y = y - 12
    local title = content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 2, y)
    title:SetText("Left out of the plan")
    y = y - 20
    keepListLine, clearKeepButton, y = InfoBlock(content, y, "Empty keep list",
        function() StaticPopup_Show("BAGPLANNER_CLEAR_KEEPLIST") end,
        "Empty keep list", "Items you chose to always keep can be planned again, on all your characters. "
            .. "The hearthstone and profession tools stay kept.")
    skipLine, clearSkipButton, y = InfoBlock(content, y, "Plan them again",
        function() ns.Plan.ClearSkips() end,
        "Plan them again", "Items you skipped for now or kept one by one (on this character) can be planned "
            .. "again. Your keep list doesn't change.")
    profLine, forgetProfButton, y = InfoBlock(content, y, "Forget",
        function() ns.Plan.ForgetProfessions() end,
        "Forget profession materials", "Forget what this character's professions use (for example after "
            .. "dropping a profession). Open your profession windows again to learn it anew.")

    local note = content:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    note:SetPoint("TOPLEFT", 2, y - 4)
    note:SetPoint("RIGHT", content, "RIGHT", -4, 0)
    note:SetJustifyH("LEFT")
    note:SetText("Right-click an item in the plan to skip it for now, keep that one, or always keep it. Always "
        .. "kept: items you marked yourself, quest items, keys, ammo, bags, mounts, pets, toys, shirts and tabards, "
        .. "your hearthstone and profession tools. Also in Options > AddOns > BagPlanner > Auto-plan.")
    content:SetHeight(-y + 60)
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

    undoButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    undoButton:SetSize(64, 24)
    undoButton:SetPoint("BOTTOMLEFT", rulesButton, "BOTTOMRIGHT", 6, 0)
    undoButton:SetText("Undo")
    undoButton:SetScript("OnClick", function() ns.Plan.Undo() end) -- the list refreshes (OnMarksChanged)
    undoButton:SetScript("OnEnter", UndoOnEnter)
    undoButton:SetScript("OnLeave", GameTooltip_Hide)
    undoButton:Hide()

    applyButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    applyButton:SetHeight(24)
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
    onSelect = function()
        rulesButton:Show()
        applyButton:Show()
        if rulesScroll then rulesScroll:SetShown(showRules) end
    end,
    onDeselect = function()
        if rulesButton then rulesButton:Hide() end
        if undoButton then undoButton:Hide() end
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
    checkable = Checkable,
    isChecked = IsChecked,
    onCheck = OnCheck,
    checkTooltip = CheckTooltip,
    coversList = function() return showRules end,
})

-- Toggles the window on the Auto-plan tab.
function ns.TogglePlanList() window:Toggle("plan") end
