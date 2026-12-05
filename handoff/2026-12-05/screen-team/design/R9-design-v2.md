# R9 design v2: Closed days, read only, on the admin AI receptionist tab (D-163)

Replaces `design/R9.md`. On the CURRENT `docs/DESIGN_SYSTEM.md` (origin/main) and conduct 14, 28; checked against
`design/rules-check-admin-patterns.md`. Words: `ux/R9-words.md` FINAL (writer). Built from real components only.

## Mock-up build (conduct 28)
The real admin business page, AI receptionist tab, inside the admin shell (sidebar, top bar, phone bottom bar), TopTabs
band and PillTabs from the app (AI receptionist selected), default look, data from a stand-in through the tab's hooks,
states by scenario (`?scenario=`), no controls bar.

## The card
`Card` (business/shared.jsx) "Closed days", directly after the Opening hours facts. No header action (admins can't
change closed days).
- The writer's line that the business sets these in its app (with the path) as the neutral info note (A8) at the top
  of the card (owner-reviewer recheck).
- Time zone: one `.op-muted` line, `formatTimeZone` ("Central Time (Chicago)").
- Locations: when a location has its own closed days, the neutral info note (A8) with an `.owner-link-button` "See
  Locations" (opens the Locations tab).
- `Filters` row: one `Toggle` chip "Show past" (`aria-pressed`).
- `DataTable` with `cards` (no `onRow`, nothing to open; no `col-actions` column at all):
  1. "Dates": "Dec 24 to Dec 26" (`formatDate`), `.owner-table-secondary` weekday and length.
  2. "Kind": plain text "Closed all day" or "Special hours" (a kind, not a state: no dot); special hours list each
     range on its own line in the 12-hour clock ("9:00 AM to 12:00 PM").
  3. "Label": text, or `EmptyValue`.
  4. "Added by": the member's role word; `.owner-table-secondary` the date added (`formatDateTime`).
  5. "Status" only when relevant: `DotText` "Closed today" (danger) or "Coming up" (neutral) or "Past" (neutral).
- `Pager` under the table when more than 25.
- States: loading (the table's loading line or skeleton rows), read failed (the `DataTable` error words + the card's
  Try again), empty (`op-empty` with the writer's line on where the business adds them).
- Page header: when the business is closed today, a status chip "Closed today" in the TopTabs band's chip line (P4).

## Phone (under 600px)
`DataTable cards`: Dates as the card title, kind and ranges under it, labelled facts; Show past chip in the Filters row
(folds behind "Filters" only if more filters exist). UXKIN: calendar "out of office" lists (date range as the title,
details under). 44px for the chip and the link.

## (B) CRM hours page
The D-157 overlap refusal in words only (CRM, D-148): the CRM's existing error banner on the hours form shows the writer's sentence naming the
clashing entry and "Nothing was saved."; values kept; focus to the error.
