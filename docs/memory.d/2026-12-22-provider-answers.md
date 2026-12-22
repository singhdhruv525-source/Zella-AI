# Calls, social replies and provider versions (22 Dec 2026)

Audit fixes, built and tested locally only: nothing was applied, deployed, published, sent or dialled.

- **N1, calls and social replies with no answer.** A call whose answer was lost counted as failed and was dialled again.
  Each call is now written down first and looked up by our own id, then handed to a person (`sql/zella_send_unknown.sql`,
  built, not applied). **Found on the way:** Vapi's current reference shows no `metadata` on a call, in or out, only a
  `name` and the assistant overrides' `metadata`. We relied on the call's own to match its report, so both documented
  places are now written and read. **Open:** no real Vapi call has proved that `name` comes back in the list; no admin
  screen resolves held texts, emails and follow up calls (the functions exist). **Lesson:** "not found" is only proof when
  the provider says how soon a new record is listed.
