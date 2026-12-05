## Purpose
Tenant isolation audit finding F-06, queue 2 of the owner's option B (5 Dec 2026): follow-up texts are claimed with a work envelope and finished only with it (`TEN-13`, `ARC-4`, `AUT-2`). Before this, `zella_complete_followup_task` and `zella_skip_followup_task` acted on a task ID alone.

**Stacked on #713** (queue 1, reminders): the base is `claude/tenant-g4-reminders`, so this diff shows only queue 2. GitHub retargets it to `main` when #713 merges. It reuses #713's Check finish box.

## Why this differs from queue 1
`followup_tasks` also feeds the Follow-up Emails and Follow-up Calls workers. The two old completions also run inside the database for call tasks (`zella_sweep_stuck_calls`, the call result path). `sql/zella_contact_window.sql` (not applied) replaces both old completions under its own md5 guard. So **no existing function body changes**:
- The new completions check the envelope, clear the claim, then run the old functions in the same transaction. Every outcome rule stays in one place (`ARC-7`).
- A trigger refuses a token-less finish only on a task that was claimed with an envelope.

## What changes
- **`sql/zella_envelope_followup_texts.sql`**
  - Adds `claim_token_hash` (sha256 hex only, check constraint) and `claim_expires_at` (15 min) to `followup_tasks`. `claimed_at` already exists.
  - Adds the claim `zella_claim_followup_texts_enveloped(p_limit, p_kinds)`. It wraps `zella_claim_followup_texts`. The envelope carries `business_id`, `work_item_id`, `kind 'followup_text'`, `subject_id` (the customer), `idempotency_key 'task:'||id`, `claim_token` and `claim_expires_at`. The old text claim is revoked from `service_role`.
  - New completions `zella_complete_followup_task(p_task_id, p_business_id, p_claim_token, p_outcome, p_notes, p_retry_in_minutes)` and `zella_skip_followup_task(p_task_id, p_business_id, p_claim_token, p_reason)`:
    - Another business's task raises `TENANT_MISMATCH` (23514).
    - Not `in_progress`, or the token's hash differs: returns `CLAIM_LOST` and changes nothing.
    - Otherwise the hash is cleared and the old function runs and answers. If it raises (`BAD_OUTCOME`), everything rolls back and the claim stays.
    - A late finish with the current token is recorded (`BIZ-5`).
  - Trigger `zella_followup_envelope_guard`. It is a BEFORE UPDATE OF status trigger with `WHEN (old.claim_token_hash is not null and new.status is distinct from old.status)`. The function uses `search_path ''`, is not SECURITY DEFINER, and no role can execute it directly.
    - A move to `cancelled` is always allowed (`NN-8`, `COM-6`).
    - A move after `claim_expires_at` is allowed (the reapers).
    - Both of those clear the hash, so the late worker gets `CLAIM_LOST`.
    - Anything else raises `CLAIM_TOKEN_REQUIRED`.
- **n8n (`n8n/src` only, rebuilt)**
  - The Follow-up Texts workflow uses the enveloped claim, and `sms-task-plan.js` carries the envelope on every path.
  - `Finish follow-up` merges the Plan envelope into every finish body, and `Check finish` runs last.
  - The shared check file is renamed `reminder-finish-check.js` → `work-finish-check.js`. Its wording is now generic: "Finish refused: …".
  - The rebuild touches only `zella-followup-texts.json`, plus that check box's code in `zella-sms-sender.json` and `zella-email-sender.json` (`AUT-8`, diff checked).
- **Docs:** ARCHITECTURE §6.9 (queue table and the shared-table rule), MEMORY, SCHEMA_STATUS, DEPLOY_ORDER ("Work envelope: follow-up texts"), n8n/README, N8N_Workflows.

## Every writer of `followup_tasks.status`, and what happens on a claimed text task
These are the 34 live functions found by catalog search on production's structure. No edge function writes the table, and the web app only reads it. n8n writes only through the functions below.

| Writer | On a claimed (`in_progress`, hashed) text task | Test |
|---|---|---|
| New `zella_complete_followup_task` / `zella_skip_followup_task` (envelope) | finishes it with the right token; `CLAIM_LOST` or `TENANT_MISMATCH` otherwise | yes |
| Old `zella_complete_followup_task(uuid,text,…)` / `zella_skip_followup_task(uuid,text)` | **intended refusal**: `CLAIM_TOKEN_REQUIRED`, nothing changes | yes |
| Same old functions on email tasks (Follow-up Emails) and call tasks (Follow-up Calls, `zella_sweep_stuck_calls`, the call result path) | not affected (no hash) | yes (email finish, call reaper) |
| `zella_recover_orphaned_work`, `zella_check_engine_health` (30 min reapers) | allowed: the claim expired at 15 min, so the reaper takes it over and clears the hash; the late worker gets `CLAIM_LOST` | yes, both |
| `zella_erase_customer` (DSR) | allowed: moves it to `cancelled` | yes, see note below |
| Deleting rows (business purge, customer delete cascade) | never blocked (the trigger is on UPDATE only) | yes |
| `zella_release_call` (call worker) | **intended refusal** if ever pointed at a claimed text task; it is only used for call tasks | not reachable from a text flow |
| `zella_mark_call_placed` | no status change | n/a |
| Staff and lead paths: `zella_cancel_followup_task`, `zella_set_lead_stage`, `zella_set_quote_status`, `zella_cross_sell_delete` | touch only `pending` tasks: no change and no error for the person (never `CLAIM_TOKEN_REQUIRED`) | yes (cancel, lead stage) |
| `zella_admin_message_retry`, `zella_retry_failed` | touch only `failed` tasks | n/a |
| Triggers: booking withdrawn, business status and lifecycle, do-not-contact, cross-sell booked, no-show requeue, welcome superseded | touch only `pending` tasks | n/a |
| The claims (texts, emails, calls, tasks) | claim only `pending` tasks | n/a |
| Inserts (queue functions, inbound keywords, offers, callbacks) | new rows, no hash | n/a |

**Stuck `in_progress` text tasks (ARC-4):** two reapers already return them after 30 minutes (`zella_recover_orphaned_work`, `zella_check_engine_health`). They do this without asking the provider first. The message log's dedupe key `task:<id>` stops a second text for the same task. That is named as a gap in the SQL header.

## Tests (isolated Postgres only, `QA-1`)
- **Red first.** The suite file's first case failed on production's state: "B's text task was finished by ID alone, no envelope". The 7 new n8n cases (6 new plus one updated assertion) failed before the code changed.
- **`tests/tenant_isolation/suite.sh`: ALL PASSED** (2 suite files: reminders and follow-up texts). The follow-up text cases cover:
  - mixed A/B (`TENANT_MISMATCH`, 23514);
  - A's token, no token and a made-up token (`CLAIM_LOST`);
  - a refused outcome rolls back and keeps the claim;
  - a late finish is recorded, and its replay gets `CLAIM_LOST`;
  - a reclaim makes the old token `CLAIM_LOST`;
  - staff cancel and lead stage cause no error and no change;
  - a direct write on an unexpired claim is refused;
  - both reapers take over an expired claim;
  - a cancel clears the claim;
  - the erasure path, and deleting a claimed row;
  - an email task and a call task finish the old way;
  - anon and authenticated get no access.
- **`tests/envelope_followup_texts/run.sh`: 20 passed, 0 failed.**
  - Apply, apply twice, and the read committed guard.
  - `ROWS_CLAIMED`, `ROLLBACK_DRIFT` and `VERSION_MISMATCH`.
  - The rollback is exact (production's fingerprint comes back) and restores the old claim grant. It rolls back twice and applies again.
  - With `sql/zella_contact_window.sql` applied before and after: both apply, the old claim stays closed, and the behavior checks pass.
- **`tests/envelope_reminders/run.sh`: 20 passed, 0 failed** (queue 1 still green on this branch).
- **`node n8n/test.mjs`: 523 passed, 0 failed** (after #713's review fixes were merged in, normal merges 32759f42 and 3c6dce7d). Two existing assertions now expect the new state: the follow-up claim URL, and the "keeps its own finish" check moved to Follow-up Emails.
- **Not run:** a real n8n import.

## Things to know
- **Untyped positional SQL calls.** A positional call with untyped literals, such as `select zella_complete_followup_task('…', '…', '…', 'sms_sent')`, resolves to the **old** six-argument signature. PostgREST and n8n call by argument name, and typed arguments resolve correctly, so this affects only hand-written SQL. Use named arguments there; the tests do.
- **Pre-existing defect found, not in scope (reported):** `zella_erase_customer` sets `customers.qualification = null`, but that column is NOT NULL on production's structure. So a customer erasure (DSR, `PRV-5`) fails after its task step. The test proves the envelope guard never refuses the erasure's task step: the erasure fails only at `qualification`, and the step itself is run and checked on its own.
- Members still read their own business's tasks. `web/src/BusinessProfile.jsx` selects `*`, so a member can see the hash of a claim token for their own business. A hash of 32 random bytes cannot be turned back into the token, and finishing a task needs the service credential anyway.

## Production impact
**Not applied; owner approval needed (`NN-4`).** Apply after #713's steps (DEPLOY_ORDER):
1. Switch off Follow-up Texts and wait 5 minutes.
2. Read-only check: 0 `sms` tasks `in_progress`.
3. Apply the file.
4. Import the rebuilt Follow-up Texts workflow, and the two reminder senders (wording only), then switch them back on.

No live switch changes, and nothing is sent. Follow-up Emails and Calls are unchanged. Run data: Follow-up Texts keeps no run data at all, successful, failed or manual (`NO_SAVED_RUNS` for every envelope flow, from #713's review fix 9b9408de). So a claim token never stays in n8n. `Finish follow-up` adds the envelope only to the two follow-up completions.

## Rollback
1. Switch the workflow off and wait 5 minutes.
2. Run `sql/rollback/zella_envelope_followup_texts_rollback.sql`. It refuses with `ROWS_CLAIMED` while a task holds a claim. It drops exactly what the file added and grants the old text claim back. No function body needs restoring.
3. Import the previous workflow and switch it back on.

## Known gaps (named, not fixed here)
- `TENANT_MISMATCH` is raised but not recorded yet (REC not merged). A follow-up adds the record call.
- The reapers retry an expired text task without asking the provider first (`ARC-4`). The dedupe key stops a second text.
- Follow-up emails and calls, callbacks and call results, emails and internal queues still finish by ID alone until their own PRs.

Rules: TEN-3, TEN-4, TEN-13, TEN-15, ARC-4, ARC-7, AUT-2, AUT-3, AUT-8, AUT-9, AUT-10, OBS-1, BIZ-5, NN-4, NN-8, NN-11, COM-6, PRV-5, SEC-5 to SEC-9, SEC-14, DB-1 to DB-4, DB-6, DB-12, QA-1, QA-3.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
