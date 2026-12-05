# PR closer B status (updated as work goes)

Isolated Postgres was down after a container restart (about 08:43 UTC); started it with pg_ctl (same data dir, port 55433).
Test DB prefix zcb_, template zcb_tpl (dropped at the end). Shared web deps: scratchpad/cb/webdeps (lock identical to main).
Known, not from these PRs: `deno test` in web/supabase/functions/billing-api fails type checking (9 TS errors) on main too.

| PR | Branch | State | Head | Tests |
|---|---|---|---|---|
| #283 | claude/export-no-model-name | NEEDS FINAL REVIEW | 8a8e79b0 | export_no_model 24 PASS |
| #291 | claude/receptionist-plain-apology | NEEDS FINAL REVIEW | 9dd84e80 | receptionist_problem_privacy 38 PASS; lint, build; 137/137 unit files |
| #277 | claude/texting-registration-email-guard | NEEDS FINAL REVIEW | ff183b70 | texting_registration_email 15/15; waiting_emails 164/164 |
| #272 | claude/email-link-paths | NEEDS FINAL REVIEW | e8037613 | lint, build; 137/137 unit files; edge check 22/22; deno 791 passed (billing-api not run: type errors on main) |
| #274 | claude/support-access-end (on #272) | NEEDS FINAL REVIEW | 3c8b3a25 | support_access_end 22/22; lint, build; 138/138 unit files |
| #275 | claude/number-move-stop (on #272) | NEEDS FINAL REVIEW | c1458cda | business_number_moves 34/34; lint, build; 138/138; edge 22/22, deno 792 passed |
| #276 | claude/texting-send-again (on #272) | NEEDS FINAL REVIEW | 6cfc2301 | texting_send_again 23/23; lint, build; 138/138 |
| #267 | claude/google-profile-sign-in-db | NEEDS FINAL REVIEW | d90d3193 | google_profile 157/157; lint |
| #268 | claude/google-profile-sign-in-edge (on #267) | NEEDS FINAL REVIEW | 84151a29 | fix: disconnect asks two-step as the person (D-90.1), 2 new tests failed first; google-profile deno 42/42; edge 23/23; deno 833 passed |
| #270 | claude/google-profile-sign-in-worker (on #268) | NEEDS FINAL REVIEW | 008a92fb | n8n rebuild no diff, n8n tests 482/482; review_post_result_brand 14/14 |
| #271 | claude/google-profile-sign-in-page (on #270) | NEEDS FINAL REVIEW | 8dcb00f3 | lint, build, 137/137 unit files |
| #269 | claude/export-owner-delivery (on #258's branch) | NEEDS FINAL REVIEW | 3b4e1aa1 | export_owner_delivery 8/8, export_staff_access 3/3; lint, build, 139/139; edge 23/23; deno 800 passed |

#274, #275, #276 conflict with each other in BusinessSettings.jsx and settings.css: after one merges, the next needs #272's branch (or main) merged again.

Merged main ca00ac9b (PRs #293 and #294: test and DEPLOY_ORDER verify-query changes only) into all PRs on main and through the stacks. No CodeAnt review on any PR yet (all drafts).

Round 1 of CodeAnt (5 Dec, about 10:20 UTC), all findings handled and replied:
- #272: invoice/receipt buttons to Invoices and payments (fixed d58a4cb6).
- #274: list every open grant (fixed, list function replaced with md5 guard), expiry state live (fixed); read race answered (boundary; possible follow-up in zella_support_access_read). Nitpicks replied.
- #275: every open move listed + on_hold (fixed), banner, list numbers (fixed); operator consent date answered; 44px dialog -> crm-redesign-notes.
- #277: source rollback refuses under the email trigger + schema lock (fixed in main's rollback file).
- #283: EXPORT_RUNNING guard, rollback keeps archive with exporter missing (fixed); header scope (fixed); voice_model answered.
- #291: apology also from delivery status (fixed); rollback column grants answered (Postgres revokes column privileges with the table's).
Then merged main 9156f3f7 everywhere and #258's db9a900b into #269.

Round 2 (11:00 to 11:15 UTC): CodeAnt reviews of #276, #267, #268, #270, #271, #269 handled (fixed or answered, every
thread replied); D-133 recorded in #274. Follow-ups reported to the owner: #267 late invalid_grant after reconnect,
#267 posting replies stranded on relink, #269 NO_ADDRESS jobs, #269 admin reason label, #269 test snapshot of policies
and link-table grant probe, #271 live wait days.
