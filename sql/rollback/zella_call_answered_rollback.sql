-- Zella Voice: undo sql/zella_call_answered.sql exactly (DB-4, NN-10). zella_admin_industry_summary() goes back to the
-- applied version of sql/zella_admin_industry_reads.sql, byte for byte (md5 771fb8fa8101544c0bf7605a1ceef6a0, checked
-- after it is put back), keeping its grants; then zella_call_answered and zella_call_answered_min_seconds are dropped.
-- No table, column or row changes: the migration added no data, so there is none to restore.
-- Refuses, changing nothing (ROLLBACK_DRIFT): when the summary is neither the migration's version nor the applied one,
-- when either new function is not the migration's version, or when any other function still calls one of them (a
-- later file that uses the shared definition must be rolled back first).
-- Already rolled back: nothing to do (safe to run twice). Read committed, under the zella_schema_change lock.
-- Verify: tests/call_answered/run.sh (apply, roll back, compare with the state before, apply again).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  prod constant text := '771fb8fa8101544c0bf7605a1ceef6a0';
  mine constant text := '9a11c9cf9c599090202f26db35045383';
  known constant jsonb := '{
    "public.zella_call_answered(text,text,timestamp with time zone,integer,text,boolean,text,integer)": "166a8edd96ba46c47a85069c5c11abde",
    "public.zella_call_answered_min_seconds()": "33fc6ea91e3e2f18768a590f3c3c9088"
  }';
  s text; users text;
begin
  if to_regprocedure('public.zella_admin_industry_summary()') is null then
    raise exception 'ROLLBACK_DRIFT: zella_admin_industry_summary() is missing; nothing was changed';
  end if;
  s := md5(pg_get_functiondef('public.zella_admin_industry_summary()'::regprocedure));
  if s not in (prod, mine) then
    raise exception 'ROLLBACK_DRIFT: zella_admin_industry_summary() has changed since this migration (%); nothing was changed', s;
  end if;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> known ->> s then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration; nothing was changed', s;
    end if;
  end loop;
  select string_agg(p.oid::regprocedure::text, ', ') into users from pg_proc p
   where p.prosrc ~ 'zella_call_answered' and p.oid <> 'public.zella_admin_industry_summary()'::regprocedure
     and p.oid not in (select to_regprocedure(k) from jsonb_object_keys(known) k where to_regprocedure(k) is not null);
  if users is not null then
    raise exception 'ROLLBACK_DRIFT: other functions still call the shared definition (%); roll them back first; nothing was changed', users;
  end if;
end $$;

-- the applied version, exactly as sql/zella_admin_industry_reads.sql created it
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

drop function if exists public.zella_call_answered(text, text, timestamptz, integer, text, boolean, text, integer);
drop function if exists public.zella_call_answered_min_seconds();

do $$ begin
  if md5(pg_get_functiondef('public.zella_admin_industry_summary()'::regprocedure)) <> '771fb8fa8101544c0bf7605a1ceef6a0' then
    raise exception 'ROLLBACK_DRIFT: zella_admin_industry_summary() did not come back exactly';
  end if;
  if to_regprocedure('public.zella_call_answered(text,text,timestamp with time zone,integer,text,boolean,text,integer)') is not null
     or to_regprocedure('public.zella_call_answered_min_seconds()') is not null then
    raise exception 'ROLLBACK_DRIFT: a function of the migration is still there';
  end if;
end $$;
commit;
