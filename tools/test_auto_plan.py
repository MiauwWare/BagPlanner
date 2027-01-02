#!/usr/bin/env python3
"""Checks that Auto-plan never changes a mark the player or another addon made, in a small simulated client (Lua 5.1, like the game).

    <agent-skills>/.venv/Scripts/python.exe tools/test_auto_plan.py        (needs the package lupa)

v1.9.0-beta1 went out without that rule (Planner.lua, DecideByRules): an item marked for the bank was marked for sale.
So this also takes the rule out on purpose, to see that the cases notice it.
"""
import sys
from pathlib import Path

from lupa import lua51

ROOT = Path(__file__).resolve().parent.parent
FILES = ("Compat.lua", "Core.lua", "Disenchant.lua", "Planner.lua")
RULE = "if e.mark and not e.auto then"

CLIENT = r'''
FRAMES, TIMERS, CHAT = {}, {}, {}
-- BAGS[bag][slot] = { guid, itemID, quality, class }: two gray items that Auto-plan sells, and a green one
BAGS = { [0] = {
    { guid = "junk", id = 1, quality = 0, class = 15 },
    { guid = "junk2", id = 1, quality = 0, class = 15 },
    { guid = "robe", id = 2, quality = 2, class = 4 },
} }
local function Item(bag, slot) return BAGS[bag] and BAGS[bag][slot] end
local function ByLink(link) local id = tonumber(tostring(link):match("%d+"))
    for _, bag in pairs(BAGS) do for _, i in pairs(bag) do if i.id == id then return i end end end end
Enum = { ItemClass = { Weapon = 2, Armor = 4, Miscellaneous = 15 }, ItemArmorSubclass = { Cosmetic = 5 }, ItemBind = {},
    BagIndex = { Backpack = 0, Bag_1 = 1, CharacterBankTab_1 = 6 } }
NUM_BAG_SLOTS, WOW_PROJECT_MAINLINE, WOW_PROJECT_ID = 1, 1, 99
GetBuildInfo = function() return "", "", "", 16001 end
C_AuctionHouse = { PostItem = function() end, PostCommodity = function() end, SendSellSearchQuery = function() end,
    MakeItemKey = function() end, SendSearchQuery = function() end }
C_Container = {
    GetContainerNumSlots = function(bag) return BAGS[bag] and #BAGS[bag] or 0 end,
    GetContainerItemID = function(bag, slot) local i = Item(bag, slot) return i and i.id end,
    GetContainerItemInfo = function(bag, slot) local i = Item(bag, slot)
        return i and { itemID = i.id, hyperlink = "item:" .. i.id, stackCount = 1, quality = i.quality, isBound = false } end,
}
C_Item = {
    GetItemGUID = function(loc) local i = Item(loc.bag, loc.slot) return i and i.guid end,
    IsBound = function() return false end,
    GetItemInfo = function(link) local i = ByLink(link) return "Item", link, i.quality, 1, 1, "", "", 1, "", 1, 100, i.class, 1 end,
    GetItemInfoInstant = function(link) local i = ByLink(link) return i.id, "", "", "", 1, i.class, 1 end,
}
ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot)
    return { bag = bag, slot = slot, SetBagAndSlot = function(self, b, s) self.bag, self.slot = b, s end } end }
C_SpellBook = { IsSpellKnown = function() return true end }
C_Timer = { After = function(_, fn) TIMERS[#TIMERS + 1] = fn end }
C_CurrencyInfo = { GetCoinTextureString = function(n) return n .. "c" end }
SlashCmdList, UISpecialFrames = {}, {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, text) CHAT[#CHAT + 1] = text end }
GetTime, time = function() return 0 end, function() return 0 end
UnitName, UnitLevel = function() return "Vystery", "Smith" end, function() return 60 end
GetNormalizedRealmName = function() return "Realm" end
strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
strlower, hooksecurefunc = string.lower, function() end
geterrorhandler = function() return error end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function CopyTable(t) local c = {} for k, v in pairs(t) do c[k] = type(v) == "table" and CopyTable(v) or v end return c end
local anything = setmetatable({}, { __index = function() return function() end end })
CreateFrame = function() local f = setmetatable({ ev = {}, s = {} }, { __index = function() return function() return anything end end })
    f.RegisterEvent = function(self, e) self.ev[e] = true end f.UnregisterEvent = function(self, e) self.ev[e] = nil end
    f.SetScript = function(self, k, fn) self.s[k] = fn end FRAMES[#FRAMES + 1] = f return f end
function Fire(e, ...) for _, f in ipairs(FRAMES) do if f.ev[e] then f.s.OnEvent(f, e, ...) end end end
NS = { Depositor = { OnItemMarked = function() end }, Mailer = { OtherRecipient = function() end } }
function Load(source, file) assert(loadstring(source, "@" .. file))("BagPlanner", NS) end
'''

CASES = r'''
Fire("ADDON_LOADED", "BagPlanner")
local SETS = { sell = NS.SellMarks, auction = NS.AuctionMarks, disenchant = NS.DisenchantMarks, bank = NS.BankMarks }
local function Marks(guid) local t = {} for kind, set in pairs(SETS) do local m = set.marks[guid]
    if m then t[#t + 1] = kind .. (m.auto and " (Auto-plan)" or "") end end table.sort(t) return table.concat(t, ", ") end
local function Same(a, b, what) assert(a == b, what .. ": '" .. tostring(a) .. "', expected '" .. tostring(b) .. "'") end

-- Without a mark the gray items are sold: else this test would prove nothing
NS.Plan.Apply(true) Same(Marks("junk"), "sell (Auto-plan)", "a gray item") Same(Marks("junk2"), "sell (Auto-plan)", "the other one")
-- Whatever the player marks stays as it is, and the copy next to it is still planned
for _, kind in ipairs({ "bank", "auction", "sell" }) do
    for _, set in pairs(SETS) do for guid in pairs(CopyTable(set.marks)) do set:Unmark(guid) end end
    wipe(NS.char.planSkip)
    assert(SETS[kind]:Mark(0, 1)) NS.Plan.Apply(true)
    Same(Marks("junk"), kind, "the player marked it for " .. kind) Same(Marks("junk2"), "sell (Auto-plan)", "the copy next to it")
    for _, e in ipairs(NS.Plan.Build().entries) do
        if e.guid == "junk" then Same(e.note, "marked by you", "what the list says") Same(e.action, nil, "the plan") end
    end
end
assert(SETS.disenchant:Mark(0, 3)) NS.Plan.Apply(true) Same(Marks("robe"), "disenchant", "the player marked it for disenchanting")

-- The same for a mark made by another addon (API.lua), and the list names that addon
SETS.sell:Unmark("junk") wipe(NS.char.planSkip)
assert(SETS.bank:Mark(0, 1, nil, "Purrfit")) NS.Plan.Apply(true) Same(Marks("junk"), "bank", "another addon marked it")
for _, e in ipairs(NS.Plan.Build().entries) do if e.guid == "junk" then Same(e.note, "marked by Purrfit", "what the list says") end end
'''


def run(broken=False):
    lua = lua51.LuaRuntime(unpack_returned_tuples=True)
    lua.execute(CLIENT)
    for name in FILES:
        source = (ROOT / name).read_text("utf-8")
        if broken and name == "Planner.lua":
            assert source.count(RULE) == 1, "not there (once): " + RULE
            source = source.replace(RULE, "if false then")
        lua.globals().Load(source, name)
    lua.execute(CASES)


def main():
    run()
    try:
        run(broken=True)
    except lua51.LuaError:
        print("Auto-plan: the player's marks stay, and the test notices when that rule is gone.")
    else:
        sys.exit("The cases don't notice that the rule is gone.")


if __name__ == "__main__":
    main()
