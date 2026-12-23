# Fixer state (8 Dec, senior fixer, handed off near a full context) — read before continuing

Worktrees: scratchpad/fx-<PR> (branch fx/<PR>; push with `git push origin HEAD:<pr branch>`). Comment drafts:
scratchpad/fx-notes/. Commit trailer: only `Claude-Session: https://claude.ai/code/session_013Va58JdJpyGbAfXAEmDqgK`.
Before a merge commit: `git diff --check` and `git grep -I -n '^<<<<<<<'` (a plain git grep matches binary PNGs).
res_order.py keeps a branch's old copy of a line main has since changed (#278's zella_one_callback_per_transfer):
check every deploy-order merge with scratchpad/prc-ordercheck.sh (its 4 "pending not listed" names are main's own).
Background runs: use Bash run_in_background, not a Monitor command (a monitor is killed at 30 minutes).

## Pushed this session (all in ready_for_review.md)
#681 e9cfc143, #267 b0bcede7, #268 1b6e95fc, #401 53f339de, #602 fc6d3a40, #288 ad7fcd5f,
#607 b7f1f0b9, #679 059b560c, #279 54ad94b9, #744 951235ad, #687 fed869f2.

## Successor (8 Dec, later)
#401 DONE 127afcb1 (race FOR SHARE, claim md5 ff2d0d84; 37/37 x2; comment 7531379310). #746: coordinator says DO NOT TOUCH.
DONE too: #602 b51e2d66, #688 53b8cce0, #603 b0cd25fe, #744 7ed2a35d (round 3), #607 c734e6ce (round 3).
Round 3 DONE: #681 4cb2d8d9, #279 8bd89b4f, #607 93e8b0fd (+paused wording), #679 8c808c06 (item 2 only).
#679 DONE eccdd795 (item 1 new file sql/zella_delivery_summary_outcomes.sql + suite 23/23 x2; UI wording approved).
zr12_paystop (stale DB) dropped on the coordinator's word.
#603 P3 DONE 74946c4b (isExpired needs decided_by empty).
NEXT (nothing unpushed; every worktree clean), in the coordinator's order (fixer_queue.md, CODEANT ROUND 3 block, end):
  1. #267 b0bcede7: Critical rollback race (reviews_live row absent -> FOR UPDATE locks nothing; take an advisory or
     table lock, or insert-then-lock; red race test) + Major Vault token left on business delete (trigger to delete the
     google_profile_* secret, or prove an existing cleanup) + 2 test nits (928-933). Then merge into #268 (fx-268).
  2. #268: logic.ts:51 state exp vs DB expiry across a second boundary (red test); nit: size check before HMAC.
  3. #688 53b8cce0: PhoneTab.jsx:46 decided retry read as saved (same as #401's requestOutcome); limits.js:37 needs_check
     wording (propose old/new); OverviewCards.jsx:140 44px on phones (po-actions pattern: --zella-tap-min, 760px).
  4. #729 -> #745 deploy docs chain (do NOT touch #746); #274/#257/#280 main conflicts (+#257 lock_timeout P3, #280 cite
     #745); #255; #742 PR body numbers; then queue items 4-15 (#682/#683/#691/#702 cascade from #679, now eccdd795).
Notes: #679's new file sql/zella_delivery_summary_outcomes.sql is listed in deploy-order after zella_payment_stop_calls;
any branch that later merges #679 must keep that line. Deno binary: scratchpad/denotool/node_modules/@deno/linux-x64-glibc/deno
(use NO_COLOR=1). Throwaway md5 trick: create only the function in a scratch DB on the isolated server with
check_function_bodies off; verify the method by reproducing the old md5 first.

## Third fixer (8 Dec)
DONE: #267 31433422 then 2065dd37 (lock_timeout), #268 74268a32 then 677514a1, #744 f16a5cf5 (owner), #681 09480f81 (dispute+test).
Count PASS lines with ^PASS (not grep -c PASS: "ALL PASSED" matches).
DONE round 4: #607 24b7df6f, #288 63904dd1; #688 65f227c2.
DONE: #729 4847e933 (main merged, UTF-16 count; CodeAnt clean: don't push again unless #745 needs it), #274 13322ce4,
#257 63aa67c2 (lock_timeout), #280 31cfa8e6 (cites #745), #745 c2cf2afa (merged #729; live check 0 differ / 5,066 /
69b1b1f3 via scratchpad/lc745.sh run-unique; BACKEND_SCHEMA regenerated; form_lead_match needs a run-unique
ZPG_TEMPLATE, the default zlive fails one check, and the suite does not drop a passed-in template: drop it after),
#679 16031281 + 152aef6e (round 5 all items; race test proves the dispute; 46/46 x2), #607 6a2fadf0 (round 6 doc).
All pushed, all in ready_for_review.md; every worktree clean.
NEXT (coordinator order):
  Round 6 first: #288 63904dd1 THREAD Major deadlock (sql/zella_plan_limits_closed.sql:269, number add vs member invite
  take per-business locks in opposite order; one order everywhere; red deadlock test; check #607's trigger pin), then
  #681 09480f81 two Major threads (invitationResend ignores a rejected sent->pending update; edge must check that
  update's error and give back the claim; sql/zella_fallback_number_required.sql:121, MEMORY.md:971; red test), then
  #268 677514a1 (google() turns bad JSON / non-object 2xx into {} and listProfiles saves an empty list: fail, red test),
  #688 65f227c2 (admin_business_limits.sql:94 accept numeric limits like zella_entitlement_allows; OverviewCards.jsx:141
  disable assign when the plan is full with a plain reason: PROPOSE wording), #274 13322ce4 (BUSINESS_EMAILS.md:250
  "every grant" overclaim; SupportAccessPanel.jsx:35 refetch on focus/visibility; :90 44px buttons).
  Then round 5 rest: #744 f16a5cf5 grantor = postgres in guard (VERSION_MISMATCH) and record/restore grantor (red);
  #279 8bd89b4f move to pull_request_target safely (base workflow, PR head as data only, no PR code run; MEMORY);
  #603 74946c4b DEPLOY_ORDER.md:1136-1137 verify query returns 0 / says so when number_orders_enabled is true.
  Then #255, #742 PR body (REST PATCH), #682/#683/#691/#702 cascade from #679 (now 152aef6e), #285/#728 conflicts.

## Fourth fixer (8 Dec)
DONE: #679 e432fb5a (reviewer P1: validate step is its own file sql/zella_payment_stop_calls_validate.sql; 53/53 x2).
NOW: #288 deadlock (plan: both statement triggers take ONE shared lock, so any txn holding business locks holds it;
red test = txn A invites then adds number, txn B adds number then invites, lock-synced; check #607's pin).
#681 895218a9, #268 1d98728a, #288 092efeb8 DONE. NOW #688.
#688 25580301 DONE. NOW #274.
QUEUE ADD (coordinator): after round 6, merge #268 1d98728a into #270, then #270 into #271; then round 5 rest.
#274 3e3fd22321f6e7498025cc2d49a6aca61acd6f15 DONE. NOW #270/#271 merges.
#270 9b4bcb9e, #271 d05230251c1ff8146864d601c44e2be05bd720d9 DONE. NOW round 5 rest: #744, #279, #603.
COORD (later): after round 5 (#744,#279,#603) + the two #679 test additions -> CODEANT ROUND 7 (fixer_queue.md end): #607 race, then #745, then #280. Do NOT touch #267/#257.
#744 110e7833, #279 6efac6c1 DONE. NOW #603.
#603 527ee9b6f90c35fbab40e6de5b76646c3f73fa5f DONE. NOW #679 two test P3s (queue lines 104-105), then ROUND 7.
#679 4a80e3f7b7391867c4e3e0f2f055eb1c679fd8ef DONE (P3s). NOW ROUND 7: #607 race.
#279 5a943969 (P2), #603 527ee9b6, #679 4a80e3f7 DONE. NOW #607 race.
#607 5dedca65046c8b26b747a07286bbf6538a67b712 DONE. NOW #745.
#745 a2a09520 DONE. NOW #280.
#280 c47aa5fedfbf0fb4563e430a0f98a62ddc6b7185 DONE. Round 7 done. NEXT: #255 (P2 deploy-order line + P3s), #742 PR body, #682/#683/#691/#702 cascade from #679 (now 4a80e3f7), #285/#728 conflicts.
#255 ace5cbcb DONE. NOW #742 PR body.
#742 body DONE. NOW cascade #682/#683/#691/#702 from #679 4a80e3f7.

## Fourth fixer, end of run (8 Dec)
All pushed (ready_for_review.md has every head): #679 e432fb5a + 4a80e3f7, #288 092efeb8, #681 895218a9, #268 1d98728a,
#688 25580301 + c444fe79 (owner wording), #274 3e3fd223, #270 24961d1e + 9b4bcb9e, #271 d0523025, #744 110e7833,
#279 6efac6c1 + 5a943969 (P2), #603 527ee9b6, #607 5dedca65, #745 a2a09520, #280 c47aa5fe, #255 ace5cbcb, #742 body.
Worktrees: fx-270, fx-271, fx-255, fx-682 are new (branches fx/<n>).
PUSHED: #682 merge of #679 4a80e3f7 = 82cbe3742a05f067aaa5dcc6027ec09721478c77 (all suites green x2) (conflicts
resolved: deploy-order #679's 3 lines then #682's automations + sends; SCHEMA_STATUS #679's 3 rows then #682's 2;
DEPLOY_ORDER #679 step 3 + follow-ups then #682 steps 4-6; MEMORY #679's R12c then #682's R12d). Suites running/ran:
payment_stop_automations, payment_stop_sends, payment_stop_calls, delivery_summary_outcomes (logs zfx682_*_{1,2}.log).
Push it if all green: git push origin HEAD:claude/payment-stop-automations.
RACE FOUND in #682 (the check the coordinator asked for): sql/rollback/zella_payment_stop_automations_rollback.sql
and sql/rollback/zella_payment_stop_sends_rollback.sql read payment_stop_live WITHOUT `for share` (a direct UPDATE turning
the switch on can commit after their check: #679's CodeAnt nitpick fix) and use `expires_at > now()` (#679 uses
clock_timestamp(): a request that expired while the rollback waited still blocks it). Fix as #679's rollback lines 27-48
(set local lock_timeout 2s after the advisory locks; perform 1 ... for share; clock_timestamp()), red tests as
tests/payment_stop_calls/run.sh:330-346 (SR_HOLD/SR_RUN/SR_UPD) and :270-277 (expired request). Then check #691's
rollback the same way. Then cascade #683 <- #682, #691 <- #683, #702 <- #691 (#703, #708 stack on #691 too: ask).
#682's 6 nitpicks and #691's banner: see handoffs (queue line 26). Then #285 and #728 conflicts.
Leftover DB on the isolated server: `zxrules` (probably from my first extra_line_money_rules run with the default
name; drop was refused by the permission check; coordinator told).

## Fifth fixer (9 Dec)
#682 8f3dd07e DONE (race + 6 nitpicks; comment 7538942327). #683 c9ae20df DONE (merge #682 + notice rollback race). NOW #691 (packs + renewal rollbacks lack FOR SHARE; banner risk), then #702.
#682 09b662a4 (+f19ae32f wording), #683 5355c651, #691 23ec1299 DONE. NOW #702 merge of #691, then ROUND 8.
#268 0332a90e DONE (thread 1 + nit; thread 2 race needs #267 SQL: asked coordinator). #270/#271 chain may need re-merge of #268. NOW #288.
#288 eb51163a DONE (drift thread; nits pending). NOW #267 race (coordinator allowed, this fix only) -> cascade 268/270/271; then #288 nits.
#267 23d776a3, #268 dfc997f3, #270 3a394e8d, #271 0a01fbac DONE (race cascade). NOW #288 nits.
#288 ed479877 DONE (nits). NOW #688 resend seat thread.
#688 5741cdd4 (nit + fixture). Resend thread: asked coordinator (A trigger vs B text). NOW #681 nits.
#681 514b7a97 DONE. NOW #288 resend seat trigger (coordinator: option A in #288), then #688 thread reply/resolve, then #274, #271 nits; then #285/#728.
#288 c90b9e1b DONE (resend seat trigger + D-260 line); #688 thread resolved. NOW round 8 nits: #274, #271; then #285/#728.
#274: nit fixed locally (uncommitted in fx-274: supportAccess.js cap + test); threads 59/111 wording proposed to coordinator, waiting. NOW #271.

## Fifth fixer, end of run (9 Dec) — handed off near a full context
Postgres: after a container restart start it with
  su postgres -c "/usr/lib/postgresql/16/bin/pg_ctl -D /var/lib/postgresql/zella-sec/data -l /var/lib/postgresql/zella-sec/log -o \"-p 55433 -k /var/lib/postgresql/zella-sec -c listen_addresses=''\" -w start"
  (the log path is a FILE). A killed run leaves its run-unique DB/template: unmark is_template, then drop.
New shared helper: tests/lib/lock_proof.sh (#682; generalized in #683: ps_switch_row takes a table + hold statement).
Pushed this run (all in ready_for_review.md):
  #682 8f3dd07e, f19ae32f, 09b662a4 | #683 c9ae20df, 99d99ec1, 5355c651 | #691 23ec1299 | #702 35d53227
  #268 0332a90e, dfc997f3 | #267 23d776a3 | #270 3a394e8d | #271 0a01fbac (merge only)
  #288 eb51163a, ed479877, c90b9e1b | #688 5741cdd4 (thread resolved via #288) | #681 514b7a97
Open / NEXT:
  1. #274 (fx-274, UNCOMMITTED): supportAccess.js nextCheckIn capped at RECHECK_MS + test (red seen, 1442/1442 x2).
     Threads SupportAccessPanel.jsx:59 (keep last rows on failed refresh, stale banner) and :111 (words limited to the
     ended grant; endedMessage(result, ticket)) — wording PROPOSED to coordinator (see my message), waiting for OK.
     Then commit all, push claude/support-access-end, reply + resolve both threads, reply to the nit.
  2. #271 (fx-271 at 0a01fbac): 5 nits + 1 design nit + 2 threads (ReviewsPage.jsx:123, :165) + 1 outdated thread
     (4810583727): substring city match "York"/"New York" (server side, whole word compare: SQL is #267's file, ask
     coordinator if SQL is needed), truncated Google list shown as complete (show "first N"), stale snapshot after
     another tab switches (:284), lost finish response drops saved marker (:81), load error role=alert (:237),
     DESIGN_SYSTEM.md:173 one-sentence claim. Wording changes: propose first.
  3. #285 and #728: merge main (99fdd237), main's deploy-order lines first.
  Do NOT touch #686, #687, #729, #746, #257; #267 only with the coordinator's word.
Leftover DB on the isolated server: zxrules, zxrules_live, zxrules_tpl_rv128557202 (pre-existing, not mine).
#274 62384950 DONE (pushed, threads resolved). NOW #702 browser test text, then #271.
#702 0a134819 DONE (browser test text). NOW #271 (see end-of-run notes).

## Sixth fixer (9 Dec)
DONE: #691 964eb27a (archive verify + banner words + merge #683), #683 5d4c8fde (race test), #267 db9d3712 (city whole parts),
#268 06ff2f52, #270 8db5452f (merges). #702 cda87ced committed LOCALLY (merge #691), push after browser run
(build: VITE_ONBOARDING_FAKE=1 ... vite build --outDir scratchpad/zq702b_dist; preview port 5161; AXE=scratchpad/zaxe/axe.min.js).
#271 fx-271 at d613c2b4 (merge #270, not pushed): front-end fixes in progress; wording proposed to coordinator.
#683 has 4 old unresolved CodeAnt threads (PaymentStopBanner.jsx:11, BusinessApp.jsx:186, paymentStop.js outdated, :51): asked coordinator.
#271 789d83ea DONE (threads resolved, nit comment 7540492707). NOW #683 four threads (coordinator decided words), then re-merge 683->691->702, #702 axe wait.
#280 a2f8ce19 DONE, #742 body DONE, #683 0a0129de DONE (4 threads), #691 0c6f9266 (merge 683). #702 801ebc88 local (axe wait + merge 691), browser run zq702b_browser3.log. NOW #285/#728.
#270 48698957 (new thread fixed), #271 31125677 (merge), #285 04613ae5, #728 97d73452 DONE. #742 body DONE.
#702 801ebc88 LOCAL: axe wait + merge #691; waiting on the browser run (zq702b_browser3.log) then push.
#702 new thread payState.js:36 (uncollectible words): proposed D-202 words to coordinator, waiting.
#702 31a00590 DONE pushed. ALL ASSIGNED WORK DONE (9 Dec).

## Seventh fixer (9 Dec): INDUSTRY THEMES STEP 2 + RECORD
Worktrees: fx-wsident (branch fx/wsident -> claude/workspace-identity, PR #749 to main), fx-idrecord (fx/identity-record,
based on #745's claude/deploy-record-8dec because both append to sql/MANIFEST).
#749: sql/zella_workspace_identity.sql pins zella_my_workspaces() 9e59bccd (prod = isolated template), result 2b914dcb;
suite tests/workspace_identity/run.sh (30 checks), builds --until zella_industry_identity then applies step 1 itself.
Record: MANIFEST + deploy-order comment + SCHEMA_STATUS/DEPLOY_ORDER/MEMORY; 8 suites that apply step 1 themselves now
build --until zella_industry_identity. sql/live/production.fingerprint NOT changed (needs owner's read-only capture).
DONE: #749 80874a53 (step 2; 30/30 x2 alone and x2 merged with #750), #750 c03245d9 (record, base = #745's branch).
Notes: tests/offer_code_attempts/run.sh on #745 will fail its template-OID check (--until of a MANIFEST file makes no
template); #749's suite handles that case. admin_industry_reads fails 2 checks (salon "needs you" 1->0) on #745's head
too (pre-existing). production.fingerprint needs the owner's read-only capture after step 1 (isolated: groups
01 02 27 51 d7 differ, 5,071 items, lines md5 1ffa7153).

## Eighth fixer (9 Dec)
#745 0f5b6b8c DONE (offer_code_attempts template check; admin_industry_reads fixture). #683 not merged -> #748 P3 skipped. NOW SCHEMA_STATUS google_profile count, adminOps wording, then CodeAnt sweep (scratchpad/zcastat_9dec.txt).
Note: fx-idrecord has c6bf75e3 (fingerprint) LOCAL, not pushed; #750 on GitHub = c03245d9.
#750 e7454900 (merge #745, live check clean), #607 96d6b79b (paused or canceled) DONE. SCHEMA_STATUS google_profile already 326 on #267..#271 (nothing to do). NOW CodeAnt sweep.
#255 d40193d3 DONE (Critical + 2 nits, 0 threads). Sweep list: scratchpad/z9_threads.txt (unresolved threads as of start). NEXT Criticals: #291 4845623036, #283 4845579525, #745 cards/05.md:11; then Majors.
#291 08870db7 DONE. NOW #255 owner decision record + reviewer P3s (archived_at in tuple; record field type change).
#255 74e56cb9 DONE (P3s + D-270). NOW Criticals #283, #745.
#283 00ecbd04 DONE. NOW #745 threads (Critical cards/05.md:11 + 4 Majors) + nitpicks.
#683 fe217a72 DONE (D-271). #691/#702 need re-merge of #683 (coordinator's call). Back to #745 (docs + test fixes local, uncommitted in fx-745).
#691 54cc531c DONE (merge 683). #702 not re-merged (not asked).
#745 dd007e40 DONE; #691 54cc531c, #702 1fff408e (merges) DONE. #750 needs re-merge of #745 (ask). NEXT: Majors from z9_threads.txt: #607, #747(7), #708, #700(3), #699, #696(2), #695, #692, #682(2), #681(2), #288, #279; then nitpicks.
#750 6934f209 DONE (merge 745). NOW #607 thread 4851088230 (release-order trigger on update).
#607 b24ff1f2 DONE (thread). OPEN on #607: nitpick 7438067710 #1 (sql:171-174 move guard accepts a destination cancelled
or suspended after approval; move_complete in sql/zella_number_moves.sql (merged, pending) moves it paused with no
business check). Asked coordinator: fix in move_complete (cancel the move) or the guard, or dispute.

## Eighth fixer, end of run (9 Dec) — handed off near a full context
Pushed this run (all in ready_for_review.md): #745 0f5b6b8c, dd007e40 | #750 e7454900, 6934f209 | #607 96d6b79b, b24ff1f2 |
#255 2971c4ec, d40193d3, 74e56cb9 (D-270) | #291 08870db7 | #283 00ecbd04 | #683 fe217a72 (D-271) | #691 54cc531c | #702 1fff408e.
Worktrees new: fx-291, fx-283 (branches fx/291, fx/283). web/node_modules symlinks added in fx-255, fx-291, fx-683, fx-691, fx-702.
Helper: scratchpad/z9_nits.sh <PR> prints the latest CodeAnt Nitpicks comment. Thread list at start: scratchpad/z9_threads.txt.
Resolve a thread: POST repos/.../pulls/<n>/ccr/comments/<first comment id>/resolve.
NEXT (Majors still unresolved, from z9_threads.txt): #747 (7 threads; owner-facing CRM redesign PR, check with coordinator),
#708 4811224142, #700 x3, #699 4846193538, #696 x2 (security, erasure regex), #695 (outdated, MEMORY), #692 4846053964,
#682 x2 (paymentStop.js:16 design; rollback:92 archive row delete), #681 x2 (restore of a suspended business skips its own
fallback check), #288 4851431392 (multi-row invitation insert vs seat limit), #279 4849288986 (o1 split across lines).
Then nitpicks on PRs whose latest review is of the current head (scratchpad/zcastat_9dec.txt; re-run castat.sh first).
#748 P3 waits for #683 to merge. Skip #686 #687 #729 #746 #257.
#607 4cdf0c00 DONE (D-272). NOW Majors: #708.
#708 thread resolved (fix 2b3978f1 already in head). #700 1eb4e3bc DONE (3 threads). NOW #699.
#699 5305b8f6 DONE. NOW #696.
#696 07b7cd40 DONE. #698/#700 carry the old 4f3a2a6a: re-merge asked. NOW #695.
#695 thread resolved (fix 3de5c742 in head). #696 8014ecee (P3s), cascade #698 52100dbc, #700 0d4c7f13 DONE. NOW #692.
#696 85c34f3b, #698 48ba6f55, #700 31099d3d DONE (birthday cascade). NOW #692 rollback race (test written, debug DB names in z10_692_dbg_names), then #695 main merge.
#692 401c8048 DONE. Asked: cascade 692->696->698->700. NOW #695 main merge.
#695 16f131e1 DONE (main merge). NOW #696: merge #692 401c8048, stem fix (red seen 47/2, test edit uncommitted in fx-696), cascade 698/700.
#695 16f131e1, #696 c4948b80, #698 559b1c18, #700 f0f170df DONE (one cascade). NOW #682 x2.
#700 abf5535b purge.ts thread DONE. NOW #692 2 new threads (business_export_tables condition: approved jobs with no table row not marked).

## Ninth fixer (9 Dec), progress notes
Pushed: #607 4cdf0c00 (D-272) | #708 resolved (no push) | #700 1eb4e3bc, then cascade merges, abf5535b (purge.ts throw) |
#699 5305b8f6 | #696 07b7cd40, 8014ecee, 85c34f3b, c4948b80 (redact pin now 5bf727ff) | #698 fa55a27c, 52100dbc, 48ba6f55, 559b1c18 |
#700 0d4c7f13, 31099d3d, f0f170df, abf5535b | #695 resolved (no push), then 16f131e1 (main merge) | #692 401c8048 (rollback race).
Helpers: scratchpad/z10_thr.sh <PR> prints unresolved threads with comments; z10_open.txt = open PRs; z10_run699.sh.
md5 method: throwaway DB on the isolated server, create only the function with check_function_bodies off; reproduce the old md5 first.
Don't run erase suites in parallel (build_live "tuple concurrently updated"); run them one after another.
IN PROGRESS #692 (2 new threads 4852983350 DEPLOY_ORDER:792, 4852983362 sql:102): plan = replace zella_export_files
(production 580156e5, sql/zella_business_export.sql) so record-files objects of a crm_record_files row with status
'removed' are never listed (erased customer's files awaiting cleanup); DEPLOY_ORDER words: an export with no table copied
yet is not marked; it copies the customer already erased (copy lock) and no removed file. Then cascade 692->696->698->700.
Remaining after: Majors #682 x2, #681 x2, #288, #279; #747 7 threads listed for the coordinator; then nitpicks (castat.sh).
#692 7685f449 DONE (export_files). Cascade to 696/698/700 needed (ask).
#692 489edf96, #696 174dfae4, #698 8c7187ff, #700 74f832d8 DONE (one cascade). Coordinator requests CodeAnt: NO more pushes to this chain until told. NEXT: #682 x2.
COORD (9 Dec): after #682, #681, #288, #279 take #747's 7 threads (worktree scratchpad/crm-redesign; keep design decisions: wrap approved components, tokens only; visual/product change -> message coordinator with options). After pushing #747 merge it into #748 and #751 (and #752 through #748), merge commits. Chain 692/696/698/700: NO pushes until coordinator says.
#682 bfc26ab0 rollback thread DONE; paymentStop.js:16 thread waiting for wording; cascade 683/691/702 asked. NOW #681.
#681 d3d664c0 DONE. NOW #682 paymentStop 'Not sent' (A) + cascade 682->683->691->702 (keep D-271 rules, #691 renewal words).
#682 93d43f13 DONE. NOW cascade 682->683->691->702.
COORD: #702 merge: refreshedStop and stopAlert (payState.js) must treat {unknown:true} like a failed read (red test: stale + unknown -> 'may be out of date' + Try again); check #683 banner unknown => no Pay now. #681 P1 (deletion cancel flag zella.deletion_cancel, set_config in zella_business_deletion_cancel, only suspension set by freeze) + P2 (LIFECYCLE_ERRORS FALLBACK_NUMBER_REQUIRED 409, wording given) after cascade; record ruling in MEMORY.
Cascade 682->683 7b0f3e8f ->691 784c5b73 ->702 810e5066 DONE. NOW #681 P1/P2.
#681 a5003727 P1/P2 DONE. NEXT #288, #279, then #747 (+ merge into #748, #751, #752 via #748).
#288 fdc4bdd1 DONE (dispute). NOW #279.
#279 6c144f81 DONE. NOW #747 (worktree scratchpad/crm-redesign), then merge into #748, #751, #752.

## Ninth fixer, end of run (9 Dec) — handed off near a full context
Pushed this run (all in ready_for_review.md, with red/green counts):
  #607 4cdf0c00 (D-272 move to a closed destination cancels + alert; new file sql/zella_number_move_closed_destination.sql)
  #708 thread resolved (fix already in head) | #695 thread resolved; 16f131e1 (main 99fdd237 merged, rehearsal test.sh 149 x2)
  #700 1eb4e3bc, abf5535b (purge.ts throw), merges 0d4c7f13 31099d3d f0f170df 74f832d8
  #699 5305b8f6 | #696 07b7cd40 8014ecee 85c34f3b c4948b80 321d7b01 174dfae4 (redact pin 5bf727ff)
  #698 fa55a27c 52100dbc 48ba6f55 559b1c18 8c7187ff | #692 401c8048 7685f449 489edf96 (zella_export_files 47c98f01)
  #682 bfc26ab0 93d43f13 ("Not sent", {unknown:true}) | #683 7b0f3e8f | #691 784c5b73 | #702 810e5066 (refreshedStop unknown)
  #681 d3d664c0 a5003727 (restore needs fallback; deletion-cancel flag; LIFECYCLE_ERRORS 409)
  #288 fdc4bdd1 (Major disputed with a regression test) | #279 6c144f81, 0874c03e (CRLF; coordinator to request CodeAnt)
Chain 692/696/698/700: coordinator requested CodeAnt; NO pushes to it until told.

OPEN, in this order:
 1. #681 (fx-681 at a5003727, clean): OWNER RULING "Same number cant use" (record as D-273 if still free on every open PR;
    D-272 is #607's): a Zella Voice number of ANY business (suspended or deletion-frozen included) can never be saved as
    another business's fallback (zella_fallback_number / guard: today zella_business_for_number skips suspended and
    cancelled businesses, so check business_phone_numbers directly; FALLBACK_NUMBER_REQUIRED or a clearer code, plain
    admin and owner words, map in LIFECYCLE_ERRORS/settings as needed). Defence in depth: zella_business_deletion_cancel
    (replaced in #681, now 56643b66) must NEVER fail: with an existing clash the account is kept, the business stays
    paused, and a platform alert says another business uses its number as a fallback. P3: recognise the deletion freeze
    by a dedicated marker (a column or the deletion request link), not suspension_reason text; a schema change must be
    version guarded with an exact rollback. Red tests first: (1) saving a frozen business's number as a fallback refused;
    (2) a pre-existing clash + Keep my account: cancel succeeds, stays paused, alert raised; (3) an admin suspension with
    the freeze note text is not lifted by a cancel. Re-pin guard (3fb5cc51) and deletion_cancel (56643b66) everywhere
    (file, rollback, DEPLOY_ORDER pin block + its test string, SCHEMA_STATUS, MEMORY). Record D-273 in DECISIONS (format
    as D-272 in #607), MEMORY, PRODUCT. Suite: tests/fallback_number_required/run.sh (99 now); edge deno tests 402.
 2. #747 (worktree scratchpad/crm-redesign, branch claude/crm-redesign-design, LOCAL commit c2d1af02 NOT pushed: navGroups
    child gate + SummaryTile state, web 1282 x2). Remaining 5 doc threads (all Major): plan.md:150 (360px phone
    screenshot, UX-21), DESIGN_SYSTEM.md:807 (identity claim: nothing populates workspace.industry_identity yet),
    MEMORY.md:1820 (/app/mockup is not a preview route), plan.md:141 (standalone HTML mock-up can diverge), plan.md:149
    (preview needs menu=new). Coordinator: keep its design decisions (wrap approved components, tokens only); a
    visual/product change -> message the coordinator with options. Then push, reply+resolve all 7 threads (code thread
    ids 4851782430 navGroups, 4851961334 SummaryTile), and merge #747 into #748 and #751 (and #752 through #748), merge
    commits, suites, report heads.
 3. Then nitpicks on PRs whose latest CodeAnt review covers the head (re-run castat.sh first). #748 P3 waits for #683.
Notes: don't run erase suites in parallel (build_live "tuple concurrently updated"). scratchpad/z10_rowmerge.py resolves
SCHEMA_STATUS row conflicts (rows of named files from THEIRS). zpb_bill_tpl on the server is not mine (made 06:54 by
someone else). Leftover DBs from me: none (checked zer_%, zr6%, zr7% after each kill).
#681 2f9db05d DONE (D-273, kept_paused, marker). NOW #747.
#681 db6b021b DONE (banner). fx-681 web/node_modules symlink added (cause of the 5 web failures). NOW #747.
#747 c04b7aad DONE (7 threads resolved). NOW merges 747->748, 747->751, 748->752.
#748 4f110034, #751 0455da74, #752 aace6f6a DONE (merges). NOW nitpicks (castat.sh).
PAUSED nitpicks: fx-681 has UNCOMMITTED appwait fix for 3 sleep races (CodeAnt nitpick run.sh:232), runs z11_681_g8/g9 in bg; adminOps:34 nitpick stale (reply with evidence). Other nitpick candidates: 268 271 279 280 285 401 602 603 688 695 701 708 728 749 750 752(4 new on aace6f6a). NOW main 2b565820 merges: 687 729 257 744 679 283 607.
main merges DONE: 687 20c2d9a0, 729 f075ede6, 257 d0c775f5, 744 2b7ddeca, 679 e432aad7, 283 bf63327a, 607 4ee78fe4. NEXT chain bases: 745(->750), 401(->688,602), 267(->268) ?, 258 ?; also 681 728 291 285 274 show mergeable false.
re-merges vs 61ca4f88/8c378bd7 DONE: 257 4ee1fe14, 283 c7be57ed, 607 4b01eb15, 729 98196538. #745 25f00a7b local (lc745+rr running). NEXT #401, #681, then 728 291 285 274; then nitpicks (fx-681 appwait fix uncommitted: appwait FAILs to debug).
#681 a01217cb DONE (appwait + main). #401 IN PROGRESS: rollback fix uncommitted (red 38/1 green 39/39); nits 1 MEMORY, 2 PRODUCT, design ProviderOrders 44px remain; then cascade 401->688,602; then #745 nits + merge into #750 + live check.
#401 5608e070 nits DONE; cascade #688 and #602 DONE. NEXT #745 nits (z9_nits.sh) + merge into #750 + live check; then 728 291 285 274 main merges; then nitpick sweep.
#283 ab35e2b3 DONE (fail-closed model word). #602 1d929454 DONE (dup rows). NOW #745 nits local (cns suite).
#745 461c526b nits DONE; #750 322cab98 DONE (merge 745, live check 0 differ). #283 11800a3b (P3). NEXT: main merges for 728 291 285 274 (check mergeable), then nitpick sweep list.
S: 745 pushed; #750 industry_identity name_claim uncommitted in fx-idrecord (runs ok, 2nd run bg); then merge 745 into 750; 728/285/274 merged locally (suites); lint catalog drift task queued.
#285 a03472cb, #274 9a60c996 pushed. #728 311ba93b local (merge_keeps/backfill suites running). Then #291, then lint drift.

## Tenth fixer, end of run (9 Dec) — written near a full context; see ready_for_review.md for every head
Pushed: #681 2f9db05d (D-273), db6b021b (kept_paused banner), a01217cb (appwait races + main) | #747 c04b7aad (7 threads) |
#748 4f110034, #751 0455da74, #752 aace6f6a (merges of #747) | main merges: #687 20c2d9a0, #744 2b7ddeca, #679 e432aad7,
#257 4ee1fe14, #283 c7be57ed then ab35e2b3 (fail-closed model word, Major thread resolved) then 11800a3b (P3 words),
#607 4b01eb15, #729 98196538, #745 25f00a7b then 461c526b (4 nits) then d008e0f4 (P3), #750 322cab98 then 0ab9328b
(industry_identity on name_claim), #401 2344f0ff then 5608e070 (4 nits), #688 aea93998, #602 171f9304 then 1d929454
(dup rows), #285 a03472cb, #274 9a60c996.
PUSHED LATER: #728 311ba93b, #291 c4aab64d, #729 a0b297b7 (2 nits).
  consent_tie_opt_out 68/68, web ok; merge_keeps_opt_out log z11_728_merge_keeps_opt_out.log, backfill suite next).
  #291 fx-291 c4aab64d (main merge; MEMORY main entries first; web 1230, receptionistProblem 18/18; suites running:
  z11_291_rpp.log, z11_291_claim.log).
NEXT (coordinator order): push #728, #291; then #255, #267 (cascade #268 #270 #271), #699, #258 (base of #269), #689:
  fix open CodeAnt nitpicks on each FIRST, then merge main once. Then the lint catalog drift check (npm run lint on
  claude/crm-phone fails on two SQL alert kinds; drift_test.mjs on main also exits 1: zella_reminder_unknown.sql's
  reminder_unknown kind and reminder.reconciled action lack catalog labels -> find the merged PR, small fix PR).
Then the nitpick sweep (z11_castat.txt; candidates 268 271 279 280 288 603 695 701 708 728 749 752).
Helpers: z11_bothfirst.py (conflict: theirs then ours), z11_rows3.py (per-row 3-way; WARNING: matches rows by
prefix, so a renamed row "(replaced)" is kept twice: check `cut -d'|' -f2-3 | sort | uniq -d` vs main after),
z11_mm.sh <pr> <branch> (merge main, deploy-order main first), z11_nit.sh <pr> (latest CodeAnt nitpicks).
Lessons: under tests/lib/name_claim.sh a bare `wait` hangs on the claim session (name every job's pid); a script's
PGAPPNAME must sit on each background command line; deploy-order "main first" yields to a file's own stated
dependency (erase after #728). Every fx-* worktree needs web/node_modules -> /home/user/zella-ai/web/node_modules.
FINAL (tenth fixer): #291 and #728 pushed (suites all green). Remaining queue for the next fixer, in the coordinator's order: #255, #267 (cascade #268 #270 #271), #699, #258, #689: fix open CodeAnt nitpicks first, then one main merge each; then the lint catalog drift check; then the nitpick sweep. No local unpushed work in any worktree I touched (fx-681 fx-401 fx-602 fx-688 fx-745 fx-idrecord fx-729 fx-283 fx-607 fx-257 fx-744 fx-687 fx-679 fx-285 fx-274 fx-291 fx-728 crm-*). No leftover test DBs of mine.
#267 fx-267 LOCAL 44b133a9 fix + merge main (unpushed; suites not yet re-run after merge); paused for the coordinator's 9 Dec pm round

## Eleventh fixer, progress (9 Dec, written mid-run)
Pushed (all in ready_for_review.md): #255 65ad51f4 | #681 c1ca5dfc, a6d3ada3 (render test web/tests/guardRefusalRender.test.mjs:
rolldown bundle + headless Chrome; rolldown 1.2.14 devDependency) | #283 88631664, 21d69e19, 724eeb34 | #285 24723f38 |
#274 1e762861, d919aa40 | #401 0065b092 | #688 2d61df81 | #602 f9834173, c7b493a4 | #745 f12b9324 | #750 41f711ce |
#267 c64ade3f, dce2357e (merge main 083778fe + "#682 merges first" note; fixes #268's Major thread at its source) |
#607 3ab5b64f | #729 ea7d556e, 718bd0f1 (merges #607).
IN PROGRESS: #283 fx-283 local merge of #729 718bd0f1 (deploy-order: #607, #726 block, then #283 with a comment why it
may follow the "last" block); suites running (export_no_model, rehearsal test). Push after merge-tree vs latest main.
QUEUE (coordinator order): conflict-free docs PR (claude/conflict-free-deploy-docs, worktree fx-cfd at main 083778fe,
nothing written yet; spec in the coordinator's message: deploy-order.d/ + scripts/deploy_order.mjs assembler, deploy-steps/,
schema-status.d/, memory.d/, CLAUDE.md lines, red-first tests; equivalence with old list; open via REST). HOLD until it
merges: #274 Major thread (SupportAccessPanel.jsx:34 poll while open even with no open grants; stop when hidden; red
first; reply that the 09:48 line 46 nit is fixed in d919aa40), #267 cascade into #268 (2 nits: index.ts:235 saved:true
after a disconnect during listProfiles; :246 can_link true for a suspended business) then #270, #271 (2 threads
googleProfile.js:208, ReviewsPage.jsx:290 + 1 design nit googleProfile.js:186). Then #401 3 nits (ProviderOrders.jsx:43
vapiImport real state; OwnerPages.css:1219 44px to 767px; :25 stale "as of" warning) + main merge, cascade #688, #602
(+ PRODUCT.md:490 Cancel order sentence into the active "AI and phone" row). Then #699, #258/#269, #689, lint catalog drift.
Lessons: run build_live-based suites ONE AT A TIME (parallel builds hit "tuple concurrently updated" on cluster objects);
bare `wait` under name_claim.sh hangs (name every pid); throwaway md5 method: create only the function in a scratch DB
with check_function_bodies off, reproduce the old md5 first.

## Eleventh fixer, end of run (9 Dec) — every head is in ready_for_review.md; nothing unpushed in any worktree
Pushed this run: #255 65ad51f4 | #681 c1ca5dfc, a6d3ada3, f1c553cb (failureText in secondPerson.js for the 3 non-Guard
paths; render test renders the real RoutingDialog; main b53172dc merged) | #283 88631664, 21d69e19, 724eeb34, 1b3a6e72
(merges #729 718bd0f1) | #285 24723f38 | #274 1e762861, d919aa40 | #401 0065b092 | #688 2d61df81 | #602 f9834173,
c7b493a4 (edge reason checks by code points: owner-provision-business/reason_chars.ts) | #745 f12b9324 | #750 41f711ce |
#267 c64ade3f, dce2357e | #607 3ab5b64f (merged by owner) | #729 ea7d556e, 718bd0f1 (merges #607).
NEW PRs: #753 claude/conflict-free-deploy-docs 419f8471 (D-275; worktree fx-cfd) and #755 claude/fix-reminder-catalog-labels
fceed374 (worktree fx-cat).
WAITING ON MERGES, in order:
 1. Owner merges #729 then #283 (both still edit deploy-order.txt). Then merge main into #753 (fx-cfd): convert their
    deploy-order.txt lines into deploy-order.d files (scratchpad/z12_convert.py logic: a later time, e.g. 202612091xxx),
    move any new DEPLOY_ORDER sections/SCHEMA_STATUS pending rows into deploy-steps/ and schema-status.d/
    (scratchpad/z12_split.py), drop names from KNOWN_UNLISTED in tests/deploy_order/test.mjs as #729 lists/applies them,
    regenerate tests/deploy_order/fixtures? NO: the fixture is the 9 Dec snapshot; the test checks relative order only.
    Also expect #750's record PR moving 3 applied files (zella_service_role_default_grants, zella_plan_audit_member_reads,
    zella_delivery_summary_outcomes) from the order to MANIFEST: delete their deploy-order.d files, move their
    schema-status.d rows back into SCHEMA_STATUS.md. Rerun: node --test tests/deploy_order/test.mjs, release_rehearsal
    test.sh (144), web tests.
 2. After #753 merges: each open PR moves ITS OWN lines into its own files once in its next main merge. Then:
    main merges for #745, #285, #401 (all conflict with main b53172dc); #274 Major thread (SupportAccessPanel.jsx:34:
    poll while open even with no open grants, sensible interval, stop when hidden; red first; reply that the 09:48
    line-46 nit is fixed in d919aa40); #267 cascade into #268 (nits index.ts:235 saved:true after disconnect during
    listProfiles; :246 can_link true for a suspended business; reply/resolve thread 4852444784: fixed at source in #267
    dce2357e DEPLOY_ORDER note "#682 merges first") then #270, #271 (threads googleProfile.js:208, ReviewsPage.jsx:290;
    design nit googleProfile.js:186); #401 3 nits (ProviderOrders.jsx:43 vapiImport real state; OwnerPages.css:1219
    44px up to 767px; :25 stale "as of" warning) then cascade #688, #602 (+ PRODUCT.md:490: move the Cancel order sentence
    into the active "AI and phone" row, leave the "(replaced)" row alone). Then #699, #258/#269, #689, nitpick sweep.
Notes: cartesia_voices and security_fixes suites need a zprod3 template this server lacks (same on main). Render tests:
web/tests/render/renderInChrome.mjs (rolldown + /usr/bin/google-chrome --dump-dom). Test DBs: none of mine left.

## Twelfth fixer, end of run (9 Dec, evening) — every head is in ready_for_review.md; nothing unpushed
Main is still b53172dc: #729 and #283 NOT merged yet, so queue item 2 (#753 main merge) and item 3 have not started.
Pushed this run (code-only queue 1 + coordinator rounds):
 #279 fd9a0b43 (in-word split) | #750 771d3986 (on-exit cleanup) | NEW #756 a74de8459 (safety_test.ts names from pieces;
 the other 59 model-name hits on main are applied/baseline or setting values: leave them) | #708 (PgSleep wait; 93/93)
 | #682 e93fa827 (not installed = not paused, PAYMENT_STOP_NOT_INSTALLED) | #683 4ce19f45 then 767f95ce (viewer calendar
 gating; receptionist "Checking…"/"Status unknown" option A; rollback removes only its own cron job; preview
 PAYMENT_STOP_READ_OFF) | #691 938570b0/b88838fb then 62789190 (renewal Pay now only with a payable plan bill, option A;
 W4 MEMORY) | #702 67e69557 .. 5b810b5a (stop read after payments; failed first read said; Checking… line; P2 test)
 | #682 b088f788 (phone "Not sent") cascaded: #683 0df3db54, #691 82fc9ef3, #702 f8ecdf56
 | #692 9cd6865f, 17931bd0, f4c4b5d1 (stack(); W1/W2; corrected W3) | cascade #696 2246356c, #698 32fcd1f5 then
 874ca331, #700 74cd1230.
Replies only: #690 (already fixed), #691 grace_period nit (dispute), #681 adminOps.jsx:34 nit is a stale repeat (answered 4x).
OPEN, not done:
 - #703/#708 not cascaded from #691 (#703 already conflicts with its base #691: needs a real merge).
 - #682 nits 1-3 (prepare_sms/email race; docs MEMORY:789/PRODUCT:868) and 5 (BusinessProfile.jsx:407 timeline uses the
   old due_at for a payment-stopped callback); nit 4 done (b088f788). Any 682 change cascades 683->691->702 (z12_cas.sh).
 - #742 3 Major threads (emergency_ack index lock; billing-chain files lack zella_schema_change) touch DEPLOY_ORDER: after #753.
 - #695 2 nits + 3 threads; #705 4 nits (untouched since 5 Dec); #700 2 DEPLOY_ORDER threads; #603 nit (603 conflicts base).
 - Queue items 2 and 3 of the brief (unchanged; see Eleventh fixer end of run), incl. the coordinator note: whichever of
   #753 and the #729->#745->#750->#754 chain lands second deletes the 3 deploy-order.d + 3 schema-status.d files for A1-A3
   and keeps the three "applied 9 Dec" rows in SCHEMA_STATUS.md.
Helpers: z12_st.sh (per-PR merge/nit/thread status), z12_nit.sh (latest CodeAnt-authored nitpick), z12_cas.sh (cascade:
 merge parent, web tests, base/main checks, push). Lessons: pg_cron on the isolated server lacks cron.unschedule(bigint),
 use the name; a migration's own md5 guard refuses an edited copy, so mutation-test by replacing the applied function;
 `git worktree add` with -C uses paths relative to the main clone: always pass absolute scratchpad paths.
Test DBs: none of mine left (checked).

## Thirteenth fixer, end of run (9 Dec, night) — every head is in ready_for_review.md; nothing unpushed
Main is still b53172dc (#729/#283 not merged): queue items 2 and 3 not started (see Eleventh/Twelfth notes).
Pushed (queue item 1 done):
 #682 67ae7f19 (nit 5 callbackAt: a payment-paused callback sits when skipped) + c22a449b (nits 1-3, coordinator option A:
 docs/SQL comment say a message already prepared may still go out within seconds; the required follow-up file also makes
 the log step recheck the stop; no md5 change; automations 48/0) -> cascade #683 954f2b32, #691 765cb6ec, #702 6e31e65f
 (PRODUCT row conflict in 683/691: HEAD's row + the same parenthetical). Reply comment 7549463573.
 #695 d0273b9c: 3 threads resolved (seed row ids line "-- sample row ids:", reads in UTC/fixed styles via READ=(env
 PGOPTIONS...), trim rollback no-op is intentional) + 2 nits (REMOVAL_CHECKED after the check; DEPLOY_ORDER wording);
 test.sh cases 33-35, fixtures sample_wrongid, sample_tz; 154/0 twice.
 #705 019f6bee (merges main b53172dc): edge finalizer refusal after the email recorded failed (except CLOSED/NOT_FOUND);
 zella_team_capacity_trg refuses ALREADY_INVITED after its business lock, md5 a282dbde -> d0937053 (file + rollback);
 nit 3 already fixed (368582f6), nit 4 PeopleTab not in diff. Still open from 705.md: its 3 files not in deploy order
 (do as .d files after #753), suites not on name_claim.
 #602 70e65ab3: web tests businessesList/tenantSearch inline reason_chars.ts (were red on c7b493a4).
 #603 0bb53782: merges #602; nit: edge refusals carry their code; decide/cancel dialogs refresh on NOT_PENDING.
 #703 16cf46e9: merges #691 (new worktree fx-703; prh12-703 has SOMEONE ELSE'S uncommitted WIP - leave it).
 #708 5dd53d38: merges #703. Main conflicts of 703/708 now only DECISIONS.md + deploy-order.txt.
Lessons: deno = scratchpad/denotool/node_modules/@deno/linux-x64-glibc/deno with DENO_DIR=scratchpad/denotool/cache;
 prepaid_bills needs deno on PATH. Many suites leave DB and ZPG_TEMPLATE behind: unmark template, drop both.
 Thread resolve: POST repos/.../pulls/N/ccr/comments/<first comment id>/resolve; reply: POST pulls/N/comments/<id>/replies.
Test DBs: none of mine left (checked, z13%).
 Later this run: #274 852f96dd (Major thread resolved: minute poll while visible; nit mayEnd), #401 b30b9abb (3 nits)
 cascaded #688 e011efb6 (its 760px test -> 767), #602 46cfe9b1, #603 8ed550d4.
 Lesson: after a conflicted merge use `git commit --no-edit --cleanup=strip`: plain --no-edit kept "# Conflicts:" lines
 after the session line in #703 16cf46e9 and #603 8ed550d4 (pushed; not rewritten, no force-push).
 Also: #268 08cefcae (merges #267; 2 edge nits; DEPLOY_ORDER thread resolved; new worktree fy-268 because fx/268 has an
 OLD UNPUSHED merge 1ee0d5a0 - not mine, left), #270 50c7ebf3, #271 cddc5e30 + f7cefc6d (2 threads resolved + nit),
 #280 e45dd5f0 (docs nit). fx-274 and fx-271 have a REAL web/node_modules dir: `ln -sfn` there makes a nested link
 (removed); z12_cas.sh has the same trap.
 Sweep left (9 Dec night; nit count from z12_st): #255(1, replied 09:28?) #258(1+PRODUCT thread) #269(11 nits + thread
 ExportLinkPage.jsx:53, base #268 chain) #288(1 + thread run.sh:15) #291(2) #689(1) #690(1, replied) #692(2 new at 11:46)
 #698(thread flow.sql:91) #699(thread billing_stop_words.sql:185) #700(2 DEPLOY_ORDER threads, after #753) #701(3)
 #728(1) #742(3 Major, after #753) #747/#748/#749/#751/#752 (CRM agent's PRs? check owner before touching).
 #681 adminOps.jsx:34 nit is the stale repeat (answered 4x).

## Fourteenth fixer, end of run (9 Dec, evening) — every head is in ready_for_review.md; nothing unpushed
Main is 40d8e97c: #729 merged, #283 STILL OPEN, so queue item 2 (#753 main merge, deploy-order.d conversion, A1-A3
file deletions) has not started; the Eleventh/Twelfth notes still describe it.
The isolated PG16 had stopped (container restart, ~13:53); restarted with the pg_ctl line in the notes.
Pushed: #750 b2d22655 (ZSFX names <=41 with 7-digit PIDs in 4 suites + name_claim_test case 0; paced polls) | #754
69f3c985, 6c67c0b6 (MEMORY typo, card 0 reads, card E md5s by name) | #698 c126b8ea -> #700 612da99b | #291 32213486 |
#255 3781b0f1 | #269 5cd8e413 (export.mail_queued md5 bc066b6e; 44px) | #602 2710cee2 -> #603 72024595 | #288 355de133
(run-unique zxrules_<id>) | #699 d4938628 (stop words only for own plan bill, md5 ed60db8b) | #692 2d262c28 (coordinator
option A wording) -> #696 0cada8ae, #698 12bf15e7, #700 860d8800 | #701 0ad6eaec (paused_since = status_changed_at,
md5 fcfbd674; 3-column stage grid).
Replies only: #258 (nit already fixed; 2 threads resolved), #269 threads resolved, #689 (already consistent), #703 (both
fixed), #691 (repeat of grace_period, answered again), #692 nit 1 (kept conservative, PRV-5), #291 delivery-time race.
Held for #753 (deploy docs): #754 nit DEPLOY_ORDER:997, #288 nit DEPLOY_ORDER:944, #728 nit, #749 nit, #700's 2
DEPLOY_ORDER threads, #742's 3 Major threads, #753's own 6 nits + 2 threads. #681 adminOps.jsx:34 is the stale repeat.
Follow-ups for main (passed to coordinator): settings.ts:552/553 (vapiPhoneNumberId non-string; blank id), and
zella_number_move_closed_destination.sql:62 (lock order vs business delete) and :74 (alert wording).
Lessons: suites with fixed DB names (zbill_tabreads, zpb_stop_words, zxrules) refuse over leftovers: pass ZT_DB unique and
drop it after. deno on PATH: scratchpad/denobin/deno (symlink). Old-style suites: compute a new function md5 by
running just its create statement in the red run's leftover DB, then drop it.
Test DBs: none of mine left (checked z14 names).

## Fifteenth fixer (9 Dec, late)
TASK 1 DONE: #769 claude/deploy-record-9dec-max 051d7860 (worktree fx-dr98, branch fx/dr98; base #754 6c67c0b6 + main 40d8e97c merged):
 98 files in MANIFEST, deploy-order 54 pending, fingerprint 6530/5020a1bb (lc745-style check 0 differ), BACKEND_SCHEMA regen,
 evidence docs/archive/admin/handoff/deploy-9dec-max/. KNOWN: suites re-applying applied files fail (aiphone_fixtures re-applies
 zella_admin_access_safety): needs a harness follow-up PR (owner/coordinator call). #742 list: scratchpad/zdr98_742applied.txt.
TASK 2 IN PROGRESS: worktree fx-small (fx/small-fixes, from main): config.toml platform-emails (business-email/document-link already
 present), sql/zella_platform_emails_sending_index.sql + rollback + tests/platform_emails_sending_index/run.sh.
TASK 2 DONE: #770 claude/platform-emails-small-fixes 1410dc37 (14/14 x2). NOW TASK 3 (worktree fx-docs).
TASK 3 DONE: #771 claude/docs-cleanup-archive 5141d45b (worktree fx-docs). NOW TASK 4 sweep.
#750 d12f1115 (admin_documents nits: zclaim_on_exit + paced polls, 79/79 x2; reply 7564237295) merged into #769 97f6f244
 (admin_documents passes on #769 too). #742 comment 7564264128 (drop edits to 72 applied files). Waiting CodeAnt on 769/770
 (771 skipped by CodeAnt: >100 files). Sweep: most PRs conflict with main 40d8e97c; per coordinator, main merges wait for #753
 (and now #769). #758 (pricing v12, not in my queue) has 6 nits + 4 threads.
#753 90810d2d DONE (2 threads resolved, 6 nits; reply). #769 ae07ca15 (2 rows).
#770 b59959c0 DONE (nit: OID-bound record, 16/16 x2; reply). NOW #769 7 nits.
IN PROGRESS #769 7 nits (fx-dr98, UNCOMMITTED): DEPLOY_ORDER intro, generator anchor (re), dispatch_destination drop on build fail, inbound_email_sender + legal_hold_deletions run-unique ZPG_TEMPLATE, texting_sender race synced on PgSleep, usage_month waits out a month end. Suites + regen running: z15_suites769.sh -> z15_suites769.out; then cp zdr98_backend3.md docs/BACKEND_SCHEMA.md, commit, push, reply.
#769 a4522787 DONE (7 nits; reply). usage_month now --until its file. Leftover not mine: zella_usage_month (17:03).

## Fifteenth fixer, end of run (9 Dec, late) — nothing unpushed; no test DBs of mine left
NEW PRs: #769 claude/deploy-record-9dec-max a4522787 (task 1; contains #745/#750/#754 + main 40d8e97c), #770
claude/platform-emails-small-fixes b59959c0 (task 2), #771 claude/docs-cleanup-archive 5141d45b (task 3; CodeAnt skipped: >100 files).
Also pushed: #750 d12f1115 (2 nits), #753 90810d2d (2 Major threads resolved + 6 nits).
OPEN / NEXT:
 - Suites of the 98 applied files that build production and apply their own file (or aiphone_fixtures' prerequisites)
   fail on #769 (sample: number_move_closed_destination, admin_number_assign, payment_stop; aiphone_fixtures re-applies
   zella_admin_access_safety). Needs a harness follow-up PR (skip files the build holds; --until the tested file).
   usage_month already fixed in #769. Owner/coordinator decide: merge #769 first or wait.
 - #771 vs #745/#754/#769: whichever lands second moves docs/archive/admin/handoff/deploy-* to docs/archive/admin/handoff/.
 - #770 vs #769: both append to deploy-order.txt's end; the second keeps both.
 - Wait for CodeAnt re-reviews: #769 a4522787, #770 b59959c0, #753 90810d2d, #750 d12f1115.
 - Most open PRs conflict with main 40d8e97c; main merges wait for #753 (and #769), as the coordinator planned.
 - #758 (pricing v12, not in my queue): 6 nits + 4 threads.
HARNESS PR IN PROGRESS: fx-harness (fx/harness from #769 a4522787), aiphone_fixtures skips in-build files + AIPHONE_UNTIL in 18 suites (uncommitted). Before/after run: z16_ba.sh -> z16_results.txt. Merge-order section added to bodies of 753 769 770 771.
HARNESS: 26 files changed uncommitted in fx-harness; rerun z16_re.sh -> z16_results2.txt
HARNESS PR #773 claude/test-harness-applied-files ffd928fd (base #769). Before 9/32 ok, after 30/32 (texting_sender, brand_name_full rc1 both sides).
