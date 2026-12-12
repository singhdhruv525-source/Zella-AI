# Seventh-session addendum (9 Dec 2026): #762 70727a65 REVIEWED PASS+P3 x2 (reported). No rv762 worktree or zr762 DB left.
#   Checked with the REAL sql/zella_live_switches.sql (after sql/zella_admin_access_safety.sql) on a full build: re-apply lists
#   dedicated_receptionist_live (sort 180); service_role on/delete -> SECOND_PERSON_REQUIRED; rollback x2 removes only its catalog
#   row and three settings (others md5-identical); a pre-existing assistant_sync_per_minute is kept; rollback works after the
#   live switches rollback too. Pending: #698 c126b8ea / #700 612da99b after #692 wording lands. #761 head now 80d2c634 (label only).
# Reviewer state (9 Dec 2026, sixth session): queue empty; no reviewer worktrees (rv*) or zr databases left

main is 8c378bd7 (#679 merged). All reported to main and marked in ready_for_review.md:
- PASS: #257 4ee1fe14; #283 c7be57ed, then ab35e2b3 (CodeAnt Major: (^|_)models?(_|$), pin ceb37621) PASS+P3: logic.ts:110 manifest
  says "(fail closed)", jargon for a business; #607 4b01eb15 (incl. 4ee78fe4, 79fa04a6); #729 98196538; #401 2344f0ff, 5608e070;
  #681 a01217cb; #745 25f00a7b (auto_reload_cap_max + calls_at_same_time in MANIFEST; live 256/0/5,066/69b1b1f3); #688 aea93998;
  #602 171f9304 FINDINGS P2 (duplicate PRODUCT rows from the fixer's per-row merge helper), fixed in 1d929454 PASS.
- Heads-up sent: #607 and #401 word the Voice & numbers (replaced) row differently (BUY vs REQUEST): the second to merge conflicts.
Tools (scratchpad): zr_livecheck.sh <worktree> (run-unique live check, drops both); zr_duprows.py <rev> [files] (duplicate table
rows, "(replaced)" stripped, per section; main has 2 known ARCHITECTURE header repeats: lines 42/50 and 589/590); f14_ordercheck.py.
Lessons: run the dup-row scan on every merge head that touched PRODUCT/ARCHITECTURE/SCHEMA_STATUS (a per-row key on opening text
misses renamed rows). Location suites (tests/locations/lib.sh) keep their DB by design; form_lead_match keeps a passed-in
ZPG_TEMPLATE (unmark, drop). Deno: run *_test.ts files with --no-check and web/node_modules symlinked (unlink after), else npm
specifiers fail. bash "$i_$$" expands $i_ (use ${i}_).
Later: #283 11800a3b PASS; #745 461c526b PASS+P3 (MEMORY present tense for #728's carry); #750 322cab98 PASS (P3: industry_identity hardcodes zt_industry_identity; I rebuilt and dropped it).
Later still: #745 d008e0f4, #750 0ab9328b, #274 9a60c996, #285 a03472cb, #729 a0b297b7, #728 311ba93b (real-order apply via scratchpad/zr_applyorder.sh), #291 c4aab64d, #255 65ad51f4 all PASS.
A combined background run was refused by the auto-mode check once (I had left a suite on its default names, no ZPG_TEMPLATE): always pass zr DB and template names explicitly to every suite.
#681 c1ca5dfc PASS+P3 x2 (render test: /usr/bin/google-chrome wraps /opt/pw-browsers/chromium; rolldown via vite only). Next from fixer: #283, #729, #285, #274, #750, #401, #688, #602, then #267.
Browser tests CAN run here: scratchpad/zr274setup.sh <db> <tpl> <worktree> builds a fixture via tests/locations/lib.sh; then ZDB=<db> PORT=54391 ZTEST_PASSWORD_AAL2=1 node tests/browser/local-backend.mjs; vite build with VITE_SUPABASE_URL=https://zlocal.supabase.co VITE_SUPABASE_PUBLISHABLE_KEY=sb_publishable_local_test_only; vite preview --port 5191; NODE_PATH=/opt/node-tools/node_modules for playwright. Kill both and drop the db after.
Main 083778fe (#257). PASS vs it: #607 3ab5b64f, #267 dce2357e, #283 724eeb34, #729 ea7d556e. Trial main+#607 (local commit): #729 conflicts in deploy-order + DECISIONS, #283 in deploy-order (reported).
Main b53172dc (#607). PASS: #729 718bd0f1, #283 1b3a6e72 (clean vs main+#729 trial).
#753 419f8471 (one file per change, D-275) PASS: deploy order now docs/admin/deploy-order.d + scripts/deploy_order.mjs; my f14_ordercheck.py reads deploy-order.txt, so after #753 merges use node scripts/deploy_order.mjs instead. Fingerprint agg formula: md5(string_agg(grp||' '||left(hash,8), ',' order by grp)) = md5 of the fingerprint file's lines joined by ','. #754 84ccdfd5, #681 f1c553cb, #755 fceed374 (P3 labels) PASS.
tests/prepaid_changes/fake_flow_test.ts refuses DB names not matching zp[cde]_: with zr names it is 1 expected FAIL (report it). Needs deno on PATH (dirname of scratchpad/denotool/.../deno).
Resolved later: #702 P2 (fixed in #682 e93fa827 cascade), #692 P2 (f4c4b5d1), #683 P3 (767f95ce). Was: #702 3f2a9a91 P2 (loadPaymentStop maps not-installed to unknown -> permanent 'couldn't check' on Payments), #692 17931bd0 P2 (links-dialog 'these links stop working' not true while export_file_purge_live off; cascades to #696/#698). P3s: #683 navPreview Checking forever; #755 two labels.
Suites with fixed/shared defaults: export_owner_delivery (DB=zpr_export_owner_<pid>, template zlive; a run+drop was denied by auto mode), billing_stop_words (template zpb_bill_tpl: always pass ZPG_TEMPLATE), extra_line_money_rules (fake flow needs zxrules*; use ZT_NO_FAKE=1 with zr names). Pending: #698 c126b8ea / #700 612da99b after #692 lands.
The isolated PG16 stopped again on 9 Dec ~17:40 (container restart); restarted with the pg_ctl line above.
Leftover databases that are not mine: zr8_claimt_tpl_25965_972, zr8_claimt_none_25965_972, zr7_memberrole, zreviewsql, zrr152879470_w, zt_admin_documents (05:30 9 Dec, old fixed-name suite).

# Reviewer state (9 Dec 2026, fifth session, handing back near context limit)

PENDING (coordinator's priority): main is now 61ca4f88 (#686, #746, #687, #744 merged). The fixer merges main 61ca4f88 into
#729, #283, #607, #257 (and any other open PR as asked). For each new head: git show --remerge-diff <head> (both sides kept,
deploy-order each name once, MEMORY/SCHEMA_STATUS rows via a fragment check), run its suites twice where races matter,
git merge-tree --write-tree origin/main <head>. Current heads (not yet on 61ca4f88): #257 d0c775f5, #283 bf63327a (2b565820
merge resolution checked, suites not run), #607 4ee78fe4 (not reviewed: merge of 2b565820 after 4cdf0c00), #729 f075ede6.
#679 e432aad7 PASS and clean vs 61ca4f88 per the coordinator.
Suites: #283 tests/export_no_model/run.sh + claim_test.sh + deno business-export logic_test.ts; #607
tests/admin_number_assign, released_number_moves, number_move_closed_destination; #257 tests/plan_audit_access (+claim);
#729: f14_ordercheck.py + run-unique live check (ZPG_TEMPLATE always run-unique!).
Lessons this session: compare head and base with three-dot diff or merge-tree (a two-dot diff against a base commit the head
lacks gave a false P2 on #751); use python, not sed, to append queue marks containing slashes; deno needs to be on PATH for
tests/prepaid_changes (scratchpad/denotool/...); some suites keep a passed-in ZPG_TEMPLATE marked as template: unmark then drop.

# Reviewer state (9 Dec 2026, fifth session): queue empty after #747 6dfba0be; no reviewer worktrees or zq* databases left

Isolated PG16 was down after the restart; started exactly as data/postmaster.opts says:
  su postgres -c '/usr/lib/postgresql/16/bin/pg_ctl -D /var/lib/postgresql/zella-sec/data -o "-p 55433 -k /var/lib/postgresql/zella-sec -c listen_addresses=" -l /var/lib/postgresql/zella-sec/log start'
build_live.sh: ALWAYS set ZPG_TEMPLATE to a run-unique name (default is the shared template zlive).
Lock-finding counter: scratchpad/zq742_count.sh <worktree>.

## Reviewed this session (reported to main)
- #607 5dedca65 PASS (79 x2, rnm 46 x2, red re-pinned 77/2).
- #745 a2a09520 PASS (docs; live check run-unique 256/0/5,066/69b1b1f3).
- #280 c47aa5fe FINDINGS P3 x2 (PORT_OUT_PLAN.md:241 diagram, :296-298 never-accepted wording).
- #255 ace5cbcb PASS (P2+P3s fixed; 13 x2).
- #742 body FINDINGS P3 x3 (three rollbacks unchanged, stale lock-order section, stale rehearsal/md5 numbers).
- #682 82cbe374 FINDINGS P2 (automations/sends rollbacks: no FOR SHARE on the switch row; demo: UPDATE to true in 37 ms during the rollback, rollback rc 0, switch on) + P3 (now() vs clock_timestamp()); merge correct; 44/32/54/23 x2.

- #682 8f3dd07e PASS+P3 (outcome labels), f19ae32f PASS, 09b662a4 PASS (P3 fixed).
- #683 99d99ec1 (and c9ae20df) PASS+P3 (concurrent notify untested); 5355c651 PASS (pure merge).
- #691 23ec1299 PASS+P3 x2 (archive on conflict do nothing renewal:86 packs:75; renewal wording).
- #702 35d53227 PASS (UI/docs; browser test not run).
- #268 dfc997f3 PASS (deno 64 x2 red 59/5; gp 325 x2 red 322/3). #288 ed479877 PASS+P3 (take_message text: owner since approved, fixer records it).
- #702 browser test (coordinator asked): run 1 on 35d53227 died at the container restart after 1703 PASS / 8 FAIL, all 8 the
  same check: crm-payments.cjs:293-298 expects the old Auto pay off dialog text ("Your bill is ready to pay 7 days
  before...") while payState.js autopayOffRule says "You can pay for your next month from 7 days before..." (D-218).
  Setup: worktree scratchpad/w702b, npm ci --prefix tests/browser (axe-core), fake build in scratchpad/zq702_pay,
  vite preview :5150, APP_URL=http://localhost:5150. Run 3 on 0a134819: 2134 pass / 1 fail (axe contrast .ba-btn.sm, pack-action glass-picture-nomatch 1440; passed in run 1: flake, P3). Reported; w702b, build and preview removed.
- After restart: #270 3a394e8d PASS, #271 0a01fbac PASS, #688 5741cdd4 PASS, #681 514b7a97 PASS, #288 c90b9e1b PASS, #274 62384950 PASS. #747 6dfba0be PASS+P3; be39b3dc rework PASS+P3 x3; 3222ad0a PASS (SummaryTile P3s fixed; industry theme no prod effect until the server sends industry_identity). #747 4efa92c4 PASS (pure markers; no sample names before or after). #748 d874d515 PASS+P3 x2 (receptionistState without stop; here-bar coral). #750 c6bf75e3 (local, unpushed; GitHub head c03245d9) PASS: live 256/0/5,071; admin_industry_reads 2 fails pre-existing on base. #751 8caf20d9 P2 RETRACTED (two-dot diff against a base commit the head lacked; lesson: use git diff base...head or merge-tree); 54320e85 PASS; 269379f2 P3; 211852b6/88c546e8 P2 (D-259 taken in #729/#741/#745/#750; next free D-269) + P3 (REQ-MOB-18 note after closing pipe); a9f7bc33 PASS (both fixed). #255 d40193d3 PASS+P3 x2; 74e56cb9 PASS (both fixed, bypasses checked). #291 08870db7 PASS (dispute verified on main).
BATCH done so far: #683 5d4c8fde/0a0129de/fe217a72 PASS, #691 964eb27a/0c6f9266/54cc531c PASS, #267 db9d3712, #268 06ff2f52, #270 8db5452f/48698957, #271 789d83ea/31125677 PASS. #280, #742 body, #285, #728 PASS. #749, #745, #607 PASS. #283 PASS. #702 1fff408e PASS (browser 2135/0), #750 6934f209 PASS. #607 4cdf0c00 (D-272) PASS. #700 1eb4e3bc, #708 93b31865, #699 5305b8f6 PASS. #696 07b7cd40 PASS+P3 x2; 8014ecee PASS (fixed). #698 52100dbc, #700 0d4c7f13 PASS. #695 3de5c742 thread fix verified but conflicts with main (4 files). zpb_bill_tpl not mine. #696 85c34f3b, #698 48ba6f55, #700 31099d3d PASS (pin c3ec3c4b). #692 401c8048 PASS (customers then jobs; no deadlock). #696 c4948b80, #698 559b1c18, #700 f0f170df (pin 5bf727ff), #695 16f131e1 PASS. #692 7685f449 PASS+P3 (no-row object listed), #700 abf5535b PASS. #692 489edf96, #696 174dfae4, #698 8c7187ff, #700 74f832d8 PASS (final chain check before CodeAnt). #681 d3d664c0 FINDINGS P1+P2; a5003727 P2 fixed, P1 narrowed (collision check still blocks deletion cancel), P3 freeze by text. #288 fdc4bdd1 PASS (multi-row dispute holds). #279 6c144f81, 0874c03e PASS. #681 2f9db05d+db6b021b (D-273) PASS. CRM chain #747 c04b7aad, #748 4f110034, #751 0455da74, #752 aace6f6a PASS.
PRIORITY (coordinator): main is now 2b565820 (#686, #746 merged). Fixer merges main into #687, #729, #257, #744, #679, #283, #607 in that order: per head check both sides kept (remerge-diff), run its suites, merge-tree vs new main; report each. DONE: #687 20c2d9a0, #744 2b7ddeca, #257 d0c775f5, #679 e432aad7, #729 f075ede6 PASS. Left: #283, #607. #682 bfc26ab0, 93d43f13 PASS (cascade warning: #702 BillingPanels must treat {unknown:true} as a failed read); payment cascade #683 7b0f3e8f, #691 784c5b73, #702 810e5066 PASS.

# Reviewer state (8 Dec 2026, fourth session): queue empty after #279 5a943969

The queue (scratchpad/ready_for_review.md) is empty. Every line is marked REVIEWED, and a report for each went to
"main". No reviewer worktrees remain under the scratchpad. No reviewer test databases remain: z-prefixed run-unique
names, each checked after its run. A database zr12_paystop exists on the isolated server; it isn't the reviewer's (reported).
origin/main is still 99fdd237.

## Reviewed by the replacement reviewer (reported)
- #279 5a943969 PASS (P2 fixed, 34/34 x2, red 33/1 both flags). #679 4a80e3f7 PASS (P3s fixed, 54/54 x2, red 53/1 x2). #603 527ee9b6 PASS (38/38 x2, red 37/1). #744 110e7833 PASS (grantor checks; 56/56 x2, red 53/3; validate.py ok). #279 6efac6c1 FINDINGS P2: a PR-added .gitattributes '* -diff' (or a NUL byte) hides added lines; check-model-names.mjs:210 needs --text --no-textconv (reproduced 1 -> 0 errors). Token shape OK.
- #268 1d98728a PASS. #688 25580301+c444fe79 PASS (pin e80cfe95 verified). #274 3e3fd223 PASS. #270 24961d1e+9b4bcb9e PASS (P3 SCHEMA_STATUS 310 vs 320). #271 d0523025 PASS (pure merge).
- #679 e432fb5a PASS (P1 fixed; 53 x2, red 48/5). #288 092efeb8 PASS (51 x2, red 50/1; xrules needs deno on PATH). #681 895218a9 PASS (deno 400 x2, red 14/2, fb 90 x2).
- #607 6a2fadf0 PASS (docs). #745 c2cf2afa PASS (live check 0 differ/5,066/69b1b1f3 independent; dd x2, flm 55 x2). #679 152aef6e race test good (46 x2, red 45/1), P1 open, P3 inline replay of request_on.
- #679 16031281 FINDINGS P1: VALIDATE moved after commit -> sql/rollback/validate.py --migration refuses the file (rehearsal run.sh:395 one_transaction); old eccdd795 passes. Fix shape: validate in a separate pending file (own deploy-order line + no-op/exact rollback) or back inside the transaction. Request-race dispute verified (request_on takes zella_live_switch_lock first, same key as the rollback; no other insert path). 45/45 x2, red 44/1, dso 23/23 x2, web 1435.
- #745 cbb3530e independent fingerprint check: with #729's four lines before zella_rollback_approvals, 256/256 groups, 0 differ, 5,066 items, group-list md5 69b1b1f3 (run-unique build, dropped).
- #280 31cfa8e6 PASS (P3 fixed; #745 citations checked). #257 63aa67c2 PASS (lock_timeout P3 fixed; 23/23 x2, claim 4/4 x2, red both sides).

## Reviewed by the earlier reviewer (all reported)
- #603 b0cd25fe FINDINGS P3 (isExpired ignored decided_by), then 74946c4b PASS (fixed).
- #744 7ed2a35d PASS; f16a5cf5 PASS with P3: the commit says 54/54, observed 53/53 on PG16.
- #607 c734e6ce PASS with P3 (SCHEMA_STATUS md5/count), efeb5412 PASS, 93e8b0fd PASS (P3 fixed), 24b7df6f PASS.
- #681 4cb2d8d9 PASS; 09480f81 PASS (paused-row dispute verified: zella_call_limits.sql:123 gate check, active only).
- #679 8c808c06 PASS; eccdd795 PASS (zella_delivery_summary_outcomes, exact grants and rollback).
- #279 8bd89b4f PASS.
- #267 31433422 PASS with P3 (no lock_timeout), then 2065dd37 PASS (fixed). #268 74268a32 PASS, 677514a1 PASS (pure merge).
- #288 63904dd1 PASS. #688 65f227c2 PASS. #729 4847e933 PASS (since 9a0161ea only). #274 13322ce4 PASS.

## Findings still open
- #744 f16a5cf5: P3, the count in the commit message (54 vs 53).
- From the previous reviewer, still open unless fixed since: #255 (P2 deploy-order.txt; P3 x2), #745 merge order
  (#746, then #729, then #745), #742 P3 body numbers, #681 P3 merge message (cosmetic),
  #744 P3 b9170cc1 conflict markers in history.
- Side note sent: adminOps.jsx ERRORS.BUSINESS_NOT_AVAILABLE says "suspended" (DESIGN_SYSTEM:357 avoids it).

## Method notes
- Isolated PG16: socket /var/lib/postgresql/zella-sec, port 55433. Suites name run-unique databases themselves.
- Red checks on md5-pinned functions: extract the CREATE FUNCTION into a scratch db (stub tables for %ROWTYPE
  declares), read the mutant's md5, then re-pin the file and rollback to it, so the guard doesn't mask the mutation.
- Deno: scratchpad/denotool/node_modules/@deno/linux-x64-glibc/deno (2.9.6) and scratchpad/deno24/... (2.5.6).
  A whole-directory deno test of web/supabase/functions fails here on an uninstalled npm:openai type; run test files.
- Web: node --test tests/*.test.mjs (plus src/**/*.test.mjs for the wider count), with web/node_modules symlinked.
- The coordinator rewrites ready_for_review.md: after sed-marking a line, grep that the mark landed.
- gh: GraphQL is blocked; use gh api repos/... (REST).
