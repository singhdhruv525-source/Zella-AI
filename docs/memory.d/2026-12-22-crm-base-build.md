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
  the admin dashboard wasn't checked for the same thing.
- Lesson: a theme test on tokens isn't enough. A stylesheet's own alias of the primary color (`--zs-accent`) had fixed
  white text; the test now follows aliases.
- Dark mode stays hidden (`DARK_READY`); what was and wasn't checked is in DESIGN_SYSTEM §12.
- D-356 is used on another branch that isn't merged.
