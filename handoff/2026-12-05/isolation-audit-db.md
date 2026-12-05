# Zella Voice database tenant-isolation audit

Date: 5 Dec 2026. Read-only audit. No repository file was changed, and nothing touched production, Supabase tools or a live switch.

Rules checked: NN-1, NN-6, TEN-1 to TEN-15, SEC-5 to SEC-10, and ARCHITECTURE §6. Background jobs are checked against REQ-AUT-ISO-01 to 04, plus the draft REQ-AUT-ISO-05 to 10 in open PR #290.

## How this was done

- **Source of truth.** `origin/main` at `c46518f1`, exported to the scratchpad. The current working branch `claude/nice-cannon-7c0lcu` is behind main and has neither `sql/MANIFEST` nor `tests/lib/build_live.sh`.
- **Production copy.** `tests/lib/build_live.sh ziso_live` built the baseline plus all 146 lines of `sql/MANIFEST` on the isolated Postgres (socket `/var/lib/postgresql/zella-sec`, port 55433). It used its own template name, `ZPG_TEMPLATE=ziso_tpl`, so no other agent's `zlive` was touched. The build has 215 public tables, 1,204 functions (1,115 SECURITY DEFINER) and 1 view.
- **Pending copy.** 115 SQL files were added to main between 26 Nov and 4 Dec and are not in `sql/MANIFEST`. A further 124 files outside the manifest came from the 5 Nov import and are already inside the baseline.
  - I applied the 115 pending files to a copy (`ziso_pend`) in commit order, with three passes.
  - 62 applied. The other 53 stopped on their own `VERSION_MISMATCH` guards: they need files from other branches, or an order that is not recorded on main.
  - The 53 were reviewed only through the catalog diff. They were **not** tested dynamically.
- **Evidence.** Catalog queries, plus five probe scripts run as signed-in users. Each probe simulated a user with `set local role authenticated` and `request.jwt.claims`. The scripts are in the scratchpad `probe/` folder:
  - `seed.sql`: businesses A and B. A has an owner, admin, manager, staff member and viewer. B has an owner and 34 rows marked `ZZSECRETB` across 31 tables.
  - `probe.sql`: calls every SECURITY DEFINER function that `authenticated` may execute, as A's owner and as an outsider.
    - Arguments: A's or B's business ID, plus **B's row IDs** for every other uuid argument. A generic `p_id` is tried with each of B's 34 row IDs.
    - Other arguments are either all null or filled with plausible values.
    - Each call runs in a subtransaction that is rolled back. The probe checks the answer for B's data and checks a fingerprint of all of B's rows for changes.
  - `direct.sql`: REST-style reads of every table and view, by every role in A and by an outsider. Also direct writes and cross-business links.
  - `links.sql`, `suggest.sql`, `table_states.sql`, `tenant_check.sql`: end-to-end proofs of the findings below.

### Headline numbers

| Check | Production copy | Production plus 62 pending files |
|---|---|---|
| Public tables without RLS | 0 of 215 | 0 |
| Permissive policies with `true`, or not tied to membership | 3. All are platform-owned reference tables: `industry_automation_defaults`, `industry_message_policy`, `industries`. No tenant data. | same |
| Table writes granted to anon | 0 | 0 |
| Table writes granted to authenticated | 9 tables. Every one is covered by membership and role policies (see DB-ISO-1, DB-ISO-2 and DB-ISO-4 for the link columns). | same |
| SECURITY DEFINER functions without a pinned `search_path` | 0 of 1,115 | 0 |
| Definer functions `authenticated` can execute | 422 | 464 |
| Definer functions `anon` can execute | 7, listed below | 7 |
| Probe, as A's owner: calls / functions / successful calls / answers with B's data / changes to B | 8,996 / 359 / 326 / **0 / 0** | 10,232 / 388 / 479 / **0 / 0** |
| Probe, as an outsider: same columns | 8,996 / 359 / 50 / **0 / 0** | 10,232 / 388 / 194 / **0 / 0** |
| Positive control, as B's own owner: functions that return B's data / functions that change B | 27 / 74 | 28 / 75 |
| Direct reads, all A roles and an outsider | 660 checks, 0 leaks | 708 checks, 0 leaks |
| Direct writes into B (insert, update, delete, moving a row to B) | all refused or 0 rows | same |
| Cross-business links accepted by direct writes | 4: `appointments.table_ids`, `appointments.record_suggested_id`, `knowledge_items.gap_id`, `knowledge_items.conflicts_with`. The last is blanked by a trigger, so it is harmless. | same |

The positive control proves the probe can see B's data when access is legitimate. A's owner and the outsider got nothing through any function.

## Findings

Severity: **Critical** means another business's data can be read or changed by a signed-in user or anon. **High** means it is possible through a server path with a forgeable input. **Medium** means a defense-in-depth layer is missing. **Low** is minor.

### Critical

**DB-ISO-1: Critical. `appointments.table_ids` is not checked unless the writer's business is in table mode. This lets A block B's table and overwrite B's `table_states` row.**

- **Status:** live in production. Also present with the pending files.
- **Object:**
  - `appointments.table_ids`, a uuid array with no foreign key.
  - `zella_appointment_conflict_guard` calls `zella_tables_fit` only when `zella_table_mode(new.business_id)` is true.
  - `zella_tables_free(uuid[],timestamptz,timestamptz,uuid)` checks clashes with `a.table_ids && p_table_ids` and has **no business filter**.
  - `zella_table_clearing_trg` does `insert into table_states (table_id, business_id, ...) ... on conflict (table_id) do update`.
- **Evidence** (`links.sql`, `table_states.sql`; same result on both copies):
  1. A's staff member inserts, through REST, an A appointment with `table_ids = [B's table]`. It is accepted.
  2. `zella_tables_free(B's table, that time)` changes from `true` to `false`.
  3. B's own owner then books B's table at that time and gets `SLOT_TAKEN`.
  4. After A gets its own first table (so A is in table mode) and A's staff marks the visit `completed`, B's `table_states` row is overwritten: `appointment_id` now points to A's appointment. If B had no row, a new row (business A) is created on B's table.
  5. `zella_tables_free` stays `false` for B. No alert is raised.
- **Precondition:** A must know B's table UUID. UUIDs are random and not otherwise exposed, which limits how easily this can be exploited, but the database must not rely on that.
- **Rules broken:** NN-1, TEN-3, TEN-5, DB-9, ISO-06.
- **Fix:** always refuse `table_ids` that are not active tables of `new.business_id`, in the guard trigger and whatever the table mode. Add `t.business_id = a.business_id` to `zella_tables_free`. In `zella_table_clearing_trg`, write only tables of `new.business_id`.
- **Existing PR:** none found. No open PR's diff mentions `table_ids`, `zella_tables_free` or `zella_table_clearing_trg`.

**DB-ISO-2: Critical. `appointments.record_suggested_id` accepts B's record, and `zella_appointments_needing_record` then returns that record's title to A.**

- **Status:** live in production. Also present with the pending files.
- **Object:**
  - `appointments.record_suggested_id`. Its foreign key has no `business_id`. `zella_appointment_record_trg` clears it only when `customer_id` changes.
  - `zella_appointments_needing_record(uuid,int)` reads `crm_records x where x.id = a.record_suggested_id` with no business filter.
- **Evidence** (`suggest.sql`): A's owner runs a REST `update appointments set record_suggested_id = <B's record>` on an A appointment. A's owner then calls `zella_appointments_needing_record(A)` and gets `"suggested": {"id": "<B's record>", "title": "ZZSECRETB record"}`.
  - `zella_confirm_appointment_record` refuses to link it (`BAD_RECORD`), so B's data is read but not changed.
  - Record titles can be a pet's name, a vehicle, a property or a child's name. A child's name is sensitive data under PRV-2.
- **Precondition:** A must know B's record UUID.
- **Rules broken:** NN-1, TEN-3, TEN-5, SEC-10.
- **Fix:** let only the server set `record_suggested_id`, or refuse a record of another business in the link guard. Add `and x.business_id = a.business_id` to the read.
- **Existing PR:** none found.

### High

**DB-ISO-3: High. In production, every business's customer texts are prepared with one shared platform sender number.**

- **Status:** live in production. Fixed by the pending file `zella_texting_sender.sql`, which applied cleanly in my pending copy.
- **Object:** `zella_prepare_sms`. Production line 11 is `v_from := zella_setting('sms_from_number')` and line 65 returns `'from', v_from`. In the pending version, line 24 is `v_from := zella_text_sender(p_business_id) ->> 'from'`, commented "the business's own number, never the shared one".
- **Risk:** replies to a shared number cannot be bound to a business by the called number, as TEN-11 requires. Inbound SMS binding happens in n8n (`n8n/src/router-route.js` uses `e.business_id` from the stored event) and in the edge function, which are outside this database audit. Texts only go out while the texting live switch is on.
- **Evidence:** static only. Function bodies from the production and pending copies.
- **Rules broken:** COM-11, REQ-COM-ISO-02, TEN-11.
- **Fix:** apply `zella_texting_sender`. It already exists on main.
- **Existing PRs:** #237 ("Messaging safety order", which carries `zella_texting_sender`). #246, #276, #280 and #288 also touch `zella_text_sender`.

### Medium

**DB-ISO-4: Medium. `knowledge_items.gap_id` accepts another business's knowledge gap.**

- **Status:** live and pending.
- **Evidence:** a REST insert by A's owner and A's staff stores `gap_id` = B's gap (`links.sql`).
  - `zella_knowledge_guard` keeps the value on update but does not check it on insert.
  - No function or job found follows this link to B's gap. `zella_answer_knowledge_gap(B's gap)` as A's owner gave `NOT_ALLOWED`.
- **Rule broken:** TEN-5.
- **Fix:** blank `gap_id` on inserts by members, or refuse a gap of another business.

**DB-ISO-5: Medium. 121 foreign keys between tenant tables are single-column. Only customer, staff and member links have a trigger backstop.**

- **Status:** live and pending.
- **Evidence:**
  - The catalog query is in the scratchpad file `fk.sql`. Examples: `appointments.record_id → crm_records`, `followup_tasks.appointment_id`, `record_approvals.charge_id/file_id`, `usage_records.call_id`, `waitlist_offer_links.entry_id`.
  - `zella_tenant_link_guard` covers `customer_id`, `staff_id` and `assigned_to` on 28 tables.
  - `zella_resource_guard`, `zella_resource_block_guard` and `zella_appointment_record_trg` cover resources and records.
  - Every other link relies on the writer being correct. DB-ISO-1, DB-ISO-2 and DB-ISO-4 are the ones a browser can reach.
- **Rules broken:** TEN-5, REQ-DB-ISO-03, REQ-DB-ISO-10.
- **Fix:** add `unique (business_id, id)` on parent tables and composite foreign keys (expand, then contract, per DB-6), starting with the links that browsers or workers can write.

**DB-ISO-6: Medium. Business data stored without `business_id`, or with a nullable `business_id` and no `scope` column.**

- **Status:** live. Pending files add 19 tables without `business_id`. 18 are platform-owned (pricing, AI model, admin grants, SMS range counters). The 19th is `business_purge_notices`, covered under DB-ISO-12.
- **No `business_id` at all:**
  - `support_ticket_notes`: a child of `support_tickets`.
  - `business_export_rows` and `business_export_tables`: these hold copies of a business's rows in column `r`.
  - `retention_removed_files` and `business_document_cleanup`: these hold file paths.
- **Nullable `business_id` with no `scope` column:** `message_templates`, `spam_list_entries`, `usage_thresholds`, `legal_acceptances`, `assistant_deliveries`, `automation_dead_letters`, `workflow_executions`, `business_export_jobs`, `number_orders`, `money_ledger`, `meta_events`, `email_events`, `billing_events`, `platform_alerts`, `provider_deletions`, `offer_events`, `usage_processing_issues`, `ledger_operation_keys`, `audit_logs`.
- **Mitigation:** all of these have RLS on, no grant to anon or authenticated, and are reached only through definer functions. The function probe found no leak through them.
- **Rules broken:** TEN-1, TEN-10.
- **Fix:** add `business_id NOT NULL` to the child and copy tables (the `zella_tenant_business_id` pattern). Add an explicit `scope` check to the mixed tables.

**DB-ISO-7: Medium. The security suite does not test production's schema, and its function sweep never passes another business's row IDs.**

- **Status:** repository and CI.
- **Evidence:**
  - `tests/security/run.sh` restores the baseline plus a fixed list of 25 migrations. Production has 146.
  - `isolation_test.sql` calls only functions that take a business ID, with every other argument null.
  - I ran `isolation_test.sql` against the full production copy. It **passed** (594 read checks, 456 function calls, 6 functions in its control) while DB-ISO-1 and DB-ISO-2 exist.
- **Rules broken:** TEN-7, TEN-15, QA-3.
- **Fix:** run the suite on `build_live.sh` output. Add row-ID and link-column cases, such as those in `probe.sql` and `direct.sql`.
- **Existing PR:** #284 ("Automated release rehearsal") adds `ZSEC_FROM` so the suite can run on a fully built copy. That is a partial fix: it does not add row-ID cases.

**DB-ISO-8: Medium. The daily isolation job does not detect stored cross-business links.**

- **Status:** live and pending.
- **Object:** `zella_run_tenant_check` → `zella_tenant_leak_check` checks only tables without RLS, open policies and anon reads.
- **Evidence** (`tenant_check.sql`): with 2 A-to-B links stored, `zella_run_tenant_check()` returned `0` and raised 0 `tenant_leak` alerts.
- **Rules broken:** REQ-AUT-ISO-09 (PR #290 draft), INC-1, OBS-2.
- **Fix:** add a cross-business link scan, driven by the foreign-key catalog, to this job.

**DB-ISO-9: Medium. A customer/business mismatch when queuing work is dropped silently.**

- **Status:** live and pending.
- **Evidence:**
  - Running `zella_queue_customer_message(A, B's customer, 'feedback_request')` as the server returned `NULL`. It wrote 0 follow-up rows, 0 alerts and 0 dead letters.
  - `zella_prepare_sms` and `zella_prepare_email` re-check `customers.business_id` and return `unknown_customer`, a skip with a reason but no alert.
  - B's customer is never contacted, so isolation holds. What is missing is the record and the alert.
- **Rules broken:** AUT-4, REQ-AUT-ISO-01 ("refuse, dead-letter, alert").
- **Fix:** on a mismatch, write a dead letter and raise a `tenant_mismatch` platform alert.

### Low

- **DB-ISO-10: Low.** 51 tables have RLS on but no policy at all, so they deny every user. Examples: `money_ledger`, `billing_*`, `business_export_*`, `support_ticket_notes`. They are reached only through definer functions. REQ-DB-ISO-01 asks for a membership policy on every tenant table. Fix: add read policies where the app needs them, or record each table as server-only.
- **DB-ISO-11: Low.** 1,025 definer functions pin `search_path=public` without `pg_temp` last, and anon and authenticated hold `TEMP`. This cannot be reached through PostgREST, which runs no DDL, and neither role can `CREATE` in `public`. SEC-5 is met as written. Fix: use `search_path = public, pg_temp`, or `''`, in new and replaced functions.
- **DB-ISO-12: Low.** In the pending files, `business_purge_notices` stores `to_email` and `data` with no `business_id`, by design, because the business is already deleted. It has no policy and no grant.
- **DB-ISO-13: Low.** `zella_legal_current(text)` is callable by anon. When nothing is published, it returns the newest **draft or in-review** privacy or terms document. This is not tenant data, but it is unreleased owner text. Fix: return published documents only to anon.

### What was checked and passes

- **RLS and policies.** All 215 tables have RLS. Every permissive policy on a tenant table checks membership or role through `zella_is_member`, `is_business_member`, `zella_has_role`, `zella_can_manage`, `zella_can_edit`, a `business_members` subquery, or a parent-table subquery. The `record_*` reads go through `crm_records`.
  - The helper functions derive the user from `auth.uid()` and require `status = 'active'`.
  - Restrictive policies add multi-factor sign-in and the viewer no-write rule.
  - Platform-only reads use `zella_admin_can`.
- **Tenant links on browser-writable tables.** The guards refuse A appointments or blocks that name B's customer, staff member, resource, crew, member or record (`TENANT_MISMATCH` or `BAD_RECORD`). `knowledge_items.source_page_id` and `conflicts_with` are blanked for users.
- **Views (SEC-10).** `calls_view` has `security_invoker=false` but filters on `is_business_member(business_id) AND zella_module_on(...) AND zella_mfa_satisfied()`. The pending views `sms_message_log` and `email_message_log` filter on `is_business_member(business_id) AND zella_mfa_satisfied()`. Anon cannot read any of them.
- **Storage.** The `record-files` policies derive the business from the `crm_record_files` row. The `brand-assets` policies derive it from the `business/<uuid>/` path plus an owner or admin role. Both pass.
- **Functions callable without sign-in (SEC-6).**
  - 7 are SECURITY DEFINER:
    - `zella_platform_public_info`: platform name, branding and maintenance notice.
    - `zella_public_status`: status page.
    - `zella_unsubscribe_lookup(text)` and `zella_unsubscribe_email(text)`: a 128-bit token, rate-limited, returning only the business name.
    - `zella_mfa_satisfied`: true for anon.
    - `zella_pre_request`: PostgREST pre-request hook.
    - `zella_legal_current(text)`: see DB-ISO-13.
  - 23 are invoker-rights helpers: pure formatters, catalogs and validators that read no tenant tables, or run under RLS. Examples: `zella_digits`, `zella_valid_email`, `zella_capability_catalog`, `zella_offer_summary(offers)`, `zella_usd_text`.
- **Server-only functions (SEC-7).** No queue-claim, completion, webhook or scheduler function is executable by authenticated. The 17 "dispatch" and "claim"-named functions it can execute are user actions (job dispatch board, offers, tasks), and the probe covered them.
- **Pending catalog diff.** 66 new restrictive multi-factor policies, 1 permissive policy dropped and replaced (`payments`, via `zella_payments_read_access`), 2 views with membership filters, and 42 new callable definer functions. The probe found no leaks or changes. The 53 pending files that would not apply were not tested.

### What the existing security suite already covers

`tests/security/isolation_test.sql` covers:

- reads of every table and view with `business_id`, by every A role and an outsider;
- inserts, updates and deletes of B's customers and calls;
- the viewer and staff roles inside A;
- every business-ID function called with B's ID, with a positive control.

Other files cover specific areas: invitations (concurrency), billing, money, multi-factor sign-in, viewer, call privacy, record files, record links, store orders and Google leads.

The suite does not cover: B's row IDs passed to functions, link columns other than customers, background jobs, or the full manifest (DB-ISO-7).

## Scheduled jobs and work-creating triggers (DBJOB-ISO)

**Scope.** 80 job functions (61 grouped plus 19 standalone). There are 62 in the `zella_jobs_every5/every15/hourly/daily/weekly` groups (`zella_run_schedule_group`, which runs each job through `zella_run_scheduled_job`). Another 19 have their own `cron.schedule` in `sql/*.sql` (a 20th standalone entry only cleans `cron.job_run_details`). The 62 group entries are 61 functions, because `zella_apply_scheduled_cancellations` is in two groups.

**Limitation.** The baseline is schema-only and has no `cron.job` rows. My production build created 3 jobs. The job list therefore comes from the SQL files, **not** from production's live `cron.job`. Read it read-only from production to confirm.

Of the 80 functions:

- 68 exist in the production copy;
- 3 exist only in pending files;
- 9 are defined in none of my builds, because the files that define them did not apply: `zella_ai_rollouts_tick`, `zella_call_samples_build`, `zella_email_privacy_due_sweep`, `zella_email_read_only_sweep`, `zella_extra_line_expire_due`, `zella_location_email_sweep`, `zella_location_resume_due`, `zella_number_orders_remind`, `zella_ownership_transfer_complete_due`. These are **Not verified**.

**Method.**

- (1) The function's arguments, from `pg_proc`.
- (2) A static scan of each body for joins to a tenant table without `business_id`, and for following one of the link columns users can set (`table_ids`, `record_suggested_id`, `gap_id`, `conflicts_with`, `source_page_id`). Each flagged join was read by hand. The message destinations go through `zella_prepare_sms` and `zella_prepare_email`, which re-check that the customer belongs to the business (`customers ... where id = p_customer_id and business_id = p_business_id`).
- (3) A search for explicit tenant-mismatch handling: a refusal plus a record plus an alert.
- Dynamic proofs: `table_states.sql`, `tenant_check.sql`, and the queue drop in DB-ISO-9.

"PASS (static)" means the scan and the hand reads found no problem. It does not mean every line of every body was proven by a test.

### Summary

| ID | Group | Count | (1) Business from a stored record, not an argument | (2) Every record, destination and sender is the same business | (3) Reject, record and alert on mismatch |
|---|---|---|---|---|---|
| DBJOB-ISO-1 | `every5` jobs | 13 | PASS. No business argument. | PASS (static) | **FAIL**: no tenant-mismatch check |
| DBJOB-ISO-2 | `every15` jobs | 6 | PASS | PASS (static) | **FAIL** |
| DBJOB-ISO-3 | `hourly` jobs | 18 | PASS | PASS (static) | **FAIL** |
| DBJOB-ISO-4 | `daily` jobs | 21 (`zella_apply_scheduled_cancellations` is also in `hourly`) | PASS | PASS (static) | **FAIL** |
| DBJOB-ISO-5 | `weekly` jobs | 4 | PASS | PASS (static) | **FAIL** |
| DBJOB-ISO-6 | standalone crons present in a build | 10 | PASS. Only `p_limit` or `p_now` arguments. | PASS (static) | **FAIL** |
| DBJOB-ISO-7 | standalone crons not defined in any build (listed above) | 9 | Not verified | Not verified | Not verified |
| DBJOB-ISO-8 | the daily `zella_run_tenant_check` | 1 | PASS | n/a | **FAIL**: does not detect stored cross-business links. Proven: 2 links, 0 findings (DB-ISO-8). |
| DBJOB-ISO-9 | trigger `zella_table_clearing_trg` (creates "needs clearing" work) | 1 | PASS. Uses `new.business_id`. | **FAIL**: follows `new.table_ids` into B's table. Proven: B's `table_states` row overwritten or created (DB-ISO-1). | **FAIL**: no check, no alert |
| DBJOB-ISO-10 | triggers that queue customer messages: `zella_appointment_message_trg`, `zella_appointment_moved_trg`, `zella_appointment_touches_trg`, `zella_record_status_touches_trg`, `zella_welcome_new_customer_trg` → `zella_queue_customer_message` | 5 | PASS. `new.business_id`. | PASS. The customer is re-checked against the business, and `customer_id` is guarded by `zella_tenant_link_guard`. | **FAIL**: a mismatch returns NULL with no record or alert. Proven (DB-ISO-9). |
| DBJOB-ISO-11 | follow-up and sync triggers: `zella_appointment_after`, `zella_cross_sell_completed`, `zella_queue_no_show_followup` (`followup_tasks`), `zella_queue_calendar_sync` (`calendar_sync_queue`), `zella_appointment_record_event_trg` (`crm_record_events`), `zella_reservation_sync` (pending; `resource_reservations`) | 6 | PASS. All insert `new.business_id`. | PASS. The linked IDs come from the same new row. `record_id` and `resource_ids` are guarded. | **FAIL**: no mismatch alert. Bad links are refused by the guards with an error, which is not recorded or alerted. |
| DBJOB-ISO-12 | callback, notice and alert triggers: `zella_calls_to_callbacks` (`zella_create_callback`); 8 `zella_notify` triggers; 4 `zella_notify_owners` triggers; 11 `zella_platform_alert` triggers; `zella_kick_dispatch` and `zella_kick_platform_emails` (no tenant data) | 26 | PASS. `new.business_id` or `new.id` of `businesses`. | PASS (static) | **FAIL**: no mismatch path |

The DBJOB-ISO-6 standalone crons present in a build are: `zella_billing_worker_kick`, `zella_reconcile_billing_events`, `zella_business_email_pending_domains_run` (pending), `zella_cancel_due_batch` (pending), `zella_dispatch_n8n`, `zella_dispatch_platform_emails`, `zella_emergency_ack_check` (pending), `zella_retry_provisioning_due`, `zella_spam_hourly`, `zella_check_usage_thresholds`.

### Notes on the job table

- **Criterion (1).** Holds for all 71 job functions found. None takes a business, customer or destination from a caller. The only arguments are `p_limit`, `p_now` or `p_trigger`. Jobs read their business from the stored row they iterate over. The n8n router reads it from the stored `automation_events.business_id`.
- **Criterion (2).** The scan found 5 joins without `business_id`. Each was read by hand and is safe:
  - `zella_detect_transfer_failures`: `ai_agent_configs.agent_id`. The config's `business_id` is kept equal to its parent by `zella_child_business_id_trg`.
  - `zella_flag_overdue_callbacks`: `customer_id`, guarded.
  - `zella_on_call_reminders`: `staff_id`, guarded.
  - `zella_dispatch_n8n`: `website_pages.source_id`. Count only, no action.
  - `zella_emergency_ack_check` (pending): the alert row copies the call's business.
  - Only `zella_detect_knowledge_conflicts` touches a user-settable link (`conflicts_with`). It joins on `c.business_id = a.business_id`, and members cannot set the column.
- **Criterion (3)** fails for every job and trigger. None has an explicit "does this record belong to this business" check that refuses, records and alerts.
  - The `mismatch` counter in `zella_reconcile_call_usage` is a usage-total check, not a tenant check.
  - 21 jobs raise platform alerts, but for other conditions.
  - In practice a mismatch is either prevented earlier (guards, or the customer check in `prepare`) or skipped without an alert.
  - This is the REQ-AUT-ISO-09 gap that PR #290 (docs only) proposes to require. No code PR implements it yet.

## Open PRs and the findings

| Finding | Open PR | Coverage |
|---|---|---|
| DB-ISO-1, DB-ISO-2, DB-ISO-4, DB-ISO-8, DB-ISO-9, DBJOB-ISO-9 | none | No open PR's diff mentions the objects involved. All 67 open PRs were searched. |
| DB-ISO-3 | #237 (`zella_texting_sender`); also #246, #276, #280, #288 | The fix exists. It is pending, not applied. |
| DB-ISO-7 | #284 | Partial. Lets the suite run on a fully built copy. Adds no row-ID cases. |
| All DBJOB criterion (3) failures | #290 | Docs only (REQ-AUT-ISO-05 to 10). No code. |
| Related, not a finding here | #210, replaced by pending `zella_calendar_link_guard` (applied in my pending copy) | Stops members from setting `appointments.external_event_id`, or changing an appointment's `id` or `business_id`. |

## Cleanup

These isolated databases were created and then dropped by exact name: `ziso_tpl`, `ziso_live`, `ziso_probe`, `ziso_pend`, `ziso_pprobe`, `ziso_suite`. A final check shows 0 databases left whose names start with `ziso_`. No other database was touched. Lock files are in the scratchpad `locks/` folder. The scripts and `origin/main` export stay in the scratchpad for re-runs.
