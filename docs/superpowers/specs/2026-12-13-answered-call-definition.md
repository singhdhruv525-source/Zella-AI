# One definition of an "answered" call

Design note, 13 Dec 2026. Decision D-286. Built, not applied, in two files:

- part 1: `sql/zella_call_answered.sql`, the fact and the definition, rolled back by
  `sql/rollback/zella_call_answered_rollback.sql`;
- part 2: `sql/zella_call_answered_readers.sql`, every reader, rolled back by
  `sql/rollback/zella_call_answered_readers_rollback.sql`.

Also built: the report parser (`web/supabase/functions/_shared/vapi-call-events.js`, used by `voice-rules` and the n8n
Call Results workflow) and the web labels. Tests: `tests/call_answered/run.sh`, `tests/call_answered/scale.sh`,
`web/src/callAnswered.test.mjs`, `voice-rules/logic_test.ts`, `n8n/test.mjs`. Only the owner approves applying or
deploying any of it (`NN-4`).

## The problem

The admin Overview's "Answered today" counted `answered_at is not null or ai_handled`. That is every inbound call:

- every creator of a call row sets `ai_handled = true` (`zella_record_call_status`, `zella_record_inbound_call`,
  `zella_ai_voice`);
- `answered_at` is the moment the AI picked up (the provider's `in-progress`), not proof that anyone was helped.

So a greeting hang-up, a dropped call, a silent caller and even a call marked missed counted as answered (`NN-11`,
`UX-1`). The CRM's "Answered" label and filter, the AI and phone answer rate, and the business health numbers had the
same flaw or worse: "missed" in `zella_business_metrics` and `zella_check_kpis` could never be true.

## The owner's rules

1. A call counts as answered when a person answered it, or when the AI actually handled it. When unsure, not answered.
2. Record whether the caller spoke, as a boolean only, and use it: a call where the caller never spoke is never
   answered (13 Dec 2026).
3. A call dropped by a system error after a real conversation is not answered, so it gets a callback.
4. Every place that says answered, missed or handled uses the one definition ("yes, fix all three"). Labels that say
   who took a call (AI receptionist or team) stay.

## The definition

In words: an inbound call that has ended with status `completed`, where the caller did not stay silent, and either

1. **a person took it**: the transfer was put through, or
2. **the AI handled it**: the caller spoke, the provider's duration is longer than the missed-call line (6 seconds
   unless the owner changed `missed_call_max_seconds`), and the provider's end reason is missing or one of the normal
   endings.

In SQL (`public.zella_call_answered`, immutable, inlined by Postgres):

```sql
coalesce(
  p_direction = 'inbound' and p_status = 'completed' and p_ended_at is not null
  and p_caller_spoke is not false
  and (p_transfer_status = 'connected'
       or (p_ai_handled and p_caller_spoke and p_duration_seconds > p_min_seconds
           and (nullif(p_ended_reason, '') is null or p_ended_reason = any (<normal endings>)))),
  false)
```

(In the file every operator is written `operator(pg_catalog.=)` and so on; see "Speed".)

**The normal endings** are the provider's end reasons (`CallEndedReason` in `@vapi-ai/server-sdk` 3.0.0, 604 values)
for a call that ended the ordinary way:

- the assistant ended it: `assistant-ended-call`, `assistant-ended-call-after-message-spoken`,
  `assistant-ended-call-with-hangup-task`, `assistant-said-end-call-phrase`;
- it was transferred: `assistant-forwarded-call`;
- the caller ended it: `customer-ended-call`, `customer-ended-call-after-warm-transfer-attempt`,
  `customer-ended-call-before-warm-transfer`, `customer-ended-call-during-transfer`;
- the carrier completed it: `call.in-progress.sip-completed-call`, `call.in-progress.twilio-completed-call`,
  `vonage-completed`;
- an end-of-call hook ran: `call.ending.hook-executed-say`, `call.ending.hook-executed-transfer`.

Every other reason is not answered. That includes:

- dropped lines: `phone-call-provider-closed-websocket`, `vonage-disconnected`, `worker-shutdown`;
- the `...error...` and `...failed...` families;
- silence and voicemail endings, and `exceeded-max-duration`;
- `manually-canceled`;
- a reason the provider adds later.

An allow-list rather than a deny-list means a new or misspelled reason is "unknown", so not answered. The reason is
compared exactly as the provider writes it (the schema's values are lowercase).

**A missing end reason** is unknown: it never proves anything. When the caller spoke, that fact is the proof of a
conversation; when the fact is also unknown, the call is not answered.

**The line**: `p_min_seconds` is always `public.zella_call_answered_min_seconds()`, which is `missed_call_max_seconds`
(the line the missed-call trigger uses), or 6 when that is unset or not a number from 0 to 3600. Each query reads it
once (a scalar sub-select or a variable).

`answered_at`, `outcome` (staff can edit it), `summary` and `transcript` (written even when nobody spoke, and deleted
by retention) are not used.

## The fact: did the caller speak?

`calls.caller_spoke boolean` is new and nullable (expand, `DB-6`). Earlier rows stay null. Where it comes from:

- **The end-of-call report.** `callerSpoke()` in `vapi-call-events.js` reads the provider's message lists:
  `artifact.messages` (`UserMessage`: `role`, `message`) and `artifact.messagesOpenAIFormatted` (`role` `"user"`,
  `content`), on the message or on its call object. The result is:
  - `true` when there is a `user` turn with words;
  - `false` when there are turns but none with words from the caller;
  - `null` when there is no list, or the list is empty.

  The transcript is not parsed: its format is not part of the provider's schema. Only the boolean leaves the parser,
  never the words (`PRV-1`; tested in both runtimes). It goes to the database as `p_caller_spoke`.
- **The writer.** The new 13-argument `zella_record_inbound_call(..., p_caller_spoke boolean)` records the report
  through the unchanged 12-argument function, then the fact. Once `true`, it stays `true`. The argument is required, so
  a report without it (an edge function or workflow not yet redeployed) still reaches the old 12-argument signature,
  and PostgREST never sees two matching functions.
- **A lost report.** `zella_reconcile_call` passes `zella_caller_spoke(the provider's call record)`. That function
  applies the same rule in SQL, to the record's `artifact` lists and its own `messages`. The two implementations
  (JavaScript for the webhook, SQL for the provider record) are kept aligned by tests that use the same cases.

**Old rows (fact null), honestly:** no combination of duration and end reason proves the caller spoke. The silence
goodbye (`sql/zella_silence_timeout.sql`) ends a silent call with an ordinary `assistant-ended-call` after 60 to 1,000
seconds, depending on a setting. So unknown means not answered. The one exception is a transfer put through: the
provider's `assistant-forwarded-call` proves the AI took a request, because the AI only transfers when the caller asks.
Production had no businesses on 7 Dec 2026 (D-252), so this affects few or no real calls.

**Between the database apply and the redeploy** of `voice-rules` and the n8n Call Results workflow, reports carry no
fact. In that window new AI-handled calls count as not answered (only transfers count), so deploy them right after
the database files.

## Edge cases (each is a test in `tests/call_answered/test.sql`)

| Case | Answered? |
|---|---|
| A transfer put through (also from a report without the fact) | yes |
| A 95 s conversation; the caller spoke | yes |
| A failed transfer, then the AI carried on and took a callback | yes |
| A lost report reconciled from the provider's record, whose list has the caller's words | yes |
| No end reason, the caller spoke | yes |
| Greeting hang-up (4 s, never spoke) | no; it is missed and gets the missed-call callback |
| A silent caller ended by the assistant's own goodbye (`assistant-ended-call`, 66 s, never spoke) | no |
| A 3-minute conversation dropped by a system error (`pipeline-error-...`) | no; it has a callback |
| A line the provider closed (`phone-call-provider-closed-websocket`), 40 s | no |
| Voicemail end reason; the provider's silence timeout | no |
| An end reason not on the list (`some-new-provider-reason`), or a different case | no |
| No end reason and no fact | no |
| A report without the fact (before the redeploy), 95 s, normal end | no (unknown) |
| Missed, then the caller texted | no; the text is a separate message |
| In progress; ended without its report; closed by the sweep with no report | no |
| Outbound | never |
| A staff outcome "resolved" on a greeting hang-up | still no |

## Where it is used now

**Part 1:**

- `zella_admin_industry_summary`: the admin Overview's "Answered today".
- `zella_reconcile_call`: passes the fact.

**Part 2:**

| Place | Before | After |
|---|---|---|
| `calls_view` | no answered field | new column `answered` (the definition, its line read once per query); its options, grants and comment kept |
| CRM `zella_calls_page` "answered" filter | `status in ('answered', 'completed')` | `v.answered`; each row carries `answered` (through `zella_call_row`) |
| CRM inbox rows (`zella_inbox_page`) | — | carry `answered` (through `zella_call_row`) |
| Web `labels.js` `callResult`, `isAnswered` and the five screens (BookingPanel, BusinessProfile, BusinessToday, BusinessLeads, BusinessInbox), BusinessCalls, BusinessMore | status `answered` or `completed` = "Answered" | only `answered === true` is "Answered"; a completed call the definition doesn't count is "Not answered"; a missing flag is "Ended"; status `answered` is "In progress" |
| Admin `zella_admin_calls`, `zella_admin_call_detail`, `zella_aiphone_call_search` | no flag | `answered` on each call |
| Admin `zella_admin_calls` | `created_at` only (when the call was recorded) | also `started_at` (when it started); fields added, none renamed (`BE-8`); the web will prefer it (another branch) |
| Admin `zella_admin_calls` filters | none for answered | new last argument `p_filter` (default null, so every earlier call works unchanged): `answered` (the definition), `transferred` (`transfer_status = 'connected'`), `missed` (`status = 'missed'`); anything else is `BAD_FILTER`. For the business page's Calls tabs (All, Answered, Transferred, Missed) |
| Admin `aiPhone.js` `callResult` | completed = "Answered" | the flag; the "completed" chip says "Completed" |
| `zella_admin_voice_overview` `answered`, `answer_rate` | `answered_at is not null or status = 'completed'`, out of all inbound calls | the definition, out of ended inbound calls (`inbound_ended`, new); one scan instead of two |
| `zella_aiphone_today` answer rate | status `answered` or `completed`, out of all calls | the definition, out of ended calls |
| `zella_business_metrics` `missed` | `answered_at is null and not ai_handled` (never true) | `status = 'missed'` |
| `zella_business_metrics` `handled_by_ai` | `ai_handled` (every call) | `ai_handled` and answered |
| `zella_check_kpis` missed calls | the same never-true filter | `status = 'missed'` (production's version or `sql/zella_business_clock.sql`'s) |
| `zella_check_milestones` "answered its first call" | `ai_handled` | answered (the exact count runs only when it could reach the next milestone not given; otherwise the cheap upper bound is enough) |
| `zella_performance_review` "AI handled" | `ai_handled` | `ai_handled` and answered (or in `zella_performance_review_range` once `zella_business_clock.sql` is applied) |

Unchanged on purpose:

- "missed" readers that already used `status = 'missed'`.
- Who took a call (AI receptionist or team, `ai_handled`).
- Usage, billing and sampling scopes (`ai_handled`).
- `zella_location_calls_today` (it counts all calls and claims nothing).
- `web/src/business/CallsTab.jsx`. Another branch is rebuilding it, and it shows the raw status word, not "Answered".
  Its green tone for `completed` should read `r.answered`, which `zella_admin_calls` now returns.

## Speed (`tests/call_answered/scale.sh`, 300,000 calls, 1,000 businesses; best of 3, ms)

The definition has no `SET search_path`. A SET clause stops Postgres inlining a function: a count over 300,000 rows
took 1,603 ms with it and 68 ms without. `SEC-5` is about security definer functions; this one runs as its caller and
reads no table. Every operator and function in it is schema-qualified, so a caller's search_path can't change what it
means. Reading the extra columns (`caller_spoke`, the end reason in `metadata`) costs about 0.3 µs per call.

| Read | Before | After |
|---|---|---|
| voice overview, 30 days | 191 | 186 (the rate no longer re-reads the calls) |
| AI and phone Today | 14 | 21 |
| admin Overview summary | 50 | 47 (budget 120; `tests/admin_industry_reads/scale.sh` 63) |
| admin call list, 30 days | 284 | 293 |
| business metrics, 30 days | 3 | 2 |
| milestones, every business, steady state | 362 | 430 |
| KPI checks, every business | 79 | 62 |

The test fails a read that gets more than 50% and more than 30 ms slower. Single runs vary by about 30% on this
machine: a later run (with `started_at` added to the call list) gave 141/130, 10/12, 38/45, 228/201, 1/1, 382/305 and
112/45 for the same reads.

## How the files change functions

Each function is changed by exact text edits on the version named in the file, by md5. Each piece of old code must
occur exactly once; the edit is recorded with the md5 before and after. A second run finds the recorded result and
changes nothing. The rollback reverses the edits, newest first, and checks each function is back to its md5 before.
This leaves the rest of each function byte for byte, and lets `zella_check_kpis` be either production's version or
`sql/zella_business_clock.sql`'s (pending, earlier in the order, which also changes it).

`calls_view` can't lose a column in place. Its rollback makes it again from its earlier text, with its options, grants
and comment, and makes `zella_call_row` (whose argument is the view's row) again exactly.

## Greeting hang-ups are missed; silent calls are not (owner, 13 Dec 2026)

A **greeting hang-up** is an inbound call where all of these hold:
- the report has arrived;
- the caller ended it (end reason exactly `customer-ended-call`);
- the caller never said a word (`caller_spoke` false, from the provider's message list);
- it lasted at most twice the missed-call line (12 s by default);
- it was not put through to a person and nobody was asked for.

The greeting ("Thank you for calling {business}. How can I help you?") takes about 3 to 5 seconds, so 12 seconds
covers a hang-up during it or right after, before the AI could help. Twice the line keeps one setting in charge.

**How:** the missed-call trigger (`zella_call_integrity_trg`) now also sets `status = 'missed'` for these calls. That
is the existing classification, so the call takes the usual COM-13 path:
- `zella_calls_to_callbacks` makes the missed-call callback work item, its time moved into the contact window;
- `zella_claim_callbacks` applies every check at call time: business active, do-not-contact and the call opt-out
  (`NN-8`), message-only mode, the contact window.

There is no new contact path. The trigger catches the call when its fact arrives, because the report's writer records
`caller_spoke` in a second update of the same row.

**Not missed:**
- a call where the caller never spoke but did not hang up quickly: the assistant's silence goodbye, the provider's
  silence timeout, or a caller who stayed silent 30 seconds and hung up. These start no automatic contact;
- a call whose fact is unknown (older reports). Calling someone because of a guess would break `P4`.

**Hidden numbers:** a missed call with no digits and no customer gets no automated callback; the team gets a note
(`missed_call_hidden_number`). The same applies to a caller with a hidden number who asked for a person
(`needs_person_hidden_number`). Before this, `zella_create_callback` refused such a call (`NO_CONTACT`), and the error
took the whole call report down with it: the report was lost, and reconciliation failed the same way. That was found
while testing this rule and is fixed in the same edit.

**Counts on the test fixture:**
- missed calls: 9, 3 more than under the old rule (the greeting hang-ups a3, b2 and c1);
- answered: unchanged at 7;
- the 30-second silent caller (g4), the assistant's silence goodbye (a8) and the provider's silence timeout (a18) stay
  not missed, with no callback.

**What the tests do not show:**
- *The missed-call text (REQ-MC-10).* No applied database code sends it today: its automation
  (`sql/zella_automation_foundation.sql`) is not applied. So a greeting hang-up gets exactly what any missed call gets
  today, the callback work item, and no text is sent outside that (tested).
- *Spam and "verify before calling back".* These are not checks in `zella_claim_callbacks`; they apply as they do to
  every missed call.

## The answer rate counts only finished calls (owner, 13 Dec 2026)

`zella_admin_voice_overview` adds `inbound_ended` (a new field; BE-8), and `answer_rate` is answered divided by it.
`zella_aiphone_today`'s `calls` and its rate count only ended calls. Calls ringing or in progress are left out.

## The Calls tabs: why Missed is the missed status

"Missed" is `status = 'missed'`, the missed-call rule's own classification (`zella_call_integrity_trg`, the report's
no-answer, the sweep): a call nobody picked up, or one that ended within the missed-call line with nothing said. It is
what starts the missed-call callback (`COM-13`) and what every other "missed" count reads. "Inbound, ended and not
answered" would also take in a conversation dropped by a system error (already handed to a person with an urgent
callback), a silent caller and voicemail: calling all of those "missed" would disagree with the callbacks the system
actually starts. Greeting hang-ups are now `missed` themselves (above). Missed and Answered can never overlap: answered
needs status `completed`, missed is status `missed`. Transferred overlaps Answered by design (a transfer put through is
an answered call); a call that is neither answered nor missed shows only under All.

## Order

`sql/zella_business_clock.sql` comes before part 2 in the deploy order: part 2 accepts its versions of
`zella_check_kpis` and `zella_performance_review`, but it does not accept part 2's. That is the technical choice.
