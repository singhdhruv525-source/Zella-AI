-- Zella Voice: a business's full export holds only its own data, from a list closed by default (tenant isolation audit F-18;
-- owner decision D-185, 5 Dec 2026, option A; TEN-8, PRV-2).
-- WHY: zella_export_tables took every table with a business_id, so our own records about a business (alerts, legal holds, billing
--   quarantine, setup steps, staff entries in its audit log, staff notes on its answers) went into its export, and any new
--   table joined by itself. Since the monthly partitions it also listed each partition next to its parent table, so audit
--   entries, notifications and automation runs were exported twice.
-- WHAT IT CHANGES:
--   zella_export_tables()         an explicit list (158 tables); partitions and old copies are never listed
--   zella_export_left_out()       new: every other table with a business_id, and why it stays out; used by the test
--   zella_export_platform_only()  also leaves out owner_onboarding_sections.admin_note, business_verification_documents.
--                                 review_checks and billing_plan_changes.release_error
--   zella_export_rows()           one condition from zella_export_row_filter() (new): an audit entry goes in only when the
--                                 system made it, or a person who is or was on the business's team
-- A TEST FAILS when a table with a business_id is in neither list: tests/tenant_isolation_fixes/run.sh.
-- VERSION GUARD (DB-3): production's versions or this file's; originals in zella_function_archive; EXPORT_RUNNING while an export
--   runs. Read committed, zella_schema_change lock, safe to run twice (DB-2). Grants unchanged (server only).
-- #692 and #700 (open) also change zella_export_rows: whichever lands second is rebuilt on the other.
-- ROLLBACK: sql/rollback/zella_export_list_rollback.sql (exact). DEPLOY: with the owner's approval (NN-4). Database only.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $do$
declare d text;
begin
  if to_regclass('public.zella_function_archive') is null or to_regprocedure('public.zella_export_tables()') is null then raise exception 'VERSION_MISMATCH: something this file needs is missing'; end if;
  d := pg_get_functiondef('public.zella_export_tables()'::regprocedure);
  if md5(d) = '46ff4df534dcf7c13563687da657d0cd' then return; end if;   -- already this file's
  if md5(d) <> '691dbf2a9de58f442eaad6e7c5a7c3b6' then raise exception 'VERSION_MISMATCH: zella_export_tables is not production''s version (md5 %)', md5(d); end if;
  if exists (select 1 from public.business_export_jobs where status = 'running') then
    raise exception 'EXPORT_RUNNING: a business export is running; run this file again when it has ended';
  end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_export_list', 'public.zella_export_tables()', d, md5(d))
  on conflict (migration, signature) do update set definition = excluded.definition, definition_md5 = excluded.definition_md5, saved_at = now();
end $do$;
-- the new functions: absent, or exactly this file's
do $do$
declare e record;
begin
  for e in select * from (values
      ('public.zella_export_left_out()', '5ccd91c7ae5c29c98d1f3147a3a3729c'),
      ('public.zella_export_row_filter(text)', '3dde0fa2f00702645fe80e5a9c0efb9f')) v(sig, want) loop
    if to_regprocedure(e.sig) is not null and md5(pg_get_functiondef(to_regprocedure(e.sig))) <> e.want then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', e.sig;
    end if;
  end loop;
end $do$;
create or replace function public.zella_export_left_out() returns table (table_name text, why text)
language sql stable set search_path to '' as $function$
  -- secret: tokens, codes and keys; internal: Zella Voice's own records about the business (D-185); billing_engine: our
  -- payment machinery (invoices, payments, plans and usage are exported); machinery: queues, provider traffic, old copies
  select t, w from (values
    ('secret', array['appointment_reschedule_links', 'business_document_links', 'business_email_mailbox_links', 'crm_record_secrets',
      'email_unsubscribe_tokens', 'google_lead_keys', 'integration_secrets', 'oauth_states',
      'plan_change_verifications', 'waitlist_offer_links']),
    ('internal', array['ai_eval_runs', 'ai_response_samples', 'auto_reload_cap_overrides', 'business_ai_models',
      'business_deletion_requests', 'business_export_jobs', 'business_staff_notes', 'call_costs',
      'concurrent_call_limit_reasons', 'config_migration_snapshots', 'discount_approvals',
      'identity_verification_events', 'legal_holds', 'live_switch_requests', 'live_switch_stop_asks',
      'location_go_live_checks', 'location_test_calls', 'number_orders', 'offer_events', 'platform_alerts',
      'platform_emails', 'provisioning_steps', 'retention_purge_runs', 'sensitive_approvals', 'setup_test_calls',
      'signup_applications', 'signup_checkouts', 'signup_provision_jobs', 'support_chat_messages', 'support_chats',
      'zella_milestones']),
    ('billing_engine', array['billing_checkout_addons', 'billing_checkout_holds', 'billing_checkout_plan_addons', 'billing_checkouts',
      'billing_email_intents', 'billing_events', 'billing_next_bill_previews', 'billing_outbox',
      'billing_owner_requests', 'billing_quarantine', 'billing_stripe_links', 'business_plan_discount_receipts',
      'ledger_operation_keys', 'money_ledger', 'payment_stop_events', 'payment_stop_notices',
      'renewal_change_invoices', 'renewal_checkouts', 'renewal_link_notices', 'renewal_upgrade_quotes',
      'usage_processing_issues']),
    ('machinery', array['ai_call_verification_failures', 'ai_tool_calls', 'assistant_deliveries', 'automation_channel_reviews',
      'automation_dead_letters', 'backup_20261104_records', 'backup_20261104_types', 'business_addon_notices',
      'business_assistant_events', 'business_assistants', 'business_email_domain_removals',
      'business_messaging_profiles', 'calendar_sync_queue', 'email_events', 'emergency_ack_alerts',
      'inbound_sms_routes', 'location_close_moves', 'location_extra_periods', 'location_number_choices',
      'location_number_holds', 'meta_events', 'meta_outbox', 'on_call_reminders_sent', 'outbound_call_attempts',
      'provider_deletions', 'released_phone_ids', 'released_phone_numbers', 'store_lookup_guards',
      'zella_call_attempts_cap_backup', 'zella_customer_merges', 'zella_sms_stop_line_days'])) v(w, l), unnest(l) t
$function$;
create or replace function public.zella_export_row_filter(p_table text) returns text
language sql immutable set search_path to '' as $function$
  -- a condition on t, the exported row. The audit log holds the business's own entries: the system's, and those of a person
  -- who is, or was, on its team (their joining is itself in the log). Everyone else's are Zella Voice staff's (D-185)
  select case p_table when 'audit_logs' then $q$t.action !~ '^(platform|admin)[._]' and (t.user_id is null
      or exists (select 1 from public.business_members m where m.user_id = t.user_id and m.business_id = t.business_id)
      or exists (select 1 from public.audit_logs j where j.business_id = t.business_id and j.entity_type = 'business_members'
                   and t.user_id::text in (j.new_data ->> 'user_id', j.old_data ->> 'user_id')))$q$ else 'true' end
$function$;
revoke all on function public.zella_export_left_out(), public.zella_export_row_filter(text) from public, anon, authenticated, service_role;
create or replace function public.zella_export_tables() returns text[]
language sql stable security definer set search_path to 'public' as $function$
  -- closed by default (D-185): a table is exported only when it is named here; the test of sql/zella_export_list.sql fails
  -- until every new table with a business_id is named here or in zella_export_left_out()
  select array['businesses'] || coalesce(array_agg(t order by t), '{}') from unnest(array[
    'activation_tests', 'agent_config_versions', 'ai_agent_configs', 'ai_agents', 'ai_answer_reports',
    'ai_eval_cases', 'ai_text_replies', 'allowance_buckets', 'appointment_confirmation_codes',
    'appointment_reminders', 'appointments', 'assignment_rules', 'audit_logs', 'auto_reload_settings',
    'automation_events', 'automation_runs', 'automations', 'billing_disputes', 'billing_extra_lines',
    'billing_invoices', 'billing_payment_consents', 'billing_periods', 'billing_plan_changes', 'billing_refunds',
    'blocked_times', 'book_anyway_uses', 'business_addon_requests', 'business_addons', 'business_ai_texting',
    'business_book_anyway', 'business_capabilities', 'business_closures', 'business_documents',
    'business_email_senders', 'business_hours', 'business_invitations', 'business_languages', 'business_members',
    'business_message_only', 'business_modules', 'business_phone_numbers', 'business_plan_discounts',
    'business_plans', 'business_recording_policies', 'business_report_runs', 'business_report_schedules',
    'business_texting_pauses', 'business_usage_preferences', 'business_verification_documents', 'business_voice',
    'calendar_connections', 'call_insights', 'call_messages', 'call_recording_optouts', 'call_samples',
    'callback_attempts', 'callbacks', 'calls', 'contact_consents', 'conversation_messages', 'conversation_notes',
    'conversations', 'crm_record_events', 'crm_record_files', 'crm_record_types', 'crm_records', 'crm_tasks',
    'cross_sell_rules', 'custom_plan_requests', 'customer_charge_payments', 'customer_charges', 'customer_consents',
    'customer_pending_changes', 'customer_relationships', 'customer_requests', 'customers', 'data_rights_requests',
    'duplicate_reviews', 'email_messages', 'followup_tasks', 'google_lead_events', 'industry_automation_runs',
    'integrations', 'job_dispatch', 'knowledge_gaps', 'knowledge_items', 'knowledge_versions', 'lead_questions',
    'lead_rules', 'lead_submissions', 'legal_acceptances', 'live_notices', 'location_requests', 'location_settings',
    'locations', 'member_locations', 'message_drafts', 'message_templates', 'meta_connections', 'meta_contacts',
    'meta_templates', 'notification_preferences', 'notifications', 'offer_redemptions', 'on_call_settings',
    'on_call_shifts', 'owner_onboarding', 'owner_onboarding_sections', 'owner_onboarding_steps',
    'ownership_transfers', 'pack_purchases', 'payments', 'price_change_notices', 'quotes', 'record_approvals',
    'record_credits', 'record_exceptions', 'record_inspections', 'record_milestones', 'recurring_plans',
    'recurring_visits', 'resource_needs', 'resource_reservations', 'resources', 'restaurant_tables', 'review_sources',
    'reviews', 'sms_messages', 'social_flows', 'spam_incident_events', 'spam_incidents', 'spam_list_entries',
    'spam_settings', 'staff_handovers', 'staff_locations', 'staff_members', 'staff_notifications', 'subscriptions',
    'support_access_grants', 'support_ticket_messages', 'support_tickets', 'table_blocks', 'table_combinations',
    'table_events', 'table_states', 'texting_registration_details', 'texting_registrations', 'time_off_requests',
    'usage_charges', 'usage_records', 'usage_threshold_events', 'usage_thresholds', 'waitlist_entries',
    'website_forms', 'website_pages', 'website_sources', 'workflow_executions']) t
   where to_regclass('public.' || quote_ident(t)) is not null
$function$;
do $do$ begin
  if md5(pg_get_functiondef('public.zella_export_tables()'::regprocedure)) <> '46ff4df534dcf7c13563687da657d0cd' then raise exception 'PATCH_FAILED: zella_export_tables'; end if;
end $do$;
do $do$
declare e record; d text; v_live text; v_skip boolean := false;
begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  for e in select * from (values
    (1, 'public.zella_export_platform_only(text)', 'ceb37621a9d32f499a42650c77d5183b', 'f8098ce2eb4847bec454aa314fce6f31', true, true,
     $o$in (('call_insights', 'model'), ('assistant_deliveries', 'problems'), ('agent_config_versions', 'sync_error'))$o$,
     $n$in (('call_insights', 'model'), ('assistant_deliveries', 'problems'), ('agent_config_versions', 'sync_error'),
            -- zella_export_list (D-185): Zella Voice's own notes on rows the business does get
            ('owner_onboarding_sections', 'admin_note'), ('business_verification_documents', 'review_checks'),
            ('billing_plan_changes', 'release_error'))$n$),
    (2, 'public.zella_export_rows(uuid,uuid,text,text,integer)', 'c35c7bc3e6fccea14805b970a03dd3b1', '6f9bd54e71466fb35f0187bbaa44f068', true, true,
     $o$from public.%I t where %s = $2 on conflict do nothing',
                   v_key, p_table, v_owner)$o$,
     $n$from public.%I t where %s = $2 and (%s) on conflict do nothing',
                   v_key, p_table, v_owner, public.zella_export_row_filter(p_table))$n$)) v(n, sig, base, want, first, last, o, w) order by n loop
    if e.first then
      if to_regprocedure(e.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', e.sig; end if;
      d := pg_get_functiondef(e.sig::regprocedure);
      v_live := md5(d);
      v_skip := v_live = e.want;   -- already this file's
      if not v_skip then
        if v_live <> e.base then raise exception 'VERSION_MISMATCH: % is not production''s version (md5 %)', e.sig, v_live; end if;
        insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_export_list', e.sig, d, v_live)
        on conflict (migration, signature) do update set definition = excluded.definition, definition_md5 = excluded.definition_md5, saved_at = now();
      end if;
    end if;
    continue when v_skip;
    if (length(d) - length(replace(d, e.o, ''))) / length(e.o) <> 1 then raise exception 'VERSION_MISMATCH: % block not found once', e.sig; end if;
    d := replace(d, e.o, e.w);
    if e.last then
      execute d;
      if md5(pg_get_functiondef(e.sig::regprocedure)) <> e.want then raise exception 'PATCH_FAILED: %', e.sig; end if;
    end if;
  end loop;
end $do$;
commit;
