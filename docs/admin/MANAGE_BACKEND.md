# Manage after setup: backend contract

This is the backend for the four "Manage after setup" controls on the admin's business page: numbers, users, plan and
billing, and closed days. The frontend builds on it. Owner controls review rows P1, W3, B1 and R1, the People section,
and run a business audit §2 #13, §2 #14 and risk #1.

**State:** built on branch `claude/business-manage-backend`, **not applied and not deployed.** Applying needs the
owner's approval (`NN-4`). Until the database update is applied, read actions answer `{ "available": false }` and
change actions answer `NOT_INSTALLED` (HTTP 503). The screen should say "This needs the latest Zella Voice update"
and never show a failed read as empty (`UX-1`).

## How every action works

Every action is a POST to the edge function `owner-provision-business`. The body is JSON with an `action` field and
the fields below. The sequence:

1. `index.ts` checks the sign-in, the platform role, two step sign in and the permission listed below.
2. The action calls **one** database function **as the admin**, using the caller's own session, never the server key.
3. The function checks the permission and two step sign in again, decides, and writes the audit row in the same
   transaction (`DB-13`). The edge never writes an audit row for these actions.

**Refusals.** A refused request answers an HTTP error with `{ "error": "<words>", "code": "<CODE>" }`.
- The words are ready to show. Each one says whether anything changed.
- The code is stable (`DB-12`). Act on it, for example: STALE means reload.
- Input with the wrong shape is refused before the database is asked, with words only (HTTP 400).

**Codes every action can return:**

| Code | HTTP | Meaning |
|---|---|---|
| `NOT_PERMITTED` | 403 | The admin's role lacks the permission (from `index.ts`). |
| `MFA_REQUIRED` | 403 | Two step sign in is needed (from `index.ts` or the database). |
| `NOT_ALLOWED` | 403 | The database refused the permission. |
| `NOT_FOUND` | 404 | The business, member, number, closed day or plan version doesn't exist, or belongs to another business. |
| `NOT_INSTALLED` | 503 | The database update isn't applied yet. |

**Reasons.** Every change except `number_assign` needs `reason`: the business's request, 5 to 300 characters
(`REASON_REQUIRED`). `plan_change_start` allows up to 500. The audit row keeps the reason. The edge function passes
the trimmed reason whole; it never shortens it, so a reason that is too long is refused by the database, never cut.

## 1. Numbers

### `business_limits` (businesses.view)

Shows "2 of 3 numbers on the plan" and "4 of 5 seats" (P1, W3).

Request: `{ "action": "business_limits", "businessId": "<uuid>" }`

Answer:
```json
{ "available": true, "business_id": "<uuid>", "subscription": true,
  "numbers": { "used": 2, "limit": 3, "enforced": true, "status": "within", "requested": 1 },
  "seats":   { "used": 4, "limit": 5, "enforced": true, "status": "within", "pending_invitations": 1 } }
```
- `used`: what the enforcing rule counts. For numbers, active numbers. For seats, active members plus open non-owner
  invitations.
- `limit`: the plan's limit, worked out by the database (`zella_plan_limits`). It is `null` when no plan sets one, and
  then `status` is `no_limit`. Show "No limit set on the plan", never a number.
- `enforced`: true only with a limit **and** a current subscription. With no subscription, the database allows any
  number. Say so ("Not enforced until the subscription starts").
- `status`: `no_limit`, `within`, `at_limit` or `over_limit`.
- `requested`: open purchase orders for this business. Show "+1 requested".
- If the database update isn't applied, the answer is `{ "available": false }`.

### Add a number: `number_order_request` (existing, telephony.manage)

Use the existing order flow (`providers.ts`; `web/src/admin/ProviderOrders.jsx`). It records a request; a second
Zella Voice owner, not the one who asked, decides (`number_order_decide`) and confirms the purchase by typing the
number. Only then is the provider called (`NN-3`). Owner decisions of 1 Dec 2026: A1 (the word is REQUEST) and A4
(requests are recorded while ordering is off).

Request (the screen must send `"confirm": "REQUEST"` for `kind: "purchase"`; a release still sends `"RELEASE"`):
```json
{ "action": "number_order_request", "kind": "purchase", "confirm": "REQUEST", "e164": "+15550100123",
  "businessId": "<uuid>", "reason": "Second line for the front desk", "key": "<uuid, new per dialog>" }
```
The words are also in `provider_overview` → `confirmWords` (`{ "purchase": "REQUEST", "release": "RELEASE" }`); read
them from there rather than hard-coding.

Answer:
```json
{ "order": { "id", "kind", "e164", "business_id", "status": "requested", "repeated": false, "ordering_enabled": false, ... },
  "ordering": { "live": false, "enabled": false, "connected": true,
                "message": "Recorded as a request. Number ordering is off, so nothing is bought until a Zella Voice owner switches it on and approves the request." } }
```
- The request is recorded whether ordering is on or off (A4). `ordering.live` is true only with the provider keys
  set (`connected`) and `number_orders_enabled` on (`enabled`). When it is false, show `ordering.message` and say
  "Requested", never "Ordered" or "Bought".
- `order.ordering_enabled` comes from the database (after `sql/zella_number_order_requests_off.sql`).
- The business page's Add a number dialog takes the number typed with its country code, so a request needs no
  provider search; the area code search (`number_search`) is optional and needs ordering on. A success is shown only
  for an answer with `order.id`, `order.repeated` and `ordering.live`; anything else says it isn't known whether the
  request was recorded, and the dialog stays open with the same key.
- Approving with `number_order_decide` while ordering is off is refused (409, "Number orders are switched off...").
- **Release requests expire on their own while ordering is off** (owner decision of 3 Dec 2026;
  `sql/zella_number_release_expiry.sql`). A release request holds its number (no business can be given it), and while
  ordering is off no one can approve it. `zella_number_release_expire_due` closes a release request still waiting 7 days
  after it was made, only while `number_orders_enabled` is off, as `cancelled` with the reason "Expired: not decided
  within 7 days while number ordering was off." and no person as decider, audited `telephony.number_order_expired`.
  7 days is the period `location_requests` and `platform_access_requests` already use for a request that waits for a
  second person. It runs from the database job `zella_number_release_expiry` (hourly, 100 at a time), which is created
  switched off: switching it on is a separate owner approval.
- **Cancel an approved order that was never claimed** (owner decision of 3 Dec 2026;
  `sql/zella_number_order_cancel_approved.sql`): `{ "action": "number_order_cancel_approved", "id": "<order>", "reason": "<10 to 300>" }`.
  Any Zella Voice owner (not only the approver). Refused once the order was claimed or sent (`ORDER_CLAIMED`), for any
  other state (`NOT_APPROVED`) and for a reason outside 10 to 300 characters (`REASON_LENGTH`). The approver's claim
  afterwards is refused, so nothing reaches a provider. Audit `telephony.number_order_approved_cancelled`. On Voice &
  numbers, Providers, an approved order shows Cancel approved order to an owner.
  The database also refuses to place an order while the switch is off (`ORDERS_OFF`).

Refusals (words only, no `code` field): "Type REQUEST to confirm." (400), and the database's `REASON_REQUIRED`,
`KEY_REQUIRED`, `KEY_REUSED`, `INVALID_NUMBER`, `BUSINESS_NOT_FOUND`, `ALREADY_OURS` and `ORDER_OPEN`, put into words
by `providers.ts`.

### `number_assign` (telephony.manage, changed)

This is the manual assign, now decided in the database (`zella_admin_number_assign`). It never writes the table
directly any more, and on a database without the update it answers `NOT_INSTALLED`; it never falls back to the old
direct write.

Request:
```json
{ "action": "number_assign", "businessId": "<uuid>", "e164": "+15550100123",
  "vapiPhoneNumberId": "<optional>", "label": "<optional, 60>", "id": "<optional number uuid, to edit>",
  "reason": "<optional, 300>", "transferReason": "<only to move another business's number, 10 to 300>" }
```

Answer:
```json
{ "id": "<uuid>", "business_id": "<uuid>", "e164": "+15550100123", "status": "active",
  "before": null, "after": { "business_id", "e164", "vapi_phone_number_id", "label", "status" }, "transferred": false }
```
- New number: added as active. `before` is null.
- Same business: an edit. `vapiPhoneNumberId` and `label` replace the stored values, so send them all.
- **Another business's number** (by `id` or by `e164`): refused with `TRANSFER_REASON_REQUIRED` unless
  `transferReason` is given.
  - Show the other business's name. Warn that its calls start coming to this business at once.
  - Ask for the transfer reason, then send it.
  - Every screen that calls `number_assign` does this: the business page's Move a number, and the admin number dialogs
    (Settings > Phone number management, Voice & numbers > Numbers; `web/src/admin/numberTransfer.js`). They show the
    Transfer reason field when a reassign picks another business, when the number is listed under another business,
    or after the server answers `TRANSFER_REASON_REQUIRED`.
  - The answer has `transferred: true`. Each business gets its own `telephony.number_transferred` row with only its own
    side (no other business's id, no reason); the full record is a platform-only row (`NN-1`, `TEN-8`).

Refusals:

| Code | HTTP | Meaning |
|---|---|---|
| `INVALID_NUMBER` | 400 | No country code, or not a phone number. |
| `ALREADY_ASSIGNED` | 409 | This business already has it. |
| `TRANSFER_REASON_REQUIRED` | 409 | It belongs to another business; give a transfer reason. |
| `PHONE_NUMBER_LIMIT_REACHED` | 409 | The receiving plan has no room. |
| `NUMBER_RELEASE_OPEN` | 409 | An open release order holds it. |
| `NUMBER_IN_USE` | 409 | Another row already has that number or provider id. |
| `BUSINESS_CLOSED` | 409 | The business is cancelled. |
| `REASON_TOO_LONG` | 400 | A reason is longer than 300 characters. |

`web/src/admin/VoiceNumbersPage.jsx` and `settings/AdminPanels.jsx` call this action today. They keep working, and
they should handle `TRANSFER_REASON_REQUIRED` by asking for the reason. The business page's "Add a number" button
should open the order flow, not this action (P1).

## 2. Users

Deactivate, reactivate and cancelling the owner invitation are unchanged (`member_set_status`,
`invitation_cancel`).

### `member_role_set` (businesses.manage)

Request:
```json
{ "action": "member_role_set", "businessId": "<uuid>", "userId": "<member's user uuid>",
  "role": "manager", "expectedRole": "staff", "reason": "Owner asked by email" }
```
`role` and `expectedRole` are each one of `owner`, `admin`, `manager`, `staff` or `viewer`. Send `expectedRole` as
the role the page showed.

Answer: `{ "business_id": "<uuid>", "user_id": "<uuid>", "role": "manager", "before": "staff" }`

Refusals:

| Code | HTTP | Meaning |
|---|---|---|
| `INVALID_ROLE` | 400 | Not one of the five roles. |
| `STALE` | 409 | The role isn't the one the page showed. Reload. |
| `NO_CHANGE` | 409 | It already has that role. |
| `NOT_ACTIVE` | 409 | Suspended or invited members aren't changed here. |
| `OWNER_CHANGE_NOT_ALLOWED` | 403 | Only a Zella Voice owner (platform role `zella_owner`) makes or removes an owner. |
| `LAST_OWNER` | 409 | The business must keep one active owner. |

Role changes are sensitive (`SEC-18`): ask for a second confirmation before sending. Show the change "from → to"
and the reason. Offer the owner role only to Zella Voice owners.

### `member_invite` (businesses.manage)

Request:
```json
{ "action": "member_invite", "businessId": "<uuid>", "email": "person@example.com",
  "name": "<optional>", "role": "staff", "reason": "Owner asked by phone" }
```
`role` is one of `admin`, `manager`, `staff` or `viewer`. Owners are invited by the owner invitation, so `owner` is
refused.

The database writes the invitation with the business app's rules:
- Bound to the lower case email (`SEC-19`).
- Expires in 14 days.
- Shares the business app's rate limits.
- Counts against the plan's seats.

Then the email is sent through the one staff-invite path, in its platform admin mode.

Answer:
```json
{ "invitation": { "id", "business_id", "email", "role", "status": "pending", "expires_at" },
  "email": { "sent": true, "existingAccount": false } }
```
If the email didn't go out, the invitation still exists (status `failed` or `pending`), and the answer says so:
`"email": { "sent": false, "status": 502, "error": "<words>", "code": null }`. Show "Invitation saved, email not
sent". Never show "Invited" alone (`BIZ-5`).
While invitation emails are switched off (`auth_invite_emails_live`, off by default; `sql/zella_invite_emails_switch.sql`),
nothing is sent and the invitation stays as it was: `"email": { "sent": false, "reason": "switch_off" }`. Show
"Invitation saved. No email was sent because invitation emails are switched off." The dry run is in the activity as
`invitation.email_dry_run`.
If the email went out but the invitation couldn't be updated afterwards, the email stays sent and the update is said
apart: `"email": { "sent": true, "existingAccount": false, "finalized": false, "status": 500, "error": "<words>",
"code": null }`. Show that the email was handed to the email service and that the invitation couldn't be updated.

Refusals:

| Code | HTTP | Meaning |
|---|---|---|
| `APP_URL_MISSING` | 503 | `ZELLA_APP_URL` isn't set. Nothing was written. |
| `OWNER_INVITE_NOT_HERE` | 400 | Owners are invited elsewhere. |
| `INVALID_ROLE` | 400 | Not one of the four roles. |
| `BAD_EMAIL` | 400 | Not a valid email address. |
| `ALREADY_A_MEMBER` | 409 | Already an active member. |
| `ALREADY_INVITED` | 409 | An open invitation exists for this email. |
| `TOO_MANY_INVITES` | 429 | The rate limit was reached. |
| `TEAM_LIMIT_REACHED` | 409 | No seat left on the plan. |
| `BUSINESS_CLOSED` | 409 | The business is cancelled. |

Seats: use `business_limits` → `seats`.

### `member_invite_resend` and `member_invite_cancel` (businesses.manage)

Owner decision of 3 Dec 2026 (PR #169 review). A platform admin can send a staff invitation again, or cancel it, from
the People tab, without being a member of the business. The database decides
(`sql/zella_admin_staff_invite_manage.sql`): businesses.manage and a two step sign in, the invitation must belong to the
business named (`NOT_FOUND` otherwise), it must be a staff invitation (`OWNER_INVITE_NOT_HERE`: owner invitations have
their own Resend and Cancel) and still open (`pending`, `sent`, `failed` or `expired`; `CLOSED` otherwise), and the
reason is 5 to 300 characters. A cancelled business is `BUSINESS_CLOSED`.

Request: `{ "action": "member_invite_resend" | "member_invite_cancel", "businessId": "<uuid>", "invitationId": "<uuid>", "reason": "Owner asked by phone" }`

- **Resend** reopens it the way the business app's resend does: `pending`, expires in 14 days, `RESEND_TOO_SOON` within
  10 minutes of an email that went out, the business's shared invitation limits (`TOO_MANY_INVITES`). Audit
  `staff_invitation.resend_requested`. Then the email goes through the one staff-invite path, exactly as for
  `member_invite`, so it asks the invitation email switch first: while `auth_invite_emails_live` is off nothing is
  sent, `invitation.email_dry_run` is recorded and the answer says `"email": { "sent": false, "reason": "switch_off" }`
  (`NN-3`, `ARC-8`). Answer: `{ "invitation": { "id", "business_id", "email", "role", "status": "pending", "expires_at" }, "email": { ... } }`,
  with `email` as for `member_invite`.
- **Cancel** revokes it, so its link stops working. Nothing is emailed. Audit `invitation_revoked` (with the reason and
  `by: "platform_admin"`). Answer: `{ "id", "business_id", "status": "revoked", "before": "<status before>" }`.

The screen shows success only for an answer about this invitation with the expected status; anything else says it
isn't known whether it changed (`UX-1`).

## 3. Plan and billing

### `billing_state` (billing.view)

Request: `{ "action": "billing_state", "businessId": "<uuid>" }`

Answer:
```json
{ "available": true, "business_id": "<uuid>", "payments_live": false,
  "plan": { "id", "version": 1, "tier": "base", "billing_interval": "monthly", "price_cents": 29900, "currency": "USD", "effective_from" },
  "latest_saved_version": 2,
  "subscription": { "id", "status": "past_due", "provider": "stripe", "billing_interval", "current_period_start",
                    "current_period_end", "cancel_at_period_end": false, "trial_end_at", "past_due_since",
                    "grace_period_end_at", "cancelled_at", "expired_at" },
  "grace_ends_at": "<timestamptz or null>", "grace_end_source": "computed",
  "next": [ { "step": "read_only", "at": "<ts>", "by": "system", "automatic": true },
            { "step": "paused_nonpayment", "at": "<ts>", "by": "system", "automatic": false },
            { "step": "person_decides", "at": "<ts>", "by": "person", "automatic": false } ],
  "policy": { "kind": "stripe", "pause_after_days": 5, "person_decides_after_days": 30, "sweep_live": false },
  "read_only_stage": true,
  "read_only": { "active": false, "since": "<ts or null>" },
  "plan_change": null }
```

`plan` is the version in effect. `latest_saved_version` may be newer: a downgrade applies from the next billing date.
`plan` and `subscription` are `null` when there is none.

`next` lists, in order, what happens next. Nonpayment is warnings (past due), then read only, then suspension
(owner decision A3, `BIL-6`):
- **Stripe:** `read_only` after `billing_rules.read_only_after_days` (default 3, never after the pause), then
  `paused_nonpayment` after `pause_after_days` (5; `zella_billing_nonpayment_sweep`), then `person_decides` at 30 days.
  Nothing is cancelled automatically.
- **Other providers:** `read_only` after `payment_grace_days` (7), then `suspended` when `auto_suspend` is on,
  otherwise `person_decides`, after `payment_suspend_after_days` (14).
- **Otherwise:** `renews`, `cancels` (at the period end), `trial_ends`, `first_payment` or `dispute_review`.
- An ended subscription has nothing next. `read_only` is listed only while it is still ahead; once it has started,
  `read_only.active` is true and `read_only.since` says when.

`automatic` says whether the step will happen without a person:
- `read_only` is always `true`: it is worked out from billing data, nothing switches it.
- `false`: it won't, or the switch is off. `null`: the database can't tell (the other providers' suspension runs from
  a scheduled job whose state isn't stored).

Show `false` as "Won't happen automatically while payments are off".

`grace_ends_at` is when the business becomes read only, always the same moment as `read_only.since`. `grace_end_source`
is `computed` (from the rule) or null when the business isn't past due. A grace end the provider recorded on the
subscription stays in `subscription.grace_period_end_at` and never replaces it.

**What read only means (A3, `sql/zella_billing_read_only.sql`):** the business's people can sign in, read and export.
Their writes to customers, appointments, records, tasks, callbacks, quotes, blocked times and knowledge are refused
with `READ_ONLY_NONPAYMENT` (the database error's message; HTTP 400 from PostgREST, `code` `P0001`, hint "This
business is read only until its overdue payment is made."). Turning on an opt-out on a customer (`do_not_call`,
`do_not_sms`, `do_not_email`, `do_not_contact`, email suppression) is always recorded. The AI receptionist and other
server paths keep writing, so read only itself doesn't stop calls. A business paused for nonpayment
(`paused_nonpayment`) is read only as well, and its service may be paused, so the billing card's Read only fact says
only what members can do and never promises that calls are answered. Zella Voice admins are not blocked. Paying ends
it at once. The business app should show, for `READ_ONLY_NONPAYMENT`: "Your account is read only until the overdue
payment is made. Nothing was saved. Pay in Settings, Billing." A read for the business app's own banner isn't built
yet (follow-up).

`plan_change` is the open change, or `null`: `{ id, direction, status, from_version, to_version, created_at,
preview_expires_at, reason }`.

There is never card data, a Stripe id or metadata in the answer (`NN-9`).

### `plan_change_start` (billing.manage)

This is the existing `zella_admin_plan_change_start`, behind its switch (`payments_live`) and permission.

Request:
```json
{ "action": "plan_change_start", "businessId": "<uuid>", "planId": "<a saved business_plans version of this business>",
  "reason": "More minutes needed", "key": "<uuid, new per dialog, reused on retry>" }
```

Answer while payments are off (a dry run, recorded as `billing.plan_change_dry_run`; `ARC-8`):
`{ "status": "dry_run", "payments_live": false, "change_id": null, "to_version": 2, "repeated": false }`.
Say "Recorded as a dry run. Payments are off, so nothing changed at Stripe."

Answer while payments are on:
`{ "status": "started", "payments_live": true, "change_id": "<uuid>", "direction": "up", "change_status": "preparing", "to_version": 2, "repeated": false }`.
- An upgrade then waits for the owner to confirm Stripe's amount.
- A downgrade is scheduled for the period end.
- Say "Started", never "Changed".

The same `key` returns the first answer with `repeated: true`. The same key sent for another plan version is
refused with `KEY_REUSED`.

Refusals:

| Code | HTTP | Meaning |
|---|---|---|
| `KEY_REUSED` | 409 | The key was used for another change. |
| `NO_ACTIVE_SUBSCRIPTION` | 409 | No active Stripe subscription. |
| `INVALID_INPUT` | 400 | The version is the current one, or unknown. |
| `INTERVAL_CHANGE_NOT_BUILT` | 409 | Monthly to yearly, or the other way, isn't built. |
| `SAME_PRICE` | 409 | The new version has the same price. |
| `DOWNGRADE_SCHEDULED` | 409 | A downgrade is already scheduled. |
| `NO_STRIPE_PRODUCT` | 409 | The business has no Stripe product. |
| `IDEMPOTENCY_CONFLICT` | 409 | A different request is already queued. |

A new plan version is saved first with the existing `zella_admin_plan_save` (Plan & pricing). Prices are the owner's
(`BIL-1`).

**Where `planId` comes from:** the existing read `zella_admin_plan_get(business)` (billing.view; the edge reads it as
today). Each entry of its `versions` now carries `id`, after `sql/zella_admin_plan_version_ids.sql`:
`{ "id": "<uuid>", "version": 2, "tier": "base", "price_cents": 59900, "billing_interval": "monthly", "saved_at": "<ts>" }`.
Only `id` is new; the ids are only that business's own versions. Until that file is applied the field is missing:
treat a version without `id` as "can't be chosen yet" and say the database update is needed.

## 4. Closed days

One rule, `zella_closure_check`, covers both the business app and the admin. Dates are in the business's own time
zone (`DB-10`).

### `closures_list` (businesses.view)

Request: `{ "action": "closures_list", "businessId": "<uuid>", "page": 0 }`

Answer:
```json
{ "available": true, "business_id": "<uuid>", "timezone": "America/Chicago", "today": "2026-12-01",
  "total": 3, "page": 0, "size": 50,
  "rows": [ { "id", "starts_on": "2026-12-24", "ends_on": "2026-12-26", "label": "Holidays", "opens": null, "closes": null, "created_at" } ] }
```
The rows are closed days not yet over, earliest first, 50 a page. `opens` and `closes` (`"10:00:00"`) mean special
hours on those days; when both are `null` the business is closed all day. Show the dates as calendar days in
`timezone`.

### `closure_add` (businesses.manage)

Request:
```json
{ "action": "closure_add", "businessId": "<uuid>", "startsOn": "2026-12-24", "endsOn": "<optional, YYYY-MM-DD; default startsOn>",
  "label": "<optional, 80; default Closed>", "opens": "<optional HH:MM>", "closes": "<optional HH:MM>",
  "reason": "Owner called to close for the holidays" }
```

Answer: `{ "id", "business_id", "starts_on", "ends_on", "label", "opens", "closes" }`

Refusals:

| Code | HTTP | Meaning |
|---|---|---|
| `IN_THE_PAST` | 400 | The first day is before the business's today. |
| `BAD_DATES` | 400 | The last day is before the first, or they are more than 366 days apart. |
| `BAD_HOURS` | 400 | Special hours need both times, closing after opening. |
| `OVERLAPS` | 409 | A day is already covered by another closed day of this business. |
| `BUSINESS_CLOSED` | 409 | The business is cancelled. |
| `BAD_TIMEZONE` | 409 | The business's time zone is invalid. |

A retry after a lost answer gets `OVERLAPS`. Reload the list to see whether the first one was saved.

### `closure_remove` (businesses.manage)

Request: `{ "action": "closure_remove", "businessId": "<uuid>", "closureId": "<uuid>", "reason": "Owner reopened" }`

Answer: `{ "id", "business_id", "removed": true }`.

A closed day of another business answers `NOT_FOUND`, and so does one that is already removed.

**Business app change:** the business app's own add (`zella_add_business_closure`) now refuses overlaps and uses the
business's today. `web/src/BusinessHours.jsx` needs words for `OVERLAPS`, for example "These days overlap a closed
day you already have."

## Audit rows written by the database

| Action | When | Data |
|---|---|---|
| `telephony.number_assigned` | add or edit | `old_data`: the number before, or null. `new_data`: after, plus `reason`. |
| `telephony.number_transferred` | move between businesses (three rows) | The business it left: `old_data` its number before, `new_data` `{ e164, moved: "out" }`. The business it joined: `new_data` the number after, plus `moved: "in"`. Neither holds the other business's id or any reason, because members read their business's rows. A platform-only row (`business_id` null) holds the full record: `old_data` before, `new_data` after plus `reason` and `transfer_reason`. |
| `member.role_changed` | role change | `old_data` `{ role }`. `new_data` `{ role, member, reason, by }`. |
| `staff_invited` | invitation written | `{ email, role, reason, by: "platform_admin" }` |
| `staff_invitation.sent` | email sent | `{ email, role, existing_account, by }` |
| `staff_invitation.resend_requested` | staff invitation reopened by a platform admin | `old_data` `{ status }`. `new_data` `{ status, email, role, reason, by: "platform_admin" }`. |
| `invitation_revoked` | staff invitation canceled by a platform admin | `old_data` `{ status }`. `new_data` `{ status: "revoked", email, role, reason, by: "platform_admin" }`. |
| `telephony.number_order_expired` | a release request expired (the job; no person) | `old_data` `{ status: "requested" }`. `new_data` `{ status: "cancelled", kind, e164, reason, after_days: 7 }`. |
| `telephony.number_order_approved_cancelled` | an approved order canceled before its claim | `old_data` `{ status, decided_by, decision_reason }`. `new_data` `{ status: "cancelled", reason, kind, e164 }`. |
| `billing.plan_change_dry_run` | switch off | `{ to_plan_id, to_version, reason, answer }`. `entity_id` is the request key. |
| `billing.plan_change_requested` | switch on | the same, plus `change_id`. `billing.plan_change_started` is still written by the start itself. |
| `business.closure_added` | closed day added | `{ starts_on, ends_on, label, opens, closes, reason, by }` |
| `business.closure_removed` | closed day removed | `old_data`: what was removed. `new_data` `{ reason, by }`. |

## Deploy order (each step needs the owner's approval)

1. Apply `sql/zella_admin_numbers.sql`, `zella_admin_members.sql`, `zella_admin_billing_state.sql` and
   `zella_admin_closures.sql`. They don't depend on each other.
   `zella_billing_read_only.sql` goes before `zella_admin_billing_state.sql` (it needs it; roll back in reverse).
   Then `zella_number_order_requests_off.sql` (roll it back before `zella_number_orders_rollback.sql`).
   Then `zella_stripe_plan_guard.sql`, **required**: the new web app reads `stripe_managed` from it, and without it
   Plan and pricing is read only and a new business can't save a plan (`docs/SCHEMA_STATUS.md`). Then
   `zella_admin_plan_version_ids.sql`, after the guard. Roll back in reverse: `zella_admin_plan_version_ids` first,
   then the guard.
   Then `zella_admin_staff_invite_manage.sql`, `zella_number_order_cancel_approved.sql` and
   `zella_number_release_expiry.sql` (owner decisions of 3 Dec 2026). They don't depend on each other. The expiry job
   is created switched off.
2. Deploy `owner-provision-business` and `staff-invite` together, **before** `zella_invite_emails_switch.sql` is
   applied. They share `staff-invite/deps.ts`. Until the migration lands, both new senders find no
   `zella_invite_email_gate` and fail closed: the invitation is saved, the answer is `NOT_INSTALLED`, and no email is
   sent (`staff-invite/deps_test.ts` and `logic_test.ts` test this for both modes). This is the control for the
   cutover: from the moment the new versions serve, no sender can email without asking the gate. Until then the
   previous `staff-invite` is still serving and sends invitation emails exactly as production does today; that is
   the window, and it ends when the deploy finishes, not when the migration is applied. Wait until the deploy has
   finished and requests already in flight on the previous version have had time to end (a minute is plenty for a
   function that times out at the platform limit), then go on.
   While this step's functions run without the migration, team invitations are saved without an email, in the
   business app too. Keep the gap short.
3. Apply `zella_invite_emails_switch.sql` (`zella_invite_email_gate` and the `auth_invite_emails_live` setting, added
   as off). From then on the senders record a dry run instead of `NOT_INSTALLED`, and still send nothing. Leave
   `auth_invite_emails_live` off.
4. Deploy the web app with the new screens (after the plan guard in step 1).
5. Separate owner decisions, each its own approval, not part of this deploy: switch `auth_invite_emails_live` on
   (Settings, Email, Invitation emails, owner only, audited as `platform.setting_updated`), and switch the
   `zella_number_release_expiry` job on (`cron.alter_job(job_id, active := true)`).

Rolling back the senders: deploying the previous `staff-invite` again gives back a sender that never asks the switch,
so it sends whatever `auth_invite_emails_live` says. Roll the senders back only together with
`zella_invite_emails_switch_rollback.sql`, and say so when the rollback is approved (owner note).

Rollbacks: `sql/rollback/zella_admin_*_rollback.sql`. Roll the edge function back with the numbers rollback:
without the function, `number_assign` answers `NOT_INSTALLED`.

## Control map updates

`docs/admin/CONTROL_MAP.md` is on `claude/nice-cannon-7c0lcu` and not on this branch. When the branches meet, change:

| Area | Change to |
|---|---|
| Voice & numbers | ⚠️ Assign moves a number between businesses only with a transfer reason (audit risk #1 closed once applied). Plan limits are shown as used of limit. The add-on price (G8) is still the owner's decision. |
| Businesses, People | ✅ Change a member's role. ✅ Invite a staff login. Ownership transfer (G4) is still missing; a Zella Voice owner can add a second owner and then move the first. |
| Billing | ✅ Subscription state and next steps on the business page (B1). ⚠️ Plan change through Stripe: wired, records a dry run while payments are off. |
| Businesses, hours | ✅ Closed days on the business's request (R1). |

## Screens (branch `claude/business-manage-ui`)

The business page builds on this contract: `web/src/business/NumbersManage.jsx` (Phone tab), `PeopleManage.jsx`
(People tab), `BillingState.jsx` (top of Billing) and `ClosedDaysCard.jsx` (AI receptionist tab, under the hours).
Shared: `manage.js` (words and rules, tested in `web/tests/businessManage.test.mjs`), `useManageRead.js` and
`ManageParts.jsx`. An older server's `Unknown action` and `{ "available": false }` both show as not available yet,
never as an error or a 0.

**Open gap:** `plan_change_start` needs a plan version's `id`, but no read sends one: `zella_admin_plan_get` lists
`versions` without `id`, and `billing_state` sends only the id of the version in effect. Change plan lists the saved
versions and offers only those with an `id`, so today it says a version can't be chosen yet and sends nothing. Adding
`id` to `zella_admin_plan_get`'s `versions` closes it.
