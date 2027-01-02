#!/usr/bin/env python3
"""Checks BagPlanner.API.v1 (API.lua) in a small simulated client, in Lua 5.1 like the game. No game needed.

    <agent-skills>/.venv/Scripts/python.exe tools/test_api.py        (needs the package lupa)

Goes through what docs/API.md promises, then breaks the code on purpose to see that the cases notice it.
It can't tell whether the real game agrees: RELEASING.md says what to try there.
"""
import sys
from pathlib import Path

from lupa import lua51

ROOT = Path(__file__).resolve().parent.parent
FILES = ("Compat.lua", "Core.lua", "Disenchant.lua", "Visuals.lua", "API.lua")

CLIENT = r'''
FRAMES, TIMERS, CHAT, ERRORS, LINES, OPENED, DEPOSITS = {}, {}, {}, {}, {}, {}, 0
-- BAGS[bag][slot] = { guid, itemID, quality, class, bound, noValue }
BAGS = { [0] = {
    { guid = "robe", id = 1, quality = 2, class = 4 },
    { guid = "robe2", id = 1, quality = 2, class = 4 },
    { guid = "cloth", id = 2, quality = 1, class = 7 },
    { guid = "quest", id = 3, quality = 1, class = 7, noValue = true, bound = true },
}, [6] = { { guid = "banked", id = 1, quality = 2, class = 4 } } }
local function Item(bag, slot) return BAGS[bag] and BAGS[bag][slot] end
local function ByLink(link) local id = tonumber(tostring(link):match("%d+"))
    for _, bag in pairs(BAGS) do for _, i in pairs(bag) do if i.id == id then return i end end end end
Enum = { ItemClass = { Weapon = 2, Armor = 4 }, ItemArmorSubclass = { Cosmetic = 5 }, ItemBind = {},
    BagIndex = { Backpack = 0, Bag_1 = 1, CharacterBankTab_1 = 6 } }
NUM_BAG_SLOTS, WOW_PROJECT_MAINLINE, WOW_PROJECT_ID = 1, 1, 99
GetBuildInfo = function() return "", "", "", 16001 end
C_AuctionHouse = { PostItem = function() end, PostCommodity = function() end, SendSellSearchQuery = function() end,
    MakeItemKey = function() end, SendSearchQuery = function() end }
C_Container = {
    GetContainerNumSlots = function(bag) return BAGS[bag] and #BAGS[bag] or 0 end,
    GetContainerItemID = function(bag, slot) local i = Item(bag, slot) return i and i.id end,
    GetContainerItemInfo = function(bag, slot) local i = Item(bag, slot)
        return i and { itemID = i.id, hyperlink = "item:" .. i.id, stackCount = 1, quality = i.quality, hasNoValue = i.noValue } end,
}
C_Item = {
    GetItemGUID = function(loc) local i = Item(loc.bag, loc.slot) return i and i.guid end,
    IsBound = function(loc) return Item(loc.bag, loc.slot).bound == true end,
    GetItemInfo = function(link) local i = ByLink(link) return "Item", link, i.quality, 1, 1, "", "", 1, "INVTYPE_ROBE", 1, 100 end,
    GetItemInfoInstant = function(link) local i = ByLink(link) return i.id, "", "", "INVTYPE_ROBE", 1, i.class, 1 end,
}
ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot)
    return { bag = bag, slot = slot, SetBagAndSlot = function(self, b, s) self.bag, self.slot = b, s end } end }
C_SpellBook = { IsSpellKnown = function() return true end }
C_Timer = { After = function(_, fn) TIMERS[#TIMERS + 1] = fn end }
C_CurrencyInfo = { GetCoinTextureString = function(n) return n .. "c" end }
SlashCmdList, UISpecialFrames = {}, {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, text) CHAT[#CHAT + 1] = text end }
GetTime, time = function() return 0 end, function() return 0 end
UnitName = function() return "Vystery", "Smith" end
GetNormalizedRealmName = function() return "Realm" end
strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
strlower, hooksecurefunc = string.lower, function() end
geterrorhandler = function() return function(e) ERRORS[#ERRORS + 1] = e end end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function CopyTable(t) local c = {} for k, v in pairs(t) do c[k] = type(v) == "table" and CopyTable(v) or v end return c end
local anything = setmetatable({}, { __index = function() return function() end end })
CreateFrame = function() local f = setmetatable({ ev = {}, s = {} }, { __index = function() return function() return anything end end })
    f.RegisterEvent = function(self, e) self.ev[e] = true end f.UnregisterEvent = function(self, e) self.ev[e] = nil end
    f.SetScript = function(self, k, fn) self.s[k] = fn end FRAMES[#FRAMES + 1] = f return f end
function Fire(e, ...) for _, f in ipairs(FRAMES) do if f.ev[e] then f.s.OnEvent(f, e, ...) end end end
function RunTimers() local list = TIMERS TIMERS = {} for _, fn in ipairs(list) do fn() end end
TIP = { AddLine = function(_, text) LINES[#LINES + 1] = text end, AddDoubleLine = function() end, Show = function() end }
NS = { ListWindow = { Open = function(_, key) OPENED[#OPENED + 1] = key or "last" end },
    Depositor = { OnItemMarked = function() DEPOSITS = DEPOSITS + 1 end }, Mailer = { OtherRecipient = function() end } }
function Load(source, file) assert(loadstring(source, "@" .. file))("BagPlanner", NS) end
'''

CASES = r'''
local A, ME, OTHER = BagPlanner.API.v1, "Purrfit", "SomeAddon"
local function no(ok, reason, want) assert(ok == false and type(reason) == "string" and reason:find(want, 1, true),
    tostring(ok) .. ": " .. tostring(reason) .. " (wanted: " .. want .. ")") end
local function fails(what, fn, ...) local ok, e = pcall(fn, ...) assert(not ok and e:find(what, 1, true), tostring(e)) end

-- Before the saved data is there
do local ok, why = A.Mark(ME, 0, 1, "sell") no(ok, why, "not loaded") assert(A.GetMark(ME, 0, 1) == nil) end
Fire("ADDON_LOADED", "BagPlanner") RunTimers()

-- Mistakes in the calling code are errors
fails("name of your addon", A.Mark, nil, 0, 1, "sell") fails("name of your addon", A.OpenWindow)
fails("have to be numbers", A.Mark, ME, "0", 1, "sell") fails("kind has to be", A.Mark, ME, 0, 1, "vendor")
fails("kind has to be", A.OpenWindow, ME, "plan") fails("has to be a function", A.RegisterForMarksChanged, ME)

-- Each kind, GetMark, and one mark at a time
local calls = 0
A.RegisterForMarksChanged(ME, function() calls = calls + 1 end)
A.RegisterForMarksChanged(OTHER, function() error("their mistake") end)
for _, kind in ipairs({ "sell", "auction", "disenchant", "bank" }) do
    assert(A.CanMark(ME, 0, 1, kind) == true and A.Mark(ME, 0, 1, kind) == true, kind)
    local k, by = A.GetMark(OTHER, 0, 1) assert(k == kind and by == ME, tostring(k))
end
assert(DEPOSITS == 1 and NS.SellMarks.count + NS.AuctionMarks.count + NS.DisenchantMarks.count == 0 and NS.BankMarks.count == 1)
assert(calls == 0) RunTimers() assert(calls == 1 and #ERRORS == 1, "one call for many changes, and errors are reported")
assert(A.GetMark(ME, 0, 2) == nil, "only that one copy")

-- The tooltip names the addon
LINES = {} NS.DecorateTooltip(TIP, "robe", 0, 1)
assert(table.concat(LINES, "\n"):find("Marked by Purrfit", 1, true), table.concat(LINES, "\n"))

-- Another addon can't take it over or remove it
do local ok, why = A.Mark(OTHER, 0, 1, "sell") no(ok, why, "marked by Purrfit") end
do local ok, why = A.Unmark(OTHER, 0, 1) no(ok, why, "not marked by SomeAddon") end
assert(A.Mark(OTHER, 0, 1, "bank") == true and select(2, A.GetMark(ME, 0, 1)) == ME, "the same mark is fine, and stays whose it was")
assert(A.Unmark(ME, 0, 1) == true and A.GetMark(ME, 0, 1) == nil)
do local ok, why = A.Unmark(ME, 0, 1) no(ok, why, "not marked") end

-- The player's mark stays
assert(NS.SellMarks:Mark(0, 1)) LINES = {} NS.DecorateTooltip(TIP, "robe", 0, 1)
assert(not table.concat(LINES):find("Marked by", 1, true))
do local ok, why = A.Mark(ME, 0, 1, "disenchant") no(ok, why, "marked it yourself") end
do local ok, why = A.CanMark(ME, 0, 1, "disenchant") no(ok, why, "marked it yourself") end
assert(A.Mark(ME, 0, 1, "sell") == true and select(2, A.GetMark(ME, 0, 1)) == "player")
do local ok = A.Unmark(ME, 0, 1) assert(ok == false and NS.SellMarks:IsMarked("robe")) end

-- Auto-plan's mark makes way, also when it is the same kind
assert(NS.DisenchantMarks:Mark(0, 2, true) and select(2, A.GetMark(ME, 0, 2)) == "auto-plan")
assert(A.Mark(ME, 0, 2, "disenchant") and select(2, A.GetMark(ME, 0, 2)) == ME and NS.DisenchantMarks.count == 1)
assert(NS.DisenchantMarks.marks.robe2.auto == nil)

-- BagPlanner's own checks
do local ok, why = A.Mark(ME, 0, 3, "disenchant") no(ok, why, "can't be disenchanted") end
do local ok, why = A.Mark(ME, 0, 4, "sell") no(ok, why, "no vendor value") end
do local ok, why = A.CanMark(ME, 0, 4, "sell") no(ok, why, "no vendor value") end
do local ok, why = A.CanMark(ME, 0, 4, "auction") no(ok, why, "soulbound") end
do local ok, why = A.Mark(ME, 0, 9, "sell") no(ok, why, "no item in that slot") end
do local ok, why = A.Mark(ME, 6, 1, "sell") no(ok, why, "only items in your bags") end
A.Unmark(ME, 0, 2) NS.char.disenchant = "off"
do local ok, why = A.Mark(ME, 0, 2, "disenchant") no(ok, why, "turned off") end
NS.char.disenchant = nil

-- The window, and the older functions
A.OpenWindow(ME) A.OpenWindow(ME, "disenchant") assert(OPENED[1] == "last" and OPENED[2] == "disenchant")
BagPlanner:ClearAll() assert(BagPlanner:Mark(0, 3) and BagPlanner:IsSlotMarked(0, 3) and NS.SellMarks.marks.cloth.by == nil)
'''

# (file, what is there, what it becomes): each has to make a case fail.
BREAKS = [
    ("API.lua", 'if owner == BY_PLAYER then return false, "you marked it yourself" end', ""),
    ("API.lua", 'if owner ~= BY_AUTO_PLAN and owner ~= caller then return false, "it is marked by " .. owner end', ""),
    ("API.lua", 'if Owner(mark) ~= caller then return false, "it is not marked by " .. caller end', ""),
    ("API.lua", "if validate then return validate(bag, slot, info) end", ""),
    ("API.lua", 'if not ns.IsCarriedBag(bag) then return false, "only items in your bags can be marked" end', ""),
    ("API.lua", "xpcall(fn, geterrorhandler())", "fn()"),
    ("API.lua", "SETS[kind]:Mark(bag, slot, nil, caller)", "SETS[kind]:Mark(bag, slot, true)"),
    ("Core.lua", "by = by or nil,", ""),
    ("Visuals.lua", 'if by then tooltip:AddLine("Marked by " .. by, HINT_GRAY, HINT_GRAY, HINT_GRAY) end', ""),
]


def run(change=None):
    lua = lua51.LuaRuntime(unpack_returned_tuples=True)
    lua.execute(CLIENT)
    for name in FILES:
        source = (ROOT / name).read_text("utf-8")
        if change and change[0] == name:
            assert source.count(change[1]) == 1, "not there (once): " + change[1]
            source = source.replace(change[1], change[2])
        lua.globals().Load(source, name)
    lua.execute(CASES)


def main():
    run()
    toc = (ROOT / "BagPlanner.toc").read_text("utf-8").split()
    assert toc.index("API.lua") > toc.index("Planner.lua"), "API.lua has to load after what it uses"
    for change in BREAKS:
        try:
            run(change)
        except Exception as error:  # noqa: BLE001 - any failure is what we want to see
            if "not there" in str(error):
                raise
        else:
            sys.exit("The cases don't notice that this is gone: " + change[1])
    print("API: all cases pass, and %d mistakes are noticed." % len(BREAKS))


if __name__ == "__main__":
    main()
