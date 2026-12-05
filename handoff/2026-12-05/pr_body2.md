## Purpose

Owner decisions (4 Dec 2026):
1. Both billing migrations on main must apply: `sql/zella_stripe_owner_pay.sql` (card payment at sign-up), then `sql/zella_pack_90_days.sql` (packs last 90 days).
2. Option 2 for the email clash: `sql/zella_billing_email_fixes.sql` comes first and owner-pay builds on it. `sql/zella_money_dates.sql` moves last and stays blocked until a separate decision.

Before this PR, these files each version-guarded the same functions on production's md5, so whichever went second refused (`VERSION_MISMATCH`). None of them is in `sql/MANIFEST`, so none is applied in production and changing them is allowed (`DB-7`).

## Apply order

0. email_fixes' prerequisites, in order:
   1. `zella_admin_plans_page`
   2. `zella_pricing_v11`
   3. `zella_admin_access_safety`
   4. `zella_live_switches`
   5. `zella_platform_approvers`
   6. the locations files
   7. `zella_location_number_billing`
   8. `zella_email_intents_one_queue`
1. `zella_billing_email_fixes.sql`
2. `zella_stripe_embedded_checkout.sql`
3. `zella_stripe_owner_pay.sql`. It changes:
   - email_fixes' `zella_billing_email_invoice_trg` (`99a227f5…` to `9ed45258…`)
   - location_number_billing's `zella_stripe_on_customer_subscription_updated` (`2fb9b506…` to `9042c946…`)
   - production's versions are refused: "apply sql/zella_billing_email_fixes.sql first" / "apply sql/zella_location_number_billing.sql first"
4. `zella_rollover_minutes_cap.sql`
5. `zella_pack_90_days.sql`. It changes owner-pay's `zella_stripe_on_payment_intent_succeeded` (`aa9d3e91…` to `ae205132…`). Before step 3 it refuses: "apply sql/zella_stripe_owner_pay.sql first".
6. #230's `zella_onboarding_pack_90_days.sql`

Then `billing-api`, then the web app. Each step needs its own approval, with a backup before and proof after (`NN-4`). Every later file keeps all of the earlier file's changes and adds its own.

## What changed

- `sql/zella_stripe_owner_pay.sql` (sections 6 and 8 on their new predecessors, plus explicit order checks) and its rollback (restores those predecessors exactly, md5 checked).
- `sql/zella_pack_90_days.sql` and its rollback: build on owner-pay's `zella_stripe_on_payment_intent_succeeded` (earlier commits in this PR).
- **One lock for the chain.** Every apply and rollback of steps 1 to 5 first takes `pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0))`. An overlapping apply and rollback then run one after the other, so the version check can't be defeated (review).
- Tests:
  - `tests/billing_migration_order/run.sh` covers the full chain.
  - New `names_test.sh`: the runner uses only databases it creates, and refuses an existing database or the template before any drop or disconnect (review).
  - `tests/stripe_owner_pay/stub_run.sh` builds owner-pay's real predecessors.
  - `tests/pack_90_days/run.sh` and `tests/billing_tab_reads/run.sh` apply the chain in order.
- Docs: `docs/admin/DEPLOY_ORDER.md`, `docs/SCHEMA_STATUS.md`, `docs/PAYMENTS_ARCHITECTURE.md`, `docs/BILLING_EMAILS.md`, `docs/admin/ADDONS_BACKEND.md`. Not `docs/BACKEND_SCHEMA.md`.
- `sql/zella_money_dates.sql` is unchanged (documented as last and blocked).

## Tests (isolated server only, `QA-1`; per-run database names, all dropped)

| Suite | Result |
|---|---|
| `tests/billing_migration_order/run.sh` | **42 passed, 0 failed**. Against the previous SQL: 15 passed, 37 failed |
| `tests/billing_migration_order/names_test.sh` | **3 passed, 0 failed** |
| `tests/stripe_owner_pay/stub_run.sh` | **172 PASS, 0 FAIL** (168 before, plus 4 order checks). Against the previous SQL: 8 passed, 3 failed |
| `tests/billing_tab_reads/run.sh` | **70 passed, 0 failed**: section 11 runs to its final `loc_done`, nothing skipped (was 62 passed, 1 failed) |
| `tests/pack_90_days/run.sh` | **24 passed, 0 failed** |
| `tests/billing_email_fixes/run.sh` | **31 passed, 0 failed** |
| `tests/rollover_minutes/run.sh` | **23 passed, 0 failed** |
| `tests/email_system/run.sh` | 88 passed, 0 failed |
| `tests/email_system/documents.sh` | 32 passed, 0 failed |
| `tests/billing_admin_reads/run.sh` | 35 passed, 0 failed |
| `tests/location_emails/run.sh` | 58 passed, 0 failed |
| `tests/waiting_emails/run.sh` | 164 passed, 0 failed |
| #230's `tests/onboarding_pack_90_days/run.sh` (at a9b14441) | unchanged: 0 passed, 1 failed (stops at its owner-pay prerequisite, which now needs email_fixes first). With email_fixes' chain added to its prerequisite list (local only, not committed): **35 passed, 0 failed** |

What the chain suite checks:
- In-order apply, each file twice with no change.
- Wrong order refused with nothing changed: owner-pay before email_fixes, owner-pay before location_number_billing's handler, pack_90_days before owner-pay.
- Re-runs and rollbacks of earlier files over later ones refused.
- Rollback newest first: each chain file back to the previous state exactly. The 18 prerequisite rollbacks then reach production exactly, apart from the five request tables those rollbacks keep by design (`DB-4`).
- Drift refused.
- The chain lock: pack_90_days' apply vs owner-pay's rollback, both orders. Both queued, and the second saw the first's commit and refused.
- The sign-up invoice email (A1) carries owner-pay's `invoiceId`, email_fixes' business-clock date ("Dec 4, 2026") and card fact, and the payment's plan and add-on lines.
- The sign-up grant is identical with and without the cap and pack_90_days.
- A pack bought with the saved card carries across 3 billing periods to purchase + 90 days and is never used after.

Not run: `tests/stripe_e2e/journey_test.ts` (Deno end to end through the fake Stripe; its file list stops at owner-pay and would need the email_fixes chain), CI, `tests/lib/live_check.sh`.

## Open (owner decisions needed, documented in DEPLOY_ORDER.md)

- **`zella_money_dates.sql`** must be rebuilt on the chain's versions of the four billing email functions and `zella_stripe_on_payment_intent_succeeded`. Its prerequisites wait on `zella_contact_window.sql` vs `zella_live_switches.sql`: both replace `zella_prepare_sms` and `zella_claim_callbacks`.
- **`zella_extra_line_money_rules.sql`** changes `zella_stripe_on_customer_subscription_updated` from location_number_billing's version, as owner-pay now does. Whichever comes second refuses. It is not needed by this chain.
- **#230** should add email_fixes' chain to its test prerequisites and take the shared `zella_billing_chain` lock instead of its own.

## Production impact

None until the owner applies each file, in the order above.

## Rollback

Newest first:
1. #230
2. `zella_pack_90_days`
3. `zella_rollover_minutes_cap`
4. `zella_stripe_owner_pay`
5. `zella_stripe_embedded_checkout`
6. `zella_billing_email_fixes`
7. the prerequisites, in reverse

Each rollback restores the previous version exactly and refuses on drift or out of order. No balance, pack, email or customer row is touched (`DB-4`, `NN-10`). Rehearsed on the isolated server.

## Rules

`DB-2`, `DB-3`, `DB-4`, `DB-7`, `DB-14`, `NN-4`, `NN-10`, `QA-1`, `QA-2`, `QA-3`, `QA-5`, `ARC-11`, `AGT-4`, `AGT-8`.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
