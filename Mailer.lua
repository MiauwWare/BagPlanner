-- BagPlanner: Mailer
-- Mails marked items to the character that handles them for you, and marks them again when that character
-- takes them out of the mail. Two routes (ROUTES below), each with a name typed in the settings, saved
-- per realm:
--   disenchant   marked for disenchanting, from characters that can't disenchant, to the "disenchanter"
--   auction      marked for the auction house, to the "auction character"
--
-- Sending (at a mailbox, Send Mail tab shown, one click: the route's button below the mail window, its
-- tab's button, or /bplan mail for both, one after the other):
--   * Only items marked for the route, in the carried bags, that this character can mail (not
--     soulbound: ns.IsBagItemMailable), not locked, and not a refundable purchase or an item with a
--     loot trade timer (Compat.GetSellBlockReason: attaching those asks for a confirmation).
--   * Attached the way mail addons do it: PickupContainerItem + ClickSendMailItemButton(i), then SendMail.
--     Never UseContainerItem. Only at an open mailbox with the Send Mail tab shown, out of combat, with an
--     empty cursor (a dragged item is never disturbed) and no spell cursor (picking an item up would cast
--     the waiting spell on it), and with a send form that holds no attachments, money or COD of the
--     player's own (SendMail would send those too). Never relax these.
--   * Up to ATTACHMENTS_MAX_SEND items per mail; the next mail goes once the server confirmed the last
--     (MAIL_SEND_SUCCESS). A failure (MAIL_FAILED: unknown name, not enough money...) stops the session
--     and returns the attachments to the bags (ClearSendMail).
--   * One-shot: after a successful send, the mail's items are unmarked and their GUIDs recorded in the
--     account-wide db.deMailed (on their way).
-- Receiving (any character, while its mailbox is open): an item whose GUID is in db.deMailed is marked
-- again (rec.kind says for what; none = disenchanting, also records from before the auction route) as soon
-- as it is in the bags (not on the character that sent it). In case the server gives a mailed item a new
-- GUID, items taken from a mail with our subject are also matched by item ID, new GUIDs only.
-- Idle cost: MAIL_SHOW / MAIL_CLOSED handlers; BAG_UPDATE_DELAYED only while the mailbox is open and
-- something is on its way.

local _, ns = ...

local Mailer = {}
ns.Mailer = Mailer

-- key: how the other files name the route. kind: in the db.deMailed records. subject: also how the
-- receiving side recognizes our mails. toField: db[toField][realm] = the name. typedTo: without a saved
-- name, the one typed in the mail's To: field is used (and saved).
local ROUTES = {
    { key = "disenchant", kind = nil, set = ns.DisenchantMarks, subject = "BagPlanner: for disenchanting",
        toField = "deMailTo", typedTo = true, who = "disenchanter", purpose = "for disenchanting",
        command = "/bplan mailto", page = "Disenchanting", button = "BagPlannerMailButton" },
    { key = "auction", kind = "auction", set = ns.AuctionMarks, subject = "BagPlanner: for the auction house",
        toField = "aucMailTo", typedTo = false, who = "auction character", purpose = "for the auction house",
        command = "/bplan ahto", page = "Auction house", button = "BagPlannerAuctionMailButton" },
}
local routeByKey = {}
for _, route in ipairs(ROUTES) do routeByKey[route.key] = route end

local function RouteOf(key) return routeByKey[key or "disenchant"] end
local function RouteOfRecord(rec) return rec.kind and routeByKey[rec.kind] or ROUTES[1] end

local MAX_ATTACH = ATTACHMENTS_MAX_SEND or 12
local MAX_RECEIVE = ATTACHMENTS_MAX_RECEIVE or 16
local ATTACH_DELAY = 0.3   -- seconds between attaching and sending: the attachments settle
local NEXT_DELAY = 0.5     -- seconds between a mail's success and the next mail
local SEND_TIMEOUT = 15    -- seconds without an answer from the server: give up
local KEEP_SECONDS = 31 * 24 * 3600 -- mail is returned or deleted after 30 days

local floor, max, min = math.floor, math.max, math.min
local PickupContainerItem = C_Container.PickupContainerItem
local GetContainerItemInfo = C_Container.GetContainerItemInfo
local GetContainerItemID = C_Container.GetContainerItemID
local GetContainerNumSlots = C_Container.GetContainerNumSlots
local InCombatLockdown = InCombatLockdown

local mailOpen = false
local session      -- { route, to, batch, waiting, mails, items }
local queue = {}   -- routes still to send after this one (/bplan mail)
local token = 0    -- bumped on every session step: invalidates older timers
local mailButtons  -- [route] = its button below the mail window (built at the first MAIL_SHOW)

---------------------------------------------------------------------------
-- The disenchanter and the auction character (per realm)
---------------------------------------------------------------------------

local RealmKey = ns.RealmKey

-- Names: on WoW Forever a character has a first name and a surname ("Vystery Smith"), and one player's
-- characters often share the first name. So a name is always kept whole, space included, and compared
-- whole: a first name alone never identifies a character (Compat.PlayerFullName).

-- Trimmed, with single spaces (the space between first name and surname is part of the name).
local function TidyName(name)
    if type(name) ~= "string" then return "" end
    return (strtrim(name):gsub("%s+", " "))
end

-- This character, for the "from" of a mail record: full name + realm.
local CharKey = ns.CharKey

-- The name this route mails to on this realm, or nil.
local function GetName(route)
    local t = ns.db and ns.db[route.toField]
    local name = type(t) == "table" and t[RealmKey()]
    return type(name) == "string" and name ~= "" and name or nil
end

-- "" / "none" / "-" clears it.
local function SetName(route, name)
    if not ns.db then return end
    if type(ns.db[route.toField]) ~= "table" then ns.db[route.toField] = {} end
    name = TidyName(name)
    local lower = strlower(name)
    if lower == "none" or lower == "-" then name = "" end
    ns.db[route.toField][RealmKey()] = name ~= "" and name or nil
    if name ~= "" and ns.Compat.HasSurnames() and not name:find(" ", 1, true) then
        ns.Print(("Your %s is set to %s. Characters here have a first name and a surname: type both, "
            .. "e.g. '%s'."):format(route.who, name, ns.Compat.PlayerFullName() or "First Surname"))
    end
    ns.FireMarksChanged() -- tooltips, list window, mail button
end

function ns.GetDisenchanter() return GetName(routeByKey.disenchant) end
function ns.SetDisenchanter(name) SetName(routeByKey.disenchant, name) end
function ns.GetAuctioneer() return GetName(routeByKey.auction) end
function ns.SetAuctioneer(name) SetName(routeByKey.auction, name) end

-- Is this name the character playing? The full name ("First Surname" on Forever), case-insensitive;
-- "Name-Realm" (connected realms) only with this realm.
local function IsSelf(name)
    local me = ns.Compat.PlayerFullName()
    name = TidyName(name)
    if not me or name == "" then return false end
    me, name = strlower(me), strlower(name)
    if name == me then return true end
    local base, realm = name:match("^(.-)%-([^%-]+)$")
    return base == me and realm == strlower(RealmKey())
end

-- The name typed in the mail's To: field, or nil.
local function ToFieldName()
    local box = SendMailNameEditBox
    local text = TidyName(box and box.GetText and box:GetText())
    return text ~= "" and text or nil
end

-- Who gets the mail: the route's character, else (typedTo) what the player typed in To:. Second value:
-- from To:.
local function Recipient(route)
    local name = GetName(route)
    if name then return name, false end
    name = route.typedTo and ToFieldName()
    if name then return name, true end
    return nil, false
end

---------------------------------------------------------------------------
-- What can be mailed
---------------------------------------------------------------------------

local function SendFormShown()
    return mailOpen and SendMailFrame ~= nil and SendMailFrame:IsShown()
end

local function ByPosition(a, b) return a.pos < b.pos end

-- The marked items this character can mail right now: { guid, bag, slot, pos, itemID, link }, bag order.
local function Collect(route)
    local list = {}
    if route.set.count == 0 then return list end
    for guid, pos in pairs(route.set:IndexInBags()) do
        local bag, slot = floor(pos / 1000), pos % 1000
        local info = GetContainerItemInfo(bag, slot)
        if info and not info.isLocked and ns.IsBagItemMailable(bag, slot, info.hyperlink)
            and not ns.Compat.GetSellBlockReason(bag, slot) then
            list[#list + 1] = { guid = guid, bag = bag, slot = slot, pos = pos, itemID = info.itemID,
                link = info.hyperlink }
        end
    end
    table.sort(list, ByPosition)
    return list
end

function Mailer:CountMailable(key) return #Collect(RouteOf(key)) end
-- The saved name this route mails to, unless that is the character playing.
function Mailer:OtherRecipient(key)
    local name = GetName(RouteOf(key))
    return name and not IsSelf(name) and name or nil
end
function Mailer:IsRunning() return session ~= nil end
function Mailer:IsMailboxOpen() return mailOpen end

-- Text and enabled state for a "mail them" button (below the mail window, and a tab's).
-- key: the route. n: the number of items that can be mailed (counted when not given).
function Mailer:ButtonState(key, n)
    if session then return "Mailing...", false end
    local route = RouteOf(key)
    n = n or #Collect(route)
    local to = Recipient(route)
    if not to then
        return mailOpen and route.typedTo and ("Type your %s in To:"):format(route.who)
            or ("Set your %s (settings)"):format(route.who), false
    end
    if IsSelf(to) then return ("You are your own %s"):format(route.who), false end
    if n == 0 then return "Nothing to mail", false end
    if not mailOpen then return ("Mail %d to %s at a mailbox"):format(n, to), false end
    if not SendFormShown() then return "Open the Send Mail tab", false end
    return ("Mail %d to %s"):format(n, to), true
end

---------------------------------------------------------------------------
-- Sending
---------------------------------------------------------------------------

local UpdateMailButtons -- defined below

local function RefreshUI()
    if UpdateMailButtons then UpdateMailButtons() end
    local window = ns.ListWindow
    if window and (window:IsShown("disenchant") or window:IsShown("auction")) then window:QueueRefresh() end
end

local function FormHasPlayerContent()
    if GetSendMailItem then
        for i = 1, MAX_ATTACH do
            if GetSendMailItem(i) then return true end
        end
    end
    return (GetSendMailMoney and (GetSendMailMoney() or 0) > 0) or (GetSendMailCOD and (GetSendMailCOD() or 0) > 0)
end

-- Why nothing may be attached now, or nil.
local function Blocked()
    if not mailOpen then return "Open a mailbox first." end
    if not SendFormShown() then return "Open the Send Mail tab of the mailbox first." end
    if InCombatLockdown() then return "Not in combat." end
    if GetCursorInfo() then return "Put down the item on your cursor first." end
    if SpellIsTargeting and SpellIsTargeting() then return "Cancel the spell waiting for a target first." end
    return nil
end

local function Finish(problem)
    local s = session
    session = nil
    token = token + 1
    if problem then wipe(queue) end
    if s then
        if s.items > 0 then
            ns.Print(("Mailed %d item(s) to %s %s%s."):format(s.items, s.to, s.route.purpose,
                s.mails > 1 and (" (%d mails)"):format(s.mails) or ""))
        end
        if problem then
            local left = #Collect(s.route)
            ns.Print(problem .. (left > 0 and (" %d item(s) stay marked."):format(left) or ""))
        end
    end
    RefreshUI()
    local nextRoute = table.remove(queue, 1)
    if nextRoute then Mailer:Start(nextRoute.key) end
end

local SendNext

local function SendAttached(s, t)
    if t ~= token or session ~= s then return end
    if not mailOpen then return Finish("The mailbox closed.") end
    local attached = 0
    for i = 1, MAX_ATTACH do
        if GetSendMailItem(i) then attached = attached + 1 end
    end
    if attached == 0 then return Finish("The marked items could not be attached.") end
    local postage = GetSendMailPrice and GetSendMailPrice() or 0
    if postage > GetMoney() then
        ClearSendMail()
        return Finish("Not enough money for the postage.")
    end
    s.waiting = true
    SendMail(s.to, s.route.subject, "")
    C_Timer.After(SEND_TIMEOUT, function()
        if t == token and session == s and s.waiting then
            Finish("The mailbox did not answer; check your outbox before trying again.")
        end
    end)
end

-- Attaches the next items and sends them as one mail.
function SendNext()
    local s = session
    if not s then return end
    local why = Blocked()
    if why then return Finish(why) end
    if FormHasPlayerContent() then return Finish("The mail form is not empty.") end
    local list = Collect(s.route)
    if #list == 0 then return Finish() end
    local batch, n = {}, 0
    for i = 1, #list do
        if n >= MAX_ATTACH then break end
        local e = list[i]
        PickupContainerItem(e.bag, e.slot)
        if GetCursorInfo() then
            ClickSendMailItemButton(n + 1)
            if GetCursorInfo() then
                ClearCursor() -- refused: it goes back to its slot
            else
                n = n + 1
                batch[e.guid] = e
            end
        end
    end
    if n == 0 then return Finish("The marked items could not be attached.") end
    s.batch = batch
    token = token + 1
    local t = token
    RefreshUI()
    C_Timer.After(ATTACH_DELAY, function() SendAttached(s, t) end)
end

function Mailer:Start(key)
    if session then return end
    local route = RouteOf(key)
    local to, fromField = Recipient(route)
    if not to then
        ns.Print(("Set your %s first: type their name %son the %s page of the BagPlanner settings, or with %s Name.")
            :format(route.who, route.typedTo and "in the mail's To: field, " or "", route.page, route.command))
        return
    end
    if IsSelf(to) then
        ns.Print(("%s is this character: set another %s in the settings or with %s Name."):format(to, route.who,
            route.command))
        return
    end
    local why = Blocked()
    if why then ns.Print(why) return end
    if FormHasPlayerContent() then
        ns.Print("Take your own attachments and money out of the mail first.")
        return
    end
    if #Collect(route) == 0 then
        ns.Print(("Nothing to mail: none of the items marked %s in your bags can be mailed."):format(route.purpose))
        return
    end
    if fromField then
        SetName(route, to)
        ns.Print(("%s is now your %s on this realm (change it in the settings or with %s)."):format(to, route.who,
            route.command))
    end
    session = { route = route, to = to, mails = 0, items = 0 }
    SendNext()
end

-- /bplan mail: every route that has something to mail and someone to mail it to, one after the other.
function Mailer:StartAll()
    if session then return end
    wipe(queue)
    for _, route in ipairs(ROUTES) do
        local to = Recipient(route)
        if to and not IsSelf(to) and #Collect(route) > 0 then queue[#queue + 1] = route end
    end
    local first = table.remove(queue, 1)
    -- Nothing: the message says why (for the auction house only when that is all there is).
    if not first then first = ROUTES[1].set.count == 0 and ROUTES[2].set.count > 0 and ROUTES[2] or ROUTES[1] end
    self:Start(first.key)
    if not session then wipe(queue) end
end

-- After a successful send: the mail's items are on their way. Unmark them, remember their GUIDs.
local function OnSent(s)
    local mailed = ns.db.deMailed
    local from, now = CharKey(), time()
    for guid, e in pairs(s.batch) do
        mailed[guid] = { itemID = e.itemID, link = e.link, to = s.to, from = from, at = now,
            kind = s.route.kind }
        s.route.set:Unmark(guid)
        s.items = s.items + 1
    end
    s.batch = nil
    s.mails = s.mails + 1
end

ns.RegisterEvent("MAIL_SEND_SUCCESS", function()
    local s = session
    if not (s and s.waiting) then return end
    s.waiting = false
    OnSent(s)
    token = token + 1
    local t = token
    C_Timer.After(NEXT_DELAY, function()
        if t == token and session == s then SendNext() end
    end)
end)

ns.RegisterEvent("MAIL_FAILED", function()
    local s = session
    if not (s and s.waiting) then return end
    s.waiting = false
    ClearSendMail() -- our attachments go back to the bags, still marked
    Finish("The mail could not be sent.")
end)

---------------------------------------------------------------------------
-- Receiving
---------------------------------------------------------------------------

local expected = {} -- [route][itemID] = count: items taken from a BagPlanner mail, not found in the bags yet
local arrived = {}  -- [route] = marked this mailbox visit (one chat line when it closes)
for _, route in ipairs(ROUTES) do expected[route], arrived[route] = {}, 0 end
local seen          -- [guid] = true: in the bags before (for the item ID match); nil until needed
local watcher, watching

local function OnTheirWay()
    local mailed = ns.db and ns.db.deMailed
    return type(mailed) == "table" and next(mailed) ~= nil
end

local function SnapshotBags()
    local t = {}
    local bags = ns.CARRIED_BAGS
    for i = 1, #bags do
        for slot = 1, GetContainerNumSlots(bags[i]) do
            local guid = ns.GetGUID(bags[i], slot)
            if guid then t[guid] = true end
        end
    end
    return t
end

local function Expect(route, itemID, delta)
    local items = expected[route]
    local n = (items[itemID] or 0) + delta
    items[itemID] = n > 0 and n or nil
end

local function ExpectsAny()
    for _, items in pairs(expected) do
        if next(items) ~= nil then return true end
    end
    return false
end

-- The route whose mail this item was taken from, by item ID.
local function ExpectedRoute(itemID)
    for _, route in ipairs(ROUTES) do
        if expected[route][itemID] then return route end
    end
end

local function MarkArrived(route, bag, slot, guid)
    if route.set:IsMarked(guid) then return end
    if route.set:Mark(bag, slot) then arrived[route] = arrived[route] + 1 end
end

local SyncWatcher

local function ScanArrivals()
    local mailed = ns.db.deMailed
    local byID = seen ~= nil and ExpectsAny()
    if not (next(mailed) or byID) then return SyncWatcher() end
    local me = CharKey()
    local bags = ns.CARRIED_BAGS
    for i = 1, #bags do
        local bag = bags[i]
        for slot = 1, GetContainerNumSlots(bag) do
            local guid = ns.GetGUID(bag, slot)
            if guid then
                local rec = mailed[guid]
                if rec and rec.from ~= me then
                    mailed[guid] = nil
                    local route = RouteOfRecord(rec)
                    Expect(route, rec.itemID, -1)
                    MarkArrived(route, bag, slot, guid)
                elseif byID and not seen[guid] then
                    local itemID = GetContainerItemID(bag, slot)
                    local route = ExpectedRoute(itemID)
                    if route and not ns.GetSlotMark(bag, slot, true) then
                        Expect(route, itemID, -1)
                        MarkArrived(route, bag, slot, guid)
                    end
                end
                if seen then seen[guid] = true end
            end
        end
    end
    SyncWatcher()
end

function SyncWatcher()
    local want = mailOpen and (ExpectsAny() or OnTheirWay())
    if want == watching then return end
    watching = want
    if not watcher then
        watcher = CreateFrame("Frame")
        watcher:SetScript("OnEvent", ScanArrivals)
    end
    if want then watcher:RegisterEvent("BAG_UPDATE_DELAYED") else watcher:UnregisterAllEvents() end
end

-- Taking items out of a mail (Blizzard's inbox, or a mail addon calling the same functions): note the
-- items of BagPlanner mails, for when they arrive with a new GUID.
local function OnTakeFromMail(mailIndex, attachIndex)
    if not mailOpen or not GetInboxHeaderInfo then return end
    local subject = select(4, GetInboxHeaderInfo(mailIndex))
    if type(subject) ~= "string" then return end
    local route
    for _, r in ipairs(ROUTES) do
        if subject:sub(1, #r.subject) == r.subject then route = r end
    end
    if not route then return end
    if not seen then seen = SnapshotBags() end -- the items arrive after the server answers
    local first, last = attachIndex or 1, attachIndex or MAX_RECEIVE
    for i = first, last do
        local itemID = select(2, GetInboxItem(mailIndex, i))
        if itemID then Expect(route, itemID, 1) end
    end
    SyncWatcher()
end

if TakeInboxItem then hooksecurefunc("TakeInboxItem", OnTakeFromMail) end
if AutoLootMailItem then hooksecurefunc("AutoLootMailItem", function(mailIndex) OnTakeFromMail(mailIndex) end) end

---------------------------------------------------------------------------
-- The buttons below the mail window (one per route)
---------------------------------------------------------------------------

local function ButtonOnEnter(self)
    local route = self.route
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    local to = Recipient(route)
    GameTooltip:AddLine(("Mail to your %s (BagPlanner)"):format(route.who), 1, 1, 1)
    GameTooltip:AddLine(("Sends the items marked %s that this character can mail (not soulbound) "
        .. "to %s, up to %d per mail. Postage applies. When %s takes them out of the mail, BagPlanner marks "
        .. "them %s there."):format(route.purpose, to or ("your " .. route.who), MAX_ATTACH, to or "that character",
        route.purpose), 0.6, 0.6, 0.6, true)
    if not GetName(route) then
        GameTooltip:AddLine(("Set your %s on the %s page of the BagPlanner settings, or type "
            .. "their name in To: and click."):format(route.who, route.page), 1, 0.82, 0, true)
    end
    GameTooltip:Show()
end

-- Returns whether the route's button shows.
local function UpdateMailButton(route, mailButton)
    local mine = session ~= nil and session.route == route
    local show = SendFormShown() and (mine or route.set.count > 0)
    local to = Recipient(route)
    -- Without a name set, an enchanter disenchants its marks itself, and everyone lists their own auctions.
    if show and not mine and (not to and (not route.typedTo or ns.KnowsDisenchant()) or to and IsSelf(to)) then
        show = false
    end
    local n = show and #Collect(route) or 0
    if n == 0 and not mine then show = false end
    if not show then
        mailButton:Hide()
        return false
    end
    local text, enabled = Mailer:ButtonState(route.key, n)
    mailButton:SetText(text)
    -- Fit the text, but never reach over the Inbox / Send Mail tabs to the left of the button (a long
    -- name is cut short with "..."; the tooltip names the recipient).
    local fs = mailButton:GetFontString()
    local textWidth = fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth()
    local room = 170
    local lastTab = MailFrameTab2 or _G["MailFrameTab" .. (MailFrame.numTabs or 2)]
    local right, tabRight = MailFrame:GetRight(), lastTab and lastTab:GetRight()
    if right and tabRight then room = max(60, right - tabRight - 6) end
    local width = min(room, max(80, textWidth + 20))
    mailButton:SetWidth(width)
    fs:SetWidth(width - 12)
    fs:SetWordWrap(false)
    mailButton:SetEnabled(enabled)
    mailButton:Show()
    return true
end

-- Both at once: the second one goes below the first.
function UpdateMailButtons()
    if not mailButtons then return end
    local y = -2
    for _, route in ipairs(ROUTES) do
        local mailButton = mailButtons[route]
        if UpdateMailButton(route, mailButton) then
            mailButton:ClearAllPoints()
            mailButton:SetPoint("TOPRIGHT", MailFrame, "BOTTOMRIGHT", 0, y)
            y = y - 22
        end
    end
end

local function CreateMailButton(route)
    local mailButton = CreateFrame("Button", route.button, SendMailFrame, "UIPanelButtonTemplate")
    mailButton.route = route
    mailButton:SetHeight(20)
    mailButton:SetNormalFontObject(GameFontNormalSmall)
    mailButton:SetHighlightFontObject(GameFontHighlightSmall)
    mailButton:SetDisabledFontObject(GameFontDisableSmall)
    mailButton:SetPoint("TOPRIGHT", MailFrame, "BOTTOMRIGHT", 0, -2)
    mailButton:SetScript("OnClick", function() Mailer:Start(route.key) end)
    mailButton:SetScript("OnEnter", ButtonOnEnter)
    mailButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
    if mailButton.SetMotionScriptsWhileDisabled then mailButton:SetMotionScriptsWhileDisabled(true) end
    mailButton:Hide()
    return mailButton
end

local function CreateMailButtons()
    if mailButtons or not (SendMailFrame and MailFrame) then return end
    mailButtons = {}
    for _, route in ipairs(ROUTES) do mailButtons[route] = CreateMailButton(route) end
    SendMailFrame:HookScript("OnShow", RefreshUI)
    SendMailFrame:HookScript("OnHide", RefreshUI)
    -- Without a disenchanter set, the button offers the name typed in To:.
    if SendMailNameEditBox then
        SendMailNameEditBox:HookScript("OnTextChanged", function()
            if not ns.GetDisenchanter() then UpdateMailButtons() end
        end)
    end
end

ns.OnMarksChanged(function() if mailOpen then RefreshUI() end end)

---------------------------------------------------------------------------
-- Mailbox open / closed
---------------------------------------------------------------------------

ns.RegisterEvent("MAIL_SHOW", function()
    mailOpen = true
    CreateMailButtons()
    SyncWatcher()
    RefreshUI()
    -- A reminder when there is something to mail (the button sits on the Send Mail tab).
    if SendFormShown() then return end
    for _, route in ipairs(ROUTES) do
        local to = Mailer:OtherRecipient(route.key)
        local n = to and #Collect(route) or 0
        if n > 0 then
            ns.Print(("%d item(s) marked %s can be mailed to %s: open the Send Mail tab."):format(n, route.purpose, to))
        end
    end
end)

ns.RegisterEvent("MAIL_CLOSED", function()
    if not mailOpen then return end -- fires twice on some clients
    mailOpen = false
    if session then Finish("The mailbox closed.") end
    for _, route in ipairs(ROUTES) do
        if arrived[route] > 0 then
            ns.Print(("Marked %d item(s) from your mail %s."):format(arrived[route], route.purpose))
        end
        arrived[route] = 0
        wipe(expected[route])
    end
    seen = nil
    SyncWatcher()
    RefreshUI()
end)

-- v1.6.0 removed the space from typed names, so a "First Surname" was saved as "FirstSurname", which no
-- mail reaches. Where characters have surnames, a saved name without a space is asked for again.
ns.RegisterEvent("PLAYER_LOGIN", function()
    local name = ns.GetDisenchanter()
    if name and ns.Compat.HasSurnames() and not name:find(" ", 1, true) then
        ns.Print(("Your disenchanter on this realm is saved as '%s'. If that is a first name and surname run "
            .. "together, set it again with the space: /bplan mailto First Surname (or in the settings)."):format(name))
    end
end)

-- Mail is returned or deleted after 30 days: forget older records.
ns.RegisterEvent("PLAYER_LOGIN", function()
    local mailed = ns.db and ns.db.deMailed
    if type(mailed) ~= "table" then return end
    local oldest = time() - KEEP_SECONDS
    for guid, rec in pairs(mailed) do
        if type(rec) ~= "table" or (rec.at or 0) < oldest then mailed[guid] = nil end
    end
end)
