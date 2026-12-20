# Dedicated receptionist (owner decision D-276, 9 Dec 2026)

Built in stacked pull requests (plan: `docs/superpowers/plans/2026-12-09-dedicated-receptionist.md`). Nothing here has
been applied, deployed or switched on; each step needs the owner's approval on its own, with a backup before and proof
after (`NN-4`).

1. **AI evaluation runner** (`AI-15`, Q10, built first). Apply `sql/zella_ai_eval_runner.sql` (needs
   `sql/zella_ai_eval_admin.sql`, applied). No edge function or web app change; the admin AI testing tab shows its runs
   with no change. Verify: `select public.zella_eval_rule_checks() is not null;` as the server key, and
   `select count(*) from public.ai_eval_runs where mode = 'harness';` returns 0. Running it on production
   (`web/scripts/ai-eval-run.mjs --business <id>`) reads that business's settings and stores one row: a separate approval.
   Rollback: `sql/rollback/zella_ai_eval_runner_rollback.sql` (refuses while a harness run is stored). Tests:
   `tests/ai_eval_runner/run.sh`, `node --test tests/ai_eval_runner/harness.test.mjs`.
2. **Assistant deletions in the queue** (spec §3.5, §4.3). After `sql/zella_recording_per_plan.sql` (production has it
   since 14 to 15 Dec 2026; its two reasons `caller_opt_out` and `opening_not_finished` stay; rebuilt 20 Dec 2026).
   Apply `sql/zella_provider_deletions_assistant.sql`, then at
   once `sql/zella_provider_deletions_assistant_validate.sql` (the scan, under a weaker lock). Read committed; each gives
   up after a 2 second lock wait, changing nothing. Nothing is queued or sent. Verify:
   `select string_agg(pg_get_constraintdef(oid) || ' ' || convalidated, ' | ') from pg_constraint where conrelid = 'public.provider_deletions'::regclass and conname like 'provider_deletions_%_check' and conname in ('provider_deletions_object_kind_check', 'provider_deletions_reason_check');`
   shows `assistant` and `orphan`, both true. Rollback newest first: the validate rollback, then the main rollback
   (refuses while any assistant or orphan deletion row exists, finished ones included). Tests: `tests/provider_deletions_assistant/run.sh`.
3. **Knowledge base cap** (spec §5.6, REQ-KNW-08). Apply `sql/zella_knowledge_cap.sql` (read committed; 3 second lock
   wait). The cap takes effect when this file is applied: the price list v11 is in production (applied 9 Dec 2026 with `zella_pricing_versions.sql`, migrations `zella_max_b2_part2` and `zella_max_b2_part3`), so a
   business on Core, Nova, Apex or Custom is capped from then on; any other tier or no plan has no cap. One more thing
   changes at once: staff can no longer approve a knowledge answer, or edit one that is approved or processing, even to
   shorten it (owner, admin or manager only; owner, 9 Dec 2026, "Owner/admin/manager only"); staff can still archive one. Apply it before the web app with `web/src/knowledgeRoles.js`: an older page
   offers staff "Add an answer", which the server then refuses. Before
   applying, read only: `select count(*) from public.business_members where role = 'staff' and status = 'active';`
   to know who that affects. Verify: `select public.zella_knowledge_limit(id) from public.businesses limit 5;` as the
   server key returns `plan`, `contract` or `custom_default` for a business on Core, Nova, Apex or Custom, `none`
   otherwise. The Knowledge base page's "Words used" comes with the screens step. Rollback:
   `sql/rollback/zella_knowledge_cap_rollback.sql`. Tests: `tests/knowledge_cap/run.sh`.
4. **Saved receptionist records and the switch** (spec §4.1, §4.2, §7.2). Apply `sql/zella_dedicated_receptionist.sql`
   (read committed; 3 second lock wait). It adds the server-only tables `business_assistants` and
   `business_assistant_events`, the settings `dedicated_receptionist_live` (false), `dedicated_receptionist_scope`
   (`{"mode":"pilot","business_ids":[]}`) and `assistant_sync_per_minute` (30), and the admin reads. Nothing writes the
   tables yet and nothing reads the switch on a call: no call, page or provider changes. `live_switch_catalog` is in
   production (`sql/zella_live_switches.sql`, applied 9 Dec 2026 in deploy batch B3), so the first apply lists the
   switch there (two people to turn it on, one to turn it off). On a fresh database without that table, the row is
   skipped; applying this file again after `sql/zella_live_switches.sql` adds it (safe twice). Verify:
   `select key, value from public.platform_settings where key in ('dedicated_receptionist_live', 'dedicated_receptionist_scope', 'assistant_sync_per_minute') order by key;`
   shows `30`, `false` and the empty pilot, `select sort from public.live_switch_catalog where key = 'dedicated_receptionist_live';` returns 180,
   and `select count(*) from public.business_assistants;` returns 0. Turning the
   switch on and setting the scope are separate owner steps (spec §7.3 steps 5 and 9). Rollback:
   `sql/rollback/zella_dedicated_receptionist_rollback.sql` (refuses while a row or event exists, or the switch is on).
   Tests: `tests/dedicated_receptionist/run.sh` (59 checks), `tests/tenant_isolation/suite/dedicated_receptionist_test.sql`.
5. **The sync queue** (spec §3, §4.4). **Do not turn `dedicated_receptionist_live` on with this file alone:** its desired
   hash includes today's date, so every saved assistant would update daily. Part 3
   (`sql/zella_dedicated_receptionist_calls.sql`) removes that; the switch waits for it. Apply `sql/zella_assistant_sync_queue.sql` after step 4 and after
   `sql/zella_provider_deletions_assistant.sql` (step 2; read committed; 3 second lock wait). It adds the server-only
   queue functions and six triggers (on `agent_config_versions`, `knowledge_items`, `businesses` (2),
   `business_deletion_requests` and `provider_deletions`); nothing existing is replaced. The triggers only write
   `business_assistants` for businesses in scope, and the scope is the empty pilot, so nothing changes for any business
   until the owner sets one. A business whose assistant is `active` can't be deleted (`ASSISTANT_ACTIVE`); none is.
   No schedule is created: the `assistant-sync` worker (a later pull request) is what calls claim, dispatch and result,
   and with `dedicated_receptionist_live` off dispatch answers `dry_run`, so nothing is sent. Verify:
   `select public.zella_assistant_sync_claim(20);` as the server key returns `[]`, and
   `select count(*) from public.business_assistants;` returns 0. Rollback:
   `sql/rollback/zella_assistant_sync_queue_rollback.sql` (exact; keeps every row). Tests:
   `tests/assistant_sync_queue/run.sh` (81 checks), `tests/tenant_isolation/suite/assistant_sync_queue_test.sql`.
6. **Calls use the saved assistant** (spec §3.3, §5.1, §5.2). Apply `sql/zella_dedicated_receptionist_calls.sql` after
   step 5 (read committed; **2 second** lock wait, since `assistant_deliveries` is written on every call: on a lock
   timeout nothing changed, run it again when calls are quiet). It builds on production's `zella_assistant_for_call`
   (`86d2f66d`, after `sql/zella_calls_at_same_time.sql` and `sql/zella_payment_stop_calls.sql`; rebuilt on it 14 Dec
   2026 with the same two text changes) and refuses any other version (`VERSION_MISMATCH`). The saved prompt keeps
   three per-call parts out as Liquid variables: `zella_closures`, `zella_today` (the TODAY section of
   `sql/zella_ai_dates.sql`, production since 15 Dec 2026; added 20 Dec 2026) and `zella_notices`. Expand only: `assistant_deliveries` gains
   `delivery_mode` and `assistant_row` (check `NOT VALID`, no scan). With `dedicated_receptionist_live` off every call
   gets exactly today's answer and the same `config_hash`, now recorded `built`. Verify:
   `select md5(pg_get_functiondef('public.zella_assistant_for_call(text,text,text)'::regprocedure));` returns
   `e4ca56fd5136e16e2b1aebdf871e69e6`, and the next served delivery has `delivery_mode = 'built'`. Before the switch
   is ever turned on, the `voice-rules` edge function must learn the saved answer (`assistant_id` with `variables`,
   step 3's pull request) and the prompt change must pass the evaluation set (`AI-15`). Rollback:
   `sql/rollback/zella_dedicated_receptionist_calls_rollback.sql` (exact; keeps the two columns while calls recorded
   them). Tests: `tests/dedicated_receptionist_calls/run.sh` (45 checks, on production's state: the recorded copy plus
   `tests/lib/applied_unrecorded.sh`),
   `tests/tenant_isolation/suite/dedicated_receptionist_calls_test.sql`.
7. **`voice-rules` learns the saved answer** (spec §5.1; step 3 part 1). Deploy `voice-rules` (owner's approval, one
   deploy, `REL-7`) any time after step 6; with `dedicated_receptionist_live` off nothing changes (the database gives
   no saved answer). Verify: the deployed version equals the reviewed source, and a test call's log line reads
   `assistant` (built) as before. Tests: `web/supabase/functions/voice-rules/logic_test.ts`.
   All background work in steps 7 to 12 is **event-based, with a 15-minute safety sweep** (owner direction, 9 Dec
   2026): marking work wakes the worker once per debounced moment (step 12); timers only catch retries, back-off and
   stuck sends, and call nothing when nothing is due.
8. **What the workers need from the database** (spec §3.5 to §3.7). Apply `sql/zella_assistant_sync_worker.sql` after
   step 5 (read committed; 3 second lock wait). It changes `zella_assistant_sync_claim` by one exact text replacement
   (part 2's `8fe09ee4` -> `064078dbbd8b2d8b1c3c1cfce5e414c2`, archived) and adds `zella_assistant_queue_orphans` and
   `zella_provider_deletion_assistant_check` (server only). Verify:
   `select md5(pg_get_functiondef('public.zella_assistant_sync_claim(integer)'::regprocedure));` returns
   `064078dbbd8b2d8b1c3c1cfce5e414c2`. Rollback: `sql/rollback/zella_assistant_sync_worker_rollback.sql` (exact; keeps
   every queued row). Tests: `tests/assistant_sync_worker/run.sh` (44 checks),
   `tests/tenant_isolation/suite/assistant_sync_worker_test.sql`.
9. **Deploy `assistant-sync`** (owner's approval, one deploy, `REL-7`; `verify_jwt` off, the server key is compared in
   the function; secrets `VAPI_API_KEY` and `ZELLA_SERVER_SECRET_KEY` already exist for `provider-deletions`). Nothing
   is sent while `dedicated_receptionist_live` is off (the database answers `dry_run`). A harmless check (`REL-9`): a
   `GET` answers 405. It is woken by events, not polled: step 12 wires the wake and its safety net. No per-minute
   schedule exists or is wanted. Tests: `web/supabase/functions/assistant-sync/*_test.ts` (16) and the end-to-end cases
   in `tests/assistant_sync_worker/run.sh`.
10. **`provider-deletions` learns assistants** (spec §3.5). Deploy `provider-deletions` (owner's approval, one deploy,
   `REL-7`) after step 8: it calls `zella_provider_deletion_assistant_check`, and without step 8 that check can't be
   asked, so no assistant is deleted and the run answers 502 (`dispatch_failed`). How `provider-deletions` is woken is
   not changed by this work. Nothing is sent while `vapi_deletion_live` is off. Calls are
   unchanged. Tests: `web/supabase/functions/provider-deletions/handle_test.ts` (16) and
   `tests/provider_deletions_assistant_worker/run.sh`.
11. **Outgoing calls on the business's own assistant and number** (spec §5.4). Apply
   `sql/zella_dedicated_receptionist_outbound.sql` after step 6 (read committed; 3 second lock wait), then import the
   rebuilt `n8n/workflows/zella-outbound-calls.json` (its Plan node understands `mode: 'dedicated'` and holds). It
   builds on production's `zella_claim_callback_calls` (`6389cceb`) and `zella_claim_followup_calls` (`b5cfa7ee`) and
   refuses any other version. With `dedicated_receptionist_live` off every claim is exactly today's. Verify:
   `select md5(pg_get_functiondef('public.zella_claim_callback_calls(integer)'::regprocedure));` returns
   `d419da9af81ef16164afbc430f625d48` and `zella_claim_followup_calls(integer,text[])` returns
   `9b8bb557461beb30ee463b50401ec3eb`. **Do not have `calls_live` and `dedicated_receptionist_live` on together until the
   saved prompt's outgoing-call section has passed the evaluation set (`AI-15`, spec §7.3 step 10).** Rollback:
   `sql/rollback/zella_dedicated_receptionist_outbound_rollback.sql` (exact). Tests:
   `tests/dedicated_receptionist_outbound/run.sh` (30 checks), `tests/tenant_isolation/suite/dedicated_receptionist_outbound_test.sql`,
   `node n8n/test.mjs`.
12. **Event-based wake of `assistant-sync`, with a 15-minute safety sweep** (owner direction, 9 Dec 2026). Apply
   `sql/zella_assistant_sync_wake.sql` after step 8 (read committed; 3 second lock wait). `zella_assistant_mark_wanted`
   and `zella_assistant_mark_dirty` (part 2's `1e0d7b7d` and `0e63d89c` -> `f55da172` and `0f50335d`, archived) then
   call the function once per debounced moment (`net.http_post`, body `{ task: 'sync', not_before }`, the
   `X-Zella-Secret` made inside Vault as `zella_assistant_sync_secret`); the function answers 202 at once and runs at
   `not_before` (60 s after an edit, 10 s after a publish; a burst of edits makes one call). Nothing is called until
   the owner sets `assistant_sync_url` to the function's https address (owner's step). The safety net is two pg_cron
   jobs created **switched off**: `zella_assistant_sync_safety` (every 15 minutes: the slow sweep, then a call only
   when rows are due: retries, back-off, verifies, a send stuck 10 minutes) and `zella_assistant_sync_orphans` (daily
   03:17, only while `dedicated_receptionist_live` is on); turning each on is the owner's step. Verify:
   `select md5(pg_get_functiondef('public.zella_assistant_mark_dirty(uuid,text)'::regprocedure));` returns
   `0f50335d915e9923e95710e0715a5ca5`. Rollback: `sql/rollback/zella_assistant_sync_wake_rollback.sql` (exact; removes
   the jobs, the secret, the address setting and the wake log). Tests: `tests/assistant_sync_wake/run.sh` (33 checks),
   `web/supabase/functions/assistant-sync/wake_test.ts`. Provider fact to confirm on the first real run: the edge
   runtime keeps a background task (`EdgeRuntime.waitUntil`) alive for up to 70 s after answering.
