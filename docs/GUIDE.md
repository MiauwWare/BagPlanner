# BagPlanner guide

How everything works in the current version. For what changed when, see [What's new](../CHANGELOG.md).

- [Marking items](#marking-items)
- [The BagPlanner window](#the-bagplanner-window)
- [Auto-plan](#auto-plan)
- [Selling on the auction house](#selling-on-the-auction-house)
- [Disenchanting](#disenchanting)
- [Good to know](#good-to-know)
- [Settings](#settings)
- [Commands](#commands)

## Marking items

Open your bags, hover an item and press a key:

| Key | Marks the item… | What happens next |
|---|---|---|
| **V** | for sale (coin icon) | Sold when you open any vendor. |
| **G** | for the auction house (auctioneer icon) | Listed one per click from the Auctions tab, or mailed to your auction character. |
| **X** | for disenchanting (Disenchant icon) | Disenchanted one per click from the Disenchanting tab, or mailed to your enchanter. |
| **N** | for the bank (purse icon) | Put in your bank when you open it. |

Press the key again to unmark. An item has one mark at a time, and its tooltip shows which one. The keys only
work while you hover a bag item outside combat; the rest of the time they do what they normally do.

## The BagPlanner window

Type `/bplan` or left-click the minimap button. It has a tab for each plan:

- **Vendoring:** everything marked for sale and what it is worth.
- **Auctions:** items marked for the auction house, with the button that lists them (more below).
- **Disenchanting:** marked items, with the **Disenchant next** button (more below).
- **Banking:** items marked for the bank, with a **Deposit** button.
- **Auto-plan:** let BagPlanner plan your bags (more below).

Right-click a row to unmark it (on the Auctions and Auto-plan tabs, for more choices). Minimap button: right-click for settings, Ctrl-click for Disenchanting,
Alt-click for Banking, Shift-click for what's new, drag to move it.

## Auto-plan

Open the **Auto-plan** tab (`/bplan plan`). It shows every item in your bags under **Auction house**, **Sell**,
**Disenchant** or **Kept**, each with the reason (hover an item for the details). Untick anything you want to keep this
time, then click **Apply** to mark the rest. Your next vendor visit sells, and the Auctions and Disenchanting tabs do theirs. Changed your mind? **Undo**
takes the last Apply back. Every group folds with its +/- button.

**What it plans by default:**
- Junk (grey items).
- Gear up to Rare: sold, or disenchanted if that earns more.
- Materials (up to Uncommon) and other items (up to Common): sold.
- Anything of this that the auction house pays well for: marked for the auction house instead (see below).

Consumables and recipes are off by default.

**The auction house check:** an item the auction house pays well for is marked for it. "Pays well" means two things, both set in the rules, and both count the auction house's 5% cut:
- **A percentage** (default 200%): the auction price must be at least that much of what the item earns
  otherwise. That is the vendor price, or for gear, whatever pays more: a vendor or disenchanting.
- **A minimum profit** (gold and silver, default none): the auction house must also earn at least that much
  more, for the whole stack. Set it to 50 silver, and a stack that would bring only 20 silver more is sold
  instead of auctioned.

**Turning a part off**, in the rules:
- *Compare with the auction house* off: Auto-plan ignores the auction house.
- *Mark them for the auction house* off: those items are only kept, and you decide.
- *Sell to vendors* off: everything that would go to a vendor is kept.

Soulbound items can't be auctioned, so the check skips them. Without Auctionator, or before your first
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

## Selling on the auction house

Mark items with **G**, or let Auto-plan do it. Then, at the auction house, open the **Auctions** tab (or click the
BagPlanner button below the auction house window):

1. Click **Look up prices**. One click looks up everything.
2. Click **List next** until you are done, or scroll the mouse wheel over the button. The game allows one auction per
   click, for every addon. The gold bar shows which item is next.

**The price of an item**, the first that fits:
- A price you typed: right-click the item and choose *Set my price*.
- The same price as your own listing, if yours is the cheapest.
- A bit less than the cheapest listing of someone else: 1 silver by default. Gear is only compared with the same item
  level and suffix.
- Auctionator's last known price, if nobody is selling it now.
- If there is none either, the button asks you to set a price.

**Skipped items.** Prices change. Just before listing, BagPlanner checks the real price against the same limits Auto-plan
uses (percentage and minimum profit, after the 5% cut). An item that doesn't reach them is skipped and stays marked, and
the list says why. Right-click it to list it anyway, set your own price, look it up again, or mark it for the vendor.

**An auction character.** Does one character do all your selling? Set their name on the *Auction house* settings page, or
with `/bplan ahto Name`. Your other characters can then mail everything they marked: open a mailbox, then **Send Mail**, and
click the button below the mail window. The items are marked again when your auction character takes them out of the mail.

**Good to know:**
- All your marked stacks of the same material go up together, as one auction.
- If the game warns that a price is unusual, the button asks first. Right-click it to say no.
- The undercut and the duration (12, 24 or 48 hours) are on the *Auction house* settings page.
- Soulbound and account-bound items and quest items can't be marked for the auction house.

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
  is no vendor-or-disenchant advice. Auto-plan then plans nothing for the auction house, and keeps the materials
  and other items it can't price.
- **Only the exact item you marked counts.** Mark one of two identical swords, and only that one is sold. A
  stack is one item: split 20 cloth into 10 + 10, mark one, and only that stack is sold.
- **Marks are saved per character** and survive reloads and restarts. Once an item is sold, listed, banked or
  disenchanted, its mark is gone: buying it back won't sell it again.
- **Never sold automatically:** items you can still return for a refund (they stay marked). Items you can
  still trade with your group ask first in a popup, unless you turn on *Sell tradeable items without asking*.
- **Bank:** items go into your character's own bank, onto a matching stack where they fit. If the bank is
  full, they stay marked in your bags.
- **Other addons can mark items too**, if they support BagPlanner. The tooltip then says which addon did it, for example
  "Marked by Purrfit". You unmark it like any other item. Marks you made yourself are never changed by another addon.
  Do you make addons? See [the API](API.md).
- Dragging a marked stack onto another stack loses the mark. `/bplan prune` cleans up marks for items you no
  longer have.
- Lightweight: nothing runs in the background.

## Settings

Esc → Options → AddOns → **BagPlanner** (or `/bplan settings`). Expand it to see one page per plan:
*Vendoring*, *Auction house*, *Disenchanting*, *Banking* and *Auto-plan*. Every option shows up in the Options search box.

To change a key, click its button and press the new key (Alt / Ctrl / Shift work). Right-click to unbind.
Mouse buttons can't be used. In Baganator, the icons can be moved under its icon-corner settings.

## Commands

| Command | Effect |
|---|---|
| `/bplan` | Open the BagPlanner window |
| `/bplan vendor` · `auction` · `disenchant` · `bank` · `plan` | Open it on that tab |
| `/bplan plan apply` | Apply the Auto-plan without opening the window |
| `/bplan plan undo` | Undo the last Apply |
| `/bplan settings` | Open the settings |
| `/bplan sell` · `deposit` · `mail` | Sell, deposit or mail the marked items now (at a vendor, bank or mailbox) |
| `/bplan mailto Name` | Set your enchanter on this realm (`none` clears it) |
| `/bplan ahto Name` | Set your auction character on this realm (`none` clears it) |
| `/bplan prune` | Remove marks for items you no longer have (open your bank first, or use `prune force`) |
| `/bplan clear` | Remove every mark |
| `/bplan changelog` | What's new |
| `/bplan kofi` | Buy me a coffee: shows the link to my Ko-fi page |
