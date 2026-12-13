# One definition of an "answered" call

Design note, 13 Dec 2026. Decision D-286. Built, not applied: `sql/zella_call_answered.sql`, rollback
`sql/rollback/zella_call_answered_rollback.sql`, tests `tests/call_answered/run.sh`. Only the owner approves applying it
to production (`NN-4`).

## The problem

The admin Overview shows "Answered today" (`zella_admin_industry_summary`, `sql/zella_admin_industry_reads.sql:114`,
applied 9 Dec 2026). It counts a call as answered when `answered_at is not null or ai_handled`. Both parts are true for
almost every inbound call:

- `ai_handled` is `true` on every inbound row from the moment it is created. All three functions that create call rows
  set it: `zella_record_call_status` (`sql/baseline/05_functions_3.sql:3009`), `zella_record_inbound_call`
  (`:3248`) and `zella_ai_voice` (`sql/zella_voice_rules.sql:151`).
- `answered_at` is the moment the AI picked up the line: the provider's `in-progress` (or `forwarding`) status event
  (`sql/baseline/05_functions_3.sql:3023`). It is not proof that a person or the AI talked with the caller.

So a caller who hung up during the greeting, a dropped call, a silent caller, and even a call the missed-call rule
marked `missed` all count as answered. The number can claim what did not happen (`NN-11`, `UX-1`).

## The owner's rule

A call counts as answered when a person answered it, or when the AI actually handled it. When unsure, it is not
answered.

## The definition

In words: an inbound call that has **ended**, whose status is **completed** (not missed, failed or still going), and
where either

1. **a person took it**: the call was put through to the business's transfer number, or
2. **the AI handled it**: the provider's own duration is **longer than the missed-call line** (6 seconds unless the
   owner changed `missed_call_max_seconds`), and the provider's end reason does not say that no conversation happened
   or that the assistant failed.

In SQL (`public.zella_call_answered`, immutable, `search_path` empty, server only):

```sql
coalesce(
  p_direction = 'inbound' and p_status = 'completed' and p_ended_at is not null
  and (p_transfer_status = 'connected'
       or (p_ai_handled and p_duration_seconds > p_min_seconds
           and lower(coalesce(p_ended_reason, '')) !~ '(silence|voicemail|did-not|no-answer|busy|error|failed|exceeded)')),
  false)
```

`p_min_seconds` is always `public.zella_call_answered_min_seconds()`: the setting `missed_call_max_seconds`, 6 when it
is unset or not a number from 0 to 3600. A caller reads it once per query and passes it in. Reading the setting inside
`zella_call_answered` for every call row made the Overview about 5 times too slow for its budget (747 to 838 ms for
10,000 rows, against 42 to 46 ms with the line passed in), so the line is a parameter. A missing line (null) means
not answered.

The calls are read with `calls.metadata ->> 'ended_reason'` as `p_ended_reason`.

## Why each part can be trusted (where it is written)

Members cannot write the calls table: `authenticated` has `SELECT` only, on listed columns. Every column below is
written by server functions that the voice webhook (`voice-rules`, `web/supabase/functions/_shared/vapi-call-events.js`)
and the n8n Call Results workflow (`n8n/src/build.mjs:398-409`) call with the provider's own events.

| Column | Written by | Meaning used |
|---|---|---|
| `direction` | the three creators, always `'inbound'`; `zella_record_call_status` ignores outbound events | inbound only |
| `status` | `zella_record_call_status` (`ringing`, `answered`); `zella_record_inbound_call` (`completed`, or `missed` for a 0 second no-answer, `05_functions_3.sql:3289`); `zella_call_integrity_trg` (`missed` when the call lasted at most `missed_call_max_seconds` with no transcript, no summary and no escalation, `05_functions_1.sql:4659`); `zella_sweep_open_calls` (`completed` or `missed` after 2 hours, `05_functions_4.sql:2945`) | `completed` = ended and not classified missed or failed |
| `ended_at` | the provider's end time (status `ended` or the end-of-call report), else the time the report arrived | the call is over |
| `duration_seconds` | only from the provider's report: its own duration, or its start and end times (`vapi-call-events.js` `seconds()`; `zella_reconcile_call` the same from the provider's call record). Never set by a status event or the sweep | how long the line was open; null until the report arrives |
| `transfer_status` | `attempted` when a transfer is approved or the provider reports `forwarding`; `connected` only when the provider's end reason is `assistant-forwarded-call` (`05_functions_3.sql:3292`); `failed` when an attempted transfer ended any other way; `no_one_available` / `not_needed` from `zella_ai_voice` | `connected` = put through to a person |
| `ai_handled` | `true` at creation, by every creator | the AI receptionist took the call |
| `metadata ->> 'ended_reason'` | the provider's end reason, from the status `ended` event and the end-of-call report | why the call ended |

What is **not** used, and why:

- `answered_at`: the AI's pickup time, set for every call the AI picked up, including greeting hang-ups.
- `outcome`: set from the report, but staff can change or clear it (`zella_call_update`), so it is a person's note,
  not a provider fact. A staff "resolved" on a 4 second call does not make it answered (tested).
- `summary`, `transcript`: written by the provider's AI, also for calls where nobody spoke (the greeting is in the
  transcript), their format is not fixed in this repository, and retention removes them (transcripts after 90 days,
  `PRV-4`), so a count based on them would change as calls age.
- Tool calls (`ai_tool_calls`): the assistant calls `call_rules` at the start of every call, whoever is on the line.

## Edge cases

| Case | What the writers record | Answered? |
|---|---|---|
| A person took it (transfer put through) | `transfer_status = 'connected'`, `completed` | yes |
| The AI handled it (a real conversation, ended by either side) | `completed`, duration above the line, normal end reason | yes |
| The caller hung up during the greeting (4 s) | `completed` (the greeting is in the transcript, so the missed-call rule leaves it), 4 s | no |
| Dropped call: the line closed after 3 s | `missed` (missed-call rule) | no |
| Dropped call: the assistant failed (`pipeline-error-...`, `...-failed`, `exceeded-max-duration`) | `completed`, needs a person | no |
| Voicemail (provider end reason `voicemail`) | `completed` | no |
| Failed transfer, then the AI carried on (took a callback) | `transfer_status = 'failed'`, `completed`, long call | yes, the AI handled it |
| Silent caller, timed out by the provider (`silence-timed-out`) | `completed` | no |
| Outbound call | not stored as an answered inbound call; a direct row with `direction = 'outbound'` | never |
| A call still in progress | `answered`, no end time | not yet; it counts once its report arrives |
| Ended, report not in yet | `ended_at` set, no duration | not yet |
| Picked up, report never arrived, closed by the sweep | `completed` by the sweep, no duration | no (no provider fact) |
| Missed call followed by a text from the caller | the call stays `missed`; the text is a separate message | no |
| A message left with the AI receptionist | a normal AI conversation (a `call_messages` row) | yes, by its length and end reason |

## Known limits (owner questions)

1. **A silent caller ended by the assistant's own silence goodbye counts as answered.** With
   `sql/zella_silence_timeout.sql` (applied), the assistant says goodbye after 60 seconds of silence and ends the call
   itself (an `endCall` tool). The provider then reports an ordinary assistant end reason and about 65 seconds, the
   same as a short real conversation. No stored fact tells them apart. Only `silence-timed-out` (the provider's own
   timeout) is excluded. REQ-VOX-13 says a silent call is "never counted as answered"; today the data cannot fully
   keep that. Proposed follow-up (not built): record from the end-of-call report whether the caller spoke (the
   provider's message list has the caller's turns), as one more column written by `zella_record_inbound_call`, and
   add it to this function in a new migration.
2. **Assistant failures after a real conversation are not counted.** A call that ran 3 minutes and then hit a pipeline
   error, or reached the maximum call length (`exceeded-max-duration`), is not answered under this definition, in line
   with the missed-call rule, which treats those end reasons as assistant failures. Conservative; the owner may decide
   that a conversation of some length counts whatever the end reason.
3. **The line.** The definition reuses the platform's missed-call line (6 seconds). A greeting ("Thank you for calling
   ... How can I help you?") takes about 3 seconds, so a caller who hangs up right after it, between about 6 and 10
   seconds, still counts. The owner may want a separate, higher line (a new setting) for "the AI handled it".
4. **A person answering is only seen through a transfer.** There is no other way a person answers a call that reaches
   Zella Voice. `connected` means the provider forwarded the call; whether the person at the transfer number picked up
   is not reported back. Such calls count either way, because the AI handled the caller up to the transfer.
5. **Voicemail as a feature** (REQ-VOX-11, the caller leaves a recorded voicemail) is not built. If it is built, it
   needs its own classification (`voicemail_left`, architecture §12.1); under this definition a voicemail end reason
   is not answered.

## Where "answered", "missed" or "handled" is decided today

Read from an isolated copy of production (`tests/lib/build_live.sh`, the baseline plus `sql/MANIFEST`). "Agrees" means
it agrees with the owner's rule.

SQL (live function, source line):

| Place | Rule | Agrees? | Uses the shared function |
|---|---|---|---|
| `zella_admin_industry_summary`, admin Overview "Answered today" (`sql/zella_admin_industry_reads.sql:114`) | `answered_at is not null or ai_handled` | no: counts every inbound call | **yes, after this file** |
| `zella_admin_voice_overview` `answered` and `answer_rate` (`sql/zella_voice_admin.sql:111`, `:119`) | `answered_at is not null or status = 'completed'` | no for "answered" (counts greeting hang-ups); it is really a pickup rate | no (owner question 6) |
| `zella_admin_voice_overview` `missed` (`sql/zella_voice_admin.sql`) | `status = 'missed'` | yes (missed = the missed-call rule) | not needed |
| `zella_admin_voice_alerts` missed-call rate (`sql/zella_voice_admin.sql:184-187`) | `status = 'missed'` share | yes | not needed |
| `zella_business_metrics` `missed`, `handled_by_ai` (`sql/baseline/05_functions_1.sql:4167-4168`) | missed = inbound with `answered_at` null and not `ai_handled`; handled = `ai_handled` | no: missed is always 0 (every row has `ai_handled`), handled counts every call | no (owner question 7) |
| `zella_check_kpis` "Missed calls are up" (`sql/baseline/05_functions_2.sql:38`) | same as above | no: never fires | no (owner question 7) |
| `zella_check_milestones` "answered its first call" (`sql/baseline/05_functions_2.sql:78`) | `ai_handled` | no: counts every call | no (owner question 7) |
| `zella_performance_review` (`sql/baseline/05_functions_3.sql:1621`) | missed = `status = 'missed'`; AI = `ai_handled` | missed yes; "AI handled" counts every call | no |
| `zella_call_usage_summary` pending (`sql/baseline/05_functions_1.sql:4858`), `zella_voice_usage_summary`, `zella_reconcile_call_usage`, `zella_sample_ai_responses` | `ai_handled` | billing and sampling scope, not "answered" | not applicable |
| `zella_report_build` (`sql/zella_report_schedules.sql:86`) | missed = `missed` or `failed` | yes | not needed |
| `zella_calls_page` filter "answered" (`sql/zella_batch3_pagination.sql:191`) | `status in ('answered', 'completed')` | no: includes greeting hang-ups and calls in progress | no (owner question 8) |
| `zella_calls_page`, `zella_inbox_page` filter "missed" (`sql/zella_batch3_pagination.sql:189`, `:248`) | `status = 'missed'` | yes | not needed |
| `zella_platform_weekly_summary` missed (`sql/zella_weekly_platform_report.sql:96`) | `status = 'missed'` | yes | not needed |
| `zella_aiphone_today` answer rate (`sql/zella_aiphone_today.sql:83`, `:85`) | `status in ('answered', 'completed')` | pickup rate, not the owner's "answered" | no (owner question 6) |
| `zella_call_samples_build` (`sql/zella_call_samples.sql:100`) | `ai_handled` and answered or completed | sampling scope | not applicable |
| `zella_location_calls_today` (`sql/zella_location_screens.sql:283`) | every call | makes no "answered" claim | not applicable |
| `zella_call_integrity_trg` (`sql/baseline/05_functions_1.sql:4647`) | writes `missed` | the missed-call rule this definition builds on | it shares the line (`missed_call_max_seconds`) |
| `zella_record_inbound_call`, `zella_record_call_status`, `zella_sweep_open_calls` | write status, transfer, times | writers | not applicable |

Web app (all read `status` and `ai_handled` from `calls_view`; none uses the shared function):

| Place | Rule | Agrees? |
|---|---|---|
| `web/src/copy/labels.js:105`, `:108` (`isAnswered`), used by `BookingPanel.jsx:292`, `BusinessProfile.jsx:405`, `BusinessLeads.jsx:518`, `BusinessToday.jsx:631`, `BusinessInbox.jsx:384` | `answered` or `completed` = "Answered" | no for greeting hang-ups |
| `web/src/business/CallsTab.jsx:13`, `web/src/admin/aiPhone.js:346` | same, as a colour or word | same |
| `web/src/BusinessToday.jsx:405`, `:408`, `:424`; `BusinessPages.jsx:741`; `BusinessMore.jsx:281` | "AI calls" = `ai_handled` | counts every call |
| `web/src/BusinessInbox.jsx:247`, `:384`; `callCard.js:40`; `BusinessCalls.jsx:313`; `BusinessProfile.jsx:134`; `SpamPage.jsx:481`; `admin/aiphone/CallsView.jsx:130` | "Answered by AI receptionist / Team" from `ai_handled` | who took the call, not whether it was answered |
| `web/src/BusinessCalls.jsx:239` filters | the server's `zella_calls_page` filters | as above |
| `web/src/admin/spaces/IndustrySpaceCard.jsx:20`, `web/src/OwnerOverview.jsx:144` | show `calls_today` from the summary | **yes, after this file** (no web change needed) |

n8n and edge functions decide nothing about "answered" for inbound calls; they pass provider events to the database
(`ARC-3`). The outbound callback classification in `vapi-call-events.js` (`connected` when 8 seconds or more) is about
Zella Voice's own calls, a different record.

## What changes

Only `zella_admin_industry_summary` uses the shared function in this file. The other places are listed for the owner
to decide (questions 6 to 8 below), each as its own later change, so this one stays small (`AGT-3`).

## Owner questions

1. Silent callers (limit 1): accept for now, and approve the follow-up that records whether the caller spoke?
2. Assistant failures after a real conversation (limit 2): keep "not answered", or count them past some length?
3. The line (limit 3): keep the missed-call line (6 s), or set a separate, higher line for "the AI handled it"?
4. Is a transfer put through enough for "a person answered" (limit 4)?
5. Should the Overview's label stay "Answered today"?
6. The AI phone page's answer rate (`zella_admin_voice_overview`, `zella_aiphone_today`) measures pickups. Keep it as a
   pickup rate under its own name, or move it to this definition?
7. The business reports' "missed" and "handled by AI" (`zella_business_metrics`, `zella_check_kpis`,
   `zella_check_milestones`) never show a missed call today. Fix them to `status = 'missed'` and this definition?
8. The CRM's "Answered" filter and labels (`zella_calls_page`, `isAnswered`) include greeting hang-ups. Move them to
   this definition?
