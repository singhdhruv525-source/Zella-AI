-- Zella Voice: the two step sign in policy on the 130 tables made after it (list rebuilt 2026-12-12). Safe to run twice.
--
-- Purpose: sql/zella_mfa_enforcement.sql put a RESTRICTIVE policy, zella_mfa_required, on every public table with row
-- security that existed then (layer 2: paths that don't pass the API's request check, such as Realtime). Tables made
-- by later files only got it when their file remembered; 130 did not on 12 Dec 2026 (60 when this file was first
-- written on 1 Dec, docs/admin/MFA_POLICY_GAP.md; the list was rebuilt from production's copy after the 9 Dec deploy).
-- This file adds the same policy, in the same form, to exactly those 130 (TEN-2, SEC-9, SEC-17). 18 of them are open to
-- signed in people today; the other 112 are server only, and get it so a later grant can't open them without it.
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
-- covers read nothing and write nothing on these 130 tables, as on every other table.
-- Each policy this file adds carries the comment 'zella_mfa_policy_gap: ...', which is how the rollback knows it.
-- Verify: tests/mfa_policy_gap/run.sh; on the database, no row from
--   select c.relname from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind in ('r','p')
--   and c.relrowsecurity and not exists (select 1 from pg_policies p where p.schemaname = 'public'
--   and p.tablename = c.relname and p.policyname = 'zella_mfa_required');
-- Production's three backup tables (owner decision S1) are protected in the second block below, when present: row
-- security on, grants to anon and authenticated revoked, the marked policy; their previous state goes into the new
-- server only table public.zella_mfa_policy_gap_prior, which the rollback restores from and then drops. A backup table
-- with a grant to PUBLIC or a policy of its own stops the file (VERSION_MISMATCH).
-- Rollback: sql/rollback/zella_mfa_policy_gap_rollback.sql (drops only the policies this file added).
-- Never disables row security; adds no permissive policy (SEC-8); the only grant change is the revoke on the backups.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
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
  t text; bad text;
begin
  -- version guard: the helper
  if to_regprocedure('public.zella_mfa_satisfied()') is null
     or md5(pg_get_functiondef('public.zella_mfa_satisfied()'::regprocedure)) <> '2a448f1e76356f4cf38478127cc83ce3' then
    raise exception 'VERSION_MISMATCH: public.zella_mfa_satisfied() is not the version this file was written for (sql/zella_admin_mfa.sql)';
  end if;
  -- version guard: every existing zella_mfa_required policy is the known pattern (two spellings of the same check);
  -- "is not true" so a policy with no predicate (NULL) counts as not the pattern
  select string_agg(p.tablename, ', ') into bad from pg_policies p
   where p.schemaname = 'public' and p.policyname = 'zella_mfa_required'
     and (p.permissive = 'RESTRICTIVE' and p.cmd = 'ALL' and p.roles = '{authenticated}'
          and replace(p.qual, 'public.', '') in ('( SELECT zella_mfa_satisfied() AS zella_mfa_satisfied)', 'zella_mfa_satisfied()')
          and p.with_check is not distinct from p.qual) is not true;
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

-- Production's three manual backup tables (owner decision S1, 1 Dec 2026): kept, and protected like the rest. They
-- exist only in production, so each missing one is skipped. For each present one: its previous state is recorded in
-- zella_mfa_policy_gap_prior (row security on or off, every table and column grant to anon and authenticated), then
-- row security is turned on, those grants are revoked and the marked policy is added. The rollback restores each from
-- that record exactly and drops the record table. Nothing in the tables' rows is read or changed. It stops
-- (VERSION_MISMATCH) before changing anything if a backup table has a grant to PUBLIC or a policy other than
-- zella_mfa_required, or if a record table is there that isn't this file's or doesn't match the tables now.
do $$
declare
  backups constant text[] := array['backup_20261104_presets', 'backup_20261104_records', 'backup_20261104_types'];
  t text; g record; done text[] := '{}'; absent text[] := '{}'; bad text;
begin
  select string_agg(x, ', ') into bad from unnest(backups) x join pg_class c on c.relname = x and c.relnamespace = 'public'::regnamespace
   where c.relkind not in ('r', 'p');
  if bad is not null then raise exception 'VERSION_MISMATCH: not a table: %', bad; end if;
  -- hold the present backup tables until commit, so the checks below still hold when they are changed
  foreach t in array backups loop
    if to_regclass(format('public.%I', t)) is not null then execute format('lock table public.%I in access exclusive mode', t); end if;
  end loop;
  -- a grant to PUBLIC (table or column) or a policy other than zella_mfa_required would stay in force after this file
  -- (row security keeps what a permissive policy admits, and PUBLIC reaches anon): stop instead
  select string_agg(distinct c.relname, ', ') into bad
    from pg_class c cross join lateral (select x.grantee from aclexplode(c.relacl) x
                   union all
                   select x.grantee from pg_attribute a cross join lateral aclexplode(a.attacl) x
                    where a.attrelid = c.oid and a.attnum > 0 and not a.attisdropped) gr
   where c.relnamespace = 'public'::regnamespace and c.relname = any (backups) and gr.grantee = 0;
  if bad is not null then raise exception 'VERSION_MISMATCH: % has grants to PUBLIC', bad; end if;
  select string_agg(distinct p.tablename, ', ') into bad from pg_policies p
   where p.schemaname = 'public' and p.tablename = any (backups) and p.policyname <> 'zella_mfa_required';
  if bad is not null then raise exception 'VERSION_MISMATCH: % has policies other than zella_mfa_required', bad; end if;
  -- an existing record table must be this file's, and each of its rows must still describe the table it names in the
  -- state this file left it (same relation, row security on, no grant to anon, authenticated or PUBLIC)
  if to_regclass('public.zella_mfa_policy_gap_prior') is not null then
    if obj_description('public.zella_mfa_policy_gap_prior'::regclass, 'pg_class') is distinct from
       'zella_mfa_policy_gap: previous state of the backup tables, for sql/rollback/zella_mfa_policy_gap_rollback.sql' then
      raise exception 'VERSION_MISMATCH: public.zella_mfa_policy_gap_prior exists but is not this file''s record table';
    end if;
    execute $q$
      select string_agg(r.tbl, ', ') from public.zella_mfa_policy_gap_prior r
       where r.tbl <> all ($1) or to_regclass(format('public.%I', r.tbl)) is null
          or to_regclass(format('public.%I', r.tbl))::oid <> r.tbl_oid
          or not (select c.relrowsecurity from pg_class c where c.oid = r.tbl_oid)
          or exists (select 1 from aclexplode((select c.relacl from pg_class c where c.oid = r.tbl_oid)) x
                      where x.grantee in (0::oid, 'anon'::regrole::oid, 'authenticated'::regrole::oid))
          or exists (select 1 from pg_attribute a cross join lateral aclexplode(a.attacl) x
                      where a.attrelid = r.tbl_oid and a.attnum > 0 and not a.attisdropped
                        and x.grantee in (0::oid, 'anon'::regrole::oid, 'authenticated'::regrole::oid))$q$
      into bad using backups;
    if bad is not null then raise exception 'VERSION_MISMATCH: the recorded previous state of % conflicts with the table now', bad; end if;
  end if;
  -- a backup table that already carries this file's marked policy was protected by an earlier run, so its record row
  -- must be there: without it, this run would record the protected state as the previous one and the rollback could
  -- not restore the real previous state (CodeAnt on #776). Stop instead
  if to_regclass('public.zella_mfa_policy_gap_prior') is null then
    select string_agg(c.relname, ', ') into bad from pg_class c join pg_policy pol on pol.polrelid = c.oid and pol.polname = 'zella_mfa_required'
     where c.relnamespace = 'public'::regnamespace and c.relname = any (backups)
       and obj_description(pol.oid, 'pg_policy') like 'zella_mfa_policy_gap:%';
  else
    execute $q$
      select string_agg(c.relname, ', ') from pg_class c join pg_policy pol on pol.polrelid = c.oid and pol.polname = 'zella_mfa_required'
       where c.relnamespace = 'public'::regnamespace and c.relname = any ($1)
         and obj_description(pol.oid, 'pg_policy') like 'zella_mfa_policy_gap:%'
         and not exists (select 1 from public.zella_mfa_policy_gap_prior r where r.tbl = c.relname)$q$
      into bad using backups;
  end if;
  if bad is not null then
    raise exception 'VERSION_MISMATCH: % already carry this file''s policy but have no recorded previous state; nothing was changed', bad;
  end if;
  -- a grant made by someone else can't be put back exactly by this file's rollback: stop instead
  select string_agg(distinct c.relname, ', ') into bad
    from pg_class c cross join lateral (select ''::name attname, x.grantor, x.grantee, x.privilege_type, x.is_grantable from aclexplode(c.relacl) x
                   union all
                   select a.attname, x.grantor, x.grantee, x.privilege_type, x.is_grantable from pg_attribute a cross join lateral aclexplode(a.attacl) x
                    where a.attrelid = c.oid and a.attnum > 0 and not a.attisdropped) gr
   where c.relnamespace = 'public'::regnamespace and c.relname = any (backups)
     and gr.grantee in ('anon'::regrole, 'authenticated'::regrole) and gr.grantor <> current_user::regrole;
  if bad is not null then raise exception 'VERSION_MISMATCH: % has grants to anon or authenticated made by another role', bad; end if;

  foreach t in array backups loop
    if to_regclass(format('public.%I', t)) is null then absent := absent || t; continue; end if;
    if to_regclass('public.zella_mfa_policy_gap_prior') is null then
      create table public.zella_mfa_policy_gap_prior (
        tbl text primary key,
        tbl_oid oid not null,           -- the relation itself, so the rollback restores only the table recorded
        rls_was_on boolean not null,
        prior_grants text[] not null,   -- 'column|privilege|grantee|grantable', column empty for a table grant
        recorded_at timestamptz not null default now());
      comment on table public.zella_mfa_policy_gap_prior is 'zella_mfa_policy_gap: previous state of the backup tables, for sql/rollback/zella_mfa_policy_gap_rollback.sql';
      revoke all on public.zella_mfa_policy_gap_prior from public, anon, authenticated;
      alter table public.zella_mfa_policy_gap_prior enable row level security;
      create policy zella_mfa_required on public.zella_mfa_policy_gap_prior as restrictive for all to authenticated
        using ((select public.zella_mfa_satisfied())) with check ((select public.zella_mfa_satisfied()));
    end if;
    insert into public.zella_mfa_policy_gap_prior (tbl, tbl_oid, rls_was_on, prior_grants)
    select t, c.oid, c.relrowsecurity,
           coalesce((select array_agg(format('%s|%s|%s|%s', gr.attname, gr.privilege_type, gr.grantee::regrole, gr.is_grantable) order by gr.attname, gr.privilege_type, gr.grantee::regrole::text)
                       from (select ''::name attname, x.grantor, x.grantee, x.privilege_type, x.is_grantable from aclexplode(c.relacl) x
                   union all
                   select a.attname, x.grantor, x.grantee, x.privilege_type, x.is_grantable from pg_attribute a cross join lateral aclexplode(a.attacl) x
                    where a.attrelid = c.oid and a.attnum > 0 and not a.attisdropped) gr
                      where gr.grantee in ('anon'::regrole, 'authenticated'::regrole)), '{}')
      from pg_class c where c.oid = format('public.%I', t)::regclass
    on conflict (tbl) do nothing;   -- run again: the first record is the previous state
    execute format('alter table public.%I enable row level security', t);
    for g in select gr.privilege_type, gr.grantee::regrole::text grantee, gr.attname
               from pg_class c cross join lateral (select ''::name attname, x.grantor, x.grantee, x.privilege_type, x.is_grantable from aclexplode(c.relacl) x
                   union all
                   select a.attname, x.grantor, x.grantee, x.privilege_type, x.is_grantable from pg_attribute a cross join lateral aclexplode(a.attacl) x
                    where a.attrelid = c.oid and a.attnum > 0 and not a.attisdropped) gr
              where c.oid = format('public.%I', t)::regclass and gr.grantee in ('anon'::regrole, 'authenticated'::regrole) loop
      if g.attname = '' then execute format('revoke %s on public.%I from %I', g.privilege_type, t, g.grantee);
      else execute format('revoke %s (%I) on public.%I from %I', g.privilege_type, g.attname, t, g.grantee); end if;
    end loop;
    if not exists (select 1 from pg_policies p where p.schemaname = 'public' and p.tablename = t and p.policyname = 'zella_mfa_required') then
      execute format('create policy zella_mfa_required on public.%I as restrictive for all to authenticated using ((select public.zella_mfa_satisfied())) with check ((select public.zella_mfa_satisfied()))', t);
      execute format('comment on policy zella_mfa_required on public.%I is %L', t,
        'zella_mfa_policy_gap: two step sign in rule (sql/zella_mfa_enforcement.sql), added by sql/zella_mfa_policy_gap.sql');
    end if;
    done := done || t;
  end loop;
  raise notice 'zella_mfa_policy_gap backup tables protected: %; not present: %',
    coalesce(nullif(array_to_string(done, ', '), ''), 'none'), coalesce(nullif(array_to_string(absent, ', '), ''), 'none');
end $$;

commit;
