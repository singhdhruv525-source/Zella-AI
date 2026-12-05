## Purpose
Tenant isolation audit finding F-06, queue 1 of the owner's option B (5 Dec 2026): appointment reminders are claimed with a work envelope and finished only with it (`TEN-13`, `ARC-4`, `AUT-2`). Before this, `zella_complete_reminder` and `zella_skip_reminder` acted on a reminder ID alone. Anyone holding the service credential, or a replayed worker message, could finish another business's reminder, and a late worker could overwrite a newer claim.

## What changes
- **`sql/zella_envelope_reminders.sql`**
  - Adds `claim_token_hash` (sha256 hex only, check `^[0-9a-f]{64}$`), `claimed_at` and `claim_expires_at` (15 min) to `appointment_reminders`.
  - Adds the claim `zella_claim_reminders_enveloped(p_limit, p_channel)`. It runs the existing claim, so every send rule stays in one place (`ARC-7`) and `sql/zella_contact_window.sql` still applies in either order. Each claimed row gets an `envelope`: `business_id`, `work_item_id`, `kind`, `subject_id`, `idempotency_key`, `claim_token`, `claim_expires_at`. The token is 32 bytes from `extensions.gen_random_bytes` and is never stored. The hash is never returned.
  - New completions `zella_complete_reminder(p_reminder_id, p_business_id, p_claim_token, p_ok, p_error)` and `zella_skip_reminder(p_reminder_id, p_business_id, p_claim_token, p_reason)`:
    - Another business's reminder raises `TENANT_MISMATCH` (errcode 23514).
    - Not in `sending`, or the token's hash differs: returns `CLAIM_LOST` and changes nothing.
    - Otherwise today's outcome, and the hash is cleared, so a replay gets `CLAIM_LOST`.
  - **Behavior change (accepted by the tenant isolation specialist):** a repeated finish after success now answers `CLAIM_LOST` instead of the stored status (the old function answered e.g. `sent`). Check finish counts it with no alert.
  - A completion with the **current** token is accepted after `claim_expires_at` while no newer claim replaced it, so a real send is never lost (`BIZ-5`, `NN-11`).
  - This queue moves now, so a completion without a token is refused at once. The old `(uuid,boolean,text)` and `(uuid,text)` completions raise `CLAIM_TOKEN_REQUIRED`, and the old claim is revoked from `service_role`. Dropping the old signatures is the contract step, after every queue has moved (`DB-6`).
- **n8n (`n8n/src` only, rebuilt)**
  - The SMS Sender and Email Sender claim with the enveloped claim.
  - The Plan steps keep `{p_business_id, p_claim_token}`.
  - The `Finish reminder` box adds the Plan envelope to the two reminder completions only (one place for every path). Any other finish, such as `zella_business_email_paced` for a paced mailbox email, keeps its own arguments (review fix 9b9408de).
  - A new last box, `Check finish` (`reminder-finish-check.js`), counts each answer in one run outcome (`OBS-1`). `CLAIM_LOST` is counted and stops there: no retry, no per-item alert. A refused finish (`TENANT_MISMATCH` above all) never stops the run, because with `executionOrder: v1` the box runs once per branch. It hands one urgent alert to a new `Raise refusal alert` step (`zella_platform_alert`, as Failure Alert does; 3 tries; review fix df4f57ea) (`AUT-9`). It names only error codes (`SEC-14`).
  - The rebuild changes only `zella-sms-sender.json` and `zella-email-sender.json`, and only the claim URL, the Plan code, the finish body and the new box (`AUT-8`, diff checked).
- **Docs:** ARCHITECTURE §6.9 (the move and the queue status table), MEMORY, SCHEMA_STATUS, DEPLOY_ORDER ("Work envelope: reminders"), n8n/README, N8N_Workflows.
- **Tests:** `tests/tenant_isolation/suite.sh` and `suite/fixture.sql` are byte-identical copies from #711, so the two PRs merge in either order.

## Tests (isolated Postgres only, `QA-1`)
- **Red first:** proof F-06 (`tests/tenant_isolation/proof_test.sql`, PR #709) was `KNOWN FAIL` on production's state. After this file it is `PASS` (`CLAIM_TOKEN_REQUIRED`). The new suite file failed without the migration (the enveloped claim did not exist).
- **`tests/tenant_isolation/suite.sh`: ALL PASSED** (1 suite file, `work_envelope_reminders_test.sql`). It covers:
  - A's envelope on B's reminder;
  - B's token under A, and A skipping B's reminder (`TENANT_MISMATCH`, errcode 23514);
  - A's token, no token and a made-up token on B's own envelope (`CLAIM_LOST`, untouched);
  - a late completion with the current token is recorded, and its replay gets `CLAIM_LOST`;
  - a claim replaced by a reclaim gets `CLAIM_LOST` for the old token, and the new token finishes it;
  - C fails only its own reminder, and only C is told;
  - the old claim is closed and the old completions refuse;
  - anon and authenticated can run none of it.
- **`tests/envelope_reminders/run.sh`: 20 passed, 0 failed.**
  - Apply, apply twice, and the read committed guard.
  - `VERSION_MISMATCH` and `ROLLBACK_DRIFT` on a drifted function, and `ROWS_CLAIMED` while a reminder holds a claim.
  - The rollback is exact: production's structure fingerprint comes back and the old claim grant is restored. It rolls back twice, then applies again with the behavior checks passing.
  - With `sql/zella_contact_window.sql` applied before and after: both apply, the old claim stays closed, and the behavior checks pass.
- **`node n8n/test.mjs`: 509 passed, 0 failed** (after review fixes 9b9408de and df4f57ea; the Check finish tests run the code embedded in each generated workflow). One existing assertion now expects the enveloped claim URL instead of the old one.
- **Not run:** a real n8n import (the repo's n8n tests do not import into n8n). `tests/workflows/salon_launch.mjs` runs on a staging copy without this migration, so it still calls the old claim. It needs updating when this is applied to staging.

## Production impact
**Not applied; owner approval needed (`NN-4`).** The database file and the two workflow imports go together (DEPLOY_ORDER):
1. Switch both senders off and wait 5 minutes.
2. Read-only check: 0 reminders in `sending`, and the md5s match.
3. Apply the file.
4. Import the rebuilt workflows and switch them back on.

No live switch changes, and nothing is sent.

How long the sender workflows keep run data (`AUT-10`): **neither sender keeps any run data**, whether successful, failed or manual (`NO_SAVED_RUNS`; review fix 9b9408de). So a claim token never stays in n8n after its run. Failure Alert still raises the platform alert.

## Rollback
Docs: DEPLOY_ORDER, step 5.
1. Switch both senders off and wait 5 minutes.
2. Run `sql/rollback/zella_envelope_reminders_rollback.sql`. It puts back the exact old bodies (baseline md5s `d94c4eaa…`, `1145a569…`) and the old claim grant, and drops the new functions and columns.
3. Import and switch on the previous workflow versions **only if the rollback succeeded**.
4. If it refuses with `ROWS_CLAIMED`, never switch the previous workflows on. Stop and report: a person checks each reminder still in `sending`, and finishing one is an owner-approved data change.

## Known gaps (named, not fixed here)
- A `TENANT_MISMATCH` refusal is raised but not yet written to the shared refusal log (group REC, `zella_record_tenant_mismatch`, not merged). A follow-up adds the record call.
- Nothing returns a reminder stuck in `sending` to the queue or marks it unknown (`ARC-4`). The tenant isolation specialist has passed this to main as its own item.
- The other queues (follow-up texts, callbacks and call results, emails, internal queues) still finish by ID alone until their own PRs.

Rules: TEN-3, TEN-4, TEN-13, TEN-15, ARC-4, ARC-7, AUT-2, AUT-3, AUT-8, AUT-9, AUT-10, OBS-1, BIZ-5, NN-4, NN-11, SEC-5 to SEC-9, SEC-14, DB-1 to DB-4, DB-6, DB-12, QA-1, QA-3.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
