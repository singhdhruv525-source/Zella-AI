# The CRM's common base, first slice (22 Dec 2026)

- Built on `claude/crm-base-build`, not pushed, not deployed: the six group menu, the kit header and sidebar, Customize
  with the 17 themes, and Home (D-352, D-353, D-357 to D-360; ARCHITECTURE §18.4b, DESIGN_SYSTEM §12). No SQL. Proved with
  local tests and a browser with a made up session; not on staging.
- Next: the other pages, one item at a time (Calls, Messages, Customers, Tasks, Schedule, Ava, Automations, Reports,
  Money, Team, Settings); each page's link row becomes real tabs when it is rebuilt.
- Moved, not removed: Tell callers, Add lead, New booking and the walk in are in Home's More actions and the search (Add
  lead also on Leads, New booking on Calendar). The receptionist card's test call is on Home and in the search.
- Lesson: saving anything to the sign in account's metadata makes the sign in library announce a new session. The CRM
  used to redraw its whole workspace then (folding the sidebar lost a half typed form). `lib/keepSession.js` stops that;
  the admin dashboard doesn't have the problem (it reacts only to signing out; checked in a browser with made up answers).
- Lesson: a theme test on tokens isn't enough. A stylesheet's own alias of the primary color (`--zs-accent`) had fixed
  white text; the test now follows aliases.
- Dark mode stays hidden (`DARK_READY`); what was and wasn't checked is in DESIGN_SYSTEM §12.
- After review (22 Dec 2026): Home is shorter. The usage rings are rows in the receptionist's card, the open work counts are
  in the record cards, new leads and spam are in "Also today", revenue and reviews share one row. Customize records moved
  under Settings.
- Lesson: made up answers hide a refused read. Home read `business_hours` straight from the table, which the browser may
  not; only the local stand in over the isolated database showed it. Try each new page against that stand in.
- The browser scripts in `tests/browser` follow the new menu. The stand in only trusts pages served on port 5199: on
  another port every count reads as "couldn't check".
- Fixed: the record cards on Home read 12 records for two types together, so one busy type could make the other say "No
  open ..." under a count of five. Each type is now read on its own (`openRecords`).
- Found, not fixed: when the sign in token is refreshed (about hourly), `useMfaGate` starts again and the CRM redraws, so
  a half typed form is lost. Main does the same. On signup, one failed status read at that moment replaces the step.
- D-356 is used on another branch that isn't merged.
