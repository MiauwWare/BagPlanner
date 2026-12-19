# BagPlanner

Plan your vendor trip ahead of time. Hover an item in your bags, press a key, and that exact item
is sold automatically the next time you open a vendor.

Bank trips work the same way: mark an item with the bank key, and it goes into your bank the next time
you open it.

Enchanters can plan their disenchanting the same way: mark items with a second key, see whether
vendoring or disenchanting earns more, and disenchant everything marked one click at a time. Your other
characters can mark what is worth disenchanting and mail it all to your enchanter in one click.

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

## Bank

1. Hover an item in your bags and press the bank key (default **N**). The tooltip shows *Marked for the
   bank*, and the slot gets a purse icon. Marking an item for the bank removes its mark for sale or for
   disenchanting, and the other way around.
2. Open your bank. Every marked item in your bags is put in, and its mark is removed. Items you mark while
   the bank is open go in right away.
3. The **Banking** tab of the BagPlanner window (Alt-click the minimap button, or `/bplan bank`) lists
   everything marked for the bank. Its **Deposit** button (or `/bplan deposit` at the bank) puts them in by
   hand, for when auto-deposit is off in the settings.

- Items go into your character's own bank (on Retail: not the warband bank). A stack is put onto a
  matching stack in your bank where it fits, otherwise into an empty slot.
- If your bank is full, the items stay in your bags, still marked, and you get a chat note.
- Only items you carry can be marked for the bank.
- The bank key is N rather than B, because B opens and closes your bags.

## Auto-plan

Let BagPlanner plan your bags for you. Open the **Auto-plan** tab of the BagPlanner window (`/bplan plan`):
it lists every item in your bags under *Sell*, *Disenchant* or *Kept*, each with the reason. Click **Apply**
and the planned items are marked; your next vendor visit sells them.

- **Rules** (the tab's Rules button, or the *Auto-plan* page of the settings): junk, gear (sold or
  disenchanted, whichever earns more, up to Rare), materials and other items (sold unless the auction house
  pays at least 200% of the vendor price, from Auctionator's latest scan), consumables and recipes (off by
  default).
- **Always kept:** items you marked yourself, items in an equipment set, possible upgrades, quest items,
  keys, bags, mounts, pets, toys, your hearthstone and profession tools, and your **keep list**:
  right-click an item on the tab to always keep it, on all your characters.
- Apply again after changing a rule: Auto-plan removes its own marks that no longer fit. It never changes
  a mark you made. Unmark one of its marks yourself, and it leaves that item alone.
- Fully hands-off: turn on *Auto-plan my bags when I open a vendor*.

## Disenchanting

Set per character in the settings: *All items* (the default for characters that know Enchanting),
*Tradable items only* (the default for your other characters: only items they can mail, see below) or *Off*.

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

### Mailing to your enchanter

On a character that can't disenchant, the items you mark for disenchanting are mailed to the character that
disenchants for you.

1. Set your disenchanter once: type the name on the *Disenchanting* page of the settings, or
   `/bplan mailto Name`. On WoW Forever, type the full name: first name and surname, with the space
   (`/bplan mailto Vystery Smith`). On Retail, use Name-Realm for a connected realm. It is saved per realm, for all your characters there.
2. Mark items with the disenchant key. With *Tradable items only*, the advice tells you which items are
   worth more disenchanted, and only items you can mail (not soulbound) can be marked. Soulbound items are
   advised for the vendor (*Best: Vendor (soulbound)*): this character can't disenchant or mail them.
3. At a mailbox, open the **Send Mail** tab and click the button below the mail window (or the button on the
   Disenchanting tab, or `/bplan mail`). Every marked item goes out, up to 12 per mail, and its mark is removed.
4. When your disenchanter takes the items out of the mail, they are marked for disenchanting there by
   themselves. Open the Disenchanting tab and click away.

The mail form must be empty (no attachments or money of your own) when you click; postage is paid as usual.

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
- Items you can still trade with your group (loot trade timer) are sold only after you say so: BagPlanner
  asks with a popup for each one (**Sell** or **Keep**; a kept item stays marked). Turn on *Sell tradeable
  items without asking* to skip the popup.
- Items you can still return for a refund are not sold automatically. They stay marked and are sold once the
  refund timer runs out, or you can sell them by hand.
- On Retail, items in your reagent bag are sold too, and marks on items in your warband bank are kept.
- The key only does something while you hover a bag item, and not in combat. The rest of the time it
  keeps whatever it normally does.
- It is lightweight: nothing runs in the background, and when nothing is marked it does no bag work at all.

## Settings

Esc → Options → AddOns → **BagPlanner**, or type `/bplan settings`. Every option also shows up in the
Options search box.

The settings are split into pages: expand **BagPlanner** in the AddOns list to see them.

- **BagPlanner** (general): keybind hint on unmarked item tooltips, icons on marked items, the minimap
  button, a button to unmark everything, and what's new after an update.
- **Vendoring**: the mark-for-sale keybind, auto-sell when a vendor opens, selling tradeable items
  without asking, and a chat summary after selling.
- **Disenchanting**: disenchant planning (all items / tradable items only / off, per character), your
  disenchanter's name (per realm), the mark-for-disenchant keybind, and the vendor-or-disenchant advice
  and breakdown on tooltips.
- **Banking**: the mark-for-bank keybind, auto-deposit when the bank opens, and a chat summary after
  depositing.

To set a keybind, left-click its button, then press a key; Alt / Ctrl / Shift combinations work.
Right-click the button to unbind it. The three keys must differ. Mouse buttons can't be used, because WoW
ignores mouse-button bindings while the cursor is over your bags.

In Baganator you can move or hide the icons under its icon-corner settings (the entries are called
*BagPlanner: marked for sale*, *BagPlanner: marked for disenchanting* and *BagPlanner: marked for the bank*).

## Commands

| Command | Effect |
|---|---|
| `/bplan` | Open the BagPlanner window on the tab you used last (or left-click the minimap button) |
| `/bplan settings` | Open settings |
| `/bplan vendor` | Open the BagPlanner window on its Vendoring tab |
| `/bplan disenchant` | Open the BagPlanner window on its Disenchanting tab (or Ctrl-click the minimap button) |
| `/bplan bank` | Open the BagPlanner window on its Banking tab (or Alt-click the minimap button) |
| `/bplan changelog` | Show what's new in this and earlier versions (or Shift-click the minimap button) |
| `/bplan sell` | Sell marked items now (at a vendor). Useful when auto-sell is off. |
| `/bplan mail` | Mail the items marked for disenchanting to your disenchanter (at a mailbox, Send Mail tab open). |
| `/bplan mailto Name` | Set your disenchanter on this realm (`/bplan mailto none` clears it). |
| `/bplan deposit` | Put the items marked for the bank in it now (at the bank). Useful when auto-deposit is off. |
| `/bplan prune` | Remove marks for items you no longer have. Open your bank first, or use `/bplan prune force`. |
| `/bplan clear` | Unmark everything (for sale, for disenchanting and for the bank) |

`/bagplanner` works too.

## Bugs, feedback and ideas

Found a bug, have feedback, or want a new feature? Open an issue on GitHub:

- [Report a bug](https://github.com/MiauwWare/BagPlanner/issues/new?template=bug_report.yml)
- [Request a feature](https://github.com/MiauwWare/BagPlanner/issues/new?template=feature_request.yml)
- [Give feedback](https://github.com/MiauwWare/BagPlanner/issues/new?template=feedback.yml)

Please check the [open issues](https://github.com/MiauwWare/BagPlanner/issues) first. If your idea is
already there, add a 👍 to it.
