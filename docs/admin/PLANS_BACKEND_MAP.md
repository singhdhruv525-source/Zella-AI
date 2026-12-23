# Plans and offers: backend map

Admin redesign page 5, 1 Dec 2026. Branch `claude/plans-backend`. Read from the repository and from an isolated copy of
production's schema (`tests/lib/build_live.sh`, never production). Rule IDs are from `ZELLA_VOICE_RULES.md`; REQ-BIL IDs
from `docs/ARCHITECTURE.md` §17. Owner controls audit: Agent 3's `plans-owner-controls.md`.

Columns: **Rule in DB** says where the rule is decided (`ARC-2`: an edge-only rule is a defect). **Money** is "OK" when
it is integer minor units with a currency (`DB-11`, `BIL-7`). **Audited** means an `audit_logs` row; "same txn" means it
is written in the same database transaction as the change.

Short paths: `A` = `sql/zella_billing_allowances.sql`, `O` = `sql/zella_offers.sql`, `T` = `sql/baseline/01_tables.sql`,
`I` = `web/supabase/functions/owner-provision-business/index.ts`, `S` = the same folder's `settings.ts`,
`C` = its `config.ts`, `PF` = its `platform.ts`.

## 1. Tables

| Table | What it holds | Scope (`TEN-10`) | Money | Row security | file:line |
|---|---|---|---|---|---|
| `business_plans` | Each business's own plan, one row per version; a change is a new version, never an edit (trigger `zella_business_plans_immutable`) | tenant (`business_id`) | OK: `price_cents`, `setup_fee_cents`, `overage_cents_per_minute` bigint/int + `currency` (USD only) | on, no grants; read through functions | A:57-85 |
| `plans` | Shared "fallback" plans: limits used only by a business with no plan of its own (through its subscription) | platform | **No**: `price_monthly`, `price_yearly` `numeric(10,2)` dollars; not used for charging | baseline policies | T:1299-1312 |
| `subscriptions` | One per business (unique `business_id`); status, interval, periods, trial, Stripe id | tenant | none | baseline policies | T:1616-1637 |
| `billing_plan_changes` | Upgrade or downgrade through Stripe (built switched off) | tenant | OK: `preview_total_minor` | on, service role only | `zella_stripe_plan_change.sql:55` |
| `billing_pack_catalog`, `pack_purchases`, `allowance_buckets`, `billing_periods`, `usage_charges`, `auto_reload_settings` | Packs, balances, periods, usage ledger, auto-reload | platform (catalog), tenant (rest) | OK (cents) | on, no grants | A:87-180 |
| `offers` | Offers and promotions (type, status, % in basis points or amount in cents, dates, code, limits, eligibility) | platform | OK: `percent_off_bp`, `amount_off_cents` + `currency` (lowercase `usd`, everything else uses `USD`) | baseline policies | T:1220-1250, O:27 |
| `offer_redemptions` | A business's claim of an offer (pending, confirmed, failed, reversed, cancelled, lapsed) | tenant | OK: `discount_cents` | baseline policies | T:1195-1211, O:71 |
| `offer_events` | The offer's own event log (actor, from, to) | mixed (`business_id` null for admin changes) | n/a | baseline policies | T:1171, O:93 |
| `offer_rules` | Owner-set automation and approval thresholds | platform | thresholds in cents and basis points | baseline policies | T:1213, O:122 |
| `payments` | Payments recorded from the provider | tenant | **No**: `amount numeric(10,2)` | baseline policies | T:1283-1287 |
| `voice_pricing` | Voice cost per minute, by date | platform | **No**: `unit_cost numeric(12,6)` | baseline policies | T:1743 |

## 2. Database functions

| Function | Who | Rule in DB | Money | Audited | file:line |
|---|---|---|---|---|---|
| `zella_admin_plan_get(business)` | `billing.view` | yes | OK | read | A:987 |
| `zella_plan_evaluate(values)` | `billing.view` (checks, margin, warnings) | yes | OK | read | A:231 |
| `zella_admin_plan_save(business, values, acks, key)` | `billing.manage`, advisory lock per business, idempotent by key | yes | OK | yes, same txn (`billing.plan_saved`, before and after) | A:316 |
| `zella_admin_pack_grant` | `billing.manage`, reason | yes | OK | yes, same txn | A:891 |
| `zella_auto_reload_save` | business owner | yes, but the cap is checked against its own maximum, **not the plan's** (REQ-BIL-01) | OK | yes, same txn | A:919 |
| `zella_billing_overview(business)` | member or `billing.view` | yes | OK | read | A:943 |
| `zella_plan_limits(business)` | internal | the plan in force (version the period started with), else a shared plan via subscription, else `{}` | n/a | n/a | A:370 |
| `zella_entitlement_allows(business, key, add)` | internal (seat and number triggers) | yes; **before this branch: true without a subscription** | n/a | n/a | `zella_settings_system.sql:194` |
| `zella_admin_plan_change_start` | `billing.manage`, reason, payments live | yes | OK | yes, same txn | `zella_stripe_plan_change.sql:180` |
| `zella_offers_list()` | `billing.view` (live, `zella_admin_permissions.sql:44`) | yes; **unpaginated** | OK | read | O:874 |
| `zella_offer_save(id, data)` | `billing.manage` (live); **owner only after `zella_offers_owner_only.sql`** | yes | OK | yes, same txn (`zella_offer_log` writes `offer_events` and `audit_logs`) | O:387 |
| `zella_offer_transition(id, action, note)` | `billing.manage`; approve and reject owner only, above thresholds only; **after this branch: every action but pause, end now, archive is owner only** | yes | n/a | yes, same txn | O:455 |
| `zella_offer_apply_admin` | `billing.manage`; **owner only after this branch** | yes | OK | yes, same txn | O:700 |
| `zella_offer_redeem_core` | internal | per-offer limits, stacking; **after this branch also one a year** | OK | yes (claim events) | O:526 |
| `zella_offer_claim` | business owner | yes | OK | offer_events; admin-only audit rows | O:670 |
| `zella_offer_cancel_claim`, `zella_offer_set_redemption` | `billing.manage` | yes | n/a | yes, same txn | O:687, O:709 |
| `zella_offer_report` | `billing.view` | discount value (set at O:740-748) read from the **shared plan's dollar price**, null for every per-business plan | **No** | read | O:1043 |
| **New** `zella_admin_plans_page(p)` | `billing.view` + two step sign in | yes, paginated, exact totals | OK, as stored | read | `sql/zella_admin_plans_page.sql` |
| **New** `zella_admin_offers_page(p)` | `billing.view` + two step sign in | yes, paginated, exact totals | OK, as stored | read | same file |

## 3. Edge actions and page calls

| Caller | Action or call | What it does | Rule in DB | Money | Audited | file:line |
|---|---|---|---|---|---|---|
| `PlansPage.jsx` | `business_plans_list` (`billing.view`) | Server key; one page of businesses with their newest plan and subscription | read | OK | read | `PlansPage.jsx:156`, C:276-320 |
| `PlansPage.jsx` | `plans_list` (`plans.manage` page gate) | Server key; **reads every plan, every subscription and every business**, no page (`SCL-1`); strips price-like fields from subscriptions only | read | shared prices returned as dollars | read | `PlansPage.jsx:174`, I:2765-2792, I:3639 |
| `PlansPage.jsx` | `plan_save` (`plans.manage`) | Server key; **edge writes `plans` directly** (insert or update), then the audit row is written by the edge **after**, in a separate request (`plan.created` / `plan.updated`) | **edge only** (`ARC-2`) | not touched | yes, **not same txn** | `PlansPage.jsx:192`, I:2794-2834, I:1429-1435, I:3675-3696 |
| `PlansPage.jsx` drawer | `zella_admin_plan_get`, `zella_billing_overview` (rpc as the admin) | Read | yes | OK | read | `PlansPage.jsx:63` |
| `PlanStep.jsx` | `zella_admin_plan_get`, `zella_plan_evaluate`, `zella_admin_plan_save` (rpc as the admin) | Business plan save | yes | OK | yes, same txn | `PlanStep.jsx:52`, `:82`, `:131` |
| Settings | `plan_entitlements_save` (`plans.manage`) | Server key; **edge writes `plans.limits` and dollar prices** (rounded as floats), audit row after, separately | **edge only** | **No** | yes, **not same txn** | S:431-459, S:754 |
| Settings | `billing_overview` (`billing.view`) | **MRR summed in the edge from shared plan dollar prices**: per-business plans count as $0 | edge | **No** | read | S:376-401 |
| Settings | `voice_pricing_add` (`billing.manage`) | Server key insert, dollars, audit after | edge | **No** | yes, not same txn | S:463-475 |
| `OffersPage.jsx` | `zella_offers_list`, `zella_offer_detail`, `_audience`, `_monitor`, `_report`, `_rules_list` (rpc) | Reads | yes | OK | read | `OffersPage.jsx:166`, `:331`, `:637`, `:1012`, `:1095`, `:896` |
| `OffersPage.jsx` | `zella_offer_save`, `_transition`, `_apply_admin`, `_set_redemption`, `_rule_save`, `_retry` (rpc) | Writes | yes | OK | yes, same txn | `OffersPage.jsx:381`, `:649`, `:671`, `:691`, `:913`, `:930` |
| `billing-api` | `checkout_start`, `checkout_return`, `pack_buy`, `refund_options`, `refund_request` | Business owner only; the owner's own database function decides, then the server key sends the queued Stripe commands. Off (503) until `STRIPE_SECRET_KEY` is set and `payments_live` is on | yes | OK (`amount_minor`) | in each function | `billing-api/index.ts:3-8`, `:73-110` |
| `owner-provision-business` | `business_pack_grant` | rpc as the admin to `zella_admin_pack_grant` | yes | OK | same txn | `detail.ts:125-140` |
| **New** | `plans_page`, `offers_page` (`billing.view`) | rpc as the admin (caller's own client) to the two new reads; `{ available: false }` when the database lacks them | yes | OK | read | PF (`plansPage`, `offersPage`) |

## 4. Task 5: plan saves outside a transaction with their audit row

1. **`plan_save`** (I:2794-2834): inserts or updates `plans` with the server key, then `writeAudit` runs after the
   handler returns (I:3675-3696). The change and its audit row are two requests: if the audit write fails, the change
   stands with only an `auditWarning` (I:3695). Name uniqueness is a read-then-insert (I:2817-2821), not a constraint
   check (the `plans_name_key` unique index catches a race as a raw error).
2. **`plan_entitlements_save`** (S:431-459): the same pattern for limits and dollar prices; before and after are read
   and written in separate statements, with no lock (two admins can overwrite each other).
3. **`voice_pricing_add`** (S:463-475): the same pattern (append-only rows, so no overwrite).

Business plan saves (`zella_admin_plan_save`, A:316) and every offer write are database functions that write their
audit row in the same transaction. Nothing was moved in this pass.

## 5. Plan limits: what exists and where it is enforced (task 3, `BIL-8`)

Limits stored on `business_plans` (A:57-85). "After this branch" means `sql/zella_plan_limits_closed.sql` (applied 15 Dec 2026).

| Limit | In the schema | Enforced in the database | Where | Gap |
|---|---|---|---|---|
| AI minutes | `minutes` | Metered into balances; the call gate reports exhausted; acting on it is behind `usage_enforcement.calls` (off) | `zella_call_entitlement_check` → `zella_call_gate` (`zella_usage_enforcement.sql:54`) → `zella_assistant_for_call` | calls aren't moved to the fallback number until the switch is on |
| Texts, emails | `texts`, `emails` | Yes, at message prepare, behind `usage_enforcement.messages` | `zella_message_allowance` (A:845) → `zella_message_gate` (`zella_usage_enforcement.sql:90`) → `zella_prepare_sms`, `zella_prepare_email` | — |
| Pay as you go rate | `overage_cents_per_minute` | Used by the call gate; nothing is charged | `zella_call_gate` | — |
| Trial | `trial_enabled` | Checkout (payments off) | `zella_owner_billing_checkout_start` | no one-trial-per-business rule (D-48) |
| Team seats | `team_seats` | Trigger on `business_invitations` insert. **Before: only with a subscription. After: a saved plan limits it with or without a subscription; no saved plan = no plan-based limit (BIL-8)** | `zella_team_capacity_trg` → `zella_entitlement_allows` | counts active members only, not pending invitations; members added directly to `business_members` aren't checked |
| Phone numbers | `phone_numbers` | Trigger on `business_phone_numbers`. **Before: only with a subscription, and moving a number by `business_id` skipped it. After: a saved plan limits it always, and a move is counted; no saved plan = no plan-based limit (BIL-8)** | `zella_phone_capacity_trg` | — |
| Locations | `locations` | **Nowhere**; no locations table (owner decision E8: field hidden) | — | not enforced |
| Languages | `languages` (`en`, `es`) | **Replaced by owner decision D-251 (7 Dec 2026): language follows the customer, with no plan limit or business setting; this path is to retire (D-253) in a follow-up pull request.** Save path: which languages, from the business plan (`zella_language_plan_refusal`, `zella_admin_languages.sql:81`). **Before: count only and unlimited without a plan or subscription; a shared plan allowing 2 allowed Hindi. After: always which ones; no plan = English and Spanish (E2); call time drops languages the plan lacks** | `zella_language_plan_info`, `zella_language_allowance`, `zella_business_language_plan` | a primary language outside the plan is still spoken (only extras are dropped) |
| Contact limits | `contact_limits` (free JSON) | **Nothing reads it** (only `zella_plan_limits` merges it; no caller uses those keys) | — | dead data until typed fields exist |
| Highest monthly spending limit (REQ-BIL-01) | **missing** | — | `zella_auto_reload_save` caps at its own maximum | not built |
| Callbacks, call attempts per sequence, lead-call sequences, AI messaging, AI drafts, premium features (`BIL-8`) | **missing** | — | automation attempts are 1-3 with no plan or ceiling (`zella_crm_controls.sql:26`) | not built; no values added here (`BIZ-7`) |
| Platform contact ceiling (`COM-4`, D-38) | **missing** | — | — | owner decides the values |

## 6. Needs the owner

Listed only; nothing here was changed (`BIZ-7`, `NN-4`).

1. **Money stored as dollar decimals** (`DB-11`, `BIL-7`): `payments.amount numeric(10,2)` (T:1287),
   `plans.price_monthly` and `price_yearly numeric(10,2)` (T:1304-1305, saved as rounded floats by S:449-456),
   `voice_pricing.unit_cost numeric(12,6)` (T:1743, S:463-475). Moving them is expand then contract (`DB-6`) and needs
   approval. The new `zella_admin_plans_page` never returns shared plan prices.
2. **MRR counts per-business plans as $0** (`NN-11`, `ARC-2`): the edge sums shared plan dollar prices of active
   subscriptions (S:376-401); every business plan (`business_plans.price_cents`) is left out. The fix is a database
   read from `business_plans` in cents.
3. **Plan & pricing opens read only** (`PlanStep.jsx:104`): editing needs `stripe_managed: false`, which only
   `sql/zella_stripe_plan_guard.sql` adds to `zella_admin_plan_get`; that file is not in `sql/MANIFEST` (not applied).
   If the web app with that line is deployed first, no plan can be saved. Applying the guard needs its own approval.
4. **Offer report value** reads the shared plan's dollar price (O:740-748, reported by O:1043): null for every per-business plan, and
   discounts are recorded but not taken off any charge (no Stripe file uses redemptions).
5. **New behavior to approve** (applied 15 Dec 2026): a business with a saved plan is held to its seats and numbers
   without a subscription; a business with no saved plan is not limited (BIL-8) and `zella_plan_limit_state` says
   `no_plan` with `limit: null`. **Once plans are rolled out, the owner decides whether to require a plan** (seats and
   numbers have no documented default). Offers owner only; **owner call:** billing admins keep pause, end now and
   archive, so any of them can stop an offer fast; one discount a year counts every offer, including
   custom negotiated deals (owner question 4); with no plan, languages are held to English and Spanish (E2; to retire, D-253).
6. **Decisions this pass did not make:** the spending limit on the plan, the contact ceiling values (D-38), the
   approval thresholds for offers, who may cancel or reverse a claim (`billing.manage` today), and whether shared plans
   are kept (limits only) or retired.
