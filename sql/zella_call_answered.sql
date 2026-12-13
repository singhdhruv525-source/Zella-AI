-- Zella Voice: ONE shared definition of an "answered" call (owner, 13 Dec 2026: "a call counts as answered when a
-- person answered it, or when the AI actually handled it"; design note
-- docs/superpowers/specs/2026-12-13-answered-call-definition.md; decision D-286; NN-11, UX-1, ARC-7).
-- PURPOSE: the admin Overview's "Answered today" (zella_admin_industry_summary, sql/zella_admin_industry_reads.sql,
-- applied 9 Dec 2026) counted a call as answered when answered_at was set or ai_handled was true. Every inbound call
-- row is created with ai_handled = true, and answered_at is the moment the AI picked up (the provider's
-- "in-progress"), so a caller who hung up during the greeting, a dropped call, a silent caller, even a call the
-- missed-call rule marked missed, all counted as answered. This file adds the definition and makes the Overview use it:
--   public.zella_call_answered(direction, status, ended_at, duration_seconds, transfer_status, ai_handled,
--   ended_reason, min_seconds) returns boolean, immutable. True only for an inbound call that has ended (ended_at
--   set) with status 'completed' (not missed, failed or still in progress), and then either
--     a person took it: transfer_status = 'connected' (written only by zella_record_inbound_call, from the
--       provider's end reason assistant-forwarded-call), or
--     the AI handled it: ai_handled, the provider-reported duration_seconds is longer than min_seconds, and the
--       provider's end reason (calls.metadata ->> 'ended_reason') is not one where no conversation happened or the
--       assistant failed (silence, voicemail, did-not..., no-answer, busy, error, failed, exceeded).
--   Anything unknown (no duration yet, no end time, another status) is NOT answered, never null. answered_at is not
--   used: it is the AI's pickup time, not proof of a conversation. Outbound calls are never "answered" here (the
--   calls table holds calls to a business; Zella Voice's own calls are callbacks and follow-up tasks).
--   public.zella_call_answered_min_seconds() returns integer, stable: the line min_seconds must be, the platform's
--   missed-call line (setting missed_call_max_seconds, default 6, the same line zella_call_integrity_trg uses; 6 when
--   unset or not a number from 0 to 3600). Every caller passes it, read once per query: reading the setting inside
--   zella_call_answered for every call made the Overview about 5 times slower than its budget allows (SCL-4).
--   Both are server only: execute for the server role and the definer functions that call them, nobody else (SEC-6,
--   SEC-7); search_path pinned empty (SEC-5); no tenant data is read.
--   zella_admin_industry_summary(): reads the line once and counts today's calls with zella_call_answered; everything
--   else is byte for byte the applied version (sql/zella_admin_industry_reads.sql).
-- DEPENDS ON: sql/zella_admin_industry_reads.sql (applied), public.zella_setting(text, jsonb), the calls columns above.
-- WHO CAN DO WHAT AFTER: unchanged. Signed in platform admins with businesses.view read the summary as before; only
--   the server role can execute the two new functions. No table, column, row or table grant changes.
-- VERSION GUARD (DB-3): zella_admin_industry_summary() must be production's (md5 771fb8fa8101544c0bf7605a1ceef6a0,
--   the applied file's) or this file's (second run); each new function must be absent or this file's. Otherwise
--   VERSION_MISMATCH and nothing changes. Safe to run twice (DB-2). Read committed, under the zella_schema_change lock.
-- VERIFY: tests/call_answered/run.sh on an ISOLATED copy of production (tests/lib/build_live.sh). Never production.
--   After an apply: select md5(pg_get_functiondef('public.zella_admin_industry_summary()'::regprocedure)) is this
--   file's md5 (in the guard below), and select public.zella_call_answered('inbound', 'completed', now(), 30, null,
--   true, 'customer-ended-call', public.zella_call_answered_min_seconds()) is true.
-- ROLLBACK: sql/rollback/zella_call_answered_rollback.sql puts back the applied summary exactly (md5 771fb8fa...) and
--   drops both functions. No data to restore.
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  prod constant text := '771fb8fa8101544c0bf7605a1ceef6a0';   -- zella_admin_industry_summary(), applied 9 Dec 2026
  mine constant text := '9a11c9cf9c599090202f26db35045383';   -- this file's zella_admin_industry_summary()
  known constant jsonb := '{
    "public.zella_call_answered(text,text,timestamp with time zone,integer,text,boolean,text,integer)": "166a8edd96ba46c47a85069c5c11abde",
    "public.zella_call_answered_min_seconds()": "33fc6ea91e3e2f18768a590f3c3c9088"
  }';
  s text;
begin
  if to_regprocedure('public.zella_setting(text,jsonb)') is null then
    raise exception 'VERSION_MISMATCH: public.zella_setting(text, jsonb) is missing; nothing was changed';
  end if;
  if (select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'calls'
        and column_name in ('direction', 'status', 'ended_at', 'duration_seconds', 'transfer_status', 'ai_handled', 'metadata')) <> 7 then
    raise exception 'VERSION_MISMATCH: a calls column this definition reads is missing; nothing was changed';
  end if;
  if to_regprocedure('public.zella_admin_industry_summary()') is null then
    raise exception 'VERSION_MISMATCH: zella_admin_industry_summary() is missing (apply sql/zella_admin_industry_reads.sql first); nothing was changed';
  end if;
  s := md5(pg_get_functiondef('public.zella_admin_industry_summary()'::regprocedure));
  if s not in (prod, mine) then
    raise exception 'VERSION_MISMATCH: zella_admin_industry_summary() is not the applied version (%); nothing was changed', s;
  end if;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> known ->> s then
      raise exception 'VERSION_MISMATCH: a different % already exists; nothing was changed', s;
    end if;
  end loop;
  -- another overload of either name would make calls ambiguous
  if exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('zella_call_answered', 'zella_call_answered_min_seconds')
               and p.oid::regprocedure::text not in (select k from jsonb_object_keys(known) k)
               and 'public.' || p.oid::regprocedure::text not in (select k from jsonb_object_keys(known) k)) then
    raise exception 'VERSION_MISMATCH: another function named zella_call_answered or zella_call_answered_min_seconds exists; nothing was changed';
  end if;
end $$;

-- the one definition (ARC-7). When unsure, a call is NOT answered.
create or replace function public.zella_call_answered(
  p_direction text, p_status text, p_ended_at timestamptz, p_duration_seconds integer,
  p_transfer_status text, p_ai_handled boolean, p_ended_reason text, p_min_seconds integer)
returns boolean language sql immutable set search_path = '' as $f$
  select coalesce(
    p_direction = 'inbound' and p_status = 'completed' and p_ended_at is not null
    and (
      -- a person took it: the provider reported the call forwarded to the business's transfer number
      p_transfer_status = 'connected'
      -- the AI handled it: longer than the line, ended without a no-conversation or failure reason
      or (p_ai_handled and p_duration_seconds > p_min_seconds
          and lower(coalesce(p_ended_reason, '')) !~ '(silence|voicemail|did-not|no-answer|busy|error|failed|exceeded)')),
    false)
$f$;
revoke all on function public.zella_call_answered(text, text, timestamptz, integer, text, boolean, text, integer) from public, anon, authenticated;
grant execute on function public.zella_call_answered(text, text, timestamptz, integer, text, boolean, text, integer) to service_role;
comment on function public.zella_call_answered(text, text, timestamptz, integer, text, boolean, text, integer) is
  'The one definition of an answered call (sql/zella_call_answered.sql, D-286): inbound, ended, completed, and a person took it (transfer connected) or the AI handled it (longer than p_min_seconds, which callers take from zella_call_answered_min_seconds(), and no silence, voicemail, no-answer or failure end reason).';

-- its line: the platform's missed-call line, read once per query by each caller
create or replace function public.zella_call_answered_min_seconds()
returns integer language sql stable set search_path = '' as $f$
  select case when jsonb_typeof(s.v) = 'number' and (s.v #>> '{}')::numeric between 0 and 3600
              then floor((s.v #>> '{}')::numeric)::integer else 6 end
    from (select public.zella_setting('missed_call_max_seconds', '6'::jsonb) as v) s
$f$;
revoke all on function public.zella_call_answered_min_seconds() from public, anon, authenticated;
grant execute on function public.zella_call_answered_min_seconds() to service_role;
comment on function public.zella_call_answered_min_seconds() is
  'The seconds a call must last to count as handled by the AI (sql/zella_call_answered.sql): missed_call_max_seconds, 6 when unset or not a number from 0 to 3600.';

create or replace function public.zella_admin_industry_summary()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v jsonb; v_others int; v_zone text; v_zones text[] := '{}'; v_line integer;
begin
  perform public.zella_admin_require('businesses.view');
  v_line := public.zella_call_answered_min_seconds();   -- the answered line, read once for every call below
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
                                        -- answered: the one shared definition (sql/zella_call_answered.sql)
                                        and public.zella_call_answered(c.direction, c.status, c.ended_at, c.duration_seconds,
                                              c.transfer_status, c.ai_handled, c.metadata ->> 'ended_reason', v_line)) t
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

commit;
