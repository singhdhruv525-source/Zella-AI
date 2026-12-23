# Calls, social replies and provider versions (22 Dec 2026)

Audit fixes, built and tested locally only: nothing was applied, deployed, published, sent or dialled.

- **N1, calls and social replies with no answer.** A call whose answer was lost counted as failed and was dialled again.
  Each call is now written down first and looked up by our own id, then handed to a person (`sql/zella_send_unknown.sql`,
  built, not applied). **Found on the way:** Vapi's current reference shows no `metadata` on a call, in or out, only a
  `name` and the assistant overrides' `metadata`. We relied on the call's own to match its report, so both documented
  places are now written and read. **Open:** no real Vapi call has proved that `name` comes back in the list; no admin
  screen resolves held texts, emails and follow up calls (the functions exist). **Lesson:** "not found" is only proof when
  the provider says how soon a new record is listed.
- **MS1, Outlook connections would have stopped after about 90 days.** Microsoft's new refresh token was thrown away on every
  use. It is now kept, swapped in only over the one we sent (`sql/zella_oauth_token_rotation.sql`, built, not applied).
  Microsoft's rules were read through a search of learn.microsoft.com, not the page itself (this environment can't open
  it). **Open:** no real Microsoft account has proved the round trip. **Lesson:** a token answer has two tokens in it.
- **M1, Meta's Graph API v21.0 ends on 21 January 2027.** The version was written in four places; it is now one constant,
  v25.0. Why not a newer one: v26.0 and v27.0 exist (29 July and 4 November 2026), v25.0 is the newest the Messenger
  changelog names and it lasts until 29 July 2028. What the changelogs say between v22.0 and v25.0 that is near us, none
  of which touches a field or call we use: page recommendations gone (v22.0), Messenger lead forms can't be made through the
  API and `message_templates` answers a bad page cursor with 131059 (v24.0), `metadata=1` ignored (v25.0). From 27 October
  2026 Meta also dropped `ids=`, `date_format`, `pretty` and `debug` for every version; we use none. **Read through search
  results, not the changelog pages themselves** (this environment can't open developers.facebook.com, and nothing was
  found for v23.0): open versions 22.0 to 25.0 before publishing. Nothing was called at Meta.
- `outbound_call_attempts.source_id` can never have a tenant key (it names a callback or a task, told by `source`). It is in
  `zti_f10_never` in `tests/tenant_isolation/proof_test.sql`, added only where the table exists.
- `outbound_call_attempts` carries `zella_mfa_required`, as every table must (`tests/mfa_policy_gap/guard.sh`).
- **CodeAnt on PR 951 (23 Dec 2026).** Sending failed listed the newest 50 replies, failed and unanswered together, so 50
  newer failures hid one that needed a person. Each state now has its own 50: unanswered first (the oldest 50, so settling
  them brings the next), then the newest failures. A mailbox or Meta redirect is held too, like every answer that isn't a
  clear refusal. **Lesson:** a list with one limit over two states hides the rarer one. A failed follow up on that page gave only the general sentence: its reason is on the task and the
  list never returned it. Now it does. **Lesson:** before a page reads a field, check that the answer has it for every kind of row.
- **CodeAnt on PR 951 again (23 Dec 2026): a lost connection stopped the whole run.** n8n stops at the first request box that
  fails unless the box says otherwise, so the other claimed items waited for the sweep, and a calendar whose sign in box timed out
  was never recorded. Every request in a claiming workflow now goes on. **Lesson:** letting a run go on is only safe when each
  reader knows "no answer": three didn't. The Event Router would have filed the event as a dead letter, Meta Health would have
  told the business to reconnect its page, and the finish check would have said nothing changed.
