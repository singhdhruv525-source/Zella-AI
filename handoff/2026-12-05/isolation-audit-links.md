# TEN-5 audit: links between rows of different businesses

Read-only audit, 5 Dec 2026. No repository file was changed. Nothing touched production or a Supabase tool.
Rules in scope: TEN-1, TEN-5, TEN-10, DB-8, NN-1, REQ-DB-ISO-03, REQ-DB-ISO-08, REQ-DB-ISO-10 (ARCHITECTURE §6.4).

## How it was done

- Source: `origin/main` at `c46518f1` (exported with `git archive` to `scratchpad/zfk/main`). The working branch
  `claude/nice-cannon-7c0lcu` is 1902 commits behind main and has no `tests/lib/build_live.sh`, so main was used.
- Database: `tests/lib/build_live.sh zfk_live` with `ZPG_TEMPLATE=zfk_tpl` on the isolated server
  (socket `/var/lib/postgresql/zella-sec`, port 55433, PostgreSQL 16.15). This is the baseline plus every file in
  `sql/MANIFEST` (production's structure). The copy holds no business rows.
- Catalog queries: every FK, unique key and trigger in `public`; every function body (1204) and its EXECUTE grants.
- Probes: `scratchpad/zfk/probes/*.sql`. Each runs in one transaction with a two-business fixture
  (`probes/fixture.sql`, fake values only) and ends in `rollback`. Output: `probes/results.txt`.
  Afterwards `zfk_live` held 0 businesses, 0 users, 0 callbacks, 0 appointments.
- Working files: `scratchpad/zfk/single_fks.txt` (the 119 FKs), `loose.txt` (177 uuid columns without FK),
  `writers.txt` (writer functions per link), `tguard.txt` (trigger guards per link), `parent_effort.txt`.

## Summary

| Measure | Count |
|---|---|
| FKs between two tenant tables (both have `business_id`) that leave out `business_id` | **119** |
| ...of which a trigger re-checks the business (tenant link guard, child business trigger, record or resource guard) | 32 (31 in effect: `appointments.record_suggested_id` is bypassable, LINK-ISO-5) |
| ...with no database-level check: only the writing functions protect them | 87 |
| Composite FKs between tenant tables that include `business_id` | 2 (`crm_records -> crm_record_types`, `owner_onboarding -> business_plans`) |
| Parent tables referenced by those 119 FKs | 35 |
| ...that have `unique (business_id, id)` today | **0** |
| uuid columns on tenant tables with no FK at all | 177 (about 40 point to tenant rows; the rest are actor or user ids, keys, tokens) |
| Findings | **7 Critical, 5 High, 4 Medium** (16) |

Severity follows the brief: Critical = a signed-in user can create the cross link; High = only a server path with a
forgeable input can; Medium = defense in depth. Each finding also states its real impact, because some Critical
links have little effect today.

## Critical

### LINK-ISO-1 `appointments.table_ids`: a business can make another restaurant's tables look booked
- **Column:** `appointments.table_ids uuid[]`, no FK.
- **Writers:** direct INSERT and UPDATE on `appointments` by any non-viewer member (policy `is_business_member`, all
  columns granted); `zella_table_action` (checked).
- **Gap:** `zella_appointment_conflict_guard` checks tables only when the business is in table mode. `zella_resource_guard`
  checks `resource_ids` and `crew_staff_ids` but not `table_ids`. `zella_tables_free` (used by A's booking guard,
  `zella_pick_tables` and `zella_table_action`) reads `appointments` of every business by `table_ids`.
- **Evidence (P4):** manager of B inserts an appointment in B with A's table id. Result: row saved (`appt_in_b t, table_in_a t`);
  `zella_tables_free(A's table)` changed from `t` to `f` for that hour. A can no longer seat that table.
- **Impact:** NN-1 breach in effect: B changes A's availability. Needs A's table uuid (not guessable, but it leaks
  through any former membership or shared screen).
- **Fix:** in `zella_resource_guard`, refuse any `table_ids` entry that is not a table of `new.business_id`, whatever the
  mode (`TENANT_MISMATCH`, 23514). Add `a.business_id = t.business_id` to `zella_tables_free`. Test: P4 as a failing test.

### LINK-ISO-2 `zella_spam_list_add`: B's spam list cites A's incident
- **Columns:** `spam_incident_events.incident_id -> spam_incidents(id)` (single-column FK), `spam_list_entries.incident_id` (no FK).
- **Writer:** `zella_spam_list_add(p_business_id, ..., p_incident_id)`, signed-in owner, admin or manager. Authorizes
  `p_business_id`, never checks that `p_incident_id` belongs to it.
- **Evidence (P3):** manager of B calls it with A's incident id. `spam_list_entries` row in B with A's incident
  (`t t`); `spam_incident_events` row in B attached to A's incident (`t t`).
- **Impact:** a B row hangs off A's incident. Any read of events by `incident_id` without a business filter would show
  B's action in A's timeline. Also confirms that an A incident id exists (an existence oracle).
- **Fix:** `if p_incident_id is not null and not exists (select 1 from spam_incidents where id = p_incident_id and business_id = p_business_id) then raise exception 'NOT_ALLOWED'`.
  Later: composite FKs on both columns (LINK-ISO-13).

### LINK-ISO-3 Parent `business_id` can be changed: every child link of the moved row crosses businesses
- **Columns:** `customers.business_id` (28 child FKs), `staff_members.business_id` (7), `appointments.business_id` (11).
- **Writers:** direct UPDATE. `authenticated` has UPDATE on `business_id` for all three tables. Policies check
  membership of the old and the new business only. No trigger keeps `business_id` fixed (only `knowledge_items`
  does, and `conversations` / `on_call_shifts` carry their children along).
- **Evidence (P5):** a staff member of both A and B moves A's customer to B. A's appointment stays in A and now
  points to B's customer (`appt_in_a t, customer_in_b t`).
- **Impact:** needs a person who is a member of both businesses (a common case for agencies and owners with two
  businesses). The customer's history in A (calls, texts, consents, charges) stays in A but points to a row in B,
  and opt-out rows in A no longer match the customer (NN-8 risk).
- **Fix:** a BEFORE UPDATE trigger on each tenant parent that refuses `new.business_id is distinct from old.business_id`
  (or revoke UPDATE on the `business_id` column). Composite FKs (LINK-ISO-13) would also refuse it with
  ON UPDATE NO ACTION. Test: P5.

### LINK-ISO-4 `blocked_times.connection_id`: B's time block names A's calendar connection
- **Column:** `blocked_times.connection_id`, no FK.
- **Writer:** direct INSERT and UPDATE on `blocked_times` by members (all columns granted).
- **Evidence (P6):** manager of B inserts a block in B with A's connection id (`t t`).
- **Impact:** small. `zella_calendar_disconnect`, `zella_replace_calendar_busy` and `zella_calendar_connect_provider`
  delete `blocked_times where connection_id = <A's connection>` without a business filter, so A's calendar refresh
  deletes B's row. No A data is read or changed.
- **Fix:** guard trigger (connection belongs to `new.business_id`), add `and business_id = c.business_id` to the three
  deletes, then a composite FK to `calendar_connections (business_id, id)`.

### LINK-ISO-5 `appointments.record_suggested_id`: B's appointment suggests A's record
- **Column:** `appointments.record_suggested_id -> crm_records(id)` (single-column FK).
- **Writer:** direct INSERT and UPDATE on `appointments`. `zella_appointment_record_trg` overwrites it on INSERT only
  when `customer_id` is set, and on UPDATE only clears it when the customer changes.
- **Evidence (P11):** manager of B inserts an appointment with no customer and A's record id (`t t`).
- **Impact:** low today: `zella_confirm_appointment_record` copies it to `record_id`, and the record trigger then
  refuses (`BAD_RECORD`). Any screen that shows the suggestion's title would show A's record.
- **Fix:** in `zella_appointment_record_trg`, drop a `record_suggested_id` that is not a record of `new.business_id`
  (on every INSERT and UPDATE). Then composite FK.

### LINK-ISO-6 `knowledge_items.gap_id`: B's knowledge item names A's knowledge gap
- **Column:** `knowledge_items.gap_id`, no FK.
- **Writer:** direct INSERT on `knowledge_items` by members. `zella_knowledge_guard` keeps `gap_id` fixed on UPDATE,
  but not on INSERT.
- **Evidence (P12):** manager of B inserts a draft item with A's gap id (`t t`).
- **Impact:** none found: no function reads `knowledge_items.gap_id` to act on the gap.
- **Fix:** in `zella_knowledge_guard`, set `new.gap_id := null` on INSERT when the caller is not the service path
  (only `zella_answer_knowledge_gap` sets it, from the gap's own business). Then composite FK.

### LINK-ISO-7 `sensitive_approvals.entity_id`: B's approval request names A's customer
- **Column:** `sensitive_approvals.entity_id` (polymorphic, no FK).
- **Writer:** `zella_request_approval(p_business_id, p_action, p_entity_id, p_details)`, signed-in owner, admin or manager.
  No check on `p_entity_id`.
- **Evidence (P8):** manager of B asks to `erase_customer` with A's customer id (`t t`).
- **Impact:** none found: `zella_approval_ok` matches on `business_id` too, so a B approval can never authorize an
  action in A. B's owners see a request about an id they cannot open.
- **Fix:** check the entity against `p_business_id` for each known action (erase_customer -> customers); refuse
  unknown actions. Needs the action-to-table list from the owner if more actions exist.

## High

### LINK-ISO-8 `zella_create_callback`: callback of B linked to A's call and A's appointment (known example, confirmed)
- **Columns:** `callbacks.call_id`, `callbacks.appointment_id`. **No FK at all** (not even single-column).
  `callbacks.customer_id` is guarded by the tenant link guard.
- **Writer:** `zella_create_callback(p_business_id, ..., p_customer_id, p_call_id, p_appointment_id, ...)`, security
  definer, EXECUTE for `service_role`. Takes the business and the ids separately and checks neither id.
  The ON CONFLICT branch also writes `call_id = coalesce(excluded.call_id, ...)` into an existing callback.
- **Evidence (P1):** as `service_role`, B plus A's call and A's appointment: callback saved in B with
  `call_in_a t, appt_in_a t`.
- **Callers today (16):** all pass ids taken from rows of the same business (`zella_call_schedule_callback` derives the
  business from the call; voice paths derive it from `calls.external_call_id`). `zella_report_call_failure` passes its
  own `p_call_id` unchecked, but P2 showed no link is made: its business-scoped `update ... returning ... into v_phone`
  sets the phone to null when the call is not B's, so no callback is created. That protection is accidental.
- **Fix:** refuse a `p_call_id` / `p_appointment_id` that is not in `p_business_id`, then composite FKs
  `(business_id, call_id) -> calls`, `(business_id, appointment_id) -> appointments` (new constraints: count orphans first).

### LINK-ISO-9 `zella_log_knowledge_gap`: B's gap linked to A's call and A's customer
- **Columns:** `knowledge_gaps.call_id`, `knowledge_gaps.customer_id`, `knowledge_gaps.knowledge_item_id`: no FK.
- **Writer:** `zella_log_knowledge_gap(p_business_id, p_question, p_call_id, p_customer_id)`, `service_role`. Only the business is checked.
- **Evidence (P7):** `gap_in_b t, call_in_a t, customer_in_a t`. Its one caller (`zella_report_unanswered`) passes a
  consistent pair today.
- **Fix:** check both ids against `p_business_id` (null them, as `zella_log_customer_request` does for the customer). FKs later.

### LINK-ISO-10 `zella_log_customer_request`: B's complaint linked to A's call
- **Column:** `customer_requests.call_id`, no FK (`customer_id` is checked and guarded).
- **Writer:** `zella_log_customer_request(..., p_call_id, ...)`, `service_role`.
- **Evidence (P13):** `req_in_b t, call_in_a t`. Its caller `zella_ai_log_request` derives a consistent pair today.
- **Fix:** null or refuse a call of another business, as is already done for the customer two lines above.

### LINK-ISO-11 `zella_confirmation_code_issue`: a code row of B for A's appointment
- **Column:** `appointment_confirmation_codes.appointment_id -> appointments(id)` (single-column FK).
- **Writer:** `zella_confirmation_code_issue(p_business_id, p_appointment_id)`, `service_role`; inserts both unchecked.
  Its only caller is the appointment trigger (consistent).
- **Evidence:** static (function body). Not probed.
- **Impact:** limited: `zella_ai_manage_booking` re-checks `a.business_id = v_biz` before acting on the appointment.
- **Fix:** derive the business from the appointment; composite FK.

### LINK-ISO-12 "Act on any id" helpers callable by `service_role` (REQ-DB-ISO-08)
- **Writers and columns:** `zella_create_task` (`crm_tasks.entity_id`), `zella_notify` (`staff_notifications.entity_id`),
  `zella_table_event` (`table_events.table_id`, `appointment_id`, no FKs), `zella_workflow_log`
  (`crm_record_events.record_id`, `audit_logs.entity_id`), `zella_queue_customer_message` (`followup_tasks.appointment_id`;
  the customer is checked, the appointment is not).
- **Evidence:** static. Every caller in `sql/` passes ids it has already checked; no edge function or n8n source in
  the repository calls these helpers directly. They are still EXECUTE-granted to `service_role`, so a worker bug
  or a forged envelope can write any pair.
- **Fix:** add the ownership check inside each helper (cheap), or revoke `service_role` EXECUTE where nothing outside
  the database calls them (SEC-7; a grant change, so the owner decides).

## Medium

### LINK-ISO-13 No composite FKs: 119 single-column tenant FKs, 0 parents with `unique (business_id, id)`
- **Evidence:** `single_fks.txt`. P9: the database accepts `job_dispatch (business B, appointment of A)` and
  `ai_answer_reports (business B, call of A)` written directly. P10 control: the same kind of write on a guarded link
  (`callbacks.customer_id`) is refused with `TENANT_MISMATCH`.
- **What protects the 87 links with no trigger today:** the writing functions. For the 30+ signed-in writers read in this
  audit, all derive the business from the parent row or check it, except the Critical ones above.
- **Fix:** the composite FK program below (DB-6 expand and contract).

### LINK-ISO-14 Loose tenant references with no FK
Beyond those in the findings above: `followup_tasks.call_id` (checked by its writer), `lead_submissions.callback_id`,
`lead_submissions.form_id`, `table_states.appointment_id`, `waitlist_entries.appointment_id`, `waitlist_entries.offered_staff_id`,
`time_off_requests.blocked_time_id`, `industry_automation_runs.record_id`, `knowledge_items.conflicts_with`,
`email_events.email_message_id`, `google_lead_events.submission_id`, `spam_incidents.last_source_id`,
`spam_incident_events.source_id`, `usage_records.source_id`, `usage_charges.source_id`, `automation_dead_letters.source_id`;
arrays `recurring_plans.resource_ids` and `table_combinations.table_ids` (both checked by their writer),
`appointments.resource_ids` and `crew_staff_ids` (checked by `zella_resource_guard`); polymorphic `entity_id` columns
(`audit_logs`, `crm_tasks`, `message_drafts`, `sensitive_approvals`, `staff_notifications`). About 130 more are actor or
user ids (`created_by`, `decided_by`, ...), mostly set from `auth.uid()`; `assigned_to` columns are guarded as members.
Arrays and polymorphic ids cannot take a FK: they need a trigger guard, or a child table with a composite FK.

### LINK-ISO-15 Six child tables have a nullable `business_id`
`assistant_deliveries`, `automation_dead_letters`, `billing_quarantine`, `money_ledger`, `usage_processing_issues`,
`workflow_executions`. A composite FK (MATCH SIMPLE) is not checked when `business_id` is null. Each needs a TEN-10
decision first (tenant-owned with NOT NULL, or mixed with a `scope` check), then a trigger guard or a composite FK.

### LINK-ISO-16 Pending files (not in `sql/MANIFEST`) add new single-column tenant FKs
`call_samples.call_id -> calls` (zella_call_samples), `emergency_ack_alerts.call_id -> calls` (zella_emergency_ack),
`location_test_calls.number_id` and `location_number_holds.number_id -> business_phone_numbers`
(zella_location_go_live, zella_location_lifecycle), `billing_extra_lines.subscription_id -> subscriptions`
(zella_location_number_billing), `location_number_choices.number_order_id -> number_orders` (zella_location_numbers),
`custom_plan_requests.plan_id -> business_plans` (zella_plan_catalog_lock), `discount_approvals.plan_discount_id` and
`redemption_id` (zella_plan_discount_rule), `billing_checkout_addons.checkout_id -> billing_checkouts` (zella_stripe_owner_pay).
`number_moves.phone_number_id` sits on a table with no `business_id` (check its TEN-10 scope).
Good: the location files already use composite FKs, and `zella_location_reservations` / `zella_locations` add
`unique (business_id, id)` to `appointments`, `staff_members`, `resources`, `business_members` and `locations`
(constraint name `<table>_business_id_id_key`). The composite FK program must reuse those names. Note: they are added
with a plain `ALTER TABLE ... ADD CONSTRAINT UNIQUE`, which locks the table while the index builds.

## Parent tables and migration effort (DB-6)

None of the 35 parents has `unique (business_id, id)`. Violating rows on the copy: **0 for all 119 FKs and all
listed loose links**, but the copy has no data, so this proves nothing about production. Before any apply, the owner
must approve running these **read-only** queries on production (NN-4):
`scratchpad/zfk/violation_counts.sql` (119 FKs: linked rows and cross-business rows) and
`scratchpad/zfk/loose_counts.sql` (23 loose links: set, orphan, cross-business).

Per parent: one expand step (unique index, then constraint `USING INDEX`), then per child: `ADD CONSTRAINT ... FOREIGN KEY
(business_id, col) REFERENCES parent (business_id, id) NOT VALID`, `VALIDATE CONSTRAINT`, then a later contract
release that drops the old single-column FK. 50 of the 119 FKs are `ON DELETE SET NULL`: a composite FK must use
`ON DELETE SET NULL (col)` (PostgreSQL 15 or later) or it would null `business_id`. Production's server version must
be confirmed before writing them.

| Parent | Child FKs | Trigger-guarded | SET NULL | Effort |
|---|---|---|---|---|
| customers | 28 | 20 | 15 | Large (biggest table set; most already guarded) |
| crm_records | 14 | 2 | 4 | Medium |
| appointments | 11 | 0 | 5 | Medium (unique key also added by pending location file) |
| conversations | 8 | 1 | 5 | Medium |
| staff_members | 7 | 4 | 4 | Small (unique key in pending location file) |
| calls | 6 | 0 | 3 | Small (+3 loose links, +2 pending FKs) |
| business_plans, subscriptions, billing_periods, payments, pack_purchases, billing_events, usage_records, ledger_operation_keys | 4, 4, 3, 3, 1, 1, 1, 1 | 0 | 4 | Medium: billing chain lock; server-only writers; 3 nullable-business children |
| ai_agents, agent_config_versions, knowledge_items, automations, automation_events, customer_charges, restaurant_tables | 2 each (agent_config_versions 1) | 1 | 5 | Small each |
| 14 other parents with one child each | 1 each | 4 | 5 | Small each |

## Proposed fix order (small PRs, each with a failing test first)

1. **PR A (LINK-ISO-1):** table ids belong to the booking's business: `zella_resource_guard` check plus business filter in
   `zella_tables_free`. Test: P4.
2. **PR B (LINK-ISO-3):** `business_id` cannot change on `customers`, `staff_members`, `appointments` (trigger). Test: P5,
   plus the same move for staff and appointments.
3. **PR C (LINK-ISO-2):** incident ownership check in `zella_spam_list_add`. Test: P3.
4. **PR D (LINK-ISO-5, 6, 4):** suggested record guard, `gap_id` reset on insert, calendar connection guard and
   business filter on the three deletes. Tests: P11, P12, P6.
5. **PR E (LINK-ISO-7):** entity check in `zella_request_approval` (needs the owner's action list). Test: P8.
6. **PR F (LINK-ISO-8 to 12):** ownership checks in `zella_create_callback`, `zella_log_knowledge_gap`,
   `zella_log_customer_request`, `zella_confirmation_code_issue`, `zella_queue_customer_message`, `zella_table_event`,
   `zella_workflow_log`, `zella_create_task`, `zella_notify`. Tests: P1, P7, P13 plus one per helper.
   Grant changes (SEC-7) proposed separately for the owner.
7. **Production read-only counts** (owner approval): `violation_counts.sql`, `loose_counts.sql`. Any non-zero row
   becomes its own data-repair proposal before step 8.
8. **PR G to PR N (LINK-ISO-13, 14):** composite FK program, one parent group per PR, expand only:
   calls -> appointments (reuse `appointments_business_id_id_key`) -> conversations -> crm_records -> staff_members ->
   customers -> small parents -> billing chain (under `zella_billing_chain`). Loose links that get a FK for the first time
   go with their parent's PR.
9. **PR O (LINK-ISO-15):** TEN-10 decision for the six nullable-business tables, then guards.
10. **Contract release:** drop the 119 old single-column FKs after every reader and writer has run on the composite ones.
11. **Review rule (LINK-ISO-16):** pending files listed above switch to composite FKs before they are applied.

## Open PRs that already address a finding

None. Checked all 65 open PRs (`gh api repos/{owner}/{repo}/pulls`, then each PR's files). No PR redefines
`zella_create_callback`, `zella_spam_list_add`, `zella_tables_free`, `zella_log_knowledge_gap`,
`zella_request_approval` or `zella_confirmation_code_issue`, or makes `business_id` fixed on a parent.
Related but not fixes: #278 and #286 change callback behavior through other functions; #267 (Google profile, part 1)
adds a new table with `unique (business_id, id)`; #280 plans `port_out_requests` with a composite FK.

## Not done

- No production count was run (needs the owner's approval, NN-4).
- LINK-ISO-11 and LINK-ISO-12 are from reading function bodies, not probes.
- Edge functions and n8n workers were checked only for direct calls to the affected functions (none found), not
  reviewed line by line.
- Pending migrations were read as text, not applied, so their FKs were not checked in a live catalog.
