# BagPlanner

Plan what happens to the items in your bags before you get to town. Hover an item, press a key, and it is
sold at your next vendor, put in your bank, or lined up for disenchanting. Or let **Auto-plan** sort your
whole bags for you in one click.

Works on **WoW Forever** and **Retail** (same download). Formerly **VendorPlanner**: your marks and settings
carry over by themselves. Keep the small *VendorPlanner (now BagPlanner)* entry in your AddOns list enabled.

*Made with love by Miauwware.*

## Quick start

Open your bags, hover an item and press a key:

| Key | Marks the item… | What happens next |
|---|---|---|
| **V** | for sale (coin icon) | Sold when you open any vendor. |
| **X** | for disenchanting (Disenchant icon) | Disenchanted one per click from the Disenchanting tab, or mailed to your enchanter. |
| **N** | for the bank (purse icon) | Put in your bank when you open it. |

Press the key again to unmark. An item has one mark at a time, and its tooltip shows which one. The keys only
work while you hover a bag item outside combat; the rest of the time they do what they normally do.

## The BagPlanner window

Type `/bplan` or left-click the minimap button. It has a tab for each plan:

- **Vendoring:** everything marked for sale and what it is worth.
- **Disenchanting:** marked items, with the **Disenchant next** button (more below).
- **Banking:** items marked for the bank, with a **Deposit** button.
- **Auto-plan:** let BagPlanner plan your bags (more below).

Right-click a row to unmark it. Minimap button: right-click for settings, Ctrl-click for Disenchanting,
Alt-click for Banking, Shift-click for what's new, drag to move it.

## Auto-plan

Open the **Auto-plan** tab (`/bplan plan`). It shows every item in your bags under **Sell**, **Disenchant**
or **Kept**, each with the reason (hover an item for the details). Untick anything you want to keep this
time, then click **Apply** to mark the rest; your next vendor visit does the rest. Changed your mind? **Undo**
takes the last Apply back. Every group folds with its +/- button.

**What it plans by default:**
- Junk (grey items).
- Gear up to Rare: sold, or disenchanted if that earns more.
- Materials (up to Uncommon) and other items (up to Common): sold, unless the auction house pays well for
  them (see below).

Consumables and recipes are off by default.

**The auction house check:** an item the auction house pays well for is kept, so you can sell it there.
"Pays well" means two things, both set in the rules, and both count the auction house's 5% cut:
- **A percentage** (default 200%): the auction price must be at least that much of what the item earns
  otherwise. That is the vendor price, or for gear, whatever pays more: a vendor or disenchanting.
- **A minimum profit** (gold and silver, default none): the auction house must also earn at least that much
  more, for the whole stack. Set it to 50 silver, and a stack that would bring only 20 silver more is sold
  instead of kept.

Soulbound items can't be auctioned, so the check never keeps them. Without Auctionator, or before your first
scan, the tab says so at the top.

**What it always keeps:**
- Items you marked yourself.
- Items in an equipment set, and possible upgrades (higher item level, and not lighter armor than you wear
  in that slot).
- Items you can still open (clams, bags of loot) and locked boxes.
- **Materials your professions use.** BagPlanner learns them when you open a profession window: open each of
  your professions once. Materials your other characters on the realm use are kept too, so you can mail them.
- Quest items, bags, keys, mounts, pets and toys.
- Your hearthstone and profession tools.

The *Kept* group lists these by reason: click it, then click a reason to see its items.

**Leaving an item out:** right-click it on the tab.
- **Skip for now:** just this item, until you log out (the same as unticking it).
- **Keep this one:** just this item (this stack), on this character, until you plan it again.
- **Always keep:** every copy, on all your characters (your keep list).

Change the rules with the tab's **Rules** button or on the *Auto-plan* settings page. Apply again after a
change: Auto-plan removes its own marks that no longer fit (listed under *No longer planned*), but never a
mark you made. If you unmark one of its marks, it keeps that item. For fully hands-off selling, turn on
*Auto-plan my bags when I open a vendor*; a limit there makes pricier items wait for you.

## Disenchanting

- **Tooltips:** a disenchantable item shows what it breaks into (materials, amounts, chances) and a line
  saying whether vendoring or disenchanting earns more.
- **Disenchanting:** mark items with **X**, open the Disenchanting tab and click **Disenchant next**. Each
  click disenchants the item with the gold bar; hover the button to see which item is next. Only marked items
  are ever disenchanted. An item your skill can't handle is skipped with a chat note.
- **Characters without Enchanting:** set your enchanter once (*Disenchanting* settings page, or
  `/bplan mailto Name`). At a mailbox, open **Send Mail** and click the button below the mail window: every
  marked item is mailed, and is marked for disenchanting again when your enchanter takes it out of the mail. These characters can only mark
  items they can mail; soulbound items are advised for the vendor instead.
- **Combat:** once you have used the Disenchant button, the BagPlanner window closes during combat and
  comes back afterwards (casting from it is a protected action).

On WoW Forever, type the full name with the space: `/bplan mailto Vystery Smith`.

## Good to know

- **Auctionator** (optional) supplies the prices. Without it, or before your first auction house scan, there
  is no vendor-or-disenchant advice, and Auto-plan keeps the materials and other items it can't price.
- **Only the exact item you marked counts.** Mark one of two identical swords, and only that one is sold. A
  stack is one item: split 20 cloth into 10 + 10, mark one, and only that stack is sold.
- **Marks are saved per character** and survive reloads and restarts. Once an item is sold, banked or
  disenchanted, its mark is gone: buying it back won't sell it again.
- **Never sold automatically:** items you can still return for a refund (they stay marked). Items you can
  still trade with your group ask first in a popup, unless you turn on *Sell tradeable items without asking*.
- **Bank:** items go into your character's own bank, onto a matching stack where they fit. If the bank is
  full, they stay marked in your bags.
- Dragging a marked stack onto another stack loses the mark. `/bplan prune` cleans up marks for items you no
  longer have.
- Lightweight: nothing runs in the background.

## Settings

Esc → Options → AddOns → **BagPlanner** (or `/bplan settings`). Expand it to see one page per plan:
*Vendoring*, *Disenchanting*, *Banking* and *Auto-plan*. Every option shows up in the Options search box.

To change a key, click its button and press the new key (Alt / Ctrl / Shift work). Right-click to unbind.
Mouse buttons can't be used. In Baganator, the icons can be moved under its icon-corner settings.

## Commands

| Command | Effect |
|---|---|
| `/bplan` | Open the BagPlanner window |
| `/bplan vendor` · `disenchant` · `bank` · `plan` | Open it on that tab |
| `/bplan plan apply` | Apply the Auto-plan without opening the window |
| `/bplan plan undo` | Undo the last Apply |
| `/bplan settings` | Open the settings |
| `/bplan sell` · `deposit` · `mail` | Sell, deposit or mail the marked items now (at a vendor, bank or mailbox) |
| `/bplan mailto Name` | Set your enchanter on this realm (`none` clears it) |
| `/bplan prune` | Remove marks for items you no longer have (open your bank first, or use `prune force`) |
| `/bplan clear` | Remove every mark |
| `/bplan changelog` | What's new |

## Bugs, feedback and ideas

[Report a bug](https://github.com/MiauwWare/BagPlanner/issues/new?template=bug_report.yml) ·
[Request a feature](https://github.com/MiauwWare/BagPlanner/issues/new?template=feature_request.yml) ·
[Give feedback](https://github.com/MiauwWare/BagPlanner/issues/new?template=feedback.yml)

Please check the [open issues](https://github.com/MiauwWare/BagPlanner/issues) first, and add a 👍 if your
idea is already there.
