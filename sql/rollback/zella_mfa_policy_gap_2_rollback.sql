-- Zella Voice: undo sql/zella_mfa_policy_gap_2.sql exactly: drops zella_mfa_required only where that file added it (one of
-- its 31 tables, carrying its comment, still the form it made). A policy that was there before, or any other, is kept.
-- After it, a session without the code can read support_chats, support_chat_messages and signup_applications again, on
-- paths that don't pass the API's request check (renewal_checkouts stays shielded through business_members). No data is touched. Refuses, changing nothing:
--   VERSION_MISMATCH zella_mfa_satisfied() is not the version the file was written for
--   DRIFT            a policy the file added changed since
-- Read committed only, under the zella_schema_change lock. Safe to run twice. Verify: tests/mfa_policy_gap_2/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- business_ai_models, call_costs and call_recording_optouts are on the call path: wait at most 2 seconds for a lock, then
-- stop, changing nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';
set local client_min_messages = warning;

do $$
declare
  targets constant text[] := array[
    -- signed in people have a read grant on these four (renewal_checkouts was already shielded through business_members)
    'renewal_checkouts', 'signup_applications', 'support_chat_messages', 'support_chats',
    -- server only today
    'assistant_sync_wakes', 'billing_checkout_plan_addons', 'business_ai_models', 'business_messaging_profiles',
    'call_costs', 'call_recording_optouts', 'help_article_versions', 'help_articles', 'irs_ein_prefixes',
    'payment_stop_notices', 'plan_change_verifications', 'provider_bills', 'provider_budgets',
    'renewal_change_invoices', 'renewal_link_notices', 'renewal_upgrade_quotes', 'signup_checkouts',
    'signup_provision_jobs', 'signup_staff_notes', 'texting_registration_details',
    'zella_admin_no_caller_numbers_record', 'zella_call_answered_readers_record', 'zella_call_answered_record',
    'zella_call_attempts_cap_backup', 'zella_call_attempts_cap_industry_backup', 'zella_db_small_fixes_record',
    'zella_same_business_links'];
  r record; bad text;
begin
  if to_regprocedure('public.zella_mfa_satisfied()') is null
     or md5(pg_get_functiondef('public.zella_mfa_satisfied()'::regprocedure)) <> '2a448f1e76356f4cf38478127cc83ce3' then
    raise exception 'VERSION_MISMATCH: public.zella_mfa_satisfied() is not the version this file was written for (sql/zella_admin_mfa.sql)';
  end if;
  create temp table zt_mfa_gap_2_ours on commit drop as
    select p.tablename, p.permissive, p.cmd, p.roles, p.qual, p.with_check
      from pg_policies p
      join pg_policy pp on pp.polname = p.policyname and pp.polrelid = format('public.%I', p.tablename)::regclass
     where p.schemaname = 'public' and p.policyname = 'zella_mfa_required' and p.tablename = any (targets)
       and obj_description(pp.oid, 'pg_policy') like 'zella_mfa_policy_gap_2:%';
  select string_agg(tablename, ', ') into bad from zt_mfa_gap_2_ours
   where (permissive = 'RESTRICTIVE' and cmd = 'ALL' and roles = '{authenticated}'
          and replace(qual, 'public.', '') = '( SELECT zella_mfa_satisfied() AS zella_mfa_satisfied)'
          and with_check is not distinct from qual) is not true;
  if bad is not null then
    raise exception 'DRIFT: zella_mfa_required on % changed after sql/zella_mfa_policy_gap_2.sql; roll back by hand', bad;
  end if;
  for r in select tablename from zt_mfa_gap_2_ours order by 1 loop
    execute format('drop policy zella_mfa_required on public.%I', r.tablename);
  end loop;
end $$;
commit;
