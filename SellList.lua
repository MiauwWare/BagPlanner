-- VendorPlanner: Sell list window
-- Everything marked for sale, with its vendor value and the total (ListWindow.lua draws it):
--   4x [Item]           31g 20s 10c
--   ------------------------------
--   Total               32g 40s 20c

local _, ns = ...

local window = ns.CreateListWindow({
    name = "VendorPlannerListFrame",
    set = ns.SellMarks,
    savedKey = "listWindow",
    title = function(n) return ("VendorPlanner - Sell List (%d)"):format(n) end,
    valueOf = function(e) return ns.GetSellPrice(e.link or e.itemID) * e.count end,
    emptyText = "Nothing is marked for sale.\nHover an item in your bags and press your VendorPlanner key.",
    notInBagsText = "Not in your bags: it is sold once you carry it to a vendor.",
    removeText = "Right-click: remove from the sell list",
})

-- For the minimap tooltip: number of marks, number in bags, value of those in bags.
function ns.GetSellSummary() return window:Summary() end

function ns.ToggleSellList() window:Toggle() end
