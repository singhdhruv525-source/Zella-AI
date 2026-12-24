# 23 Dec 2026: Calls is one screen, a list and the open call (D-367; ARCHITECTURE 18.4b)

- Replaces the tabbed page and the call as its own page (`2026-12-23-crm-calls.md`). Nothing is deployed or applied.
- Two pending files: `zella_call_mark_spam.sql` (new) and `zella_calls_search_page.sql` (now also Outgoing). The page works without both.
- **Known gap (REQ-MC-13):** the automatic spam check cancels a callback only for a blocked or restricted call. One that is only flagged keeps
  its automatic callback until a person marks it as spam. The page doesn't claim otherwise. Closed by `zella_spam_hold.sql` once applied
  (`2026-12-23-calls-spam-hold-and-speed.md`).
- **Known gap:** the voice provider's end of call report has a time for each line (`secondsFromStart`), but only the plain text is saved, so a
  transcript has no times. It needs the report's reader and `zella_record_inbound_call` to keep the lines, with the same masking and retention.
- **Lesson:** `zella_calls_page` goes over every call to count (`total`, `missed_open`), about 1.8 s for 20,000. Never call it for a badge that is
  read every minute. The time is `calls_view` asking who may read, again for each row; a trial of the view asking once per business read the same
  20,000 rows in 5 ms on the test copy. Built since: `zella_calls_view_fast.sql`.
- **Lesson:** a missed call from a number that already has an open callback shares it, on its latest call. Marking one call as spam therefore
  cancels that shared missed call callback too, but only when it is the same person's: what another customer on the phone, or anybody, asked
  for stays (D-235; the audit found the first version canceled them all).
- **Lesson:** an outgoing call has our own number in `from_number`. Who to call back is `otherNumber` in `web/src/calls/callWords.js`.
