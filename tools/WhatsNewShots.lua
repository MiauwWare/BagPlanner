-- DEVELOPMENT ONLY: takes the pictures for the What's new window. Never in a release: tools/ is not packaged, and the
-- packager drops this file's lines from the TOC (#@do-not-package@).
--
--   /<command> shots           every picture in SHOTS below
--   /<command> shots <words>   only the pictures with one of these words in their name
--   /<command> since v1.2.0    the What's new window, as after an update from that version
--
-- Each shot sets up its feature, takes a normal game screenshot and remembers which part of the screen to cut out
-- (ns.db.devShots, written to disk by the reload at the end). whats_new_pictures.py of the wow-addon-changelog skill then
-- makes media/whats-new/<name>.jpg out of it.
--
-- This drives windows from addon code, which can taint Blizzard's: that is why it ends with a reload. Never copy anything
-- from here into the addon.

local ADDON, ns = ...

local KEY = ADDON:upper() -- of the slash command: SLASH_<KEY>1
local ASPECT = 2          -- pictures are twice as wide as high

local thread             -- the shot that runs now
local shots, taken       -- all shots noted (ns.db.devShots), how many by this run
local cover, covered     -- see Cover

---------------------------------------------------------------------------
-- For the shots
---------------------------------------------------------------------------

local ShotDone -- called when a shot ends, with what went wrong (nil: nothing)

local function Resume()
    if not thread then return end
    local ok, result = coroutine.resume(thread)
    if not ok then
        ShotDone("error: " .. tostring(result))
    elseif coroutine.status(thread) == "dead" then
        ShotDone(result)
    end
end

-- Let the game go on for a moment: to draw something new, load models, or finish a search.
local function Wait(seconds)
    C_Timer.After(seconds, Resume)
    coroutine.yield()
end

-- Let the game go on until test() is true: a search is done, a list is filled. Returns false if it takes too long.
local function WaitFor(test, seconds)
    for _ = 1, math.ceil(seconds / 0.25) do
        if test() then return true end
        Wait(0.25)
    end
    return test() and true or false
end

-- Where a frame is, in "screen units": the screen is 768 high, whatever the frame's scale is.
-- Returns left, bottom, width, height, scale.
local function Rect(region)
    local left, bottom, width, height = region:GetRect()
    local scale = region:GetEffectiveScale()
    return left * scale, bottom * scale, width * scale, height * scale, scale
end

-- The place of a picture (left, bottom, width) with the whole frame in the middle, and a margin around it.
local function Around(region, margin)
    local left, bottom, width, height, scale = Rect(region)
    margin = (margin or 8) * scale
    local boxW = math.max(width + 2 * margin, (height + 2 * margin) * ASPECT)
    return left + width / 2 - boxW / 2, bottom + height / 2 - boxW / ASPECT / 2, boxW
end

-- The place of a picture as wide as the frame, from its top down.
local function TopOf(region)
    local left, bottom, width, height = Rect(region)
    return left, bottom + height - width / ASPECT, width
end

-- A plain dark background behind one of our own frames: no world, names or chat in the picture. Ends with the shot.
local function Cover(frame)
    if not cover then
        cover = CreateFrame("Frame", nil, UIParent)
        cover:SetAllPoints()
        cover:SetFrameStrata("FULLSCREEN")
        local background = cover:CreateTexture(nil, "BACKGROUND")
        background:SetAllPoints()
        background:SetColorTexture(0.07, 0.065, 0.06, 1)
    end
    cover:Show()
    covered = { frame = frame, strata = frame:GetFrameStrata() }
    frame:SetFrameStrata("FULLSCREEN_DIALOG")
end

-- Our widgets are locals in the addon's files: look for them from the outside.
local function FindChild(parent, test)
    for _, child in ipairs({ parent:GetChildren() }) do
        if test(child) then return child end
    end
end

local function Click(button, mouseButton) button:GetScript("OnClick")(button, mouseButton or "LeftButton") end

local events = CreateFrame("Frame")
local answer -- the event that ended the current screenshot
events:SetScript("OnEvent", function(_, event) answer = event end)

-- Takes the screenshot and notes which part of it is the picture.
local function Take(name, left, bottom, width)
    local height = width / ASPECT
    local pixelsWide, pixelsHigh = GetPhysicalScreenSize()
    local screenW, screenH = 768 * pixelsWide / pixelsHigh, 768
    left = math.max(0, math.min(left, screenW - width)) -- not over the edge of the screen
    bottom = math.max(0, math.min(bottom, screenH - height))
    GameTooltip:Hide()
    Wait(0.1)
    local shot = {
        name = name, time = date("%m%d%y_%H%M%S"), -- the screenshot's file name has the same time
        left = left / screenW, right = (left + width) / screenW,
        top = 1 - (bottom + height) / screenH, bottom = 1 - bottom / screenH,
    }
    answer = nil
    Screenshot()
    for _ = 1, 50 do
        if answer then break end
        Wait(0.1)
    end
    if answer ~= "SCREENSHOT_SUCCEEDED" then error("the game could not save the screenshot", 0) end
    for i = #shots, 1, -1 do
        if shots[i].name == name then table.remove(shots, i) end
    end
    shots[#shots + 1] = shot
    taken = taken + 1
    ns.Print("Picture: " .. name)
    Wait(1.2) -- file names have whole seconds: never two in the same one
end

---------------------------------------------------------------------------
-- The pictures. name: the note's name in CHANGELOG.md, in lower case with dashes.
-- run:   sets everything up by itself (opens the window, picks the items...) and calls Take. Return a text to skip it, with the reason: "open the bank first".
-- after: puts back what was changed. Always runs, also when the shot fails.
---------------------------------------------------------------------------

-- The list window, the same for every shot: in the middle of the screen, this high, on a dark background.
local before -- what it was: { shown, tab, height, point }

local function ShowTab(key, height)
    local window = ns.ListWindow
    before = { shown = window:IsShown(), tab = ns.db.listTab }
    window:Open(key)
    if not window:IsShown(key) then return nil end
    local frame = BagPlannerListFrame
    before.height, before.point = frame:GetHeight(), { frame:GetPoint(1) }
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    frame:SetHeight(height)
    Cover(frame)
    return frame
end

local function PutWindowBack()
    if not before then return end
    local frame = BagPlannerListFrame
    if frame and before.point then
        frame:ClearAllPoints()
        frame:SetPoint(unpack(before.point, 1, 5))
        frame:SetHeight(before.height)
    end
    if before.shown then ns.ListWindow:Open(before.tab) else ns.ListWindow:Hide() end
    ns.db.listTab = before.tab
    before = nil
end

-- The whole window with the tabs that hang below it.
local function TakeWindow(name, frame)
    local left, bottom, width, height, scale = Rect(frame)
    bottom, height = bottom - 34 * scale, height + 34 * scale
    local boxW = math.max(width, height * ASPECT) + 16 * scale
    Take(name, left + width / 2 - boxW / 2, bottom + height / 2 - boxW / ASPECT / 2, boxW)
end

-- Auto-plan: the real plan of the bags, but only a few items per group, so that the groups fit in the picture.
local PER_GROUP = { auction = 4, sell = 4, disenchant = 2 }
local RealBuild

local function ShortPlan()
    local plan = RealBuild()
    local entries, seen = {}, { auction = 0, sell = 0, disenchant = 0 }
    plan.adds, plan.sellValue, plan.deValue, plan.aucValue = 0, 0, 0, 0
    for _, e in ipairs(plan.entries) do
        if not e.action then
            entries[#entries + 1] = e
        elseif not e.skipped and seen[e.action] < PER_GROUP[e.action] then
            entries[#entries + 1] = e
            seen[e.action] = seen[e.action] + 1
            if e.change == "add" then plan.adds = plan.adds + 1 end
            local field = e.action == "sell" and "sellValue" or e.action == "auction" and "aucValue" or "deValue"
            plan[field] = plan[field] + (e.value or 0)
        end
    end
    plan.entries, plan.skipped = entries, 0
    plan.auction, plan.sell, plan.disenchant = seen.auction, seen.sell, seen.disenchant
    return plan
end

-- Auctions: marks some unmarked items for the picture, and takes those marks away again (marked).
local marked = {} -- [guid] = true: only ours

-- Up to 8 of the most valuable items in the bags and 4 of the cheapest (those are likely to be skipped).
local function MarkSome()
    local items, seen = {}, {}
    for _, bag in ipairs(ns.CARRIED_BAGS) do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.hyperlink and not info.isLocked and not seen[info.itemID]
                and not ns.GetSlotMark(bag, slot, true) and ns.IsBagItemAuctionable(bag, slot, info.hyperlink) then
                seen[info.itemID] = true
                items[#items + 1] = { bag = bag, slot = slot,
                    price = (ns.GetAuctionPrice(info.hyperlink, info.itemID) or 0) * (info.stackCount or 1) }
            end
        end
    end
    table.sort(items, function(a, b)
        if a.price ~= b.price then return a.price > b.price end
        return a.bag * 1000 + a.slot < b.bag * 1000 + b.slot
    end)
    for i, item in ipairs(items) do
        if i <= 8 or i > #items - 4 then
            local guid = ns.GetGUID(item.bag, item.slot)
            if guid and ns.AuctionMarks:Mark(item.bag, item.slot) then marked[guid] = true end
        end
    end
end

-- Keeps the marks that make a good picture: 5 with a price and 2 skipped ones.
local function KeepTheBest()
    local room, kept = { list = 5, skip = 2 }, { list = 0, skip = 0 }
    for _, group in ipairs((ns.Auctioneer:Groups())) do
        local state = group.state
        if kept[state] and kept[state] < room[state] then
            kept[state] = kept[state] + 1
        else
            for _, e in ipairs(group.items) do
                if marked[e.guid] then
                    ns.AuctionMarks:Unmark(e.guid)
                    marked[e.guid] = nil
                end
            end
        end
    end
    return kept.list, kept.skip
end

local function NoneLoading()
    for _, group in ipairs((ns.Auctioneer:Groups())) do
        if group.state == "loading" then return false end
    end
    return true
end

local function NotBusy() return (ns.Auctioneer:NextStep((ns.Auctioneer:Groups()))) ~= "busy" end

local SHOTS = {
    { name = "auto-plan-picks-items-for-the-auction-house", run = function(name)
        RealBuild = ns.Plan.Build
        local short = ShortPlan()
        if short.auction < 2 or short.sell < 2 then
            return ("carry at least 2 items for the auction house and 2 for a vendor (the plan has %d and %d)"):format(
                short.auction, short.sell)
        end
        ns.Plan.Build = ShortPlan
        local frame = ShowTab("plan", 380)
        if not frame then return "the window did not open" end
        Wait(1)
        TakeWindow(name, frame)
    end, after = function()
        if RealBuild then ns.Plan.Build = RealBuild end
        PutWindowBack()
    end },

    -- Only looks up prices: nothing is listed.
    { name = "sell-on-the-auction-house", run = function(name)
        if not ns.Auctioneer:IsOpen() then return "open the auction house first" end
        if not NotBusy() then return "BagPlanner is still looking up prices or listing: try again in a moment" end
        MarkSome()
        local frame = ShowTab("auction", 300)
        if not frame then return "the window did not open" end
        WaitFor(NoneLoading, 5)
        ns.Auctioneer:LookUp()
        if not WaitFor(NotBusy, 120) then return "looking up the prices took too long" end
        local list, skip = KeepTheBest()
        if list < 3 then
            return ("carry at least 3 different items you can auction (%d got a price)"):format(list)
        end
        if skip == 0 then ns.Print("No item was skipped. The picture is fine, but one cheap item in it is nicer.") end
        Wait(1)
        TakeWindow(name, frame)
    end, after = function()
        for guid in pairs(marked) do ns.AuctionMarks:Unmark(guid) end
        wipe(marked)
        PutWindowBack()
    end },
}

---------------------------------------------------------------------------
-- The run
---------------------------------------------------------------------------

StaticPopupDialogs[KEY .. "_SHOTS_DONE"] = {
    text = ADDON .. ": %s\n\nReload now, so the pictures' places are saved.",
    button1 = "Reload",
    button2 = CANCEL,
    OnAccept = function() ReloadUI() end,
    timeout = 0,
    whileDead = true,
}

local running

local function Run(words)
    if running then return ns.Print("Already taking pictures.") end
    if InCombatLockdown() then return ns.Print("Not in combat.") end
    running, taken = true, 0
    -- Today's earlier pictures stay, so they can be taken in several runs.
    shots = {}
    for _, shot in ipairs(ns.db.devShots or {}) do
        if type(shot.time) == "string" and shot.time:sub(1, 6) == date("%m%d%y") then shots[#shots + 1] = shot end
    end
    ns.db.devShots = shots
    local quality = GetCVar("screenshotQuality")
    SetCVar("screenshotQuality", "10")
    events:RegisterEvent("SCREENSHOT_SUCCEEDED")
    events:RegisterEvent("SCREENSHOT_FAILED")
    ns.Print("Taking pictures. Keep the mouse still, outside the window.")

    -- One coroutine per shot, so that one that fails does not stop the others.
    local index, skipped = 0, {}
    local function Next()
        index = index + 1
        local shot = SHOTS[index]
        if not shot then
            running = false
            events:UnregisterAllEvents()
            SetCVar("screenshotQuality", quality)
            for _, text in ipairs(skipped) do ns.Print("|cffff9e4dSkipped|r " .. text) end
            ns.Print("Done.")
            if taken > 0 then StaticPopup_Show(KEY .. "_SHOTS_DONE", ("%d picture(s) taken."):format(taken)) end
            return
        end
        local wanted = words == ""
        for word in words:gmatch("%S+") do wanted = wanted or shot.name:find(word, 1, true) ~= nil end
        if not wanted then return Next() end
        ShotDone = function(problem)
            thread = nil
            if covered then
                cover:Hide()
                covered.frame:SetFrameStrata(covered.strata)
                covered = nil
            end
            if shot.after then shot.after() end
            if problem then skipped[#skipped + 1] = shot.name .. ": " .. problem end
            C_Timer.After(0.5, Next)
        end
        thread = coroutine.create(function()
            Wait(1)
            return shot.run(shot.name)
        end)
        Resume()
    end
    Next()
end

local RunCommand = SlashCmdList[KEY]
SlashCmdList[KEY] = function(msg)
    local command, rest = strtrim(msg or ""):match("^(%S*)%s*(.-)$")
    command = command:lower()
    if command == "shots" then
        Run(rest:lower())
    elseif command == "since" then
        ns.ShowChangelog(rest)
    else
        RunCommand(msg)
    end
end
