# Plans and offers: backend for the builder

Admin redesign page 5. Everything below is **built, not applied** to production (each file needs the owner's
approval). Until a file is live, the edge actions answer `{ "available": false }` and the screen keeps using the older
reads (`business_plans_list`, `plans_list`, `zella_offers_list`). The map of everything that exists today is
`docs/admin/PLANS_BACKEND_MAP.md`.

Amounts are always integer minor units with a currency (`amount_minor`, `currency`). Format them in the app; never
divide in the database answer, never show a shared plan price (they are not returned).

## 1. Edge action `plans_page` (permission `billing.view`)

`POST owner-provision-business { action: "plans_page", ...fields }`. Runs as the signed-in admin (the caller's own
client); the database checks `billing.view` and the two step sign in again.

Request fields (all optional):

| Field | Values | Default |
|---|---|---|
| `view` | `business`, `shared` | `business` |
| `plan` | `any`, `saved`, `none` (business view) | `any` |
| `tier` | `core`, `nova`, `apex`, `custom`, and still `base`, `pro` until the contract step (business view; the newest saved version; after `sql/zella_pricing_v11.sql`, see `PRICING_BUILD.md`) | none |
| `subscription` | `trial`, `active`, `renewal_due`, `past_due`, `grace_period`, `cancelled`, `expired`, `pending_payment`, `paused_nonpayment`, `suspended_dispute`, `none` (business view) | none |
| `search` | text, at most 80 characters, matched as plain text (business name; shared plan name or slug) | none |
| `page` | from 0; a page past the end answers the last page | 0 |
| `size` | 25, 50, 100 (anything else is 25) | 25 |

Answer, business view:

```json
{
  "available": true, "view": "business", "page": 0, "size": 25, "total": 5,
  "totals": {
    "businesses": 5, "with_plan": 3, "without_plan": 2,
    "by_tier": { "base": 1, "pro": 2 },
    "by_version": { "1": 2, "2": 1 },
    "subscriptions_by_status": { "active": 2, "trial": 1, "past_due": 1, "none": 1 }
  },
  "rows": [{
    "business_id": "uuid", "business_name": "Alpha Plumbing", "business_state": "active | setup | suspended | cancelled",
    "plan": {
      "id": "uuid", "name": "Pro", "tier": "pro", "current_version": 2, "versions": 2, "in_force_version": 1,
      "status": "current | next_period",
      "price": { "amount_minor": 23456, "currency": "USD", "interval": "monthly | yearly" },
      "setup_fee": { "amount_minor": 0, "currency": "USD" },
      "overage_per_minute": null,
      "limits": { "minutes": 600, "texts": 500, "emails": 1000, "team_seats": 3, "phone_numbers": 1, "locations": 1,
                  "languages": ["en"], "trial_enabled": false, "contact_limits": {} },
      "last_changed_at": "timestamptz", "last_changed_by": { "id": "uuid", "email": "admin@example.com" }
    },
    "subscription": { "status": "active", "billing_interval": "monthly", "trial_end_at": null,
                      "current_period_end": "timestamptz", "shared_plan_name": null }
  }]
}
```

- `totals` are for the search only (before `plan`, `tier` and `subscription`), so filter chips keep their counts.
  `total` is the number of rows the filters match. Rows are ordered by business name.
- `plan` is `null` when the business has no plan of its own; `subscription` is `null` when it has none.
- `status: next_period` means the newest version is saved but the period in progress started on `in_force_version`
  (it applies from the next billing date, REQ-BIL-30). Show both.
- `overage_per_minute` is `{ amount_minor, currency }` or `null` (pay as you go not offered).
- `locations` is returned as stored; owner decision E8 says to hide it until Locations is built.

Answer, shared view:

```json
{
  "available": true, "view": "shared", "page": 0, "size": 25, "total": 2,
  "totals": { "plans": 2, "active": 1, "inactive": 1, "subscriptions_by_status": { "active": 1 } },
  "rows": [{
    "id": "uuid", "name": "Starter", "slug": "starter", "status": "active | inactive", "current_version": null,
    "price": null, "limits": { "voice_minutes": 100 }, "features": {}, "businesses": 1,
    "subscriptions_by_status": { "active": 1 }, "last_changed_at": "timestamptz",
    "last_changed_by": { "id": "uuid", "email": "admin@example.com" }
  }]
}
```

`price` is always `null`: shared plan prices are stored in dollars, not minor units, and are not used for charging.
Their limits apply only to a business with no plan of its own. `last_changed_by` is `null` when no audit row exists.

## 2. Edge action `offers_page` (permission `billing.view`)

`POST owner-provision-business { action: "offers_page", ...fields }`.

| Field | Values | Default |
|---|---|---|
| `status` | `all`, `draft`, `pending_approval`, `scheduled`, `active`, `paused`, `expired`, `archived` | `all` |
| `type` | `percent_discount`, `fixed_discount`, `annual_promo`, `business_specific`, `industry_specific`, `size_specific`, `promo_code`, `custom_negotiated`, `intro_pricing`, `referral`, `win_back`, `free_trial` | none |
| `search` | name or code, at most 80 characters, plain text | none |
| `page`, `size` | as above | 0, 25 |

```json
{
  "available": true, "status": "all", "type": null, "page": 0, "size": 25, "total": 3,
  "totals": { "all": 3, "draft": 1, "pending_approval": 0, "scheduled": 0, "active": 1, "paused": 0, "expired": 1, "archived": 0 },
  "rows": [{
    "id": "uuid", "name": "Spring promo", "offer_type": "promo_code", "status": "active", "summary": "15% off your next bill",
    "discount": { "kind": "percent | fixed", "percent_off_bp": 1500, "amount_off_minor": null, "currency": "usd" },
    "duration": "once | repeating | forever", "duration_months": null, "timezone": "America/New_York",
    "starts_at": "timestamptz", "ends_at": "timestamptz", "code": "SPRING", "channels": ["dashboard"],
    "needs_approval": false, "max_redemptions": 100, "max_per_business": 1, "version": 1,
    "redemptions": { "pending": 1, "confirmed": 1, "failed": 0, "reversed": 0, "cancelled": 1, "lapsed": 0, "total": 3 },
    "businesses": 3, "businesses_holding": 2,
    "discount_confirmed": { "amount_minor": 300, "currency": "usd" },
    "created_at": "timestamptz", "updated_at": "timestamptz", "last_changed_at": "timestamptz",
    "last_changed_by": { "id": "uuid", "email": "owner@example.com" }
  }]
}
```

- Order: active, waiting for approval, scheduled, paused, draft, expired, archived; newest change first within each.
- `totals` are for the search and type, before the status filter. `percent_off_bp` is basis points (1500 = 15%).
- `businesses` counts businesses with any redemption; `businesses_holding` those with a pending or confirmed one.
- `discount_confirmed.amount_minor` sums confirmed redemptions; it is `null` when any confirmed redemption has no worked
  out amount (never a partial sum), and `0` when none is confirmed.
- `last_changed_by` is the newest admin change; a business's own claim never shows here. It is `null` when none.
- Never returned: internal notes, eligibility rules, redemption idempotency keys.
- Offer currency is lowercase `usd` as stored; upper-case it for display.

## 3. Refusals

Both actions answer `{ error, code }` with the HTTP status below. Input is checked in the edge first (400 with words,
no `code`), then again in the database.

| Code | HTTP | Words (`PLANS_ERRORS` in `platform.ts`) | Meaning |
|---|---|---|---|
| `NOT_ALLOWED` | 403 | "Your admin role can't see plans and offers (it needs billing.view)." | not an admin, or no `billing.view`; a business's own members always get this |
| `MFA_REQUIRED` | 403 | "Enter the code from your authenticator app to continue." | no two step sign in this session |
| `INVALID_INPUT` | 400 | "Something in the request wasn't valid. Reload the page and try again." | unknown filter, bad search, request not an object |
| (none) | 200 | `{ "available": false }` | the database doesn't have the function yet: use the older reads |

## 4. Changes the page must expect from the other two files

`sql/zella_offers_owner_only.sql` (built, not applied):

| Call | New refusal | Words to show |
|---|---|---|
| `zella_offer_save` by an admin who isn't a Zella Voice owner | `OWNER_ONLY` | "Only a Zella Voice owner can create or change offers. Nothing was changed." |
| `zella_offer_transition` `submit`, `approve`, `reject`, `resume`, `back_to_draft` by a non-owner | `OWNER_ONLY` | same |
| `zella_offer_apply_admin` by a non-owner | `OWNER_ONLY` | "Only a Zella Voice owner can give a business a discount." |
| `zella_offer_apply_admin` / `zella_offer_claim` | `{ ok: false, reason: "one_per_year", message }` | the `message` field: "Your business has already used a discount in the last 12 months. Only one discount a year can be used." |

`pause`, `end_now` and `archive` stay open to every `billing.manage` admin. Hide the create, edit, submit, approve,
resume and apply buttons for non-owners (`UX-3`: the database refuses them anyway).

`sql/zella_plan_limits_closed.sql` (built, not applied): a business with a saved plan is held to its seats and numbers
whether or not it has a subscription (`TEAM_LIMIT_REACHED`, `PHONE_NUMBER_LIMIT_REACHED`, as today). A business with no
saved plan has no plan-based limit. Read what is enforced with `rpc("zella_plan_limit_state", { p_business_id })`
(a member of that business, or an admin with `billing.view`):

```json
{ "status": "plan | shared_plan | no_plan", "plan_version": 1,
  "team_seats": { "limit": 2, "used": 1 }, "phone_numbers": { "limit": 1, "used": 1 },
  "languages": { "limit": 2, "allowed": ["en", "es"] } }
```

The `languages` fields in this page's shapes are to retire (D-253): language follows the customer, not the plan (D-251).

With `no_plan`, `team_seats.limit` and `phone_numbers.limit` are `null`: show "No plan saved, so no limit is enforced",
never a number. Refusal: `NOT_ALLOWED`.
