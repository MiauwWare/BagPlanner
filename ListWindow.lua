-- BagPlanner: the list window
-- One window, one tab per mark set (Vendoring / Auctions / Disenchanting / Banking, added by SellList.lua,
-- AuctionList.lua, DisenchantList.lua and BankList.lua), plus Auto-plan (PlanList.lua), which lists entries of its own.
-- A mark set tab lists the items of its set:
--   4x [Item]           31g 20s 10c
--   ------------------------------
--   Total               32g 40s 20c
-- The frame is built on first open (nothing is created at load); a tab's own widgets (onCreate) the
-- first time that tab is shown. Listens to bag events only while shown. The window is WIDTH wide, or
-- wider when its tabs need the room.
--
-- Tab spec fields (* = required), for ns.ListWindow:AddTab(spec):
--   key*           "sell" / "auction" / "disenchant" / "bank": ns.db.listTab, ns.ListWindow:Open(key)
--   label*         tab text (the mark count is added), icon (texture shown before it)
--   set*           the mark set listed (ns.SellMarks / ns.DisenchantMarks / ...); or instead (or for the
--                  count and unmarking, next to it):
--   collect(out)   fills out with the tab's own entries, in display order, and returns their total.
--                  Item entries as below, plus note (grey text in place of the value) and dim (drawn
--                  faded); header rows: { header = true, text, value or note, tooltip (text), indent
--                  (pixels), foldable (a +/- button that calls onHeaderClick), folded }.
--   count()        the number on the tab, or nil for none (default: the set's mark count)
--   valueOf        function(entry) -> copper, or nil = unknown (shown as "?", not in the total).
--                  entry has guid, link, itemID, count, bag, slot, inBags.
--                  Without valueOf the rows show no value, and the total line shows totalText.
--   totalText(entries, total)  text right of totalLabel (default: the total in coins)
--   isAvailable()  false = the tab is hidden (default: always shown)
--   secure         the tab's widgets include a protected frame (see Combat below)
--   emptyText, totalLabel ("Total"), notInBagsText, removeText (tooltip lines)
--   footerHeight   room below the total for the tab's widgets (default 0, at most MAX_FOOTER)
--   onCreate(frame)                     builds those widgets (first time the tab is shown)
--   onSelect(frame), onDeselect(frame)  tab switches (also when the window opens / closes)
--   onEntries(frame, entries, total)    after collecting, before the rows are drawn
--   decorateRow(row, entry)             after a row is drawn (row:SetMarker(true) = gold bar)
--   tooltipLines(entry, tooltip)        extra lines on an item's tooltip
--   onRightClick(entry, button)         right-click on an item (default: unmark it, by the player);
--                                       button = the row's item button (to anchor a menu)
--   onHeaderClick(entry)                left-click on a header row (or its +/- button)
--   checkable(entry)                    true = a checkbox at the row's left (items and headers);
--   isChecked(entry), onCheck(entry, checked), checkTooltip(entry) -> text: its state, click, tooltip
--   coversList()   true = the tab shows its own widgets in place of the list (scroll area hidden)
--
-- Combat: once a secure tab has built its widgets the window holds a protected frame, and may then
-- only be shown / hidden out of combat. It closes when combat starts and reopens afterwards; opening
-- it (or switching to a secure tab that was never built) during combat waits for combat to end.

local _, ns = ...
local Compat = ns.Compat

local WIDTH = 360 -- the narrowest the window gets (wider when the tabs need it: FitWidth)
local MIN_H, MAX_H, DEFAULT_H = 170, 800, 300
local MAX_FOOTER = 34
local ROW_H = 22
local COUNT_W = 34
local ICON_SIZE = 18
local CHECK_SIZE, CHECK_W = 22, 20 -- checkbox, and the room it takes
local FOLD_SIZE, FOLD_W = 14, 18   -- header +/- button, and the room it takes
local PLUS_TEX = "Interface\\Buttons\\UI-PlusButton-Up"
local MINUS_TEX = "Interface\\Buttons\\UI-MinusButton-Up"
local TAB_MARGIN = 12 -- room right of the last tab
local GetItemIconByID = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
local QUESTION_ICON = 134400 -- INV_Misc_QuestionMark
local UNKNOWN_VALUE = "|cff808080?|r"
local FRAME_NAME = "BagPlannerListFrame"

local floor, ceil, max, min = math.floor, math.ceil, math.max, math.min
local GetContainerItemInfo = C_Container.GetContainerItemInfo
local CoinText = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or GetCoinTextureString
local InCombatLockdown = InCombatLockdown

local window = { tabs = {} }
ns.ListWindow = window

local frame            -- created on first open
local current          -- the tab spec shown
local rows = {}        -- row frame pool (shared by the tabs)
local entries = {}     -- the shown tab's entries, built on refresh
local reopenTab        -- key of the tab to open when combat ends
local width = WIDTH    -- the window's width now
local Refresh, QueueRefresh -- defined below

-- The scroll area: the window minus its left margin and its right margin (incl. the scroll bar).
local function ContentWidth()
    return width - 12 - 32
end

local function Money(copper)
    return CoinText(copper or 0)
end

local function SortEntries(a, b)
    if a.inBags ~= b.inBags then return a.inBags end
    local av, bv = a.value or -1, b.value or -1
    if av ~= bv then return av > bv end
    return a.name < b.name
end

local function TabByKey(key)
    for _, spec in ipairs(window.tabs) do
        if spec.key == key then return spec end
    end
end

local function IsAvailable(spec)
    return not spec.isAvailable or spec.isAvailable()
end

---------------------------------------------------------------------------
-- Data
---------------------------------------------------------------------------

-- Adds one entry per mark of this set to `out` (unsorted). Returns the value of those in the bags.
function window.MarkEntries(set, out, valueOf)
    if not (ns.char and set:HasMarks()) then return 0 end
    local index = set:IndexInBags()
    local total = 0
    for guid, mark in pairs(set.marks) do
        local pos = index[guid]
        local bag, slot
        local link, count, icon = mark.link, mark.count or 1, nil
        if pos then
            bag, slot = floor(pos / 1000), pos % 1000
            local info = GetContainerItemInfo(bag, slot)
            if info then
                link = info.hyperlink or link
                count = info.stackCount or count
                icon = info.iconFileID
                mark.link, mark.count = link, count
            end
        end
        local e = {
            guid = guid, link = link, itemID = mark.itemID, count = count,
            bag = bag, slot = slot, inBags = pos ~= nil,
            icon = icon or (GetItemIconByID and GetItemIconByID(mark.itemID)) or QUESTION_ICON,
            name = link and link:match("%[(.-)%]") or ("item:" .. tostring(mark.itemID)),
        }
        if valueOf then e.value = valueOf(e) end
        if pos and e.value then total = total + e.value end
        out[#out + 1] = e
    end
    return total
end

-- Fills `out` with the tab's entries. Returns the value of the marked items in the bags.
local function CollectEntries(spec, out)
    wipe(out)
    if spec.collect then return ns.char and spec.collect(out) or 0 end
    local total = window.MarkEntries(spec.set, out, spec.valueOf)
    table.sort(out, SortEntries)
    return total
end

-- Number of marks, number in bags, value of those in bags (minimap tooltip).
function window:Summary(key)
    local spec = TabByKey(key)
    if not spec then return 0, 0, 0 end
    local list = {}
    local total = CollectEntries(spec, list)
    local inBags = 0
    for i = 1, #list do if list[i].inBags then inBags = inBags + 1 end end
    return #list, inBags, total
end

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------

local function IsOurItem(owner)
    return owner and owner.bagPlannerWindow == window
end

local function ItemOnEnter(self)
    local e = self.entry
    if not (e and current) then return end
    self:GetParent().Highlight:Show()
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if e.header then
        if not e.tooltip then
            GameTooltip:Hide()
            return
        end
        GameTooltip:AddLine(e.text, 1, 0.82, 0)
        GameTooltip:AddLine(e.tooltip, 1, 1, 1, true)
        GameTooltip:Show()
        return
    end
    -- A bag item tooltip also enables the mark keybinds (Hover.lua): press one here to unmark.
    if e.bag and ns.GetGUID(e.bag, e.slot) == e.guid then
        GameTooltip:SetBagItem(e.bag, e.slot)
    elseif e.link then
        GameTooltip:SetHyperlink(e.link)
        if current.notInBagsText then GameTooltip:AddLine(current.notInBagsText, 0.6, 0.6, 0.6, true) end
    end
    if current.tooltipLines then current.tooltipLines(e, GameTooltip) end
    if current.removeText then GameTooltip:AddLine(current.removeText, 0.6, 0.6, 0.6) end
    GameTooltip:Show()
end

local function ItemOnLeave(self)
    self:GetParent().Highlight:Hide()
    GameTooltip:Hide()
end

local function ItemOnClick(self, mouseButton)
    local e = self.entry
    if not (e and current) then return end
    if e.header then
        if mouseButton == "LeftButton" and current.onHeaderClick then current.onHeaderClick(e) end
    elseif mouseButton == "RightButton" then
        if current.onRightClick then
            current.onRightClick(e, self)
        else
            current.set:UnmarkByUser(e.guid) -- the list refreshes itself (OnMarksChanged)
        end
    elseif e.link and HandleModifiedItemClick then
        HandleModifiedItemClick(e.link)
    end
end

local function CheckOnClick(self)
    local e = self.entry
    if e and current and current.onCheck then current.onCheck(e, self:GetChecked() and true or false) end
end

local function CheckOnEnter(self)
    self:GetParent().Highlight:Show()
    local e = self.entry
    local text = e and current and current.checkTooltip and current.checkTooltip(e)
    if not text then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(text, 1, 1, 1, 1, true)
    GameTooltip:Show()
end

local function CheckOnLeave(self)
    self:GetParent().Highlight:Hide()
    GameTooltip:Hide()
end

local function FoldOnClick(self)
    local e = self.entry
    if e and current and current.onHeaderClick then current.onHeaderClick(e) end
end

local function SetMarker(row, shown)
    row.MarkerTint:SetShown(shown)
    row.MarkerBar:SetShown(shown)
end

local function GetRow(i)
    local row = rows[i]
    if row then return row end
    row = CreateFrame("Frame", nil, frame.Content)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("TOPRIGHT", 0, -(i - 1) * ROW_H) -- as wide as the scroll area (it follows the window)

    -- Alternating stripes + hover highlight across the whole row.
    if i % 2 == 0 then
        local stripe = row:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        stripe:SetColorTexture(1, 1, 1, 0.035)
    end
    row.Highlight = row:CreateTexture(nil, "BORDER")
    row.Highlight:SetAllPoints()
    row.Highlight:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    row.Highlight:SetBlendMode("ADD")
    row.Highlight:SetAlpha(0.35)
    row.Highlight:Hide()

    -- Marker (a tab's "this one is next"): gold tint + bar on the left edge.
    row.MarkerTint = row:CreateTexture(nil, "BACKGROUND", nil, 1)
    row.MarkerTint:SetAllPoints()
    row.MarkerTint:SetColorTexture(1, 0.82, 0, 0.08)
    row.MarkerBar = row:CreateTexture(nil, "BORDER", nil, 1)
    row.MarkerBar:SetPoint("TOPLEFT")
    row.MarkerBar:SetPoint("BOTTOMLEFT")
    row.MarkerBar:SetWidth(3)
    row.MarkerBar:SetColorTexture(1, 0.82, 0, 0.9)
    row.SetMarker = SetMarker
    SetMarker(row, false)

    row.Count = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.Count:SetPoint("LEFT", 0, 0)
    row.Count:SetWidth(COUNT_W)
    row.Count:SetJustifyH("RIGHT")

    row.Money = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.Money:SetPoint("RIGHT", 0, 0)
    row.Money:SetJustifyH("RIGHT")

    -- The hoverable item (icon + name): sized to its text so only the item shows the tooltip.
    local item = CreateFrame("Button", nil, row)
    item:SetPoint("LEFT", row.Count, "RIGHT", 6, 0)
    item:SetHeight(ROW_H)
    item:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    item:SetScript("OnEnter", ItemOnEnter)
    item:SetScript("OnLeave", ItemOnLeave)
    item:SetScript("OnClick", ItemOnClick)
    item.bagPlannerWindow = window
    item.Icon = item:CreateTexture(nil, "ARTWORK")
    item.Icon:SetSize(ICON_SIZE, ICON_SIZE)
    item.Icon:SetPoint("LEFT")
    item.Icon:SetTexCoord(0.07, 0.93, 0.07, 0.93) -- trim the default icon border
    item.Text = item:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    item.Text:SetPoint("LEFT", item.Icon, "RIGHT", 5, 0)
    item.Text:SetPoint("RIGHT")
    item.Text:SetJustifyH("LEFT")
    item.Text:SetWordWrap(false)
    row.Item = item

    -- Optional checkbox (checkable tabs) and header +/- button, placed per row by SetRow.
    local check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    check:SetSize(CHECK_SIZE, CHECK_SIZE)
    check:SetScript("OnClick", CheckOnClick)
    check:SetScript("OnEnter", CheckOnEnter)
    check:SetScript("OnLeave", CheckOnLeave)
    check:Hide()
    row.Check = check
    local fold = CreateFrame("Button", nil, row)
    fold:SetSize(FOLD_SIZE, FOLD_SIZE)
    fold:SetHighlightTexture("Interface\\Buttons\\UI-PlusButton-Hilight", "ADD")
    fold:SetScript("OnClick", FoldOnClick)
    fold:Hide()
    row.Fold = fold

    rows[i] = row
    return row
end

-- The checkbox at x, when the tab makes this entry checkable. Returns the x after it.
local function PlaceCheck(row, e, x)
    local check = row.Check
    if current.checkable and current.checkable(e) then
        check.entry = e
        check:ClearAllPoints()
        check:SetPoint("LEFT", row, "LEFT", x - 1, 0)
        check:SetChecked(current.isChecked and current.isChecked(e) and true or false)
        check:Show()
        return x + CHECK_W
    end
    check.entry = nil
    check:Hide()
    return x
end

local function SetHeaderRow(row, e)
    row.Count:SetText("")
    row.Money:SetText(e.value and Money(e.value) or e.note or "")
    row.Money:SetTextColor(1, 0.82, 0)
    row.Money:SetAlpha(1)
    SetMarker(row, false)
    local x = 4 + (e.indent or 0)
    local fold = row.Fold
    if e.foldable then
        fold.entry = e
        fold:SetNormalTexture(e.folded and PLUS_TEX or MINUS_TEX)
        fold:ClearAllPoints()
        fold:SetPoint("LEFT", row, "LEFT", x, 0)
        fold:Show()
        x = x + FOLD_W
    else
        fold.entry = nil
        fold:Hide()
    end
    x = PlaceCheck(row, e, x)
    row.Item.Icon:Hide()
    row.Item.Text:ClearAllPoints()
    row.Item.Text:SetPoint("LEFT")
    row.Item.Text:SetPoint("RIGHT")
    row.Item.Text:SetAlpha(1)
    row.Item.Text:SetText(e.text)
    row.Item.entry = e
    local room = ContentWidth() - 10 - x - row.Money:GetStringWidth()
    row.Item:ClearAllPoints()
    row.Item:SetPoint("LEFT", row, "LEFT", x, 0)
    row.Item:SetWidth(max(10, min(row.Item.Text:GetStringWidth() + 2, room)))
    row:Show()
end

local function SetRow(row, e)
    if e.header then return SetHeaderRow(row, e) end
    row.Fold.entry = nil
    row.Fold:Hide()
    local x = PlaceCheck(row, e, 0)
    row.Count:ClearAllPoints()
    row.Count:SetPoint("LEFT", row, "LEFT", x, 0)
    row.Item.Icon:Show()
    row.Item.Text:ClearAllPoints()
    row.Item.Text:SetPoint("LEFT", row.Item.Icon, "RIGHT", 5, 0)
    row.Item.Text:SetPoint("RIGHT")
    row.Item:ClearAllPoints()
    row.Item:SetPoint("LEFT", row.Count, "RIGHT", 6, 0)

    local dim = not e.inBags or e.dim
    row.Count:SetText(e.count .. "x")
    if e.note then
        row.Money:SetText(e.note)
        row.Money:SetTextColor(0.6, 0.6, 0.6)
    else
        row.Money:SetText(e.value and Money(e.value) or ((current.valueOf or current.collect) and UNKNOWN_VALUE or ""))
        row.Money:SetTextColor(1, 1, 1)
    end
    SetMarker(row, false)
    local alpha = dim and 0.45 or 1
    row.Count:SetAlpha(alpha)
    row.Money:SetAlpha(alpha)
    row.Item.Text:SetAlpha(dim and 0.6 or 1)
    row.Item.Icon:SetTexture(e.icon)
    row.Item.Icon:SetDesaturated(dim and true or false)
    row.Item.Icon:SetAlpha(dim and 0.6 or 1)
    row.Item.Text:SetText(e.link or e.name)
    row.Item.entry = e
    if current.decorateRow then current.decorateRow(row, e) end

    local text = row.Item.Text
    local textW = text.GetUnboundedStringWidth and text:GetUnboundedStringWidth() or text:GetStringWidth()
    local room = ContentWidth() - x - COUNT_W - 6 - ICON_SIZE - 5 - 10 - row.Money:GetStringWidth()
    row.Item:SetWidth(ICON_SIZE + 5 + max(10, min(textW + 2, room)))
    row:Show()
end

---------------------------------------------------------------------------
-- Tabs
---------------------------------------------------------------------------

local function ApplyResizeBounds()
    if frame.SetResizeBounds then
        frame:SetResizeBounds(width, MIN_H + MAX_FOOTER, width, MAX_H)
    else
        frame:SetMinResize(width, MIN_H + MAX_FOOTER)
        frame:SetMaxResize(width, MAX_H)
    end
end

-- The tabs hang below the window and must not stick out past it: three tabs with their counts need
-- more than WIDTH. The window (and with it the rows) grows to fit them, and shrinks back to WIDTH.
local function FitWidth(tabsWidth)
    local w = max(WIDTH, ceil(tabsWidth))
    if w == width then return end
    width = w
    frame:SetWidth(w)
    frame.Content:SetWidth(ContentWidth())
    ApplyResizeBounds()
end

-- Places the footer (band, separator, total) above the tab's own widgets.
local function Layout(footerH)
    frame.Scroll:SetPoint("BOTTOMRIGHT", -32, 38 + footerH)
    frame.Band:SetPoint("TOPRIGHT", frame, "BOTTOMRIGHT", -frame.insetSide, 32 + footerH)
    frame.Sep:ClearAllPoints()
    frame.Sep:SetPoint("BOTTOMLEFT", 14, 32 + footerH)
    frame.Sep:SetPoint("BOTTOMRIGHT", -32, 32 + footerH)
    frame.TotalLabel:SetPoint("BOTTOMLEFT", 14 + COUNT_W - 30, 13 + footerH)
    frame.TotalMoney:SetPoint("BOTTOMRIGHT", -32, 13 + footerH)
end

-- quiet: no onSelect (the window is about to show, and OnShow calls it).
local function SwitchTo(spec, quiet)
    if current == spec then return end
    if current and current.onDeselect then current.onDeselect(frame) end
    current = spec
    ns.db.listTab = spec.key
    if not spec.built then
        spec.built = true
        if spec.secure then window.secure = true end
        if spec.onCreate then spec.onCreate(frame) end
    end
    Layout(min(spec.footerHeight or 0, MAX_FOOTER))
    frame.Scroll:SetVerticalScroll(0)
    if spec.onSelect and not quiet then spec.onSelect(frame) end
end

-- A secure tab never built can't be built in combat (the window would be stuck open).
local function CanSwitchTo(spec)
    return not (spec.secure and not spec.built and InCombatLockdown())
end

-- Labels (with counts), which tabs show, which one is selected. Falls back to the first available
-- tab when the shown one became unavailable (e.g. disenchant planning was turned off).
local function UpdateTabs()
    if not IsAvailable(current) then
        for _, spec in ipairs(window.tabs) do
            if IsAvailable(spec) then SwitchTo(spec) break end
        end
    end
    local prev
    local used = TAB_MARGIN -- width the tabs take, from the window's left edge
    for _, spec in ipairs(window.tabs) do
        local tab = spec.tabButton
        local shown = IsAvailable(spec)
        tab:SetShown(shown)
        if shown then
            local gap, x, y = Compat.TabSpacing(tab)
            tab:ClearAllPoints()
            if prev then
                tab:SetPoint("TOPLEFT", prev, "TOPRIGHT", gap, 0)
                used = used + gap
            else
                tab:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", x, y)
                used = used + x
            end
            prev = tab
            local icon = spec.icon and ("|T" .. spec.icon .. ":14:14:0:0:64:64:5:59:5:59|t ") or ""
            local count
            if spec.count then count = spec.count() else count = spec.set:Count() end
            Compat.SetTabText(tab, icon .. spec.label .. (count and (" (" .. count .. ")") or ""))
            Compat.SetTabSelected(tab, spec == current)
            used = used + tab:GetWidth()
        end
    end
    FitWidth(used)
end

local function TabOnClick(tab)
    local spec = tab.bagPlannerTab
    if spec == current then return end
    if not CanSwitchTo(spec) then
        ns.Print(spec.label .. " opens when combat ends.")
        return
    end
    if PlaySound and SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB then PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB) end
    SwitchTo(spec)
    Refresh()
end

---------------------------------------------------------------------------
-- Refresh
---------------------------------------------------------------------------

function Refresh()
    if not (frame and frame:IsShown() and current) then return end
    UpdateTabs()
    local spec = current
    local total = CollectEntries(spec, entries)
    if spec.onEntries then spec.onEntries(frame, entries, total) end

    for i = 1, #entries do SetRow(GetRow(i), entries[i]) end
    for i = #entries + 1, #rows do
        rows[i]:Hide()
        rows[i].Highlight:Hide()
        rows[i].Item.entry = nil
        rows[i].Check.entry = nil
        rows[i].Fold.entry = nil
    end
    frame.Content:SetHeight(max(1, #entries * ROW_H))

    local covered = spec.coversList and spec.coversList()
    frame.Scroll:SetShown(not covered)
    frame.Empty:SetText(spec.emptyText or "")
    frame.Empty:SetShown(#entries == 0 and not covered)
    frame.TotalLabel:SetText(spec.totalLabel or "Total")
    frame.TotalMoney:SetText(spec.totalText and spec.totalText(entries, total) or Money(total))

    -- The tooltip may belong to a row whose item just changed (e.g. unmarked with the keybind).
    local owner = GameTooltip:IsShown() and GameTooltip:GetOwner()
    if IsOurItem(owner) then
        if owner.entry and owner:IsVisible() and owner:IsMouseOver() then ItemOnEnter(owner) else GameTooltip:Hide() end
    end
end

local refreshQueued = false
local function RunQueuedRefresh()
    refreshQueued = false
    Refresh()
end
function QueueRefresh()
    if refreshQueued then return end
    refreshQueued = true
    C_Timer.After(0, RunQueuedRefresh)
end

ns.OnMarksChanged(function()
    if frame and frame:IsShown() then QueueRefresh() end
end)

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------

local function SavePosition()
    local saved = ns.db.listWindow
    local point, _, relPoint, x, y = frame:GetPoint(1)
    saved.point, saved.relPoint, saved.x, saved.y = point, relPoint, x, y
    saved.height = floor(frame:GetHeight() + 0.5)
end

local function RestorePosition()
    local saved = ns.db.listWindow
    frame:ClearAllPoints()
    if saved.point then
        frame:SetPoint(saved.point, UIParent, saved.relPoint or saved.point, saved.x or 0, saved.y or 0)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    end
    frame:SetSize(width, max(MIN_H + MAX_FOOTER, min(MAX_H, saved.height or DEFAULT_H)))
end

local function CreateWindow()
    frame = Compat.CreatePanelFrame(FRAME_NAME, "BagPlanner")
    frame:Hide()
    frame:SetFrameStrata("MEDIUM")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:SetResizable(true)
    ApplyResizeBounds()
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(f)
        f:StopMovingOrSizing()
        SavePosition()
    end)

    -- Scrolling list
    local scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 12, -(frame.insetTop + 10))
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(ContentWidth(), 1)
    scroll:SetScrollChild(content)
    frame.Scroll, frame.Content = scroll, content

    frame.Empty = frame:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    frame.Empty:SetPoint("TOPLEFT", scroll, "TOPLEFT", 4, -8)
    frame.Empty:SetPoint("RIGHT", scroll, "RIGHT", -4, 0)
    frame.Empty:SetJustifyH("LEFT")

    -- Footer: shaded band, separator, total (a tab's widgets go below the total; Layout places them)
    frame.Band = frame:CreateTexture(nil, "BORDER")
    frame.Band:SetPoint("BOTTOMLEFT", frame.insetSide + 2, frame.insetBottom)
    frame.Band:SetColorTexture(0, 0, 0, 0.3)
    frame.Sep = frame:CreateTexture(nil, "ARTWORK")
    frame.Sep:SetColorTexture(1, 1, 1, 0.12)
    frame.Sep:SetHeight(1)
    frame.TotalLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    frame.TotalMoney = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    frame.TotalMoney:SetJustifyH("RIGHT")
    Layout(0)

    -- Vertical resize grip
    local grip = CreateFrame("Button", nil, frame)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -5, 5)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function() frame:StartSizing("BOTTOM") end)
    grip:SetScript("OnMouseUp", function()
        frame:StopMovingOrSizing()
        SavePosition()
    end)

    for i, spec in ipairs(window.tabs) do
        local tab = Compat.CreateTab(frame, FRAME_NAME .. "Tab" .. i)
        tab:SetID(i)
        tab.bagPlannerTab = spec
        tab:SetScript("OnClick", TabOnClick)
        spec.tabButton = tab
    end

    -- Live updates only while visible: no bag listeners otherwise.
    frame:SetScript("OnShow", function(f)
        f:RegisterEvent("BAG_UPDATE_DELAYED")
        f:RegisterEvent("GET_ITEM_INFO_RECEIVED")
        if current and current.onSelect then current.onSelect(f) end
        Refresh()
    end)
    frame:SetScript("OnHide", function(f)
        f:UnregisterAllEvents()
        if IsOurItem(GameTooltip:GetOwner()) then GameTooltip:Hide() end
        if current and current.onDeselect then current.onDeselect(f) end
    end)
    frame:SetScript("OnEvent", QueueRefresh)

    tinsert(UISpecialFrames, FRAME_NAME) -- Escape closes it
    RestorePosition()
end

---------------------------------------------------------------------------
-- Object
---------------------------------------------------------------------------

function window:AddTab(spec)
    self.tabs[#self.tabs + 1] = spec
end

function window:IsShown(key)
    return frame ~= nil and frame:IsShown() and (key == nil or (current and current.key == key))
end

function window:Refresh() Refresh() end
function window:QueueRefresh() QueueRefresh() end

-- Shows the window on the tab `key` (default: the one shown last). In combat a window holding a
-- protected frame can't be shown: it opens when combat ends.
function window:Open(key)
    if not ns.db or #self.tabs == 0 then return end
    local spec = TabByKey(key or ns.db.listTab)
    if not (spec and IsAvailable(spec)) then
        if key and spec then ns.Print(spec.unavailableText or (spec.label .. " is not available.")) end
        spec = nil
        for _, s in ipairs(self.tabs) do
            if IsAvailable(s) then spec = s break end
        end
        if not spec then return end
    end
    if InCombatLockdown() and (self.secure or not CanSwitchTo(spec)) then
        reopenTab = spec.key
        ns.Print("The BagPlanner window opens when combat ends.")
        return
    end
    if not frame then CreateWindow() end
    if frame:IsShown() then
        SwitchTo(spec)
        Refresh()
    else
        SwitchTo(spec, true)
        frame:Show()
    end
end

function window:Hide()
    if frame then frame:Hide() end
end

-- Shown on that tab (or, without a key, at all): close it. Otherwise open it there.
function window:Toggle(key)
    if self:IsShown(key) then self:Hide() else self:Open(key) end
end

-- Combat: a window holding a protected frame closes while it still may, and comes back afterwards.
ns.RegisterEvent("PLAYER_REGEN_DISABLED", function()
    if window.secure and frame and frame:IsShown() then
        reopenTab = current and current.key
        frame:Hide()
    end
end)
ns.RegisterEvent("PLAYER_REGEN_ENABLED", function()
    if reopenTab then
        local key = reopenTab
        reopenTab = nil
        window:Open(key)
    end
end)
