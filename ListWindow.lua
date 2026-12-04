-- VendorPlanner: list window (shared by the sell list and the disenchant list)
-- A small, vertically resizable window listing the items of one mark set:
--   4x [Item]           31g 20s 10c
--   ------------------------------
--   Total               32g 40s 20c
-- ns.CreateListWindow(spec) only stores the spec: the frame is built on first open (nothing is
-- created at load). Listens to bag events only while shown.
--
-- spec fields (* = required):
--   name*          global frame name (Escape closes it)
--   set*           the mark set listed (ns.SellMarks / ns.DisenchantMarks)
--   savedKey*      ns.db key holding position + height
--   title*         function(count) -> window title
--   valueOf*       function(entry) -> copper, or nil = unknown (shown as "?", not in the total).
--                  entry has guid, link, itemID, count, bag, slot, inBags.
--   emptyText      shown when nothing is marked
--   totalLabel     footer label (default "Total")
--   notInBagsText  tooltip line for marked items that are not in the bags
--   removeText     tooltip line for the right-click
--   defaultX       horizontal offset from the screen center before the window was ever moved
--   footerHeight   extra room at the bottom, below the total, for spec widgets (default 0)
--   onCreate(frame)                     builds those widgets
--   onEntries(frame, entries, total)    after collecting, before the rows are drawn
--   decorateRow(row, entry)             after a row is drawn
--   tooltipLines(entry, tooltip)        extra lines on an item's tooltip
--   onShow(frame), onHide(frame)
-- Returns an object: :Toggle(), :Show(), :Hide(), :IsShown(), :Refresh(), :QueueRefresh(), :Summary().

local _, ns = ...

local WIDTH = 330
local MIN_H, MAX_H, DEFAULT_H = 150, 800, 280
local ROW_H = 22
local COUNT_W = 34
local ICON_SIZE = 18
local GetItemIconByID = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
local QUESTION_ICON = 134400 -- INV_Misc_QuestionMark
local CONTENT_W = WIDTH - 12 - 32 -- scroll area: left margin, right margin incl. scroll bar
local UNKNOWN_VALUE = "|cff808080?|r"

local floor, max, min = math.floor, math.max, math.min
local GetContainerItemInfo = C_Container.GetContainerItemInfo
local CoinText = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or GetCoinTextureString

local function Money(copper)
    return CoinText(copper or 0)
end

local function SortEntries(a, b)
    if a.inBags ~= b.inBags then return a.inBags end
    local av, bv = a.value or -1, b.value or -1
    if av ~= bv then return av > bv end
    return a.name < b.name
end

function ns.CreateListWindow(spec)
    local window = {}
    local frame        -- created on first open
    local rows = {}    -- row frame pool
    local entries = {} -- built on refresh
    local footerH = spec.footerHeight or 0

    -----------------------------------------------------------------------
    -- Data
    -----------------------------------------------------------------------

    -- Fills `out` with one entry per mark. Returns the total value of marked items in the bags.
    local function CollectEntries(out)
        wipe(out)
        local set = spec.set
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
            e.value = spec.valueOf(e)
            if pos and e.value then total = total + e.value end
            out[#out + 1] = e
        end
        table.sort(out, SortEntries)
        return total
    end

    -- Number of marks, number in bags, value of those in bags (minimap tooltip).
    function window:Summary()
        local list = {}
        local total = CollectEntries(list)
        local inBags = 0
        for i = 1, #list do if list[i].inBags then inBags = inBags + 1 end end
        return #list, inBags, total
    end

    -----------------------------------------------------------------------
    -- Rows
    -----------------------------------------------------------------------

    local function ItemOnEnter(self)
        local e = self.entry
        if not e then return end
        self:GetParent().Highlight:Show()
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        -- A bag item tooltip also enables the mark keybinds (Hover.lua): press one here to unmark.
        if e.bag and ns.GetGUID(e.bag, e.slot) == e.guid then
            GameTooltip:SetBagItem(e.bag, e.slot)
        elseif e.link then
            GameTooltip:SetHyperlink(e.link)
            if spec.notInBagsText then GameTooltip:AddLine(spec.notInBagsText, 0.6, 0.6, 0.6, true) end
        end
        if spec.tooltipLines then spec.tooltipLines(e, GameTooltip) end
        if spec.removeText then GameTooltip:AddLine(spec.removeText, 0.6, 0.6, 0.6) end
        GameTooltip:Show()
    end

    local function ItemOnLeave(self)
        self:GetParent().Highlight:Hide()
        GameTooltip:Hide()
    end

    local function ItemOnClick(self, mouseButton)
        local e = self.entry
        if not e then return end
        if mouseButton == "RightButton" then
            spec.set:Unmark(e.guid) -- the list refreshes itself (OnMarksChanged)
        elseif e.link and HandleModifiedItemClick then
            HandleModifiedItemClick(e.link)
        end
    end

    local function GetRow(i)
        local row = rows[i]
        if row then return row end
        local parent = frame.Content
        row = CreateFrame("Frame", nil, parent)
        row:SetSize(CONTENT_W, ROW_H)
        row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)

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
        item.vendorPlannerWindow = window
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

        rows[i] = row
        return row
    end

    local function SetRow(row, e)
        local dim = not e.inBags
        row.Count:SetText(e.count .. "x")
        row.Money:SetText(e.value and Money(e.value) or UNKNOWN_VALUE)
        local alpha = dim and 0.45 or 1
        row.Count:SetAlpha(alpha)
        row.Money:SetAlpha(alpha)
        row.Item.Text:SetAlpha(dim and 0.6 or 1)
        row.Item.Icon:SetTexture(e.icon)
        row.Item.Icon:SetDesaturated(dim)
        row.Item.Icon:SetAlpha(dim and 0.6 or 1)
        row.Item.Text:SetText(e.link or e.name)
        row.Item.entry = e
        if spec.decorateRow then spec.decorateRow(row, e) end

        local text = row.Item.Text
        local textW = text.GetUnboundedStringWidth and text:GetUnboundedStringWidth() or text:GetStringWidth()
        local room = CONTENT_W - COUNT_W - 6 - ICON_SIZE - 5 - 10 - row.Money:GetStringWidth()
        row.Item:SetWidth(ICON_SIZE + 5 + max(10, min(textW + 2, room)))
        row:Show()
    end

    -----------------------------------------------------------------------
    -- Refresh
    -----------------------------------------------------------------------

    local function IsOurItem(owner)
        return owner and owner.vendorPlannerWindow == window
    end

    local function Refresh()
        if not (frame and frame:IsShown()) then return end
        local total = CollectEntries(entries)
        if spec.onEntries then spec.onEntries(frame, entries, total) end

        for i = 1, #entries do SetRow(GetRow(i), entries[i]) end
        for i = #entries + 1, #rows do
            rows[i]:Hide()
            rows[i].Highlight:Hide()
            rows[i].Item.entry = nil
        end
        frame.Content:SetHeight(max(1, #entries * ROW_H))

        frame.Empty:SetShown(#entries == 0)
        frame.TotalMoney:SetText(Money(total))
        if frame.TitleText then frame.TitleText:SetText(spec.title(#entries)) end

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
    local function QueueRefresh()
        if refreshQueued then return end
        refreshQueued = true
        C_Timer.After(0, RunQueuedRefresh)
    end

    ns.OnMarksChanged(function()
        if frame and frame:IsShown() then QueueRefresh() end
    end)

    -----------------------------------------------------------------------
    -- Window
    -----------------------------------------------------------------------

    local function SavePosition()
        local saved = ns.db[spec.savedKey]
        local point, _, relPoint, x, y = frame:GetPoint(1)
        saved.point, saved.relPoint, saved.x, saved.y = point, relPoint, x, y
        saved.height = floor(frame:GetHeight() + 0.5)
    end

    local function RestorePosition()
        local saved = ns.db[spec.savedKey]
        frame:ClearAllPoints()
        if saved.point then
            frame:SetPoint(saved.point, UIParent, saved.relPoint or saved.point, saved.x or 0, saved.y or 0)
        else
            frame:SetPoint("CENTER", UIParent, "CENTER", spec.defaultX or 0, 0)
        end
        frame:SetSize(WIDTH, max(MIN_H, min(MAX_H, saved.height or DEFAULT_H)))
    end

    local function CreateWindow()
        frame = ns.Compat.CreatePanelFrame(spec.name, spec.title(0))
        frame:Hide()
        frame:SetFrameStrata("MEDIUM")
        frame:SetToplevel(true)
        frame:SetClampedToScreen(true)
        frame:EnableMouse(true)
        frame:SetMovable(true)
        frame:SetResizable(true)
        if frame.SetResizeBounds then
            frame:SetResizeBounds(WIDTH, MIN_H + footerH, WIDTH, MAX_H)
        else
            frame:SetMinResize(WIDTH, MIN_H + footerH)
            frame:SetMaxResize(WIDTH, MAX_H)
        end
        frame:RegisterForDrag("LeftButton")
        frame:SetScript("OnDragStart", frame.StartMoving)
        frame:SetScript("OnDragStop", function(f)
            f:StopMovingOrSizing()
            SavePosition()
        end)

        -- Scrolling list
        local scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", 12, -(frame.insetTop + 10))
        scroll:SetPoint("BOTTOMRIGHT", -32, 38 + footerH)
        local content = CreateFrame("Frame", nil, scroll)
        content:SetSize(CONTENT_W, 1)
        scroll:SetScrollChild(content)
        frame.Scroll, frame.Content = scroll, content

        frame.Empty = frame:CreateFontString(nil, "OVERLAY", "GameFontDisable")
        frame.Empty:SetPoint("TOPLEFT", scroll, "TOPLEFT", 4, -8)
        frame.Empty:SetPoint("RIGHT", scroll, "RIGHT", -4, 0)
        frame.Empty:SetJustifyH("LEFT")
        frame.Empty:SetText(spec.emptyText or "")

        -- Footer: shaded band, separator, total (spec widgets go in the footerH below the total)
        local band = frame:CreateTexture(nil, "BORDER")
        band:SetPoint("BOTTOMLEFT", frame.insetSide + 2, frame.insetBottom)
        band:SetPoint("TOPRIGHT", frame, "BOTTOMRIGHT", -frame.insetSide, 32 + footerH)
        band:SetColorTexture(0, 0, 0, 0.3)
        local sep = frame:CreateTexture(nil, "ARTWORK")
        sep:SetColorTexture(1, 1, 1, 0.12)
        sep:SetHeight(1)
        sep:SetPoint("BOTTOMLEFT", 14, 32 + footerH)
        sep:SetPoint("BOTTOMRIGHT", -32, 32 + footerH)

        local label = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        label:SetPoint("BOTTOMLEFT", 14 + COUNT_W - 30, 13 + footerH)
        label:SetText(spec.totalLabel or "Total")
        frame.TotalMoney = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        frame.TotalMoney:SetPoint("BOTTOMRIGHT", -32, 13 + footerH)
        frame.TotalMoney:SetJustifyH("RIGHT")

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

        if spec.onCreate then spec.onCreate(frame) end

        -- Live updates only while visible: no bag listeners otherwise.
        frame:SetScript("OnShow", function(f)
            f:RegisterEvent("BAG_UPDATE_DELAYED")
            f:RegisterEvent("GET_ITEM_INFO_RECEIVED")
            if spec.onShow then spec.onShow(f) end
            Refresh()
        end)
        frame:SetScript("OnHide", function(f)
            f:UnregisterAllEvents()
            if IsOurItem(GameTooltip:GetOwner()) then GameTooltip:Hide() end
            if spec.onHide then spec.onHide(f) end
        end)
        frame:SetScript("OnEvent", QueueRefresh)

        tinsert(UISpecialFrames, spec.name) -- Escape closes it
        RestorePosition()
    end

    -----------------------------------------------------------------------
    -- Object
    -----------------------------------------------------------------------

    function window:IsShown() return frame ~= nil and frame:IsShown() end
    function window:Refresh() Refresh() end
    function window:QueueRefresh() QueueRefresh() end
    function window:Show()
        if not ns.db then return end
        if not frame then CreateWindow() end
        frame:Show()
    end
    function window:Hide()
        if frame then frame:Hide() end
    end
    function window:Toggle()
        if self:IsShown() then self:Hide() else self:Show() end
    end

    return window
end
