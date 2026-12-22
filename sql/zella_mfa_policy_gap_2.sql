-- Zella Voice: the two step sign in policy on the 31 tables made without it since 12 Dec 2026 (audit Q1, 22 Dec 2026;
-- SEC-9, SEC-17, TEN-2; docs/admin/MFA_POLICY_GAP.md).
-- Purpose: every table with row security carries the RESTRICTIVE policy zella_mfa_required (sql/zella_mfa_enforcement.sql),
-- the layer that covers paths which don't pass the API's request check, such as Realtime. Files applied after
-- sql/zella_mfa_policy_gap.sql made 31 tables without it. Three of them can be read by a
-- session without the code today, on those paths: support_chats and support_chat_messages (both in the Realtime
-- publication; a Zella Voice admin's password only session reads every chat and the team's internal notes) and
-- signup_applications. renewal_checkouts has a read grant too, but such a session already reads nothing there: its rule
-- reads business_members, which has the policy. The other 27 are server only: no grant, nobody can reach them today. They get it in the same few
-- milliseconds so a later grant can't open one without the rule, and so the guard has no exceptions.
-- The policy is exactly the one every other table has: RESTRICTIVE, for all, to authenticated, using and with check
-- (select public.zella_mfa_satisfied()). It grants nothing. Two step sign in stays optional for businesses: a person with
-- no authenticator is unaffected. Refused: a person who set one up and signed in without the code, and an active Zella
-- Voice admin without the code. The service role and the security definer functions every screen reads through are
-- unaffected.
-- Left out on purpose: the monthly partitions of audit_logs, automation_runs and notifications. Their parents have the
-- policy, a read through the parent uses the parent's policies, and no partition has a grant of its own, so none can be
-- reached directly. Adding it would lock busy tables and be forgotten on every new month.
-- Version guard: zella_mfa_satisfied() is zella_admin_mfa's version; every existing zella_mfa_required policy is the known
-- pattern; every listed table exists with row security on. Otherwise VERSION_MISMATCH and nothing changes. A listed table
-- that already has the policy is skipped and left unmarked. Safe to run twice. Read committed only.
-- Needs, applied first: sql/zella_mfa_policy_gap.sql.
-- Verify: tests/mfa_policy_gap_2/run.sh and tests/mfa_policy_gap/guard.sh (isolated database only).
-- Rollback: sql/rollback/zella_mfa_policy_gap_2_rollback.sql (drops only the policies this file added).
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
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
  t text; bad text;
begin
  if to_regprocedure('public.zella_mfa_satisfied()') is null
     or md5(pg_get_functiondef('public.zella_mfa_satisfied()'::regprocedure)) <> '2a448f1e76356f4cf38478127cc83ce3' then
    raise exception 'VERSION_MISMATCH: public.zella_mfa_satisfied() is not the version this file was written for (sql/zella_admin_mfa.sql)';
  end if;
  -- "is not true" so a policy with no predicate (NULL) counts as not the pattern
  select string_agg(p.tablename, ', ') into bad from pg_policies p
   where p.schemaname = 'public' and p.policyname = 'zella_mfa_required'
     and (p.permissive = 'RESTRICTIVE' and p.cmd = 'ALL' and p.roles = '{authenticated}'
          and replace(p.qual, 'public.', '') in ('( SELECT zella_mfa_satisfied() AS zella_mfa_satisfied)', 'zella_mfa_satisfied()')
          and p.with_check is not distinct from p.qual) is not true;
  if bad is not null then
    raise exception 'VERSION_MISMATCH: zella_mfa_required on % is not the known pattern', bad;
  end if;
  select string_agg(x, ', ') into bad from unnest(targets) x
   where not exists (select 1 from pg_class c where c.relnamespace = 'public'::regnamespace and c.relname = x
                       and c.relkind = 'r' and not c.relispartition and c.relrowsecurity);
  if bad is not null then
    raise exception 'VERSION_MISMATCH: not a public table with row security: %', bad;
  end if;
  foreach t in array targets loop
    continue when exists (select 1 from pg_policies p where p.schemaname = 'public' and p.tablename = t and p.policyname = 'zella_mfa_required');
    execute format('create policy zella_mfa_required on public.%I as restrictive for all to authenticated using ((select public.zella_mfa_satisfied())) with check ((select public.zella_mfa_satisfied()))', t);
    execute format('comment on policy zella_mfa_required on public.%I is %L', t, 'zella_mfa_policy_gap_2: two step sign in rule (sql/zella_mfa_enforcement.sql), added by sql/zella_mfa_policy_gap_2.sql');
  end loop;
end $$;
commit;
