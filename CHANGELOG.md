# VendorPlanner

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
