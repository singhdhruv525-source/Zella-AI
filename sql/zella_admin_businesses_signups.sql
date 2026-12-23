-- Zella Voice: the admin Businesses list and self signups (D-348; owner, 21 Dec 2026: "there be a new Signups option
-- that should be part of Business; whoever tries to signup comes there, then it will automatically show in business
-- list", and a signup shows in All businesses only after approval; ARCHITECTURE §10.21.16). Rules NN-3 (no switch
-- turned on), TEN-2 (the list checks its caller, unchanged), DB-3 (version guards).
-- Purpose:
--   1. zella_admin_businesses_page(jsonb), replaced: a business that came from a self signup (businesses.origin
--      'self_signup') is listed only once its signup is approved (signup_applications.status approved or live). One
--      still signing up, waiting for review, asked for changes, declined or removed is not in the rows, the total, the
--      statistics or the industry counts: it is under Businesses, Signups (zella_admin_signups,
--      sql/zella_signup_drafts.sql). A business the team created is always listed, as before.
--   2. Each row says where the business came from: cameFrom 'self_signup' or 'team' (zella_admin_businesses_came_from),
--      for the list's "Came from" column (Self signup or Created by Zella Voice).
-- Everything else in the list is exactly as it was (search, filters, sorts, pages, owners, plans, problems, last call).
-- The edge action businesses_list (the list's fallback when this function is missing) is not changed: it is used only
-- while this function is missing, which can't be once this file is applied.
-- Replaces (archived in zella_function_archive, restored by the rollback): zella_admin_businesses_page(jsonb), the
-- version applied 9 Dec 2026 (sql/zella_admin_businesses_page.sql, md5 f3e985fec5d510ab19d1549ec26484f7).
-- Version guard (DB-3): the function this file owns is absent or exactly this file's version; the replaced one is the
-- version it was written against or this file's; otherwise VERSION_MISMATCH and nothing changes. Read committed only,
-- under the zella_schema_change lock. Safe to run twice.
-- Needs, applied first: sql/zella_self_signup.sql (businesses.origin and signup_applications).
-- Verify: tests/admin_businesses_signups/run.sh (isolated database only); tests/admin_businesses_page/run.sh still passes
-- against the list's original rules.
-- Rollback: sql/rollback/zella_admin_businesses_signups_rollback.sql.
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;

do $$
declare f record;
  owned constant jsonb := '{
    "public.zella_admin_businesses_came_from(text)": "dc9fa27dcd4011b237400acb6daea804"
  }';
  replaced constant jsonb := '{
    "public.zella_admin_businesses_page(jsonb)": ["f3e985fec5d510ab19d1549ec26484f7", "061d558ae1aaf0ca41c1679b16c86d08"]
  }';
begin
  if to_regclass('public.signup_applications') is null
     or not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'businesses' and column_name = 'origin') then
    raise exception 'VERSION_MISMATCH: self signup is missing (apply sql/zella_self_signup.sql first)';
  end if;
  if to_regclass('public.zella_function_archive') is null or to_regprocedure('public.zella_admin_require(text)') is null then
    raise exception 'VERSION_MISMATCH: zella_function_archive or zella_admin_require is missing';
  end if;
  for f in select key, value from jsonb_each_text(owned) loop
    if to_regprocedure(f.key) is not null and md5(pg_get_functiondef(f.key::regprocedure)) <> f.value then
      raise exception 'VERSION_MISMATCH: % is not this file''s version (md5 %)', f.key, md5(pg_get_functiondef(f.key::regprocedure));
    end if;
  end loop;
  for f in select key, value from jsonb_each(replaced) loop
    if to_regprocedure(f.key) is null or not (f.value ? md5(pg_get_functiondef(f.key::regprocedure))) then
      raise exception 'VERSION_MISMATCH: % is not the version this file replaces (md5 %)', f.key,
        case when to_regprocedure(f.key) is not null then md5(pg_get_functiondef(f.key::regprocedure)) end;
    end if;
    if md5(pg_get_functiondef(f.key::regprocedure)) = f.value ->> 1 and not exists (select 1 from public.zella_function_archive z
         where z.migration = 'zella_admin_businesses_signups' and z.signature = f.key and z.definition_md5 = f.value ->> 0) then
      raise exception 'VERSION_MISMATCH: % is this file''s version, but its archived original is missing', f.key;
    end if;
  end loop;
end $$;

-- 0. the replaced list, kept as it was (only the version this file was written against)
insert into public.zella_function_archive (migration, signature, definition, definition_md5)
select 'zella_admin_businesses_signups', 'public.zella_admin_businesses_page(jsonb)',
       pg_get_functiondef('public.zella_admin_businesses_page(jsonb)'::regprocedure),
       md5(pg_get_functiondef('public.zella_admin_businesses_page(jsonb)'::regprocedure))
 where md5(pg_get_functiondef('public.zella_admin_businesses_page(jsonb)'::regprocedure)) = 'f3e985fec5d510ab19d1549ec26484f7'
on conflict (migration, signature) do nothing;

-- 1. where a business came from, as the list shows it
create or replace function public.zella_admin_businesses_came_from(o text) returns text
language sql immutable set search_path = '' as $$
  select case when o = 'self_signup' then 'self_signup' else 'team' end;
$$;
revoke all on function public.zella_admin_businesses_came_from(text) from public, anon;
grant execute on function public.zella_admin_businesses_came_from(text) to authenticated, service_role;

-- 2. the list: self signups only once approved, and where each business came from
create or replace function public.zella_admin_businesses_page(p jsonb default '{}'::jsonb)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_q text := lower(left(btrim(coalesce(p ->> 'q', '')), 80));
  v_digits text;
  v_ind uuid;
  v_stage text := case when p ->> 'stage' in ('draft','complete','live','paused','failed','cancelling','suspended','cancelled') then p ->> 'stage' end;
  v_plan text := case when p ->> 'plan' in ('core','nova','apex','custom','base','pro','none') then p ->> 'plan' end;
  v_problem boolean := coalesce(p ->> 'problem', '') = 'true';
  v_sort text := case when p ->> 'sort' in ('newest','oldest','name','problems') then p ->> 'sort' else 'newest' end;
  v_size int := case when p ->> 'size' in ('25','50','100') then (p ->> 'size')::int else 25 end;
  v_page int := 0;
  v_out jsonb;
begin
  perform public.zella_admin_require('businesses.view');
  if coalesce(p ->> 'industryId', '') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then v_ind := (p ->> 'industryId')::uuid; end if;
  if coalesce(p ->> 'page', '') ~ '^\d{1,9}(\.\d+)?$' then v_page := least(10000, floor((p ->> 'page')::numeric)::int); end if;
  -- a query that looks like a phone number also matches on its digits, however either is written (3 digits at least)
  if v_q ~ '^[\d\s()+.-]+$' then
    v_digits := regexp_replace(v_q, '\D', '', 'g');
    if length(v_digits) < 3 then v_digits := null; end if;
  end if;

  with base as materialized (
    select b.id, b.name, b.industry_id, b.phone, b.timezone, b.onboarding_status, b.is_active, b.created_at, b.suspended_at,
           b.cancel_at, b.cancelled_at, i.name as industry_name, i.identity,
           -- the same buckets as stageOf (businesses.ts) and businessState (web/src/ownerFormat.js)
           case when b.cancelled_at is not null then 'cancelled' when b.suspended_at is not null then 'suspended'
                when b.onboarding_status = 'active' then 'live' when b.onboarding_status in ('testing','ready') then 'complete'
                when b.onboarding_status = 'paused' then 'paused' when b.onboarding_status = 'failed' then 'failed'
                else 'draft' end as stage,
           (b.cancelled_at is null and b.suspended_at is null and b.cancel_at is not null) as cancelling,
           coalesce(b.onboarding_status in ('testing','ready','active','paused'), false) as setup_done,
           public.zella_admin_businesses_came_from(b.origin) as came_from
      from public.businesses b left join public.industries i on i.id = b.industry_id
     -- D-348: a self signup is a business here only once approved; until then it is under Businesses, Signups
     where coalesce(b.origin, 'team') <> 'self_signup'
        or exists (select 1 from public.signup_applications sa where sa.business_id = b.id and sa.status in ('approved', 'live'))
  ),
  -- the newest owner invitation that isn't revoked
  inv as (
    select distinct on (v.business_id) v.business_id, v.email, v.owner_name, v.status, v.expires_at
      from public.business_invitations v where v.role = 'owner' and v.status <> 'revoked'
     order by v.business_id, v.created_at desc nulls last, v.id desc
  ),
  -- the oldest active owner member, with the email from the account
  mem as (
    select distinct on (m.business_id) m.business_id, u.email
      from public.business_members m left join auth.users u on u.id = m.user_id
     where m.role = 'owner' and m.status = 'active'
     order by m.business_id, m.created_at nulls first, m.id
  ),
  owner as (
    select bs.id,
           case when mm.business_id is not null then jsonb_build_object(
                  'name', case when lower(iv.email) = lower(mm.email) then iv.owner_name end,
                  'email', mm.email, 'status', 'accepted', 'expired', false)
                when iv.business_id is not null then jsonb_build_object(
                  'name', iv.owner_name, 'email', iv.email, 'status', iv.status,
                  'expired', iv.status = 'expired' or (iv.status in ('sent','pending') and iv.expires_at is not null and iv.expires_at < now()))
           end as owner
      from base bs left join mem mm on mm.business_id = bs.id left join inv iv on iv.business_id = bs.id
  ),
  plan as (
    select distinct on (bp.business_id) bp.business_id, bp.tier, bp.version, bp.billing_interval
      from public.business_plans bp order by bp.business_id, bp.version desc
  ),
  sub as (
    select distinct on (s.business_id) s.business_id, s.status from public.subscriptions s order by s.business_id, s.id desc
  ),
  -- open problems, as problemsOf: alerts first (one per kind, the more severe one), then the worked out ones
  alert as (
    select distinct on (a.business_id, a.k) a.business_id, a.k as kind, coalesce(nullif(a.title, ''), 'Platform alert') as title,
           a.severity, a.first_id
      from (select pa.business_id, case pa.kind when 'integration_disconnected' then 'integration_error' else pa.kind end as k,
                   pa.title, pa.severity, pa.id,
                   min(pa.id::text) over (partition by pa.business_id, case pa.kind when 'integration_disconnected' then 'integration_error' else pa.kind end) as first_id
              from public.platform_alerts pa
             where pa.business_id is not null and pa.status in ('open','acknowledged') and pa.severity in ('warning','urgent')) a
     order by a.business_id, a.k, case a.severity when 'urgent' then 0 else 1 end, a.id
  ),
  failing as (
    select ig.business_id, count(*) as n from public.integrations ig where ig.status in ('error','disconnected') group by ig.business_id
  ),
  prob_items as (
    select al.business_id, al.kind, al.title, al.severity, 0 as src, al.first_id as tie from alert al
    union all
    select x.id, x.kind, x.title, x.severity, x.src, '' from (
      select bs.id, 'invitation_failed' as kind, 'The owner invitation failed' as title, 'warning' as severity, 1 as src
        from base bs join owner o on o.id = bs.id where o.owner ->> 'status' = 'failed'
      union all
      select bs.id, 'invitation_expired', 'The owner invitation expired', 'warning', 2
        from base bs join owner o on o.id = bs.id where (o.owner ->> 'expired')::boolean
      union all
      select bs.id, 'integration_error', case when f.n = 1 then 'An integration isn''t working' else f.n || ' integrations aren''t working' end, 'warning', 3
        from base bs join failing f on f.business_id = bs.id
      union all
      select bs.id, 'setup_failed', 'Setup failed', 'urgent', 4 from base bs where bs.onboarding_status = 'failed'
    ) x
     where not exists (select 1 from alert al where al.business_id = x.id and al.kind = x.kind)
  ),
  prob as (
    select bs.id,
           count(pi.kind) as n,
           bool_or(pi.severity = 'urgent') as urgent,
           coalesce(jsonb_agg(jsonb_build_object('kind', pi.kind, 'title', pi.title, 'severity', pi.severity)
                     order by case pi.severity when 'urgent' then 0 when 'warning' then 1 else 2 end, pi.src, pi.tie)
                     filter (where pi.kind is not null), '[]'::jsonb) as items
      from base bs left join prob_items pi on pi.business_id = bs.id and bs.cancelled_at is null
     group by bs.id
  ),
  full_rows as materialized (
    select bs.*, o.owner, pl.tier, pl.version, pl.billing_interval, sb.status as sub_status,
           coalesce(pr.n, 0) as problem_count, coalesce(pr.urgent, false) as has_urgent, coalesce(pr.items, '[]'::jsonb) as problem_items
      from base bs join owner o on o.id = bs.id left join plan pl on pl.business_id = bs.id
      left join sub sb on sb.business_id = bs.id left join prob pr on pr.id = bs.id
  ),
  matching as materialized (
    select fr.* from full_rows fr
     where (v_ind is null or fr.industry_id = v_ind)
       and (v_stage is null or (case when v_stage = 'cancelling' then fr.cancelling else fr.stage = v_stage end))
       and (v_plan is null or (case when v_plan = 'none' then fr.tier is null else fr.tier = v_plan end))
       and (not v_problem or fr.problem_count > 0)
       and (v_q = ''
            or strpos(lower(coalesce(fr.name, '')), v_q) > 0 or strpos(lower(coalesce(fr.phone, '')), v_q) > 0
            or strpos(lower(coalesce(fr.industry_name, '')), v_q) > 0
            or strpos(lower(coalesce(fr.owner ->> 'name', '')), v_q) > 0 or strpos(lower(coalesce(fr.owner ->> 'email', '')), v_q) > 0
            or (v_digits is not null and strpos(regexp_replace(coalesce(fr.phone, ''), '\D', '', 'g'), v_digits) > 0))
  ),
  counted as (select count(*)::int as total from matching),
  paging as (select c.total, least(v_page, greatest(0, ceil(c.total::numeric / v_size)::int - 1)) as pg from counted c),
  ordered as (
    select m.*, row_number() over (order by
             case when v_sort = 'problems' then m.problem_count end desc nulls last,
             case when v_sort = 'problems' then m.has_urgent::int end desc nulls last,
             case when v_sort = 'name' then lower(m.name) end asc nulls last,
             case when v_sort = 'oldest' then m.created_at end asc nulls first,
             case when v_sort = 'oldest' then m.id end desc,
             case when v_sort <> 'oldest' then m.created_at end desc nulls last,
             case when v_sort <> 'oldest' then m.id end asc) as rn
      from matching m
  ),
  page_rows as (
    select o.* from ordered o, paging pg where o.rn > pg.pg * v_size and o.rn <= (pg.pg + 1) * v_size
  )
  select jsonb_build_object(
    'total', (select total from paging), 'page', (select pg from paging), 'size', v_size, 'sort', v_sort, 'unavailable', '[]'::jsonb,
    'industries', (select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'name', i.name, 'is_active', i.is_active, 'identity', i.identity,
                     'businesses', (select count(*) from base bs where bs.industry_id = i.id)) order by i.name), '[]'::jsonb)
                     from public.industries i where i.is_active or exists (select 1 from base bs where bs.industry_id = i.id)),
    'stats', (select jsonb_build_object('totalBusinesses', count(*), 'live', count(*) filter (where fr.stage = 'live'),
                'drafts', count(*) filter (where fr.stage = 'draft'), 'activeWorkspaces', count(*) filter (where fr.is_active),
                'pendingInvitations', count(*) filter (where fr.cancelled_at is null and fr.owner ->> 'status' in ('pending','sent') and not (fr.owner ->> 'expired')::boolean),
                'withProblems', count(*) filter (where fr.problem_count > 0), 'complete', count(*) filter (where fr.stage = 'complete')) from full_rows fr),
    'rows', (select coalesce(jsonb_agg(jsonb_build_object(
               'id', pr.id, 'name', pr.name, 'industry_id', pr.industry_id, 'industry_name', pr.industry_name, 'identity', pr.identity,
               'phone', pr.phone, 'timezone', pr.timezone, 'onboarding_status', pr.onboarding_status, 'is_active', pr.is_active,
               'created_at', pr.created_at, 'suspended_at', pr.suspended_at, 'cancel_at', pr.cancel_at, 'cancelled_at', pr.cancelled_at,
               'stage', pr.stage, 'cancelling', pr.cancelling, 'setupDone', pr.setup_done, 'owner', pr.owner, 'cameFrom', pr.came_from,
               'plan', case when pr.tier is not null then jsonb_build_object('tier', pr.tier, 'version', pr.version, 'billing_interval', pr.billing_interval) end,
               'subscription', case when pr.sub_status is not null then jsonb_build_object('status', pr.sub_status) end,
               'problems', jsonb_build_object('count', pr.problem_count, 'items',
                  coalesce((select jsonb_agg(e) from (select e from jsonb_array_elements(pr.problem_items) with ordinality t(e, o) order by o limit 3) z), '[]'::jsonb)),
               'lastCallAt', (select c.created_at from public.calls c where c.business_id = pr.id order by c.created_at desc limit 1)
             ) order by pr.rn), '[]'::jsonb) from page_rows pr)
  ) into v_out;
  return v_out;
end $$;
revoke all on function public.zella_admin_businesses_page(jsonb) from public, anon;
grant execute on function public.zella_admin_businesses_page(jsonb) to authenticated, service_role;

commit;
