# Card 0: read-only production preflight (the first approval)

Needs: nothing. **Read only**: every statement below is a SELECT on catalogs or tables, or a read-only listing tool.
No DDL, no DML, no function that writes, no live switch. Run through Supabase `execute_sql` (each as one SELECT), and
the read-only `list_edge_functions` and n8n read tools. Never `decrypted_secret`, never a customer row's contents: counts
and md5s only (PRV-7). Approval covers exactly these reads. Time: about 20 minutes. Risk to live calls: none (catalog
reads and counts; the largest is a count over `customers`).

If any value differs from the expected one: stop, record it, and report. Nothing later runs until the owner decides.

## A. Which database, which version

- `select version(), current_database(), current_setting('server_version_num');` expected: PostgreSQL 17.6 (as on 7 Dec).

## B. Migration log (nothing applied since 7 Dec)

- `select version, name from supabase_migrations.schema_migrations order by version desc limit 6;` expected, newest first:
  `20261207185529 zella_sms_stop_line`, `20261207185009 zella_contact_key`, `20261207183111 zella_callback_customer`,
  `20261207182148 zella_message_caller_match_exact_fix`, `20261207181242 zella_message_caller_match`. Anything newer: stop.

## C. Structure fingerprint (the repository rebuilds production)

- Run `sql/live/fingerprint.sql` (md5 `fb0d50572800c1299f206f28f8316395`) wrapped as one SELECT:
  `select count(*) as groups, sum(items) as items, md5(string_agg(grp || ' ' || left(hash, 8), ',' order by grp)) as agg from (<fingerprint.sql's query>) f;`
  Expected: `256`, `4951`, `7037f13f2b92280aee749824acfafd07` (computed from #729's `sql/live/production.fingerprint`, md5
  `fcce57969fe10ee01dd6787a39c90820`, the 7 Dec capture after `zella_sms_stop_line`; the isolated build of baseline plus
  #729's MANIFEST gives the same 256 groups exactly). If it differs, run the plain query and compare group by group.
  Note: main's own `production.fingerprint` is the 30 Nov capture; use #729's.

## D. Every function the READY and decision cards change: production md5 and grants

- `select p.oid::regprocedure::text, md5(pg_get_functiondef(p.oid)), p.proacl from pg_proc p where p.oid::regprocedure::text = any (array[...the signatures below...]) order by 1;`
  Expected md5 (production's version each file accepts). Grants are recorded as the reference for each card (the
  fingerprint has no grants: known drift, e.g. `zella_admin_template_create`).

| Card | File | Function | Expected md5 |
|---|---|---|---|
| 04a | `zella_callback_scheduling_edit` | `zella_call_schedule_callback(uuid,timestamp with time zone,text,text)` | `08f757b503ee26ff5051bf70519efbc2` |
| 04a | `zella_callback_scheduling_edit` | `zella_staff_create_callback(uuid,text,text,timestamp with time zone,uuid,text)` | `3511683904b5cf75d65ca63b07efae72` |
| 04b | `zella_inbound_email_sender` | `zella_receive_inbound_email(text,jsonb)` | `1f3faa7e6a9fe868b8fd87c4cf22c880` |
| 04c | `zella_owner_invitation_acceptance` | `zella_accept_my_invitations()` | `d7649fe0f057b69d8643c4f84ff8dbef` |
| 04d | `zella_offer_code_attempts` | `zella_offer_check_code(uuid,text)` | `f0d8cf10d922fd242839fecf566b05e4` |
| 04d | `zella_offer_code_attempts` | `zella_offer_claim(uuid,uuid,text,text)` | `a41d5ac3b9f97869574860948e97110d` |
| 05 | `zella_legal_hold_deletions` | `zella_legal_hold_place(uuid,uuid,text)` | `36b7984955df89696bdd811d92048c21` |
| 05 | `zella_legal_hold_deletions` | `zella_provider_deletion_result(uuid,text,text)` | `aa01a2b3657bb4827a934d2f2e4a7275` |
| 05 | `zella_legal_hold_deletions` | `zella_provider_deletions_claim(integer)` | `e4051e6ce14eb53580f892df4b359e82` |
| 09 | `zella_auto_reload_cap_max` | `zella_auto_reload_save(uuid,text,boolean,integer,text,bigint)` | `a040212dda4efc1c3c3c2c8c73b0c51d` |
| 10 | `zella_calls_at_same_time` | `zella_assistant_for_call(text,text,text)` | `03ee44c36607ca56782820a30bffee82` |
| D1 | `zella_call_attempts_cap` | `zella_clean_automation_config(text,jsonb)` | `2891d840b4fb6e53359fe8f9156094c1` |
| D2 | `zella_envelope_reminders` | `zella_claim_reminders(integer,text)` | `dc0b1d2db6e560936555f28172dabab7` |
| D2 | `zella_envelope_reminders` | `zella_complete_reminder(uuid,boolean,text)` | `d94c4eaa8b17c5d9320d98a8711efd98` |
| D2 | `zella_envelope_reminders` | `zella_skip_reminder(uuid,text)` | `1145a569071c989b66c511dbd0593016` |
| D3 | `zella_envelope_followup_texts` | `zella_claim_followup_tasks(integer,text[])` | `62c4fae4bb407e09eda7c875e92ddf1b` |
| D3 | `zella_envelope_followup_texts` | `zella_claim_followup_texts(integer,text[])` | `0473ed3f4aa8b14c780673f29ddc3605` |
| D3 | `zella_envelope_followup_texts` | `zella_claim_followup_texts_base(integer,text[])` | `32705f9a7db5640db270154141e95acd` |
| D4 | `zella_form_lead_match` | `zella_capture_web_lead(text,text,text,text,text,text,jsonb,boolean,text,text,text,text)` | `9135680d4ed9bf46b4651320caf7b106` |
| D4 | `zella_form_lead_match` | `zella_meta_capture_lead(uuid,jsonb,text)` | `aaa1ee963b439f35899042b924081109` |
| D6 | `zella_caller_lead_match_guard` | `zella_ai_tool(text,uuid,text,jsonb,text)` | `292cb59edd14074f69b90a74572ac16b` |
| D6 | `zella_invitation_resend_authorization` | `zella_resend_invitation(uuid)` | `bc0872cbffde6dc83f1bb89943aef9bf` |
| D6 | `zella_staff_sms_dry_run` | `zella_claim_staff_sms(integer)` | `05a0f70f62564b8b033fec6d6637fd11` |
| D6 | `zella_staff_sms_dry_run` | `zella_dispatch_n8n()` | `48ebbf41429852c7f5a04a35bd09ff4f` |
| D6 | `zella_staff_sms_dry_run` | `zella_mark_staff_sms()` | `31ec5d253aa8d8c1a4e48daf593a0f22` |

Also: `zella_contact_key(uuid,text)` = `1672d9ff20360aff0a7a7c11d1418cfd` (D4 and #728 need it; from 7 Dec).

## E. Objects the cards create are absent

- `select s, to_regprocedure(s) from unnest(array[...]) s;` all null for:
  `zella_rollback_approval_use(text)`, `zella_rollback_approve(uuid,text,text)`, `zella_rollback_owner(uuid)`, `zella_route_inbound_sms_event(uuid)`, `zella_shared_number_stop(text,text,text)`, `zella_shared_sms_number()`, `zella_sms_e164(text)`, `zella_sms_stop_keyword(text)`, `zella_callback_call_guard()`, `zella_offer_code_attempt_allowed(uuid)`, `zella_provider_deletion_dispatch(uuid,bigint)`, `zella_provider_deletion_hold_trg()`, `zella_provider_deletion_result(uuid,text,text,bigint)`, `zella_provider_deletion_retry(uuid,uuid,text)`, `zella_admin_member_set_role(uuid,uuid,uuid,text,text,text)`, `zella_record_tenant_mismatch(jsonb)`, `zella_refuse_tenant_mismatch(jsonb)`, `zella_tenant_mismatch_clean(jsonb)`, `zella_tenant_mismatches_append_only()`, `zella_tenant_mismatches_fingerprint()`, `zella_dispatch_destination_guard()`, `zella_dispatch_destination_ok(uuid,uuid,text,text)`, `zella_sms_destination(text)`, `zella_admin_set_auto_reload_cap_max(uuid,bigint,text)`, `zella_auto_reload_cap_max(uuid)`, `zella_auto_reload_cap_max_for(uuid)`, `zella_admin_concurrent_call_reasons(uuid,timestamp with time zone,integer,uuid)`, `zella_admin_set_concurrent_calls(uuid,integer,text)`, `zella_concurrent_call_limit(uuid)`, `zella_industry_preset_copy(text,text[],jsonb,timestamp with time zone)`, `zella_preset_field_privacy_trg()`, `zella_billing_checkout_hold(uuid)`, `zella_billing_checkout_hold_bind(text,uuid)`, `zella_billing_checkout_release(uuid,text,text)`, `zella_billing_checkout_sweep_preparing(integer)`, `zella_billing_checkout_unhold(text)`, `zella_evidence_time(jsonb,text)`, `zella_merge_marker_time(uuid,jsonb)`, `zella_automation_attempts_cap_trg()`, `zella_call_attempts_ceiling()`, `zella_callback_attempts_cap_trg()`, `zella_claim_reminders_enveloped(integer,text)`, `zella_complete_reminder(uuid,uuid,text,boolean,text)`, `zella_skip_reminder(uuid,uuid,text,text)`, `zella_claim_followup_texts_enveloped(integer,text[])`, `zella_complete_followup_task(uuid,uuid,text,text,text,integer)`, `zella_followup_envelope_guard()`, `zella_skip_followup_task(uuid,uuid,text,text)`, `zella_form_consent_confirm_trg()`, `zella_form_detail_blocked(uuid,text,text,text,text)`, `zella_form_lead_release_keys(uuid,uuid,text[])`, `zella_form_lead_review(uuid,text,text,text,text,text,text,text,jsonb,jsonb,boolean)`, `zella_form_not_called_note(text)`, `zella_form_recent_submission(uuid,text,text,text)`, `zella_form_submission_lock(uuid,text,text)`, `zella_staff_sms_off_reason()`
- `select t, to_regclass(t) from unnest(array['public.rollback_approvals','public.inbound_sms_routes','public.tenant_mismatches','public.auto_reload_cap_overrides','public.concurrent_call_limit_reasons','public.billing_checkout_holds','public.zella_customer_merges','public.zella_callback_unverified_backfill','public.zella_call_attempts_cap_backup','public.calls_business_id_id_key','public.callbacks_business_call_idx','public.customers_business_id_id_key','public.customers_form_lead_key_idx','public.billing_checkouts_business_id_id_key']) t;` all null.
- `select migration, count(*) from public.zella_function_archive group by 1 order by 1;` (record it; no row for any card's file name).

## F. Live switches (all stay off; nothing here changes them)

- `select key, value from public.platform_settings where key ~ '_live$' or key in ('voice_max_concurrent_calls', 'sms_from_number') order by 1;` record; expected every `*_live` false (calls_live, sms_live, email_live and the rest).
- `select count(*) = 1 from vault.secrets where name = 'zella_contact_hash_key';` = true (existence only; never the value).

## G. Sizing and the per-card counts

- Row counts and sizes: `select relname, n_live_tup, pg_size_pretty(pg_total_relation_size(relid)) from pg_stat_user_tables where relname in ('calls', 'callbacks', 'customers', 'sms_messages', 'email_messages', 'appointments', 'appointment_reminders', 'followup_tasks', 'automations', 'businesses', 'billing_checkouts', 'provider_deletions', 'legal_holds', 'staff_notifications', 'duplicate_reviews') order by 1;`
- Call statuses in use (for each card's "no call in progress" check): `select status, count(*) from public.calls group by 1;`
- Card 03: `select count(*) filter (where c.id is not null and c.business_id <> cb.business_id) as other_business, count(*) filter (where c.id is null) as missing_call from public.callbacks cb left join public.calls c on c.id = cb.call_id where cb.call_id is not null;` expected `0|0`.
- Card 05: `select status, count(*) from public.provider_deletions group by 1;` and the active legal holds count (column names as production has them).
- Card 08: the two read-only queries of DEPLOY_ORDER "Dispatch destination" step 1 (history `texts|emails`, and queued rows that would fail: expected 0 rows).
- Card 10: `select to_regclass('public.pricing_plan_limits');` expected null.
- Card 12: `select count(*) from public.billing_checkouts;`
- Card 13 and D4: `select count(*) from public.customers;` (index build size).
- D1: the four counts of DEPLOY_ORDER "Callbacks: at most 2 attempts" step 2 (the third must be 0) and the industry count.
- D5: the backfill's BEFORE query as a count: `select count(*) from public.callbacks c left join public.calls k on k.id = c.call_id and k.business_id = c.business_id where c.customer_id is null and not c.contact_unverified and c.contact_number is not null and c.status not in ('completed', 'cancelled', 'needs_review') and c.created_by is distinct from 'staff' and (k.id is null or not coalesce(public.zella_digits(k.from_number) = public.zella_digits(c.contact_number), false));` (0 on 7 Dec).
- D6 (staff texts): the two queries of DEPLOY_ORDER "Team text alerts" (emergency texts in flight: 0 rows; pending: 0).
- `select state, count(*), max(now() - xact_start) from pg_stat_activity where datname = current_database() group by 1;` (record; long transactions matter for every card that locks a table).

## H. Edge functions and n8n (read only)

- Supabase `list_edge_functions`: name, version, updated_at of each. Compare with `docs/MEMORY.md` §3 and main (inventory.md, last section). In particular: is `provider-deletions` deployed, and which version (card 05a).
- n8n, read only (`search_workflows`, `get_workflow_details`): active state and last update of Event Router (card 02b: must be the version before #714), SMS Sender, Email Sender, Follow-up Texts, Follow-up Emails, Staff Texts (D6), Calendar Sync, Voice Rules, Assistant Tools, Brain Tools, Appointment Booking, Outbound Calls, Review Replies, Knowledge, Call Intelligence. No publish, no execute, no test run.

## Evidence

Save every result (values, no customer data) as `evidence/0.md`, as on 7 Dec. Then the owner approves the next card.
