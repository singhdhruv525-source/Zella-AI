# Zella Voice open PRs: status (closer agent, updated 5 Dec 2026, about 08:30 UTC)

States: READY TO MERGE · NEEDS REVIEW (waiting for a CodeRabbit slot) · BLOCKED (named) · CLOSE (replacement named).
There is no CI except CodeRabbit, which skips because auto reviews are off. Drafts #252 to #292 belong to the second closer agent.

## Merged today
#239 (c46518f1), #235 (b18385d6), #248 (ea1077c5), #249 (56814a55).

## Non-draft PRs (this agent)
| PR | Title (short) | State | What's left | Next action | Whose |
|---|---|---|---|---|---|
| #230 | Onboarding packs 90 days | READY TO MERGE | nothing (3bf982fd): suite 37+3, security 59, lint 0 | merge | owner |
| #231 | Erased notes cleanup | READY TO MERGE | nothing (37b58149): suite 35, security 59, lint 0 | merge | owner |
| #246 | Staff SMS dry run | READY TO MERGE | nothing (da8c5a30): suite 8/8, security 59, lint 0 | merge | owner |
| #240 | Live switch approvals | READY TO MERGE | nothing (6a769123): live_switches 86, platform_approvers 123 | merge before #247 | owner |
| #247 | Two equal owners | MERGED | | | |
| #232 | Legal hold vs Vapi deletions | NEEDS FINAL REVIEW at e258aaee | main merged (4a082a7b); release race test deterministic (a88eb2f4, passes with the lock, fails without it); D-111 recorded (e085ce81): owner accepts the go-to-request window; suite 19/19, Deno 7, edge 22/22, lint 0; all threads replied | CodeRabbit review of e085ce81, then resolve threads | owner |
| #227 | Plan step UI | NEEDS REVIEW | main merged incl. #247 (efae0b5e): plan_step_guard 137, browser 377, unit 135 files, lint 0, build ok, edge 22/22, Deno 342 | CodeRabbit review | owner |
| #237 | Messaging safety order | READY TO MERGE once the sms_live thread is resolved | owner-approved narrow exception added to .coderabbit.yaml (47130c54); replied 4809898482 | owner resolves the thread, then merges | owner |
| #169 | Business manage UI | BLOCKED (owner decision) | base retargeted to main (its base branch was merged); merging main gives 18 conflicts: 2 components it edits were deleted on main, number_assign exists twice (main settings.ts vs #169 manage.ts DB function; #263 edits it too), number-order rights changed on main (owner or partner, in the DB) and D-80; 1 open thread (expiry freshness) and 4 retained items | owner decides: rebuild on current main in smaller PRs, or a reconciliation with these choices made | owner |
| #242 | coderabbit: approver rollback always refuses | BLOCKED (owner decision) | not ported; makes the rollback refuse forever (conflicts with NN-10/DB-4); stacks on #240/#247 | owner decides: block the rollback, or keep an undo | owner |
| #245 | coderabbit: MFA guard rollback refuses while admins exist | BLOCKED (owner decision) | not ported; same NN-10 question; it also edits the forward file (not applied) | owner decides | owner |
| #251 | coderabbit: verify calendar events before writes | needs porting (new work) | not ported; n8n Calendar Sync change; #236 guard and its pre-apply check are on main | port after the queue is closed, if the owner wants the extra provider check | closer, after owner says go |

## Old coderabbit PRs: CLOSE (replacement checked against each one's files and description)
#203→#252, #207→#253, #209→#256, #211→#257, #212→#265 (+#267, #268, #270, #271), #218→#260, #219→#261, #224→#258 (+#269), #225 and #250→#264, #229→#255, #241→#262, #243→#263 (+#266).

## Next for CodeRabbit review (priority order)
1. #232  2. #227  3. #278 (draft, base now main; owner marks it ready)  4. #169, once rebuilt.

## Notes for the owner
- Disk filled at 06:55 UTC and the isolated Postgres went into recovery until 06:59. The security suite never drops its databases.
- 158 commits on main and many on open branches carry a model name in the Co-Authored-By trailer (REL-11), from earlier sessions. History can't be rewritten without a force-push.
- Other sessions pushed to #227 (39da14d0) and #247 (432b0dd9) while I worked; I merged their commits in, nothing lost.

## Closer update (5 Dec 2026, after CodeAnt round on #232)
- #232 claude/legal-hold-deletions: NEEDS FINAL REVIEW at e885f90b. CodeAnt's 5 inline findings and 2 nitpicks on f5848ff4 are fixed and answered: claim-checked dispatch(uuid,bigint) md5 acf22a8df2b09da073c233716a3fc774; the apply-time may-have-been-sent alert (D-111); old tenth failures become dead letters; worker first, then the file 10+ minutes later; trap before createdb. run.sh 27 PASS; deno provider-deletions 9 passed. Waiting for CodeAnt's automatic review of e885f90b.
- #358 (D-119, replaces #245) at 7d986693 and #491 (replaces #242) at 44e7efc4: drafts, no CodeAnt review yet (drafts may not be reviewed until ready).
- #605 claude/calendar-event-check (D-120, replaces #251): draft at a62af3f5. n8n/test.mjs 484 passed (5 new, red first).
- #232 merged main 9156f3f7 (DEPLOY_ORDER conflict, both sections kept) -> 3a628b4d; run.sh 27 PASS, deno 9 passed, lint ok. CodeAnt on e885f90b: 3 auto-resolved, no new findings; deploy-order threads answered, open.
- #232 CodeAnt nitpicks on 3a628b4d fixed -> 41478da9 (run.sh 28 PASS, deno 10). Open threads: CodeRabbit index.ts dispatch-outage thread (answered through f5848ff4), and the two CodeAnt deploy-order threads (answered). Needs the owner's CodeAnt review request.
