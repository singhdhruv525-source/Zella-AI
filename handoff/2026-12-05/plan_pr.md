## What

The Create Business **Plan and pricing** step, rebuilt to the owner's 4 Dec 2026 plan decisions, with the backend fix that unlocks it. Includes `claude/plan-step` (backend) merged in.

**Backend** (`sql/zella_plan_step_guard.sql`, built, not applied; DEPLOY_ORDER step 9a)
- Fixes the clash between `zella_stripe_plan_guard` and `zella_plan_catalog_lock` that left the step permanently read-only; the old guard is marked superseded.
- `zella_admin_plan_get` returns the plans priced by the server (`options`), `read_only_reason`, `can_set_trial`, `business_actuals` and the Custom request.
- Core, Nova and Apex prices come only from the price list (typed or stale prices refused with `PRICE_LOCKED`).
- Custom needs a reason ("Why Custom") and the business's real size; below the minimum it needs a second written reason; it takes effect only after approval.
- Only approvers turn a trial on (`TRIAL_OWNER_ONLY`); every plan-fee discount needs approval (Custom included); cost and margin go to approvers only; Spanish is never priced.
- Exact, version-guarded rollback; full chain rehearsal back to production's fingerprint.

**Frontend** (`web/src/PlanStep.jsx`, `web/src/plan/*`)
- Pick Monthly or Yearly, then Core, Nova or Apex; Custom shows no price and opens its pricing form for approval.
- Summary with professional billing wording ("$499/month", "Due at signup", "Renews at …", "Plus applicable sales tax"), trial lines with no invented date, approver-only profit check.
- Every state: loading, error, no price list, read-only (no permission, Stripe managed), waiting, approved, declined, replace and withdraw confirms, price list changed, MFA step-up, lost answer.
- Shared design-system pieces only (buttons, table, toggle, banner, badges, segmented control), tokens only; phone layout with a snapping card track and a pinned bar above the wizard footer.
- Owner decision: hyphens allowed only for add-on(s), one-time, 6-digit, 5-day and sign-in (`check-dashes.mjs` allowlist, `docs/DESIGN_SYSTEM.md`).

## Tests

- `tests/plan_step_guard/run.sh`: 94 passed, 0 failed (isolated database); related plan, pricing and discount suites all pass.
- Web: lint exit 0, build exit 0, unit tests 1126 + 90 passed, 0 failed; `tests/browser/plan-step.cjs` 180 passed, 0 failed (1280 and 390, Classic look, inside the real wizard).
- Not run: the full wizard against a real local backend (the migration isn't in the baseline).

## Production impact

None by merging. The migration is built, not applied; applying it and deploying the web app each need the owner's approval (order: migration step 9a, then the web app; roll back in reverse).

## Rollback

`sql/rollback/zella_plan_step_guard_rollback.sql` (exact, refuses on drift); revert the merge for the web app.

## Follow-ups (not in this PR)

Show a waiting discount after a reload; show the Custom reasons on the approvals screen; more rows in Compare plans; `zella_can_approve` to follow the partner rule once it is applied.

Rules: NN-6, ARC-2, BIL-1, BIL-8, UX-1 to UX-24, BRD-1 to BRD-5, DB-1 to DB-4, TEN-7.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
