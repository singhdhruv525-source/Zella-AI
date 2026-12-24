# 23 Dec 2026: a flagged caller waits for a person, and a fast call list (REQ-MC-13; ARCHITECTURE 18.4b)

- Two pending files, nothing applied: `zella_spam_hold.sql` and `zella_calls_view_fast.sql`. No decision was needed: REQ-MC-13 and D-235 say it.
- **Lesson:** a call starts contact in more places than its callback. The lead it makes gets its own callback, without a call id, and a welcome
  text, lead follow ups and a win back message. A new automatic message to a lead belongs in `zella_task_spam_hold`.
- **Lesson:** the spam check runs after the trigger that makes the callback, so stopping only what is made next misses the first one.
- **Lesson:** a phone number isn't a person (D-235). What is held is what the flagged call caused, not everything on its number.
- **Lesson:** an access function in a view's `where` or columns runs for every row. Ask it over the person's own memberships in an
  `array(select ...)`, which runs once. The comparison suite caught a suspended member who is a platform owner only after that person was added.
- **Known limits:** when the spam check itself fails, the call isn't flagged and is handled as an ordinary one (as before). A callback whose AI tries
  were used up and that staff move to a new time while it is held gets a "new sequence" line in the audit log, but no automatic call.
