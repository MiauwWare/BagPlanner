# BagPlanner

## v1.8.0 (2026-12-20)

### New

- **Leave an item out of Auto-plan for a while, not just forever.** Right-click an item on the *Auto-plan* tab:
  - **Skip for now:** just this item, until you log out (or simply untick it).
  - **Keep this one:** just this item (this stack), on this character, until you plan it again.
  - **Always keep:** every copy, on all your characters (your keep list, as before).
  - Auto-plan's mark on the item is removed right away, so it can't be sold by accident. **Plan it again** brings it back.
- **Undo.** Changed your mind after clicking *Apply*? The new **Undo** button (or `/bplan plan undo`) takes the last Apply back.
- **Materials your professions use are kept.** Open each of your profession windows once, and Auto-plan keeps the thread, cloth, herbs and other materials your recipes need. Materials your other characters on the realm use are kept too, so you can mail them over.
- **Items you can open are kept:** clams, bags of loot and locked boxes are no longer sold unopened.
- **A minimum auction house profit.** Next to *Worth more from (% of vendor price)*, a new rule with gold and silver boxes: an item is kept for the auction house only when it also earns at least that much more there, for the whole stack. Smaller gains are sold or disenchanted instead. Off by default.
- **A limit for selling at the vendor by itself.** With *Auto-plan my bags when I open a vendor* on, items worth more than the limit you set aren't sold there: they wait for you on the Auto-plan tab.

### Improved

- **The Auto-plan tab is easier to use:**
  - **Untick an item to leave it out** of the plan for now. It stays where it is, faded, and Apply skips it. Each group has a checkbox for all of its items, and its header says how many are ticked (*Sell (20 of 23)*).
  - **Every group folds** with a +/- button.
  - In the rules, **pick a quality from a menu** instead of clicking through them.
  - A short **"how it works"** line for your first visit.
- **The Kept group is sorted by reason**, e.g. *Possible upgrade (6)* or *Worth more on the auction house (4)*: click a reason to see its items.
- **The Auto-plan tab tells you when prices are missing:** without Auctionator, before your first scan, or when disenchant planning is off on the character.
- **The auction house check counts the 5% auction house cut**, so an item that would earn less there after the fee is sold instead.

### Fixed

- **Auto-plan now disenchants gear the auction house check used to keep.** Gear was kept as soon as the auction house paid 200% of the vendor price, even when disenchanting paid much more. The auction house price is now compared with whatever pays more, a vendor or disenchanting.
- **Possible upgrades no longer include lighter armor.** A warrior in mail no longer keeps every cloth or leather piece with a higher item level.

## v1.7.0 (2026-12-19)

### New

- **Auto-plan: let BagPlanner plan your bags for you.** The new *Auto-plan* tab of the BagPlanner window shows what your rules do with every item in your bags: what gets sold, what gets disenchanted, and what is kept, each with the reason. Click **Apply** and the items are marked; your next vendor visit does the rest. Also: `/bplan plan`.
  - **Rules you can set** (the tab's *Rules* button, or the new *Auto-plan* page of the settings): junk, gear (sold or disenchanted, whichever earns more, up to Rare), materials and other items (sold unless the auction house pays at least 200% of the vendor price), consumables and recipes (off by default).
  - **What you want to keep stays kept:** items you marked yourself, items in an equipment set, possible upgrades, quest items, your hearthstone and profession tools, and anything on your **keep list**. Right-click an item on the tab to always keep it.
  - **Auto-plan cleans up after itself.** Change a rule and Apply again: its old marks that no longer fit are removed. Remove one of its marks yourself and it leaves that item alone.
  - Fully hands-off: turn on *Auto-plan my bags when I open a vendor*.

### Improved

- **Soulbound items get advice on your other characters too.** With *Tradable items only* (the default on characters that don't know Enchanting), a soulbound weapon or armor piece in your bags now says *Best: Vendor (soulbound)*: that character can't disenchant it or mail it to your enchanter. Auto-plan marks those for sale. The disenchant key and the breakdown still skip them.

## v1.6.3 (2026-12-13)

### Improved

- **Marked items you can still trade** with your group (loot trade timer) are no longer just skipped at the vendor. BagPlanner now asks you with a popup for each one: **Sell** sells it, **Keep** leaves it marked for later.
  - Don't want to be asked? Turn on *Sell tradeable items without asking* on the *Vendoring* page of the settings, and they are sold like any other marked item.
  - Items you can still return for a refund are still never sold automatically.

## v1.6.2 (2026-12-13)

### Fixed

- The **mail to your disenchanter** button below the mail window is smaller and no longer covers the Inbox / Send Mail tabs. A long name is shortened; hover the button to see it in full.

## v1.6.1 (2026-12-11)

### Fixed

- **WoW Forever names with a surname** now work for mailing to your disenchanter. The space between the first name and the surname was removed when you typed the name, so the mail went nowhere; type the full name, e.g. `/bplan mailto Vystery Smith`. If you set your disenchanter in 1.6.0, BagPlanner asks you once at login to set it again.
- Your own characters that share a first name are now told apart: mailing to the character you are playing is refused again, and items mailed between two characters with the same first name are marked for disenchanting when they arrive.

## v1.6.0 (2026-12-11)

### New

- **Mail your disenchanting to your enchanter.** On a character that can't disenchant, items you mark with the disenchant key (default `X`) are now for mailing to the character that disenchants for you.
  - Type your disenchanter's name on the *Disenchanting* page of the settings, or with `/bplan mailto Name`. It is saved per realm, for all your characters there.
  - At a mailbox, open the **Send Mail** tab and click the button below the mail window (or the button on the Disenchanting tab, or type `/bplan mail`). Every marked item that can be mailed goes out, up to 12 per mail, and its mark is removed.
  - When your disenchanter takes them out of the mail, they are **marked for disenchanting** there by themselves, ready for the Disenchanting tab's one-click button.

### Improved

- **Disenchant planning has three choices** per character instead of on/off: *All items*, *Tradable items only* or *Off*. With *Tradable items only*, the vendor-or-disenchant advice and the breakdown only show on items this character can mail (not soulbound), and soulbound items can't be marked: perfect for seeing what is worth sending to your enchanter.
  - Characters that know Enchanting start on *All items*, all your other characters on *Tradable items only*. Pick *Off* to hide it all.

## v1.5.0 (2026-12-10)

### New

- **Bank planning.** Hover an item in your bags and press the bank key (default `N`) to mark it for the bank. It gets a purse icon in your bags and in Baganator. The next time you open your bank, every marked item is put in by itself, and its mark is removed.
  - Items you mark while your bank is open go in right away.
  - Marked items go into your character's own bank (on Retail: not the warband bank), onto a matching stack where they fit.
  - If your bank is full, the items stay in your bags, still marked, and you get a chat note.
  - **Banking tab** in the BagPlanner window (Alt-click the minimap button, or `/bplan bank`): every item marked for the bank, with a **Deposit** button for when auto-deposit is off. `/bplan deposit` does the same at the bank.
  - Marking an item for the bank removes its mark for sale or for disenchanting, and the other way around.
  - If `N` is already one of your BagPlanner keys, the bank key starts unbound: pick one in the settings.

### Improved

- **The settings are split into pages.** The general options stay on the BagPlanner page; *Vendoring*, *Disenchanting* and *Banking* each have their own page below it in the AddOns list. The Options search box still finds every option.
- The BagPlanner window grows a little wider when its tabs need the room.

## v1.4.1 (2026-12-07)

### Fixed

- The disenchant breakdown and the vendor-or-disenchant advice now show on **every** item tooltip, not only on items in your bags and quest rewards: the trade window (yours and the other player's items), profession windows, the loot window, mail, merchants, your equipped items, chat links and more.

## v1.4.0 (2026-12-06)

### Improved

- `/bplan` now opens the **BagPlanner window**. Use `/bplan settings` to open the settings.

## v1.3.1 (2026-12-05)

### Improved

- **Quest rewards** now show the disenchant breakdown and the vendor-or-disenchant advice too, in the quest giver window and in your quest log, so you can see which reward is worth more before you pick one.

## v1.3.0 (2026-12-05)

**VendorPlanner is now BagPlanner**, since it plans more than vendor trips. Your marks and settings come along by themselves. The slash command is now `/bplan` (or `/bagplanner`); `/vplan` is gone. A small *VendorPlanner (now BagPlanner)* entry stays in your AddOns list to keep the old data loadable: leave it enabled.

### New

- **Disenchant planning** for enchanters. On by default for characters that know Enchanting; turn it on or off per character in the settings.
  - Hover an item in your bags and press the disenchant key (default `X`) to mark it for disenchanting. It gets the Disenchant icon in your bags and in Baganator. Marking an item for disenchanting removes its mark for sale, and the other way around.
  - **Vendor or disenchant?** Disenchantable items in your bags get a tooltip line saying which earns more. Disenchant values come from Auctionator's latest auction house scan.
  - **What does it disenchant into?** The tooltip of a disenchantable item in your bags lists the materials it can give, how many, the chance of each, what each is worth on average, and the expected disenchant value. Needs Auctionator.
  - **Disenchanting tab** (Ctrl-click the minimap button, or `/bplan disenchant`): every marked item with its estimated disenchant value. Its button disenchants them one per click and shows which item is next.
  - Items that turn out not to be disenchantable (or need a higher Enchanting skill) are skipped with a chat note and stay marked.
  - Once you have used the Disenchanting tab, the BagPlanner window closes when combat starts and comes back afterwards.

### Improved

- **One BagPlanner window** with a **Vendoring** and a **Disenchanting** tab, each showing how many items are marked. Left-click the minimap button to open it on the tab you used last.
- The BagPlanner and What's new windows have a fresh, modern look.
- `/bplan prune` and `/bplan clear` now include disenchant marks.

### Removed

- The *List in chat* button in the settings and the `list` slash command. The BagPlanner window shows every marked item (`/bplan window`).

## v1.2.0 (2026-12-02)

### New

- **Retail support.** VendorPlanner now works on Retail as well as WoW Forever, from the same download.
  - Marked items in your reagent bag are sold too.
  - The coin icon also shows in Retail's combined bags view.

### Fixed

- `/vplan prune` at the bank no longer removes marks from items stored in your bank tabs.
- Items the vendor would ask you to confirm (still refundable or still tradeable) are no longer sent to the vendor over and over. They stay marked and you get a chat note.

## v1.1.0 (2026-12-02)

### New

- **Minimap button**: left-click opens the sell list, right-click opens the settings, Shift-click shows what's new, drag to move it. Can be hidden in the settings.
- **Sell list window** (left-click the minimap button or `/vplan window`): every marked item with its icon, stack size and vendor value, plus the total.
  - Resize it vertically; it remembers its size and position.
  - Hover an item for its tooltip. Right-click it (or press your key while hovering) to remove it from the list.
- **What's new window** (`/vplan changelog`, Shift-click the minimap button, or the settings): the changes of this and every earlier version.
  - After an update you get one chat line. Turn on "Show what's new after an update" to have the window open by itself instead.

### Fixed

- Selling many marked items at once no longer leaves some behind: items the vendor did not take are retried until everything marked is sold.
- Removed the small hitch when marking an item, most noticeable with Baganator's category view.

## v1.0.0 (2026-12-01)

- First release.
- Hover an item in your bags and press the keybind (default `V`, for Vendor; only active while hovering a bag item) to mark it for sale.
- Marked items are sold automatically at the next vendor, then forgotten.
- Marks are per item / per stack and survive reloads and restarts.
- Searchable options under Esc > Options > AddOns > VendorPlanner.
- Coin icon on marked items in the default bags and in Baganator.

Made with love by Miauwware.
