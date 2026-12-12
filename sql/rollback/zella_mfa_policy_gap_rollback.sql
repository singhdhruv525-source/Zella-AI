-- Undoes sql/zella_mfa_policy_gap.sql: drops zella_mfa_required only where that file added it, that is on one of its
-- 130 tables AND carrying its comment ('zella_mfa_policy_gap: ...') AND still the exact pattern it created. A
-- zella_mfa_required policy that was there before the file ran (it skipped those, unmarked) is kept, and so is every
-- other policy. It refuses (VERSION_MISMATCH) if zella_mfa_satisfied() is not the version the file was written for,
-- and refuses (DRIFT) if a marked policy no longer has the file's form. No data is touched. Safe to run twice.
-- Production's backup tables (owner decision S1) are restored from public.zella_mfa_policy_gap_prior: row security on
-- or off, grants to anon and authenticated, policies, exactly as before; then that record table is dropped. Before it
-- restores or deletes anything it locks them and refuses (DRIFT, record kept) if one is gone, is another relation than
-- the one recorded (oid), or no longer has the state the file left (row security on, no grant to anon, authenticated
-- or PUBLIC, no other policy).
-- After it, those 130 tables are back to their previous policies: an aal1 session of a person with two step sign in
-- set up can again use the 18 of them that signed in people may use (see docs/admin/MFA_POLICY_GAP.md).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- ai_call_verification_failures, business_capabilities and platform_alert_rules carry the voice and call path: wait at most 2 seconds for a lock on them, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare
  targets constant text[] := array[
    'admin_mfa_permits', 'ai_call_verification_failures', 'ai_change_rollouts', 'ai_eval_runs',
    'ai_model_change_requests', 'ai_model_choices', 'ai_model_eval_runs', 'allowance_buckets', 'assistant_deliveries',
    'auto_reload_cap_overrides', 'auto_reload_settings', 'automation_channel_reviews', 'billing_checkouts',
    'billing_discount_policy', 'billing_disputes', 'billing_email_intents', 'billing_extra_lines', 'billing_invoices',
    'billing_next_bill_previews', 'billing_outbox', 'billing_pack_catalog', 'billing_periods', 'billing_plan_changes',
    'billing_quarantine', 'billing_reconcile_runs', 'billing_refunds', 'billing_stripe_links', 'book_anyway_uses',
    'business_addon_notices', 'business_addon_requests', 'business_addons', 'business_book_anyway',
    'business_capabilities', 'business_deletion_requests', 'business_document_cleanup', 'business_document_links',
    'business_documents', 'business_email_domain_removals', 'business_email_mailbox_links', 'business_email_senders',
    'business_export_jobs', 'business_export_rows', 'business_export_tables', 'business_message_only',
    'business_plan_discount_receipts', 'business_plan_discounts', 'business_plans', 'business_purge_notices',
    'business_recording_policies', 'business_report_runs', 'business_report_schedules', 'business_staff_notes',
    'business_texting_pauses', 'call_samples', 'config_migration_snapshots', 'custom_plan_requests',
    'data_retention_policies', 'discount_approvals', 'emergency_ack_alerts', 'google_lead_events', 'google_lead_keys',
    'industry_message_policy', 'ledger_operation_keys', 'legal_holds', 'live_switch_approvals', 'live_switch_catalog',
    'live_switch_requests', 'live_switch_stop_asks', 'location_close_moves', 'location_extra_periods',
    'location_go_live_checks', 'location_number_choices', 'location_number_holds', 'location_requests',
    'location_settings', 'location_test_calls', 'locations', 'member_locations', 'money_ledger', 'number_moves',
    'number_orders', 'oauth_states', 'ownership_transfers', 'pack_purchases', 'payment_stop_events',
    'payment_stop_tables', 'platform_access_requests', 'platform_admin_grants', 'platform_alert_rules',
    'platform_emails', 'platform_partner', 'platform_report_runs', 'price_change_notices', 'pricing_addon_plans',
    'pricing_addons', 'pricing_automation_pack_plans', 'pricing_automation_packs', 'pricing_automations',
    'pricing_catalog_versions', 'pricing_overage', 'pricing_plan_limits', 'pricing_plans', 'provider_deletions',
    'record_workflow_presets', 'released_phone_ids', 'released_phone_numbers', 'resource_reservations',
    'restaurant_tables', 'retention_purge_runs', 'retention_removed_files', 'rollback_approvals',
    'scheduled_job_intents', 'setup_test_calls', 'staff_locations', 'store_lookup_guards', 'support_access_grants',
    'support_ticket_notes', 'table_blocks', 'table_combinations', 'table_events', 'table_states',
    'texting_registrations', 'usage_charges', 'vapi_refusals', 'zella_customer_merges', 'zella_function_archive',
    'zella_migration_settings', 'zella_migration_values', 'zella_sms_stop_line_days', 'zella_text_archive'];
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
  -- "is not true": a marked policy with no predicate (NULL) is drift too
  select string_agg(tablename, ', ') into bad from zt_mfa_gap_ours
   where (permissive = 'RESTRICTIVE' and cmd = 'ALL' and roles = '{authenticated}'
          and replace(qual, 'public.', '') = '( SELECT zella_mfa_satisfied() AS zella_mfa_satisfied)'
          and with_check is not distinct from qual) is not true;
  if bad is not null then
    raise exception 'DRIFT: zella_mfa_required on % changed after sql/zella_mfa_policy_gap.sql; roll back by hand', bad;
  end if;
  for r in select tablename from zt_mfa_gap_ours order by 1 loop
    execute format('drop policy zella_mfa_required on public.%I', r.tablename);
  end loop;
end $$;

-- Production's backup tables (owner decision S1): put each back exactly as zella_mfa_policy_gap_prior recorded it, its
-- grants to anon and authenticated (table and column) and row security on or off as it was, drop the marked policy,
-- then drop the record table. This can turn row security OFF again on a backup table: that is its exact previous state,
-- restored on purpose by this rollback only (owner decision S1); it needs the owner's approval like every rollback.
do $$
declare
  backups constant text[] := array['backup_20261104_presets', 'backup_20261104_records', 'backup_20261104_types'];
  r record; g text; f text[]; bad text;
begin
  if to_regclass('public.zella_mfa_policy_gap_prior') is null then
    -- nothing recorded: no backup table may carry this file's marked policy
    select string_agg(p.tablename, ', ') into bad from pg_policies p
      join pg_policy pp on pp.polname = p.policyname and pp.polrelid = format('public.%I', p.tablename)::regclass
      join pg_description d on d.objoid = pp.oid and d.classoid = 'pg_policy'::regclass and d.objsubid = 0
     where p.schemaname = 'public' and p.policyname = 'zella_mfa_required' and p.tablename = any (backups) and d.description like 'zella_mfa_policy_gap:%';
    if bad is not null then raise exception 'DRIFT: % carries this file''s policy but no previous state is recorded; roll back by hand', bad; end if;
    return;
  end if;
  if obj_description('public.zella_mfa_policy_gap_prior'::regclass, 'pg_class') is distinct from
     'zella_mfa_policy_gap: previous state of the backup tables, for sql/rollback/zella_mfa_policy_gap_rollback.sql' then
    raise exception 'DRIFT: public.zella_mfa_policy_gap_prior is not this file''s record table; roll back by hand';
  end if;
  -- hold each recorded backup table until commit, then check every one before anything is restored or deleted: it must
  -- still be the same relation, in the state sql/zella_mfa_policy_gap.sql left it (row security on, no grant to anon,
  -- authenticated or PUBLIC, no policy but zella_mfa_required). Otherwise DRIFT, and the record is kept.
  for r in select tbl from public.zella_mfa_policy_gap_prior loop
    if to_regclass(format('public.%I', r.tbl)) is not null then execute format('lock table public.%I in access exclusive mode', r.tbl); end if;
  end loop;
  select string_agg(pr.tbl, ', ' order by pr.tbl) into bad from public.zella_mfa_policy_gap_prior pr
   where pr.tbl <> all (backups) or to_regclass(format('public.%I', pr.tbl)) is null
      or to_regclass(format('public.%I', pr.tbl))::oid <> pr.tbl_oid;
  if bad is not null then
    raise exception 'DRIFT: % is gone or is not the table sql/zella_mfa_policy_gap.sql recorded; the record is kept; roll back by hand', bad;
  end if;
  select string_agg(pr.tbl, ', ' order by pr.tbl) into bad from public.zella_mfa_policy_gap_prior pr join pg_class c on c.oid = pr.tbl_oid
   where not c.relrowsecurity
      or exists (select 1 from aclexplode(c.relacl) x where x.grantee in (0::oid, 'anon'::regrole::oid, 'authenticated'::regrole::oid))
      or exists (select 1 from pg_attribute a cross join lateral aclexplode(a.attacl) x
                  where a.attrelid = c.oid and a.attnum > 0 and not a.attisdropped
                    and x.grantee in (0::oid, 'anon'::regrole::oid, 'authenticated'::regrole::oid))
      or exists (select 1 from pg_policy pp where pp.polrelid = c.oid and pp.polname <> 'zella_mfa_required');
  if bad is not null then
    raise exception 'DRIFT: row security, grants or policies on % changed after sql/zella_mfa_policy_gap.sql; the record is kept; roll back by hand', bad;
  end if;
  -- every marked backup policy must still be the exact form the file created, before anything is dropped
  select string_agg(p.tablename, ', ') into bad from pg_policies p
    join pg_policy pp on pp.polname = p.policyname and pp.polrelid = format('public.%I', p.tablename)::regclass
    join pg_description d on d.objoid = pp.oid and d.classoid = 'pg_policy'::regclass and d.objsubid = 0
   where p.schemaname = 'public' and p.policyname = 'zella_mfa_required' and p.tablename = any (backups) and d.description like 'zella_mfa_policy_gap:%'
     and (p.permissive = 'RESTRICTIVE' and p.cmd = 'ALL' and p.roles = '{authenticated}'
          and replace(p.qual, 'public.', '') = '( SELECT zella_mfa_satisfied() AS zella_mfa_satisfied)'
          and p.with_check is not distinct from p.qual) is not true;
  if bad is not null then
    raise exception 'DRIFT: zella_mfa_required on % changed after sql/zella_mfa_policy_gap.sql; roll back by hand', bad;
  end if;
  for r in select * from public.zella_mfa_policy_gap_prior order by tbl loop
    if exists (select 1 from pg_policies p
                 join pg_policy pp on pp.polname = p.policyname and pp.polrelid = format('public.%I', p.tablename)::regclass
                 join pg_description d on d.objoid = pp.oid and d.classoid = 'pg_policy'::regclass and d.objsubid = 0
                where p.schemaname = 'public' and p.tablename = r.tbl and p.policyname = 'zella_mfa_required' and d.description like 'zella_mfa_policy_gap:%') then
      execute format('drop policy zella_mfa_required on public.%I', r.tbl);
    end if;
    foreach g in array r.prior_grants loop
      f := string_to_array(g, '|');   -- column, privilege, grantee, grantable
      if f[2] !~ '^[A-Z]+$' or f[3] not in ('anon', 'authenticated') then raise exception 'DRIFT: unexpected recorded grant %', g; end if;
      execute format('grant %s%s on public.%I to %I%s', f[2], case when f[1] = '' then '' else format(' (%I)', f[1]) end, r.tbl, f[3],
                     case when f[4] = 'true' then ' with grant option' else '' end);
    end loop;
    if not r.rls_was_on then execute format('alter table public.%I disable row level security', r.tbl); end if;
    raise notice 'zella_mfa_policy_gap rollback: % restored (row security %, % grants)', r.tbl, case when r.rls_was_on then 'on' else 'off' end, coalesce(array_length(r.prior_grants, 1), 0);
  end loop;
  drop table public.zella_mfa_policy_gap_prior;
end $$;

commit;
