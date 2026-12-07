# BagPlanner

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
