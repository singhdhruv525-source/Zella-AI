# Tenant isolation specialist: state file (5 Dec 2026, third shift, from 14:24 UTC)

## THIRD SHIFT SNAPSHOT (14:45 UTC) - read this first; older sections below are history
Rule for READY (main): CodeAnt's latest COMPLETED run in the "CodeAnt Review Status" table (first commit) = PR head,
every finding (inline + nitpicks + PR Risk) fixed or answered, my PASS, merges clean. Note: CodeAnt also posts inline
reviews and "PR Risk ... Assessed commit" on newer heads WITHOUT updating the status table (710/711/712 Risk Low on
their heads). Main decides; main posts @codeant-ai, never me.
| PR | head | status-table commit | open items | my verdict |
|---|---|---|---|---|
| #709 mine | 208509e4 (F-21/F-22 added 14:4x) | 599c86d | all answered; needs a new run on 208509e4 | mine |
| #710 G1 | 860dec92 | a173baa | none (Risk Low on head) | PASS |
| #711 mine | d8259ed3 | e7aa825 | none (Risk Low on head) | mine |
| #712 G6rec | 3fe63fbd | 3131f63 | none (Risk Low on head) | PASS |
| #713 G4 | df4f57ea | 2748273 | 3 nitpicks fixed/answered by G4 (Check finish never throws; refusal -> one urgent workflow_failed alert; tests run embedded code; contact window = future risk). My run: rebuild no diff, n8n 509/0, envelope_reminders 20/0, suite ALL PASSED. Note: if the alert RPC fails 3x the refusal is silent in n8n (REC #712 still logs the mismatch in the DB; the stuck 'sending' reaper is the open ARC-4 item) | PASS at df4f57ea; needs CodeAnt run |
| #714 G6 | 271a3ea2 | dd7c7b6 | G6 fixed from_number (null sender or no shared number = counted), nitpick fixed, PGHOSTADDR answered; my run: shared_number_stop 23/0, suite ALL PASSED (zts3_ dbs dropped). Optional hardening (main chose F-07; recorded in g6-STATE.md, test first with from_number = '' opted out; 271a3ea2 stays the head): a from_number that zella_sms_e164 can't read (e.g. '') should count as shared too | PASS at 271a3ea2; needs CodeAnt run |
| #715 G5 | c27eebd1 | a5da833 (main requested a run on c27eebd1) | G5 answered every finding; changes are SQL comments, tests and the DEPLOY_ORDER pre-apply check (counts per business, read only). My run: dispatch_destination 19 PASS / 0 FAIL, suite ALL PASSED | PASS at c27eebd1 |
suite.sh + fixture.sql are byte identical in 711/713/714/715 (16abcde7 / d4188e65): keep them identical (add/add merges clean).
suite.sh drop-error nitpick (raised on #715): mine; fix once after the batch merges, never in one PR only.

Other this shift:
- #680 erasure: CONFIRMED same defect (baseline 05_functions_2.sql:2277 qualification = null; #680 sets '{}'::jsonb,
  md5 guards production + #215/#223 versions). Told main in handback.
- #275 (number-move-stop, 256d6c48, PR closer 4 a27971f7f0e017892): FAIL. Its new zella_number_move_prepare writes the
  losing business's audit row with to_business id + raw consent note; audit_logs readable by every member (viewer too).
  Proof scratchpad/tenant/proof275/proof.sh (zts3_m275, dropped). Rest of #275 OK (business from the move, owner/admin,
  MFA; minor: stop says NOT_FOUND before NOT_ALLOWED). Added F-21 (audit rows name other business) and F-22 (M8 email
  narrower note rule) to the audit, group NUM, after the batch.
- Conduct 30 reviews asked by main (after batch items), done 14:5x UTC:
  #705 (368582f6) FAIL TEN-9/D-173: zella_admin_member_set_role lets a Zella Voice admin set role 'admin' (D-173: only
    the business owner makes someone an Admin). Rest OK (resend/cancel bind the row's business, TEN-3; invite/finalize
    server only + businesses.manage + audit; accept binds by invitation + proved email). Note (not tenant): business
    audit rows carry the admin's reason + platform admin user_id, readable by every member via the audit_logs SELECT
    policy, though the header says the Security log doesn't show it (D-184/F-18 area).
  #705 RE-REVIEW at 277fb934 (asked by engineer ac8dbbd965cabfeba, replied by SendMessage): FAIL. #705 carries a STALE
    copy of sql/zella_admin_member_role.sql; #697 (9a027a94) owns it and already refuses admin (ADMIN_OWNER_ONLY,
    D-173 + D-181). Fix: drop the file + rollback from #705 (depend on #697) or match 9a027a94 byte for byte. The
    277fb934 audit lookup business_id change PASSES.
  #705 at a77ef54f: PASS (TEN-9, D-173, D-181). The member role SQL, its rollback and both tests match #697's 9a027a94
    exactly (empty diff); detail.ts differs from #697 only by the staff invite additions, and the edge refuses Admin
    (ADMIN_OWNER_ONLY); the staff invite change is a header comment only. The engineer has finished and handed back.
  #703 (c3669a5c) PASS: prepaid_bills RLS on, no member grants, every new function server only (checked by script),
    outbox binding by (local_id, business_id), Stripe link lookups by business. Sev3 note: subscription link is a single
    column FK + same business trigger, composite key later in G7 (F-10).
  #708 (2b3978f1) PASS: same checks; all 40 new/replaced functions server only; lookups by business.
- #275 RE-PASS at e1496d12 (engineer ae0ccce07c8326d38): prepare rows name no other business (proof275 re-run: viewer of A sees consent null, no B id; B sees no A id); full record in a platform row (business_id null); stop answers NOT_ALLOWED for unknown moves. Base file decide/complete/cancel = F-21 NUM follow-up.
- Worktrees: none left of mine (rv713, rv714, rv715, rv275 removed). #716 (G4 queue 2, head 3c6dce7d) stays PARKED, not reviewed, until the batch is ready. DBs: only zts_live (mine). Prefix this shift zts3_.


## Role (owner D-166, D-167, D-169)
Standing tenant isolation specialist for the WHOLE app. Own the audit (docs/TENANT_ISOLATION_AUDIT.md on #709), review
every isolation fix plan and PR (pass/fail with rule IDs), then tell main "NEEDS FINAL REVIEW at <sha>". Keep the three
business suite complete (tests/tenant_isolation/suite.sh, from #711). Sev1 to main at once. No production reads/writes.
Binding: ZELLA_VOICE_RULES.md, scratchpad/agent-conduct.md (points 13, 17, 21, 24, 30), owner-brief.md here.
Engineers were told to reply to my address (af24eecbb856c99cf). Commit trailer (REL-11, main 5 Dec): exactly
  Co-Authored-By: Claude <noreply@anthropic.com>
  Claude-Session: https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
Fail any new commit with a model name. All open tenant PR commits checked clean at this shift.

## Pull requests (security batch: owner wants these READY before any new fix PR starts)
| PR | Owner | Head | My verdict | CodeAnt |
|---|---|---|---|---|
| #709 audit | me (tenant/wt) | aaea317e | mine | reviewed 19ef8054; its F-11 risk note fixed (94d13bb2) + answered (issue comment 7439505957); F-18 owner decision recorded (aaea317e); needs review of aaea317e |
| #710 F-01 | G1 a25173e52384adc60 | 860dec92 | PASS (21/0) | reviewed head, Low risk, nothing new: READY if threads closed |
| #711 F-03 Sev1 | me (tenant/f03) | d8259ed3 | mine | reviewed head, Low risk, nothing new: READY |
| #712 REC F-13 | G6 (handed back) | 3fe63fbd | PASS (15/15) | reviewed head, Low risk: READY |
| #713 G4 reminders | G4 a2c3d7442ebc9ba10 | 9b9408de | PASS again at 9b9408de (CodeAnt 3 findings fixed; n8n 500/0, no rebuild diff, SQL unchanged) | needs CodeAnt review of 9b9408de |
| #714 STOP D-178 | G6 (handed back) | 7ac5a29e | PASS at 7ac5a29e (23/0, told main) | last review on dd7c7b6c; needs review of 7ac5a29e |
| #715 F-05 | G5 (handed back) | a5da8338 | PASS (18/18, suite) | review in progress |
Email send guard surprise: owned by PR #288 (claude/pending-migration-conflicts), which already rebuilt sql/zella_business_email_send.sql on 4e6e89a8.

## Engineers
- G3 afe134704041a7b32: ON HOLD (batch rule). PR A built locally, pushed without a PR: writer_links 20/20, suite ALL PASSED, proof F-02/F-04/F-09/F-15/F-16 PASS; unique INDEX parent keys, calls index identical to #710. PR A (writer links: F-02, F-04, F-09, F-15, F-16, knowledge_gaps.knowledge_item_id) opening soon.
  Then F-17 follow-up (plan APPROVED: keep phone, callback unlinked, mismatch via REC or named gap, platform alert
  call_failure_unreachable, truthful "Zella Voice has queued callbacks" wording). F-20 goes into PR B.
  MUST coordinate parent key on calls with G1: reuse G1's unique INDEX calls_business_id_id_key (not a constraint).
- G5 ab177de3218b4dc00: F-05 dispatch destination PR opening (path list accepted; DESTINATION_MISMATCH 23514).
- G6 successor a68418d3fd9bdc8b2: STOP PR (D-178) in progress, conditions a-e (sms only, fail-safe 'to' note, idempotent per
  event, one STOP list, suite case). Then F-07, F-11, F-12.
- G4 a2c3d7442ebc9ba10: next queue 2 (follow-up texts) plan to me first.
- Export delivery engineer ab7b8322ffc955b4f (PR #269, D-88): owner paused; points 1-4 described; not reviewed yet.
  When it resumes: F-18 applies (export content must be an explicit list).

## Findings: 1 Sev1, 7 Sev2, 12 Sev3 (F-01..F-20). New this shift: F-18 (export fail open, TEN-8), F-19 (admin message
monitor unmasked sender + unaudited staff reads, TEN-6), F-20 (zella_store_lookup_log updates any integration, TEN-3).
Proof: tests/tenant_isolation/run.sh (ZTI_DB=zts_proof) 0 passed, 17 known failures at 19ef8054.

## Sent to main / waiting on main
- F-08 ready (33/33 PASS today); main will ask the owner with the deploys.
- F-17 decided by main (option A), assigned to G3.
- To raise: F-18 owner question (which platform records go in a business export), G7 split once #710 and G3 PR A merge,
  ARC-4 stuck 'sending' reminders (no reaper), sql/zella_business_email_send.sql guard does not match build_live's
  zella_prepare_email (4e6e89a8), salon_launch.mjs needs the enveloped claim before staging, security log assessment.

## Security log (owner approved "Zella Voice admin" instead of the admin's email)
zella_security_log (baseline 05_functions_4.sql:1036) shows auth.users.email for every audit row's user. Pending
sql/zella_team_screens.sql replaces it with the fallback 'Zella' (NN-12 bug). Fix: new file; who = 'Zella Voice admin'
when the actor is in platform_admins and not an active member of that business; null user = 'Zella Voice'; md5 guard
on baseline; same rule written into zella_team_screens.sql (unapplied, editable). Proposed builder: G1 engineer.

## Done this shift (scope 4 of the brief)
Views (calls_view filters membership: OK), storage (5 buckets: OK), Realtime (none), export (F-18), admin paths (F-19),
AI tool/voice functions (F-20), signed-in function screen (no new gap), 249 pending files screened by script (no RLS,
policy or search_path problems; 66 new single column tenant links for G7). Not done: one-by-one pending file audit.

## Tools and databases
- where.sh <fn>; mainwt = origin/main worktree; rv710/rv712/rv713 review worktrees (remove when done).
- zts_live (build_live copy) is mine; drop it when finished. Prefix zts_. Disk ~8 GB free.

## Owner/main decisions this shift (record when building)
- F-17: main chose option A (never drop: callback when phone known, mismatch recorded, alert when no phone). G3 builds after the batch.
- F-18: owner option A (explicit export list, closed by default, internal records out unless counsel says, CI test on
  unclassified tables); built with the business_staff_notes patch (group EXP), after the batch.
- Security log: owner approved "Zella Voice admin" (D-184); engineer starts after the batch.
- Batch rule (owner via main): no new fix PR until #709-#715 are READY. Next order: G3 PR A, F-17, PR B (+F-20), EXP,
  D-184, G4 queue 2 (plan APPROVED with 6 conditions), F-07/F-11/F-12 on #712's base, then G7 (2 engineers).

## Successor's first steps
1. Check CodeAnt on #709 (aaea317e), #711 (d8259ed3), #714 (7ac5a29e), #715 (a5da8338); answer findings on #709/#711
   yourself (footer, conduct 24); for engineers' PRs relay to main (all engineers handed back except G3 on hold).
2. Re-review #713 when the resumed G4 pushes (3 CodeAnt findings listed above).
3. When all seven are READY, tell main "batch ready" and that G3 runs next.
4. Drop zts_live when done (only database of mine left). Worktrees left: mainwt, wt, f03.

## Late items (end of shift)
- #716 G4 queue 2 (follow-up texts), head decc66d2, stacked on #713: opened before the hold reached G4. PARKED, not
  reviewed (batch rule). G4's report: suite ALL PASSED, envelope_followup_texts 20/0, n8n 501/0, 34-writer table in PR.
- G4 handed back again WITHOUT having acted on my #713 fix message (3 CodeAnt findings: paced email RPC gets envelope
  args; DEPLOY_ORDER ROWS_CLAIMED step; token kept in failed n8n runs). Main must resume G4 for #713 only; after the fix,
  G4 merges claude/tenant-g4-reminders into the queue 2 branch (normal merge).
- Sent to main: zella_erase_customer sets customers.qualification = null on a NOT NULL column, so every customer
  erasure fails on production's structure (PRV-5; confirmed on zts_live). Not tenant isolation; main owns it.
- zts_live still exists (mine): drop it by exact name when no longer needed.
- #713 re-passed at 9b9408de. #716 head now 32759f42 (merge of #713 fix; still parked).
- New F-06 gap (G4): zella_business_email_paced in unapplied sql/zella_business_email_caps.sql requeues a reminder or
  follow-up task by ID alone (token-less path back to pending for a moved queue). Add to the audit's F-06 notes on the
  next #709 push after the batch; the envelope must be added when that file is next touched or applied.
- Review done: #705 (claude/admin-staff-invite, agent ac8dbbd965cabfeba) PASS at 368582f6; optional Sev3 nit: add
  a.business_id = i.business_id to the staff_invited audit lookup in zella_accept_staff_invitations_v2. Confirm the
  new head if pushed.

## CodeAnt chat findings round (15:00-15:20 UTC, scratchpad/codeant-chat-findings.md)
- #709 mine -> 919484d5: zti_is_refusal tenant-only (42501 only for F-15/F-20; 23503 only *_business_*_fkey; 23514/P0001 only stable codes) + 6 self-checks (red first); F-03 checks row_count and stored value (PASS with #711 applied, shown); run.sh zti_proof_<pid> + drop on exit; ARCHITECTURE 14 Sev3. Proof 0/17 unchanged. Answer: issue comment 7440058395.
- #710 now MINE (G1 handed back), worktree tenant/f01 -> a5efae2d: tgenabled <> 'O' is drift (VERSION_MISMATCH); 2 new cases red first; 23/0. Answer 7440041558.
- #711 mine -> d66f4453: any record_id change (incl. unlink) clears the suggestion; trigger md5 d730bff11b34feba85457d303d7176fa (file, rollback, DEPLOY_ORDER); 12/12, suite ALL PASSED. Answer 7440011162.
- #712 G6 -> e0b6575d (rollback table drift check; key allowlist, other_<n>): my run 17/17 checks ALL PASSED -> PASS.
- #715 G5 -> 290eb980 (zella_valid_email at the guard): my run 19 PASS, suite ALL PASSED -> PASS.
- #275 -> 450dfb78 (helper also catches the other business's UUID): 46/0 my run -> PASS. Its harness leaves its DB (I dropped zts3_bnm).
- #716 parked: CodeAnt P1 (tokenless finish after claim expiry, before the reaper) -> G4 must fix when #716 resumes.
- #705 CodeAnt: P2 admin-role invitation can be finalized in platform mode (D-173, TEN-9) -> tenant-relevant; the #705 engineer must fix it; P1 D-150 is the known deploy hold.
- #704 (cc6de57b) PASS: zella_resend_invitation gate line after lock + NOT_FOUND + owner/admin of the row's business (checked vs baseline 05_functions_3.sql:4050). Told closer a322b76019b6fd851.
- #703 7acbb8c7 and #708 08ee216e: re-PASS. Since c3669a5c/2b3978f1 only comment wording changed (no automatic refunds, G-08) plus the md5s those comments move; no logic, grants or lookups changed.
- #713 and #714 MERGED. #715 merged main -> 8702fc22 (G5 changed only the setup of shared_number_stop_test.sql: earlier texts name each business's own customer; assertions unchanged). My re-pass: dispatch_destination 19 PASS, suite ALL PASSED (F-05, D-178, F-06) -> PASS at 8702fc22.
- After the batch, F-07 scope (recorded in g6-STATE.md): one +E.164 helper (zella_sms_e164 from #714 vs zella_sms_destination from #715 vs prepare's rule), ARC-7.

## Round 3 (15:15-15:40 UTC): "Fix everything" (owner): a PR is done only when CodeAnt finds nothing
- #709 -> merged main, 438f974c: F-03/F-15 control writes; a 42501 counts only with the grant intact; F-20 only on zella_store_lookup_log. proof709/grants.sh scenarios: column revoke PASS F-03/F-15, lost grant KNOWN FAIL both. Proof 0/17. Answer 7440398430.
- #710 -> merged main, ac64f4b4: CodeAnt P1 (failure report raises TENANT_MISMATCH) is WRONG: UPDATE..RETURNING INTO with no row sets v_phone null, no callback; test passes (23/0). Answered 7440379389, no code change.
- #711 -> merged main 83f184ba, fix 47313687: FK ON DELETE SET NULL cleanup allowed when the suggested record no longer exists; trigger md5 8c0e127268fba489c45c58d337893f17; 12/12 + suite. Answer 7440362397.
- #705 205a8750 PASS; #286 02c71add PASS (told aae98e13a5fc5590b).
- #712 -> 44a02f7b (known function/reason codes, whole-table fingerprint, LOCK_BUSY 5 s) then 58e252a1 (n8n_/edge_ branch dropped): PASS at 58e252a1, 20/20 my run.
- #704 re-PASS at 0f702779 (shared switch lock after auth; key matches zella_live_switch_lock).
- #703 PASS at f8788457, #708 PASS at a682c1c5 (payments engineer 7, a7ab286a72c621f20): business-bound links, outbox joins on id+business, all functions server only.

## Round 4 (15:50 UTC CodeAnt round)
- #709 -> f9259ba2: F-07 behavior case (handler missing = KNOWN FAIL; permission only on this handler); F-10 counts uuid[] links (2 unguarded: table_combinations.table_ids, recurring_plans.resource_ids; audit row updated). Proof 0/17. Answer 7441005506.
- #711 -> 16be61b4: access exclusive taken by a bounded NOWAIT loop before the trigger DDL, file and rollback; 2 reader cases red first (13 s), now 14/14. Answer 7441010476.
- #712 G6 -> a922ffa0 (UUID-only IDs): PASS, 20/20 my run.
- #715 G5 -> 9258513e (only FK cleanup may clear customer_id): PASS, 19 PASS + suite ALL PASSED my run.
- #286 de40df9d PASS (told aae98e13a5fc5590b).
- For main: #705 CodeAnt P1 (inviting an inactive owner/admin can demote them on accept; D-115, D-173, TEN-9) and #275 CodeAnt P1 (M8 email still uses the narrow note rule = audit F-22; owner says fix everything, so it may belong in #275 now).
- #704 PASS at b169ebbf (two-owner prerequisite); #697 PASS at 32b7fcc0 (comment-only md5 0d66fadd; OPEN_INVITATION kept, confirmed by invitation_hardening.sql:113). #705's copy of member_role files now stale vs 32b7fcc0: told closer a322b76019b6fd851.
- #699 PASS at dc78162b (payments engineer 7): facts read for v_biz from the verified link; no new grants.
- #705 PASS at b31de225: owner/admin protected at invite/finalize/accept; resend switch-gated; member_role files == #697 32b7fcc0.
- F-23 (Sev2, TEN-9/D-115): business-app invitation acceptance replaces a non-active owner/Admin role (invitation_hardening.sql:113); proved (proof_f23/proof.sql: 0 owners left). Added to audit on #709 -> 03d956d2. Group ROLE, on hold.
- #715 PASS at ea8debdf (retry bound to stored row; counts before triggers), 20 PASS + suite. #286 PASS at b2424ff0 (backup/audit per business; DB-5 note). #275 PASS at d650d522 (M8 uses shared helper; comment fix 0c88a188 by closer). #709 -> ff3d6050 (NOT_ALLOWED out, F-07 explicit refusal, F-09 explicit manager, F-18 platform tables), answer 7441152181.
- Round 1615 done (16:25 UTC): #709 ff3d6050 (answer 7441152181); #711 acac7947 (tgenabled + trigger def at apply and rollback, 17/17, answer 7441187769); #712 0cf158cb PASS (21/21); #715 ea8debdf PASS (20 PASS + suite); #710 ac64f4b4 unchanged (CodeAnt clean). Each needs a CodeAnt run.
- #703 PASS at 09add94b, #708 PASS at b5b626af (payments engineer 7): bill-bound outbox reads and alerts, all server only.
- #703 e63477dd, #708 d08e8f9a: PASS kept (alert wording only).
- Round 1640: #709 -> cc3a3acf (two target kinds; F-03/F-16 exact db value; F-08 controls + alert; F-20 refusal only; F-10 tgenabled; F-19 audit write); first push hit a transient GitHub 'commit_refs_rules' error, retry ok. Answer 7441498823. #710/#711/#712 CodeAnt clean. #715 P1 (revalidate on move to sendable) sent to G5.
- #715 PASS at 009861c8 (move to queued always checked; 23 PASS + suite). #704 PASS at 6c139bcf (second gate call, no SQL).
- #699 PASS at 772a624b (autoPayOn null without a Stripe subscription row; same business binding).
- #705 PASS at bc5c49af (D-150 gate on row's business; edge protectedMember by invitation.business_id; finalizer still enforces).
- Round 1700: #709 -> 6437e70c (F-10 behavior probes; appointments.table_ids accepts B's table outside table mode, added to F-10 row; F-16 visibility; F-19 comments stripped). Answer posted. #715 G5 no-change answer VERIFIED at 009861c8 (n8n logs and sends in one run, nothing claims queued rows; remaining gap same-business freshness = dispatch boundary, held new work).
- #704 PASS at 17cb9c65 (second gate before Auth; unclaim bound to own invitation row).
- #705 PASS at d96e8acd (payment stop at dispatch by invitation.business_id; resend locks business only when invitation belongs to it).
- 17:05 main 158e99ce merged into #711 -> d63896b1 (17/17, suite ALL PASSED, guards unchanged). #712 b97905af PASS (merge only; own files unchanged; suite files == main).
- #715 aee8381b = merge of main by G5; own files unchanged vs 009861c8 -> PASS carries.
- #704 PASS at 5b8eaaea (merge of main; own files unchanged).
- #705 PASS carries to 4636acb4 (merge only; R8 files unchanged; member_role == main).
- #699 PASS at a75e82ea (renderer-only change + main merge). Merge commit a75e82ea lacks conduct-13 trailers (told payments lead aea0878b276c71939).
- Round 1715: #709 -> 332ec303 (run.sh inventory check; F-19 behavioral with admin fixture). #712 (fn ACL drift) sent to G6; #715 (queued mismatches refuse-to-apply suggestion; locks around count + bounded DDL) sent to G5. #711 CodeAnt clean.
- #703 PASS at bdb0a1cb, #708 PASS at 95a83356 (engineer 8, a9eb4cc365d3f0221). #704 PASS at 5ebd0348 (unclaim restores 3 fields, same filters).
- #712 PASS at f1efa3de (function grants in drift checks; 21/21 my run).
- #705 PASS at f4cd227d (capacity trigger replaced: definer, row's own business; resend refuses admin).
- #715 PASS at d76d7a46 (QUEUED_MISMATCH refuse, bounded locks; 28 PASS + suite). #699 PASS at 453ff2d5 with DB-5 (bulk D5 hold needs owner approval) and DB-4 (rollback not exact for stale-claimed rows) notes to payments lead.
- #708 PASS at 3648a7eb (cancelling refusal reads own subscription only).
- Round 1730: #709 -> ca954af6 (F-19 audit counted by owner role, per admin+business; F-18 second check via real export job: staff audit entry and admin_note both leak today). 18 known failures now. #712 trigger-def fingerprint P2 sent to G6.
- #705 PASS at 5f273eb4 (accept protects owner/admin any status; platform sends only pending).
- #712 PASS at 4f82a6df (one table fingerprint function; 21/21 my run).
- #704 PASS at e1178000 (D-199 zella_staff_invite_resend: business from row, actor role checked, server only). Note: header should state p_actor = verified session user (TEN-4).
- #705 PASS at a19214bc (merge of #704 4a0771ac; RESEND_NOT_HERE in platform mode; own SQL unchanged).
- #699 PASS at 335513b9 (platform_emails D5 hold; DB-4 note: last_error not restored; ARC-4/NN-11 note on 'sending').
- #699 PASS at 4d6ad403 (hold keeps old error; rollback exact except documented stale-claim case).
- #711 MERGED (main 45940500). #715 PASS at a0ed11cb (recipient fixed on update; 28 PASS + suite).
- 17:50 Main: no G3 PR A or new tenant PR until the owner's go-ahead is relayed (68 held PRs being sorted first). Keep watching #709, #712, #715 through CodeAnt.
- Round 1755: #709 -> merge main (a779dbbb amended with trailers before push) + 61cc33a4 F-23 proof case (19 known failures). F-03 P1 answered (kind-2 target, D-169, #711 merged). #712 anon-redaction P2 sent to G6.
- #712 PASS at 832b6bea (refusal detail fails closed; merge of main 45940500; 22/22 + suite my run).
- #703 PASS at 0dc2d5c3 (cycle_finalized: business from bind_invoice), #708 PASS at 4d34ef2e.
- #708 PASS at d6a6149a (audit only for a new withdrawal command).
- Round 1820: #709 -> 09864be0 (F-03 write/read errors split). #712 PUBLIC grantee P1: told G6 it's wrong (PG accepts 'public'); answer with docs + assertion. #715: told G5 to build the real fix (FK clears customer on queued outbound -> status blocked).
- #712 round-11 answered by G6 (PG docs + existing PUBLIC grant test); verified; PASS stands at 832b6bea. #709 now 09864be0.
- #719 (re-open of #275 to main) PASS at 35fcfce1: SQL/tests/edge identical to 0c88a188; web diffs vs main are #275's lines only.
- #705 PASS at 3a6630fc (admin path only for admin-made invitations; marker by own business+id).
- #704 PASS at ec48ebd0 (day limit via zella_rate_limit_day with row's business).
- #705 PASS carries to ff6ba17d (merge of #704 ec48ebd0 only).
- Round 12: #709 -> b48d7a9c (F-10 counts no-FK links; trigger-checked named). #712 CodeAnt clean -> owner. #715 conflicts with main (#693, #717): G5 to merge with the blocked-on-delete fix.
- #719 PASS at 95718718 (merge of main 3cce39e3; #275 files unchanged).
- #699 PASS at c8c8170e (payment stop read once; rollback unchanged but md5).
- #705 PASS at 1f4eae43 (lock order: counters before business row; note: resend should recheck cancelled_at after lock).
- #715 PASS at f77b7ca6 (blocked-on-delete + merge main 3cce39e3; 28 PASS + suite).
- #705 PASS at 3c4af02b (resend rechecks business_id and cancellation under lock).
- #712 MERGED (main 073d43f3). #715 PASS carries to 7bce9bd6 (merge only).
- Round 13: #709 -> merge main 073d43f3 + 4a065b5f (all uuid[] links probed by behavior). #712 merged.
- RULE (main): take head from git rev-parse origin/<branch> after push; never type a hash from memory. #709 head 4a065b5f.
- #708 PASS at 9bc36939 (leave/withdraw top-up paths bill- and business-scoped).
- Payment-stop series (payments lead): #671 db8f7eee PASS; #676 ed79086b FAIL (guard runs before RLS on INSERT: A's member inserting a row naming B gets PAYMENT_REQUIRED when B is stopped = cross-business oracle of billing status; proven on zts3_ps, dropped; fix: zella_is_member(v_business) check before note); #679 7bc2c681, #682 ac1e154b, #683 d9deaf82, #691 46175e89 PASS on own files (stack carries #676 until fixed).
- #676 PASS at 35b28de1 (member check before payment state). Stack PASS: #679 9667f27a, #682 6dab11fb, #683 2866a82e, #691 d25ac16e (writes file == fixed #676; own files unchanged).
- Round 14: #709 -> a382ac5a (F-07 revoke pass gated on replacement path). #715 direction-change P1 sent to G5. #705 lock-order P2 awareness. Payment-stop chain already re-passed.
- #705 conduct 30 PASS at 346a5fdc (lock order invitation -> d -> h -> business, matches zella_staff_invite_resend; tenant checks unchanged; admin_staff_invite_manage 48/48 re-run on zts3_r705m, dropped). Note: invite paths take h->d, resend paths d->h (pre-existing on main, deadlock-detected, not tenant).
- #715 conduct 30 PASS at 0be4308f (direction change refused first; outgoing business change refused; trigger fires on every update; md5 4f212ddb in file and rollback; dispatch_destination run.sh 28/0 ALL PASSED on zts3_r715, dropped).
- #699 conduct 30 PASS at 7e723a12 (D5 hold now pending+claimed, platform migration, no function changed; billing_stop_words 34/0 on zts3_r699, dropped).
- Architecture diagrams b24c6d04 (G-arch a93765eba55584a5b): reviewed section 6; inaccuracies sent.
- #722 conduct 30 PASS at ffc638fa (resend counter order h->d; tenant unchanged; resend_lock_order 14/0 on zts3_r722, dropped). Told #705 to switch admin resend to h->d after #722.
- #721 architecture diagrams at 3865b199: section 6 fixes spot-checked, accurate.
- #705 conduct 30 PASS at 5a88c3e8 (admin resend now invitation -> h -> d -> business, matches #722 and every invite path; admin_staff_invite_manage 50/50 on zts3_r705m, dropped).
- Round 1905: #709 -> c84a649e (run.sh whole-run per-DB lock; run_lock_test red then green; PR comment 7443702617). #705 conduct 30 PASS at 5a88c3e8 (50/50).
- #703 PASS at 3b171bd6, #708 PASS at 43263b31 (SQL unchanged since 52118100 / 9bc36939; on #691 d25ac16e base; prepaid_bills 117 SQL checks pass, prepaid_changes 86 pass on zts3_; fake Stripe flow refused my zts3_ name by its own db-prefix guard, engineer's 9/9 stands; dbs dropped).
- Payment-stop round-1 fixes PASS: #676 8a8a9f7f (guard md5 c89793fc, destination checked only for members of it), #671 1e899c6e, #679 c8958bab, #682 c0aa3c5a, #683 49da271a, #691 1e9591d9. Suites at #691: stop 38, writes 41, calls 26, automations 23, notice 29, renewal 41, all 0 fail; dbs dropped.
- Round 1920: #709 -> c816816e (lock test guarded before trap; F-07 pass needs v_safe; red/green + control; PR comment posted).
- #705 conduct 30 PASS at 4eaa898e (payment stop fails closed PAYMENT_STOP_UNKNOWN; index def exact; md5 c8c5e2d3/e37530f3; admin_staff_invite 64/0, manage 51/0; dbs dropped).
- Payment-stop round-2 PASS: #671 1efeae9b (ended_at scoped to p_business), #676 ccb7f813 (guard comment-only md5 9b44da76; trigger shape check; rollback switch guard), #679 f63538cd, #682 37b262ff (+web label), #683 b16edda3, #691 ccfc17cc. Suites 39/45/27/24/30/42, 0 fail; label test ok; dbs dropped.
- #682 PASS b41bb170 (state returns reason only while enforced, member/admin gated), #683 PASS be8f5e53 (UI sweep only; sweep tests 9/9, 6/6), #691 PASS 8a091812 (pin only; automations 27/0, renewal 42/0).
- D-152 re-pass: #682 PASS 70ca5628 (reason owner/admin/platform admin only; md5 c4312b3f), #683 PASS f6f6ce10 (merge only), #691 PASS c967b4a0 (d43eab21; automations 29/0, renewal 43/0; dbs dropped).
- #715 round 2000 P1 no-change answer verified at 0be4308f (no later claimer of queued rows on main; remainder = dispatch boundary REQ-AUT-06, held). PASS stands.
- #705 PASS at 14f64c3d (index must be valid/ready/live + exact def; resend comment-only md5 05392326; 65/0, 51/0; #722 now 4406db09, still h->d).
- #682 PASS at f2d8622c (D-209(d) sends: meta claim/review claim per-row business, retry_failed stop after role check; sends 22/0, automations 29/0; notes: review skip unbatched, skipped stays skipped).
- #682 PASS at d9298f7b (review skip batched per business, limit 200; md5 71ff70b2; sends 23/0, automations 29/0).
- #705 PASS at b8eead22 (NOT_ADMIN_INVITATION via server-only audit row scoped to i.business_id and i.id; manage 52/0).
- #705 PASS at c5883573 (admin Send again via staff-invite: business from invitation row, keys server-built; resend 5-arg md5 937522ad; manage 53/0, deno staff-invite 50/0; note: precheck should refuse a leftover 4-arg overload).
- #682 PASS at eb5868cc (fair review-skip batches via cand/stopped, own business; md5 cf902679; sends 24/0, automations 29/0).
