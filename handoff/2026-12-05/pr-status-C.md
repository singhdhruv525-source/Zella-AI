# Closer C: PR status (5 Dec 2026, updated after resume)

Reviewer is now CodeAnt AI (point 25).

Isolated test Postgres restarted by closer C at 08:48 UTC after the machine rebooted.
CodeRabbit: no reviews yet on any of these; it reported a spending cap and a rate limit (08:25, 08:53 on #293).
Rule for all migration PRs: whichever of #284 and the PR merges second adds the file to docs/admin/deploy-order.txt
(noted in each PR's description).

| PR | Status | Head | Tests |
|---|---|---|---|
| 293 | MERGED | dbb33381 | |
| 294 | MERGED | b741b146 | |
| 278 | NEEDS FINAL REVIEW (merged main; shared test tightened) | 33ccc0e7 | one_callback 16/0; tool_policy_shared green on #235 alone |
| 292 | NEEDS FINAL REVIEW (merged #278) | 6e72c806 | emergency_callback_late_failure 12/0 + 16/0 |
| 284 | NEEDS FINAL REVIEW at 083f5a3f (merged main 9156f3f7; CodeAnt findings handled; CodeAnt's last full review is on 5824387f; 3 threads open: 2 answered, 1 fix not yet verified) | 083f5a3f | test.sh 27/0; rehearsal on main 105/123, 424 passed, 21 failed |
| 288 | NEEDS FINAL REVIEW at 9a1deacc (merged #284; CodeAnt findings fixed; its last full review is on f5adfe45; 4 fixed threads not yet verified) | 9a1deacc | rehearsal 118/123, 477 passed, 5 failed |
| 285 | NEEDS FINAL REVIEW (merged main; per-customer lock, DB-8) | ffd55e2b | 12 PASS |
| 286 | NEEDS FINAL REVIEW (merged main; audit per apply, DB-13) | ab86bfd5 | 12 PASS; web lint/build/unit; deno 342/0 |
| 287 | NEEDS FINAL REVIEW (merged main) | d3d34b37 | 10 PASS; lint; check.sh |
| 289 | NEEDS FINAL REVIEW (merged main) | 445a7073 | 11 PASS; lint, build, unit 8/0; check.sh |
| 279 | NEEDS FINAL REVIEW (merged main) | ca632151 | node test 20/20; self check 0 errors |
| 254 | NEEDS FINAL REVIEW (merged main, header conflict) | 7a167e14 | contact_window 322/0 |
| 259 | NEEDS FINAL REVIEW (merged main; #248 status fixed in 8 places) | b15b9d8a | docs |
| 265 | NEEDS FINAL REVIEW (merged main) | c653bac3 | docs |
| 273 | NEEDS FINAL REVIEW (merged main) | c1eb0423 | docs |
| 280 | NEEDS FINAL REVIEW (merged main; #230/#237 now merged) | 5e3fcf47 | docs |
| 281 | NEEDS FINAL REVIEW (merged main) | 4c5ad2a3 | docs |
| 282 | NEEDS FINAL REVIEW (merged main) | 19c6b0f9 | docs |
| 290 | NEEDS FINAL REVIEW (merged main) | 6d65f928 | docs |
| 295 | MERGED | 4cbf55d9 | |
| 695 | NEEDS FINAL REVIEW at e20cfbcc (new, D-134 sample data, stacked on #284) | e20cfbcc | test.sh 31/0; rehearsal: 210 data checks passed, sample removed, other results identical to #284 |

Worktrees under scratchpad/closerC removed at the end; no zcc_ databases left.
