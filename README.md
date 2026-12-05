# BagPlanner

Plan your vendor trip ahead of time. Hover an item in your bags, press a key, and that exact item
is sold automatically the next time you open a vendor.

Enchanters can plan their disenchanting the same way: mark items with a second key, see whether
vendoring or disenchanting earns more, and disenchant everything marked one click at a time.

Works on **WoW Forever** and **Retail** (same download).

**Formerly VendorPlanner.** Updating keeps your marks and settings: BagPlanner takes them over by itself.
The small *VendorPlanner (now BagPlanner)* entry in your AddOns list holds the old data for that; leave it
enabled. The slash command is now `/bplan`.

*Made with love by Miauwware.*

## Usage

1. Open your bags and hover an item.
2. Press the mark key (default **V**, for Vendor). The tooltip shows *Marked for sale*, and the slot gets a
   coin icon (default bags and Baganator).
3. Press the key again on a marked item to unmark it.
4. Talk to any vendor. Marked items are sold and their marks are removed.

## Disenchanting

On by default for characters that know Enchanting (turn it on or off per character in the settings).

1. Hover a weapon or armor piece (green, blue or purple) in your bags and press the disenchant key
   (default **X**). The tooltip shows *Marked for disenchanting*, and the slot gets the Disenchant icon.
   Marking an item for disenchanting removes its mark for sale, and the other way around.
2. Open the **Disenchanting** tab of the BagPlanner window: Ctrl-click the minimap button, or type
   `/bplan disenchant`.
3. Click **Disenchant next**: the item with the gold bar is disenchanted. Click again for the next one.
   Hover the button to see exactly which item is next.

**What does it disenchant into?** The tooltip of a disenchantable item in your bags lists each material it
can give, how many (*2-5x*), the chance of getting it (*75%*) and what it adds to the value on average, then
the *Expected disenchant value*.

**Vendor or disenchant?** Below that, a line says which earns more: *Best: Disenchant (vendor 35s)*. On the
Disenchanting tab, a value shown in orange means a vendor pays more for that item. Disenchant values are [Auctionator](https://www.curseforge.com/wow/addons/auctionator)'s
estimate from its latest auction house scan; without Auctionator, or before your first scan, there is no
advice and the list shows `?`.

- Only items you marked are ever disenchanted, one per click. The button checks the item again right
  before each cast.
- An item that can't be disenchanted, or needs a higher Enchanting skill, is skipped with a chat note. It stays
  marked; reopen the tab to try it again, or right-click it to remove it.
- Once you have used the Disenchanting tab, the BagPlanner window can't stay open in combat (casting from
  it is a protected action). It closes when combat starts and comes back afterwards.
- The disenchant key is X rather than D, because D is a movement key.

## Behavior

- **Only the item you marked is sold.** If you have two identical swords and mark one, only that one
  is sold.
- **A stack counts as one item.** You can split 20 cloth into 10 + 10 and mark one stack. Only that stack is sold.
  - If you stack more items *onto* a marked stack, the whole stack is sold.
  - If you drag a marked stack *onto* an unmarked stack, the mark disappears with the merged stack.
    Use `/bplan prune` to clean up marks like that.
- **Marks survive** `/reload`, logging out and restarting the game. They are stored per character.
- **One time only.** After a marked item is sold, it is forgotten. Buying it back or getting another
  copy will not sell it again.
- Items in your bank stay marked and are sold once they are back in your bags at a vendor.
- Items with no vendor value can't be marked.
- Items the vendor would ask you to confirm (still refundable, or still tradeable with your group) are
  not sold automatically. They stay marked and are sold once the timer runs out, or you can sell them by hand.
- On Retail, items in your reagent bag are sold too, and marks on items in your warband bank are kept.
- The key only does something while you hover a bag item, and not in combat. The rest of the time it
  keeps whatever it normally does.
- It is lightweight: nothing runs in the background, and when nothing is marked it does no bag work at all.

## Settings

Esc → Options → AddOns → **BagPlanner**, or type `/bplan`. Every option also shows up in the
Options search box.

- Mark-for-sale keybind. Left-click the button, then press a key; Alt / Ctrl / Shift combinations work.
  Right-click the button to unbind it. Mouse buttons can't be used, because WoW ignores mouse-button
  bindings while the cursor is over your bags.
- Keybind hint on unmarked item tooltips
- Coin / disenchant icon on marked items
- Auto-sell when a vendor opens
- Chat summary after selling
- Buttons to list marked items or unmark everything
- Disenchant planning on/off (per character), the mark-for-disenchant keybind, and the vendor-or-disenchant
  tooltip advice

In Baganator you can move or hide the icons under its icon-corner settings
(the entries are called *BagPlanner: marked for sale* and *BagPlanner: marked for disenchanting*).

## Commands

| Command | Effect |
|---|---|
| `/bplan` | Open settings |
| `/bplan window` | Open the BagPlanner window on the tab you used last (or left-click the minimap button) |
| `/bplan vendor` | Open the BagPlanner window on its Vendoring tab |
| `/bplan disenchant` | Open the BagPlanner window on its Disenchanting tab (or Ctrl-click the minimap button) |
| `/bplan changelog` | Show what's new in this and earlier versions (or Shift-click the minimap button) |
| `/bplan list` | List marked items (for sale and for disenchanting) in chat |
| `/bplan sell` | Sell marked items now (at a vendor). Useful when auto-sell is off. |
| `/bplan prune` | Remove marks for items you no longer have. Open your bank first, or use `/bplan prune force`. |
| `/bplan clear` | Unmark everything (for sale and for disenchanting) |

`/bagplanner` works too.

## Bugs, feedback and ideas

Found a bug, have feedback, or want a new feature? Open an issue on GitHub:

- [Report a bug](https://github.com/MiauwWare/BagPlanner/issues/new?template=bug_report.yml)
- [Request a feature](https://github.com/MiauwWare/BagPlanner/issues/new?template=feature_request.yml)
- [Give feedback](https://github.com/MiauwWare/BagPlanner/issues/new?template=feedback.yml)

Please check the [open issues](https://github.com/MiauwWare/BagPlanner/issues) first. If your idea is
already there, add a 👍 to it.
