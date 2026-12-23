# Pricing v11: the build (backend)

Branch `claude/pricing-catalog`, 2 Dec 2026. Built on `claude/admin-plans-page`. Everything here is **built, not
applied**: `sql/zella_pricing_v11.sql` needs the owner's approval before production (NN-4), after
`sql/zella_admin_plans_page.sql`. The builder's screens are on `claude/pricing-catalog-ui`.

Sources: the owner's price documents (Pricing v11, Add-ons v3; kept outside the repository) through the build spec, and
`docs/admin/OWNER_DECISIONS.md` "Pricing (2 Dec 2026)" P1 to P6 and L1 to L6, which override the documents. Every value
in the migration cites its page. **Only customer prices and limits are stored**: no internal cost, margin or vendor rate
is in the repository, the database or any answer (a test checks the catalog answer for those words).

## 1. Map: where plans, prices and limits live

| What | Before this branch | After `zella_pricing_v11.sql` |
|---|---|---|
| Tiers | `business_plans.tier` check `base`, `pro` (`zella_billing_allowances.sql:61`); `zella_plan_evaluate` (`:243`); `zella_admin_plans_page` filter, totals and names; edge `PLANS_TIERS` (`platform.ts`), `PLAN_FILTERS` (`businesses.ts`); `zella_admin_businesses_page` filter (built, not applied, another branch); web options (`PlanStep.jsx`, `plans.js`, `businessList.js`, `BillingPanels.jsx`, `steps.js`) | check, evaluate, plans page and the two edge lists accept `core`, `nova`, `apex`, `custom` and still `base`, `pro` (section 2). Web options: the builder's branch. `zella_admin_businesses_page`: follow-up 6 |
| A business's plan (prices, allowances, seats, numbers, locations, languages (to retire, D-253: language follows the customer, D-251)) | `business_plans`, one immutable row per version, per business; saved by `zella_admin_plan_save` (billing.manage) | unchanged: still the per-business record (a Custom business's own price and allowances are its overrides) |
| Plan versions | per business (`business_plans.version`) | unchanged; the catalog has its own version (`pricing_catalog_versions.version = 'v11'`) |
| The price list (plans, limits) | nowhere: an admin typed every value | `pricing_plans`, `pricing_plan_limits` |
| Entitlements read by checks | `zella_plan_limits` (from `business_plans`, else a shared plan) | unchanged |
| Packs | `billing_pack_catalog` (11 packs, older prices), granted by `zella_admin_pack_grant` | `billing_pack_catalog` prices set to v11 (one price per pack, ARC-7); the catalog adds the automation-runs pack (`pricing_addons`), which nothing can grant or buy yet |
| Overage | `business_plans.overage_cents_per_minute` (pay as you go, minutes only, per business) | catalog list rates in `pricing_overage` (minutes, texts, emails; thousandths of a cent, L5). Nothing charges texts or emails overage yet |
| Add-ons (services, automation packs) | nowhere | `pricing_addons`, `pricing_addon_plans` (included, a price, not available, own industry, or Custom contract; the most a business may add) |
| Automations catalog | presets per industry (`zella_automation_presets_v2.sql`), not tied to plans | `pricing_automation_packs`, `pricing_automation_pack_plans`, `pricing_automations` (the 44, P1). Not linked to the preset keys yet (follow-up 4) |
| Discounts | offers and redemptions (`offers`, owner only after `zella_offers_owner_only.sql`); not taken off any charge | `business_plan_discounts` (P3), plan fee only, `zella_plan_effective_prices` |
| Shared plans | `plans` (dollar decimals, limits only) | unchanged (PLANS_BACKEND_MAP §6 item 1) |

Missing before this branch and still missing after it: purchase of add-ons and of the runs pack, the per-business
record of which add-ons a business has, the link from a saved plan to the catalog version it was priced from, and
enforcement of most catalog limits (section 5).

## 2. Tiers: expand now, contract later (DB-6)

**Expand (this file):** `business_plans_tier_check` allows `base`, `pro`, `core`, `nova`, `apex`, `custom`.
`zella_plan_evaluate` accepts the six (one exact text replacement; the original is archived). `zella_admin_plans_page`
accepts the six as a filter, counts each in `totals.by_tier`, and names them (Core, Nova, Apex, Custom, Pro, Base).
Existing `base` and `pro` rows (test data only) keep their limits and still read, filter and count.

Plan codes are namespaced (`plan_core`, `plan_nova`, `plan_apex`, `plan_custom`) in the catalog, because `nova` and
`base` are also speech-to-text model names in `zella_voice_assistant.sql`. `business_plans.tier` keeps the bare word: it
is only ever read as a tier.

**Contract (a later file, owner approval):**
1. The web app sends only the four new tiers (builder's branch) and is deployed.
2. Each business still on `base` or `pro` gets a new plan version on a new tier through `zella_admin_plan_save` (a
   person decides which tier; rows are never edited, they are history).
3. Then `zella_plan_evaluate` refuses `base` and `pro`, and the table gets
   `check (tier in ('core','nova','apex','custom')) not valid`, so old versions stay as history while no new row can use
   the old words. The plans page and edge filters drop `base` and `pro`.
Nothing is deleted at any step.

## 3. The catalog (`v11`)

Written once by the migration; every catalog row is immutable (a trigger refuses update and delete, even for the
server). A price change later is a **new catalog version** in a new migration that the owner approves and applies;
the migration writes the `pricing.catalog_published` audit row. The existing per-business plan versioning doesn't fit
platform prices, so it isn't reused; it still records each business's own prices.

| Plan | Monthly | Yearly | Setup | Notes |
|---|---|---|---|---|
| Core `plan_core` | 23900 | 239000 | 19900 | |
| Nova `plan_nova` | 49900 | 499000 | 34900 | |
| Apex `plan_apex` | 109900 | 1099000 | 79900 | P5: 1,750 minutes, rollover 350 |
| Custom `plan_custom` | 249900 (no longer a floor or shown, D-318) | quoted (null) | 199900 (no longer a floor or shown) | priced per business with no minimum; per-business values live in `business_plans` |

Limits (`pricing_plan_limits`, value or unlimited; a limit the documents don't state has no row): minutes, texts,
emails, automation runs, users, locations and numbers included, calls at the same time, AI voices, longest call (10),
CRM contacts, custom fields, knowledge words, texts per day, default spend cap (cents), rollover percent and the minutes
cap (minutes only, monthly and yearly, P7: Core 40, Nova 120, Apex 350),
recording retention days (Nova 30, Apex 90, Custom 365; P4; recording stays off), activation business days (min, max),
minute packs a month (Core 2), pack minutes a month (500, 1,500, 3,000; L3; v12, D-277: Core 500, Nova and Apex no limit), Core automation add-on caps (2 packs or 4
singles), Custom eligibility (10 users, with 4 locations or 3,000 minutes; L4). `tests/pricing_v11/run.sh` holds v11's full
expected table; `tests/pricing_v12/run.sh` checks v12's changes (Nova and Apex pack minutes unlimited, the `ai_texting` add-on).

Add-ons: 6 automation, 22 service, 12 packs (`pricing_addons`), each with availability per plan. Custom: Custom
includes all 44 automations (P1), recordings (1 year), brand voice, spam per location, detailed reports and users;
extra numbers $15 and extra locations $20 up to 5 more (L2); everything else is priced in the contract.
Overage: minute 40000, Custom 30000; text 5000; email 300 (thousandths of a cent, L5).
Automations: 8 packs, 44 automations; inclusion per plan is `included`, `add_on`, `if_own_industry` or `not_available`.
AI call-back is included on Apex and Custom but stays off until counsel approves the consent wording (L1).

Names are in American English (BRD-3): "inquiry" and "enrollment" where the documents say "enquiry" and "enrolment".

## 4. The discount (P3)

- `business_plan_discounts`: `percent_bp` 0 to 10000 (basis points; 1000 = 10%), `applies_to = 'plan_fee'`,
  `entered_by`, `entered_at`, idempotency key. Append-only: the newest row applies; a row is never edited.
- `zella_admin_plan_discount_set(business, percent_bp, key)`: billing.manage (the permission of the setup's plan step)
  and a two step sign in. Any percent (P3; the documents' "over 10% needs the founder" is overridden). Since 4 Dec 2026 the owner requires approval of every discount; `sql/zella_plan_step_guard.sql` (`claude/plan-step-ui`, not merged or applied) makes every discount wait for an approver. Writes the row and
  `audit_logs` `billing.plan_discount_set` with `old_data` (the previous percent, who, when) and `new_data` in the same
  transaction. Same key and percent: `duplicate`; same key, other percent: `IDEMPOTENCY_CONFLICT`; same percent as now:
  `unchanged` (no discount row or audit row; its key is kept in `business_plan_discount_receipts`, so a late retry of
  it answers `unchanged` again and never undoes a newer change, and the same key with another percent is
  `IDEMPOTENCY_CONFLICT`).
- Publishing a later catalog version: a migration inserts it and moves `is_current` in the same transaction; that flag
  is the only change the catalog's immutability trigger allows. The rollback locks the discount tables before its
  checks, so a discount entered while it runs blocks it instead of being dropped.
- `zella_plan_effective_prices(business)` (server only) and `zella_admin_plan_pricing(business)` (billing.view + MFA):
  the newest saved plan's fee after the discount, the setup fee (never discounted) and the currency.
  **One rounding rule:** `(list × (10000 − bp) + 5000) / 10000` in integers: whole cents, half up.
- The discount is not yet taken off any Stripe charge (no file sends it); offers' "one discount a year" doesn't count it.

## 5. Enforcement inventory

| Limit | Enforced by the database today? | Where it would be enforced (follow-up) |
|---|---|---|
| Calls at the same time (2, 5, 10, 20) | **Yes, but not from the plan**: `zella_assistant_for_call` counts calls in progress against `businesses.voice_max_concurrent_calls`, else the platform setting (10) (`zella_call_limits.sql`, live) | read the plan's `concurrent_calls` (+ extra call lines) in that same check |
| 10-minute call limit | **Platform-wide only**: `voice_max_call_seconds` (60 to 3600, default 600) in the assistant config (`zella_voice_assistant.sql:141`); not per plan; the wrap-up at 9 minutes and transfer at 10 are the voice provider's | per-plan `max_call_minutes` into the assistant config built per call (AI-10) |
| Texts per day (100, 300, 750) | **Not built yet** | `zella_message_gate` at prepare time, counting the business's sends today in its time zone |
| Automation runs a month | **Not built yet** (no run counter against a plan) | the automation dispatch prepare step (`zella_automation_runs.sql` path), skipped with a reason at the limit (AUT-4) |
| CRM contacts | **Not built yet** | a trigger on `customers` insert, like the seat and number triggers |
| Custom fields | **Not built yet** | the record-type field save functions |
| Knowledge size (words) | **Not built yet** | the knowledge publish function |
| Rollover (P7: minutes only, monthly and yearly, cap 20% of the plan's minutes: Core 40, Nova 120, Apex 350) | **Yes**: `zella_billing_open_period` and `zella_billing_rollover_reconcile` (`zella_billing_allowances.sql`, live) carry up to 20% of the plan's unused minutes, used first, expiring after one month, never texts or emails; a cancellation loses it. The one gap, a downgrade keeping the higher plan's cap, is fixed by `sql/zella_rollover_minutes_cap.sql` (built, not applied; `tests/rollover_minutes/run.sh`). Packs (P9): they last 90 days from purchase and never roll over, so the carry never passes the plan's cap; built in `sql/zella_pack_90_days.sql` (built, not applied; after the cap file; `tests/pack_90_days/run.sh`). Before it, packs end with their month and 20% of an unused minutes pack rolls over | done once both files are applied |
| Minute packs a month (Core 2) and pack minutes a month (500 / 1,500 / 3,000 in v11; Core 500, Nova and Apex no limit in v12, D-277) | **Enforced when packs are chosen in setup; the grant and purchase paths are being added** (team decision, 4 Dec 2026: enforced on every grant and purchase; today `zella_admin_pack_grant` has no monthly limit) | the pack grant and the future pack purchase function |
| Users, phone numbers | Yes, from the business's saved plan (`zella_entitlement_allows`; closed by `zella_plan_limits_closed.sql`) | unchanged |
| Minutes, texts, emails | Metered and gated behind the `usage_enforcement` switches: `messages` on since 29 Nov 2026 (owner's approval), `calls` off (`docs/MEMORY.md` §4, `docs/SCHEMA_STATUS.md`); this file changes neither | unchanged |

No voice-path enforcement was built here. Each row above needs its own change, tests and owner approval.

## 6. Follow-ups and decisions for the owner

1. **Prices typed on a Core, Nova or Apex plan aren't checked against the catalog.** `zella_admin_plan_save` still
   takes any price; the discount is the intended way to lower one. Owner decides whether a non-Custom plan must use the
   catalog's price and allowances (then evaluate refuses anything else).
2. **Unlimited in `business_plans`:** the table's columns have maximums (seats 1,000; numbers and locations 100), so
   "unlimited" users on Apex and Custom are saved as those maximums by the plan step.
3. **`zella_admin_billing_state` (branch `claude/business-manage-backend`) should include the effective prices.** That
   file isn't on this branch, so it isn't changed here. When the branches meet: add
   `'effective_prices', public.zella_plan_effective_prices(p_business_id)` to its answer (one line, new md5).
4. The 44 catalog automations aren't linked to the automation preset keys; the switch that turns a pack on by plan is
   not built.
5. Add-on purchase and the automation-runs pack purchase are not built. The per-business add-on record, its rules and
   quote are built in `sql/zella_business_addons.sql` (`docs/admin/ADDONS_BACKEND.md`).
6. `zella_admin_businesses_page` (another branch, not applied) still filters only `base` and `pro`; extend it there.
7. The Plans page's shared plans (`plans`) still hold dollar decimals; retiring them is an owner decision.

## 7. Contract for the builder (edge actions on `owner-provision-business`)

All run as the signed-in admin; amounts are integer minor units with a currency. Format in the app; never divide in the
answer.

### `pricing_catalog` (billing.view; two step sign in)

Request: `{ action: "pricing_catalog" }`. Answer:

```json
{
  "available": true, "catalog_version": "v11", "currency": "USD",
  "plans": [{
    "code": "plan_core", "tier": "core", "name": "Core", "priced_per_business": false,
    "monthly": { "amount_minor": 23900, "currency": "USD" }, "yearly": { "amount_minor": 239000, "currency": "USD" },
    "setup_fee": { "amount_minor": 19900, "currency": "USD" }, "rollover_applies_to": "monthly_and_yearly",
    "limits": { "minutes": 200, "users": 2, "custom_fields": 0, "minute_packs_per_month_max": 2, "...": "..." },
    "overage": { "minutes": { "amount_millicents": 40000, "currency": "USD" }, "texts": {}, "emails": {} }
  }],
  "addons": [{
    "code": "extra_phone_number", "kind": "automation | service | pack", "name": "Extra phone number", "popular": true,
    "price": { "amount_minor": 1500, "currency": "USD" }, "billing": "monthly | per_pack", "unit_quantity": null,
    "pack": null,
    "plans": {
      "core": { "availability": "price", "price": { "amount_minor": 1500, "currency": "USD" }, "max_quantity": 2 },
      "nova": { "...": "..." }, "apex": { "...": "..." },
      "custom": { "availability": "price", "price": { "amount_minor": 1500, "currency": "USD" }, "max_quantity": null }
    }
  }],
  "automations": { "total": 44, "packs": [{
    "code": "follow_up_plus", "name": "Follow-up Plus", "addon_code": "follow_up_plus_pack",
    "plans": { "core": "add_on", "nova": "included", "apex": "included", "custom": "included" },
    "automations": [{ "code": "treatment_follow_up", "name": "Treatment follow-up" }]
  }] }
}
```

- Plans are in order Core, Nova, Apex, Custom. `yearly` is `null` for Custom (quoted). Custom shows no price at all
  (owner, 20 Dec 2026, D-318): only "For enterprise needs, contact Zella Voice"; a business already on Custom sees its own
  agreed price. The catalogue's Custom row still stores `monthly_price_cents` 249900 and a setup fee, because the column
  must hold a positive price (`pricing_plans`, not null, above 0); `zella_admin_pricing_catalog` returns them, but they are
  never shown (the admin price list, plan cards and chips read `priced_per_business` and say "Agreed per business"; the
  owner's plan cards show Custom with no price, only Talk to Zella Voice) and never charged or used as a floor: a Custom
  business pays its own `business_plans` price (`zella_renewal_price`, the renewal checkout), and plan checks have no
  Custom minimum (`sql/zella_custom_no_minimum.sql`, CodeAnt on #896).
- `limits`: a number, or the word `"unlimited"`. A key that is missing is **not stated** for that plan: show nothing or
  "Set in the contract" (Custom), never 0. `default_spend_cap_cents` is cents. `recording_retention_days` is what the
  plan promises; recording itself is switched off until counsel reviews it (P4): say so next to it.
- `availability`: `included`, `price` (with `price`), `not_available`, `if_own_industry` (included for the business's
  own industry, else `price`), `contract` (Custom: priced in the contract; `price` null). `max_quantity` null = no
  limit stated. `unit_quantity` is set for extra CRM contacts (10,000 per unit). `pack` is
  `{ resource: minutes | texts | emails | automation_runs, quantity, valid_days: 90 }` for packs.
- Overage `amount_millicents` is thousandths of a cent: 300 = $0.003 per email, 40000 = $0.40 a minute.
- Automation `plans` values: `included`, `add_on`, `if_own_industry`, `not_available`. AI call-back is included on
  Apex and Custom but off until counsel approves the consent wording (L1).

### `business_plan_pricing` (billing.view; two step sign in)

Request: `{ action: "business_plan_pricing", businessId }`. Answer:

```json
{ "available": true, "business_id": "uuid", "currency": "USD", "rounding": "half_up_cents",
  "plan": { "id": "uuid", "version": 1, "tier": "nova", "billing_interval": "monthly" },
  "plan_fee": { "list_minor": 49900, "discount_minor": 4990, "amount_minor": 44910, "currency": "USD", "interval": "monthly" },
  "setup_fee": { "amount_minor": 34900, "currency": "USD" },
  "discount": { "percent_bp": 1000, "applies_to": "plan_fee", "entered_at": "timestamptz",
                "entered_by": { "id": "uuid", "email": "admin@example.com" } } }
```

`plan`, `plan_fee` and `setup_fee` are `null` when no plan is saved yet; `discount` is `null` when none was entered.

### `plan_discount_save` (billing.manage; two step sign in)

Request: `{ action: "plan_discount_save", businessId, discountBp, idempotencyKey }`. `discountBp` is a whole number
0 to 10000 (show it as a percent; 12.5% = 1250). `idempotencyKey`: 8 to 100 of letters, digits and `._:-`, made once
per form. Answer: `{ result: "saved" | "duplicate" | "unchanged", discount_id, percent_bp, prices: <business_plan_pricing
answer without available> }`. Say "Discount saved." only on `saved`; on `unchanged`, "That discount was already set."
The setup screen must say the discount applies to the plan fee only, never the setup fee, usage, packs or add-ons.

### `plans_page`

`tier` now takes `core`, `nova`, `apex`, `custom` (and still `base`, `pro`); `totals.by_tier` has all six keys; a plan's
`name` is Core, Nova, Apex, Custom (or Pro, Base).

### Refusals (`PRICING_ERRORS` in `platform.ts`)

| Code | HTTP | Meaning |
|---|---|---|
| `NOT_ALLOWED` | 403 | no billing.view (reads) or billing.manage (discount); a business's own members always |
| `MFA_REQUIRED` | 403 | no two step sign in this session |
| `INVALID_INPUT` | 400 | percent outside 0 to 10000, bad key (also checked in the edge first: 400 with words, no code) |
| `NOT_FOUND` | 404 | unknown business, or no current catalog |
| `IDEMPOTENCY_CONFLICT` | 409 | the key was used with another percent |
| `NOT_INSTALLED` | 503 | `plan_discount_save` before the database has the function: nothing was saved. The two reads answer `{ "available": false }` instead |

## 8. Tests

- `tests/pricing_v11/run.sh` (isolated database `zella_price` from `tests/lib/build_live.sh`): apply, re-apply,
  exact rollback, catalog values table by table, discount math and audit rows, roles and cross-business reads, tier
  expansion with old rows, rollback refusal with data, drift.
- `web/supabase/functions/owner-provision-business/pricing_test.ts` (`deno test -A`).
