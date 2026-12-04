# Offers and discounts: backend map

Admin redesign page 5 (Plans and offers), 2 Dec 2026. Branch `claude/plans-offers-backend`. Read from the repository and
from an isolated copy of production's schema (`tests/lib/build_live.sh`, never production). The page's read and write
shapes are in `docs/admin/PLANS_OFFERS_BACKEND.md`; plans in `docs/admin/PLANS_BACKEND_MAP.md`.

Short paths: `O` = `sql/zella_offers.sql` (in production's baseline), `OO` = `sql/zella_offers_owner_only.sql`,
`PV` = `sql/zella_pricing_v11.sql`, `OPC` = `sql/zella_offer_payment_confirm.sql`, `DR` = `sql/zella_plan_discount_rule.sql`,
`CL` = `sql/zella_plan_catalog_lock.sql`, `RD` = `sql/zella_plans_offers_reads.sql`, `PF` =
`web/supabase/functions/owner-provision-business/platform.ts`. "Live" means in production; every other file is **built,
not applied**.

**Stripe** column: does it reach a Stripe charge today? **No row does.** See section 5.

## 1. Tables

| Table | Holds | Scope | Live | file:line | Stripe |
|---|---|---|---|---|---|
| `offers` | Offers and promotions: type, status, percent (basis points) or fixed cents, duration, dates, code, limits, eligibility, channels | platform | yes | O:27 | No |
| `offer_redemptions` | A business's claim: pending, confirmed, failed, reversed, cancelled, lapsed; frozen terms; `payment_id` | tenant | yes | O:71 | No |
| `offer_events` | Each offer's event log (claims, rejections, status changes) | mixed | yes | O:93 | No |
| `offer_job_runs` | Runs of the offers job | platform | yes | O:107 | No |
| `offer_rules` | Owner's automation rules and approval thresholds | platform | yes | O:122, seeded O:135-148 | No |
| `business_plan_discounts` | P3 setup discount, append-only, who and when | tenant | no (PV) | PV:246 | No |
| `billing_discount_policy` | The owner's rules O1, O2 as settings (one row) | platform | no (DR) | DR, section 1 | No |
| `discount_approvals` | Requests for discounts above the limit: pending, approved, declined, withdrawn | tenant | no (DR) | DR, section 1 | No |

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:4f2da8a2b2f4046b8d4d6eaf3ec2ce88e9e2b8319659bcad758dd39a138b904e -->

There is no separate promotion, coupon or claim table: codes are `offers.code` (unique ignoring case, O:66), claims are
`offer_redemptions`.

The deployed schema snapshot limits preview only. The pending `sql/zella_offer_code_attempts.sql` migration shares
the rolling allowance between preview and claims that present a code.

<!-- /coderabbit-ai-generated:v1 -->

## 2. Database functions (offers)

| Function | What | Who | Live | file:line | Stripe |
|---|---|---|---|---|---|
| `zella_offer_capabilities` | billing, checkout, promo_sending, referral flags (sending hard-coded false) | internal | yes | O:156 | No |
| `zella_offer_problems`, `_needs_approval`, `_facts`, `_is_eligible`, `_terms`, `_summary` | Checks, eligibility, frozen terms, words | internal | yes | O:231-376 | No |
| `zella_offer_save` | Create or edit (draft only) | billing.manage live; owner only after OO | yes | O:387 | No |
| `zella_offer_transition` | submit, approve, reject, pause, resume, end_now, archive, back_to_draft | billing.manage; owner for most after OO | yes | O:455 | No |
| `zella_offer_redeem_core` | Every claim check under locks; after OO one a year; after DR the setup discount blocks (O1) and above 10% waits (O2) | internal | yes | O:526, OO, DR | No |
| `zella_offer_reason_text` | Words for each refusal | internal | yes | O:599 | No |
| `zella_offers_for_business`, `zella_offer_check_code`, `zella_offer_claim`, `zella_offer_cancel_claim` | Business app (owner, admin roles; claim owner only); preview allows 10 rejections an hour | business members | yes | O:617-687 | No |
| `zella_offer_apply_admin`, `zella_offer_set_redemption`, `zella_set_business_size` | Admin apply, cancel or reverse a claim, business size | billing.manage (apply owner only after OO) | yes | O:700-724 | No |
| `zella_offer_on_payment` (trigger on `payments`) | Live: confirms **every** pending claim on **any** succeeded payment, a pack too. After OPC: only the plan invoice naming the claim | trigger | yes | O:738, trigger O:763; fixed by OPC | **Records, never charges** |
| `zella_offer_on_subscription` (trigger on `subscriptions`) | A cancelled subscription cancels pending claims | trigger | yes | O:767, O:780 | No |
| `zella_offers_tick` | Activate, expire, lapse unpaid claims after the hold (14 days), warnings | dispatcher every 5 minutes (`zella_dispatcher.sql:55`) and Run now | yes | O:786 | No |
| `zella_offers_list`, `_detail`, `_audience`, `_explain`, `_monitor`, `_report`, `_rules_list`, `_rule_save`, `_retry`, `_scheduler_on` | Admin reads, rules and job controls | admins (rule save owner only) | yes | O:874-1043 | No |
| `zella_admin_offers_page` | Paginated offers with exact totals; after RD payments, capabilities, is_owner, problems, charges | billing.view + MFA | no | `zella_admin_plans_page.sql`, RD | No |
| `zella_plan_effective_price` | List, setup discount, offer, by the rule; breakdown | server | no | DR | **No** (`charged_by_stripe: false`) |
| `zella_admin_discount_decide`, `zella_admin_discount_policy(_save)`, `zella_admin_effective_plan_price` | O2 decisions, the owner's rules, one business's price | owner / billing.view + MFA | no | DR | No |
| `zella_admin_business_pricing_page` | Every business's discount and price against the price list | billing.view + MFA | no | RD | No |

## 3. Edge actions and screens

| Caller | Action or call | file:line |
|---|---|---|
| `OffersPage.jsx` | `offers_page` (edge, PF:442), else `zella_offers_list` (rpc) | `OffersPage.jsx:183-187` |
| `OffersPage.jsx` | rpc `zella_offer_detail`, `_save`, `_transition`, `_apply_admin`, `_set_redemption`, `_rules_list`, `_rule_save`, `_retry`, `_monitor`, `_report`, `_audience` | `OffersPage.jsx:398-1267` |
| `BusinessOffers.jsx` | rpc `zella_offers_for_business`, `zella_offer_check_code`, `zella_offer_claim`, `zella_offer_cancel_claim` | `BusinessOffers.jsx:23,40,49,64` |
| `owner-provision-business` | `offers_page`, `business_pricing_page`, `effective_plan_price`, `discount_policy`, `discount_policy_save`, `discount_decide`, `plan_discount_save`, `business_plan_pricing` | PF |
| `billing-api`, `billing-worker`, `billing-webhook` | **No offer or discount action.** | — |
| n8n workflows | **None** reads or writes offers or claims (`n8n/src`: no `offer_redemptions` or `zella_offer`). | — |

## 4. Automation rules: what sends messages, and the consent checks (COM-2)

All run inside `zella_offers_tick` or the claim. None sends a message to a business or its customers today.

| Rule (`offer_rules`) | Default | Sends | Marketing | Consent check |
|---|---|---|---|---|
| auto_activate, auto_expire, approval_thresholds, claim_hold | on | nothing (status changes) | no | n/a |
| expiry_warning, limit_warning, unusual_activity, completion_report | on | Zella Voice admins only, `zella_platform_alert` | no (internal) | n/a |
| abandoned_checkout, win_back, promo_email | off, **unavailable** | would email business owners | **yes** | **None built.** They need `promo_sending`, hard-coded false (O:156); `zella_offer_rule_save` refuses to turn on a rule with a missing capability (O:985). No opt-in record, unsubscribe, suppression or contact hours exist for platform-to-business email. |
| intro_renewal, referral | off, unavailable | none built | changes price or rewards | n/a |

Left switched off and untouched by this branch, as the lead asked. Turning any sending rule on needs a consent model,
counsel and the owner (COM-2, NN-3).

## 5. Neither offers nor the setup discount reach Stripe

- Checkout and plan changes send `business_plans.price_cents`, the full list price (`zella_stripe_checkout.sql:168`,
  `zella_stripe_plan_change.sql:164`). No Stripe file reads `offer_redemptions`, `offers`, `business_plan_discounts` or
  `discount_approvals`; no Stripe coupon, promotion code or discounted price is created.
- Live today, `zella_offer_on_payment` records a claim as "confirmed" with a discount worked out from the shared plan's
  dollar price when any payment succeeds, so a report could say a discount was given that no charge carried (NN-11).
  OPC fixes it: only a plan invoice whose payment metadata names its Stripe invoice (`stripe_invoice`), the claim
  (`offer_redemption_id`) and the amount taken off (`discount_minor` > 0) confirms that claim. Nothing writes those yet, so claims stay pending.
- What connecting them would take (owner approval, its own switch, ARC-8, VEN-1):
  1. One adapter that, for a business's plan invoice, asks `zella_plan_effective_price` and puts the discount on the
     Stripe subscription: a Stripe coupon per discount (percent, or amount in cents, duration once / repeating /
     forever) or a per-business price at the effective fee. Built off, with a dry run (ARC-8).
  2. The invoice event handler (`zella_stripe_on_invoice_paid`) writes `offer_redemption_id` and `discount_minor` from
     the invoice's discount line into the payment's metadata, so OPC confirms the right claim with the real amount.
  3. A reconciliation check: every paid plan invoice's discount equals the effective price's answer; a mismatch is an
     alert (before payments go live).
  4. Until then no business with a discount is switched to live charging, and every screen says "not charged".

## 6. Files on this branch (all built, not applied; apply in this order after their own dependencies)

1. `sql/zella_admin_plans_page.sql` → 2. `sql/zella_pricing_v11.sql` → 3. `sql/zella_offers_owner_only.sql` →
4. `sql/zella_offer_payment_confirm.sql` (independent of 1-3) → 5. `sql/zella_plan_discount_rule.sql` →
6. `sql/zella_plan_catalog_lock.sql` → 7. `sql/zella_plans_offers_reads.sql`. Roll back newest first.
