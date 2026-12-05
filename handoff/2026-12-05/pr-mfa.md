## What this is

A security fix the owner approved: two-step sign-in is now required on every table with row security.

60 of 215 tables with row-level security lacked the `zella_mfa_required` policy:
- 34 tenant, 8 mixed and 18 platform tables;
- 9 of them are readable by signed-in people;
- before this fix, a session without the second step could read 3 of them: `business_capabilities`, `platform_emails` and `industry_message_policy`.

The policy was added once, by a loop over the tables that existed then (`zella_mfa_enforcement`). Later files added tables, grants and policies without it.

## How the policy works

It is RESTRICTIVE, for all actions, on `authenticated`, and checks `zella_mfa_satisfied()`:
- it refuses only first-step (aal1) sessions of people who set up an authenticator, and of active platform admins;
- members without two-step sign-in are unaffected;
- the service role and server paths are unaffected.

## The fix

`sql/zella_mfa_policy_gap.sql` (built, not applied) adds the policy to exactly those 60 tables:
- it runs as one transaction and is safe to run twice;
- it refuses with VERSION_MISMATCH if the helper or any existing MFA policy differs from the known pattern, or if a listed table is missing or has row security off;
- each added policy carries a marker comment;
- the rollback drops only marked policies.

The inventory is in `docs/admin/MFA_POLICY_GAP.md`, with ARCHITECTURE §6.13 and a SCHEMA_STATUS row.

## Tests

`tests/mfa_policy_gap/run.sh`: 34 of 34. The gap reproduced before the fix. The suite covers:
- aal1 refused and aal2 allowed, on tenant and platform tables;
- a member without MFA unaffected;
- cross-tenant reads still refused;
- the service role still able to read;
- the rollback restoring `pg_policies` exactly;
- a guard that fails if any table with row security lacks the policy.

`tests/security/run.sh`: 58 of 58. It builds only the 4 Nov baseline plus 23 migrations, which is why its own check never caught this gap.

## Owner decisions needed

- **Applying this to production:** the owner's approval for that specific change.
- **Backup tables:** production's three `backup_20261104_*` tables aren't covered: keep, protect or drop them?
- **Not changed:** 8 mixed tables have no explicit `scope` column, and 5 child tables hold business data without their own `business_id` (`TEN-10`). All are server only.

## Update: owner decision S1 (backup tables)

- Each `backup_20261104_*` table that exists gets row security on, its anon and authenticated grants revoked, and the marked MFA policy. They are kept, not deleted. Missing tables are skipped, and a NOTICE names which were protected.
- The previous state (row security, and each grant with its grant option) is saved in `zella_mfa_policy_gap_prior`, which is itself protected. The rollback restores it exactly, or refuses on drift.
- **Checks:**
  - `tests/mfa_policy_gap/run.sh`: 44 of 44 (34 without backup tables, 10 with fakes like production's).
  - `tests/security/run.sh`, rerun by the lead after this change: all passed, exit 0.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
