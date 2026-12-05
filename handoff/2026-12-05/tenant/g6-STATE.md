# G6 engineer state (updated by G6 successor, 5 Dec 2026; new DB prefix zt6b_) (tenant isolation: provider binding, quarantine, mismatch record) - handback 5 Dec 2026
Boss: tenant isolation specialist af24eecbb856c99cf (successor of a72487affb89348cc). Send plans, PR links, heads there.
DB prefix zt6_ (template zt6_live via ZPG_TEMPLATE=zt6_live; build_live may fail once with "tuple concurrently updated": retry).
Locator: scratchpad/tenant/g6where.sh <fn> (latest applied definition). Never run full tests/security/run.sh (shared zsec_* names);
run single security cases in own restore (see command pattern: restore.sh zt6_sec + suite MIGRATIONS + file, then the *_test.sql).

## PR 1 REC / F-13: #712, branch claude/tenant-g6-rec, worktree scratchpad/tenant/g6rec, head c35a6874 (NEEDS FINAL REVIEW)
- sql/zella_tenant_mismatch_log.sql + rollback; tenant_mismatches (trusted_business_id, other_business_id; NO business_id col, TEN-8 export);
  zella_record_tenant_mismatch(jsonb) (service role, row + one grouped urgent 'tenant_mismatch' alert);
  zella_refuse_tenant_mismatch(jsonb) (raises 'TENANT_MISMATCH: <reason>' errcode 23514, DETAIL sanitized; service role only; writes nothing);
  zella_tenant_mismatch_clean(jsonb). md5s: clean c5bc92aa... (was a7838bd3), record 671cb4f5..., refuse 22cd6366..., append_only 75294369...
- Tests: tests/tenant_mismatch_log/run.sh 15/15; tests/security/tenant_mismatch_test.sql PASS (own restore). Specialist passed all but TEN-8 (fixed at c35a6874).
- Wait for specialist pass and CodeAnt review on c35a6874; answer findings.

## PR 2 every-business STOP (D-178): #714, branch claude/tenant-g6-stop, worktree scratchpad/tenant/g6, head dd7c7b6c (NEEDS FINAL REVIEW)
- sql/zella_shared_number_stop.sql + rollback (IN_USE when another fn calls rule; ROLLBACK_DRIFT; keeps inbound_sms_routes if rows).
  md5s: keyword 0276cafa78919152e37bccd086becb50, e164 fef9a91ba4db8e2acfdefb966ac3dbba, shared 32b4edd2b9b586db9722c364afcf2e71,
  stop d7daaadd1c406a74050f629f03ff48c6, route cc0ecaaf3a1296da38b363011a47f442. texting_inbound self md5 now bebfccdb3557921a25fd7c8b78aa89f1.
- Tests: tests/shared_number_stop/run.sh 23/23 (DB=zt6b_sns ZPG_TEMPLATE=zt6_live; drop after); texting_sender 70/70 (DB=zt6b_ts);
  tenant suite ALL PASSED (ZTI_SUITE_DB=zt6b_suite); n8n 479/0. Body: scratchpad/tenant/g6-stop-prbody.md.
- Sent to specialist for review (conditions a-e); reported to main. Next: specialist verdict + CodeAnt findings on dd7c7b6c.
- #712: specialist PASS at c35a6874. CodeAnt reviewed 3131f63: 2 inline + 1 nitpick, all valid, fixed in 3fe63fbd (phones in any
  format redacted; table guard + DEPLOY_ORDER check compare name:type:nullable:default). clean md5 now c5bc92aa36edbd74517da88a9ced1dd5.
  Replied to threads 4811357660, 4811357667 and issue comment (nitpick). Tests 15/15 + security case PASS. Asked specialist to re-pass.
  NEXT: specialist pass on 3fe63fbd; CodeAnt review on 3fe63fbd; report NEEDS FINAL REVIEW at 3fe63fbd to main.
- #714: CodeAnt review started 14:15 on dd7c7b6c; answer its findings; wait for specialist verdict.

## Later PRs (approved plan): F-07, F-11, F-12
- F-07: zella_ingest_event (prod md5 1c415e9d9d1667bf946ece17793e73d5, baseline 05_functions_2.sql:3076): business-owned 'to' must map to p_business_id
  else return {ok:false,error:'business_mismatch'} + zella_record_tenant_mismatch (actor webhook); unmapped -> quarantine (F-11);
  SHARED NUMBER: owner chose (a) keep today's handling, compare and log as shared number, never quarantine. message.received sms needs 'to'.
  Revoke zella_handle_inbound_sms_keyword from service_role (route function reaches it as definer). gateway-validate.js / gateway-map.js replies.
- F-11: quarantined_events table + one grouped alert 'provider_event_quarantined'; used by zella_receive_inbound_email_signed (patch the wrapper,
  prod md5 d14eabc82402a91957326778f881f202, not zella_receive_inbound_email which unapplied inbound_email_sender.sql guards), ingest unmapped,
  and the 2 inbound call entries (assistant request 05_functions_1.sql:2452, end of call report 05_functions_3.sql:3006/3245 - confirm which).
- F-12: zella_report_unanswered (prod md5 06fe40bb727e608904098e3df4f17e7b, 05_functions_3.sql:3804): if p_business_id given and call by
  external_call_id belongs to another business -> record mismatch (actor call, reason call_other_business) and return null (callers swallow errors).

## Notes for F-07 / F-11 / F-12
- F-07 and F-12 call zella_record_tenant_mismatch from #712: branch from claude/tenant-g6-rec (or wait for its merge) and say so in the PR.
- In suite tests, after set local role service_role also reset request.jwt.claims to {"role":"service_role"} (zella_record_consent checks the signed-in user).
- Copy tests/tenant_isolation/suite.sh + suite/fixture.sql byte-identical (blob 16abcde7 for suite.sh).
- automation_events.source check: database, vapi, telnyx, website, meta, email, calendar, staff, n8n, billing, system.

## Update after handback (5 Dec 2026)
- #712: specialist PASS at 3fe63fbd; PR body now names the redaction side effect (non-UUID provider IDs). Needs CodeAnt on 3fe63fbd.
- #714: specialist FAIL at dd7c7b6c on test hygiene only; fixed at 7ac5a29e (DB=zt6b_sns_$$, trap drop on EXIT), 23/23. Sent for re-pass.
  Accepted limits, to close in F-07: the old handler's second STOP word list; two opt-out rows for the event's business.
- #714 head 271a3ea2: CodeAnt findings on dd7c7b6 fixed. PGHOSTADDR was already fixed at 7ac5a29e; the rule now counts only texts
  sent from the shared number (a null sender counts as shared), rule md5 8ae0ce002081119c1c7b5542bd6d7ef8; DEPLOY_ORDER nitpick fixed.
  Replied to threads 4811395367 and 4811404231 and the issue comment. Specialist is now a1f9b0b5ee7a7d402; sent it the new head for re-pass.
  Tests: sns 23/23, texting_sender 70/70, suite ALL PASSED, n8n 479/0.
- Coordinator chose option (a): #714 stays at 271a3ea2 (specialist PASS; waiting for CodeAnt on that head). Push nothing to #714.
- ADDED TO F-07 SCOPE: in zella_shared_number_stop, a from_number that zella_sms_e164 can't read (e.g. '') must count as the
  shared number (NN-8). Condition: coalesce(public.zella_sms_e164(m.from_number), v_shared) = v_shared or v_shared is null.
  TDD: add a business whose text has from_number '' to tests/shared_number_stop/run.sh; it must be opted out. Update the rule
  md5 in the file, its rollback and sql/zella_texting_inbound.sql. Also close in F-07: the old handler's second STOP word
  list, and the two opt-out rows for the event's business.
- #712 head e0b6575d: CodeAnt P2s (issue comment 7439698058) fixed. The rollback checks the table (columns, enabled trigger,
  row security) before dropping it, else ROLLBACK_DRIFT. Key allowlist: known ID names only (27, incl. provider_call_id); others
  are stored as other_<n>. clean md5 is now 71898580f780e2fc9c6746578482b296 (F-07/F-12 callers must use allowlisted key names, e.g.
  event_id, provider_event_id, call_id, external_call_id). Tests 17/17 + security PASS. Answered in issue comment 7440011997;
  sent to specialist a1f9b0b5ee7a7d402 for re-pass; reported NEEDS FINAL REVIEW at e0b6575d to main.
- #712 head 81cc9e0d: CodeAnt P2s on e0b6575d (comment 7440103635) fixed. Values are kept only if a UUID or a provider token
  (prefix 1-12, separator [._:-], at least one digit, under 7 digits), so names are redacted; the rollback locks the table before
  counting. clean md5 is now 7478bd81da2e8896a3bb33aa1c7007bc. Tests 18/18 + security PASS. Replied in comment 7440243543. Sent to
  the specialist; NEEDS FINAL REVIEW at 81cc9e0d reported to main. F-07/F-12 callers: ID values must be UUIDs or provider tokens.
- #712: specialist PASS at 81cc9e0d (18/18). Optional, not a blocker: if the file is touched again, add a lock_timeout with a clear
  LOCK_BUSY message to the rollback's access exclusive lock. Not pushed (the owner's priority is closing PRs).

## Added by tenant specialist 3 (main's instruction, 5 Dec 2026): F-07 scope also includes ARC-7 phone helper unification
#714 (merged) added zella_sms_e164 beside #715's zella_sms_destination and prepare's +E.164 rule. They differ slightly:
zella_sms_e164 requires a leading digit 1-9 and allows a '+' after leading spaces. F-07 makes one helper and moves every
caller to it, test-first, with cases for each difference (and the from_number '' NN-8 case already listed above).
- #712 head 44a02f7b (merged origin/main 2117f5d5; #713 and #714 are merged). Fixed CodeAnt 7440281243 and the earlier constraints
  finding: function/reason known codes only (pg_proc name or n8n_/edge_ adapter; <thing>_id(s)/_other_business or a general code);
  clean is STABLE, md5 e545ade045c4f6f77cb946fff3e7c110; whole-table fingerprint md5 8a35c7e22aa9aaa637e18ea94aed59cb in the
  apply guard, the rollback and the DEPLOY_ORDER check; rollback lock_timeout 5s -> LOCK_BUSY. Tests 20/20 + security PASS.
  Reply 7440420290. Sent to specialist; reported to main. F-07/F-12: use reason codes like business_mismatch, call_other_business.
- #712 head 58e252a1: function kept only when it is a real pg_proc name (no n8n_/edge_ branch); clean md5 166129b92cd2591b97d0109301e126cf.
  Tests 20/20 + security PASS. Comment 7440455221. Specialist passed 44a02f7b; re-pass requested on 58e252a1. Needs CodeAnt.
  F-07/F-12 adapters (n8n gateway etc.) must pass the database function name, e.g. zella_ingest_event / zella_report_unanswered.
- #712: specialist PASS at 58e252a1 (20/20). Waiting only for CodeAnt on that head.
- #712 head a922ffa0: ID values kept only as UUIDs (provider-token rule removed); clean md5 4cc72ceeafd01a7478399f20ae7a7122.
  Tests 20/20 + security PASS (restore flake once, retried). Comment 7441002684. Sent to specialist; reported to main.
  F-07/F-12 callers: all ID values must be UUIDs (Telnyx/Vapi IDs are), or they are stored as redacted.
- #712 head 0cf158cb: the entry point records the context it gave to refuse (not the redacted detail); refuse md5 is now
  9ab084906168b11eabba64577148c18a; the rollback locks before the drift check; purge job named as a gap. Tests 21/21 + security PASS.
  Reply 7441172728. Sent to specialist; reported to main. F-07/F-12 entry points must record v_ctx (their own context), never the error detail.
- #712: specialist PASS at 0cf158cb (21/21). Waiting only for CodeAnt on that head.
- #712 head b97905af: merged origin/main 158e99ce (#275 #286 #694 #697 #710). Conflicts resolved keeping both sides. Tests 21/21, security PASS, suite ALL PASSED. Sent to specialist; reported to main.
- #712: specialist PASS at b97905af. Waiting only for CodeAnt on that head.
- #712 head f1efa3de: function grants are checked in the apply guard, the rollback and the pre-apply check (now t|t|t|t). Tests 21/21, security PASS, suite PASS. Reply 7442055063. Sent to specialist; reported to main.
- #712: specialist PASS at f1efa3de (21/21). Waiting only for CodeAnt on that head.
- #712 head 4f82a6df: zella_tenant_mismatches_fingerprint() (md5 974317ff96bac6cfbae331650f3bf821, value b597dc272cfffb53384cf2cd4d34ae4b) shared by the guard, the rollback and the DEPLOY_ORDER check; covers triggerdef, column grants, convalidated, index valid. Tests 21/21, security PASS, suite PASS. Reply 7442287009. Sent to specialist; reported to main.
- #712: specialist PASS at 4f82a6df (21/21). Waiting only for CodeAnt on that head.
- #712 head 832b6bea: refuse detail fails closed (service role or direct session only); refuse md5 106987c74600ecb691f319af8b36d172; merged main 45940500 (#711). Tests 22/22, security PASS, suite PASS. Reply 7442599019. Sent to specialist; reported to main.
- #712: specialist PASS at 832b6bea (22/22, suite PASS). Waiting only for CodeAnt on that head.
- #712: CodeAnt round-11 P1 ('public' role) answered with docs and live evidence, no change (comment 7442966638). Head is still 832b6bea.
- #712: specialist confirmed the round-11 answer; its PASS stands at 832b6bea. Waiting only for CodeAnt.
