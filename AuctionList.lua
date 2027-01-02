-- BagPlanner: Auctions tab of the list window
-- Everything marked for the auction house, in the order it will be listed (Auctioneer.lua works out the
-- prices and does the listing; ListWindow.lua draws the rows):
--   20x [Silk Cloth]        99s 80c      <- gold bar: next. The value is for the whole stack
--    1x [Sword of Doom]     set a price  <- nobody sells it, no earlier price: the button asks
--    1x [Old Shield]        vendor pays more   <- skipped (faded); right-click for more choices
-- The footer button follows where you are: at the auction house it looks up the prices, then lists one
-- auction per click or mouse wheel step (the game allows one per press); at a mailbox it mails the items
-- to your auction character. Scrolling only ever lists: it never confirms, asks or looks up.

local _, ns = ...
local window = ns.ListWindow
local Auctioneer = ns.Auctioneer
local AuctionMarks = ns.AuctionMarks

local FOOTER_H = 34
local POPUP = "BAGPLANNER_AUCTION_PRICE"
local CoinText = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or GetCoinTextureString

local button
local groups = {}    -- the listings of the last refresh
local step, target, left -- what the button does next (Auctioneer:NextStep)
local mailing = false -- the button mails

---------------------------------------------------------------------------
-- Your own price
---------------------------------------------------------------------------

local function SavePrice(dialog, data)
    data = data or dialog.data
    if data then Auctioneer:SetPrice(data.priceKey, MoneyInputFrame_GetCopper(dialog.MoneyInputFrame)) end
end

StaticPopupDialogs[POPUP] = {
    text = "Your price for one %s:\n\n|cffa0a0a0%s|r",
    button1 = ACCEPT or "Accept",
    button2 = CANCEL or "Cancel",
    hasMoneyInputFrame = 1,
    OnShow = function(dialog, data)
        data = data or dialog.data
        if data and data.price then MoneyInputFrame_SetCopper(dialog.MoneyInputFrame, data.price) end
    end,
    OnAccept = SavePrice,
    OnHide = function(dialog) MoneyInputFrame_ResetMoney(dialog.MoneyInputFrame) end,
    EditBoxOnEnterPressed = function(box)
        local dialog = box:GetParent():GetParent()
        SavePrice(dialog)
        dialog:Hide()
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

local function AskPrice(g)
    local vendor = ns.GetSellPrice(g.link)
    StaticPopup_Show(POPUP, g.link or g.name, vendor > 0 and ("A vendor pays " .. CoinText(vendor) .. ".")
        or "A vendor won't buy it.", { priceKey = g.priceKey, price = g.price })
end

---------------------------------------------------------------------------
-- The list
---------------------------------------------------------------------------

local SOURCES = {
    typed = "Your own price.",
    own = "The same as your cheapest listing: you never undercut yourself.",
    undercut = "The cheapest listing (%s) minus your undercut.",
    last = "Nobody is selling it now: this is Auctionator's last known price.",
    estimate = "Auctionator's last known price. The real one is looked up at the auction house.",
}

local function Collect(out)
    local elsewhere
    groups, elsewhere = Auctioneer:Groups()
    local total = 0
    step, target, left = Auctioneer:NextStep(groups)
    for _, g in ipairs(groups) do
        local priced = g.state == "list" or g.state == "away"
        if priced and g.price then total = total + g.price * g.count end
        for _, e in ipairs(g.items) do
            e.group = g
            e.dim = g.state == "skip" or g.state == "refused"
            if priced then
                e.value = g.price and g.price * e.count
            else
                e.note = g.state == "ask" and "set a price" or g.note
            end
            out[#out + 1] = e
        end
    end
    for _, e in ipairs(elsewhere) do out[#out + 1] = e end
    return total
end

local function IsNext(e)
    return (step == "list" or step == "ask") and e.group == target
end

local function TooltipLines(e, tooltip)
    local g = e.group
    if not g then return end
    tooltip:AddLine(" ")
    if g.state == "list" or g.state == "away" then
        if g.price then
            tooltip:AddDoubleLine(g.state == "list" and "Listed for, each" or "Worth about, each", CoinText(g.price),
                1, 0.82, 0, 1, 1, 1)
            tooltip:AddLine(SOURCES[g.source]:format(g.other and CoinText(g.other) or ""), 0.6, 0.6, 0.6, true)
        else
            tooltip:AddLine("No known price yet. It is looked up at the auction house.", 0.6, 0.6, 0.6, true)
        end
        if g.forced then tooltip:AddLine("You chose to list it anyway.", 0.6, 0.6, 0.6, true) end
        if #g.items > 1 then
            tooltip:AddLine(("Listed together with your other marked stacks: %d in one auction."):format(g.count),
                0.6, 0.6, 0.6, true)
        end
        if IsNext(e) then tooltip:AddLine("Next to be listed", 1, 0.82, 0) end
    else
        tooltip:AddLine((g.state == "skip" and "Skipped: " or "") .. (g.note or ""), 1, 0.6, 0.2)
        if g.why then tooltip:AddLine(g.why, 1, 1, 1, true) end
    end
end

local function OnRightClick(e, owner)
    local g, items = e.group, {}
    local function Add(text, func, tooltip) items[#items + 1] = { text = text, func = func, tooltip = tooltip } end
    if g and g.priceKey and Auctioneer:IsOpen() then
        if g.state == "skip" then
            Add("List it anyway", function() Auctioneer:ListAnyway(g.priceKey) end,
                ("For %s each, until you close the auction house."):format(CoinText(g.price)))
        end
        if g.state ~= "refused" then
            Add("Set my price...", function() AskPrice(g) end, "Type what one should cost. It is not undercut or skipped.")
        end
        if Auctioneer:HasOwnPrice(g.priceKey) then
            Add("Forget my price", function() Auctioneer:SetPrice(g.priceKey, nil) end, "Work the price out again.")
        end
        if g.state ~= "refused" and g.state ~= "search" then
            Add("Look up the price again", function() Auctioneer:LookUpAgain(g) end)
        end
    end
    if e.inBags then
        Add("Mark it for the vendor", function()
            if ns.GetGUID(e.bag, e.slot) ~= e.guid then return end
            local ok, reason = ns.SellMarks:Mark(e.bag, e.slot)
            if not ok then ns.Print(reason) end
        end, "It moves to the Vendoring tab and is sold at your next vendor.")
    end
    Add("Unmark", function() AuctionMarks:UnmarkByUser(e.guid) end, "Take it off this list.")
    ns.Compat.ShowContextMenu(owner, e.link or e.name, items)
end

local function DecorateRow(row, e)
    if IsNext(e) then row:SetMarker(true) end
    local g = e.group
    if g and (g.state == "ask" or g.state == "failed") then row.Money:SetTextColor(1, 0.6, 0.2) end
end

---------------------------------------------------------------------------
-- The button
---------------------------------------------------------------------------

local function SyncButton(entries)
    if not button then return end
    local text, enabled = nil, false
    mailing = false
    if Auctioneer:IsOpen() then
        if step == "list" then
            text, enabled = ("List next (%d left): %dx %s, %s each"):format(left, target.count, target.name,
                CoinText(target.price)), true
        elseif step == "confirm" then
            text, enabled = ("Really list it for %s each?"):format(CoinText(target.price)), true
        elseif step == "search" then
            text, enabled = ("Look up prices (%d)"):format(target), true
        elseif step == "ask" then
            text, enabled = ("Set a price: %s"):format(target.name), true
        elseif step == "busy" then
            text = target
        elseif #groups > 0 then
            text = "Nothing left to list"
        else
            text = #entries > 0 and "No marked items in your bags" or "Nothing to list"
        end
    elseif ns.Mailer:OtherRecipient("auction") and #groups > 0 then
        text, enabled = ns.Mailer:ButtonState("auction")
        mailing = enabled
    else
        text = "Open the auction house to list"
    end
    button:SetText(text)
    button:SetEnabled(enabled)
end

local function OnClick()
    if mailing then
        ns.Mailer:Start("auction")
    elseif step == "search" then
        Auctioneer:LookUp()
    elseif step == "ask" then
        AskPrice(target)
    else
        Auctioneer:ListNext(target, false)
    end
end

-- The mouse wheel lists too, and nothing else (Auctioneer.lua never confirms with it).
local function OnMouseWheel()
    if step == "list" and not mailing then Auctioneer:ListNext(target, true) end
end

local function ButtonOnEnter(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    local to = ns.Mailer:OtherRecipient("auction")
    if Auctioneer:IsOpen() then
        GameTooltip:AddLine("List on the auction house", 1, 1, 1)
        if step == "confirm" then
            GameTooltip:AddLine("The game warns that this price is unusual. Click to list it anyway, or right-click "
                .. "the button to leave it.", 1, 0.6, 0.2, true)
        else
            GameTooltip:AddLine("Click once to look up every price. After that, each click lists the item with the gold "
                .. "bar: keep clicking, or scroll the mouse wheel over this button. The game allows one auction per "
                .. "click.", 0.6, 0.6, 0.6, true)
        end
        GameTooltip:AddLine("Items that would earn too little are skipped. Right-click one for more choices.",
            0.6, 0.6, 0.6, true)
    else
        GameTooltip:AddLine("Items for the auction house", 1, 1, 1)
        GameTooltip:AddLine("Open the auction house to list them from this character.", 0.6, 0.6, 0.6, true)
        GameTooltip:AddLine(to and ("Or open a mailbox and the Send Mail tab, to mail them to %s."):format(to)
            or "Does another character sell for you? Set your auction character on the Auction house page of the "
            .. "settings, or with /bplan ahto Name, and mail everything there in one click.", 0.6, 0.6, 0.6, true)
    end
    GameTooltip:Show()
end

local function CreateButton(frame)
    button = CreateFrame("Button", "BagPlannerListAuctionButton", frame, "UIPanelButtonTemplate")
    button:SetHeight(24)
    button:SetPoint("BOTTOMLEFT", 12, 8)
    button:SetPoint("BOTTOMRIGHT", -26, 8) -- clear of the resize grip
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:SetScript("OnClick", function(_, mouseButton)
        if mouseButton == "RightButton" then Auctioneer:CancelConfirm() else OnClick() end
    end)
    button:EnableMouseWheel(true)
    button:SetScript("OnMouseWheel", OnMouseWheel)
    button:SetScript("OnEnter", ButtonOnEnter)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    if button.SetMotionScriptsWhileDisabled then button:SetMotionScriptsWhileDisabled(true) end
    button:SetText("List")
    -- A long item name is cut short instead of running out of the button.
    local text = button:GetFontString()
    text:ClearAllPoints()
    text:SetPoint("LEFT", 8, 0)
    text:SetPoint("RIGHT", -8, 0)
    text:SetWordWrap(false)
    button:SetEnabled(false)
end

window:AddTab({
    key = "auction",
    label = "Auctions",
    icon = ns.AUCTION_ICON,
    set = AuctionMarks, -- the count on the tab
    collect = Collect,
    isAvailable = ns.Compat.HasAuctionHouse,
    unavailableText = "This game has no auction house BagPlanner can use.",
    totalLabel = "Asking price",
    emptyText = "Nothing is marked for the auction house.\nHover an item in your bags and press your auction house key.",
    notInBagsText = "Not in your bags: carry it to the auction house to list it.",
    removeText = "Right-click: more choices",
    footerHeight = FOOTER_H,
    onCreate = CreateButton,
    onSelect = function() if button then button:Show() end end,
    onDeselect = function() if button then button:Hide() end end,
    onEntries = function(_, entries) SyncButton(entries) end,
    decorateRow = DecorateRow,
    tooltipLines = TooltipLines,
    onRightClick = OnRightClick,
})

-- For the minimap tooltip: number of marks, number in bags.
function ns.GetAuctionSummary()
    local n = 0
    for _ in pairs(AuctionMarks:IndexInBags()) do n = n + 1 end
    return AuctionMarks:Count(), n
end

-- Toggles the window on the Auctions tab.
function ns.ToggleAuctionList() window:Toggle("auction") end
