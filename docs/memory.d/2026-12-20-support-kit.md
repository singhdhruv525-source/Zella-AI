# Support page in the UI Kit (20 Dec 2026)

- Built from the approved mock-up on `claude/support-kit`: `web/src/SupportTickets.jsx` plus `web/src/admin/supportKit/`
  (TicketView, NewTicket, SupportAccess, supportWords, io). Kept: status tabs with Waiting too long, the phone swipe list
  with 5 second Undo and the keyed write queue, pull to refresh, statusReset, notes, reply times, the business link,
  `supportLabels` and `readTickets`. The sql file names and the assignee's raw user id are gone from the screen.
- Owner's answers: (1) support access from an open ticket, using the applied `zella_support_access_open/read/close`.
  They are granted to `authenticated` and check `support.manage`, two step sign in and the grant themselves (read only
  in production, 20 Dec 2026), so the page calls them as the signed in admin: no edge action was needed. Recordings
  never. The grant is remembered in the browser tab only (`zella_support_access_list` is for the business's owners).
  (2) Categories: stable keys `calls`, `texts_email`, `calendar`, `billing`, `setup`, `account`, `other`; the edge
  function refuses others with words (`tickets.ts`); `sql/zella_support_ticket_categories.sql` (deploy key
  202612201800) adds the validated check, and refuses, changing nothing, if a ticket has a category outside the list,
  because a NOT VALID check would still block every later change to that ticket. Production has no tickets.
  (3) A reply waits 10 seconds with Undo in the app's store of waiting changes: leaving the page keeps the Undo and
  never sends early; closing the tab sends it with a keepalive request; Undo or a failed send puts the words back.
- Owner, 20 Dec 2026, "Mask numbers there too": even inside an open grant a customer's phone shows only its last 4
  digits. Enforced in the database: `sql/zella_support_access_mask.sql` (key 202612201810, built, not applied) makes
  `zella_support_access_read` return the phone through `zella_admin_mask` (md5 `5cbb085c…` to `779b9cf0…`, the old one
  archived, exact rollback, `tests/support_access_mask/run.sh`). The page shows the number as returned. Until the file is
  applied, production still returns full numbers inside a grant. Call transcripts are free text and are not masked by it.
- Follow up: dead `.st-*` rules remain in `OwnerPages.css`, `components.css`, `admin-polish.css`, `phone-nav.css`.
