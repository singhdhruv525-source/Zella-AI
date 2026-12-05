## Purpose

Read only tenant isolation audit, as the owner directed on 5 Dec 2026: every request, automation, workflow, scheduled job, webhook and background task must take its business from trusted records, check that every linked record belongs to that business, and refuse and record a mismatch.

## What is in it

- `docs/TENANT_ISOLATION_AUDIT.md`: the target model (diagram), an inventory (217 tables, 1,204 functions, 21 edge functions, 30 n8n workflows), a diagram of each of 22 scenarios as built today with each check marked present or missing and its file and line, the findings table, fix groups, and an appendix of the 135 links between tenant rows that have no database guard.
- `tests/tenant_isolation/proof_test.sql` and `run.sh`: two businesses with mixed records. **Known failures**: 14 checks print `KNOWN FAIL` today; that is the evidence. Not wired into green CI. Isolated Postgres only.
- `docs/ARCHITECTURE.md` §6.13 links the audit and states the current status (ARC-11).

## Findings

| Severity | Count | IDs |
|---|---|---|
| Sev1 | 1 | F-03 (a member of Business A read Business B's record title) |
| Sev2 | 7 | F-01, F-02, F-04, F-05, F-06, F-07, F-08 |
| Sev3 | 8 | F-09 to F-16 |

F-01 is being fixed on `claude/callback-call-tenant-fk`. F-03 is being fixed in its own pull request (owner, D-169).

Rules: TEN-3, TEN-4, TEN-5, TEN-11, TEN-12, TEN-13, TEN-15, SEC-5, AUT-2, ARC-11, NN-1, NN-11.

## Tests

`ZTI_DB=zti_proof tests/tenant_isolation/run.sh` on the isolated Postgres: 0 passed, 14 known failures (exit 1, by design until the fixes land).

## Production

No production change. Nothing was read from production; production's structure was rebuilt from `sql/baseline` and `sql/MANIFEST`.

## Rollback

Docs and an unwired test only: revert the commit.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
