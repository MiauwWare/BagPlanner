# VendorPlanner

Plan your vendor trip ahead of time. Hover an item in your bags, press a key, and that exact item
is sold automatically the next time you open a vendor.

Works on **WoW Forever** and **Retail** (same download).

*Made with love by Miauwware.*

## Usage

1. Open your bags and hover an item.
2. Press the mark key (default **V**, for Vendor). The tooltip shows *Marked for sale*, and the slot gets a
   coin icon (default bags and Baganator).
3. Press the key again on a marked item to unmark it.
4. Talk to any vendor. Marked items are sold and their marks are removed.

## Behavior

- **Only the item you marked is sold.** If you have two identical swords and mark one, only that one
  is sold.
- **A stack counts as one item.** You can split 20 cloth into 10 + 10 and mark one stack. Only that stack is sold.
  - If you stack more items *onto* a marked stack, the whole stack is sold.
  - If you drag a marked stack *onto* an unmarked stack, the mark disappears with the merged stack.
    Use `/vplan prune` to clean up marks like that.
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

Esc → Options → AddOns → **VendorPlanner**, or type `/vplan`. Every option also shows up in the
Options search box.

- Mark-for-sale keybind. Left-click the button, then press a key; Alt / Ctrl / Shift combinations work.
  Right-click the button to unbind it. Mouse buttons can't be used, because WoW ignores mouse-button
  bindings while the cursor is over your bags.
- Keybind hint on unmarked item tooltips
- Coin icon on marked items
- Auto-sell when a vendor opens
- Chat summary after selling
- Buttons to list marked items or unmark everything

In Baganator you can move or hide the coin icon under its icon-corner settings
(the entry is called *VendorPlanner: marked for sale*).

## Commands

| Command | Effect |
|---|---|
| `/vplan` | Open settings |
| `/vplan window` | Open the sell list window (or left-click the minimap button) |
| `/vplan changelog` | Show what's new in this and earlier versions (or Shift-click the minimap button) |
| `/vplan list` | List marked items in chat |
| `/vplan sell` | Sell marked items now (at a vendor). Useful when auto-sell is off. |
| `/vplan prune` | Remove marks for items you no longer have. Open your bank first, or use `/vplan prune force`. |
| `/vplan clear` | Unmark everything |

## Bugs, feedback and ideas

Found a bug, have feedback, or want a new feature? Open an issue on GitHub:

- [Report a bug](https://github.com/MiauwWare/VendorPlanner/issues/new?template=bug_report.yml)
- [Request a feature](https://github.com/MiauwWare/VendorPlanner/issues/new?template=feature_request.yml)
- [Give feedback](https://github.com/MiauwWare/VendorPlanner/issues/new?template=feedback.yml)

Please check the [open issues](https://github.com/MiauwWare/VendorPlanner/issues) first. If your idea is
already there, add a 👍 to it.
