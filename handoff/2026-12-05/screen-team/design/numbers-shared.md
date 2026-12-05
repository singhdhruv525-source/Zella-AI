# Shared findings: AI and phone > Numbers > Orders and moves (PRs #401, #602, #603 change the same page)

All three PRs edit `admin/ProviderOrders.jsx` and `admin/numberOrders.js`. These apply to whichever lands first; the
others must not undo them. Shots: `scratchpad/r169/shots/r1-*`, `r2-*`, `r3-*` (real app CSS, stubbed, 2x).

- **N1 Counts disagree with the lists (UX-1).** The page head says "2 numbers, 2 active" and the chip "All 2" above
  "No numbers yet." (`r1-numbers-off-1280.png`), and the "Orders and moves 0" chip sits above an Orders table that
  lists an order (`r3-orders-off-360.png`). Find which read is wrong (page or stand-in); a count and its list come
  from the same read, and a failed list read is the error state, never "No numbers yet". Re-shoot with rows.
- **N2 Two "Ask to buy a number" buttons on one screen (UX-7).** Page head primary and the "Buy and release numbers"
  card header both have it (`r2-cancel-dialog-off-1280.png`, `r3-orders-off-360.png`). Keep the page-head one (the
  primary) and drop the card's; the card keeps "Ask to release a number" as its only header action.
- **N3 The Orders table hides Status at 360 (UX-21, UX-14).** Status, Asked by, Decided and the row action are off
  screen in a sideways scroll (`r3-orders-off-360.png`), and Status is exactly what #602 and #603 change. Use the
  phone card table (`owner-table owner-table--cards`, `data-label` on every cell, the action full width under the
  facts, as in `design/R8.md`).
- **N4 Internal switch name in people-facing text** ("(number_orders_enabled)" in the "Number ordering is off" note
  and the tooltip). Owner-reviewer 401 M2. Say where the switch is and link to AI and phone > Switches.
- **N5 Focus ring on the reason / typed confirm field is red**, reads as an error (shared ReasonConfirm; same as
  `design/697.md` should 4). Use the theme's focus ring (`--zella-focus`).
- **N6 "Not built yet" texting note above every view** of Numbers. It is about texting registration, not numbers; it
  pushes the list down on every visit. Move it into the Numbers view only, collapsed to one line with a link (owner
  SHOULD). Should, not must.


> Correction (5 Dec 2026, after main's theme answer): the coral focus ring is the default Zella Voice theme's `--zella-focus` (rgba(255,79,46,.45)), distinct from danger #B8263F. It is not an error ring. The focus-ring item above is withdrawn; whether coral reads too close to an error is a theme question for main.
