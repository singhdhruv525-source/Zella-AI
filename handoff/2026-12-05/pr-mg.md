## What this is

**Run a business after setup.** These are the controls the owner audit marked Must. They are built on the business page, with their backend, so the Zella Voice owner can manage a business after setup.

The PR is stacked on the Verification desk PR (`claude/admin-verification-desk`). Backend and screens were built by two agents and reviewed and merged by the lead.

| Control | Screen | Backend (all built, not applied) |
|---|---|---|
| **Numbers** | Phone: "N of M numbers on the plan". "Add a number" is a request that a Zella Voice owner approves. Moving a number from another business is a separate flow that needs a written reason. | `sql/zella_admin_numbers.sql`: a limits read; a guarded `number_assign` (a transfer reason, the plan limit and an audit row for both businesses); a trigger `zella_number_move_guard` that refuses any other write moving a number |
| **People** | People: change a role (expected role sent, STALE refused; confirm first; the last owner can't be removed) and invite a staff member, with "N of M seats" | `sql/zella_admin_members.sql`; the staff invite email now has a platform admin mode (`staff-invite/deps.ts`), and the business app's path is unchanged |
| **Plan and billing** | Billing: plan, status, period, renewal, grace end and what happens next. Change plan uses an idempotency key; while payments are off it records a dry run and says so | `sql/zella_admin_billing_state.sql`, `sql/zella_admin_plan_version_ids.sql` (version ids in `zella_admin_plan_get`) |
| **Closed days** | Hours: list, add and remove closed days in the business's time zone, each with a reason | `sql/zella_admin_closures.sql`: one shared rule, `zella_closure_check`, now also used by the business app |

A card whose action the server doesn't know yet says "Not available on this server yet", never an error or a 0.

**Removed:** the old "Add a number" button that went to the manual assign (audit risk #1).

## Tests

- **Database:** all on isolated databases.
  - `tests/admin_numbers`: 44
  - `tests/admin_members`: 54
  - `tests/admin_billing_state`: 46
  - `tests/admin_closures`: 51
  - `tests/admin_plan_versions`: 16
  - `tests/security/run.sh`: 58, all passed
  - Each suite failed before its migration existed. Rollback and re-apply were checked in each one.
- **Edge:** `owner-provision-business` 247 of 247, `staff-invite` 21 of 21, and `check.sh` 20 of 20.
- **Web:** 579 of 579, including 17 new tests in `businessManage.test.mjs` that failed first. `npm run lint` passes with 274 warnings, the same as before. The build passes.
- **Browser:** 48 of 48 checks at 1440 and 375 px.
  - The real stand-in shows the "not available yet" states.
  - The ready, refused and success states were checked with faked answers in the browser. Nothing was written to the database.

## Owner decisions needed

- **Deploy order:**
  1. The four migrations, then the plan guard, then `zella_admin_plan_version_ids.sql`.
  2. Then `owner-provision-business` and `staff-invite`, deployed together.
  3. Then this web app.
- **Closed days in the business app:** overlapping closed days are now refused there too, and "past" uses the business's time zone.
- **Read-only stage:** `BIL-6` lists a read-only stage for nonpayment, but none is built.
- **Number requests while ordering is off:** record them, or refuse them as today?
- **Invitation expiry:** the 14-day expiry is now set in two functions (Audit §2 #9).
- **The word BUY:** it only confirms a request. The purchase happens later, in `number_order_decide`, when a second person who is an owner approves it. Keep BUY, or use a word like REQUEST?
- **Still open:** the add-on number price (G8), ownership transfer (G4) and Locations.

## Production

Nothing was applied, deployed or sent to a real provider.

## Rollback

Revert this PR. Each SQL file has an exact rollback in `sql/rollback/`.

## Update: owner decisions A1, A3, A4 (approved 1 Dec 2026)

- **A1:** a number request is confirmed by typing REQUEST, not BUY, on the business page and in provider orders. The purchase is still confirmed by a second owner typing the number.
- **A4:** a request made while ordering is off is recorded, and the screen says nothing is ordered until ordering is on and a second owner approves. `sql/zella_number_order_requests_off.sql`, `tests/number_orders_off`: 17.
- **A3:** the read-only stage for nonpayment (`BIL-6`), in `sql/zella_billing_read_only.sql`.
  - It is worked out from billing data only, and paying ends it at once.
  - **Refused:** members' writes to customers, appointments, CRM records, tasks, callbacks, quotes, blocked times and knowledge.
  - **Never refused:** the AI receptionist, webhooks, workers, customer links, Zella Voice admins and opt-outs.
  - `tests/billing_read_only`: 46.
  - Billing shows it as a step and a fact.
  - **Follow-ups:** the business app's banner read, and guarding the remaining tables.
- **Before applying A3:** a business whose stored subscription is already past due becomes read only at once. The migration header has the query that counts them.
- **Checks after merging the stack fixes:** web 583 of 583, lint ok, deno 250 of 250.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
