## What this is

Admin redesign, page 5: **Plans and offers**. It is stacked on the Verification desk PR (`claude/admin-verification-desk`).

Five agents worked on it at once: UX and content, dashboard design, owner controls, backend and builder. The lead reviewed, merged and tested their work.

## Screens

- **One page, "Plans and offers":** a Plans area and an Offers area, each with its own list and detail desk. The `/plans` and `/offers` addresses still work.
- **One money formatter,** `web/src/lib/money.js`, used by both pages, PlanStep and the CSV. It works from integer minor units with each currency's own digits.
  - Fixed: a ¥30,000 price showed as ¥300.
  - A missing amount says "Not set", never $0.
- **Plans:**
  - Businesses show their plan, version and status, including suspended and canceled ones.
  - The setup fee and currency show everywhere.
  - Locations are hidden (E8).
  - Each BIL-8 limit a plan lacks says "Not built yet".
  - A business with no saved plan says "No plan saved, so no limit is enforced".
  - The payments note says on or off only when the server said so.
- **Offers:**
  - A new offer opens empty; nothing is prefilled (BIZ-7).
  - Creating, approving and applying an offer is owner only. Approve is hidden from the person who submitted the offer.
  - "Mark reversed" uses a house dialog with a reason and a second confirmation, and says it records a reversal by hand, never "refunded".
  - Reports say there's nothing to report while payments are off, never $0.00.
  - `OWNER_ONLY` and "one discount a year" refusals are explained in words.
- **Fixes from the reviews:**
  - no table cut off;
  - thousands separators;
  - Offers usable on phones;
  - screen readers hear which chip and tab is selected;
  - one error with Try again;
  - no `window.prompt`;
  - a phone focus bug fixed.

## Backend (built, not applied)

- `sql/zella_admin_plans_page.sql`: `zella_admin_plans_page` and `zella_admin_offers_page` (billing.view plus MFA), with exact totals, never loading every business. Edge actions `plans_page` and `offers_page`.
- `sql/zella_plan_limits_closed.sql`: seats, numbers and languages come from the business's own saved plan whether or not a subscription exists (it used to fail open, against SEC-9). With no saved plan, no plan-based limit applies (BIL-8), and languages fall back to English and Spanish (E2). New read `zella_plan_limit_state`.
- `sql/zella_offers_owner_only.sql`: only a Zella Voice owner saves, submits, approves, rejects, resumes or applies an offer. Billing admins can still pause, end or archive one, so anyone can stop it quickly. One discount a year (REQ-BIL-27) is a database check.

## Tests

- **Database:**
  - `tests/admin_plans_page` 68;
  - `tests/plan_limits_closed` 38;
  - `tests/offers_owner_only` 30;
  - `scale.sh` 1.4 to 29 ms at 1,000 businesses.
- **Edge:** deno 243 of 243, `check.sh` 20 of 20.
- **Web:** 595 of 595, including `plansDesk.test.mjs` (32). `npm run lint` passes with 274 warnings, the same as before. The build passes.
- **Browser:** 148 of 148 checks with today's reads, and 148 of 148 with the new actions, using filled fake data (1,240 businesses, a JPY plan, a setup fee, a $0 plan and long names). Every save was refused, so nothing was written.

## Owner decisions needed

- **Values only the owner sets (BIZ-7):**
  - the contact ceiling (COM-4; the rulebook's defaults are 2, 1 and 1);
  - add-on prices (G8);
  - monthly AI caps (CST-2);
  - the highest monthly spending cap.
- **Requiring a plan:** once plans roll out, should every business be required to have one?
- **Offer stops:** billing admins keep pause, end and archive on offers.
- **Listed in `docs/admin/PLANS_BACKEND_MAP.md` under "Needs the owner":**
  - money stored as dollar decimals (`payments.amount`, shared plan prices, voice cost per minute);
  - MRR counting business plans as $0;
  - PlanStep read-only until `zella_stripe_plan_guard.sql` is applied;
  - `plan_save` writing from the edge with the audit row outside the transaction.
- **Self-approval:** the database still lets the submitter approve their own offer when no other owner is active. The page hides Approve from them.

## Not built yet

- an admin read for the 80% and 100% events;
- a platform billing rules screen;
- the server-search picker for "Apply to a business";
- Pause and Archive confirmations;
- usage columns on the plans list;
- the setup fee in the saved-versions reader.

## Production

Nothing was applied, deployed or sent to Stripe.

## Rollback

Revert this PR. Each SQL file has an exact rollback in `sql/rollback/`.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
