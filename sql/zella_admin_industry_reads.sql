-- Zella Voice: what the admin's industry spaces and "Happening now" show (admin redesign "industry spaces",
-- docs/superpowers/specs/2026-12-01-admin-redesign-design.md section 6.1). Read only; signed in platform admins with
-- businesses.view; every count is from real records (UX-1, BIZ-5), each kind only for admins allowed to see it (SEC-9).
--   zella_admin_attention_by_business(): server only. What is waiting for a person, per business and kind, with the same
--     kinds, conditions and permission gates as zella_admin_attention() (sql/zella_admin_attention.sql) for items that
--     belong to a business, plus "blocked": a business that can't go live (failed or expired owner invitation, an
--     integration in error or disconnected, or setup failed). Platform wide items (incidents, items without a
--     business) are left out: they show only in the Needs you chips. tests/admin_industry_reads proves the counts
--     agree with zella_admin_attention().
--   zella_admin_industry_summary(): { industries: [{ industry_id, name, slug, identity, businesses, live, needs_you,
--     calls_today, business_list: [{ id, name, live }] (at most 6, live first) }], others }. Businesses not canceled;
--     live = not suspended and onboarding_status 'active' (the Businesses list's stage "live"); calls_today counts
--     inbound calls answered (by a person or the AI) since midnight in the business's own time zone (UTC when unset or not a valid zone; DB-10). Ordered by
--     needs_you, then name. others: active industries with no business.
--   zella_admin_happening_now(p_limit): the newest events, at most 20: { code, at, business_id, business_name,
--     industry_slug, action }. Codes: business.created, business.went_live, business.suspended, business.reactivated
--     (from zella_audit_privileged's records), document.uploaded (only for roles with businesses.manage, who can open the Verification desk), admin.action (audit rows a Zella Voice admin made,
--     action holds its name; only for roles with audit.view). Calls are left out: at scale they would fill every slot.
--     No personal data.
-- Speed: tests/admin_industry_reads/scale.sh (1,000 businesses, 300,000 calls): each read within its budget. Adds two
-- partial indexes: audit_logs_business_status_idx (business status changes only) and audit_logs_person_created_idx
-- (audit rows a person made, by person and time).
-- Needs sql/zella_industry_identity.sql (industries.identity). New functions and one index only: a different function of the same name
-- stops the file (VERSION_MISMATCH) and nothing changes. Safe to run twice. Needs the owner's approval before it is
-- applied to production.
-- Rollback: sql/rollback/zella_admin_industry_reads_rollback.sql. Tests: tests/admin_industry_reads/run.sh.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text; known constant jsonb := '{
  "public.zella_admin_attention_by_business()": "a11dc6259471f65cd1d67e3969ebc4f5",
  "public.zella_admin_industry_summary()": "771fb8fa8101544c0bf7605a1ceef6a0",
  "public.zella_admin_happening_now(integer)": "aaf09c04bedc7503c8d7fa96a8075e4d"
}';
begin
  if to_regprocedure('public.zella_admin_require(text)') is null or to_regprocedure('public.zella_admin_can(text)') is null then
    raise exception 'VERSION_MISMATCH: zella_admin_require or zella_admin_can is missing';
  end if;
  if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'industries' and column_name = 'identity') then
    raise exception 'VERSION_MISMATCH: industries.identity is missing (apply sql/zella_industry_identity.sql first)';
  end if;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is not null then
      if md5(pg_get_functiondef(to_regprocedure(s))) <> known ->> s then
        raise exception 'VERSION_MISMATCH: a different % already exists', s;
      end if;
    end if;
  end loop;
end $$;

create or replace function public.zella_admin_attention_by_business()
returns table (business_id uuid, kind text, n bigint)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  perform public.zella_admin_require('businesses.view');
  return query
  with items (business_id, kind, permission) as (
    select a.business_id, 'alert_urgent', 'businesses.view' from public.platform_alerts a where a.status = 'open' and a.severity = 'urgent'
    union all select r.business_id, 'refund_uncertain', 'billing.view' from public.billing_refunds r where r.status = 'uncertain'
    union all select o.business_id, 'billing_held', 'billing.view' from public.billing_outbox o where o.status = 'held'
    union all select r.business_id, 'refund_requested', 'billing.view' from public.billing_refunds r where r.status = 'requested'
    union all select d.business_id, 'document_review', 'businesses.manage' from public.business_verification_documents d where d.status = 'pending_review'
    union all select x.business_id, 'number_order_check', 'telephony.manage' from public.number_orders x where x.status in ('needs_check', 'failed')
    union all select x.business_id, 'number_order_decide', 'telephony.manage' from public.number_orders x where x.status = 'requested'
    union all select d.business_id, 'deletion_requested', 'security.view' from public.business_deletion_requests d where d.status = 'requested'
    union all select e.business_id, 'export_requested', 'businesses.manage' from public.business_export_jobs e where e.status = 'requested'
    union all select r.business_id, 'retention_requested', 'security.view' from public.retention_purge_runs r where r.status = 'requested'
    union all select l.business_id, 'dead_letter', 'businesses.view' from public.automation_dead_letters l where l.status = 'open'
    union all select s.business_id, 'spam_review', 'security.view' from public.spam_incidents s where s.status in ('new', 'escalated')
    union all select m.business_id, 'email_held', 'businesses.view' from public.platform_emails m where m.status = 'held'
    union all select m.business_id, 'message_failed', 'businesses.view' from public.sms_messages m where m.status = 'failed' and m.created_at > now() - interval '24 hours'
    union all select m.business_id, 'message_failed', 'businesses.view' from public.email_messages m where m.status = 'failed' and m.created_at > now() - interval '24 hours'
    union all select b.id, 'blocked', 'businesses.view' from public.businesses b
      where b.cancelled_at is null and (b.onboarding_status = 'failed'
        or exists (select 1 from public.business_invitations i where i.business_id = b.id
                    and (i.status in ('failed', 'expired') or (i.status = 'sent' and i.expires_at < now())))
        or exists (select 1 from public.integrations g where g.business_id = b.id and g.status in ('error', 'disconnected')))
  ),
  allowed (p) as (select p from unnest(array['businesses.view', 'billing.view', 'businesses.manage', 'telephony.manage', 'security.view']) p
                   where public.zella_admin_can(p))
  select i.business_id, i.kind, count(*)::bigint from items i join allowed on allowed.p = i.permission
   where i.business_id is not null group by i.business_id, i.kind;
end $$;
revoke all on function public.zella_admin_attention_by_business() from public, anon, authenticated;
grant execute on function public.zella_admin_attention_by_business() to service_role;

create or replace function public.zella_admin_industry_summary()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v jsonb; v_others int; v_zone text; v_zones text[] := '{}';
begin
  perform public.zella_admin_require('businesses.view');
  -- the few distinct time zones in use, each checked once (reading pg_timezone_names inside this function cost about
  -- 700 ms at 1,000 businesses); a zone Postgres doesn't know counts as UTC
  for v_zone in select distinct b.timezone from public.businesses b where b.timezone is not null and b.cancelled_at is null loop
    begin
      perform now() at time zone v_zone;
      v_zones := v_zones || v_zone;
    exception when others then null;
    end;
  end loop;
  -- each business's local midnight is worked out once, and its calls are counted through calls_business_created_idx
  -- (a cutoff computed inside the join stopped the index being used: 256 ms against 27 ms at 1,000 businesses)
  with biz as materialized (
    select b.id, b.name, b.industry_id, (b.suspended_at is null and b.onboarding_status = 'active') as live,
           (date_trunc('day', now() at time zone z.tz) at time zone z.tz) as since
      from public.businesses b
      cross join lateral (select case when b.timezone = any (v_zones) then b.timezone else 'UTC' end as tz) z
     where b.cancelled_at is null and b.industry_id is not null
  ),
  today as (
    select bz.id, t.n from biz bz
      cross join lateral (select count(*) as n from public.calls c where c.business_id = bz.id and c.created_at >= bz.since
                                        and c.direction = 'inbound' and (c.answered_at is not null or c.ai_handled)) t
  ),
  need as (select h.business_id, sum(h.n) as n from public.zella_admin_attention_by_business() h group by h.business_id),
  per as (
    select i.id as industry_id, i.name, i.slug, i.identity, count(bz.id) as businesses, count(*) filter (where bz.live) as live,
           coalesce(sum(nd.n), 0) as needs_you, coalesce(sum(t.n), 0) as calls_today,
           (select jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'live', x.live) order by x.live desc, x.name)
              from (select y.id, y.name, y.live from biz y where y.industry_id = i.id order by y.live desc, y.name limit 6) x) as business_list
      from public.industries i join biz bz on bz.industry_id = i.id
      left join need nd on nd.business_id = bz.id left join today t on t.id = bz.id
     group by i.id
  )
  select coalesce(jsonb_agg(jsonb_build_object('industry_id', industry_id, 'name', name, 'slug', slug, 'identity', identity,
           'businesses', businesses, 'live', live, 'needs_you', needs_you, 'calls_today', calls_today, 'business_list', business_list)
           order by needs_you desc, name), '[]'::jsonb) into v from per;
  select count(*) into v_others from public.industries i
   where i.is_active and not exists (select 1 from public.businesses b where b.industry_id = i.id and b.cancelled_at is null);
  return jsonb_build_object('industries', v, 'others', v_others);
end $$;
revoke all on function public.zella_admin_industry_summary() from public, anon;
grant execute on function public.zella_admin_industry_summary() to authenticated, service_role;

-- business status changes in the audit log, newest first, for Happening now (a scan of the whole audit log otherwise)
create index if not exists audit_logs_business_status_idx on public.audit_logs (created_at desc)
  where action = 'privileged_update' and entity_type = 'businesses' and (old_data ? 'onboarding_status' or old_data ? 'suspended_at');

-- each person's own audit rows, newest first, for Happening now's admin actions
create index if not exists audit_logs_person_created_idx on public.audit_logs (user_id, created_at desc)
  where user_id is not null and action not like 'privileged\_%';

create or replace function public.zella_admin_happening_now(p_limit integer default 8)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_n int := greatest(1, least(coalesce(p_limit, 8), 20)); v jsonb;
begin
  perform public.zella_admin_require('businesses.view');
  with ev (code, at, business_id, action) as (
    (select 'business.went_live', a.created_at, a.business_id, null::text from public.audit_logs a
      where a.action = 'privileged_update' and a.entity_type = 'businesses' and a.old_data ? 'onboarding_status'
        and a.new_data ->> 'onboarding_status' = 'active' order by a.created_at desc limit v_n)
    union all
    (select 'business.suspended', a.created_at, a.business_id, null from public.audit_logs a
      where a.action = 'privileged_update' and a.entity_type = 'businesses' and a.old_data ? 'suspended_at'
        and jsonb_typeof(a.old_data -> 'suspended_at') = 'null' and jsonb_typeof(a.new_data -> 'suspended_at') <> 'null'
      order by a.created_at desc limit v_n)
    union all
    (select 'business.reactivated', a.created_at, a.business_id, null from public.audit_logs a
      where a.action = 'privileged_update' and a.entity_type = 'businesses' and a.old_data ? 'suspended_at'
        and jsonb_typeof(a.old_data -> 'suspended_at') <> 'null' and jsonb_typeof(a.new_data -> 'suspended_at') = 'null'
      order by a.created_at desc limit v_n)
    union all
    (select 'business.created', b.created_at, b.id, null from public.businesses b order by b.created_at desc limit v_n)
    union all
    -- document uploads only for admins who can open the Verification desk (businesses.manage; owner, 1 Dec 2026)
    (select 'document.uploaded', d.created_at, d.business_id, null from public.business_verification_documents d
      where public.zella_admin_can('businesses.manage') order by d.created_at desc limit v_n)
    union all
    -- actions by Zella Voice admins only (a business's own members write far more), shown only to roles that may read
    -- the audit log; calls are left out, since at scale they would fill every slot
    -- (read per admin through audit_logs_person_created_idx: a few index probes however many rows members write)
    (select 'admin.action', x.created_at, x.business_id, x.action from public.platform_admins pa
      cross join lateral (select a.created_at, a.business_id, a.action from public.audit_logs a
                           where a.user_id = pa.user_id and a.action not like 'privileged\_%'
                           order by a.created_at desc limit v_n) x
      where public.zella_admin_can('audit.view')
      order by x.created_at desc limit v_n)
  )
  select coalesce(jsonb_agg(jsonb_build_object('code', e.code, 'at', e.at, 'business_id', e.business_id, 'business_name', b.name,
           'industry_slug', i.slug, 'action', e.action) order by e.at desc), '[]'::jsonb) into v
    from (select * from ev order by at desc limit v_n) e
    left join public.businesses b on b.id = e.business_id
    left join public.industries i on i.id = b.industry_id;
  return v;
end $$;
revoke all on function public.zella_admin_happening_now(integer) from public, anon;
grant execute on function public.zella_admin_happening_now(integer) to authenticated, service_role;

commit;
