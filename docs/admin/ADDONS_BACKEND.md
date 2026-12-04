# Add-ons: the backend (owner decision O7)

Branch `claude/business-addons-backend`, 2 Dec 2026, built on `claude/pricing-catalog-ui`. Owner decision O7: creating a
business gets an **Add ons step after the plan step**, and add-ons can be changed later from the business page. Read
with Pricing P1 to P9, L1 to L6, O1 to O6, E8 and the owner's answers AD1 to AD4 (`docs/admin/OWNER_DECISIONS.md`).

**State: built, not applied.** `sql/zella_business_addons.sql` needs the owner's approval before production (NN-4),
after `sql/zella_admin_plans_page.sql` and `sql/zella_pricing_v11.sql` (it refuses to run without the catalog), and after
`sql/zella_pack_90_days.sql` so a granted pack carries from month to month for its 90 days (that file itself comes after
`sql/zella_stripe_owner_pay.sql`, `docs/admin/DEPLOY_ORDER.md`). Until it
is applied the quote answers `{ "available": false }` and the two saves answer `NOT_INSTALLED` (HTTP 503). Nothing here
calls Stripe or charges anyone: every quote says `"charging": "not_charged"`.

## 1. Map: a business's add-ons before this branch

| What | Where it lives today | Gap this branch closes, or leaves |
|---|---|---|
| The add-ons list and prices | `pricing_addons`, `pricing_addon_plans` (catalog v11, `zella_pricing_v11.sql`, built, not applied): 6 automation, 22 service add-ons and 12 packs, availability per plan (included, a price, not available, own industry, Custom contract) and the most a plan allows | none: read only; this branch reads it |
| Which add-ons a business has | **nowhere** (PRICING_BUILD.md follow-up 5) | **`business_addons`** (this branch) |
| Usage packs | `billing_pack_catalog` (prices set to v11 by the catalog file) and `pack_purchases` (`granted` by `zella_admin_pack_grant`, billing.manage and a reason; `owner_purchase` and `auto_reload` sources from `zella_stripe_packs.sql`). A grant lasts to the period end today; 90 days after `sql/zella_pack_90_days.sql` (built, not applied, P9) | AD3: packs chosen in setup are granted at go live (section 3) |
| Extra phone numbers | the plan's `business_plans.phone_numbers`, enforced by `zella_entitlement_allows` (closed by `zella_plan_limits_closed.sql`, built, not applied); numbers are ordered through `number_orders` (`number_order_request`, telephony.manage, a second owner approves, A1, A4) | AD2: raises the enforced number limit, and each number added makes a number order request (section 3) |
| Extra users (seats) | `business_plans.team_seats`, enforced the same way (`TEAM_LIMIT_REACHED`) | AD2: raises the enforced seat limit (section 3) |
| Extra locations | `business_plans.locations`, hidden on the screens (E8) | refused (`LOCATIONS_NOT_SOLD`) until Locations is built |
| Automation packs | `pricing_automation_packs` (44 automations, P1); nothing turns a pack on by plan or by add-on | recorded and priced; switching the pack's automations on is PRICING_BUILD.md follow-up 4 |
| An add-on subscription table, Stripe add-on items | none (`zella_stripe_*` bill the plan and packs only) | none: charging add-ons needs the payments work and the owner's approval |
| The plan-fee discount | `business_plan_discounts` (P3), `zella_plan_effective_prices` | read by the quote; never applied to add-ons, packs or the setup fee |

## 2. The table

`business_addons` (tenant owned, TEN-1, TEN-10): `id`, `business_id`, `catalog_version` + `addon_code` (a composite
foreign key into `pricing_addons`, so a row can only name a real catalog add-on), `quantity` (1 to 1,000), `status`
(`chosen` in setup, `active`, `stopped`), `starts_at` (when it started being paid for), `stop_at` + `quantity_after_stop`
(a scheduled stop, 0, or decrease at the period end), `stop_reason` (`removed`, `included_in_plan`), `stopped_at`,
`created_by`, `created_at`, `updated_by`, `updated_at`. One current row per add-on per business (a partial unique
index); stopped rows are history. `unique (business_id, id)` so later tenant rows can reference a row with a composite
key (TEN-5).

- **No price column.** Every price is read from the row's catalog version on the business's current plan (O4). A row
  keeps the catalog version it was chosen on, so a later price list doesn't change it (O5).
- **Row security** on; signed in users may only `select`, and the policy shows a business's rows to its own active
  owners and admins (no amounts are stored). Writes only through the functions below. `business_addon_requests`
  (each save's idempotency key, request hash and answer) is server only.
- **Audit** in the same transaction as each change, with the add-ons before and after (DB-13):
  `billing.addons_setup_saved`, `billing.addons_changed` (with the reason), `billing.addons_included_in_plan`,
  `billing.addons_activated`. Labels are in `catalog.json`.

## 3. The rules (all in the database, ARC-2)

| Rule | Code | Source |
|---|---|---|
| The business must have a saved plan (the step comes after the plan step) | `PLAN_REQUIRED` | O7 |
| The plan must be on the price list (Core, Nova, Apex, Custom; not `base` or `pro`) | `PLAN_NOT_IN_CATALOG` | PRICING_BUILD §2 |
| Not available on the plan | `NOT_AVAILABLE_ON_PLAN` | catalog |
| Included in the plan: no row needed; the quote lists it under `included` | `INCLUDED_IN_PLAN` | catalog |
| Custom: priced in the contract | `CONTRACT_PRICED` | catalog |
| Not in the catalog | `UNKNOWN_ADDON` | |
| Extra locations, every plan | `LOCATIONS_NOT_SOLD` | E8 |
| AI call-back (and the essentials) are part of a plan, never an add-on | `NOT_SOLD_AS_ADDON` | P1, L1 |
| The most a plan allows (extra numbers 2, 5, 10; extra users 3, 10, included on Apex and Custom; call lines 2, 5, 10; calendars 3, 10; CRM contacts 1, 4, 10; Custom extra numbers no limit) | `QUANTITY_LIMIT` | `pricing_addon_plans.max_quantity` |
| Core: up to 2 automation packs or 4 single automations, **one shared allowance, a pack using half** (AD1: 2 packs, or 1 pack and 2 singles, or 4 singles). Packs counted: Follow-up Plus, Win-back and recall, Membership and package, extra industry | `AUTOMATION_LIMIT` | `automation_packs_max`, `single_automations_max` |
| Minute packs a month: Core at most 2; pack minutes at most 500 (Core), 1,500 (Nova), 3,000 (Apex) | `PACK_LIMIT` (`addon` is the limit key) | `minute_packs_per_month_max`, `pack_minutes_per_month_max`, L3 |
| Usage packs are one-off (90 days, P9): chosen in setup only; on the business page they go through the pack flow, and a granted pack can't be changed | `PACK_ONE_OFF` | P9 |
| A pack the pack catalog can't grant (automation runs) | `PACK_NOT_AVAILABLE_YET` | AD3 |
| Extra phone numbers added need one number each (`numbers`) | `NUMBERS_REQUIRED` | AD2 |
| Asking for numbers needs telephony.manage as well | `TELEPHONY_MANAGE_REQUIRED` | AD2, A1 |
| The order flow's own refusals for a number | `INVALID_NUMBER`, `ALREADY_OURS`, `ORDER_OPEN` | `zella_number_order_request` |
| The business is cancelled | `BUSINESS_CLOSED` | |
| The setup step on a live business | `NOT_IN_SETUP` | |

A stop or a decrease is never refused, even when the plan no longer offers the add-on. The plan-wide caps are checked
when an add-on they count is added or raised. A refused save changes nothing.

**Starts and stops.** In setup every change is immediate and rows are `chosen` (nothing is paid before go live). On a
live business (`onboarding_status = 'active'`) a start or an increase is immediate (`active`, `starts_at` now); a stop
or a decrease runs to the end of the month: the billing period in progress, else the end of the business's own
calendar month in its time zone. Setting the quantity it has now cancels a scheduled stop. Reads count a due stop as
done at once; the next save writes it.

**AD2: extra users and numbers take effect.** `zella_plan_limits` (exact text replacement of production's version, the
original archived) adds the business's current extra users to `team_members` and extra numbers to `phone_numbers`, so
every check that reads it enforces them: `zella_entitlement_allows`, the invite and number triggers and
`zella_plan_limit_state` (`sql/zella_plan_limits_closed.sql`). Example: Core's 2 seats + 3 extra users = 5. Chosen rows
count too, so the team can be invited during setup. Each extra number added makes one **number order request** through
`zella_number_order_request` (kind `purchase`, status `requested`, the admin as requester, audited
`telephony.number_order_requested`); nothing is bought until a different Zella Voice owner approves it with the existing
decide (`SECOND_PERSON_REQUIRED` for the requester; R1's `approvals.decide` can take over when that branch lands), and
ordering stays behind its switch. A retried save asks for no more numbers. A stop or decrease lowers the limit at the
period end (at once in setup), **never removes a member or a number**, and records an `over_seat_limit` or
`over_number_limit` notice when the business will be over (`detail`: `used`, `limit_after`, `from`, `to`; `effective_at`
the stop). Open number orders are not cancelled by a stop.

**AD3: packs.** Going live grants the usage packs chosen in setup in the billing period in progress: one
`pack_purchases` row per pack (status `granted`, source `admin_grant`, never charged here), a pack balance lasting 90
days from then, and a `billing.pack_granted` audit row each (`source: "addons_setup"`). The add-on row becomes `active`
with `stop_at` 90 days later. With no billing period yet (no subscription), the packs wait with a
`pack_waiting_for_period` notice and are granted when the first period opens (trigger on `billing_periods`). Going live
twice grants nothing twice.

**AD4: downgrade.** A new plan version that doesn't offer an add-on stops it, and one over the new plan's most is lowered
to it, at the end of the billing period (at once in setup), each with a `downgrade_stop` notice (`detail`: `from`, `to`,
`reason` `not_on_plan` or `over_plan_limit`) and one `billing.addons_not_on_plan` audit row. Example: Nova to Core stops
the brand voice and longer recording storage and lowers 3 extra numbers to 2. Notices are records only: nothing is sent
to anyone (NN-3). Core's shared automation allowance isn't re-checked on a downgrade.

**Upgrade.** A new plan version stops paying for add-ons the new plan includes (trigger on `business_plans`): in setup
at once; on a live business at the period end (the new plan's period). Example: Core to Nova stops the Follow-up Plus
pack; Nova to Apex stops extra users.

**Going live** (`onboarding_status` becomes `active`): chosen monthly add-ons become `active` with `starts_at`; chosen
packs are granted (AD3).

## 4. Edge actions (`owner-provision-business`)

All three run as the signed-in admin (the caller's own session, never the server key); the database checks the
permission and two step sign in again, applies the rules and writes the audit row. Amounts are integer cents with a
currency: format them in the app, never divide in the answer.

### `business_addons_quote` (billing.view)

Request: `{ "action": "business_addons_quote", "businessId": "<uuid>" }` for the saved add-ons, or with
`"addons": [{ "code": "extra_user", "quantity": 2 }]` for a **draft**: every add-on as it would be, checked by the same
rules, nothing written. Use the draft for the live total while the admin picks.

Answer:

```json
{ "available": true, "business_id": "uuid", "source": "saved | draft", "business_state": "setup | live",
  "catalog_version": "v11", "currency": "USD", "rounding": "half_up_cents", "charging": "not_charged",
  "plan": { "id": "uuid", "version": 1, "tier": "core", "plan_code": "plan_core", "name": "Core", "billing_interval": "monthly" },
  "plan_fee": { "list_minor": 23900, "discount_minor": 2390, "amount_minor": 21510, "currency": "USD", "interval": "monthly" },
  "discount": { "percent_bp": 1000, "applies_to": "plan_fee", "status": "applies | waiting_for_approval", "entered_at": "timestamptz" },
  "setup_fee": { "amount_minor": 19900, "currency": "USD" },
  "monthly_addons": [{
    "code": "extra_user", "name": "Extra user", "kind": "service", "billing": "monthly", "catalog_version": "v11",
    "quantity": 3, "unit_quantity": null, "status": "chosen | active | draft", "starts_at": null,
    "stop_at": null, "quantity_after_stop": null, "stop_reason": null, "included_in_plan": false, "max_quantity": 3,
    "pack": null, "unit_price": { "amount_minor": 1500, "currency": "USD" }, "amount": { "amount_minor": 4500, "currency": "USD" },
    "warning": null },
    { "code": "follow_up_plus_pack", "quantity": 1, "unit_price": { "amount_minor": 1900, "currency": "USD" },
      "amount": { "amount_minor": 1900, "currency": "USD" }, "...": "as above" },
    { "code": "extra_phone_number", "quantity": 2, "unit_price": { "amount_minor": 1500, "currency": "USD" },
      "amount": { "amount_minor": 3000, "currency": "USD" }, "...": "as above" }],
  "one_off_packs": [{ "code": "minutes_100", "name": "100 minutes", "kind": "pack", "billing": "one_off", "quantity": 1,
    "pack": { "resource": "minutes", "quantity": 100, "valid_days": 90 },
    "unit_price": { "amount_minor": 3000, "currency": "USD" }, "amount": { "amount_minor": 3000, "currency": "USD" }, "...": "as above" }],
  "included": [{ "code": "follow_up_plus_pack", "name": "Follow-up Plus pack (6 automations)", "kind": "automation" }],
  "notices": [{ "kind": "over_seat_limit | over_number_limit | downgrade_stop | pack_waiting_for_period", "code": "extra_user",
                "effective_at": "timestamptz", "detail": { "used": 4, "limit_after": 2, "from": 2, "to": 0 }, "created_at": "timestamptz" }],
  "totals": { "currency": "USD", "complete": true,
    "monthly": { "plan_fee_minor": 23900, "addons_minor": 9400, "before_discount_minor": 33300, "discount_minor": 2390, "after_discount_minor": 30910 },
    "first_month": { "plan_fee_minor": 23900, "addons_minor": 9400, "packs_minor": 3000, "setup_fee_minor": 19900,
                     "before_discount_minor": 56200, "discount_minor": 2390, "after_discount_minor": 53810 } } }
```

- Lines are in the price list's order. `amount` = `unit_price` × `quantity`; no other rounding. The only rounding is
  the plan fee's discount: `(list × (10000 − bp) + 5000) / 10000`, whole cents, half up.
- **The quote's plan fee is the effective price** (owner decision, 4 Dec 2026): with `sql/zella_plan_discount_rule.sql`
  applied it is `zella_plan_effective_price` (the setup discount in force, else an offer in force), so the quote always
  matches the real price. `discount` is the one taken off (`source` setup or offer, with `offer_name`); a setup discount
  still waiting for an approver is never taken off: it is `discount` with status `waiting_for_approval` when nothing else
  applies, or `pending_discount` beside the one in force.
- **Extra numbers' orders** (owner decisions, 4 Dec 2026): the quote carries `number_orders: { open_slots, orders: [{ id,
  e164, status, requested_at }] }` (newest 20). Live orders (requested, approved, placing, completed, needs_check) hold a
  slot; a failed one leaves its slot open, and a save at the same quantity naming a new number asks for a replacement
  (a purchase request only; another owner approves it). A save may name numbers up to the open slots (`NUMBERS_REQUIRED`
  past that). Removing or lowering the add-on cancels at once every order beyond the new quantity that isn't placed yet,
  approved ones included (`zella_addons_number_orders_sync`, audited `telephony.number_order_cancelled`); the change row
  lists them as `number_orders_cancelled`, and a cancelled order can't be placed. Nothing here calls a provider (NN-3).
- **The discount applies to the plan fee only** (P3, O1), never add-ons, packs or the setup fee. `discount` is `null`
  when none (or 0%) was entered. Its `status` follows the effective price's approval rule (O2): `waiting_for_approval`
  for the newest discount while it waits for an approver (show both totals and say the lower one waits for approval),
  else `applies` for the discount in force (`zella_plan_discount_in_force`: approved, or not needing approval). A
  declined, expired or withdrawn discount never shows. Before `sql/zella_plan_discount_rule.sql` is applied there are no
  approvals yet: the newest discount, above 10% `waiting_for_approval` (changed by the owner on 4 Dec 2026: every discount waits; `sql/zella_plan_step_guard.sql` on `claude/plan-step-ui` sets the threshold to 0, not merged or applied).
- `monthly`: the plan fee (monthly plans only) plus monthly add-ons. `first_month`: the plan fee for its interval (a
  yearly plan's whole year), monthly add-ons, one-off packs and the setup fee. Add-ons are monthly on yearly plans too.
- `stop_at` + `quantity_after_stop` on a live line: "4 now, 1 from 1 Jan" (0 = stops then). `included_in_plan: true`
  with amount 0: the new plan includes it and it stops at the period end.
- `warning` (a downgrade left it): `INCLUDED_IN_PLAN`, `NOT_AVAILABLE_ON_PLAN` (then `unit_price` and `amount` are
  `null`), `CONTRACT_PRICED`, `QUANTITY_LIMIT`. `totals.complete` is `false` while any line has no price: never show the
  total as final then.
- `notices`: open notices from the last 31 days, newest first (at most 50). Show each with its words, for example "After
  1 Jan this business will have 4 people on 2 seats. Nobody is removed." They are records only; nothing was sent.
- `first_month.packs_minor` counts packs not yet granted; a granted pack shows with `status: "active"` and its end.
- `charging: "not_charged"` always: label every total "Not charged: payments are off" (NN-11).

### `setup_save_addons` (billing.manage)

The wizard's Add ons step (after Plan). Request:
`{ "action": "setup_save_addons", "businessId", "addons": [{ "code", "quantity" }], "idempotencyKey" }`. An extra phone
number added also names its numbers: `{ "code": "extra_phone_number", "quantity": 2, "numbers": ["+15555550101",
"+15555550102"] }`, exactly one per number added (none when the quantity doesn't go up; at most 10; only on this add-on). `addons` is the
**whole** list (`[]` = none), quantities 1 to 1,000, each code once, nothing but `code` and `quantity` (a price is
refused). `idempotencyKey`: 8 to 100 of letters, digits and `._:-`, made once per form.

Answer: `{ "result": "saved | unchanged | duplicate", "saved_step": "addons", "changes": [{ "code", "from", "to",
"effective": "now", "number_orders": [{ "id", "e164", "status": "requested" }] (extra numbers added only) }], "quote":
<the quote above, source "saved"> }`. Say "Number requested. Nothing is bought until another owner approves it." The database records
`setup_data.saved_steps.addons` in the same transaction (every other key kept), so `recordSavedStep` in
`saved_steps.ts` (branch `claude/admin-setup-builder`) needs no entry for it; add `{ key: "addons", label: "Add ons" }`
after `plan` in `WIZARD_STEPS`. Say "Add ons saved." on `saved`; on `unchanged`, "No changes to save." Only a new or
increased add-on is checked against the plan's rules: a stop or a decrease is never refused, even when what stays is still
over the plan's allowance (kept from before a downgrade). The screens report a save only on one of the three results
with a valid saved quote; anything else keeps the draft and its key and says the save wasn't confirmed.

### `business_addons_set` (billing.manage)

The business page. Request: `{ "action": "business_addons_set", "businessId", "changes": [{ "code", "quantity" }],
"reason", "idempotencyKey" }`. Only the named add-ons change; quantity 0 stops one; extra numbers added name their
`numbers` as above. `reason`: what the business asked
for, 5 to 300 characters. Answer: `{ "result": "saved | unchanged | duplicate", "changes": [{ "code", "from", "to",
"effective": "now | period_end", "at": "timestamptz (period_end only)", "cancelled_stop_at": "timestamptz (only when a
scheduled stop was cancelled)" }], "quote": <quote> }`. Words: "Starts now." / "Stops at the end of the month
(<at>)." Packs answer `PACK_ONE_OFF`: offer the pack grant instead.

### Refusals

Every refusal is `{ "error": "<words>", "code": "<CODE>", "addon": "<code, when a rule named one>" }` with the HTTP
status in `ADDON_ERRORS` (`platform.ts`). The words say nothing was changed. Shape errors are refused by the edge
first (400, words only; `REASON_REQUIRED` keeps its code). Codes: `NOT_ALLOWED` 403, `MFA_REQUIRED` 403,
`INVALID_INPUT` 400, `REASON_REQUIRED` 400, `NOT_FOUND` 404, `IDEMPOTENCY_CONFLICT` 409, `PLAN_REQUIRED` 409,
`PLAN_NOT_IN_CATALOG` 409, `BUSINESS_CLOSED` 409, `NOT_IN_SETUP` 409, `UNKNOWN_ADDON` 400, `NOT_SOLD_AS_ADDON` 400,
`LOCATIONS_NOT_SOLD` 400, `INCLUDED_IN_PLAN` 409, `NOT_AVAILABLE_ON_PLAN` 409, `CONTRACT_PRICED` 409, `PACK_ONE_OFF` 409,
`QUANTITY_LIMIT` 409, `AUTOMATION_LIMIT` 409, `PACK_LIMIT` 409, `PACK_NOT_AVAILABLE_YET` 409, `NUMBERS_REQUIRED` 400,
`TELEPHONY_MANAGE_REQUIRED` 403, `INVALID_NUMBER` 400, `ALREADY_OURS` 409, `ORDER_OPEN` 409, `KEY_REUSED` 409,
`NOT_INSTALLED` 503 (saves only).

## 5. Tests

- `tests/business_addons/run.sh` (isolated database `zella_addbe` from `tests/lib/build_live.sh`, then the plans page
  pricing and closed plan limits files): 125 checks. Apply, re-apply, exact rollback (a failed fingerprint never matches),
  rollback refusal with data, an add-on committed during the rollback blocks it, drift; row security and
  grants; roles (non admin, business owner, staff, another business's owner, view only, no two step sign in); every
  rule above per plan; quote math (10% applies, 15% waits, 33.33% rounds half up, yearly plan, packs one-off; with the
  approval rule applied, an approved 15% applies and a declined 20% never shows); a save racing go live; both
  saves with idempotency, refusals that change nothing and audit rows; stops at the end of the business's month in its
  time zone; upgrades Core to Nova to Apex in setup and on a live business; going live; cross-business reads; AD1 the
  shared allowance, checked now and at the period end (a restored stop counts as an increase); AD2 seat and number
  limits through the enforced check, number order requests (no telephony.manage, retries, an owner can't approve their
  own order), over-limit notices with nobody removed, resolved when the reduction is cancelled or revised; AD3 packs granted at go live for 90
  days, never twice, or waiting for the first period; AD4 downgrade stops at the period end with notices, at once in setup.
- `web/supabase/functions/owner-provision-business/addons_test.ts` (`deno test -A`): 8 tests.

## 6. Follow-ups

1. Charging add-ons (Stripe items) and turning automation packs on by add-on are not built. The 12 month price hold (O5) applies to plan prices only (owner, 4 Dec 2026, D-47): a new add-on price applies from the next month after 30 days' notice, with no hold.
2. Upgrade timing on a live business, **old behaviour as built:** included add-ons stop at the period end, matching the
   earlier "the new plan applies from the next billing date". **Now (owner, 4 Dec 2026):** an upgrade starts at once with
   a prorated charge (REQ-BIL-01, REQ-BIL-30), and an add-on the new plan includes is credited at once for its
   unused part on the same prorated upgrade charge (`docs/ARCHITECTURE.md` §17.3); not built yet. Also decided that day,
   not built: a sellable switch per add-on (off by default; only proven add-ons at launch), Core call recordings paid first and
   switched on once paid (round 3; hidden until recording is approved), extra numbers picked in setup added after go
   live in Numbers, a failed add-on payment starting nothing, and add-ons on yearly plans billed monthly at the monthly price.
3. When R1's `approvals.decide` (branch `claude/plans-offers-backend`) lands, number order requests made here follow it;
   until then the existing second-owner decide approves them.
4. A stop of extra numbers doesn't cancel number orders still open; the admin cancels or rejects them in Number orders.
