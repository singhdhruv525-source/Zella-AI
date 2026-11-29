# SQL rules engine: calls, messaging, automations, queues, booking

Read-only review of `/home/user/wtmain/sql` (origin/main 9835ed12), not `sql/rollback/`. Method: a script listed every
`create [or replace] function` in the 259 top-level files (1,182 distinct functions; **219 are defined in more than one
file**), plus the 54 `zella_patch_function` calls and the many `pg_get_functiondef` + `replace()` patches. These were
compared with `sql/baseline/05_functions_*.sql` (production on 2026-11-04) and `docs/SCHEMA_STATUS.md`. Map and script:
`docs/untangle/reviews/msgtools/multi.txt`,
`docs/untangle/reviews/msgtools/fnmap.py`.

## Summary

- The engine is a pile of migrations, not a set of modules. Most files were added on the same day (2026-11-05), and
  SCHEMA_STATUS says its table "is not an apply list". So for a function defined in several files, the repo cannot
  say which body is live. For example, `zella_claim_followup_texts` has 7 definitions and `zella_claim_reminders`
  has 7, all from 2026-11-05 to 2026-11-18. A third of the hot functions are also built up at run time from string
  patches (`zella_patch_function`, `replace(pg_get_functiondef(...))`) applied in an order that no file records. For
  `zella_claim_reminders`, `zella_ai_tool`, `zella_ai_voice`, `zella_dispatch_n8n`, `zella_brain_prompt_base`,
  `zella_claim_followup_texts_base` and `zella_prepare_sms`, no file holds the live body.
- **There is no shared queue life cycle (ARC-4).** Each of 12+ work tables has its own status words: pending/sending/sent,
  pending/in_progress/done, received/processing/processed, queued/sending/sent/held, queued/sending/done/not_found. Each
  also has its own claim timeout (2, 10, 15, 30, 45 or 60 minutes), backoff formula, attempt limit and dead-end state.
  No table has a separate `claimed`, `unknown` or `dry_run` state. Only `automation_events` writes dead letters.
- Stuck-work recovery is spread over at least 5 sweepers (`zella_check_engine_health`, `zella_recover_orphaned_work`,
  `zella_sweep_stuck_calls`, `zella_claim_events`, `zella_claim_calendar_sync`). Most retry blindly after the
  provider may already have acted. The worst cases: reminders reset by `due_at` (not claim time), and call tasks
  reset at 30 minutes, which beats the 45-minute "count it as failed" sweeper.
- **Consent, opt-out, contact hours and "business active" checks are copied into every claim.** Each claim reads the
  `customers.do_not_*` flags directly. `zella_can_contact` also reads `contact_consents`, but only the second-stage
  `zella_prepare_sms/_email` and call claims use it. Contact hours are a fixed 09:00–19:00 or 08:00–21:00 in the
  business's time zone, applied per claim. COM-4's platform contact ceiling does not exist. The final check is a
  STABLE function separate from the move to `sending`, so the dispatch boundary in Part 12 is not built.
- Lists that must match are copied everywhere: message kinds (≥7 copies, extended by string patches), terminal
  statuses (copies include values the check constraints don't allow), the dispatcher's "due" predicates (a second
  copy of every claim's WHERE clause), scheduled-job lists, and sensitive-industry and industry-key lists.
  `zella_run_all.sql` is a hand-made concatenation of three other files.

## Problems

### A. Which version is live: redefinitions, patch chains, bundles

- `sql/zella_customer_touches.sql:10-18` renames `zella_claim_followup_texts/_emails` to `*_base` and wraps them. A later re-run of any of the 4 files that redefine the full body under the wrapper's name (`zella_followup_texts.sql:20`, `zella_callback_sms.sql:6`, `zella_inbound_replies.sql:64`, `zella_waitlist_offers.sql:85`) replaces the wrapper and leaves `_base` orphaned. The task `vars` and the no-show `reschedule_line` then disappear silently. [hidden link]
- `sql/zella_waitlist_offers.sql:85-150` defines the full claim body as `zella_claim_followup_texts`, but production (`baseline/05_functions_2.sql:740`) has that body as `zella_claim_followup_texts_base`, plus a `where false` line that only `zella_customer_touches.sql:186-196` adds by string replace. So the repo file and production disagree on which name holds the body. [hidden link]
- `sql/zella_customer_touches.sql:190-195` fixes a crash in the claim by splicing a `select ... where false;` line after the first `  loop\n` of whatever body is live. This is a blind textual patch with no version check (unlike `zella_patch_function`). [hidden link]
- `sql/zella_voice_reliability.sql:51-62` (`zella_patch_function`) is the shared tool for anchor-based body patching. 54 calls in 13 files patch 22 live functions (`zella_ai_voice` ×4, `zella_ai_tool` ×3, `zella_record_inbound_call` ×3, `zella_brain_prompt_base` ×3, `zella_run_schedule_group` ×3, `zella_claim_callbacks`, `zella_prepare_sms`, `zella_book_appointment`, ...). The body of each is the sum of patches applied in an order no file states. [hidden link]
- `sql/zella_claim_reminders` (7 defs): `zella_workflows.sql:1137`, `zella_run_all.sql:1139`, `zella_email_sender.sql:151`, `zella_followup_emails.sql:196`, `zella_reschedule.sql:144`, `zella_review_sql_fixes.sql:1752` and `zella_caller_verification.sql:769`. On top of these, `zella_message_settings_fix.sql:126` and `zella_channel_review.sql:106` patch it by string replace. Each new send rule (`/* zella_channel_review */`, `/* zella_message_settings_fix */` markers at `zella_caller_verification.sql:785-794`) is spliced into one claim instead of living in a shared send-check. [hidden link]
- `sql/zella_caller_verification.sql:37` accepts three md5 versions of `zella_claim_reminders`, and its header says production (24 Nov) "has a later version than the isolated copy". The live version is known only from production fingerprints, not from the repo. [hidden link]
- `sql/zella_reminder_rules.sql:10-60` (10-minute gap, short-notice safety net, `confirmation_request`) is overwritten by `zella_reschedule.sql:113`, which has none of those. The live version in `baseline/05_functions_3.sql:3683` is the reschedule one, so the rules in reminder_rules.sql are gone in production without any note in either file. [hidden link]
- `sql/zella_run_all.sql:1-2676` is a hand-made concatenation of `zella_workflows.sql` (lines 3-2160, identical) + `zella_industries_seed.sql` + `zella_industry_crm.sql`. It has 98 function definitions that duplicate other files, and SCHEMA_STATUS and MEMORY.md must warn "never re-run it". [surplus]
- `sql/zella_workflows.sql:1137,1003,1517,1200` still defines the old `zella_claim_reminders`, `zella_replace_reminders`, `zella_platform_alert` and `zella_book_appointment`. Re-running it (it says "Safe to run again") reverts later fixes, such as the alert rules from `zella_alert_rules.sql:67`. [hidden link]
- `sql/zella_tables.sql:613` is a third full definition of `zella_book_appointment` (after `zella_workflows.sql:1200` and `zella_run_all.sql:1202`, both patched by `zella_voice_reliability.sql:73`). It restates the booking path instead of extending it. [hidden link]
- `sql/zella_handle_inbound_sms_keyword` has 4 full definitions (`zella_automation_foundation.sql:345`, `zella_inbound_replies.sql:24`, `zella_reply_actions.sql:8`, `zella_reschedule.sql:190`) of the function that handles STOP. Which one is live depends on the run order. [hidden link]
- `sql/generators/review_sql_fixes/gen.py:1-30` builds `zella_review_sql_fixes.sql` from the live definitions in an isolated database (`zrevstate`) plus text edits in `spec.py`. The output (2,706 lines, 57 functions) can't be regenerated from repo files alone, and 7 commits had to change `spec.py` and the output together. [hidden link]
- `sql/zella_dispatch_response.sql:14-17` says production's `zella_dispatch_n8n` is "the one patched on 15 Nov by zella_email_delivery.sql, never sql/baseline". The baseline snapshot is stale for patched functions, and nothing in the repo records the current fingerprint set. [hidden link]

### B. Queue life cycle: each table has its own

- `sql/baseline/02_constraints.sql:21,41,43,97,171,233,356,358` and `zella_platform_emails.sql:43`, `zella_privacy_retention.sql:39`, `zella_meta.sql:58`, `zella_call_intelligence.sql:19` give 12 work tables 9 different status vocabularies. None has `claimed`, `unknown`, `dead_letter` or `dry_run` (ARC-4). A worker or admin screen therefore needs separate code per table. [hidden link]
- `sql/zella_caller_verification.sql:810` (and every older `zella_claim_reminders`) sets `status = 'sending'` at claim time, before `zella_prepare_sms` makes the final check. So `sending` means both "claimed, nothing sent" and "handed to Telnyx", and recovery can't tell them apart. [hidden link]
- `sql/baseline/01_tables.sql` `appointment_reminders` has no `claimed_at`, claim token or provider message id, so a reminder can't be matched against the provider or have a late result refused. [hidden link]
- `sql/zella_review_sql_fixes.sql:1487-1488` puts reminders stuck in `sending` back to `pending` when `due_at < now() - 60 minutes`, keyed on the due time, not the claim time. After any backlog over an hour, a reminder claimed just now becomes eligible at once, and the next 5-minute health run resends it: a duplicate text. The retry is blind. [special case]
- `sql/zella_review_sql_fixes.sql:1482-1485` resets `followup_tasks` sms/email `in_progress` after 30 minutes to `pending` with `due_at = now()`. There is no record of whether the provider accepted the message (no `unknown` state, no reconcile step). [special case]
- `sql/zella_staff_ops.sql:123-128` (`zella_recover_orphaned_work`, every 15 minutes) resets **all** `in_progress` follow-up tasks, including `channel = 'call'`, after 30 minutes. `zella_outbound_calls.sql:143-147` (`zella_sweep_stuck_calls`) only records a stuck call as a failed attempt after 45 minutes. So a placed call whose report is late is blindly put back to `pending` and dialled again, and its real result then arrives as `ignored` (`zella_outbound_calls.sql:118`). [hidden link]
- `sql/zella_review_sql_fixes.sql:1489-1490` and `zella_email_delivery.sql:69` both reclaim `staff_notifications` stuck in `sending` after 30 minutes, in two places: a blind reset in the health job and a re-claim in the claim function. [hidden link]
- `sql/zella_review_sql_fixes.sql:1496-1501` and `:1181-1182` reset `calendar_sync_queue` `in_progress` rows after 30 minutes twice: once in `zella_check_engine_health` and again inside `zella_claim_calendar_sync`. The comment says reconciliation happens "through n8n marker reconciliation", so the reconcile rule lives in the worker. [hidden link]
- `sql/zella_meta.sql:540` re-claims `meta_outbox` rows in `sending` after 10 minutes and sends them again with no idempotency key. [special case]
- `sql/zella_email_delivery.sql:153-157` re-claims `platform_emails` in `sending` after 10 minutes "with the same key" and holds them after 5 tries (`:142`). This is a third way of handling stuck sends. [hidden link]
- `sql/zella_privacy_retention.sql:69-70` re-claims `provider_deletions` in `sending` 10 minutes after `next_attempt_at`, and alerts only after 10 attempts (`:94`). This is a fourth way. [hidden link]
- `sql/zella_stripe_pipeline.sql:560-583` (`zella_billing_outbox_claim`) is the only queue with a lease, an attempt-numbered result, a "held" state after the provider's idempotency window, and an urgent alert. That is a correct life cycle, but it is private to billing and not reused. [needless link]
- `sql/zella_review_sql_fixes.sql:1881-1906` (`zella_claim_events`) has its own 10-minute reclaim and 5-attempt limit. `:1923-1926` (`zella_complete_event`) has its own backoff `30s·2^n` capped at 1 h, and `:1936` is the only writer of `automation_dead_letters`. Reminders, follow-ups, callbacks, meta and platform emails end in `failed`/`held`, with no dead letter. [hidden link]
- `sql/zella_workflows.sql:1161-1175` (`zella_complete_reminder`) uses a fixed retry of 10 minutes with `attempts < 2`. `zella_meta.sql:571` uses `2^n·2` minutes with `attempts < 4`. `zella_privacy_retention.sql:89` uses `5 min·2^n` capped at 1 day with 10 attempts, and `zella_workflows.sql:337` uses the per-row `retry_delay_minutes`. That is 7 backoff formulas and attempt limits, written as literals. [hidden link]
- `sql/zella_review_sql_fixes.sql:1704-1726` (`zella_complete_followup_task`) takes `p_retry_in_minutes` (default 120) from the worker, so the worker chooses the retry delay (ARC-4/AUT-2: the database owns back-off). [needless link]
- `sql/zella_review_sql_fixes.sql:1714` (`zella_complete_followup_task`) refuses only finished tasks. A late report for a task that a sweeper already reset to `pending` is accepted, because tasks carry no claim token. [hidden link]
- `sql/zella_outbound_calls.sql:86-97` (`zella_release_call`): in dry-run the claimed call is put back to `pending`/`scheduled` with one attempt subtracted, for `p_defer_minutes` (default 720, chosen by the worker). It never ends as `dry_run` (ARC-4/ARC-8) and repeats every 12 hours for as long as the switch is off. [special case]
- `sql/zella_outbound_calls.sql:103-108` (`zella_mark_call_placed`) stores the provider call id for tasks but does nothing for `p_source = 'callback'`. Callbacks keep no provider reference, so `zella_sweep_stuck_calls` (`:147`) can only guess "failed_connection". [special case]
- `sql/zella_outbound_calls.sql:86,103,112` (`zella_release_call`, `zella_mark_call_placed`, `zella_record_call_result`) each take `p_source text` ('task'|'callback') and branch to two unrelated tables with their own status words. That is one function per concern times two queues behind a string switch. [needless link]
- `sql/zella_automation_runs.sql:5-20` (`zella_retry_automation_run`) puts a failed `automation_runs` row back to `queued`. No SQL, edge function or n8n source inserts or claims `automation_runs` (grep), so the retried run is never picked up, while the admin screens and metrics still read the table. [surplus]
- `sql/zella_workflows.sql:285-318` (`zella_claim_callbacks`) uses its own lock column `locked_at` with a 15-minute timeout and the callback status words `scheduled/retry_scheduled/due/in_progress`. That is a fifth claim convention. [hidden link]

### C. The dispatcher copies every queue's rules

- `sql/zella_dispatcher.sql:120-135` (and copies at `zella_dispatch_response.sql:125+` and `zella_review_sql_fixes.sql:2172+`) restate each claim's "due" WHERE clause, including the 10/15/30-minute stuck thresholds, to decide whether to wake n8n. A claim change that doesn't also patch the dispatcher wakes n8n for nothing, or never wakes it. [hidden link]
- `sql/zella_dispatch_response.sql:125-126`: the event-router count includes `processing` rows past 10 minutes with any attempt count. `zella_claim_events` (`zella_review_sql_fixes.sql:1898`) only takes those with `attempts < 5`, so exhausted events wake n8n every minute until the 12-run back-off starts. The two copies have already drifted. [hidden link]
- `sql/zella_dispatcher.sql:74-75` (copied in `zella_dispatch_response.sql:56-57`) hard-codes the text and email kind lists. The comment says they "must match the lists in n8n/src/build.mjs (a test checks this)", which means three copies across two languages. [hidden link]
- `sql/zella_dispatcher.sql:31-35,41-48` keeps the allowed-jobs list in `zella_run_scheduled_job` and the group lists in `zella_run_schedule_group` separately. Each new job must be patched into both (`zella_weekly_platform_report.sql:169-172` does it with `zella_patch_function`). [hidden link]
- `sql/zella_dispatcher.sql:37` special-cases one job's argument: `case when p_job = 'zella_queue_lead_reactivation' then '200' else '' end`. [special case]
- `sql/zella_dispatcher.sql:89-99` swallows every error from the spam, reconcile and review "waiting" counters (`exception when others then v_x := 0`). A broken counter reads as "nothing waiting" (AUT-4/OBS-1). [special case]
- `sql/zella_dispatcher.sql:16-17` seeds `n8n_base_url` with a personal n8n cloud host, and `n8n_dispatch_enabled` defaults to **true**, against ARC-8 (switches default to off). [special case]
- `sql/zella_email_delivery.sql:106-107` retires the owner-emails lane by renaming its `case` label to `'owner-emails (retired)'` with a string patch. The `values` list still includes `'owner-emails'`, which now falls through to `else 0`: a dead lane kept alive by a renamed label. `zella_email_delivery.sql:111-117` keeps `zella_claim_owner_emails` as a stub that returns `[]`. [surplus]
- `sql/zella_email_delivery.sql:172-174` (`zella_dispatch_platform_emails`) is a second dispatcher with its own copy of the staff-notification and platform-email due predicates. [hidden link]

### D. Consent, opt-out, contact hours and frequency: copied per message type

- `sql/zella_waitlist_offers.sql:96-125`, `zella_followup_emails.sql:101-117,152-172`, `zella_followup_texts.sql:36-47`, `zella_callback_sms.sql:22-33`, `zella_inbound_replies.sql:79-100`, `zella_outbound_calls.sql:50-67` and `zella_caller_verification.sql:785-808` each carry their own copy of "business inactive → skip; do_not_contact → skip; no channel → switch or skip; outside hours → defer". There is no single `zella_may_send(...)`. [hidden link]
- `sql/zella_caller_verification.sql:796-803` (`zella_claim_reminders`) checks only the `customers.do_not_*` flags, while `zella_can_contact` (`zella_automation_foundation_fix1.sql:7-26`) also checks the latest `contact_consents` row by customer, phone digits or email. Opt-out lives in two stores, and only some claims read both. [hidden link]
- `sql/zella_review_sql_fixes.sql:1958-1960` (`zella_record_consent`) mirrors an opt-out into the flags of only the **oldest** customer with matching phone digits. A second customer record with the same number keeps `do_not_sms = false`, and the flag-only claims (reminders, `zella_queue_customer_message`, `zella_recover_failed_texts`) still queue or claim for that record (NN-8). The final `zella_prepare_sms` catches it later, after the item is already `sending`. [hidden link]
- `sql/zella_caller_verification.sql:820-826` (`zella_prepare_sms`, likewise `zella_prepare_email:887`) is `STABLE` and only answers allowed/refused. The move to `sending` happened earlier in the claim, so the final check and the dispatch are not one transaction that locks the consent row (Part 12 dispatch boundary). [hidden link]
- `sql/zella_caller_verification.sql:820,887` (`zella_prepare_sms/_email`) take `p_purpose` ('marketing'|'transactional') from the caller. The n8n maps (`n8n/src/sms-task-plan.js:11-13`, `email-task-plan.js:11-13`) decide which kinds are marketing, while `message_templates.purpose` and `zella_claim_followup_calls` (`baseline/05_functions_2.sql:555`) each decide it again. COM-2's classification lives in three places. [hidden link]
- `sql/zella_caller_verification.sql:860-864`: marketing SMS quiet hours are 08:00–21:00, while `zella_next_call_time` (`zella_followups.sql:77`, defaults 09:00–19:00) defers everything else. COM-3 says marketing is 09:00–19:00, so the two hard-coded windows disagree, and neither reads the recipient's time zone or the business's opening hours (calls). [hidden link]
- `sql/zella_followups.sql:77` (`zella_next_call_time`) is the only contact-hours rule, and every claim calls it with the default 09:00–19:00 window. Calls ignore opening hours (COM-3), reminders don't call it at all, and the "reply" exemptions are re-decided per claim (`v_reply := kind like 'reply\_%' or kind = 'waitlist_offer'`, `zella_waitlist_offers.sql:97`). [hidden link]
- `sql/zella_caller_verification.sql:769-815` (`zella_claim_reminders`) has no contact-hours check, and `zella_replace_reminders` (`zella_reschedule.sql:113`, live) schedules at `start - hours_before` with no 07:00–21:00 window and no notice-period rule (COM-15). A 2-hour reminder for an 8:00 visit goes out at 6:00. [special case]
- No file implements COM-4's platform contact ceiling (unprompted messages per customer per day across kinds). Each caller of `zella_queue_customer_message` instead passes its own dedupe interval: `'1 day'`, `'14 days'`, `'30 days'`, `'200 days'` and `'3650 days'` (`zella_customer_touches.sql:56,91,104,106`; `zella_review_sql_fixes.sql:1411,1460`). [special case]
- `sql/zella_customer_touches.sql:61` (`zella_queue_customer_message`) has a kind allow-list that `zella_message_types.sql:43` extends by string replace. Kind lists are also copied at `zella_message_courtesy.sql:120,124,141-142,186`, `zella_messaging_extras.sql:136-137`, `zella_dispatcher.sql:74-75` and the n8n maps. That is at least 7 copies of "which message kinds exist". [hidden link]
- `sql/zella_customer_touches.sql:64-69` (`zella_queue_customer_message`) chooses the channel and checks the do-not flags at **queue** time (flags only). The claim then checks again with different rules, and the after-visit policy (`zella_message_courtesy.sql:116-148`) runs only as a `before insert` trigger. A policy change after queueing is never applied, and the checks happen at queue time, not when the message is prepared (Part 12). [hidden link]
- `sql/zella_message_courtesy.sql:184-191` (`zella_booking_messages_withdrawn_trg`) and `zella_workflows.sql:415` (`zella_dnc_stops_callbacks`) cancel only `status = 'pending'` follow-up tasks. Claimed (`in_progress`) items keep going, though Part 12 says a cancellation or opt-out cancels claimed items too. [hidden link]
- `sql/zella_workflows.sql:409-421` (`zella_dnc_stops_callbacks`) fires only on `do_not_contact`. STOP (`do_not_sms`), "don't call" (`do_not_call`) and `contact_consents` opt-outs cancel no queued work, and `appointment_reminders` and `meta_outbox` are never cancelled. Each claim's own check is the only guard. [hidden link]
- `sql/zella_meta.sql:535-560` (`zella_meta_claim_outbox`) checks the connection and the 24-hour window but never checks opt-out, do-not-contact or business status before sending to Messenger, Instagram or WhatsApp. [special case]
- `sql/zella_messaging_extras.sql:130-150` (`zella_recover_failed_texts`) re-queues a failed text as email after checking only the customer flags, not `contact_consents` (email). It carries its own copy of the kind list (`:136-137`). [hidden link]
- Business "active" is tested inline 130 times in 66 files (`suspended_at is not null or cancelled_at is not null` ...), with drift. `zella_claim_followup_texts_base` and `zella_claim_callbacks` also test `is_active`, but `zella_claim_reminders` (`zella_caller_verification.sql:796`), `zella_prepare_sms` (`:832`) and the platform-email claims don't. [hidden link]
- `America/New_York` is the fallback time zone in 100 places across 41 files (for example `zella_caller_verification.sql:784`, `zella_waitlist_offers.sql:98`, `zella_followups.sql:84`), instead of one business-time-zone function. [hidden link]

### E. Swallowed errors in messaging triggers

- `sql/zella_customer_touches.sql:90-92` (`zella_welcome_new_customer_trg`) and `:108-110` (`zella_appointment_touches_trg`) catch every exception and return. A failed queue insert drops the welcome, feedback or cancellation message with no record or alert (AUT-4). [special case]
- `sql/zella_google_leads.sql:161-165` catches every exception while saving a lead and returns `try_again`. This is an alert and a `failed` submission, but SQLSTATE detail is lost, and a callback created before the error is rolled back silently with the rest. [special case]

### F. Lead intake, missed calls and callbacks

- `sql/zella_lead_capture.sql:37-158`, `zella_google_leads.sql:78-166` and `zella_meta.sql:453-530` each implement their own lead intake: phone normalization, customer match or create, attribution JSON, `lead_submissions` row and `zella_create_callback`. They don't use the existing `zella_capture_lead` (`zella_workflows.sql:671`). [hidden link]
- `sql/zella_google_leads.sql:151-152` creates an auto-call `new_lead` callback for every Google lead with a phone number, with no consent check. `zella_meta.sql:506-518` calls only when the form carries consent. COM-14 ("the source alone never authorises a call") holds for one source and not the other. [hidden link]
- `sql/zella_google_leads.sql:125-129`, `zella_caller_verification.sql:848-852`, `zella_sms_sender.sql:52-56` and `zella_staff_sms.sql:62-64` hand-copy E.164 normalization, while `zella_normalize_e164` already exists (`baseline/05_functions_3.sql:203`). Separately, `zella_digits` (last 10 digits, `zella_workflows.sql:20`) is the identity used for consent matching. That makes two notions of "same number". [hidden link]
- `sql/baseline/05_functions_3.sql:3071-3080` (`zella_record_callback_attempt`, live; source `zella_workflows.sql:320-370`) queues the last-resort `callback_sms` after checking only `do_not_contact`, not `do_not_sms` or `contact_consents`. The text claim refuses it later, after it is already queued. [hidden link]
- `sql/zella_staff_ops.sql:131,135` and `zella_metrics.sql:24-26` test callbacks with statuses `'done','reached','failed'`, and customer requests with `'closed','cancelled'`, which their check constraints don't allow (`baseline/02_constraints.sql:110`, `zella_customer_requests.sql:14`). Terminal-state lists are guessed per query. [hidden link]
- `sql/zella_metrics.sql:76-77,122` count `automation_runs` with `'success'`, `'error'` and `'pending'`, which are not in `automation_runs_status_check` (`baseline/02_constraints.sql:43`). The report reads status words that can't occur. [hidden link]
- `sql/zella_review_sql_fixes.sql:2023` (`zella_calls_page`) marks a follow-up task done only for `done` or `cancelled`, so `skipped` and `failed` tasks show as open on the call. The earlier copy at `zella_batch3_pagination.sql:212` tested `'completed'`, which never exists. [hidden link]

### G. Booking and availability

- `sql/zella_voice_reliability.sql:40-46,73-82` makes booking concurrency depend on every path calling `zella_booking_lock` (a per-business advisory lock), added by text patch to 5 functions, and on `zella_scheduling.sql:245` taking it in the guard trigger. DB-9 asks for an exclusion constraint per business and resource. Today the rule holds only as long as each new path takes the lock. [hidden link]
- `sql/zella_scheduling.sql:248-250` decides that a booking needs a resource by matching substrings of service names (`position(lower(trim(n.service)) in lower(v_service))`) against the booking's free-text title and type. A rename in either place changes resource rules. [hidden link]
- `sql/zella_available_slots` is defined in both `zella_followups.sql:342` and `zella_onboarding.sql:53`, and `zella_slots_resource_blocks.sql` and `zella_holiday_availability.sql` patch it in place. Availability is the sum of several files in run order. [hidden link]

### H. Industry special cases in the voice and messaging path

- `sql/zella_brain.sql:380-394` builds the receptionist's safety lines with `case when v_key in ('dental','healthcare') ... when v_key = 'childcare' ...` (14 industry branches). The fix that reads them from `industry_configurations.safety_rules` (`zella_brain_safety_rules.sql`) is "built, not applied", so production still branches on industry (BIZ-10). [special case]
- `sql/zella_receptionist_industry_rules.sql:27-38` adds more industry branches (`'landscaping'`, `'insurance'`, `'beauty_salon'`, `'legal'`, `'healthcare'`) by string-replacing the CASE above. It is a code change per industry, and `zella_brain_safety_rules.sql` must stay byte-identical to it. [special case]
- `sql/zella_call_content_privacy.sql:19` and `zella_review_sql_fixes.sql:1245` hard-code the sensitive-industry slug list (`'dental','healthcare','pet-care-veterinary',...`). The industry keys at `zella_brain.sql:383` use another spelling (`'financial_services'` against `'financial-services'`). `zella_industry_data.sql:166` replaces the list with `industries.sensitive`, but the two older definitions remain and differ in which industries count. [hidden link]
- `sql/zella_review_sql_fixes.sql:2685` rewrites reminder templates only for `slug = 'dental'`, and `zella_tables.sql:644` switches a capability only for `slug = 'restaurant'`. These are data migrations keyed on one industry, not configuration. [special case]
- COM-5 (follow-ups in sensitive industries are drafts) is not checked by any follow-up claim (`zella_waitlist_offers.sql:85-150`, `zella_followup_emails.sql:88-190`). Only `zella_industry_act` (`zella_automation_completion.sql:188`) writes `message_drafts`, so the rule depends on which path queued the message. [hidden link]

## Fix ideas

- **Give every work-item table one shared life cycle (new migration).** Add a `zella_queue_*` set of functions over the
  shared columns `status` (pending/claimed/sending/done/unknown/skipped/dry_run/cancelled/dead_letter), `due_at`,
  `attempts`, `claimed_at`, `claim_token`, `lease_until` and `provider_ref`, with per-queue policy rows (lease,
  max attempts, backoff). Base it on `zella_billing_outbox_claim/_result`, which already gets this right. Then delete
  the per-table sweepers.
  - `zella_review_sql_fixes.sql:1482-1501`; `zella_staff_ops.sql:123-128`; `zella_outbound_calls.sql:143-147`; `zella_review_sql_fixes.sql:1181-1182,1888-1892`
  - `zella_caller_verification.sql:810`; `baseline/01_tables.sql` appointment_reminders (no claim columns)
  - `zella_meta.sql:540,571`; `zella_email_delivery.sql:69,142,153-157`; `zella_privacy_retention.sql:69-70,89`
  - `zella_workflows.sql:1161-1175`; `zella_review_sql_fixes.sql:1704-1726,1923-1936`; `zella_workflows.sql:285-318,337`
  - `zella_outbound_calls.sql:86-118` (dry_run becomes an end state; provider ref for callbacks; no `p_source` switch)
  - `automation_dead_letters` becomes the one dead-letter table for every queue
- **Make the dispatcher read each queue's own "due" function instead of copying its WHERE clause (new migration).** Each
  queue exposes `zella_<queue>_due_count()`, which uses the same predicate as its claim. Kind lists come from a
  `message_kinds` table that the n8n build reads at generation time.
  - `zella_dispatcher.sql:74-75,120-135`; `zella_dispatch_response.sql:56-57,125-126`; `zella_email_delivery.sql:106-107,172-174`
  - `zella_dispatcher.sql:31-48` (one `scheduled_jobs` table with group and args instead of two lists and the '200' case)
  - `zella_dispatcher.sql:16-17,89-99` (switch default off, no swallowed counters)
- **Create one send-check, `zella_send_check(business, customer, kind, channel)`, that owns business-active, opt-out
  (both stores), purpose (from `message_kinds`), contact window, frequency ceiling and sensitive-industry drafting,
  and run it inside the dispatch-boundary transaction that moves the item to `sending` (new migration).** Every claim
  and `zella_prepare_sms/_email` call it. Nothing takes `p_purpose` from a worker.
  - `zella_waitlist_offers.sql:96-125`; `zella_followup_emails.sql:101-172`; `zella_followup_texts.sql:36-47`; `zella_callback_sms.sql:22-33`; `zella_inbound_replies.sql:79-100`; `zella_outbound_calls.sql:50-67`; `zella_caller_verification.sql:785-808,820-864,887`
  - `zella_followups.sql:77`; COM-3, COM-4 and COM-15 gaps; `zella_customer_touches.sql:56-91` dedupe intervals
  - `zella_meta.sql:535-560`; `zella_messaging_extras.sql:130-150`; `baseline/05_functions_3.sql:3071-3080`
  - the 130 inline business-active checks and the 100 `America/New_York` fallbacks (`zella_business_tz(id)`)
  - COM-5 drafts (`zella_automation_completion.sql:188` and the follow-up claims)
- **Make opt-out one write that also cancels queued work in every queue (new migration).** `zella_record_consent` writes
  `contact_consents` and the flags for every customer matching the digits or email. A single trigger cancels
  pending **and claimed** items in follow-ups, reminders, callbacks and meta_outbox for that channel.
  - `zella_review_sql_fixes.sql:1958-1960`; `zella_workflows.sql:409-421`; `zella_message_courtesy.sql:184-191`
  - `zella_caller_verification.sql:796-803` (claims stop reading flags directly)
- **Keep one message-kind registry (table) holding purpose, channels, after-visit/check-in flag, policy key and
  withdraw-on rules (new migration).** It replaces the 7 hard-coded kind lists and the string patches that extend them.
  - `zella_customer_touches.sql:61`; `zella_message_types.sql:43`; `zella_message_courtesy.sql:116-148,186`; `zella_messaging_extras.sql:136-137`; `zella_dispatcher.sql:74-75`
- **Keep one terminal-status definition per table (a view or `zella_is_open_<table>(status)`), used by reports and sweepers (new migration).**
  - `zella_staff_ops.sql:131,135`; `zella_metrics.sql:24-26,76-77,122`; `zella_review_sql_fixes.sql:2023`
- **Keep one lead intake, `zella_capture_lead`, that every source calls with normalized fields, so consent,
  dedupe, attribution and the callback decision are made once (new migration).** Use `zella_normalize_e164` everywhere.
  - `zella_lead_capture.sql:37-158`; `zella_google_leads.sql:78-166` (no-consent callback); `zella_meta.sql:453-530`
  - `zella_google_leads.sql:125-129`; `zella_caller_verification.sql:848-852`; `zella_sms_sender.sql:52-56`; `zella_staff_sms.sql:62-64`
- **Make the live definitions reproducible from the repo: keep an apply-order manifest and a "current definitions"
  snapshot refreshed after each apply, and stop adding behavior by string patch.** Each change to a hot function
  should be a whole new version-guarded definition, as the generator and `zella_caller_verification.sql` already do.
  Remove or move the bundles that "re-run safely" into old versions.
  - `zella_voice_reliability.sql:51-62` and its 54 callers; `zella_customer_touches.sql:10-18,190-195`; `zella_message_settings_fix.sql:126`; `zella_channel_review.sql:106`
  - `zella_run_all.sql`; `zella_workflows.sql` (old defs); `zella_reminder_rules.sql:10` (lost behavior); `zella_tables.sql:613`
  - `zella_waitlist_offers.sql:85`, `zella_followup_texts.sql:20`, `zella_callback_sms.sql:6`, `zella_inbound_replies.sql:64` (wrapper name versus body name)
  - `generators/review_sql_fixes/gen.py` (inputs come from an isolated database, not the repo); `zella_dispatch_response.sql:14-17`
- **Remove the dead or stub parts (new migration).**
  - `zella_automation_runs.sql:5-20` (no consumer); `zella_email_delivery.sql:111-117` (retired claim); dispatcher lane `'owner-emails'`
- **Finish moving industry rules into configuration (new migration, after owner approval to apply the built fix).**
  - `zella_brain.sql:380-394`; `zella_receptionist_industry_rules.sql:27-38` (made obsolete by `zella_brain_safety_rules.sql`)
  - `zella_call_content_privacy.sql:19`, `zella_review_sql_fixes.sql:1245` (made obsolete by `industries.sensitive`); `zella_review_sql_fixes.sql:2685`; `zella_tables.sql:644`
- **Enforce bookings with constraints, not a lock convention (new migration, DB-9).** Use resource reservations with an
  exclusion constraint per business and resource, and resource needs keyed by service id, not by title substring.
  - `zella_voice_reliability.sql:40-46,73-82`; `zella_scheduling.sql:245-250`; `zella_followups.sql:342`, `zella_onboarding.sql:53`
