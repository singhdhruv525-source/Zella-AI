-- Zella Voice: every emergency call is acknowledged by a person within 15 minutes, otherwise on call is alerted again
-- (owner decision AP9, 2 Dec 2026; rules AI-4, AI-6, OBS-2, ARC-5, SCL-2). Before this file an emergency call that nobody
-- acknowledged got one team reminder after 10 minutes (zella_check_escalation_acks) and nothing reached Zella Voice.
--   1. emergency_ack_alerts: one row per emergency call alerted (call_id, business_id, how many times, when). Server only.
--   2. zella_emergency_ack_check(): for each emergency call (calls.escalation_reason = 'emergency') not acknowledged and
--      not resolved 15 minutes after it was escalated (and less than 2 days ago), alert again every 15 minutes, at most
--      4 times: the business's team and on call through zella_notify (urgent, kind emergency_unacknowledged, the
--      call's page) and Zella Voice through one urgent platform alert per call (emergency_unacknowledged, no caller
--      details). At most 100 calls a run. Each call is checked again once locked, so overlapping runs never alert it twice
--      inside 15 minutes. Acknowledging the call (zella_acknowledge_escalation) stops it.
--   3. zella_aiphone_emergencies(actor, days): the Quality list (businesses.view): business, when, acknowledged after
--      how many minutes or not yet, times alerted (late: neither acknowledged nor resolved within 15 minutes); no caller
--      name, number or transcript. At most 100 calls, the ones still
--      waiting chosen and listed first.
--   4. The pg_cron job zella_emergency_ack_check, every 5 minutes, created switched OFF (the owner switches it on).
-- Who can do what after it: nobody signed in calls these; the server and the job do. Every function here is new:
-- absent or exactly this file's version, otherwise VERSION_MISMATCH. Safe to run twice.
-- Verify: tests/aiphone_emergency_ack/run.sh. Rollback: sql/rollback/zella_emergency_ack_rollback.sql.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- businesses and calls carry the voice and call path: wait at most 2 seconds for a lock on them, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare
  f record;
  mine constant jsonb := '{
    "public.zella_emergency_ack_check()": "b09662f7a71a06afa2b88006c8d01a46",
    "public.zella_aiphone_emergencies(uuid,integer)": "d8334f39c9c4faad43dbd9349fc72b37"
  }';
begin
  if to_regprocedure('public.zella_notify(uuid,text,text,text,text,text,uuid,uuid)') is null
     or to_regprocedure('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)') is null
     or to_regprocedure('public.zella_actor_can(uuid,text)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  if to_regclass('public.emergency_ack_alerts') is not null and not exists (
       select 1 from pg_description where objoid = to_regclass('public.emergency_ack_alerts') and objsubid = 0 and description like 'Zella Voice emergency calls alerted%') then
    raise exception 'VERSION_MISMATCH: a different emergency_ack_alerts table already exists';
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
end $$;

-- 1
create table if not exists public.emergency_ack_alerts (
  call_id uuid primary key references public.calls (id) on delete cascade,
  business_id uuid not null references public.businesses (id) on delete cascade,
  times smallint not null default 1 check (times between 1 and 4),
  first_alerted_at timestamptz not null default now(),
  last_alerted_at timestamptz not null default now()
);
comment on table public.emergency_ack_alerts is 'Zella Voice emergency calls alerted again for want of a person''s acknowledgement in 15 minutes (sql/zella_emergency_ack.sql)';
create index if not exists emergency_ack_alerts_business_idx on public.emergency_ack_alerts (business_id, first_alerted_at desc);
create index if not exists calls_open_emergencies_idx on public.calls (escalated_at)
  where escalation_reason = 'emergency' and escalation_acknowledged_at is null and escalation_resolved_at is null;
alter table public.emergency_ack_alerts enable row level security;
revoke all on table public.emergency_ack_alerts from public, anon, authenticated, service_role;
grant select on table public.emergency_ack_alerts to service_role;

-- 2
create or replace function public.zella_emergency_ack_check()
returns integer language plpgsql security definer set search_path = public as $$
declare c record; n integer := 0; v_mins integer; v_times smallint; v_last timestamptz;
begin
  for c in select x.id, x.business_id, x.escalated_at, e.times from public.calls x left join public.emergency_ack_alerts e on e.call_id = x.id
            where x.escalation_reason = 'emergency' and x.escalation_acknowledged_at is null and x.escalation_resolved_at is null
              and x.escalated_at <= now() - interval '15 minutes' and x.escalated_at > now() - interval '2 days'
              and (e.call_id is null or (e.times < 4 and e.last_alerted_at <= now() - interval '15 minutes'))
            order by x.escalated_at limit 100 for update of x skip locked loop
    -- a run that overlapped this one may have alerted this call after the list above was read: check again now that
    -- the call is locked, against the latest tracking row, and leave it if it is no longer due
    v_times := null; v_last := null;
    select times, last_alerted_at into v_times, v_last from public.emergency_ack_alerts where call_id = c.id for update;
    if v_times is not null and (v_times >= 4 or v_last > now() - interval '15 minutes') then continue; end if;
    v_mins := floor(extract(epoch from now() - c.escalated_at) / 60)::int;
    perform public.zella_notify(c.business_id, 'emergency_unacknowledged', 'Emergency call not picked up yet',
      'An emergency call came in ' || v_mins || ' minutes ago and nobody has acknowledged it. Please call back now.', 'urgent', 'calls', c.id);
    perform public.zella_platform_alert('emergency_unacknowledged', 'Emergency call not acknowledged within 15 minutes',
      'Nobody at the business has acknowledged it after ' || v_mins || ' minutes; the business''s team and on call were alerted again.',
      'urgent', c.business_id, c.id::text, jsonb_build_object('call', c.id, 'minutes', v_mins));
    insert into public.emergency_ack_alerts (call_id, business_id) values (c.id, c.business_id)
    on conflict (call_id) do update set times = emergency_ack_alerts.times + 1, last_alerted_at = now();
    n := n + 1;
  end loop;
  -- acknowledged or resolved since: their platform alerts close. Every alerted call has an emergency_ack_alerts row, so
  -- the calls are reached by their key through it, never by casting every call's id to text
  update public.platform_alerts a set status = 'resolved', resolved_at = now(), resolution_note = 'Acknowledged by the business'
   where a.kind = 'emergency_unacknowledged' and a.status <> 'resolved'
     and exists (select 1 from public.emergency_ack_alerts e join public.calls x on x.id = e.call_id
                  where e.call_id::text = a.dedupe_key and (x.escalation_acknowledged_at is not null or x.escalation_resolved_at is not null));
  return n;
end $$;

-- 3
create or replace function public.zella_aiphone_emergencies(p_actor uuid, p_days integer default 7)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_days integer := least(greatest(coalesce(p_days, 7), 1), 31);
begin
  if not public.zella_actor_can(p_actor, 'businesses.view') then raise exception 'NOT_ALLOWED'; end if;
  return (with e as (
      select x.id, x.business_id, x.escalated_at, x.escalation_acknowledged_at, x.escalation_resolved_at, coalesce(a.times, 0) times
        from public.calls x left join public.emergency_ack_alerts a on a.call_id = x.id
       where x.escalation_reason = 'emergency' and x.escalated_at > now() - make_interval(days => v_days))
    select jsonb_build_object('days', v_days, 'as_of', now(), 'total', (select count(*) from e),
      'not_acknowledged', (select count(*) from e where escalation_acknowledged_at is null and escalation_resolved_at is null),
      'late', (select count(*) from e where coalesce(escalation_acknowledged_at, escalation_resolved_at, now()) > escalated_at + interval '15 minutes'),
      'calls', coalesce((select jsonb_agg(jsonb_build_object('call_id', e.id, 'business_id', e.business_id, 'business_name', b.name,
                  'escalated_at', e.escalated_at,
                  'acknowledged_after_minutes', case when e.escalation_acknowledged_at is not null
                                                     then floor(extract(epoch from e.escalation_acknowledged_at - e.escalated_at) / 60)::int end,
                  'waiting_minutes', case when e.escalation_acknowledged_at is null and e.escalation_resolved_at is null
                                          then floor(extract(epoch from now() - e.escalated_at) / 60)::int end,
                  'resolved', e.escalation_resolved_at is not null, 'times_alerted', e.times)
                order by (e.escalation_acknowledged_at is null and e.escalation_resolved_at is null) desc, e.escalated_at desc)
             from (select * from e order by (escalation_acknowledged_at is null and escalation_resolved_at is null) desc, escalated_at desc limit 100) e join public.businesses b on b.id = e.business_id), '[]'::jsonb)));
end $$;

revoke all on function public.zella_emergency_ack_check(), public.zella_aiphone_emergencies(uuid, integer) from public, anon, authenticated;
grant execute on function public.zella_emergency_ack_check(), public.zella_aiphone_emergencies(uuid, integer) to service_role;

-- 4
do $$ declare v_id bigint; begin
  -- two steps: cron.job is only named once the cron schema is known to exist (a database without pg_cron skips this)
  if to_regnamespace('cron') is not null then
    if not exists (select 1 from cron.job where jobname = 'zella_emergency_ack_check') then
      v_id := cron.schedule('zella_emergency_ack_check', '*/5 * * * *', 'select public.zella_emergency_ack_check()');
      if to_regprocedure('cron.alter_job(bigint,text,text,text,text,boolean)') is not null then
        perform cron.alter_job(job_id := v_id, active := false);
      else
        update cron.job set active = false where jobid = v_id;
      end if;
    end if;
  end if;
end $$;

commit;
