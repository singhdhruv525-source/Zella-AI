# Merge readiness (PR closer 3, scan of 5 Dec 2026 ~14:10 UTC)

Rule: READY TO MERGE = CodeAnt's latest review on the current head, every thread and nitpick of every round fixed or answered, mergeable_state clean, base main.

## READY TO MERGE (merge in this order)

1. #297 `aaeab5a3` Switch code review to CodeAnt with Zella Voice rules
2. #609 `1fa2e2cd` Edge functions: one copy of the sign in state signing helpers
3. #640 `0c4e15d8` Web: one email and web address box, one terminology table
4. #675 `b6494e4b` Tests: share the schema change lock race helpers
5. #707 `6f13f835` Wording: "two step sign in" everywhere (BRD-4, BRD-6)
6. #265 `ee06f826` Plan: Google sign-in to link a business's Google profile (D-87, replac
7. #262 `2c126238` Unrecognized callers never change an existing customer (replaces #241)
8. #255 `f5674747` Only owners, admins and managers assign records; staff can't reach pri
9. #277 `ff183b70` Texting registration emails apply on top of main's version
10. #278 `3096ffa0` One callback per refused transfer
11. #694 `6ef2d8cb` Old daily renewal job leaves Stripe subscriptions to the one stop rule

Each of these edits DEPLOY_ORDER, MEMORY and SCHEMA_STATUS, so after each merge the next one may need a main merge and one more CodeAnt review.

## NEEDS WORK

- #252 `6761071c` Rollback runner: refuse hidden psql commands and run psql restricted (: 1 nitpick(s) of the latest round unanswered
- #253 `d95e2795` Industry data rollback keeps sensitive industries private (replaces #2: 1 nitpick(s) of the latest round unanswered
- #254 `7a167e14` contact_window test: same result at any time of day: 1 nitpick(s) of the latest round unanswered
- #257 `af078e00` Billing audit rows: Zella Voice owners only on admin pages; no staff o: 2 nitpick(s) of the latest round unanswered
- #258 `3c3c85b1` Business exports: Zella Voice staff can never download or open them (r: CodeAnt last reviewed b426f29e, head is 3c3c85b1 (needs final review)
- #260 `cf9120fe` Owner seat activates only through a current owner invitation (replaces: 3 nitpick(s) of the latest round unanswered
- #261 `8848927c` Offer code previews and claims share one attempt limit (replaces #219): 1 nitpick(s) of the latest round unanswered
- #263 `25df62a7` Registered phone routing identifiers never change in place (replaces #: 1 nitpick(s) of the latest round unanswered
- #264 `e2146e47` Industry record fields stay private through preset saves (replaces #22: 4 unanswered thread(s): web/supabase/functions/owner-provision-business/platform.ts:354, web/supabase/functions/owner-provision-business/platform.ts:369, docs/MEMORY.md:669, sql/zella_preset_field_privacy.sql:56
- #272 `e8037613` Email links open the right app pages: 4 unanswered thread(s): web/supabase/functions/_shared/businessEmails.js:692, web/supabase/functions/_shared/businessEmails.js:199, web/supabase/functions/_shared/businessEmails.js:204, web/supabase/functions/_shared/businessEmails.js:646
- #274 `3c8b3a25` (stacked on #272) End support access now: owners and admins (M14, D-93): 3 unanswered thread(s): web/src/settings/SupportAccessPanel.jsx:95, web/src/supportAccess.js:10, web/src/supportAccess.js:10; 1 nitpick(s) of the latest round unanswered
- #275 `c1458cda` (stacked on #272) Stop a number move: the business, until it is completed (M8, D-93): 2 unanswered thread(s): sql/zella_business_number_moves.sql:79, sql/zella_business_number_moves.sql:155; 2 nitpick(s) of the latest round unanswered
- #276 `6cfc2301` (stacked on #272) Texting registration: Send it again for owners and admins (M10, D-93): 4 nitpick(s) of the latest round unanswered
- #279 `ca632151` Block AI model names in PRs: 1 unanswered thread(s): scripts/check-model-names.mjs:158; 3 nitpick(s) of the latest round unanswered
- #283 `8a8e79b0` Keep the AI model name out of business exports: 3 unanswered thread(s): docs/MEMORY.md:1244, sql/zella_export_no_model.sql:74, sql/zella_export_no_model.sql:87; 1 nitpick(s) of the latest round unanswered
- #286 `ab86bfd5` Callbacks: at most 2 attempts: 5 unanswered thread(s): web/src/automationOptions.js:24, web/supabase/functions/owner-provision-business/index.ts:155, tests/call_attempts_cap/run.sh:9, sql/zella_call_attempts_cap.sql:171, sql/zella_call_attempts_cap.sql:182; 3 nitpick(s) of the latest round unanswered
- #287 `d3d34b37` Calls at the same time from the plan: 5 nitpick(s) of the latest round unanswered
- #288 `9a1deacc` (stacked on #284) Pending migrations apply in deploy order: merge state unknown; 2 nitpick(s) of the latest round unanswered
- #289 `445a7073` Auto-reload cap from the plan: 2 unanswered thread(s): sql/zella_auto_reload_cap_max.sql:57, sql/zella_auto_reload_cap_max.sql:104; 7 nitpick(s) of the latest round unanswered
- #291 `12621718` Receptionist page: a plain apology instead of technical errors: 3 nitpick(s) of the latest round unanswered
- #292 `6e72c806` (stacked on #278) Emergency callback keeps its wording when the transfer failure is repo: merge state dirty; 2 unanswered thread(s): docs/MEMORY.md:709, sql/zella_emergency_callback_late_failure.sql:52; 1 nitpick(s) of the latest round unanswered
- #358 `7fc52c85` Undoing a security rule needs a Zella Voice owner's approval (replaces: 4 unanswered thread(s): sql/rollback/zella_admin_mfa_enrollment_rollback.sql:66, sql/zella_rollback_approvals.sql:111, sql/zella_rollback_approvals.sql:119, sql/zella_rollback_approvals.sql:136; 3 nitpick(s) of the latest round unanswered
- #491 `44e7efc4` (stacked on #358) Platform approvers rollback needs a Zella Voice owner's approval (repl: 1 unanswered thread(s): sql/rollback/zella_platform_approvers_rollback.sql:70
- #604 `699ff2f9` Checkout that never reached Stripe no longer locks the plan: 1 unanswered thread(s): sql/zella_checkout_never_sent.sql:86; 3 nitpick(s) of the latest round unanswered
- #605 `084013d8` Calendar Sync: verify a stored event with the provider before changing: 1 unanswered thread(s): n8n/workflows/zella-calendar-sync.json:321; 4 nitpick(s) of the latest round unanswered
- #606 `5f1c74f2` Tests: share repeated setup through tests/lib helpers: 3 unanswered thread(s): tests/tenant_business_id/run.sh:8, tests/fk_indexes/run.sh:7, tests/messaging/run.sh:10; 2 nitpick(s) of the latest round unanswered
- #608 `c9d428ec` n8n: one copy of the follow-up kinds and the appointment time: 1 unanswered thread(s): n8n/src/load.mjs:19
- #671 `bf3c27b2` Failed payment stop R12a: the switch, the one check and the dry run: 2 unanswered thread(s): docs/PRODUCT.md:852, sql/rollback/zella_payment_stop_rollback.sql:41; 4 nitpick(s) of the latest round unanswered
- #672 `3c07c203` Reminder emails: name a rate limit or a timeout, wait 30 minutes after: 2 unanswered thread(s): n8n/test.mjs:313, n8n/workflows/zella-email-sender.json:298; 5 nitpick(s) of the latest round unanswered
- #673 `c499a740` n8n: one copy of the Decide result for text and email workers: 1 unanswered thread(s): n8n/src/load.mjs:20
- #674 `060bcac4` Web: the industry page's info box uses the shared info banner rule: designer's should item (className="banner-info" instead of adding .ic-apply to the shared rule) not done
- #676 `b1204e68` (stacked on #671) Failed payment stop R12b: members' writes refused while stopped: 3 unanswered thread(s): tests/payment_stop_writes/run.sh:32, docs/MEMORY.md:578, sql/zella_payment_stop_writes.sql:292; 2 nitpick(s) of the latest round unanswered
- #677 `07d09328` (stacked on #672) Reminder texts: name a rate limit or a timeout, wait 30 minutes after : 4 nitpick(s) of the latest round unanswered
- #678 `e866ff25` Phone messages: linked to a customer only on a real match (D-128): 3 unanswered thread(s): docs/MEMORY.md:633, sql/zella_message_caller_match.sql:70, sql/zella_message_caller_match.sql:134; 1 nitpick(s) of the latest round unanswered
- #680 `2446ba41` Customer erasure completes: qualification cleared to its default, not : 1 nitpick(s) of the latest round unanswered
- #681 `93cc9b79` Fallback number enforced by the database (D-126, D-131): 3 unanswered thread(s): docs/PRODUCT.md:857, sql/zella_fallback_number_required.sql:80, sql/zella_fallback_number_required.sql:119; 3 nitpick(s) of the latest round unanswered
- #682 `3c66fdb8` (stacked on #679) Failed payment stop R12d: automations paused through the message only : 5 nitpick(s) of the latest round unanswered
- #683 `e1d6cb16` (stacked on #682) [owned by rebuild agent; recorded only] Failed payment stop R12e: the banner, the notification and the pay pat: 4 unanswered thread(s): web/src/PaymentStopBanner.jsx:11, web/src/BusinessApp.jsx:185, web/src/paymentStop.js:23, web/src/paymentStop.js:50; 4 nitpick(s) of the latest round unanswered
- #684 `4e49eb3b` (stacked on #680) Erasure also clears the lost reason (D-135, PRV-5): 2 unanswered thread(s): docs/MEMORY.md:247, sql/zella_erase_customer_lost_reason.sql:41; 1 nitpick(s) of the latest round unanswered
- #685 `26931978` Staff and owner notices: the brand in full, Zella Voice: 1 nitpick(s) of the latest round unanswered
- #686 `b3a75466` (stacked on #684) Erasing a customer erases everything about them (D-139, PRV-5): 3 unanswered thread(s): docs/PRODUCT.md:917, sql/zella_erase_customer_everything.sql:111, sql/zella_erase_customer_everything.sql:130; 3 nitpick(s) of the latest round unanswered
- #690 `55b8ea2b` (stacked on #686) Erasure clears call metadata with no second charge or missed-call flag: 1 unanswered thread(s): sql/zella_erase_customer_call_metadata.sql:59
- #692 `1a866c4d` (stacked on #690) Erasure reaches the copies in business exports (D-139 follow-up 2): 1 unanswered thread(s): sql/zella_erase_customer_export_copies.sql:58; 1 nitpick(s) of the latest round unanswered
- #693 `8b09307f` Docs: one owner decisions log, D-1 to D-169: 5 unanswered thread(s): docs/DECISIONS.md:736, docs/PRODUCT.md:None, docs/DECISIONS.md:680, docs/DECISIONS.md:744, docs/DECISIONS.md:958; 1 nitpick(s) of the latest round unanswered
- #695 `e20cfbcc` (stacked on #284) Release rehearsal: sample data proves an undo never loses data (D-134): merge state dirty; 1 unanswered thread(s): docs/MEMORY.md:1384; 3 nitpick(s) of the latest round unanswered
- #696 `e487f00e` (stacked on #692) Erasure redacts copies in tables with no customer key (D-139 follow-up: 3 unanswered thread(s): sql/zella_erase_customer_unkeyed_copies.sql:62, sql/zella_erase_customer_unkeyed_copies.sql:108, sql/zella_erase_customer_unkeyed_copies.sql:115; 1 nitpick(s) of the latest round unanswered
- #697 `fe1687a4` [owned by rebuild agent; recorded only] Change a member's role from the admin business page (#169 rebuild R7, : 1 unanswered thread(s): sql/zella_admin_member_role.sql:58; 1 nitpick(s) of the latest round unanswered
- #698 `b7f50716` (stacked on #696) Erasure ends other customers links to the erased customer (D-139 follo: 2 unanswered thread(s): tests/erase_customer_other_refs/run.sh:10, sql/zella_erase_customer_other_refs.sql:58; 2 nitpick(s) of the latest round unanswered
- #699 `65416d2f` Retire the 5-day pause and D5; true words about the payment stop (G-07: 3 unanswered thread(s): web/supabase/functions/_shared/businessEmails.js:114, docs/BILLING_EMAILS.md:178, sql/zella_billing_stop_words.sql:113
- #700 `41398ecf` (stacked on #698) Delete the stored files of ended business exports (PRV-4, D-139): 3 unanswered thread(s): web/supabase/functions/business-export/index.ts:41, sql/zella_export_file_purge.sql:64, sql/zella_export_file_purge.sql:99; 3 nitpick(s) of the latest round unanswered
- #701 `443f9cac` [owned by rebuild agent; recorded only] Retire the read only stage; the Billing tab says whether the failed pa: 2 nitpick(s) of the latest round unanswered
- #702 `c627636b` (stacked on #691) [owned by payments agent; recorded only] Auto pay off words follow D-137 and D-138 (G-05): 2 unanswered thread(s): web/src/billing/payState.js:None, web/src/billing/payState.js:None; 1 nitpick(s) of the latest round unanswered
- #704 `aa827d1d` [owned by rebuild agent; recorded only] Invitation emails switch: saved, not emailed while off (#169 rebuild R: merge state dirty; 2 unanswered thread(s): web/src/copy/inviteOutcome.js:26, web/supabase/functions/staff-invite/logic.ts:84; 6 nitpick(s) of the latest round unanswered
- #706 `51480bc3` Docs: "Zella Voice" in full everywhere; glossary adds Paused for payme: 4 nitpick(s) of the latest round unanswered
- #708 `21cb1aa3` (stacked on #703) [owned by payments agent; recorded only] A plan change or extra line while the early bill credit waits (G-23, D: 1 unanswered thread(s): sql/zella_prepaid_changes.sql:473; 2 nitpick(s) of the latest round unanswered

## STACKED (own findings all answered, waiting on its base)

- #266 `44dd65e3` Released numbers go to another business only through a number move (D-: own review clean, waits on base #263
- #271 `2b09f696` Google profile sign-in, part 4: Reviews page and phone screens (D-87, : own review clean, waits on base #270
- #679 `ad6520ea` Failed payment stop R12c: calls forwarded to the business's own number: own review clean, waits on base #676
- Merge order note: #689 and #699 both edit docs/BILLING_EMAILS.md (SMS lines, D4/D5 rows). Whichever merges second needs a main merge (keep both wordings). #705 is stacked on #704's branch: merge #704 first.
- Merge order note: #699's BILLING_EMAILS points to G-42 in PAYMENTS_ARCHITECTURE, which exists only after #689 merges: merge #689 before #699.
