## What

Calls at the same time now come from the business's plan (owner decision PL3, 5 Dec 2026, D-105; `BIL-8`). Fixes
`docs/admin/PLAN_LIMITS_AUDIT.md` (PR #280) section 4 row 1: every business got the platform's 10.

`sql/zella_calls_at_same_time.sql`:
- `zella_concurrent_call_limit(business)` (server only) returns the limit in force now (`zella_billing_plan_at`):
  - **Core, Nova, Apex:** the price list's `concurrent_calls`. That is 2, 5 and 10 in v11, read from
    `pricing_plan_limits`, not typed again (`ARC-7`). It uses the plan's own price list version when the plan records
    one, else the current version. A per business value doesn't change a standard plan.
  - **Custom:** the value a Zella Voice owner set, else the price list's Custom value (20).
  - **Any other tier, no plan, or no price list:** today's rule, unchanged. That means the business's own column,
    else the platform setting `voice_max_concurrent_calls`, else 10. Production's plans are all `base` or `pro` today,
    so on its own this file changes nothing for callers until `zella_pricing_v11.sql` is applied.
- `zella_assistant_for_call` reads that function instead of its own expression. This is an exact text replacement,
  md5 guarded (`DB-3`) and archived. The lock, the count and the closed message are unchanged.
- `zella_admin_set_concurrent_calls(business, limit, reason)`: either Zella Voice owner (D-80; before
  `zella_platform_approvers.sql`, platform role `zella_owner`), with two step sign in. It works on Custom plans only
  (`NOT_CUSTOM`), takes 1 to 100 or null, and needs a reason (`REASON_REQUIRED`). It writes one audit row
  (`billing.concurrent_calls_set`, before, after and the reason). Members, the business's own owner and other admins
  get `NOT_ALLOWED`.

## Choices I made (please check)

- **For businesses without Core, Nova, Apex or Custom, I kept today's rule as it is.** That means the business's
  column, else 10. I didn't invent a number.
- **Custom with no value set gets the price list's 20.** **Confirmed by the owner (5 Dec 2026):** 20 calls at the same
  time until a Zella Voice owner sets one. This is recorded in D-105.
- **Extra call lines (the add-on) are not counted.** They aren't sold until enforced (4 Dec decision).
- **No admin screen.** Setting a Custom business's value is a database function only for now. A screen is a product
  decision.
- `web/src/admin/priceList.js` still marks "Calls at the same time" as not enforced. That stays true until the file is
  applied (DEPLOY_ORDER step 4 says to drop it afterwards).

## Tests (isolated Postgres only)

- `tests/calls_at_same_time/run.sh`: 10 PASS, exit 0. The run applies `zella_admin_plans_page.sql` and
  `zella_pricing_v11.sql` first. Without the migration it fails (watched failing first). It checks:
  - Core 2, Nova 5, Apex 10, Custom 20 or the owner's value; base and no plan keep today's rule.
  - A Core business answers 2 calls at once and refuses the third (`over_call_limit`).
  - Owner only, MFA, reason, range, Custom only, audit row.
  - On production's state without the price list, a business keeps the platform setting.
  - Second apply changes nothing; rollback twice restores the function, grants and structure exactly.
  - Drift is refused (`VERSION_MISMATCH`, `ROLLBACK_DRIFT`); `ISOLATION_REQUIRED`; the lock.
- Web: `npm ci && npm run lint && npm run build` pass. The only web file change is the catalog audit label.
- Security suite (renamed database copies): 59 PASS, ALL PASSED.
- Not run: the partner path through `zella_platform_approver_kind`, because that file isn't on main. I also didn't
  run a lock race.

## Production impact and rollback

Built, not applied (`NN-4`). Rollback: `sql/rollback/zella_calls_at_same_time_rollback.sql`. An owner's Custom value
stays in the column, where the earlier rule also reads it. While this file is applied, `zella_call_limits_rollback.sql`
refuses until this one is rolled back.

Docs: SCHEMA_STATUS, DEPLOY_ORDER (read only count), MEMORY, ARCHITECTURE §17.0, D-105 and §23.1f.

Rules: `BIL-8`, `ARC-6`, `ARC-7`, `DB-3`, `DB-4`, `DB-13`, `TEN-6`, `SEC-5`, `SEC-17`, `QA-3`.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
