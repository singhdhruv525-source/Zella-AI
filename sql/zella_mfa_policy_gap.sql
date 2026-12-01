-- Zella Voice: the two step sign in policy on the 60 tables made after it (2026-12-01). Safe to run twice.
--
-- Purpose: sql/zella_mfa_enforcement.sql put a RESTRICTIVE policy, zella_mfa_required, on every public table with row
-- security that existed then (layer 2: paths that don't pass the API's request check, such as Realtime). Tables made
-- by later files only got it when their file remembered; 60 did not (docs/admin/MFA_POLICY_GAP.md). This file adds the
-- same policy, in the same form, to exactly those 60 (TEN-2, SEC-9, SEC-17). Nine of them are readable by signed in
-- people today; the other 51 are server only, and get it so a later grant can't open them without it.
--
-- The policy (unchanged, from sql/zella_mfa_enforcement.sql and sql/zella_admin_mfa.sql): RESTRICTIVE, for all, to
-- authenticated, using and with check (select public.zella_mfa_satisfied()). zella_mfa_satisfied() is true for server
-- code and anonymous requests (no user), for an aal2 session, and for a signed in person with no verified
-- authenticator who isn't an active platform admin. So it refuses only: a person who set up an authenticator, signed
-- in without the code (aal1); and an active platform admin at aal1. Members without two step sign in are unaffected.
-- A restrictive policy grants nothing on its own: no table becomes readable or writable by anyone.
--
-- Depends on: zella_mfa_enforcement and zella_admin_mfa (applied). Version guard: zella_mfa_satisfied() must be
-- zella_admin_mfa's version (md5 2a448f1e...); every zella_mfa_required policy already in public must be the known
-- pattern; every listed table must exist with row security on. Otherwise VERSION_MISMATCH and nothing changes.
-- Idempotent: a listed table that already has zella_mfa_required is skipped (and left unmarked).
-- After it: who can do what is unchanged for members without two step sign in, the service role (bypasses row
-- security, and the policy is only for authenticated) and anonymous visitors; aal1 sessions of people the rule
-- covers read nothing and write nothing on these 60 tables, as on every other table.
-- Each policy this file adds carries the comment 'zella_mfa_policy_gap: ...', which is how the rollback knows it.
-- Verify: tests/mfa_policy_gap/run.sh; on the database, no row from
--   select c.relname from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind in ('r','p')
--   and c.relrowsecurity and not exists (select 1 from pg_policies p where p.schemaname = 'public'
--   and p.tablename = c.relname and p.policyname = 'zella_mfa_required');
-- (production also has three manual backup tables, backup_20261104_*, which this file doesn't touch).
-- Rollback: sql/rollback/zella_mfa_policy_gap_rollback.sql (drops only the policies this file added).
-- Never disables row security; adds no permissive policy (SEC-8); no grant changes.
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
  t text; bad text;
begin
  -- version guard: the helper
  if to_regprocedure('public.zella_mfa_satisfied()') is null
     or md5(pg_get_functiondef('public.zella_mfa_satisfied()'::regprocedure)) <> '2a448f1e76356f4cf38478127cc83ce3' then
    raise exception 'VERSION_MISMATCH: public.zella_mfa_satisfied() is not the version this file was written for (sql/zella_admin_mfa.sql)';
  end if;
  -- version guard: every existing zella_mfa_required policy is the known pattern (two spellings of the same check)
  select string_agg(p.tablename, ', ') into bad from pg_policies p
   where p.schemaname = 'public' and p.policyname = 'zella_mfa_required'
     and not (p.permissive = 'RESTRICTIVE' and p.cmd = 'ALL' and p.roles = '{authenticated}'
              and replace(p.qual, 'public.', '') in ('( SELECT zella_mfa_satisfied() AS zella_mfa_satisfied)', 'zella_mfa_satisfied()')
              and p.with_check is not distinct from p.qual);
  if bad is not null then
    raise exception 'VERSION_MISMATCH: zella_mfa_required on % is not the known pattern', bad;
  end if;
  -- version guard: every listed table exists, as a table, with row security on
  select string_agg(x, ', ') into bad from unnest(targets) x
   where not exists (select 1 from pg_class c where c.relnamespace = 'public'::regnamespace and c.relname = x
                       and c.relkind in ('r', 'p') and c.relrowsecurity);
  if bad is not null then
    raise exception 'VERSION_MISMATCH: not a public table with row security: %', bad;
  end if;

  foreach t in array targets loop
    continue when exists (select 1 from pg_policies p where p.schemaname = 'public' and p.tablename = t and p.policyname = 'zella_mfa_required');
    execute format('create policy zella_mfa_required on public.%I as restrictive for all to authenticated using ((select public.zella_mfa_satisfied())) with check ((select public.zella_mfa_satisfied()))', t);
    execute format('comment on policy zella_mfa_required on public.%I is %L', t,
      'zella_mfa_policy_gap: two step sign in rule (sql/zella_mfa_enforcement.sql), added by sql/zella_mfa_policy_gap.sql');
  end loop;
end $$;

commit;
