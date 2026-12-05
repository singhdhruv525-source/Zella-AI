# G4 plan, queue 1: appointment reminders (F-06, TEN-13). Status: sent to specialist af24eecbb856c99cf, WAITING for OK. Nothing built.
Worktree scratchpad/tenant/g4/wt, branch claude/tenant-g4-reminders from origin/main 812766f6. DB prefix zt4_.

Facts (main 812766f6):
- Live claim: zella_claim_reminders(integer,text), latest applied in sql/zella_caller_verification.sql:769.
  Unapplied sql/zella_contact_window.sql ALSO replaces it (md5 guard, two accepted versions). It re-grants nothing on (integer,text).
- Live completions: zella_complete_reminder(uuid,boolean,text) baseline 05_functions_2.sql:1265; zella_skip_reminder(uuid,text)
  baseline 05_functions_4.sql:1632. No other file redefines them. No SQL, edge or web caller; only n8n.
- Grants: all three to service_role only (12_function_grants.sql 284, 296, 810).
- n8n: SMS Sender and Email Sender (build.mjs smsFlow, lines ~273/282); finish bodies built in sms-plan, sms-decide,
  sms-after-log, sms-after-send, email-plan, email-decide, email-after-log, email-after-send, mailbox-result; one shared
  finishNode (build.mjs:164). Workflow executionTimeout 300 s.
- No sweep returns stuck 'sending' reminders today (separate gap).
- REC (G6, zella_record_tenant_mismatch) is not on main; G6 has it uncommitted.

Plan:
1. sql/zella_envelope_reminders.sql (+ rollback): read committed check, zella_schema_change lock, md5 guards (inner claim:
   live or contact_window version; complete and skip: baseline md5).
   Columns on appointment_reminders: claim_token_hash text (sha256 hex, check length 64), claimed_at, claim_expires_at.
2. New claim zella_claim_reminders_enveloped(p_limit,p_channel): calls the inner claim (rules stay in one place, ARC-7;
   contact_window still applies on top), then per row stores hash, claimed_at, expires now()+15 min, and adds
   envelope {business_id, work_item_id, kind 'appointment_reminder', subject_id appointment_id, idempotency_key
   'reminder:'||id, claim_token, claim_expires_at}.
3. New completions (overloads): zella_complete_reminder(p_reminder_id,p_business_id,p_claim_token,p_ok,p_error default null),
   zella_skip_reminder(p_reminder_id,p_business_id,p_claim_token,p_reason). Lock row; business differs -> TENANT_MISMATCH
   (23514); token missing/differs, status not sending, or expired -> returns 'CLAIM_LOST', nothing changes; else old outcome
   logic, token cleared.
4. Old signatures: queue moves in this PR, so refused at once: complete/skip old bodies raise CLAIM_TOKEN_REQUIRED, old
   claim revoked from service_role (wrapper still calls it as owner). Drop in the contract PR after all queues move.
5. Deploy: owner deactivates both senders, waits 5 min, pre-apply check (0 reminders in 'sending'), apply, import rebuild, activate.
6. n8n: plans add envelope {p_business_id,p_claim_token}; reminder Finish node merges $('Plan').item.json.envelope;
   claims call the enveloped claim. Rebuild changes only zella-sms-sender.json and zella-email-sender.json.
7. Tests: proof F-06 flips to PASS; suite file suite/work_envelope_reminders_test.sql (mixed A/B tokens, stale, expired,
   replay, tokenless, happy path); tests/envelope_reminders/run.sh; n8n/test.mjs cases.

## State 5 Dec 2026 (end of shift)
Specialist approved with 9 changes (all built). PR #713 open, head 2748273ed89e90315e6aa3e25c842e601fe0232b, sent to
specialist af24eecbb856c99cf for pass/fail. Tests: proof F-06 PASS; suite ALL PASSED; tests/envelope_reminders/run.sh
20/20; n8n/test.mjs 494/0. All zt4_ databases dropped. Next: answer specialist / CodeAnt findings on #713; then queue 2
(follow-up texts) on a new branch claude/tenant-g4-followup-texts, same pattern (plan to specialist first).

## Update
- #713: specialist PASS at 2748273e. PR body now names the replay change (CLAIM_LOST instead of stored status); head unchanged.
- Queue 2 (follow-up texts) plan sent to specialist; WAITING for OK. Key design: wrap claim and completions (contact_window
  replaces the old bodies), BEFORE UPDATE OF status trigger on followup_tasks refuses token-less finishes of claimed rows
  (cancel always allowed, NN-8), stacked branch claude/tenant-g4-followup-texts on claude/tenant-g4-reminders.
- Commit trailer exactly: Co-Authored-By: Claude <noreply@anthropic.com> / Claude-Session: https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
- Queue 2 built: PR #716 (stacked, base claude/tenant-g4-reminders), head decc66d2. Suite ALL PASSED (2 files);
  envelope_followup_texts/run.sh 20/20; envelope_reminders/run.sh 20/20; n8n 501/0. Sent to specialist.
  Found: zella_erase_customer fails on NOT NULL customers.qualification (pre-existing, reported).
  Next: queue 3 (callbacks and call results, provider call ID matched) plan to specialist first.
- #713 CodeAnt fixes (paced finish, DEPLOY_ORDER rollback, NO_SAVED_RUNS): head 9b9408de; threads answered. Merged into
  #716 (normal merge): head 32759f42. n8n 500/0 (#713), 507/0 (#716). #716 parked by specialist; queue 3 not started.
  Gap passed on: zella_business_email_paced (unapplied business_email_caps) requeues by ID alone.
- #713 nitpicks: Check finish never throws (Raise refusal alert step), tests run embedded code; head df4f57ea.
  Merged into #716: head 3c6dce7d. n8n 509/0 (#713), 523/0 (#716). All zt4_ DBs dropped.
