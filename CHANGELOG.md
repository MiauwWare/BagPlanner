# BagPlanner

## Unreleased

### New

- **Sell on the auction house.** Mark items with G, then list them all with one button.
  - It looks up every price and lists for 1 silver less than the cheapest. You can choose another amount, or a percentage. Your own listings are never undercut.
  - Nobody is selling it? Then it uses Auctionator's last known price. If there is none, you type a price.
  - Items that would bring too little are skipped, and the list says why. Right-click one to list it anyway, set your own price, or send it to the vendor.
  - The game allows one auction per click: keep clicking, or scroll the mouse wheel over the button.
  - If you already use G for another BagPlanner mark, choose a key on the *Auction house* settings page.
  - Where: hover an item in your bags and press G. At the auction house, open the *Auctions* tab (`/bplan auction`).
- **Mail it to your auction character.** One click sends everything you marked for the auction house.
  - The items are marked again when that character takes them out of the mail, ready to be listed.
  - Where: type the name on the *Auction house* settings page, or `/bplan ahto Name`. Then open a mailbox and the Send Mail tab.
- **Auto-plan picks items for the auction house.** Anything that earns enough there gets its own group in the plan.
  - Enough is what you set in the rules: at least 200% of what a vendor pays, and a minimum profit if you want one.
  - Untick *Mark them for the auction house* to only keep those items, like before.
  - Untick *Sell to vendors* to keep everything that would go to a vendor.
  - Where: the *Rules* button on the *Auto-plan* tab.
- **Other addons can mark items for you.** What you plan there is sold, listed or disenchanted here.
  - The item's tooltip says which addon marked it. Right-click it in the BagPlanner window to unmark it.
  - Your own marks are never changed by another addon.

### Fixed

- **Auto-plan leaves your own marks alone again.** In v1.9.0-beta1 it could change them, for example from bank to sell.
  - Did you use Auto-plan in that version? Look over your marks before you visit a vendor.

## v1.8.1 (2026-12-30)

### Improved

- **A new What's new window.** It shows the changes at a glance and opens by itself after an update.
  - Click a line to read more about it.
  - The "All versions" button takes you to the notes of any earlier version.
  - It is now on for everyone. To turn it off, untick "Show this after an update" at the bottom of the window. It then stays off.

### Fixed

- **Searching in the game's options.** No more error that blames BagPlanner for a blocked action.
  - It showed up when the search in Esc > Options also found the game's Discord setting.

## v1.8.0 (2026-12-20)

### New

- **Leave an item out of Auto-plan for a while.** Not just forever: right-click an item on the *Auto-plan* tab.
  - **Skip for now:** just this item, until you log out (or simply untick it).
  - **Keep this one:** just this item (this stack), on this character, until you plan it again.
  - **Always keep:** every copy, on all your characters (your keep list, as before).
  - Auto-plan's mark on the item is removed right away, so it can't be sold by accident. **Plan it again** brings it back.
- **Undo.** Changed your mind after clicking *Apply*? The new **Undo** button takes it back.
  - `/bplan plan undo` does the same for the last Apply.
- **Materials your professions use are kept.** Open each of your profession windows once, and Auto-plan knows what you need.
  - It keeps the thread, cloth, herbs and other materials your recipes need.
  - Materials your other characters on the realm use are kept too, so you can mail them over.
- **Items you can open are kept.** Clams, bags of loot and locked boxes are no longer sold unopened.
- **A minimum auction house profit.** Set how much more an item must earn at the auction house to be kept.
  - This comes on top of the percentage, and counts for the whole stack. Smaller gains are sold or disenchanted instead.
  - Off by default.
  - Where: the gold and silver boxes next to *Worth more from (% of vendor price)* in the rules.
- **A limit for selling at the vendor by itself.** Items worth more than the limit you set wait for you on the Auto-plan tab.
  - This is for when *Auto-plan my bags when I open a vendor* is on: those items aren't sold there.

### Improved

- **The Auto-plan tab is easier to use.** Untick items to leave them out, fold groups, and pick a quality from a menu.
  - **Untick an item to leave it out** of the plan for now. It stays where it is, faded, and Apply skips it.
  - Each group has a checkbox for all of its items, and its header says how many are ticked (*Sell (20 of 23)*).
  - **Every group folds** with a +/- button.
  - In the rules, **pick a quality from a menu** instead of clicking through them.
  - A short **"how it works"** line for your first visit.
- **The Kept group is sorted by reason.** Click a reason to see its items.
  - For example *Possible upgrade (6)* or *Worth more on the auction house (4)*.
- **A note when prices are missing.** The Auto-plan tab now tells you.
  - Prices are missing without Auctionator, before your first scan, or when disenchant planning is off on the character.
- **The auction house cut counts.** An item that would earn less there after the 5% fee is sold instead.

### Fixed

- **Auto-plan now disenchants gear it used to keep.** The auction house price is compared with whatever pays more, a vendor or disenchanting.
  - Gear was kept as soon as the auction house paid 200% of the vendor price, even when disenchanting paid much more.
- **Possible upgrades no longer include lighter armor.** A warrior in mail no longer keeps every cloth or leather piece with a higher item level.

## v1.7.0 (2026-12-19)

### New

- **Auto-plan.** Let BagPlanner plan your bags: what to sell, what to disenchant and what to keep.
  - The tab shows what your rules do with every item in your bags, each with the reason. Click **Apply** and the items are marked; your next vendor visit does the rest.
  - **Rules you can set** (the tab's *Rules* button, or the new *Auto-plan* page of the settings): junk, gear (sold or disenchanted, whichever earns more, up to Rare), materials and other items (sold unless the auction house pays at least 200% of the vendor price), consumables and recipes (off by default).
  - **What you want to keep stays kept:** items you marked yourself, items in an equipment set, possible upgrades, quest items, your hearthstone and profession tools, and anything on your **keep list**. Right-click an item on the tab to always keep it.
  - **Auto-plan cleans up after itself.** Change a rule and Apply again: its old marks that no longer fit are removed. Remove one of its marks yourself and it leaves that item alone.
  - Fully hands-off: turn on *Auto-plan my bags when I open a vendor*.
  - Where: the new *Auto-plan* tab of the BagPlanner window, or `/bplan plan`.

### Improved

- **Advice for soulbound items on your other characters.** They now say *Best: Vendor (soulbound)*.
  - This is for weapons and armor in your bags with *Tradable items only* (the default on characters that don't know Enchanting): that character can't disenchant them or mail them to your enchanter.
  - Auto-plan marks those for sale. The disenchant key and the breakdown still skip them.

## v1.6.3 (2026-12-13)

### Improved

- **Marked items you can still trade.** At the vendor, a popup now asks you about each one instead of just skipping it.
  - These are items you can still trade with your group (loot trade timer).
  - **Sell** sells it, **Keep** leaves it marked for later.
  - Don't want to be asked? Turn on *Sell tradeable items without asking* on the *Vendoring* page of the settings, and they are sold like any other marked item.
  - Items you can still return for a refund are still never sold automatically.

## v1.6.2 (2026-12-13)

### Fixed

- **The mail button no longer covers the mail tabs.** The **mail to your disenchanter** button is smaller.
  - It is below the mail window, and covered the Inbox / Send Mail tabs.
  - A long name is shortened; hover the button to see it in full.

## v1.6.1 (2026-12-11)

### Fixed

- **WoW Forever names with a surname.** Mailing to your disenchanter now works with them.
  - The space between the first name and the surname was removed when you typed the name, so the mail went nowhere.
  - Type the full name, e.g. `/bplan mailto Vystery Smith`. If you set your disenchanter in 1.6.0, BagPlanner asks you once at login to set it again.
- **Characters with the same first name.** Your own characters that share one are now told apart.
  - Mailing to the character you are playing is refused again.
  - Items mailed between two characters with the same first name are marked for disenchanting when they arrive.

## v1.6.0 (2026-12-11)

### New

- **Mail your disenchanting to your enchanter.** On a character that can't disenchant, mark items to mail to the one that can.
  - Mark them with the disenchant key (default `X`).
  - Type your disenchanter's name on the *Disenchanting* page of the settings, or with `/bplan mailto Name`. It is saved per realm, for all your characters there.
  - At a mailbox, open the **Send Mail** tab and click the button below the mail window (or the button on the Disenchanting tab, or type `/bplan mail`). Every marked item that can be mailed goes out, up to 12 per mail, and its mark is removed.
  - When your disenchanter takes them out of the mail, they are **marked for disenchanting** there by themselves, ready for the Disenchanting tab's one-click button.

### Improved

- **Disenchant planning has three choices.** Pick *All items*, *Tradable items only* or *Off* per character, instead of on/off.
  - With *Tradable items only*, the vendor-or-disenchant advice and the breakdown only show on items this character can mail (not soulbound), and soulbound items can't be marked: perfect for seeing what is worth sending to your enchanter.
  - Characters that know Enchanting start on *All items*, all your other characters on *Tradable items only*. Pick *Off* to hide it all.

## v1.5.0 (2026-12-10)

### New

- **Bank planning.** Mark items for the bank, and they are put in by themselves the next time you open it.
  - Hover an item in your bags and press the bank key (default `N`). It gets a purse icon in your bags and in Baganator. Once it is in the bank, its mark is removed.
  - Items you mark while your bank is open go in right away.
  - Marked items go into your character's own bank (on Retail: not the warband bank), onto a matching stack where they fit.
  - If your bank is full, the items stay in your bags, still marked, and you get a chat note.
  - Marking an item for the bank removes its mark for sale or for disenchanting, and the other way around.
  - If `N` is already one of your BagPlanner keys, the bank key starts unbound: pick one in the settings.
- **Banking tab.** It shows every item marked for the bank in the BagPlanner window.
  - It has a **Deposit** button for when auto-deposit is off. `/bplan deposit` does the same at the bank.
  - Where: Alt-click the minimap button, or `/bplan bank`.

### Improved

- **The settings are split into pages.** *Vendoring*, *Disenchanting* and *Banking* each have their own.
  - They are below the BagPlanner page in the AddOns list. The general options stay on the BagPlanner page.
  - The Options search box still finds every option.
- **Room for the tabs.** The BagPlanner window grows a little wider when its tabs need it.

## v1.4.1 (2026-12-07)

### Fixed

- **Disenchant advice on every item tooltip.** It no longer shows only on items in your bags and quest rewards.
  - This goes for the disenchant breakdown and the vendor-or-disenchant advice.
  - They now also show in the trade window (yours and the other player's items), profession windows, the loot window, mail, merchants, your equipped items, chat links and more.

## v1.4.0 (2026-12-06)

### Improved

- **`/bplan` opens the BagPlanner window.** Use `/bplan settings` to open the settings.

## v1.3.1 (2026-12-05)

### Improved

- **Disenchant advice on quest rewards.** See which reward is worth more before you pick one.
  - Quest rewards now show the disenchant breakdown and the vendor-or-disenchant advice too, in the quest giver window and in your quest log.

## v1.3.0 (2026-12-05)

**VendorPlanner is now BagPlanner**, since it plans more than vendor trips.

### New

- **Disenchant planning.** For enchanters: mark items for disenchanting, just like you mark them for sale.
  - Hover an item in your bags and press the disenchant key (default `X`). It gets the Disenchant icon in your bags and in Baganator.
  - Marking an item for disenchanting removes its mark for sale, and the other way around.
  - On by default for characters that know Enchanting; turn it on or off per character in the settings.
- **Vendor or disenchant?** Disenchantable items in your bags get a tooltip line saying which earns more.
  - Disenchant values come from Auctionator's latest auction house scan.
- **What does it disenchant into?** The tooltip lists the materials an item can give, and what they are worth.
  - For disenchantable items in your bags: how many of each material, the chance of each, what each is worth on average, and the expected disenchant value.
  - Needs Auctionator.
- **Disenchanting tab.** It shows every marked item with its estimated disenchant value.
  - Its button disenchants them one per click and shows which item is next.
  - Items that turn out not to be disenchantable (or need a higher Enchanting skill) are skipped with a chat note and stay marked.
  - Once you have used the Disenchanting tab, the BagPlanner window closes when combat starts and comes back afterwards.
  - Where: Ctrl-click the minimap button, or `/bplan disenchant`.

### Improved

- **New name, new command.** Type `/bplan` (or `/bagplanner`); `/vplan` is gone.
  - Your marks and settings come along by themselves.
  - A small *VendorPlanner (now BagPlanner)* entry stays in your AddOns list to keep the old data loadable: leave it enabled.
- **One BagPlanner window.** It has a **Vendoring** and a **Disenchanting** tab, each showing how many items are marked.
  - Left-click the minimap button to open it on the tab you used last.
- **A fresh, modern look.** The BagPlanner and What's new windows have been restyled.
- **`/bplan prune` and `/bplan clear`.** They now include disenchant marks.

### Removed

- **List in chat.** The button in the settings and the `list` slash command are gone.
  - The BagPlanner window shows every marked item (`/bplan window`).

## v1.2.0 (2026-12-02)

### New

- **Retail support.** VendorPlanner now works on Retail as well as WoW Forever, from the same download.
  - Marked items in your reagent bag are sold too.
  - The coin icon also shows in Retail's combined bags view.

### Fixed

- **Marks on items in your bank.** `/vplan prune` at the bank no longer removes them from your bank tabs.
- **Items the vendor asks you to confirm.** They are no longer sent to the vendor over and over.
  - These are items that are still refundable or still tradeable. They stay marked and you get a chat note.

## v1.1.0 (2026-12-02)

### New

- **Minimap button.** Left-click opens the sell list, right-click opens the settings.
  - Shift-click shows what's new, drag to move it.
  - Can be hidden in the settings.
- **Sell list window.** It shows every marked item with its icon, stack size and vendor value, plus the total.
  - Resize it vertically; it remembers its size and position.
  - Hover an item for its tooltip. Right-click it (or press your key while hovering) to remove it from the list.
  - Where: left-click the minimap button, or `/vplan window`.
- **What's new window.** It shows the changes of this and every earlier version.
  - After an update you get one chat line. Turn on "Show what's new after an update" to have the window open by itself instead.
  - Where: `/vplan changelog`, Shift-click the minimap button, or the settings.

### Fixed

- **Selling many marked items at once.** This no longer leaves some behind.
  - Items the vendor did not take are retried until everything marked is sold.
- **Marking an item is smoother.** The small hitch is gone, most noticeable with Baganator's category view.

## v1.0.0 (2026-12-01)

First release. Made with love by Miauwware.

### New

- **Mark items for sale.** Hover an item in your bags and press the keybind.
  - The key is `V` by default (for Vendor), and only active while hovering a bag item.
  - Marks are per item / per stack and survive reloads and restarts.
- **Sold by themselves.** Marked items are sold automatically at the next vendor, then forgotten.
- **Coin icon.** You see it on marked items in the default bags and in Baganator.
- **Searchable options.** You find them under Esc > Options > AddOns > VendorPlanner.
