-- BagPlanner: Compat
-- The ONLY place that knows which WoW client the addon runs on. Every difference between clients
-- (bag/bank layout, bag frames, items a vendor will not take without a confirmation) is answered
-- here; the other files ask ns.Compat and never test the client themselves.
--
-- Supported: WoW Forever (Classic rules on the modern client, ## Interface 16xxx) and Retail
-- (## Interface 12xxxx). Both share the modern bag layout: backpack, 4 bags, reagent bag index,
-- character bank tabs. Retail adds a real reagent bag and the warband (account) bank.
-- Rule of thumb: detect by capability (does the API / enum value exist?), not by version, and
-- make unknown cases harmless (a bag ID the client lacks just reports 0 slots).

local _, ns = ...

local Compat = {}
ns.Compat = Compat

local interface = select(4, GetBuildInfo()) or 0
local BagIndex = (Enum and Enum.BagIndex) or {}

Compat.interface = interface
Compat.isForever = interface >= 16000 and interface < 20000
Compat.isRetail = not Compat.isForever and WOW_PROJECT_ID == WOW_PROJECT_MAINLINE
-- Short client name, for chat output / bug reports.
Compat.flavor = Compat.isRetail and "Retail" or Compat.isForever and "Forever" or "Classic"

---------------------------------------------------------------------------
-- Bag layout
---------------------------------------------------------------------------

local function AddUnique(list, seen, bag)
    if bag and not seen[bag] then
        seen[bag] = true
        list[#list + 1] = bag
    end
end

-- Enum.BagIndex[prefix .. 1], [prefix .. 2], ... for as long as the client defines them.
local function AddNumbered(list, seen, prefix)
    local i = 1
    while BagIndex[prefix .. i] do
        AddUnique(list, seen, BagIndex[prefix .. i])
        i = i + 1
    end
end

-- Carried bags: the only bags that are ever sold from. Backpack + equipped bags + reagent bag.
-- Never include bank or keyring IDs here (Seller only sells from this list).
local CARRIED_BAGS = {}
do
    local seen = {}
    AddUnique(CARRIED_BAGS, seen, BagIndex.Backpack or 0)
    for bag = 1, (NUM_BAG_SLOTS or 4) do AddUnique(CARRIED_BAGS, seen, BagIndex["Bag_" .. bag] or bag) end
    AddUnique(CARRIED_BAGS, seen, BagIndex.ReagentBag) -- retail; on Forever it exists but has 0 slots
end
Compat.CARRIED_BAGS = CARRIED_BAGS

-- Bank containers (only readable while the bank is open). Used to keep marks on banked items.
-- DEPOSIT_BAGS: the part of it that marked items are deposited into: the character's own bank only
-- (never the warband bank, which refuses soulbound items; never a reagent bank, reagents only).
local BANK_BAGS, DEPOSIT_BAGS = {}, {}
do
    local seen, seenDeposit = {}, {}
    if BagIndex.CharacterBankTab_1 then
        -- Modern bank (Forever and Retail 11.2+): character bank tabs, plus the warband bank on retail.
        AddNumbered(BANK_BAGS, seen, "CharacterBankTab_")
        AddNumbered(DEPOSIT_BAGS, seenDeposit, "CharacterBankTab_")
        AddNumbered(BANK_BAGS, seen, "AccountBankTab_")
    else
        -- Older clients: bank container + bank bags right after the carried bags. The enum's bank bag
        -- values are unreliable there, so count from NUM_BAG_SLOTS (same as Syndicator does).
        AddUnique(BANK_BAGS, seen, BagIndex.Bank or BANK_CONTAINER or -1)
        AddUnique(DEPOSIT_BAGS, seenDeposit, BagIndex.Bank or BANK_CONTAINER or -1)
        local first = (NUM_BAG_SLOTS or 4) + 1
        for bag = first, first + (NUM_BANKBAGSLOTS or 6) - 1 do
            AddUnique(BANK_BAGS, seen, bag)
            AddUnique(DEPOSIT_BAGS, seenDeposit, bag)
        end
        AddUnique(BANK_BAGS, seen, BagIndex.Reagentbank or REAGENTBANK_CONTAINER)
    end
end
Compat.BANK_BAGS = BANK_BAGS
Compat.DEPOSIT_BAGS = DEPOSIT_BAGS

---------------------------------------------------------------------------
-- Default bag frames (for the coin overlay)
---------------------------------------------------------------------------

-- Frames that show bag item buttons: the separate bag windows, and retail's combined bags
-- view (the default there). Calls fn(frame) for each frame that exists.
function Compat.ForEachBagFrame(fn)
    for i = 1, (NUM_CONTAINER_FRAMES or 13) do
        local frame = _G["ContainerFrame" .. i]
        if frame then fn(frame) end
    end
    if ContainerFrameCombinedBags then fn(ContainerFrameCombinedBags) end
end

---------------------------------------------------------------------------
-- Items a vendor will not take silently
---------------------------------------------------------------------------

-- Selling these opens a confirmation popup instead of selling, so the seller skips them (they stay
-- marked and are sold once the timer runs out). Retail mostly; harmless where they don't exist.

local GetPurchaseInfo = C_Container and C_Container.GetContainerItemPurchaseInfo
local GetBagItemTooltip = C_TooltipInfo and C_TooltipInfo.GetBagItem
local tradeTimerPrefix = type(BIND_TRADE_TIME_REMAINING) == "string"
    and BIND_TRADE_TIME_REMAINING:match("^(.-)%%s") or nil
if tradeTimerPrefix == "" then tradeTimerPrefix = nil end

local function HasTradeTimer(bag, slot)
    if not (GetBagItemTooltip and tradeTimerPrefix) then return false end
    local data = GetBagItemTooltip(bag, slot)
    if not (data and data.lines) then return false end
    local n = #tradeTimerPrefix
    for _, line in ipairs(data.lines) do
        local text = line.leftText
        if type(text) == "string" and text:sub(1, n) == tradeTimerPrefix then return true end
    end
    return false
end

-- Returns nil if the item in bag/slot can be sold without a popup, else a short reason
-- ("refundable" / "tradeable"). Called once per item per vendor visit, not on hot paths.
function Compat.GetSellBlockReason(bag, slot)
    if GetPurchaseInfo then
        local ok, info = pcall(GetPurchaseInfo, bag, slot, false)
        if ok and type(info) == "table" and (info.refundSeconds or 0) > 0 then return "refundable" end
    end
    if HasTradeTimer(bag, slot) then return "tradeable" end
    return nil
end

---------------------------------------------------------------------------
-- Auction house
---------------------------------------------------------------------------
-- WoW Forever and Retail share the modern auction house (C_AuctionHouse; checked in Blizzard's code,
-- 2027-01-02). A client without it has no auction tab, key or rules.

function Compat.HasAuctionHouse()
    return C_AuctionHouse ~= nil and C_AuctionHouse.PostItem ~= nil and C_AuctionHouse.PostCommodity ~= nil
        and C_AuctionHouse.SendSearchQuery ~= nil
end

-- Does the auction house take prices with copper in them? (Retail: whole silver only.)
function Compat.AuctionTakesCopper()
    local AH = C_AuctionHouse
    return AH ~= nil and AH.SupportsCopperValues ~= nil and AH.SupportsCopperValues() == true
end

---------------------------------------------------------------------------
-- Character names
---------------------------------------------------------------------------
-- WoW Forever characters have a first name and a surname ("Vystery Smith"), and one player's characters
-- often share the first name: only the full name identifies a character, and it is what the mail's To:
-- field takes. UnitName("player") gives the surname as its second value there. On Retail that value is
-- the realm, which is nil for the player, so asking UnitName works on both (capability, not version).

-- The playing character's surname, or nil (no surnames on this client).
function Compat.PlayerSurname()
    local _, surname = UnitName("player")
    return type(surname) == "string" and surname ~= "" and surname or nil
end

-- The playing character's full name: "First Surname" on Forever, "Name" on Retail.
function Compat.PlayerFullName()
    local name = UnitName("player")
    if type(name) ~= "string" or name == "" then return nil end
    local surname = Compat.PlayerSurname()
    if surname and name:sub(-#surname - 1) ~= " " .. surname then name = name .. " " .. surname end
    return name
end

-- Does this client give characters surnames (a name typed without one can't be a full name)?
function Compat.HasSurnames()
    return Compat.PlayerSurname() ~= nil
end

---------------------------------------------------------------------------
-- Frames
---------------------------------------------------------------------------

-- A window frame: Blizzard's modern flat panel (thin border, flat background, modern close button)
-- where the client has it, else the classic gold-framed one. Sets f.TitleText (the title font string)
-- and f.insetTop / f.insetSide / f.insetBottom: the content area's margins inside the border.
function Compat.CreatePanelFrame(name, title)
    local modern = not (C_XMLUtil and C_XMLUtil.GetTemplateInfo)
        or C_XMLUtil.GetTemplateInfo("DefaultPanelFlatTemplate") ~= nil
    local f = CreateFrame("Frame", name, UIParent, modern and "DefaultPanelFlatTemplate" or "BasicFrameTemplateWithInset")
    f.TitleText = (f.TitleContainer and f.TitleContainer.TitleText) or f.TitleText
    if not f.TitleText then
        f.TitleText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        f.TitleText:SetPoint("TOP", 0, -5)
    end
    f.TitleText:SetText(title or "")
    if modern then
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButtonDefaultAnchors")
        close:SetScript("OnClick", function() f:Hide() end)
        f.insetTop, f.insetSide, f.insetBottom = 22, 4, 3
    else
        f.insetTop, f.insetSide, f.insetBottom = 24, 6, 5
    end
    return f, modern
end

-- Tabs hanging below a window, Blizzard style (PanelTabButtonTemplate, as on the character frame),
-- or plain buttons where the client lacks that template. The caller anchors them.
local tabTemplate -- resolved on first use: template name, or false
function Compat.CreateTab(parent, name)
    if tabTemplate == nil then
        local known = not (C_XMLUtil and C_XMLUtil.GetTemplateInfo)
            or C_XMLUtil.GetTemplateInfo("PanelTabButtonTemplate") ~= nil
        tabTemplate = known and "PanelTabButtonTemplate" or false
    end
    local tab = CreateFrame("Button", name, parent, tabTemplate or "UIPanelButtonTemplate")
    tab.bagPlannerPanelTab = tabTemplate and true or false
    if not tab.bagPlannerPanelTab then tab:SetSize(120, 22) end
    return tab
end

-- Space between two tabs, and the first tab's offset from the window's bottom-left corner.
function Compat.TabSpacing(tab)
    if tab.bagPlannerPanelTab then return 3, 12, 2 end
    return 4, 12, -2
end

function Compat.SetTabText(tab, text)
    tab:SetText(text)
    if tab.bagPlannerPanelTab and PanelTemplates_TabResize then
        PanelTemplates_TabResize(tab, 15, nil, 70)
    end
end

function Compat.SetTabSelected(tab, selected)
    if tab.bagPlannerPanelTab and PanelTemplates_SelectTab and PanelTemplates_DeselectTab then
        if selected then PanelTemplates_SelectTab(tab) else PanelTemplates_DeselectTab(tab) end
    elseif selected then
        tab:LockHighlight()
    else
        tab:UnlockHighlight()
    end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

-- Does this client know the event? Registering an unknown one is an error, and the two clients have
-- different profession windows (CRAFT_* exists only where Enchanting has its own craft window).
local probe -- frame for the fallback test, created on first use
function Compat.IsEventValid(event)
    if C_EventUtils and C_EventUtils.IsEventValid then
        return C_EventUtils.IsEventValid(event) and true or false
    end
    probe = probe or CreateFrame("Frame")
    local ok = pcall(probe.RegisterEvent, probe, event)
    if ok then probe:UnregisterEvent(event) end
    return ok
end

---------------------------------------------------------------------------
-- Context menu
---------------------------------------------------------------------------
-- Compat.ShowContextMenu(owner, title, items): a right-click menu at the cursor. items: list of
-- { text, func, tooltip (optional), checked (optional: a choice among several, true = the current one) }. Blizzard's menu (MenuUtil) where the client has it, else a
-- small menu of our own (closes on a click elsewhere, Escape, or after a choice).

local function AddMenuTooltip(tooltip, title, text)
    if GameTooltip_SetTitle and GameTooltip_AddNormalLine then
        GameTooltip_SetTitle(tooltip, title)
        GameTooltip_AddNormalLine(tooltip, text, true)
    else
        tooltip:SetText(title, 1, 1, 1)
        tooltip:AddLine(text, 1, 0.82, 0, true)
    end
end

local fallbackMenu
local MENU_NAME = "BagPlannerContextMenu"
local MENU_ROW_H = 18

local function FallbackMenuButton(menu, i)
    local b = menu.buttons[i]
    if b then return b end
    b = CreateFrame("Button", nil, menu)
    b:SetHeight(MENU_ROW_H)
    b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    b.Text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.Text:SetPoint("LEFT", 4, 0)
    b.Text:SetJustifyH("LEFT")
    b:SetScript("OnClick", function(self)
        menu:Hide()
        if self.item and self.item.func then self.item.func() end
    end)
    b:SetScript("OnEnter", function(self)
        if not (self.item and self.item.tooltip) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        AddMenuTooltip(GameTooltip, self.item.text, self.item.tooltip)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    menu.buttons[i] = b
    return b
end

local function ShowFallbackMenu(title, items)
    local menu = fallbackMenu
    if not menu then
        menu = CreateFrame("Frame", MENU_NAME, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
        menu:SetFrameStrata("FULLSCREEN_DIALOG")
        menu:SetClampedToScreen(true)
        menu:EnableMouse(true)
        if menu.SetBackdrop then
            menu:SetBackdrop({
                bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
                edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                tile = true, tileSize = 16, edgeSize = 16,
                insets = { left = 4, right = 4, top = 4, bottom = 4 },
            })
            menu:SetBackdropColor(0.05, 0.05, 0.05, 0.95)
        end
        menu.Title = menu:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        menu.Title:SetPoint("TOPLEFT", 10, -9)
        menu.Title:SetJustifyH("LEFT")
        menu.buttons = {}
        -- A click anywhere else closes it (only listened to while it shows).
        menu:SetScript("OnEvent", function(self)
            if not self:IsMouseOver() then self:Hide() end
        end)
        menu:SetScript("OnShow", function(self)
            if Compat.IsEventValid("GLOBAL_MOUSE_DOWN") then self:RegisterEvent("GLOBAL_MOUSE_DOWN") end
        end)
        menu:SetScript("OnHide", function(self) self:UnregisterAllEvents() end)
        tinsert(UISpecialFrames, MENU_NAME) -- Escape closes it
        fallbackMenu = menu
    end
    menu:Hide()
    menu.Title:SetText(title or "")
    local width = menu.Title:GetStringWidth() + 20
    local y = -(title and 26 or 8)
    for i, item in ipairs(items) do
        local b = FallbackMenuButton(menu, i)
        b.item = item
        if item.checked ~= nil then
            b.Text:SetText((item.checked and "|cffffd100>|r " or "   ") .. item.text)
        else
            b.Text:SetText(item.text)
        end
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", 8, y)
        b:SetPoint("TOPRIGHT", -8, y)
        b:Show()
        width = math.max(width, b.Text:GetStringWidth() + 28)
        y = y - MENU_ROW_H
    end
    for i = #items + 1, #menu.buttons do
        menu.buttons[i]:Hide()
        menu.buttons[i].item = nil
    end
    menu:SetSize(math.min(width, 420), -y + 8)
    local x, cy = GetCursorPosition()
    local scale = UIParent:GetEffectiveScale()
    menu:ClearAllPoints()
    menu:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / scale - 4, cy / scale + 4)
    menu:Show()
end

function Compat.ShowContextMenu(owner, title, items)
    if MenuUtil and MenuUtil.CreateContextMenu then
        MenuUtil.CreateContextMenu(owner, function(_, root)
            if title then root:CreateTitle(title) end
            for _, item in ipairs(items) do
                local button
                if item.checked ~= nil then
                    button = root:CreateRadio(item.text, function() return item.checked end, function()
                        item.func()
                        return MenuResponse and MenuResponse.Close
                    end)
                else
                    button = root:CreateButton(item.text, function() item.func() end)
                end
                if item.tooltip and button and button.SetTooltip then
                    button:SetTooltip(function(tooltip) AddMenuTooltip(tooltip, item.text, item.tooltip) end)
                end
            end
        end)
        return
    end
    ShowFallbackMenu(title, items)
end

---------------------------------------------------------------------------
-- Profession windows (Auto-plan: materials your professions use)
---------------------------------------------------------------------------
-- Retail lists every recipe of a profession (C_TradeSkillUI), known or not, whatever the window's
-- filters. The Classic API (WoW Forever, unless it has the modern one) lists only what the window
-- shows: collapsed headers and filters hide recipes, so what is read there is added to what was read
-- before ("incomplete"). Classic Enchanting has its own window (the Craft API).
--
-- Compat.PROFESSION_WINDOWS: { kind, show, close, update = { events } } per window type; events this
-- client lacks are skipped by the caller (Compat.IsEventValid).
-- Compat.ProfessionWindow(kind) -> nil (not open, not ready, or someone else's profession), or
--   name, read: read(add) calls add(itemID) for every required material of every recipe this
--   character knows, and returns true when that was the complete list.

Compat.PROFESSION_WINDOWS = {
    { kind = "trade", show = "TRADE_SKILL_SHOW", close = "TRADE_SKILL_CLOSE",
        update = { "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_UPDATE", "NEW_RECIPE_LEARNED" } },
    { kind = "craft", show = "CRAFT_SHOW", close = "CRAFT_CLOSE", update = { "CRAFT_UPDATE" } },
}

local function ItemIDFromLink(link)
    return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

local function ValidName(name)
    return type(name) == "string" and name ~= "" and name ~= "UNKNOWN"
end

local function ModernTradeWindow()
    local TS = C_TradeSkillUI
    if TS.IsTradeSkillReady and not TS.IsTradeSkillReady() then return nil end
    if (TS.IsTradeSkillLinked and TS.IsTradeSkillLinked()) or (TS.IsTradeSkillGuild and TS.IsTradeSkillGuild())
        or (TS.IsNPCCrafting and TS.IsNPCCrafting()) then
        return nil -- someone else's recipes
    end
    local info = TS.GetBaseProfessionInfo and TS.GetBaseProfessionInfo()
    local name = info and info.professionName
    if not ValidName(name) then return nil end
    return name, function(add)
        for _, recipeID in ipairs(TS.GetAllRecipeIDs() or {}) do
            local recipe = TS.GetRecipeInfo and TS.GetRecipeInfo(recipeID)
            if recipe and recipe.learned then
                local ok, schematic = pcall(TS.GetRecipeSchematic, recipeID, false)
                local slots = ok and type(schematic) == "table" and schematic.reagentSlotSchematics
                for _, slot in ipairs(type(slots) == "table" and slots or {}) do
                    if slot.required and type(slot.reagents) == "table" then
                        for _, reagent in ipairs(slot.reagents) do
                            if type(reagent.itemID) == "number" then add(reagent.itemID) end
                        end
                    end
                end
            end
        end
        return true
    end
end

local function ClassicTradeWindow()
    if IsTradeSkillLinked and IsTradeSkillLinked() then return nil end
    local name = GetTradeSkillLine()
    if not ValidName(name) then return nil end
    return name, function(add)
        for i = 1, GetNumTradeSkills() or 0 do
            local _, skillType = GetTradeSkillInfo(i)
            if skillType and skillType ~= "header" and skillType ~= "subheader" then
                for r = 1, GetTradeSkillNumReagents(i) or 0 do
                    local itemID = ItemIDFromLink(GetTradeSkillReagentItemLink(i, r))
                    if itemID then add(itemID) end
                end
            end
        end
        return false
    end
end

local function ClassicCraftWindow()
    local name = (GetCraftDisplaySkillLine and GetCraftDisplaySkillLine()) or (GetCraftName and GetCraftName())
    if not ValidName(name) then return nil end
    return name, function(add)
        for i = 1, GetNumCrafts() or 0 do
            local _, _, craftType = GetCraftInfo(i)
            if craftType and craftType ~= "header" then
                for r = 1, GetCraftNumReagents(i) or 0 do
                    local itemID = ItemIDFromLink(GetCraftReagentItemLink(i, r))
                    if itemID then add(itemID) end
                end
            end
        end
        return false
    end
end

function Compat.ProfessionWindow(kind)
    if kind == "trade" then
        local TS = C_TradeSkillUI
        if TS and TS.GetAllRecipeIDs and TS.GetRecipeSchematic then return ModernTradeWindow() end
        if GetTradeSkillLine and GetNumTradeSkills and GetTradeSkillInfo and GetTradeSkillNumReagents
            and GetTradeSkillReagentItemLink then
            return ClassicTradeWindow()
        end
    elseif kind == "craft" then
        if GetNumCrafts and GetCraftInfo and GetCraftNumReagents and GetCraftReagentItemLink then
            return ClassicCraftWindow()
        end
    end
    return nil
end
