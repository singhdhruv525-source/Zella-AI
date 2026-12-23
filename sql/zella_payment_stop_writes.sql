-- Zella Voice: the failed payment stop, part R12b: members' writes are refused while the business is stopped (#169
-- rebuild, docs/admin/PR169_REBUILD_PLAN.md section 5; owner decisions D-112, D-124, D-125 and D-132 of 5 Dec 2026;
-- rules BIL-6, NN-6, NN-8, ARC-2, ARC-7, TEN-3, DB-12).
-- Purpose: while a business is stopped for a failed plan payment (zella_payment_stop, sql/zella_payment_stop.sql) and
-- the live switch payment_stop_live is on, a member's write to the business's data is refused with the stable code
-- PAYMENT_REQUIRED (D-124). While the switch is off nothing is refused: each such write is only counted in
-- payment_stop_events as a dry run (area writes, D-125). Paying the current invoice ends it at once.
--   payment_stop_tables: one list of every table that holds a business's rows (business_id, and businesses itself),
--     each guarded or not, with the reason. The guard trigger zella_payment_stop_guard is created from it on every
--     guarded table (89); the others are never guarded, because they are opt-outs and consent (NN-8), paying and
--     billing, the person's own settings and notices, legal duties, support and leaving (data requests, exports,
--     cancellation, PRV-5, SUP-5; D-132), records the server writes, or Zella Voice platform data. Applying refuses
--     (VERSION_MISMATCH) when a table with business_id is in neither list, so a new table is decided on, never missed.
--   zella_payment_stop_guard (trigger, before insert, update or delete, each row): refuses only a write made in a
--     member's own session (a signed in person, the app, the CRM and the functions they call). Never refused: the
--     server key (the AI receptionist, webhooks, workers), Zella Voice admins (an active platform_admins row), writes a
--     trigger makes for another write (pg_trigger_depth above 1), writes inside the consent and data request
--     functions (zella_consent_record, zella_consent_revoke, zella_record_consent, zella_unsubscribe_email,
--     zella_log_data_rights_request, zella_fulfil_data_rights_request, zella_reject_data_rights_request,
--     zella_erase_customer), a customer change that only sets the opt-out fields (do_not_call, do_not_sms,
--     do_not_email, do_not_contact, email_suppressed_at, email_suppressed_reason, updated_at), a member taken off the
--     team (status from active to anything else; D-132: invitations are refused), and a person's own availability
--     (accepts_work, away_until, sms_alerts on their own business_members row). Sign-in and two-step setup write no
--     business table.
-- Who can do what after it: members keep reading everything and paying; nothing else changes for anyone while the
-- switch is off. payment_stop_tables is server only (row security on, no policies, SEC-7).
--   zella_invite_email_gate (sql/zella_invite_email_gate.sql's version, archived first, one exact text change; CodeAnt
--     on #676): refuses PAYMENT_REQUIRED while the invitation's business is stopped, so no invitation email goes out
--     (staff-invite asks it right before every email and finalizes only after). The app's acceptance function
--     zella_accept_staff_invitations_v2 is allowed like zella_accept_staff_invitations (an invitation sent before the
--     stop can still be accepted, D-211).
-- Dependencies: sql/zella_payment_stop.sql (R12a) and sql/zella_invite_email_gate.sql (built, not applied: apply both
-- first).
-- Version guard (DB-3): R12a's two functions exactly its version, this file's function absent or exactly this file's
-- version, and the invitation email gate exactly its file's version or this file's, otherwise VERSION_MISMATCH and
-- nothing changes. Only the invitation email gate is replaced (archived). Read committed only, under the
-- zella_schema_change lock. Safe to run twice.
-- Verify: tests/payment_stop_writes/run.sh; select count(*) from pg_trigger where tgname = 'zella_payment_stop_guard'; (89).
-- Rollback: sql/rollback/zella_payment_stop_writes_rollback.sql. Needs the owner's approval before production (NN-4).
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- every table lock below waits at most 5 seconds (backend review of #735; SCL-4, REL-3): the guard triggers lock 89
-- tables, calls and appointments among them, on the voice path; when one is busy the file fails, changing nothing, and
-- is run again when quiet, rather than queueing every write behind it
set local lock_timeout = '5s';
do $$
declare f record;
  want constant jsonb := '{
    "public.zella_payment_stop(uuid)": "adab91fd1a350efda09b86933f21437d",
    "public.zella_payment_stop_note(uuid,text)": "72b0acfbc261b987e0bea44ff338b020"
  }';
begin
  for f in select key as sig, value #>> '{}' as md from jsonb_each(want) loop
    if to_regprocedure(f.sig) is null or md5(pg_get_functiondef(f.sig::regprocedure)) <> f.md then
      raise exception 'VERSION_MISMATCH: apply sql/zella_payment_stop.sql first (% is missing or another version)', f.sig;
    end if;
  end loop;
  if to_regprocedure('public.zella_payment_stop_guard()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_payment_stop_guard()'))) <> '33e468cdca4f107ce88ec5d4a61a73f7' then
    raise exception 'VERSION_MISMATCH: public.zella_payment_stop_guard() exists and is not this file''s version';
  end if;
  if to_regprocedure('public.zella_owner_set_fallback_number(uuid,text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_owner_set_fallback_number(uuid,text)'))) <> '43c46bce82c5fe24ff3e3ede5572114b' then
    raise exception 'VERSION_MISMATCH: public.zella_owner_set_fallback_number(uuid,text) exists and is not this file''s version';
  end if;
  -- the invitation email gate (sql/zella_invite_email_gate.sql) is changed below: its version, or this file's
  if to_regclass('public.zella_function_archive') is null or to_regprocedure('public.zella_invite_email_gate(uuid,uuid)') is null
     or md5(pg_get_functiondef(to_regprocedure('public.zella_invite_email_gate(uuid,uuid)'))) not in ('7bb7a7f7e9a2262a75e0f43209b30f37', 'c39bee09345cefbc0b32271ac6d6720a') then
    raise exception 'VERSION_MISMATCH: apply sql/zella_invite_email_gate.sql first (zella_invite_email_gate is missing or another version)';
  end if;
end $$;

-- the one list (D-124): guarded, or not and why. Owner decision D-258 (7 Dec 2026): #727 (sql/zella_sms_stop_line.sql,
-- applied 7 Dec 2026) may have made it first, with its own row. An existing list must have exactly this shape (the same
-- check #727 makes), else VERSION_MISMATCH. Whether this file makes the list, and each row it adds, is recorded (an
-- ownership marker in zella_function_archive, as #727 does), so the rollback removes only what this file made
-- (DB-4, NN-10): #727's list and row stay, and #727's own exact rollback still runs.
do $$
declare t regclass := to_regclass('public.payment_stop_tables'); v_shape text; v_sec text; v_path text := current_setting('search_path');
begin
  if t is not null then
    perform set_config('search_path', 'public', true);   -- the definitions below print names the same way wherever it runs
    select md5(string_agg(x, ',' order by x)) into v_shape from (
      select a.attname || format_type(a.atttypid, a.atttypmod) || a.attnotnull || coalesce(pg_get_expr(d.adbin, d.adrelid), '') x
        from pg_attribute a left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
       where a.attrelid = t and a.attnum > 0 and not a.attisdropped
      union all select pg_get_constraintdef(c.oid) from pg_constraint c where c.conrelid = t
      union all select pg_get_indexdef(i.indexrelid) from pg_index i where i.indrelid = t
      union all select g.tgname::text from pg_trigger g where g.tgrelid = t and not g.tgisinternal) s;
    select md5((c.relowner = (select oid from pg_roles where rolname = current_user))::text || '|'
               || coalesce((select string_agg(case when a.grantee = 0 then 'PUBLIC' else pg_get_userbyid(a.grantee) end || ':'
                                              || a.privilege_type || ':' || a.is_grantable, ','
                                              order by case when a.grantee = 0 then 'PUBLIC' else pg_get_userbyid(a.grantee) end, a.privilege_type)
                              from aclexplode(c.relacl) a where a.grantee <> c.relowner), '') || '|' || c.relrowsecurity || '|' || c.relforcerowsecurity || '|'
               || coalesce(obj_description(c.oid, 'pg_class'), '') || '|'
               || coalesce((select string_agg(p.polname || p.polpermissive::text || p.polcmd::text || coalesce(pg_get_expr(p.polqual, p.polrelid), '')
                                              || coalesce(pg_get_expr(p.polwithcheck, p.polrelid), ''), ',' order by p.polname)
                              from pg_policy p where p.polrelid = c.oid), ''))
      into v_sec from pg_class c where c.oid = t;
    perform set_config('search_path', v_path, true);
    if v_shape is distinct from 'fea36dd1f7392465ef280286c2881aa3' or v_sec is null
       -- or with the two step sign in policy sql/zella_mfa_policy_gap.sql added on 12 Dec 2026 (production since then)
       or v_sec not in ('a8887abf4ccbe74989681db0e78ede79', '79b6cfe9b6bddac8295ad722c0345a61') then
      raise exception 'VERSION_MISMATCH: a different payment_stop_tables already exists';
    end if;
  end if;
end $$;
do $$ begin
  if to_regclass('public.payment_stop_tables') is null then
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_payment_stop_writes', 'created: table payment_stop_tables', 'created by this migration', md5('created'))
    on conflict (migration, signature) do nothing;
  end if;
end $$;
create table if not exists public.payment_stop_tables (
  table_name text primary key,
  guarded boolean not null,
  why text not null
);
comment on table public.payment_stop_tables is
  'Zella Voice failed payment stop: every table with a business''s rows, guarded or not and why (sql/zella_payment_stop_writes.sql)';
alter table public.payment_stop_tables enable row level security;
revoke all on table public.payment_stop_tables from public, anon, authenticated, service_role;
grant select on table public.payment_stop_tables to service_role;
create temp table zella_payment_stop_writes_rows (table_name text primary key, guarded boolean not null, why text not null) on commit drop;
insert into zella_payment_stop_writes_rows (table_name, guarded, why) values
    ('agent_config_versions', true, 'business data'),
    ('ai_agent_configs', true, 'business data'),
    ('ai_agents', true, 'business data'),
    ('ai_answer_reports', true, 'business data'),
    ('appointments', true, 'business data'),
    ('assignment_rules', true, 'business data'),
    ('automation_channel_reviews', true, 'business data'),
    ('automations', true, 'business data'),
    ('blocked_times', true, 'business data'),
    ('business_capabilities', true, 'business data'),
    ('business_closures', true, 'business data'),
    ('business_hours', true, 'business data'),
    ('business_invitations', true, 'business data'),
    ('business_languages', true, 'business data'),
    ('business_members', true, 'business data'),
    ('business_modules', true, 'business data'),
    ('business_recording_policies', true, 'business data'),
    ('business_report_schedules', true, 'business data'),
    ('business_verification_documents', true, 'business data'),
    ('business_voice', true, 'business data'),
    ('businesses', true, 'business data'),
    ('calendar_connections', true, 'business data'),
    ('call_insights', true, 'business data'),
    ('call_messages', true, 'business data'),
    ('callback_attempts', true, 'business data'),
    ('callbacks', true, 'business data'),
    ('calls', true, 'business data'),
    ('conversation_messages', true, 'business data'),
    ('conversation_notes', true, 'business data'),
    ('conversations', true, 'business data'),
    ('crm_record_files', true, 'business data'),
    ('crm_record_secrets', true, 'business data'),
    ('crm_record_types', true, 'business data'),
    ('crm_records', true, 'business data'),
    ('crm_tasks', true, 'business data'),
    ('cross_sell_rules', true, 'business data'),
    ('customer_charge_payments', true, 'business data'),
    ('customer_charges', true, 'business data'),
    ('customer_pending_changes', true, 'business data'),
    ('customer_relationships', true, 'business data'),
    ('customer_requests', true, 'business data'),
    ('customers', true, 'business data'),
    ('duplicate_reviews', true, 'business data'),
    ('email_messages', true, 'business data'),
    ('followup_tasks', true, 'business data'),
    ('google_lead_keys', true, 'business data'),
    ('integration_secrets', true, 'business data'),
    ('integrations', true, 'business data'),
    ('knowledge_gaps', true, 'business data'),
    ('knowledge_items', true, 'business data'),
    ('knowledge_versions', true, 'business data'),
    ('lead_questions', true, 'business data'),
    ('lead_rules', true, 'business data'),
    ('live_notices', true, 'business data'),
    ('message_drafts', true, 'business data'),
    ('message_templates', true, 'business data'),
    ('meta_connections', true, 'business data'),
    ('meta_templates', true, 'business data'),
    ('on_call_settings', true, 'business data'),
    ('on_call_shifts', true, 'business data'),
    ('quotes', true, 'business data'),
    ('record_approvals', true, 'business data'),
    ('record_credits', true, 'business data'),
    ('record_exceptions', true, 'business data'),
    ('record_inspections', true, 'business data'),
    ('record_milestones', true, 'business data'),
    ('recurring_plans', true, 'business data'),
    ('recurring_visits', true, 'business data'),
    ('resource_needs', true, 'business data'),
    ('resources', true, 'business data'),
    ('restaurant_tables', true, 'business data'),
    ('review_sources', true, 'business data'),
    ('reviews', true, 'business data'),
    ('sensitive_approvals', true, 'business data'),
    ('sms_messages', true, 'business data'),
    ('social_flows', true, 'business data'),
    ('spam_incidents', true, 'business data'),
    ('spam_list_entries', true, 'business data'),
    ('spam_settings', true, 'business data'),
    ('staff_handovers', true, 'business data'),
    ('staff_members', true, 'business data'),
    ('table_blocks', true, 'business data'),
    ('table_combinations', true, 'business data'),
    ('table_states', true, 'business data'),
    ('time_off_requests', true, 'business data'),
    ('waitlist_entries', true, 'business data'),
    ('website_forms', true, 'business data'),
    ('website_pages', true, 'business data'),
    ('website_sources', true, 'business data'),
    ('activation_tests', false, 'Zella Voice platform data'),
    ('ai_call_verification_failures', false, 'written by the server, or a record of another write'),
    ('ai_eval_cases', false, 'Zella Voice platform data'),
    ('ai_eval_runs', false, 'Zella Voice platform data'),
    ('ai_response_samples', false, 'written by the server, or a record of another write'),
    ('ai_tool_calls', false, 'written by the server, or a record of another write'),
    ('allowance_buckets', false, 'paying and billing'),
    ('appointment_confirmation_codes', false, 'written by the server, or a record of another write'),
    ('appointment_reminders', false, 'written by the server, or a record of another write'),
    ('appointment_reschedule_links', false, 'written by the server, or a record of another write'),
    ('assistant_deliveries', false, 'written by the server, or a record of another write'),
    ('audit_logs', false, 'written by the server, or a record of another write'),
    ('auto_reload_settings', false, 'paying and billing'),
    ('automation_dead_letters', false, 'written by the server, or a record of another write'),
    ('automation_events', false, 'written by the server, or a record of another write'),
    ('automation_runs', false, 'written by the server, or a record of another write'),
    ('billing_checkouts', false, 'paying and billing'),
    ('billing_disputes', false, 'paying and billing'),
    ('billing_email_intents', false, 'paying and billing'),
    ('billing_events', false, 'paying and billing'),
    ('billing_invoices', false, 'paying and billing'),
    ('billing_outbox', false, 'paying and billing'),
    ('billing_periods', false, 'paying and billing'),
    ('billing_plan_changes', false, 'paying and billing'),
    ('billing_quarantine', false, 'paying and billing'),
    ('billing_refunds', false, 'paying and billing'),
    ('billing_stripe_links', false, 'paying and billing'),
    ('business_deletion_requests', false, 'legal duties, support and leaving (PRV-5, SUP-5)'),
    ('business_export_jobs', false, 'legal duties, support and leaving (PRV-5, SUP-5)'),
    ('business_message_only', false, 'Zella Voice platform data'),
    ('business_phone_numbers', false, 'Zella Voice platform data'),
    ('business_plans', false, 'paying and billing'),
    ('business_report_runs', false, 'written by the server, or a record of another write'),
    ('business_usage_preferences', false, 'paying and billing'),
    ('calendar_sync_queue', false, 'written by the server, or a record of another write'),
    ('config_migration_snapshots', false, 'written by the server, or a record of another write'),
    ('contact_consents', false, 'opt-outs and consent (NN-8)'),
    ('crm_record_events', false, 'written by the server, or a record of another write'),
    ('customer_consents', false, 'opt-outs and consent (NN-8)'),
    ('data_rights_requests', false, 'legal duties, support and leaving (PRV-5, SUP-5)'),
    ('email_events', false, 'written by the server, or a record of another write'),
    ('email_unsubscribe_tokens', false, 'opt-outs and consent (NN-8)'),
    ('google_lead_events', false, 'written by the server, or a record of another write'),
    ('identity_verification_events', false, 'written by the server, or a record of another write'),
    ('industry_automation_runs', false, 'written by the server, or a record of another write'),
    ('job_dispatch', false, 'written by the server, or a record of another write'),
    ('lead_submissions', false, 'written by the server, or a record of another write'),
    ('ledger_operation_keys', false, 'paying and billing'),
    ('legal_acceptances', false, 'paying and billing'),
    ('legal_holds', false, 'Zella Voice platform data'),
    ('live_switch_requests', false, 'Zella Voice platform data'),
    ('live_switch_stop_asks', false, 'Zella Voice platform data'),
    ('meta_contacts', false, 'written by the server, or a record of another write'),
    ('meta_events', false, 'written by the server, or a record of another write'),
    ('meta_outbox', false, 'written by the server, or a record of another write'),
    ('money_ledger', false, 'paying and billing'),
    ('notification_preferences', false, 'the person''s own settings and notices'),
    ('notifications', false, 'the person''s own settings and notices'),
    ('number_orders', false, 'Zella Voice platform data'),
    ('oauth_states', false, 'written by the server, or a record of another write'),
    ('offer_events', false, 'paying and billing'),
    ('offer_redemptions', false, 'paying and billing'),
    ('on_call_reminders_sent', false, 'written by the server, or a record of another write'),
    ('owner_onboarding', false, 'paying and billing'),
    ('owner_onboarding_sections', false, 'paying and billing'),
    ('owner_onboarding_steps', false, 'paying and billing'),
    ('pack_purchases', false, 'paying and billing'),
    ('payment_stop_events', false, 'written by the server, or a record of another write'),
    ('payments', false, 'paying and billing'),
    ('platform_alerts', false, 'Zella Voice platform data'),
    ('platform_emails', false, 'Zella Voice platform data'),
    ('provider_deletions', false, 'written by the server, or a record of another write'),
    ('provisioning_steps', false, 'written by the server, or a record of another write'),
    ('retention_purge_runs', false, 'Zella Voice platform data'),
    ('spam_incident_events', false, 'written by the server, or a record of another write'),
    ('staff_notifications', false, 'the person''s own settings and notices'),
    ('store_lookup_guards', false, 'written by the server, or a record of another write'),
    ('subscriptions', false, 'paying and billing'),
    ('support_ticket_messages', false, 'legal duties, support and leaving (PRV-5, SUP-5)'),
    ('support_tickets', false, 'legal duties, support and leaving (PRV-5, SUP-5)'),
    ('table_events', false, 'written by the server, or a record of another write'),
    ('usage_charges', false, 'paying and billing'),
    ('usage_processing_issues', false, 'paying and billing'),
    ('usage_records', false, 'paying and billing'),
    ('usage_threshold_events', false, 'paying and billing'),
    ('usage_thresholds', false, 'paying and billing'),
    ('waitlist_offer_links', false, 'written by the server, or a record of another write'),
    ('workflow_executions', false, 'written by the server, or a record of another write'),
    ('zella_milestones', false, 'written by the server, or a record of another write'),
    -- #726's merge ledger (sql/zella_merge_ledger.sql, applied 8 Dec 2026): only zella_merge_customers writes it, a record
    -- of the customer merge, which customers' own guard already refuses while the business is stopped
    ('zella_customer_merges', false, 'written by the server, or a record of another write'),
    -- the other tables with business_id the 8 Dec 2026 deploy made (docs/admin/handoff/deploy-8dec/); no member writes any
    -- of them directly, so none is guarded:
    --   inbound_sms_routes (sql/zella_shared_number_stop.sql): one row per inbound text event, written only by the Event
    --   Router's handler zella_route_inbound_sms_event with the server key
    ('inbound_sms_routes', false, 'written by the server, or a record of another write'),
    --   auto_reload_cap_overrides (sql/zella_auto_reload_cap_max.sql): a Zella Voice owner's highest auto reload limit for
    --   the business, written only by zella_admin_set_auto_reload_cap_max (an admin, never refused here)
    ('auto_reload_cap_overrides', false, 'paying and billing'),
    --   billing_checkout_holds (sql/zella_checkout_never_sent.sql): billing-api's short hold on a preparing Stripe
    --   Checkout (server key); paying must keep working while the business is stopped
    ('billing_checkout_holds', false, 'paying and billing'),
    --   concurrent_call_limit_reasons (sql/zella_calls_at_same_time.sql): a Zella Voice owner's reason for a business's
    --   calls-at-the-same-time limit, written only by zella_admin_set_concurrent_calls with its audit row
    ('concurrent_call_limit_reasons', false, 'Zella Voice platform data'),
    -- the 45 tables made after this file was written (deploy queue repair, 15 Dec 2026), decided by the same rules (D-124)
    ('backup_20261104_records', false, 'written by the server, or a record of another write'),
    ('backup_20261104_types', false, 'written by the server, or a record of another write'),
    ('billing_checkout_addons', false, 'paying and billing'),
    ('billing_extra_lines', false, 'paying and billing'),
    ('billing_next_bill_previews', false, 'paying and billing'),
    ('billing_owner_requests', false, 'paying and billing'),
    ('billing_payment_consents', false, 'paying and billing'),
    ('book_anyway_uses', true, 'business data'),
    ('business_addon_notices', false, 'paying and billing'),
    ('business_addon_requests', false, 'paying and billing'),
    ('business_addons', false, 'paying and billing'),
    ('business_book_anyway', true, 'business data'),
    ('business_document_links', false, 'written by the server, or a record of another write'),
    ('business_documents', false, 'written by the server, or a record of another write'),
    ('business_email_domain_removals', false, 'written by the server, or a record of another write'),
    ('business_email_mailbox_links', false, 'Zella Voice platform data'),
    ('business_email_senders', true, 'business data'),
    ('business_plan_discount_receipts', false, 'paying and billing'),
    ('business_plan_discounts', false, 'paying and billing'),
    ('business_staff_notes', false, 'Zella Voice platform data'),
    ('business_texting_pauses', false, 'opt-outs and consent (NN-8)'),
    ('call_samples', false, 'written by the server, or a record of another write'),
    ('custom_plan_requests', false, 'paying and billing'),
    ('discount_approvals', false, 'paying and billing'),
    ('emergency_ack_alerts', false, 'written by the server, or a record of another write'),
    ('location_close_moves', true, 'business data'),
    ('location_extra_periods', false, 'paying and billing'),
    ('location_go_live_checks', true, 'business data'),
    ('location_number_choices', true, 'business data'),
    ('location_number_holds', false, 'written by the server, or a record of another write'),
    ('location_requests', false, 'paying and billing'),
    ('location_settings', true, 'business data'),
    ('location_test_calls', true, 'business data'),
    ('locations', true, 'business data'),
    ('member_locations', true, 'business data'),
    ('ownership_transfers', false, 'legal duties, support and leaving (PRV-5, SUP-5)'),
    ('price_change_notices', false, 'paying and billing'),
    ('released_phone_ids', false, 'written by the server, or a record of another write'),
    ('released_phone_numbers', false, 'written by the server, or a record of another write'),
    ('resource_reservations', true, 'business data'),
    ('setup_test_calls', true, 'business data'),
    ('staff_locations', true, 'business data'),
    ('support_access_grants', false, 'legal duties, support and leaving (PRV-5, SUP-5)'),
    ('texting_registrations', true, 'business data'),
    ('zella_call_attempts_cap_backup', false, 'written by the server, or a record of another write'),
    -- the 4 tables with business_id made after the 15 Dec repair (#746; the owner approved each one, 20 Dec 2026, "builder
    -- proposes"); no member writes any of them directly (server only, no grants to signed in people), so none is guarded:
    --   business_messaging_profiles (sql/zella_messaging_profiles.sql): the business's own texting profile at the phone
    --   carrier, made and kept by the server
    ('business_messaging_profiles', false, 'written by the server, or a record of another write'),
    --   texting_registration_details (sql/zella_texting_details.sql): the carrier registration's details, a legal step;
    --   texts stay off while the business is stopped, so letting it continue harms nothing and helps it restart
    ('texting_registration_details', false, 'legal duties, support and leaving (PRV-5, SUP-5)'),
    --   business_ai_models (sql/zella_business_ai_model.sql): the AI model a Zella Voice owner chose for the business
    ('business_ai_models', false, 'Zella Voice platform data'),
    --   call_recording_optouts (sql/zella_recording_per_plan.sql): callers who asked not to be recorded; an opt out is
    --   never refused
    ('call_recording_optouts', false, 'opt-outs and consent (NN-8)'),
    -- the 2 tables with business_id of the 20 Dec 2026 deploy groups B and A (the owner approved each, 20 Dec 2026); no
    -- member writes either directly (server only, no grants to signed in people), so neither is guarded:
    --   call_costs (sql/zella_call_costs.sql): each call's cost as the voice provider reported it, a record the server writes
    ('call_costs', false, 'written by the server, or a record of another write'),
    --   plan_change_verifications (sql/zella_owner_plan_change.sql): the code an owner confirms when Zella Voice staff
    --   change their plan; paying must keep working while the business is stopped
    ('plan_change_verifications', false, 'paying and billing')
    -- (irs_ein_prefixes, also new, holds no business's rows: no business_id, so it is not listed)
    ;
-- the ledger's row is listed only once its table exists: if sql/zella_merge_ledger.sql is applied after this file, run
-- this file again (safe twice) and it adds the row, recorded as its own; if the ledger is rolled back later, running
-- this file again removes that row (below)
-- the same for the four tables of the 8 Dec 2026 deploy: each row only once its table exists, so the file still applies
-- on a state from before them, and a run after them adds the rows, recorded as its own
delete from zella_payment_stop_writes_rows
 where table_name in ('zella_customer_merges', 'inbound_sms_routes', 'auto_reload_cap_overrides', 'billing_checkout_holds', 'concurrent_call_limit_reasons')
   and to_regclass('public.' || quote_ident(table_name)) is null;
-- and the 45 of 15 Dec 2026, each only once its table exists (an isolated copy from before them still applies)
delete from zella_payment_stop_writes_rows
 where table_name in ('backup_20261104_records','backup_20261104_types','billing_checkout_addons','billing_extra_lines','billing_next_bill_previews','billing_owner_requests','billing_payment_consents','book_anyway_uses','business_addon_notices','business_addon_requests','business_addons','business_book_anyway','business_document_links','business_documents','business_email_domain_removals','business_email_mailbox_links','business_email_senders','business_plan_discount_receipts','business_plan_discounts','business_staff_notes','business_texting_pauses','call_samples','custom_plan_requests','discount_approvals','emergency_ack_alerts','location_close_moves','location_extra_periods','location_go_live_checks','location_number_choices','location_number_holds','location_requests','location_settings','location_test_calls','locations','member_locations','ownership_transfers','price_change_notices','released_phone_ids','released_phone_numbers','resource_reservations','setup_test_calls','staff_locations','support_access_grants','texting_registrations','zella_call_attempts_cap_backup')
   and to_regclass('public.' || quote_ident(table_name)) is null;
-- and the 4 of #746 (20 Dec 2026), each only once its table exists
delete from zella_payment_stop_writes_rows
 where table_name in ('business_messaging_profiles', 'texting_registration_details', 'business_ai_models', 'call_recording_optouts')
   and to_regclass('public.' || quote_ident(table_name)) is null;
-- and the 2 of the 20 Dec 2026 deploy, each only once its table exists
delete from zella_payment_stop_writes_rows
 where table_name in ('call_costs', 'plan_change_verifications')
   and to_regclass('public.' || quote_ident(table_name)) is null;
do $$
declare v text;
begin
  -- a row this file added (its record above) whose table is gone since, as when #726's merge ledger is rolled back
  -- after this file listed zella_customer_merges: the row and its record are removed, so the check below doesn't stop
  -- the next run on it. A row for a missing table that this file didn't add stays, and that check stops the file
  -- (CodeAnt on #735)
  with gone as (
    delete from public.zella_function_archive a using public.payment_stop_tables l
     where a.migration = 'zella_payment_stop_writes' and a.signature = 'created: payment_stop_tables row ' || l.table_name
       and to_regclass('public.' || quote_ident(l.table_name)) is null
    returning l.table_name)
  delete from public.payment_stop_tables l using gone g where l.table_name = g.table_name;
  -- a row already there for one of these tables must be this file's exactly (kept as it is otherwise, another file's
  -- decision would be taken as this file's and removed by its rollback)
  select string_agg(l.table_name, ', ' order by l.table_name) into v from public.payment_stop_tables l join zella_payment_stop_writes_rows w using (table_name)
   where (l.guarded, l.why) is distinct from (w.guarded, w.why);
  if v is not null then raise exception 'VERSION_MISMATCH: payment_stop_tables holds other values for %', v; end if;
  -- the rows this file adds, each recorded as this file's, with the values it wrote (the rollback refuses a row changed
  -- since, rather than delete a later decision; DB-4)
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  select 'zella_payment_stop_writes', 'created: payment_stop_tables row ' || w.table_name,
         format('created by this migration: guarded %s, %s', w.guarded, w.why), md5(format('created by this migration: guarded %s, %s', w.guarded, w.why))
    from zella_payment_stop_writes_rows w where not exists (select 1 from public.payment_stop_tables l where l.table_name = w.table_name)
  on conflict (migration, signature) do nothing;
  insert into public.payment_stop_tables (table_name, guarded, why)
  select w.table_name, w.guarded, w.why from zella_payment_stop_writes_rows w
   where not exists (select 1 from public.payment_stop_tables l where l.table_name = w.table_name);
end $$;

do $$
declare v_missing text;
begin
  select string_agg(t, ', ' order by t) into v_missing from (
    select c.relname::text t from pg_class c join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'public' and c.relkind in ('r', 'p') and not c.relispartition
       and exists (select 1 from pg_attribute a where a.attrelid = c.oid and a.attname = 'business_id' and not a.attisdropped)
    union select 'businesses') x
   where not exists (select 1 from public.payment_stop_tables l where l.table_name = x.t);
  if v_missing is not null then
    raise exception 'VERSION_MISMATCH: decide whether these tables are guarded first: %', v_missing;
  end if;
  select string_agg(table_name, ', ' order by table_name) into v_missing from public.payment_stop_tables l
   where to_regclass('public.' || quote_ident(l.table_name)) is null;
  if v_missing is not null then
    raise exception 'VERSION_MISMATCH: these listed tables are missing: %', v_missing;
  end if;
end $$;

create or replace function public.zella_payment_stop_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_new jsonb; v_old jsonb; v_business uuid; v_dest uuid; v jsonb; v_ctx text;
  v_optout constant text[] := array['do_not_call', 'do_not_sms', 'do_not_email', 'do_not_contact', 'email_suppressed_at',
                                    'email_suppressed_reason', 'updated_at'];
  v_own constant text[] := array['accepts_work', 'away_until', 'sms_alerts'];
begin
  -- a write a trigger makes for another write follows that write's answer
  if pg_trigger_depth() > 1 then return coalesce(new, old); end if;
  -- an invitation sent or sent again by the server key (staff-invite: zella_staff_invite_finalize, _resend) is refused
  -- while the business is stopped, like a member's own invitation (D-132; owner, 5 Dec 2026)
  if tg_table_name = 'business_invitations' and tg_op <> 'DELETE' then
    get diagnostics v_ctx = pg_context;
    if v_ctx ~ 'function (public\.)?(zella_staff_invite_resend|zella_staff_invite_finalize)\(' then
      perform pg_advisory_xact_lock_shared(hashtextextended('zella_live_switch:payment_stop_live:', 0));
      v := public.zella_payment_stop_note(new.business_id, 'writes');
      if (v ->> 'enforced')::boolean then
        raise exception 'PAYMENT_REQUIRED' using detail = 'The plan payment failed; nothing can be added or changed until it is paid.';
      end if;
      return new;
    end if;
  end if;
  -- only a member's own session: never the server key (AI receptionist, webhooks, workers) or a signed out caller
  if auth.uid() is null or coalesce(auth.jwt() ->> 'role', '') <> 'authenticated' then return coalesce(new, old); end if;
  -- never Zella Voice admins
  if exists (select 1 from public.platform_admins pa where pa.user_id = auth.uid() and pa.is_active) then return coalesce(new, old); end if;
  if tg_op <> 'DELETE' then v_new := to_jsonb(new); end if;
  if tg_op <> 'INSERT' then v_old := to_jsonb(old); end if;
  -- the business that owns the row (before an update: the row's own business, never one the write names)
  v_business := (coalesce(v_old, v_new) ->> case when tg_table_name = 'businesses' then 'id' else 'business_id' end)::uuid;
  if v_business is null then return coalesce(new, old); end if;
  -- only a member of that business is ever answered PAYMENT_REQUIRED: anyone else's write is left to row security, which
  -- refuses it as before, so the answer never tells another business whether this one is stopped (tenant pass on #676,
  -- TEN-3, NN-1, SEC-14). Before an insert, row security's check runs after this trigger.
  if not public.zella_is_member(v_business) then return coalesce(new, old); end if;
  if tg_op = 'UPDATE' then
    -- an opt-out stays allowed (NN-8), and only an opt-out: no opt-out field is cleared and no suppression lifted or
    -- reworded here, since an opt-in needs the consent flow (COM-1, PRV-6; CodeAnt on #676)
    if tg_table_name = 'customers' and v_new - v_optout = v_old - v_optout
       and not exists (select 1 from unnest(array['do_not_call', 'do_not_sms', 'do_not_email', 'do_not_contact']) c
                        where coalesce((v_old ->> c)::boolean, false) and not coalesce((v_new ->> c)::boolean, false))
       and (v_old ->> 'email_suppressed_at' is null
            or (v_new ->> 'email_suppressed_at' is not distinct from v_old ->> 'email_suppressed_at'
                and v_new ->> 'email_suppressed_reason' is not distinct from v_old ->> 'email_suppressed_reason')) then
      return new;
    end if;
    if tg_table_name = 'business_members' then
      -- taking someone off the team (security), and a person's own availability (their own profile)
      if v_new - 'status' = v_old - 'status' and v_old ->> 'status' = 'active' and v_new ->> 'status' <> 'active' then return new; end if;
      if v_old ->> 'user_id' = auth.uid()::text and v_new - v_own = v_old - v_own then return new; end if;
    end if;
  end if;
  -- writes inside these functions stay allowed: consent and data requests (NN-8, PRV-5); the app's own offboarding,
  -- which checks its caller (an owner or admin of that business) and suspends the member, stops their new work and
  -- releases their open work (D-124, D-132; CodeAnt on #676); and, by the owner's decisions of 5 Dec 2026, what only
  -- takes access away or keeps calls reaching a person: cancelling a pending invitation, disconnecting a calendar, a
  -- store or the business email, accepting an invitation sent before the stop (the new member's own writes are refused
  -- like everyone's), and changing only the fallback number (zella_owner_set_fallback_number, below)
  get diagnostics v_ctx = pg_context;
  if v_ctx ~ 'function (public\.)?(zella_consent_record|zella_consent_revoke|zella_record_consent|zella_unsubscribe_email|zella_log_data_rights_request|zella_fulfil_data_rights_request|zella_reject_data_rights_request|zella_erase_customer|zella_offboard_member|zella_cancel_invitation|zella_calendar_disconnect|zella_store_disconnect|zella_business_email_disconnect|zella_accept_my_invitations|zella_accept_staff_invitations|zella_accept_staff_invitations_v2|zella_owner_set_fallback_number)\(' then
    return coalesce(new, old);
  end if;
  -- the stop switch's own lock, taken shared and held to the commit (as the invitation email gate does): a switch
  -- change (zella_live_switch_lock, exclusive) waits for this write, and a write after it sees the new state (CodeAnt
  -- on #676)
  perform pg_advisory_xact_lock_shared(hashtextextended('zella_live_switch:payment_stop_live:', 0));
  -- counted for a dry run; a refused write rolls back with its count, so while enforced writes are refused, not counted
  -- (calls and automations, never refused by an error, are; CodeAnt on #676)
  v := public.zella_payment_stop_note(v_business, 'writes');
  if (v ->> 'enforced')::boolean then
    raise exception 'PAYMENT_REQUIRED' using detail = 'The plan payment failed; nothing can be added or changed until it is paid.';
  end if;
  -- an update that moves the row to another business is checked against that business too, so a member of both can't
  -- add to a stopped business by moving a row into it; again only when the caller is a member of the destination, so a
  -- non-member still gets row security's answer and learns nothing (CodeAnt on #676)
  if tg_op = 'UPDATE' then
    v_dest := (v_new ->> case when tg_table_name = 'businesses' then 'id' else 'business_id' end)::uuid;
    if v_dest is not null and v_dest is distinct from v_business and public.zella_is_member(v_dest) then
      v := public.zella_payment_stop_note(v_dest, 'writes');
      if (v ->> 'enforced')::boolean then
        raise exception 'PAYMENT_REQUIRED' using detail = 'The plan payment failed; nothing can be added or changed until it is paid.';
      end if;
    end if;
  end if;
  return coalesce(new, old);
end $$;
revoke all on function public.zella_payment_stop_guard() from public, anon, authenticated, service_role;

-- the fallback number on its own (owner, 5 Dec 2026): during a payment stop it is what keeps calls reaching a person
-- (D-76), so the business's owner can change it, and only it, at any time (D-213: the owner only, not an admin). A phone number only, never one
-- that rings back into Zella Voice (the call would loop, as the call gate checks). Audited without the number (DB-13).
create or replace function public.zella_owner_set_fallback_number(p_business_id uuid, p_number text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_cfg uuid; v_new text;
begin
  if auth.uid() is null or not exists (select 1 from public.business_members m where m.business_id = p_business_id
       and m.user_id = auth.uid() and m.status = 'active' and m.role = 'owner') then
    raise exception 'NOT_ALLOWED';
  end if;
  v_new := public.zella_normalize_e164(nullif(btrim(coalesce(p_number, '')), ''));
  if v_new is null or length(btrim(p_number)) > 40 then raise exception 'INVALID_FALLBACK_NUMBER'; end if;
  if public.zella_business_for_number(v_new, null, null) is not null then raise exception 'FALLBACK_LOOPS'; end if;
  select cfg.id into v_cfg from public.ai_agents ag join public.ai_agent_configs cfg on cfg.agent_id = ag.id
   where ag.business_id = p_business_id and ag.is_default limit 1 for update of cfg;
  if v_cfg is null then raise exception 'NO_RECEPTIONIST'; end if;
  update public.ai_agent_configs set escalation_rules = coalesce(escalation_rules, '{}'::jsonb) || jsonb_build_object('fallback_number', v_new),
         updated_at = now() where id = v_cfg;
  insert into public.audit_logs (business_id, user_id, action, entity_type, new_data)
  values (p_business_id, auth.uid(), 'receptionist.fallback_number_set', 'ai_agent_config', jsonb_build_object('changed', true));
  return jsonb_build_object('fallback_number', v_new);
end $$;
revoke all on function public.zella_owner_set_fallback_number(uuid, text) from public, anon;
grant execute on function public.zella_owner_set_fallback_number(uuid, text) to authenticated, service_role;

do $$
declare t text; g record;
begin
  for t in select table_name from public.payment_stop_tables where guarded order by table_name loop
    select tg.tgfoid, tg.tgenabled, tg.tgtype into g from pg_trigger tg
     where tg.tgrelid = ('public.' || quote_ident(t))::regclass and tg.tgname = 'zella_payment_stop_guard';
    if not found then
      execute format('create trigger zella_payment_stop_guard before insert or update or delete on public.%I
                      for each row execute function public.zella_payment_stop_guard()', t);
    -- an existing one counts only if it is this guard, enabled, before insert, update and delete, for each row
    -- (tgtype 31 = row 1 + before 2 + insert 4 + delete 8 + update 16); anything else stops the file (CodeAnt on #676)
    elsif g.tgfoid <> 'public.zella_payment_stop_guard()'::regprocedure or g.tgenabled <> 'O' or g.tgtype <> 31 then
      raise exception 'VERSION_MISMATCH: the zella_payment_stop_guard trigger on public.% is disabled or not this file''s (drop it and run again)', t;
    end if;
  end loop;
end $$;
-- the invitation email gate (CodeAnt on #676): staff-invite asks zella_invite_email_gate right before every invitation
-- email and finalizes only after the email, so finalize's refusal came too late. The gate itself now refuses
-- PAYMENT_REQUIRED while the invitation's own business is stopped (D-132), under the stop switch's own lock taken shared
-- (a switch change waits for this check; this read sees one that committed first). One exact text change, archived
-- first. A switch turned on after the gate's last answer can't recall an email Auth already has (rulebook Part 12);
-- finalize is then refused and staff-invite records the failure.
do $x$
declare d text;
  o0 constant text := $q$  -- on only when set to true; missing or anything else is off (a dry run, ARC-8)
$q$;
  n0 constant text := $q$  -- zella_payment_stop_writes (D-132): no invitation email while the invitation's business is stopped
  perform pg_advisory_xact_lock_shared(hashtextextended('zella_live_switch:payment_stop_live:', 0));
  if coalesce((public.zella_payment_stop_note(i.business_id, 'writes') ->> 'enforced')::boolean, false) then raise exception 'PAYMENT_REQUIRED'; end if;
  -- on only when set to true; missing or anything else is off (a dry run, ARC-8)
$q$;
begin
  d := pg_get_functiondef(to_regprocedure('public.zella_invite_email_gate(uuid,uuid)'));
  if md5(d) = 'c39bee09345cefbc0b32271ac6d6720a' then return; end if;
  if md5(d) <> '7bb7a7f7e9a2262a75e0f43209b30f37' then raise exception 'VERSION_MISMATCH: public.zella_invite_email_gate(uuid,uuid) is not a version this file was written for'; end if;
  if (length(d) - length(replace(d, o0, ''))) / length(o0) <> 1 then raise exception 'VERSION_MISMATCH: the text to change is not there exactly once'; end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_payment_stop_writes', 'public.zella_invite_email_gate(uuid,uuid)', d, md5(d)) on conflict (migration, signature) do nothing;
  execute replace(d, o0, n0);
  if md5(pg_get_functiondef(to_regprocedure('public.zella_invite_email_gate(uuid,uuid)'))) <> 'c39bee09345cefbc0b32271ac6d6720a' then
    raise exception 'VERSION_MISMATCH: the changed zella_invite_email_gate is not the expected version (%)', md5(pg_get_functiondef(to_regprocedure('public.zella_invite_email_gate(uuid,uuid)')));
  end if;
end $x$;
commit;
