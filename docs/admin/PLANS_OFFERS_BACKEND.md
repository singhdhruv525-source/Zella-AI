# Plans and offers: the backend contract for the screens

Branch `claude/plans-offers-backend`, 2 Dec 2026. For the builder of `PlansPage.jsx`, `OffersPage.jsx` and
`admin/PriceList.jsx`. Everything here is **built, not applied**: each file needs the owner's approval (NN-4). Until a
file is live, a read answers `{ "available": false }` and a write answers HTTP 503 `NOT_INSTALLED` ("Nothing was
changed"). Earlier contracts still hold: `PLANS_BACKEND.md` (plans_page, offers_page) and `PRICING_BUILD.md` §7
(pricing_catalog, business_plan_pricing, plan_discount_save). The map of tables and functions is
`OFFERS_BACKEND_MAP.md`.

All calls: `POST owner-provision-business { action, ...fields }`, run as the signed-in admin (never the server key). The
edge checks the permission named below and the shape; the database checks the permission again, the two step sign in
and, where it says "owner", that the caller is a Zella Voice owner. Amounts are integer minor units with a currency;
format them in the app. Basis points: 1000 = 10%. **Nothing is charged**: every price answer carries
`charged_by_stripe: false` or `charged: false`; say "not charged" while payments are off (NN-11).

Apply order: `zella_admin_plans_page` → `zella_pricing_v11` → `zella_offers_owner_only` → `zella_offer_payment_confirm`
→ `zella_plan_discount_rule` → `zella_plan_catalog_lock` → `zella_plans_offers_reads` → `zella_discount_controls` →
`zella_pricing_versions`. Roll back newest first.

## 1. The rule (owner decisions O1, O2; proposals the owner may change are settings, §5)

- One plan-fee discount at a time. A business with a setup discount (P3) can't claim or be given an offer
  (`has_setup_discount`); it counts toward one discount a year. A setup discount is refused while an offer is held
  (`OFFER_HELD`) or used in the last 12 months (`ONE_PER_YEAR`). If both exist (only if the owner allows it), the setup
  discount wins and the offer is listed with `reason: "setup_discount_wins"`.
- Order: list price → setup discount in force → offer in force. Plan fee only (never setup fee, usage, packs, add-ons).
  One rounding rule: whole cents, half up. A fixed offer never takes the fee below 0.
- Above 10% waits for an approver (setup discount or offer claim); 10% or less applies at once (changed by the owner on 4 Dec 2026: every discount waits; `sql/zella_plan_step_guard.sql` on `claude/plan-step-ui` sets the threshold to 0, not merged or applied). **Approvers (R1):** a
  Zella Voice owner, or an admin the owner granted `approvals.decide` (`approver_grant`, owner only, audited). Nobody
  approves their own request, the owner included (`SECOND_PERSON_REQUIRED`): the owner's own request waits for another
  approver. An offer made or approved by an approver other than the person claiming needs no approval per claim.
  100% and "forever" always wait; a 100% offer must have an end; "forever" is refused while the setting is off.
- A plan version saved before `zella_plan_catalog_lock.sql` (no request fingerprint) and retried after it with the same
  key answers `duplicate` when the request matches it (tier, interval, values) and `IDEMPOTENCY_CONFLICT` otherwise, even
  for a retired base or pro tier.
- Owner decisions of 4 Dec 2026 on Custom requests: saving Core, Nova or Apex withdraws a waiting Custom request for that
  business (audited `billing.custom_plan_withdrawn`, the answer carries `withdrawn_request_id`), so an older request can
  never replace a newer plan. A new Custom price while one waits is refused (`PENDING_REQUEST_EXISTS`, detail: its id)
  unless the admin confirmed replacing that very request (acknowledgement `replace_pending_request` = its id; the plan
  step asks "Replace it?"). `zella_admin_plan_get` returns it as `pending_request` `{ id, requested_at, requested_by:
  { id, email }, values }` with no cost.
- A Custom price is a request too: `zella_admin_plan_save` with tier `custom` answers `{ result: "pending_approval",
  request_id, status: "pending" }` and saves nothing; an approver other than the requester approves it
  (`custom_plan_decide`), which saves the plan version (made by the requester, approver recorded).
- Requests expire after 14 days (setting); a daily reminder record and a daily digest record are kept (no messages).
  A request past its deadline can't be approved (`APPROVAL_EXPIRED`; it stays pending until the sweep expires it, and
  declining it still works). After a request is declined, expires or is withdrawn, saving the same percent again with a
  new key makes a new request (the same key still answers `duplicate`).
- The setup discount is locked after the business's first paid plan invoice (`DISCOUNT_LOCKED`).
- Yearly plans: an offer not made for yearly plans (eligibility `billing_interval = yearly`) is refused
  (`not_on_yearly_plans`), or with the other setting worth one month (the discount ÷ 12).
- An admin who isn't an owner may enter 10 setup discounts a day (setting; `DAILY_LIMIT_REACHED`), counted across
  businesses: one admin's saves are counted one at a time, so overlapping saves can't pass the limit together.

## 2. Reads

### `effective_plan_price` (billing.view) `{ businessId }`

```json
{ "available": true, "business_id": "uuid", "currency": "USD", "rounding": "half_up_cents", "applies_to": "plan_fee",
  "rule": { "one_discount_at_a_time": true, "setup_discount_wins": true, "setup_counts_one_per_year": true, "approval_above_bp": 1000 },
  "plan": { "id": "uuid", "version": 2, "tier": "nova", "billing_interval": "monthly" },
  "list_minor": 49900, "discount_minor": 4990, "amount_minor": 44910, "interval": "monthly", "applied": "setup | offer | null",
  "setup_fee": { "amount_minor": 34900, "currency": "USD" },
  "steps": [
    { "source": "setup", "discount_id": "uuid", "percent_bp": 1000, "applied": true, "discount_minor": 4990, "after_minor": 44910,
      "entered_at": "timestamptz", "entered_by": { "id": "uuid", "email": "admin@example.com" }, "approved_by": null },
    { "source": "offer", "redemption_id": "uuid", "offer_id": "uuid", "offer_name": "Spring", "status": "pending", "approval": null,
      "kind": "percent", "percent_off_bp": 500, "amount_off_minor": null, "duration": "once", "duration_months": null,
      "claimed_at": "timestamptz", "applied": false, "reason": "setup_discount_wins", "discount_minor": 0, "after_minor": 44910 } ],
  "pending_setup_discount": { "approval_id": "uuid", "percent_bp": 1500, "requested_at": "timestamptz" },
  "charged_by_stripe": false }
```

`reason` for an offer not applied: `waiting_for_approval`, `declined`, `approval_expired`, `no_plan_saved`,
`currency_differs`, `not_on_yearly_plans`, `setup_discount_wins`, `one_discount_at_a_time`. With no plan saved,
`list_minor`, `discount_minor` and `amount_minor` are `null`. While a setup discount waits, `amount_minor` is the price
without it (show "list price until you approve", never the discounted fee). `business_plan_pricing` now also returns
this object as `effective`, and its own `discount` is the one in force.

### `business_pricing_page` (billing.view) `{ show?, search?, page?, size? }`

`show`: `all` (default), `discounted`, `pending_approval`, `differs`, `no_plan`. `size` 25, 50, 100.

```json
{ "available": true, "show": "all", "page": 0, "size": 25, "total": 7, "payments": "off",
  "totals": { "businesses": 7, "with_plan": 6, "no_plan": 1, "discounted": 2, "setup_discounts": 1, "offers": 1,
              "pending_approval": 1, "differs": 2 },
  "rows": [{ "business_id": "uuid", "business_name": "Alpha", "tier": "core", "plan_version": 1, "billing_interval": "monthly",
    "currency": "USD", "catalog_version": "v11", "current_catalog_version": "v11", "locked": true,
    "list_price": { "amount_minor": 23900, "currency": "USD", "from": false }, "saved_price": { "amount_minor": 23900, "currency": "USD" },
    "setup_discount": { "percent_bp": 1000, "entered_at": "…", "entered_by": { "id": "…", "email": "…" }, "approved_by": null },
    "pending_setup_discount": null,
    "offer": { "redemption_id": "…", "offer_id": "…", "offer_name": "…", "status": "pending", "approval": null, "applied": true,
               "reason": null, "claimed_at": "…", "claimed_by": { "id": "…", "email": "…" } },
    "discount_minor": 2390, "amount_minor": 21510, "applied": "setup",
    "differs_from_price_list": false, "differences": [], "charged_by_stripe": false }] }
```

`differences`: `retired_tier`, `no_catalog_version`, `older_price_list`, `price`, `setup_fee`, `limits`, `overage`,
`below_from_price`. `totals` are for the search, before `show`. Rows by business name.

### `plans_page` and `offers_page` (additions)

- `plans_page` (business view): top level `payments: "on" | "off"`; each row gains `pricing` (the row object above
  without `business_id`, `business_name`). The shared view is unchanged.
- `offers_page`: top level `payments`, `capabilities` (as `zella_offers_list` gave), `is_owner`, and
  `claims: { pending, applied_to_charge, waiting_for_approval, total }` for the search and type. Each row gains
  `problems` (strings, for draft, waiting, scheduled and paused offers) and
  `charges: { not_applied, applied, confirmed_unverified, waiting_for_approval }`. Show `not_applied` as "Recorded, not
  taken off any charge"; `confirmed_unverified` are claims confirmed before the payment fix (by any payment).
- rpc `zella_offers_list` (each offer) and `zella_offer_detail` (`offer`) gain `code_enabled: boolean` (true while no
  one turned the code off; `zella_discount_controls`). Before that file the field is missing: show the code's state as
  unknown, never as on.

### `discount_report` (billing.view)

```json
{ "available": true, "businesses_with_discount": 2, "setup_discounts": 1, "offers": 1, "waiting_for_approval": 1,
  "monthly_value_at_list": { "amount_minor": 4780, "currency": "USD" }, "not_counted": 0,
  "payments": "off", "charged": false, "label": "Discounts at list price, a month. Not charged: payments are off." }
```

Show `label` as given. A yearly plan's discount counts as a twelfth.

### `offer_claims_page` (billing.view) `{ offerId, status?, page?, size? }`

`status`: `all`, `pending`, `confirmed`, `cancelled`, `lapsed`, `reversed`, `failed`. Answer: `{ offer_id, status, page,
size, total, payments, totals: { all, pending, confirmed, cancelled, lapsed, reversed, failed, by_code }, rows: [{
redemption_id, business_id, business_name, status, source: dashboard | code | admin, claimed_at, claimed_by: { id, email }
| null, approval, hold_until, confirmed_at, ended_at, charged, discount_charged: { amount_minor, currency } | null }] }`.

### `plan_change_preview` (billing.view) `{ businessId, tier: core | nova | apex, interval: monthly | yearly }`

```json
{ "available": true, "direction": "upgrade | downgrade | same_price", "catalog_version": "v11", "currency": "USD",
  "current": { "tier": "core", "interval": "monthly", "list_minor": 23900, "discount_minor": 2390, "amount_minor": 21510, "setup_fee_minor": 19900 },
  "new": { "tier": "nova", "interval": "monthly", "list_minor": 49900, "discount_minor": 4990, "amount_minor": 44910,
           "discount_source": "setup | offer | null", "discount_not_carried": "not_on_yearly_plans | null" },
  "setup_fee_difference": { "amount_minor": 15000, "currency": "USD", "discounted": false }, "charged_by_stripe": false }
```

Read only; nothing is saved. A setup discount waiting for approval isn't carried. Refusals `NO_PLAN`, `CUSTOM_IS_QUOTED`.

### `business_billing_view` (businesses.view: support) `{ businessId }`

`{ business_id, business_name, payments, plan: { version, tier, interval, catalog_version, current_catalog_version,
saved_at, price_held_until } | null, price: <effective_plan_price>, claims: [{ redemption_id, offer_name, status,
claimed_at, ended_at, approval, in_words }], price_history: [{ version, tier, interval, price_minor, setup_fee_minor,
currency, catalog_version, saved_at }], discount_history: [{ percent_bp, entered_at, entered_by, approval }], timeline:
[{ action, at, by }] }`. No cost or margin. Every read writes an audit row (`support.billing_viewed`); tell the person.
`in_words` follows the payment evidence: "Taken off a plan invoice" only when the payment that confirmed the claim names
it and took a discount off; "Ended: a plan invoice was paid without it" only when a plan invoice was paid during its
hold. Otherwise the recorded status is shown without either claim.

### `approvals_page` (billing.view, or any approver) `{ page?, size? }`

The approvers' queue, oldest first: `{ page, size, total, can_approve, rows: [{ kind: "discount" | "custom_plan", id,
business_id, business_name, requested_at, expires_at, requested_by: { id, email }, mine, can_decide, detail }] }`.
`detail` for a discount: `{ source, percent_bp, amount_off_minor, currency }`; for a Custom price: the plan values
(price, setup fee, allowances, interval) and, for the owner only, `estimate`. Show Approve and Decline only when
`can_decide` (never on `mine`). Decide a discount with `discount_decide { approvalId }`, a Custom price with
`custom_plan_decide { requestId }`.

### `discount_policy` (billing.view)

`{ offer_with_setup_discount, setup_counts_one_per_year, approval_above_bp, approval_expire_days, offer_approval_at_offer,
yearly_offer_rule: "refuse" | "first_month_equivalent", forever_offers_allowed, admin_daily_discount_limit, can_change, can_approve,
updated_at, updated_by, pending_approvals }`.

### `pricing_review` `{ version }` and `pricing_history` (billing.view)

Review: `{ version, status, current_version, based_on, changes: [{ plan_code, field, old, new }], other_rows_changed:
{ <table>: n }, businesses_by_plan: { core: n, … }, businesses_on_older_price, note, review_hash }` (`review_hash`: every row of the draft, sent with the publish). A limit's `old` or `new` may be
`"unlimited"`. History: `{ versions: [{ version, status: draft | scheduled | published | superseded, is_current,
based_on, note, created_at, created_by, published_at, published_by, scope: new_only | move_all, scheduled_for,
superseded_at, notices: { scheduled, cancelled } }] }`, newest first.

## 3. Writes (each answers the database's object; show success only on it)

| Action | Who (database) | Fields | Answer |
|---|---|---|---|
| `plan_discount_save` | billing.manage | as before | adds `approval: { id, status: pending \| approved } \| null`; "saved" with `pending` means "waiting for the owner" |
| `discount_decide` | approver, not the requester (R1) | `approvalId`, `decision: approve \| decline`, `note?` (≤ 500) | `{ id, status, business_id, prices }`; approving a setup discount after the business's first paid plan invoice: `DISCOUNT_LOCKED` (a decline still works) |
| `custom_plan_decide` | approver, not the requester (R1) | `requestId`, `decision`, `note?`, `reason?` (5 to 500 characters, sent only when written) | `{ reason_saved, id, status, business_id, plan_id, version }`; takes the business's plan lock before the request row, as a save does. Below a Custom minimum raised after the request, with no reason on it, approving needs `reason` (409 `CUSTOM_REASON_REQUIRED`; owner, 4 Dec 2026, option A); also 409 `CHECKOUT_IN_PROGRESS` and `STRIPE_PLAN_MANAGED` (`sql/zella_plan_step_guard.sql`) |
| `approver_grant` | owner (edge: admins.manage) | `userId` (an active admin, not an owner), `approver: boolean`, `note?` | `{ result: saved \| unchanged, user_id, approver }`. The current status of every admin comes from `zella_admin_approver_status()` (server only, the same rule as the decisions: `{ admins: [{ user_id, approver, via: owner \| grant \| null, granted_at }] }`), for the admins list to read after its own check; while it isn't installed the status is unknown, never "not an approver" |
| `discount_policy_save` | owner | any of `offerWithSetupDiscount`, `setupCountsOnePerYear`, `offerApprovalAtOffer`, `foreverOffersAllowed` (booleans), `approvalAboveBp` (0–10000), `approvalExpireDays` (1–90), `adminDailyDiscountLimit` (0–1000), `yearlyOfferRule` | `{ result: saved \| unchanged, ...policy }` |
| `offer_code_generate` | owner, draft offer | `offerId` | `{ offer_id, code }` (10 characters, no 0, O, 1, I, L) |
| `offer_code_switch` | off: billing.manage (with `note`, 5–500); on: owner | `offerId`, `enabled`, `note?` | `{ result: saved \| unchanged, code_enabled }` |
| `pricing_draft_create` | owner | `note?` | `{ version, based_on, status: "draft" }` |
| `pricing_draft_save` | owner | `version`, `plans: { plan_core: { monthly_price_cents?, yearly_price_cents?, setup_fee_cents?, limits?: { minutes: 250, users: "unlimited" } } }` | `{ version, changed }`; locks the version row first, so a save racing a publish waits and then answers `NOT_DRAFT` |
| `pricing_draft_discard` | owner | `version` | `{ version, discarded: true }` |
| `pricing_publish` | owner | `version`, `scope?: new_only (default) \| move_all`, `scheduledFor?` (ISO, 5 minutes to 1 year ahead), `confirm` (the version typed again), `reviewHash` (the review's `review_hash`: what is published is what was reviewed; any edit after the review is `REVIEW_STALE`) | now: `{ version, replaced, scope, notices, status: "published" }`; scheduled: `{ version, status: "scheduled", scheduled_for, scope }` |
| `pricing_restore` | owner | `version` (an earlier one), `confirm` | `{ version, replaced, scope, notices, restored_from, notices_cancelled, status }` |
| rpc `zella_admin_plan_save` (PlanStep) | billing.manage | as before; Core, Nova, Apex need only tier, interval, languages (to retire, D-253: language follows the customer, D-251), trial | adds `catalog_version`; `estimate` only for the owner; Custom: `pending_approval` with `request_id` (no plan version yet: not "saved"). A retry with the same key and the same request answers `duplicate` even after a new price list is current; a different request with that key is `IDEMPOTENCY_CONFLICT` |

`move_all` writes a price change notice per business whose locked price differs (effective after the 12 month hold and
at least 30 days later; the owner decided on 4 Dec 2026, D-47, that the hold applies to plan prices only, so add-on prices need only the 30 days and this rule must change for them). Records only: no plan changes and nothing is sent yet (that job and the emails are later,
behind their own switch).

Owner only, unchanged by R1: editing, publishing, scheduling and restoring the price list (O5), changing the settings
in §5, generating a code and turning one back on, and granting or revoking `approvals.decide`.

The edge lets every active admin reach `discount_decide`, `custom_plan_decide` and `approvals_page`
(`APPROVER_ACTIONS`, `platform.ts`); the database refuses anyone who isn't an approver.

## 4. Refusals (code → HTTP, words in `PRICING_ERRORS`, `platform.ts`)

`NOT_ALLOWED` 403, `MFA_REQUIRED` 403, `OWNER_ONLY` 403, `APPROVER_ONLY` 403, `SECOND_PERSON_REQUIRED` 403, `INVALID_INPUT` 400, `NOT_FOUND` 404, `IDEMPOTENCY_CONFLICT`
409, `NOT_PENDING` 409, `APPROVAL_EXPIRED` 409, `REVIEW_STALE` 409, `PENDING_REQUEST_EXISTS` 409, `DISCOUNT_LOCKED` 409, `OFFER_HELD` 409, `ONE_PER_YEAR` 409, `DAILY_LIMIT_REACHED` 429,
`NOT_DRAFT` 409, `NO_CODE` 409, `NOTE_REQUIRED` 400, `NO_PLAN` 409, `CUSTOM_IS_QUOTED` 400, `DRAFT_EXISTS` 409,
`CONFIRM_MISMATCH` 400, `NOT_INSTALLED` 503 (writes only).

`zella_admin_plan_save` (rpc from PlanStep) adds `PRICE_LOCKED` (detail: the fields), `TIER_RETIRED`,
`BELOW_FROM_PRICE`. Offer claim reasons (business app and apply) add `has_setup_discount`
and `not_on_yearly_plans`, with words from `zella_offer_reason_text`. Offer writes may raise `END_REQUIRED` (100% needs
repeating) and `FOREVER_NOT_ALLOWED`.

## 5. Settings that stand in for owner questions (defaults are the review's recommendations)

| Question | Setting | Default |
|---|---|---|
| Can a business have a setup discount and an offer? (decided O1: no) | `offer_with_setup_discount` | false |
| Does the setup discount count toward one a year? (decided O1: yes) | `setup_counts_one_per_year` | true |
| Approval limit (decided O2: above 10%; 0 from `sql/zella_plan_step_guard.sql`, owner 4 Dec 2026) | `approval_above_bp` | 1000 |
| How long a request waits (Q2) | `approval_expire_days` | 14 |
| Approve an offer once, not each claim (Q3) | `offer_approval_at_offer` | true |
| Offers on yearly plans (Q9) | `yearly_offer_rule` | refuse |
| "Forever" offers | `forever_offers_allowed` | false |
| Discounts one admin may give a day | `admin_daily_discount_limit` | 10 |
| Publish default for current businesses (Q1) | the `scope` argument | new_only |
| Setup fee difference on upgrade (Q4) | shown in the preview, never discounted | yes |
| Setup discount follows a plan change (Q5) | carried as the same percent | yes |
| Codes ignore case (Q7) | unchanged (the per-offer switch still exists; nothing new sets it) | ignore case |

Not built (owner or later): batch one-time codes (Q6), moving businesses on their notice date, price change emails,
editing add-ons, packs and overage in a draft, the Stripe discount adapter, the reconciliation check, a deputy
approver, a kill switch for all discounts.

## 6. Tests

`tests/<name>/run.sh` on an isolated database (never production): `offer_payment_confirm` (22), `plan_discount_rule`
(78), `plan_catalog_lock` (46), `plans_offers_reads` (29), `discount_controls` (44), `pricing_versions` (40); edge
`owner-provision-business/discount_rules_test.ts` (9).
