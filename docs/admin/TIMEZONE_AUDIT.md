# Time zone audit (1 Dec 2026)

Owner decisions of 1 Dec 2026: (1) reminder times are chosen by each business, inside the safe limits of `COM-15`;
(2) Zella Voice must work correctly across US time zones, for customers in a different zone from the business, and
across daylight-saving changes (`DB-10`).

**Method.** Read only. Production's database was rebuilt on the isolated test server (`tests/lib/build_live.sh`,
which `tests/lib/live_check.sh` proves equal to production's fingerprint of 30 Nov 2026), every one of its 1,204
`public` functions was dumped, and each finding below was traced back to the file that defines the live version
(`sql/baseline/` or the last file of `sql/MANIFEST` that replaces it). The n8n sources (`n8n/src/`), the edge functions
(`web/supabase/functions/`) and the web app (`web/src/`, read only) were searched for time zone handling. The
database server and every Supabase session run in **UTC** (`show timezone` = `Etc/UTC`), so `current_date`,
`now()::date` and `date_trunc('day'|'week'|'month', now())` mean the UTC day, week or month.

Fixed on this branch (built, not applied): items marked **fixed**. Everything else is a finding for a later change.

## 1. Reminder hours: was the business's choice honored?

| Where | What happens |
|---|---|
| `web/src/wizard/AutomationsStep.jsx:111` | The setup wizard keeps the chosen times in `appointment_reminder.settings.hours_before` (chips 48, 24, 4, 2, 1, 0.5, 0.25 hours; any number of them). |
| `web/supabase/functions/owner-provision-business/index.ts:145-147` | The edge function keeps up to 7 of those values and writes them to `automations.trigger_config.hours_before` (service role, so no database check runs). |
| `sql/baseline/05_functions_2.sql:1085` | `zella_clean_automation_config` (the RPC path, `zella_set_automation`) accepts only 0.25, 0.5, 1, 2, 4, 24, 48 and no empty list; the edge path above bypasses it. |
| `sql/baseline/05_functions_3.sql:3697-3700` | `zella_replace_reminders` (every booking, move and re-confirmation) reads `trigger_config.hours_before` and queues one reminder per value at `start_time - hours`. |
| `sql/zella_message_settings_fix.sql:87-90` | `zella_resync_reminders` (the reminder automation changed) does the same. |

**Answer: honored, but not kept safe.** Proven by `BEFORE=1 tests/timezones/run.sh` (18 of the 80 behavior checks
pass on production's state, 62 fail; with this branch all 94 checks pass). On production today:

1. **No 07:00-21:00 window at all (breaks `COM-3`, `COM-15`).** `sql/baseline/05_functions_3.sql:3700-3702`: the due
   time is `start_time - hours`, whatever the hour. A business that chose 4 hours gets its 9:00 customers texted at
   5:00; 2 hours before an 8:00 visit is 6:00. Seen in the test: `4@2027-01-14 04:00, 2@2027-01-14 06:00`. **Fixed.**
2. **Nothing checks the times when the sender claims a reminder.** `sql/zella_caller_verification.sql:779` claims every
   due reminder; a worker that was down overnight sends the backlog at 3:00. **Fixed** (claim-time check).
3. **"1 day before" is 24 real hours.** `sql/baseline/05_functions_3.sql:3700` uses `make_interval(secs => h * 3600)`.
   For a 10:00 visit on the spring-forward day the reminder lands at 9:00 the day before; on the fall-back day at
   11:00 (`DB-10`). **Fixed** (whole days keep the wall-clock time in the business's zone).
4. **The fallback is a flat 24 hours**, not the industry's default nor the `COM-15` / REQ-MSG-30 schedule
   (`sql/baseline/05_functions_3.sql:3698`, `sql/zella_message_settings_fix.sql:88`), against `ARC-6`. **Fixed.**
5. **No database check on the chosen times** (`NN-6`): the edge path stores anything the code filter lets through.
   **Fixed** (trigger `zella_reminder_hours_check`; see section 5 for the maximum).
6. **Two times can land on the same moment** once a window moves them; nothing dedupes by time (the unique index
   `appointment_reminders_one_live_idx` is per offset). **Fixed.**
7. **Duplicate logic** (`ARC-7`): the reminder loop is copied in `zella_replace_reminders` and
   `zella_resync_reminders`. **Fixed** (one `zella_schedule_reminders`).
8. Neither a business's nor a customer's time zone change re-plans waiting reminders
   (`sql/baseline/05_functions_4.sql:710`, `zella_save_business_profile`). **Fixed** (two triggers).

## 2. Where a time zone is stored

| Item | file:line | Finding |
|---|---|---|
| Business | `sql/baseline/01_tables.sql:398` | `businesses.timezone text default 'America/New_York'`, **nullable, no check**. `zella_save_business_profile` checks it against `pg_timezone_names` (`sql/baseline/05_functions_4.sql:691`), but `zella_create_business_draft` does not (`sql/baseline/05_functions_2.sql:1379`; the edge function checks first, `web/supabase/functions/owner-provision-business/index.ts:545`). An unknown name would make every `at time zone` raise. Proposal: a `NOT VALID` check trigger like `zella_customer_timezone_check`. |
| Appointment | `sql/baseline/01_tables.sql:138` | `appointments.timezone` (copied from the business at booking, `sql/zella_tables.sql:613`; free text through `create_appointment`, `sql/baseline/05_functions_1.sql:91`). Nothing reads it for scheduling; it can disagree with the business after a move. Leave as a label; the business's zone is authoritative (REQ-MSG-30). |
| Customer | none before this branch | **Added**: `customers.timezone` (optional), `sql/zella_customer_timezone.sql`. |
| Location | none | `TEN-14` and REQ-LOC-02/07 need a per-location zone; there is no `locations` table yet. Every zone below is the business's. |
| Offers, alert rules | `sql/baseline/01_tables.sql:1233` (`offers.timezone`), `platform_alert_rules.quiet_tz` | Both validated against `pg_timezone_names`; correct. |

## 3. Where a time zone is used, and what is wrong

### Opening hours and closures
- `zella_business_open` (`sql/baseline/05_functions_1.sql:4231`, `:4252`): local day and time in the business's
  zone, correct across DST. Overnight hours (closes before opens, e.g. 18:00-02:00) can't be expressed:
  `v_t >= h.opens and v_t < h.closes` is never true for them.
- `zella_available_slots` (`sql/baseline/05_functions_1.sql:3606`): steps in UTC, checks each slot in local time;
  correct across DST for whole-hour zones (all US zones).
- **UTC day instead of the business's day:** `zella_add_business_closure` refuses a closure that ended before UTC
  yesterday (`sql/zella_review_sql_fixes.sql:1056`); `zella_brain_context` gives the receptionist closures from the
  UTC date (`sql/baseline/05_functions_1.sql:3745`), so from 19:00 EST (00:00 UTC) a closure that ends today
  disappears from the prompt; `zella_business_settings` lists closures from UTC yesterday
  (`sql/baseline/05_functions_1.sql:4369`). Fix: compare with `(now() at time zone <business tz>)::date`.

### Contact hours (`COM-3`)
- `zella_next_call_time` (`sql/baseline/05_functions_3.sql:182`) is the only window: **09:00-19:00 in the business's
  zone**, for every kind. It is declared `IMMUTABLE` (`:185`) although its answer depends on the time zone database.
- Callbacks `zella_claim_callbacks` (`sql/baseline/05_functions_2.sql:501`), lead and follow-up calls
  `zella_claim_followup_calls` (`:571`), follow-up tasks `zella_claim_followup_tasks` (`:694`), follow-up texts
  `zella_claim_followup_texts_base` (`:781`), `zella_create_callback` (`:1466`), callback retries and the after-call
  text `zella_record_callback_attempt` (`sql/baseline/05_functions_3.sql:3055`, `:3080`), waitlist offers
  `zella_offer_slot` (`:1082`), post-visit follow-ups `zella_appointment_after` (`sql/baseline/05_functions_1.sql:3153`):
  - **calls use 09:00-19:00, not the business's opening hours** (`COM-3`: opening hours; 24/7 businesses 08:00-21:00);
  - **all use the business's zone, never the recipient's** (`COM-3`: the recipient's when known). With
    `zella_recipient_timezone` built here, each claim can switch to it; not changed here (one change at a time).
  - Waitlist offers within 24 h should go immediately (`COM-3`); they wait for 09:00.
- Missed-call text: queued through `zella_create_callback` (`sql/baseline/05_functions_1.sql:4958`); `COM-3` says
  "immediately"; its due time goes through the same 09:00-19:00 window.

### Reminders
See section 1. Reminder texts and emails print the visit's date and time in the **business's** zone without naming it
(`n8n/src/sms-plan.js:11-15`, `n8n/src/email-plan.js:11-15`, `n8n/src/sms-task-plan.js:51-57`,
`n8n/src/call-plan.js:23-27`). Right for an in-person visit, but a customer in another zone reads "2:00 PM" as their
own time. Proposal: add the zone abbreviation ("2:00 PM PST") when the customer's zone is known and differs. Not changed
(the claim payload would need the customer's zone; n8n changes need their own review).

### "Today", reports and dashboards
- Correct (business's zone): `zella_today_operations` (`sql/zella_review_sql_fixes.sql:1262-1263`, 23 or 25 hour days),
  `zella_report_build` (`sql/zella_report_schedules.sql:79`, `:83`), `zella_report_next_run` (`:63`),
  `zella_run_daily_reports` (`:114`), the admin "calls today in each business's own day".
- Inconsistent fallback: `zella_today_operations` falls back to `'UTC'` (`sql/zella_review_sql_fixes.sql:1260`), every
  other function to `'America/New_York'`.
- **UTC day:** `zella_check_kpis` (`sql/baseline/05_functions_2.sql:35`) compares "yesterday" with the 7 days before
  in UTC days: a West Coast business's evening calls count toward the next day.
- **UTC week:** `zella_spam_reports_due` (`sql/baseline/05_functions_4.sql:2503`) and `zella_spam_save_report`
  (`:2553`): the week starts Monday 00:00 UTC (Sunday 19:00 EST); the report is due Monday 08:00 UTC (3:00 EST).
- A report hour that doesn't exist on the spring-forward day (02:00) runs at 03:00; one that exists twice on fall-back
  day runs once. Acceptable.
- Web app (read only, frontend lead's area): `web/src/BusinessPeople.jsx:15` uses the browser's UTC date
  (`toISOString().slice(0, 10)`) as "today" for date pickers; `web/src/settings/CallingUsagePanels.jsx:16` and
  `web/src/OffersPage.jsx:1082` format days in UTC. After 19:00 EST "today" is already tomorrow.
- Voice: `web/supabase/functions/voice-rules/orders.ts:54` speaks an order's date in UTC ("December 2" for an order
  placed 20:00 EST on December 1).

### Dates compared with the UTC date
`current_date` (UTC) decides "expired" or "in the past" for: approvals `zella_approval_decide` and
`zella_approval_request` (`sql/zella_record_workflows.sql:272`), workflow due dates `zella_workflow_due`
(`sql/zella_record_workflows.sql:574`), relationships `zella_relationship_in_force` (`sql/zella_relationships.sql:127`)
and consents `zella_consent_record` (`sql/zella_relationships.sql:243`), `zella_people_panel`. Off by one day for
five to ten hours every evening in US zones. Fix: the business's local date.

### Usage periods and billing
- With a subscription, usage periods are the provider's timestamps (`zella_billing_period_bounds`), correct.
- Without one, `zella_business_entitlements` (`sql/baseline/05_functions_1.sql:4007`) and `zella_entitlement_allows`
  use the **UTC calendar month** (**fixed** for the entitlement functions by `sql/zella_usage_month.sql`, owner
  decision T5); so do the auto-reload count (`sql/zella_stripe_packs.sql:151`,
  `sql/zella_call_limits.sql:101`), AI insight caps (`sql/baseline/05_functions_2.sql:443`) and the spam AI cap
  (`sql/baseline/05_functions_4.sql:1767`). A month boundary at 19:00 EST on the last day. Decide whether plan months
  are UTC or the business's month: decided T5, the business's month.

### Retention jobs
`zella_retention_auto_run` (`sql/zella_privacy_retention.sql:128`) and the purge functions measure ages as
`now() - N days` on `timestamptz`: absolute and correct; a day either way doesn't matter for 30-day to 7-year
periods. No change needed.

## 4. Customer time zone: proposal and what was built

`COM-3` and §9.3 say "the recipient's local time zone when known (from their address, area code or a stated
preference), otherwise the business's".

**Built (small and safe; `sql/zella_customer_timezone.sql`):**
- `customers.timezone`, optional, null = unknown. Set by the business's members when the customer says so (or by a
  later import). Additive and nullable; no existing row is written (`DB-5`, `DB-6`); one field with one purpose
  (`PRV-1`). Checked against Postgres's zone list (`BAD_TIMEZONE`). Follows the `customers` table's row security:
  members of that business only, viewers can't write (`tests/timezones/run.sh` covers another business's owner and a
  viewer).
- `zella_recipient_timezone(customer, business)`: the customer's zone, else the business's, else America/New_York.
- Reminders use it now (`sql/zella_reminder_times.sql`); a change re-plans that customer's waiting reminders.

**Proposed, not built:**
1. *Area code.* A platform table `area_code_zones (area_code, timezone, confidence)` with a reviewed source (the NANPA
   list), used only for numbers whose area code lies in one zone (`confidence = 'single'`), and only to **narrow**
   the window: send only when it is inside the window in both the business's and the inferred zone. Mobile numbers
   move with people, so an inferred zone must never widen what the business's zone allows. Needs the owner's choice
   of data source (`VEN-6` if bought) and a test per US zone.
2. *Address.* Infer from `customers.address` state when one state has one zone; same narrowing rule.
3. *Messages.* Name the zone in reminder texts when the customer's differs (section 3, Reminders).
4. *Callbacks and follow-ups.* Switch the claims in section 3 to `zella_recipient_timezone`, with the call window
   from opening hours (`COM-3`), one change at a time.

## 5. Owner decisions (decided 1 Dec 2026, `docs/admin/OWNER_DECISIONS.md` T1-T5) and what is still open

1. **T1, at most 3 reminder times.** Built: the database check (`zella_reminder_hours_check`), the setup wizard and the
   automations screen (`web/src/automationOptions.js`: once 3 are chosen the other chips are disabled, "Up to 3
   reminder times"), and the edge save (`owner-provision-business/reminder_times.ts`: a 4th is refused with "Choose up
   to 3 reminder times", never dropped silently). Tests: `web/src/reminderTimes.test.mjs`,
   `owner-provision-business/reminder_times_test.ts`.
2. **T2, 15 and 30 minutes stay.** Allowed by the check (0.25 to 168 hours) and still offered on every screen.
3. **T3, 20:00.** A reminder moved out of the night goes at 20:00 (`zella_reminder_window`), as built.
4. **T4, recalculate waiting reminders.** Built into `sql/zella_reminder_times.sql` itself (its last block), only where
   the waiting reminders differ from the new plan; a second run changes nothing (tests/timezones/run.sh, T4 checks).
5. **T5, the business's own month.** Built: `sql/zella_usage_month.sql` (`zella_business_month`; the three entitlement
   functions). Tests: `tests/usage_month/run.sh`. The auto-reload count, call gate and AI caps (section 3) still use
   the UTC month; they concern subscription businesses and platform caps and were not part of T5.
6. **Still open: area code inference** (section 4): data source and the narrowing rule.
