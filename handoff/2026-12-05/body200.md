Replaces #200.

## Purpose

An approver whose rights are being removed cannot approve a live switch while that removal is in flight. Before this change, `zella_live_switch_decide` in `sql/zella_live_switches.sql` checked approver rights once, before taking the switch's lock. A revocation committing in between was not seen, so a revoked approver could still turn a switch on (NN-3, P5).

This copies #200 (opened by CodeRabbit) to our own branch so CodeRabbit reviews it; CodeRabbit does not review pull requests it opened. The commit is cherry picked with `-x` and keeps its original author (coderabbitai[bot]).

## What changed

- `sql/zella_live_switches.sql` (from #200): after the switch's lock and the request row lock, `zella_live_switch_decide` takes a share lock on the actor's `platform_admins` row and checks approver rights again (APPROVER_REQUIRED). A revocation in flight is waited for and then refuses the decision; the switch stays off and the request stays waiting.
- **Function bodies changed:** only `zella_live_switch_decide` in `sql/zella_live_switches.sql`, md5(pg_get_functiondef) `13c12894076f958c1a63606de8d814e8` to `ddecaf9a9e6f0a05c073bcd080c8f01e`. `sql/zella_platform_approvers.sql` replaces that function with a body that already had the same check. That body is unchanged (`f008463c518d16fb1f5d00391c569598`); only its version guard now accepts `ddecaf9a...` as the source.
- Version guards (DB-3) in both migrations and both rollbacks carry the new md5 (from #200).
- `tests/live_switches/run.sh` (from #200): one session revokes an approver and holds; the decision must wait for it, then fail with APPROVER_REQUIRED, leaving the switch off and the request waiting.
- **New here:** the `docs/SCHEMA_STATUS.md` row for `zella_live_switches.sql` records the change.

No deploy order change: `docs/admin/DEPLOY_ORDER.md` already puts `zella_live_switches.sql` before `zella_platform_approvers.sql` (Admin safety steps 2 and 2a). `docs/BACKEND_SCHEMA.md` is not regenerated, because these migrations are not applied (owner decision, 4 Dec 2026).

## Tests and results

Run on the isolated test server only (socket `/var/lib/postgresql/zella-sec`, port 55433), never production, each with a database named for the run:

- Red first: with #200's test and the old `zella_live_switches.sql` and rollback, `tests/live_switches/run.sh` fails, starting with "revocation and approval: yes/no" (the decision did not wait).
- `tests/live_switches/run.sh`: 82 passed, 0 failed.
- `tests/platform_approvers/run.sh` (applies this file, then platform approvers on top): 122 passed, 0 failed.
- `tests/admin_access_safety/run.sh`: 75 passed, 0 failed.
- `tests/security/run.sh` (21 test files): ALL PASSED, 58 PASS, 0 FAIL.
- md5s checked on a production build: after `zella_live_switches.sql`, `zella_live_switch_decide` is `ddecaf9a...`; after `zella_platform_approvers.sql`, it is `f008463c...`.
- `git diff --check`: clean.

## Production impact

None. Both migrations are built, not applied, so changing them now is allowed (DB-7 applies only to applied migrations). Applying them needs the owner's separate approval per step (NN-4, DEC-1).

## Rollback

`sql/rollback/zella_live_switches_rollback.sql` and `sql/rollback/zella_platform_approvers_rollback.sql`, newest first, through `sql/rollback/run.sh`. The suites show each restores exactly, runs twice, and refuses drift.

## Rules

NN-3, TEN-6, SEC-9, SEC-18, DB-3, DB-4, DB-9, DB-14, QA-1, QA-3, ARC-11.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
