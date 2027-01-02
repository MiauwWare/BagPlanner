-- BagPlanner: Visuals
-- Tooltip lines, coin / disenchant / bank / auction overlay on default Blizzard bag slots, Baganator corner widgets.
-- Performance: when nothing is marked, no GUID lookups happen at all.

local _, ns = ...
local VP = ns.VP
local SellMarks, DisenchantMarks, BankMarks = ns.SellMarks, ns.DisenchantMarks, ns.BankMarks
local AuctionMarks = ns.AuctionMarks

local COIN_ICON = "Interface\\Buttons\\UI-GroupLoot-Coin-Up"
local DE_ICON = 136244 -- the Disenchant spell's icon (Spell_Holy_RemoveCurse); a file ID every client has
local DE_TEXCOORD = 0.08 -- trims the icon's own border so it reads at 16px
local DE_COLOR = "|cffc080ff"
local BANK_ICON = "Interface\\Minimap\\Tracking\\Banker" -- the banker purse (minimap tracking); both clients
ns.BANK_ICON = BANK_ICON
local BANK_COLOR = "|cff66bbff"
local AH_ICON = "Interface\\Minimap\\Tracking\\Auctioneer" -- the auctioneer (minimap tracking); both clients
ns.AUCTION_ICON = AH_ICON
local AH_COLOR = "|cffffd24d"
local MARKED_LINE = "|T" .. COIN_ICON .. ":0|t |cffff7f3fMarked for sale (BagPlanner)|r"
local DE_MARKED_LINE = "|T" .. DE_ICON .. ":0|t " .. DE_COLOR .. "Marked for disenchanting (BagPlanner)|r"
local BANK_MARKED_LINE = "|T" .. BANK_ICON .. ":0|t " .. BANK_COLOR .. "Marked for the bank (BagPlanner)|r"
local AH_MARKED_LINE = "|T" .. AH_ICON .. ":0|t " .. AH_COLOR .. "Marked for the auction house (BagPlanner)|r"
local HINT_GRAY = 0.6
local ADVICE_TTL = 2 -- seconds an advice stays cached while the same item is hovered

local GetContainerItemInfo = C_Container.GetContainerItemInfo
local CoinText = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or GetCoinTextureString

---------------------------------------------------------------------------
-- Tooltip (called from Hover.lua: bag items in GameTooltip, and every other item tooltip)
---------------------------------------------------------------------------

local function KeyText(key)
    return GetBindingText and GetBindingText(key) or key
end

-- The bag tooltip refreshes several times a second while hovered: keep the last answer for a moment.
local cacheGUID, cacheAt, adviceBest, adviceDE, adviceVendor, breakdown, breakdownTotal

local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GetItemQualityByID = C_Item and C_Item.GetItemQualityByID
local GetItemIconByID = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
local RequestLoadItemDataByID = C_Item and C_Item.RequestLoadItemDataByID
local EXPECTED_COLOR = { 0.25, 1, 0.25 }

-- key: the item's GUID (bag items) or its link (any other item).
local function RefreshCache(key, link, count, quality)
    local now = GetTime()
    if key == cacheGUID and now - cacheAt <= ADVICE_TTL then return end
    cacheGUID, cacheAt = key, now
    adviceBest, adviceDE, adviceVendor = ns.GetAdvice(link, count, quality)
    breakdown = ns.GetDisenchantBreakdown(link, quality)
    breakdownTotal = breakdown and ns.GetDisenchantValue(link)
end

-- 75 -> "75%", 7.3333 -> "7.3%", 99.5 -> "99.5%"
local function Percent(chance)
    return (("%.1f"):format(chance):gsub("%.0$", "")) .. "%"
end

-- A material's name in its quality color, with its icon. Names of items the client has not seen
-- yet arrive a moment later (the tooltip refreshes by itself).
local function MaterialText(itemID)
    local name, _, quality = GetItemInfo(itemID)
    if not name then
        if RequestLoadItemDataByID then RequestLoadItemDataByID(itemID) end
        local names = Auctionator and Auctionator.Constants and Auctionator.Constants.DisenchantingItemName
        name = type(names) == "table" and names[itemID] or ("item:" .. itemID)
        quality = GetItemQualityByID and GetItemQualityByID(itemID)
    end
    local color = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    local icon = GetItemIconByID and GetItemIconByID(itemID)
    return (icon and ("|T" .. icon .. ":0|t ") or "") .. (color and color.hex or "|cffffffff") .. name .. "|r"
end

-- The materials, one line each:  [icon] Dream Dust        2-5x  75%   35s 20c
-- (quantity range, chance it drops at all, its share of the expected value), then the expected value.
local function AddBreakdown(tooltip)
    tooltip:AddLine(" ")
    tooltip:AddLine("Disenchants into", 0.6, 0.6, 0.6)
    for _, d in ipairs(breakdown) do
        local amount = d.min == d.max and (d.min .. "x") or (d.min .. "-" .. d.max .. "x")
        local value = d.value and CoinText(d.value) or "|cff808080?|r"
        tooltip:AddDoubleLine(MaterialText(d.itemID),
            ("|cffd0d0d0%s|r  |cffffffff%s|r   %s"):format(amount, Percent(d.chance), value),
            1, 1, 1, 1, 1, 1)
    end
    tooltip:AddDoubleLine("Expected disenchant value", breakdownTotal and CoinText(breakdownTotal) or "|cff808080unknown|r",
        EXPECTED_COLOR[1], EXPECTED_COLOR[2], EXPECTED_COLOR[3], 1, 1, 1)
end

local function AddAdvice(tooltip, compact)
    local vendorText = adviceVendor > 0 and CoinText(adviceVendor) or "no vendor value"
    if adviceBest == "disenchant" then
        tooltip:AddDoubleLine("Best: " .. DE_COLOR .. "Disenchant|r", compact
            and ("|cff999999vendor " .. vendorText .. "|r")
            or ("~" .. CoinText(adviceDE) .. "  |cff999999(vendor " .. vendorText .. ")|r"), 1, 1, 1, 1, 1, 1)
    else
        tooltip:AddDoubleLine("Best: |cffffd200Vendor|r", compact and vendorText
            or (vendorText .. "  |cff999999(disenchant ~" .. CoinText(adviceDE) .. ")|r"), 1, 1, 1, 1, 1, 1)
    end
end

-- Disenchant breakdown + vendor-or-disenchant advice. Returns whether a line was added.
-- The caller has checked: disenchant planning on, showAdvice or showBreakdown, item disenchantable.
local function AddDisenchantInfo(tooltip, db, key, link, count, quality)
    RefreshCache(key, link, count, quality)
    local showBreakdown = db.showBreakdown and breakdown ~= nil
    if showBreakdown then AddBreakdown(tooltip) end
    if db.showAdvice and adviceBest then AddAdvice(tooltip, showBreakdown) end
    return showBreakdown or (db.showAdvice and adviceBest ~= nil)
end

-- Whether item tooltips get disenchant info at all: disenchant planning on and the breakdown or the
-- advice shown. Cheap; Hover.lua asks before any other work on an item that is not in the bags.
function ns.ShowsDisenchantInfo()
    local db = ns.db
    return db ~= nil and (db.showAdvice or db.showBreakdown) and ns.IsDisenchantEnabled()
end

-- Any item that is not in the bags (trade window, profession window, loot, mail, merchant, quest
-- rewards, equipped items, chat links...): only the disenchant info, there is nothing to mark.
-- guid: the item's own GUID when the tooltip has one (equipped items), for its bound state.
-- The caller has checked ns.ShowsDisenchantInfo().
function ns.DecorateItemTooltip(tooltip, link, guid)
    if not link then return end
    local quality = select(3, GetItemInfo(link)) -- not cached yet: the tooltip refreshes when it arrives
    if not (quality and ns.IsDisenchantableLink(link, quality)) then return end
    -- "Tradable items only": no advice on what this character could not mail to its disenchanter.
    if ns.IsTradableOnly() and not ns.IsItemMailable(link, guid) then return end
    if AddDisenchantInfo(tooltip, ns.db, link, link, 1, quality) then tooltip:Show() end
end

local function AddMarkedLine(tooltip, line, key, hasKey, auto, by)
    tooltip:AddLine(line)
    if by then tooltip:AddLine("Marked by " .. by, HINT_GRAY, HINT_GRAY, HINT_GRAY) end
    if auto then
        -- Planner.lua's mark: unmarking it keeps the item out of the plan (char.planSkip).
        tooltip:AddLine("Planned by Auto-plan" .. (hasKey and (": press " .. KeyText(key) .. " to unmark and keep it") or ""),
            HINT_GRAY, HINT_GRAY, HINT_GRAY)
    elseif hasKey then
        tooltip:AddLine("Press " .. KeyText(key) .. " to unmark", HINT_GRAY, HINT_GRAY, HINT_GRAY)
    end
end

local function IsAuto(set, guid)
    local mark = set.marks and set.marks[guid]
    return mark ~= nil and mark.auto == true
end

-- The addon that set the mark through the API (API.lua), or nil.
local function MarkedBy(set, guid)
    local mark = set.marks and set.marks[guid]
    return mark and mark.by or nil
end

-- The hint line, from the keys that apply to the hovered item (reused tables: no garbage per refresh).
-- One key: "BagPlanner: press V to mark for sale". More: "BagPlanner: V to sell, X to disenchant, N to bank".
local hintKeys, hintVerbs, hintGoals, hintParts = {}, {}, {}, {}
local function AddHint(tooltip, n)
    local text
    if n == 1 then
        text = ("BagPlanner: press %s to mark for %s"):format(hintKeys[1], hintGoals[1])
    else
        for i = 1, n do hintParts[i] = hintKeys[i] .. " to " .. hintVerbs[i] end
        text = "BagPlanner: " .. table.concat(hintParts, ", ", 1, n)
    end
    tooltip:AddLine(text, HINT_GRAY, HINT_GRAY, HINT_GRAY)
end

function ns.DecorateTooltip(tooltip, guid, bag, slot)
    local db = ns.db
    if not db then return end
    local deOn = ns.IsDisenchantEnabled()
    local key, deKey, bankKey, ahKey = db.keybind, db.deKeybind, db.bankKeybind, db.ahKeybind
    local hasKey = key and key ~= ""
    local hasDEKey = deOn and deKey and deKey ~= "" and deKey ~= key
    local hasBankKey = bankKey and bankKey ~= "" and bankKey ~= key and bankKey ~= deKey
    local hasAHKey = ahKey and ahKey ~= "" and ahKey ~= key and ahKey ~= deKey and ahKey ~= bankKey
        and ns.Compat.HasAuctionHouse()
    -- Container info only when something below needs it (disenchant planning on).
    local info = deOn and bag and GetContainerItemInfo(bag, slot) or nil
    -- Disenchant planning applies to this item: disenchantable, and with "tradable items only", mailable.
    local deItem = info ~= nil and ns.IsDisenchantableLink(info.hyperlink, info.quality)
        and (not ns.IsTradableOnly() or ns.IsBagItemMailable(bag, slot, info.hyperlink))
    local added = false

    if VP:IsMarked(guid) then
        AddMarkedLine(tooltip, MARKED_LINE, key, hasKey, IsAuto(SellMarks, guid), MarkedBy(SellMarks, guid))
        added = true
    elseif BankMarks:IsMarked(guid) then
        AddMarkedLine(tooltip, BANK_MARKED_LINE, bankKey, hasBankKey, nil, MarkedBy(BankMarks, guid))
        added = true
    elseif AuctionMarks:IsMarked(guid) then
        -- With an auction character, this one mails it there (Mailer.lua): say to whom.
        local to = ns.Mailer:OtherRecipient("auction")
        AddMarkedLine(tooltip, to and (AH_MARKED_LINE:gsub(" %(BagPlanner%)", function()
            return ": mail to " .. to .. " (BagPlanner)"
        end)) or AH_MARKED_LINE, ahKey, hasAHKey, IsAuto(AuctionMarks, guid), MarkedBy(AuctionMarks, guid))
        added = true
    elseif deOn and DisenchantMarks:IsMarked(guid) then
        -- A character that can't disenchant mails it to its disenchanter (Mailer.lua): say to whom.
        local to = not ns.KnowsDisenchant() and ns.GetDisenchanter()
        AddMarkedLine(tooltip, to and (DE_MARKED_LINE:gsub(" %(BagPlanner%)", ": mail to " .. to .. " (BagPlanner)"))
            or DE_MARKED_LINE, deKey, hasDEKey, IsAuto(DisenchantMarks, guid), MarkedBy(DisenchantMarks, guid))
        added = true
    elseif db.showHint then
        local n = 0
        if hasKey then
            n = n + 1
            hintKeys[n], hintVerbs[n], hintGoals[n] = KeyText(key), "sell", "sale"
        end
        if hasDEKey and deItem then
            n = n + 1
            hintKeys[n], hintVerbs[n], hintGoals[n] = KeyText(deKey), "disenchant", "disenchanting"
        end
        if hasBankKey and ns.IsCarriedBag(bag) then -- an item in the bank is there already
            n = n + 1
            hintKeys[n], hintVerbs[n], hintGoals[n] = KeyText(bankKey), "bank", "the bank"
        end
        if hasAHKey and ns.IsCarriedBag(bag) then
            local link = info and info.hyperlink or C_Container.GetContainerItemLink(bag, slot)
            if link and ns.IsBagItemAuctionable(bag, slot, link) then
                n = n + 1
                hintKeys[n], hintVerbs[n], hintGoals[n] = KeyText(ahKey), "auction", "the auction house"
            end
        end
        if n > 0 then
            AddHint(tooltip, n)
            added = true
        end
    end

    if deItem and (db.showAdvice or db.showBreakdown) then
        if AddDisenchantInfo(tooltip, db, guid, info.hyperlink, info.stackCount, info.quality) then added = true end
    elseif info and db.showAdvice and ns.IsTradableOnly() then
        -- "Tradable items only" and this one is soulbound (else it would be a deItem): this character
        -- can't disenchant it or mail it to the enchanter, so a vendor is its place (ns.GetBagAdvice).
        local best, _, vendor = ns.GetBagAdvice(bag, slot, info.hyperlink, info.stackCount, info.quality)
        if best == "vendor" then
            tooltip:AddDoubleLine("Best: |cffffd200Vendor|r", CoinText(vendor) .. "  |cff999999(soulbound)|r",
                1, 1, 1, 1, 1, 1)
            added = true
        end
    end
    if added then tooltip:Show() end
end

---------------------------------------------------------------------------
-- Default Blizzard bags
---------------------------------------------------------------------------

local shown = {} -- [button] = true while its overlay is visible

local function SetIcon(tex, kind)
    if kind == "disenchant" then
        tex:SetTexture(DE_ICON)
        tex:SetTexCoord(DE_TEXCOORD, 1 - DE_TEXCOORD, DE_TEXCOORD, 1 - DE_TEXCOORD)
        tex:SetSize(15, 15)
    elseif kind == "bank" or kind == "auction" then
        tex:SetTexture(kind == "bank" and BANK_ICON or AH_ICON)
        tex:SetTexCoord(0, 1, 0, 1)
        tex:SetSize(16, 16)
    else
        tex:SetTexture(COIN_ICON)
        tex:SetTexCoord(0, 1, 0, 1)
        tex:SetSize(16, 16)
    end
end

local function UpdateButton(button, bag, slot, deOn)
    local kind = bag and bag >= 0 and ns.GetSlotMark(bag, slot, deOn)
    if kind then
        local tex = button.BagPlannerMark
        if not tex then
            tex = button:CreateTexture(nil, "OVERLAY", nil, 7)
            tex:SetPoint("TOPLEFT", button, "TOPLEFT", 1, -1)
            button.BagPlannerMark = tex
        end
        if button.BagPlannerKind ~= kind then
            SetIcon(tex, kind)
            button.BagPlannerKind = kind
        end
        tex:Show()
        shown[button] = true
    elseif shown[button] then
        button.BagPlannerMark:Hide()
        shown[button] = nil
    end
end

local function HideAll()
    for button in pairs(shown) do
        button.BagPlannerMark:Hide()
        shown[button] = nil
    end
end

-- Whether any overlay can show at all; second value: include disenchant marks.
local function OverlayState()
    if not (ns.db and ns.db.showOverlay) then return false, false end
    local deOn = DisenchantMarks.count > 0 and ns.IsDisenchantEnabled()
    return SellMarks.count > 0 or BankMarks.count > 0 or AuctionMarks.count > 0 or deOn, deOn
end

local function UpdateContainerFrame(frame)
    if not (frame and frame:IsShown()) then return end
    local any, deOn = OverlayState()
    if not any then
        if next(shown) then HideAll() end
        return
    end
    if frame.EnumerateValidItems then
        for _, button in frame:EnumerateValidItems() do
            local bag = button.GetBagID and button:GetBagID() or button:GetParent():GetID()
            UpdateButton(button, bag, button:GetID(), deOn)
        end
        return
    end
    local name = frame:GetName()
    if not name then return end
    for i = 1, (frame.size or 36) do
        local button = _G[name .. "Item" .. i]
        if button then UpdateButton(button, button:GetParent():GetID(), button:GetID(), deOn) end
    end
end

local function UpdateAllContainerFrames()
    if not OverlayState() then
        if next(shown) then HideAll() end
        return
    end
    ns.Compat.ForEachBagFrame(UpdateContainerFrame)
end

-- Blizzard already re-renders open bags on every bag change; piggy-back on that
-- instead of listening to BAG_UPDATE ourselves. Which frames exist differs per client
-- (separate bag windows, retail's combined bags): Compat.ForEachBagFrame.
local function HookContainerFrames()
    ns.Compat.ForEachBagFrame(function(frame)
        frame:HookScript("OnShow", UpdateContainerFrame)
        if type(frame.UpdateItems) == "function" then
            hooksecurefunc(frame, "UpdateItems", UpdateContainerFrame)
        end
    end)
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
    baganator.RegisterCornerWidget("BagPlanner: marked for sale", "vendorplanner_marked",
        function(_, details)
            if not (details and VP:HasMarks()) then return false end
            return VP:IsMarked(details.guid)
        end,
        function(itemButton)
            local tex = itemButton:CreateTexture(nil, "OVERLAY")
            SetIcon(tex, "sell")
            return tex
        end,
        { corner = "top_right", priority = 1 })
    -- Same corner for all of them: an item is never in more than one mark set.
    baganator.RegisterCornerWidget("BagPlanner: marked for disenchanting", "vendorplanner_disenchant",
        function(_, details)
            if not (details and DisenchantMarks.count > 0) then return false end
            return DisenchantMarks:IsMarked(details.guid) and ns.IsDisenchantEnabled()
        end,
        function(itemButton)
            local tex = itemButton:CreateTexture(nil, "OVERLAY")
            SetIcon(tex, "disenchant")
            return tex
        end,
        { corner = "top_right", priority = 1 })
    baganator.RegisterCornerWidget("BagPlanner: marked for the bank", "bagplanner_bank",
        function(_, details)
            if not (details and BankMarks.count > 0) then return false end
            return BankMarks:IsMarked(details.guid)
        end,
        function(itemButton)
            local tex = itemButton:CreateTexture(nil, "OVERLAY")
            SetIcon(tex, "bank")
            return tex
        end,
        { corner = "top_right", priority = 1 })
    baganator.RegisterCornerWidget("BagPlanner: marked for the auction house", "bagplanner_auction",
        function(_, details)
            if not (details and AuctionMarks.count > 0) then return false end
            return AuctionMarks:IsMarked(details.guid)
        end,
        function(itemButton)
            local tex = itemButton:CreateTexture(nil, "OVERLAY")
            SetIcon(tex, "auction")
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
