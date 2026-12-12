-- Zella Voice: what needs the Zella Voice team right now, for the admin Overview's "Needs you" list (UX-8; admin
-- dashboard review, 30 Nov 2026). Before: the Overview only counted onboarding problems, so refunds to decide, documents
-- to review, urgent alerts, open incidents, dead letters and the other items waiting for a person were spread over
-- other pages and easy to miss.
--
-- zella_admin_attention(): read only. Signed-in platform admins with businesses.view. Each kind of item is counted
-- only when the caller holds the permission for the page that shows it (zella_admin_can), so a restricted role never
-- learns about items it may not see (SEC-9: unknown or missing permission = not counted). Returns a jsonb array,
-- most urgent first, of { kind, count, oldest_at }, only for kinds with at least one item. Kinds are stable codes
-- (DB-12); the app turns them into words and links. The rule for what counts lives here and nowhere else (NN-6).
--
-- Kinds (priority order), the permission each needs, and what counts:
--   alert_urgent         businesses.view   platform_alerts: open, severity urgent
--   incident_open        businesses.view   platform_incidents: open
--   refund_uncertain     billing.view      billing_refunds: uncertain (Stripe's answer was lost; check before anything else)
--   billing_held         billing.view      billing_outbox: held for a person
--   refund_requested     billing.view      billing_refunds: requested, waiting for a decision
--   document_review      businesses.manage business_verification_documents: pending review
--   number_order_check   telephony.manage  number_orders: needs check or failed
--   number_order_decide  telephony.manage  number_orders: requested, waiting for a decision
--   deletion_requested   security.view     business_deletion_requests: requested
--   export_requested     businesses.manage business_export_jobs: requested, waiting for approval
--   retention_requested  security.view     retention_purge_runs: requested, waiting for approval
--   dead_letter          businesses.view   automation_dead_letters: open
--   spam_review          security.view     spam_incidents: new or escalated
--   email_held           businesses.view   platform_emails: held
--   message_failed       businesses.view   sms_messages and email_messages: failed in the last 24 hours
--
-- A new function only. If a different zella_admin_attention() already exists, the file stops (VERSION_MISMATCH) and
-- nothing changes. Safe to run twice. No table, setting or grant on anything else changes.
-- Verify: as a platform admin, select public.zella_admin_attention(); as anyone else it raises not_allowed.
-- Rollback: sql/rollback/zella_admin_attention_rollback.sql (drops this function, only if it is still this version).
-- Tests: tests/admin_attention/run.sh (isolated Postgres built with tests/lib/build_live.sh).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$ begin
  if to_regprocedure('public.zella_admin_require(text)') is null or to_regprocedure('public.zella_admin_can(text)') is null then
    raise exception 'VERSION_MISMATCH: zella_admin_require or zella_admin_can is missing';
  end if;
  if to_regprocedure('public.zella_admin_attention()') is not null then
    if md5(pg_get_functiondef(to_regprocedure('public.zella_admin_attention()'))) <> '2e6e864890c9bac206123b8316b96ea0' then
      raise exception 'VERSION_MISMATCH: a different zella_admin_attention already exists';
    end if;
  end if;
end $$;

create or replace function public.zella_admin_attention()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v jsonb := '[]'::jsonb;
begin
  perform public.zella_admin_require('businesses.view');
  with kinds(priority, kind, permission, n, oldest) as (
    select 1, 'alert_urgent', 'businesses.view', count(*), min(first_seen_at) from public.platform_alerts where status = 'open' and severity = 'urgent'
    union all select 2, 'incident_open', 'businesses.view', count(*), min(created_at) from public.platform_incidents where status = 'open'
    union all select 3, 'refund_uncertain', 'billing.view', count(*), min(created_at) from public.billing_refunds where status = 'uncertain'
    union all select 4, 'billing_held', 'billing.view', count(*), min(created_at) from public.billing_outbox where status = 'held'
    union all select 5, 'refund_requested', 'billing.view', count(*), min(created_at) from public.billing_refunds where status = 'requested'
    union all select 6, 'document_review', 'businesses.manage', count(*), min(created_at) from public.business_verification_documents where status = 'pending_review'
    union all select 7, 'number_order_check', 'telephony.manage', count(*), min(created_at) from public.number_orders where status in ('needs_check', 'failed')
    union all select 8, 'number_order_decide', 'telephony.manage', count(*), min(created_at) from public.number_orders where status = 'requested'
    union all select 9, 'deletion_requested', 'security.view', count(*), min(requested_at) from public.business_deletion_requests where status = 'requested'
    union all select 10, 'export_requested', 'businesses.manage', count(*), min(created_at) from public.business_export_jobs where status = 'requested'
    union all select 11, 'retention_requested', 'security.view', count(*), min(created_at) from public.retention_purge_runs where status = 'requested'
    union all select 12, 'dead_letter', 'businesses.view', count(*), min(created_at) from public.automation_dead_letters where status = 'open'
    union all select 13, 'spam_review', 'security.view', count(*), min(created_at) from public.spam_incidents where status in ('new', 'escalated')
    union all select 14, 'email_held', 'businesses.view', count(*), min(created_at) from public.platform_emails where status = 'held'
    union all select 15, 'message_failed', 'businesses.view', sum(n)::bigint, min(oldest) from (
      select count(*) n, min(created_at) oldest from public.sms_messages where status = 'failed' and created_at > now() - interval '24 hours'
      union all select count(*), min(created_at) from public.email_messages where status = 'failed' and created_at > now() - interval '24 hours') m
  )
  select coalesce(jsonb_agg(jsonb_build_object('kind', kind, 'count', n, 'oldest_at', oldest) order by priority), '[]'::jsonb)
    into v from kinds where n > 0 and public.zella_admin_can(permission);
  return v;
end $$;
revoke all on function public.zella_admin_attention() from public, anon;
grant execute on function public.zella_admin_attention() to authenticated, service_role;

commit;
