# The Staff page (24 Dec 2026; D-383)

- Built on `claude/crm-staff`, not deployed: `web/src/staff/`, `sql/zella_staff_page.sql` (not applied). It replaces the old Team page, Team access and the on call
  panel; Settings leads to it.
- **Lesson, design:** two looks were drawn before opening the UI Kit's own Users page, which the owner had to point out. For a page the kit has, start from the kit's.
- **Lesson, privacy:** hiding a field on the screen isn't enough. The reason for time off was readable by every member through the table, was sent to the whole team, and
  went into the notes of the appointments it moved. Check the policy, the notifications and every copy, not only the page.
- **Found on the way:** `docs/PRODUCT.md` said skills and time off were built; skills never were, and time off had no screen.
- **Open:** a member can still block time for anyone in the Calendar without approval (`blocked_times` policies); invitation emails are off, so an invitation made here is saved, not
  emailed. No real invitation was sent.
- **Lesson, boxes:** the owner had said it for the tabs and for the Clients page, and it was still built with a frame around every section. No frame around anything that isn't
  pressed or typed in: heading, content, space (`web/src/staff/parts.jsx`, Card).
- Reviews of #1011: a payment stop also closes a panel that is open; the owner's, an Admin's and one's own place are kept by the database, linked or not; and a place can't be given to somebody else first (the audit found that way round); reasons copied to calendar
  blocks before this file are taken off them (none existed in production on 24 Dec 2026).
