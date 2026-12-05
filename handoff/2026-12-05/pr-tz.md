## What this is

Two owner decisions from 1 Dec 2026:

1. **Each business chooses its reminder times.** This replaces the fixed schedule in `COM-15`.
2. **Zella Voice works correctly across time zones,** including customers in a different zone from the business and daylight-saving days (`DB-10`).

The PR is stacked on `claude/admin-verification-desk`. All database changes are built, not applied.

## Audit

`docs/admin/TIMEZONE_AUDIT.md` gives `file:line` for each issue. The worst ones in the live code:

- **Reminders can go out at night.** There's no 07:00 to 21:00 window when a reminder is planned (`sql/baseline/05_functions_3.sql:3700`) or when it is claimed for sending (`sql/zella_caller_verification.sql:779`).
- **"1 day before" is 24 real hours,** so it lands an hour off on daylight-saving days.
- **Callbacks and follow-ups always use 09:00 to 19:00** in the business's time zone (`05_functions_3.sql:182`).
- **The UTC date is used as "today"** for closures, dashboard numbers, consents, spam weeks and usage months.
- **`businesses.timezone` is nullable** and has no check.

## What's built

- `sql/zella_customer_timezone.sql`:
  - an optional `customers.timezone`, checked against real zone names (`BAD_TIMEZONE`), with no rewrite of existing customers;
  - `zella_recipient_timezone()`: the customer's zone, else the business's.
- `sql/zella_reminder_times.sql`:
  - **Times:** business choice, then industry default, then the platform default.
  - **The window:** always 07:00 to 21:00 in the recipient's local time, moved earlier when needed, never past the appointment.
  - **Daylight saving:** "N days before" keeps the clock time.
  - **No duplicates:** a database check allows at most 3 times, each 15 minutes to 7 days before.
  - **Recalculation:** reminders are recalculated when a time zone changes.
  - **At sending:** the window is checked again when the reminder is claimed.
- Each file has an md5 version guard, is safe to run twice, has an exact rollback and a `SCHEMA_STATUS` row marked "built, not applied".

## Tests

- `tests/timezones/run.sh`: 88 of 88 checks pass, on an isolated database.
  - It covers all 7 US time zones, a customer in another zone, both daylight-saving days, the window, appointments under 1 hour away, reschedules, cancels, cross-business access and the viewer role.
  - Against today's code (`BEFORE=1`), 62 of 80 behavior checks fail.
- The rollbacks restore all three replaced functions exactly (md5 checked).

## Owner decisions needed

- **The rule change:** the proposed `COM-15` wording is in `docs/admin/RULE_PROPOSALS.md`. Only the owner changes the rulebook.
- **Reminder settings:**
  - a maximum of 3 reminder times (the wizard allows 7 today; the screen must cap at 3 before this is applied);
  - whether 15 and 30 minutes stay allowed;
  - whether a reminder moved out of the night goes at 20:00 or 20:59.
- **When this is applied:** recalculate reminders that are already waiting?
- **Usage months** for businesses without a subscription: UTC or the business's own month?
- **Area-code inference** for a customer's time zone: which data source? It's a proposal only.

## Production

Nothing was applied or deployed. I haven't checked whether reminder texts are live in production.

## Rollback

Revert this PR. Each SQL file has its own rollback in `sql/rollback/`.

## Update: owner decisions T1 to T5 (approved 1 Dec 2026, docs/admin/OWNER_DECISIONS.md)

- **T1:** at most 3 reminder times.
  - The setup wizard and the automations settings disable further choices, with the words "Up to 3 reminder times".
  - The edge save refuses a 4th ("Choose up to 3 reminder times").
- **T2:** 15 and 30 minutes stay.
- **T3:** a reminder moved out of the night goes at 20:00.
- **T4:** the reminder migration recalculates the reminders already waiting, and only those that differ from the new plan; a second apply changes nothing. `tests/timezones/run.sh`: 94 of 94.
- **T5:** new `sql/zella_usage_month.sql`: usage months use the business's own month in its time zone. `tests/usage_month/run.sh`: 18 of 18; against today's code, 11 of 11 behavior checks fail.
  - Still on the UTC month, outside T5: the auto-reload count, the call gate and the AI caps.
- **Checks:** web 560 of 560, lint 274 (baseline), build ok, deno 236 of 236.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
