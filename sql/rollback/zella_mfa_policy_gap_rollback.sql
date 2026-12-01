-- Undoes sql/zella_mfa_policy_gap.sql: drops zella_mfa_required only where that file added it, that is on one of its
-- 60 tables AND carrying its comment ('zella_mfa_policy_gap: ...') AND still the exact pattern it created. A
-- zella_mfa_required policy that was there before the file ran (it skipped those, unmarked) is kept, and so is every
-- other policy. It refuses (VERSION_MISMATCH) if zella_mfa_satisfied() is not the version the file was written for,
-- and refuses (DRIFT) if a marked policy no longer has the file's form. No data is touched. Safe to run twice.
-- After it, those 60 tables are back to their previous policies: an aal1 session of a person with two step sign in
-- set up can again read the nine of them that signed in people may read (see docs/admin/MFA_POLICY_GAP.md).
begin;

do $$
declare
  targets constant text[] := array[
    'ai_call_verification_failures', 'ai_eval_runs', 'allowance_buckets', 'assistant_deliveries',
    'auto_reload_settings', 'automation_channel_reviews', 'billing_checkouts', 'billing_disputes',
    'billing_email_intents', 'billing_invoices', 'billing_outbox', 'billing_pack_catalog',
    'billing_periods', 'billing_plan_changes', 'billing_quarantine', 'billing_reconcile_runs',
    'billing_refunds', 'billing_stripe_links', 'business_capabilities', 'business_deletion_requests',
    'business_document_cleanup', 'business_export_jobs', 'business_export_rows', 'business_export_tables',
    'business_plans', 'business_recording_policies', 'business_report_runs', 'business_report_schedules',
    'config_migration_snapshots', 'data_retention_policies', 'google_lead_events', 'google_lead_keys',
    'industry_message_policy', 'ledger_operation_keys', 'legal_holds', 'money_ledger',
    'number_orders', 'oauth_states', 'pack_purchases', 'platform_alert_rules',
    'platform_emails', 'platform_report_runs', 'provider_deletions', 'record_workflow_presets',
    'restaurant_tables', 'retention_purge_runs', 'retention_removed_files', 'scheduled_job_intents',
    'store_lookup_guards', 'support_ticket_notes', 'table_blocks', 'table_combinations',
    'table_events', 'table_states', 'usage_charges', 'vapi_refusals',
    'zella_function_archive', 'zella_migration_settings', 'zella_migration_values', 'zella_text_archive'];
  r record; bad text;
begin
  if to_regprocedure('public.zella_mfa_satisfied()') is null
     or md5(pg_get_functiondef('public.zella_mfa_satisfied()'::regprocedure)) <> '2a448f1e76356f4cf38478127cc83ce3' then
    raise exception 'VERSION_MISMATCH: public.zella_mfa_satisfied() is not the version sql/zella_mfa_policy_gap.sql was written for; roll back by hand';
  end if;
  -- the policies this file added: one of its tables, its comment
  create temp table zt_mfa_gap_ours on commit drop as
    select p.tablename, p.permissive, p.cmd, p.roles, p.qual, p.with_check
      from pg_policies p
      join pg_policy pp on pp.polname = p.policyname and pp.polrelid = format('public.%I', p.tablename)::regclass
      join pg_description d on d.objoid = pp.oid and d.classoid = 'pg_policy'::regclass and d.objsubid = 0
     where p.schemaname = 'public' and p.policyname = 'zella_mfa_required' and p.tablename = any (targets)
       and d.description like 'zella_mfa_policy_gap:%';
  select string_agg(tablename, ', ') into bad from zt_mfa_gap_ours
   where not (permissive = 'RESTRICTIVE' and cmd = 'ALL' and roles = '{authenticated}'
              and replace(qual, 'public.', '') = '( SELECT zella_mfa_satisfied() AS zella_mfa_satisfied)'
              and with_check is not distinct from qual);
  if bad is not null then
    raise exception 'DRIFT: zella_mfa_required on % changed after sql/zella_mfa_policy_gap.sql; roll back by hand', bad;
  end if;
  for r in select tablename from zt_mfa_gap_ours order by 1 loop
    execute format('drop policy zella_mfa_required on public.%I', r.tablename);
  end loop;
end $$;

commit;
