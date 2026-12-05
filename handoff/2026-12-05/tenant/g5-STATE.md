# G5 (F-05 dispatch destination) state
- PR #715, branch claude/tenant-g5-destination, head bf282148 (queued blocked on customer delete; merge of main 45940500; recipient kept on update; queued gate + bounded locks; merge of main 158e99ce; queued transition checked; retry binding, counts first; FK-only customer clear; merge of main #713 #714; a5da8338 + CodeAnt fixes c27eebd1 and 290eb980 single address; t.st finding answered as not valid; nitpicks answered in issue comment 7439749943). Worktree scratchpad/tenant/g5 (kept for review fixes; remove when merged).
- Specialist: af24eecbb856c99cf (successor of a72487affb89348cc). Plan approved; PR sent for pass/fail. Waiting on the specialist's verdict and CodeAnt's review.
- Files: sql/zella_dispatch_destination.sql (md5 0b8f40ab / 7cbefabb / 4f212ddb), rollback, tests/dispatch_destination/{run.sh,cases.sql,chain_cases.sql},
  tests/tenant_isolation/{suite.sh,suite/fixture.sql} (copied from claude/tenant-record-suggestion), suite/dispatch_destination_test.sql,
  tests/security/dispatch_destination_test.sql (+ run.sh MIGRATIONS line; conflicts with G1's same-line edit on merge: keep both names).
- Security suite under own names: scratchpad/tenant/zt5_secrun.sh (prefix zt5_sec_, drops at end). Suite: ZTI_SUITE_DB=zt5_suite.
- Results: run.sh 19/19, cases 37, suite ALL PASSED, security 23 files 60 PASS 0 FAIL, proof F-05 PASS after.
- Open items: the audit doc's F-05 status lives on claude/tenant-isolation-audit (specialist's branch, not edited here).
- Private security runner zt5_secrun.sh must be regenerated from tests/security/run.sh after every merge (its MIGRATIONS line is copied).
