-- BagPlanner: Disenchanting tab of the list window
-- Everything marked for disenchanting, valued at its estimated disenchant value (Auctionator),
-- drawn by ListWindow.lua. The footer button disenchants the marked items in your bags, one per click.
--
-- The button is a SecureActionButton of our own (type "spell" = Disenchant, target-bag / target-slot):
-- casting needs the player's own click. Rules for it:
--   * Attributes are only set out of combat. A window holding a protected child may only be shown /
--     hidden out of combat too, so the button is disarmed and the window closed on PLAYER_REGEN_DISABLED
--     (the last moment that is allowed; ListWindow.lua reopens it after combat).
--   * SAFETY: the button only ever targets a bag slot holding a disenchant-marked item, and PreClick
--     checks that again right before the cast (same GUID in that slot, still marked, not locked, not
--     casting). On any doubt it clears the attributes, so the click does nothing. Never relax this:
--     a wrong target destroys an item the player did not mark.
--   * A spell cursor left over (the spell went up but the item was refused) can't be cancelled from
--     addon code: SpellStopTargeting is protected. While one is up, the button turns into the secure
--     "stop" action ("Cancel spell cursor"), so the player's click cancels it. A cast is never sent
--     while a spell cursor is up.
--   * A mark is removed only when the item we cast on has left the bags (one-shot, like a sale).
--     An item that fails for good ("cannot be disenchanted", skill too low) is skipped until the
--     tab is left or the window closes, with a chat note; it stays marked.
-- Event listeners (watcher) exist only while a cast is pending or, after a click, while the tab is shown.

local _, ns = ...
local VP = ns.VP
local DisenchantMarks = ns.DisenchantMarks

local PENDING_TIMEOUT = 10 -- seconds: a cast we started that never reported back is given up on
local ERROR_WINDOW = 3     -- seconds after a click in which a red error message is blamed on it
local FOOTER_H = 34        -- room for the button below the total
local ATTRIBUTES = { "type", "spell", "target-bag", "target-slot" }

local GetContainerItemInfo = C_Container.GetContainerItemInfo
local InCombatLockdown = InCombatLockdown

-- Red error messages that mean "this item will not work" rather than "try again": skip the item.
local PERMANENT_ERRORS = {}
for _, name in ipairs({ "ERR_CANT_BE_DISENCHANTED", "ERR_CANT_BE_DISENCHANTED_SKILL",
    "SPELL_FAILED_CANT_BE_DISENCHANTED", "SPELL_FAILED_CANT_BE_DISENCHANTED_SKILL",
    "SPELL_FAILED_LOW_CASTLEVEL", "ERR_INVALID_ITEM_TARGET" }) do
    local text = _G[name]
    if type(text) == "string" and text ~= "" then PERMANENT_ERRORS[text] = true end
end

local window = ns.ListWindow -- the list window (ListWindow.lua); this file adds its Disenchanting tab
local button            -- the secure Disenchant button, built with the frame
local armed             -- { guid, bag, slot, link }: what the button targets right now
local stopArmed = false -- the button is the secure "stop" action (cancels a spell cursor)
local pending           -- { guid, bag, slot, link }: our cast in progress
local lastClick         -- { guid, link, at }: for blaming an error message on the right item
local skipped = {}      -- [guid] = error text: failed for good, skipped until the window closes
local nextGUID          -- the item the button disenchants next (row marker, tooltips)
local token = 0         -- bumped when pending changes: invalidates its timeout
local watcher, watching -- event frame for the cast; registered only while needed
local clickKind         -- set by PreClick for PostClick: "cast", "stop", "mail" or nil (nothing happened)
local mailArmed = false -- mail mode (no Disenchant): a click mails the marked items (Mailer.lua), casts nothing

local SyncWatcher, CheckPending, ClearPending -- defined below

local function IsCasting()
    return (UnitCastingInfo and UnitCastingInfo("player")) or (UnitChannelInfo and UnitChannelInfo("player"))
end

local function IsTargeting()
    return SpellIsTargeting and SpellIsTargeting() and true or false
end

-- Is the item with this GUID still in the carried bags? (bag/slot = where it was: fast path)
local function InBags(guid, bag, slot)
    if bag and ns.GetGUID(bag, slot) == guid then return true end
    return VP:FindInBags(guid) ~= nil
end

---------------------------------------------------------------------------
-- Secure button: arming (out of combat only)
---------------------------------------------------------------------------

local function Disarm()
    armed, stopArmed, mailArmed = nil, false, false
    if not button or InCombatLockdown() then return end
    for i = 1, #ATTRIBUTES do button:SetAttribute(ATTRIBUTES[i], nil) end
end

-- Only the click edge the secure handler acts on (ActionButtonUseKeyDown), so one click can never
-- act twice; left button only.
local function SyncClickEdge()
    local keyDown = GetCVarBool and GetCVarBool("ActionButtonUseKeyDown")
    button:RegisterForClicks(keyDown and "LeftButtonDown" or "LeftButtonUp")
end

local function ArmStop()
    Disarm()
    SyncClickEdge()
    button:SetAttribute("type", "stop") -- secure: cancels the spell cursor (SpellStopTargeting)
    stopArmed = true
end

local function Arm(e, spell)
    Disarm()
    SyncClickEdge()
    button:SetAttribute("spell", spell)
    button:SetAttribute("target-bag", e.bag)
    button:SetAttribute("target-slot", e.slot)
    button:SetAttribute("type", "spell")
    armed = { guid = e.guid, bag = e.bag, slot = e.slot, link = e.link }
end

-- Picks the next item (first in list order that is in the bags, not skipped, not in progress) and
-- points the button at it. Called on every list refresh.
local function SyncButton(entries)
    nextGUID = nil
    local nextEntry, left, inBags = nil, 0, 0
    for i = 1, #entries do
        local e = entries[i]
        if e.inBags then
            inBags = inBags + 1
            if not skipped[e.guid] and not (pending and pending.guid == e.guid) then
                left = left + 1
                nextEntry = nextEntry or e
            end
        end
    end
    if not button or InCombatLockdown() then return end

    -- A spell cursor is up (ours that the item refused, or any other): offer to cancel it, never cast.
    if IsTargeting() then
        ArmStop()
        button:SetText("Cancel spell cursor")
        button:SetEnabled(true)
        return
    end

    -- A character that can't disenchant mails its marked items to its disenchanter instead (Mailer.lua).
    -- The button then has no secure action at all: the click only runs PostClick.
    if not ns.KnowsDisenchant() then
        Disarm()
        local text, enabled = ns.Mailer:ButtonState("disenchant")
        mailArmed = enabled
        button:SetText(text)
        button:SetEnabled(enabled)
        return
    end

    local spell = ns.GetDisenchantSpellName()
    local text
    if not spell then
        text, nextEntry = "Disenchant (not learned)", nil
    elseif pending then
        text, nextEntry = "Disenchanting...", nil
    elseif nextEntry then
        text = left > 1 and ("Disenchant next (%d left)"):format(left) or "Disenchant the last one"
    elseif inBags > 0 then
        text = "Nothing left to disenchant"
    elseif #entries > 0 then
        text = "No marked items in your bags"
    else
        text = "Nothing to disenchant"
    end

    if nextEntry then Arm(nextEntry, spell) else Disarm() end
    nextGUID = nextEntry and nextEntry.guid or nil
    button:SetText(text)
    button:SetEnabled(nextEntry ~= nil)
end

---------------------------------------------------------------------------
-- A cast in progress
---------------------------------------------------------------------------

local function StartPending(a)
    pending = { guid = a.guid, bag = a.bag, slot = a.slot, link = a.link }
    lastClick = { guid = a.guid, link = a.link, at = GetTime() }
    token = token + 1
    SyncWatcher()
    local t = token
    C_Timer.After(PENDING_TIMEOUT, function() if t == token then CheckPending(true) end end)
end

function ClearPending()
    pending = nil
    token = token + 1
    SyncWatcher()
    window:QueueRefresh()
end

function CheckPending(timedOut)
    local p = pending
    if not p then return end
    if not InBags(p.guid, p.bag, p.slot) then
        -- Gone right after our cast: disenchanted. One-shot, like a sale: drop the mark.
        ClearPending()
        DisenchantMarks:Unmark(p.guid)
    elseif timedOut then
        if IsCasting() then
            local t = token -- still casting (lag): look again shortly
            C_Timer.After(2, function() if t == token then CheckPending(true) end end)
        else
            ClearPending() -- nothing came of it; the item stays marked and is offered again
        end
    end
end

local function OnError(message)
    local c = lastClick
    if not c or type(message) ~= "string" then return end
    if issecretvalue and issecretvalue(message) then return end
    if GetTime() - c.at > ERROR_WINDOW or not PERMANENT_ERRORS[message] or skipped[c.guid] then return end
    skipped[c.guid] = message
    ns.Print(("Could not disenchant %s (%s). It stays marked, and is skipped until you reopen the Disenchanting tab.")
        :format(c.link or "an item", message))
    if pending and pending.guid == c.guid then ClearPending() else window:QueueRefresh() end
end

local function OnWatchEvent(_, event, ...)
    if event == "BAG_UPDATE_DELAYED" then
        CheckPending(false)
    elseif event == "UI_ERROR_MESSAGE" then
        local a, b = ...
        OnError(type(b) == "string" and b or a) -- (messageType, message); older clients: (message)
    elseif event == "CURRENT_SPELL_CAST_CHANGED" then
        -- A spell cursor came or went: switch the button between "Cancel spell cursor" and casting.
        if IsTargeting() ~= stopArmed then window:QueueRefresh() end
    else
        local _, _, spellID = ...
        if spellID ~= ns.DISENCHANT_SPELL or not pending then return end
        if event == "UNIT_SPELLCAST_SUCCEEDED" then
            CheckPending(false) -- the item usually leaves the bags a moment later (BAG_UPDATE_DELAYED)
        elseif InBags(pending.guid, pending.bag, pending.slot) then
            ClearPending() -- failed / interrupted: it stays marked and is offered again
        end
    end
end

function SyncWatcher()
    local want = pending ~= nil or (lastClick ~= nil and window:IsShown("disenchant"))
    if want == watching then return end
    watching = want
    if not watcher then
        watcher = CreateFrame("Frame")
        watcher:SetScript("OnEvent", OnWatchEvent)
    end
    if want then
        watcher:RegisterEvent("BAG_UPDATE_DELAYED")
        watcher:RegisterEvent("UI_ERROR_MESSAGE")
        watcher:RegisterEvent("CURRENT_SPELL_CAST_CHANGED")
        watcher:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
        watcher:RegisterUnitEvent("UNIT_SPELLCAST_FAILED", "player")
        watcher:RegisterUnitEvent("UNIT_SPELLCAST_INTERRUPTED", "player")
    else
        watcher:UnregisterAllEvents()
    end
end

---------------------------------------------------------------------------
-- Secure button: clicks
---------------------------------------------------------------------------

-- Runs before the secure action. The last chance to stop a cast on the wrong item.
local function PreClick()
    clickKind = nil
    if InCombatLockdown() then return end -- not reachable: disarmed and hidden when combat starts
    if stopArmed then
        clickKind = "stop" -- the secure "stop" action cancels the spell cursor
        return
    end
    if mailArmed then
        clickKind = "mail" -- no secure attributes are set: PostClick mails
        return
    end
    local a = armed
    local ok = a and not pending and not IsCasting() and not IsTargeting()
        and DisenchantMarks:IsMarked(a.guid) and ns.GetGUID(a.bag, a.slot) == a.guid
    if ok then
        local info = GetContainerItemInfo(a.bag, a.slot)
        ok = info ~= nil and not info.isLocked
    end
    if not ok then
        Disarm()              -- this click casts nothing
        window:QueueRefresh() -- re-arm from the bags as they are now
        return
    end
    clickKind = "cast"
    StartPending(a)
end

-- Runs after the secure action. If the spell went up but did not take the item, a spell cursor is
-- left: the refresh turns the button into "Cancel spell cursor" (see SyncButton).
local function PostClick()
    local kind = clickKind
    clickKind = nil
    -- A cancelled cursor means our cast never started: offer the item again at once.
    if kind == "stop" and pending and not IsCasting() then ClearPending() end
    if kind == "mail" then ns.Mailer:Start("disenchant") end
    window:QueueRefresh()
end

local function ButtonOnEnter(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    local a = armed
    if stopArmed then
        GameTooltip:AddLine("Cancel spell cursor", 1, 1, 1)
        GameTooltip:AddLine("A spell is waiting for a target. Click to cancel it, then disenchant the next item.",
            0.6, 0.6, 0.6, true)
    elseif not ns.KnowsDisenchant() then
        local to = ns.GetDisenchanter()
        GameTooltip:AddLine(to and ("Mail to " .. to) or "Mail to your disenchanter", 1, 1, 1)
        GameTooltip:AddLine("This character can't disenchant: at a mailbox, with the Send Mail tab open, "
            .. "click to mail the marked items it can mail (not soulbound) to your disenchanter. They are "
            .. "marked for disenchanting there when taken out of the mail.", 0.6, 0.6, 0.6, true)
        if not to then
            GameTooltip:AddLine("Set your disenchanter on the Disenchanting page of the BagPlanner settings, "
                .. "or with /bplan mailto Name.", 1, 0.82, 0, true)
        end
    elseif a and ns.GetGUID(a.bag, a.slot) == a.guid then
        GameTooltip:SetBagItem(a.bag, a.slot)
        GameTooltip:AddLine("Click to disenchant this item.", 1, 0.82, 0)
    else
        GameTooltip:AddLine("Disenchant", 1, 1, 1)
        local why
        if not ns.KnowsDisenchant() then
            why = "This character does not know Disenchant."
        elseif pending then
            why = "Waiting for the current disenchant to finish."
        else
            why = "Hover an item in your bags and press your disenchant key to add it to this list."
        end
        GameTooltip:AddLine(why, 0.6, 0.6, 0.6, true)
    end
    GameTooltip:Show()
end

local function ButtonOnLeave()
    GameTooltip:Hide()
end

local function CreateButton(frame)
    button = CreateFrame("Button", "BagPlannerDisenchantButton", frame,
        "UIPanelButtonTemplate,SecureActionButtonTemplate")
    button:SetHeight(24)
    button:SetPoint("BOTTOMLEFT", 12, 8)
    button:SetPoint("BOTTOMRIGHT", -26, 8) -- clear of the resize grip
    button:SetScript("PreClick", PreClick)
    button:SetScript("PostClick", PostClick)
    button:SetScript("OnEnter", ButtonOnEnter)
    button:SetScript("OnLeave", ButtonOnLeave)
    if button.SetMotionScriptsWhileDisabled then button:SetMotionScriptsWhileDisabled(true) end
    button:SetText("Disenchant")
    button:SetEnabled(false)
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------

local function DecorateRow(row, e)
    if e.guid == nextGUID then row:SetMarker(true) end -- gold bar: the item the button disenchants next
    -- Value color: red = skipped, orange = the vendor pays more than disenchanting, white otherwise.
    if skipped[e.guid] then
        row.Money:SetTextColor(1, 0.3, 0.3)
    elseif e.value and e.vendorValue > e.value then
        row.Money:SetTextColor(1, 0.6, 0.2)
    end
end

local function TooltipLines(e, tooltip)
    if skipped[e.guid] then
        tooltip:AddLine("Skipped: " .. skipped[e.guid], 1, 0.3, 0.3, true)
    elseif e.guid == nextGUID then
        tooltip:AddLine("Next to be disenchanted", 1, 0.82, 0)
    elseif e.inBags and not ns.KnowsDisenchant() and not ns.IsBagItemMailable(e.bag, e.slot, e.link) then
        tooltip:AddLine("Soulbound: it can't be mailed to your disenchanter.", 1, 0.3, 0.3, true)
    end
    if not e.value then
        tooltip:AddLine(ns.HasDisenchantPrices()
            and "Disenchant value unknown: scan the auction house with Auctionator."
            or "Disenchant value unknown: install Auctionator for prices.", 0.6, 0.6, 0.6, true)
    elseif e.vendorValue > e.value then
        tooltip:AddLine("A vendor pays more for this than disenchanting it is worth.", 1, 0.6, 0.2, true)
    end
end

-- Leaving the tab (or closing the window): the button stops targeting anything.
local function OnDeselect()
    wipe(skipped)
    lastClick, nextGUID = nil, nil
    Disarm() -- no-op in combat: already disarmed when combat started
    if button and not InCombatLockdown() then button:Hide() end
    SyncWatcher()
end

local function OnSelect()
    if button and not InCombatLockdown() then button:Show() end
end

window:AddTab({
    key = "disenchant",
    label = "Disenchanting",
    icon = 136244, -- the Disenchant spell's icon
    set = DisenchantMarks,
    secure = true, -- holds the secure Disenchant button (ListWindow.lua: Combat)
    isAvailable = function() return ns.IsDisenchantEnabled() or DisenchantMarks.count > 0 end,
    unavailableText = "Disenchant planning is off for this character: turn it on in the BagPlanner settings.",
    valueOf = function(e)
        e.vendorValue = ns.GetSellPrice(e.link or e.itemID) * e.count
        local de = ns.GetDisenchantValue(e.link)
        return de and de * e.count or nil
    end,
    totalLabel = "Estimated total",
    emptyText = "Nothing is marked for disenchanting.\nHover an item in your bags and press your disenchant key.",
    notInBagsText = "Not in your bags: carry it to disenchant it.",
    removeText = "Right-click: remove from the disenchant list",
    footerHeight = FOOTER_H,
    onCreate = CreateButton,
    onSelect = OnSelect,
    onDeselect = OnDeselect,
    onEntries = function(_, entries) SyncButton(entries) end,
    decorateRow = DecorateRow,
    tooltipLines = TooltipLines,
})

-- Combat starts: disarm (ListWindow.lua closes the window, and reopens it afterwards).
ns.RegisterEvent("PLAYER_REGEN_DISABLED", Disarm)

-- For the minimap tooltip: number of marks, number in bags, estimated value of those in bags.
function ns.GetDisenchantSummary() return window:Summary("disenchant") end

-- Toggles the window on the Disenchanting tab.
function ns.ToggleDisenchantList() window:Toggle("disenchant") end
