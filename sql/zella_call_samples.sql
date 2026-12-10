-- Zella Voice: the weekly call sample queue (owner decisions D6, AP12 and AA5, 2 Dec 2026; rules AI-17, SUP-1, PRV-3,
-- PRV-7, TEN-8, SCL-1, SCL-2). AI-17 asks for a weekly sample of real conversations, reviewed with privacy controls;
-- nothing built did that.
--   1. call_samples: one row per sampled call (business_id, call_id, the week), its verdict (right, wrong_fact,
--      should_take_message, other) with a note, who reviewed it and when. Server only.
--   2. zella_call_samples_build(week_start): picks, for the 7 days before week_start (a Monday, midnight to midnight UTC
--      whatever the session's time zone), from each live
--      business that is not in a sensitive industry (zella_sensitive_industry: healthcare, dental, veterinary, legal,
--      financial services, insurance, childcare are never sampled), answered inbound calls the receptionist handled:
--      2% of its calls rounded up, at most 5, at most 200 in all. Same week twice adds nothing. Server only (a job).
--   3. calls.content: a named platform permission (owners and Super admins hold it; a restricted role gets it only
--      through the second-person permission request). zella_call_samples(actor, week, limit, offset): the queue with
--      business, industry, time and length; no caller name, number, summary or transcript. zella_call_sample_open(
--      actor, sample, reason): the transcript, after a typed reason, audited (calls.sample_transcript_opened), with
--      phone numbers (last 4 kept), emails and the customer's own name masked. zella_call_sample_verdict(actor,
--      sample, verdict, note): recorded once, audited, the note masked like the transcript (the sampled call's customer
--      name included); a wrong_fact verdict raises a platform alert for the owner and
--      the partner (call_sample_wrong_fact).
--   4. zella_call_samples_summary(actor, week): the owner's weekly summary (the owner or the partner only): counts by
--      verdict and every wrong_fact item, masked.
--   5. The pg_cron job zella_call_samples_build, Mondays 06:17 UTC, created switched OFF.
-- Who can do what after it: admins with calls.content review; the owner and the partner read the summary.
-- Every function here is new: absent or exactly this file's version, otherwise VERSION_MISMATCH. Safe to run twice.
-- Needs sql/zella_platform_approvers.sql. Verify: tests/aiphone_call_samples/run.sh.
-- Rollback: sql/rollback/zella_call_samples_rollback.sql.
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
    "public.zella_mask_call_text(text,uuid)": "a514cf8cc9da6e103844e519e2a8cd18",
    "public.zella_call_samples_build(date)": "97d14f585af829e00c6d142c9e398063",
    "public.zella_call_samples(uuid,date,integer,integer)": "4beaaea183f16b1d9dc23120f53ff831",
    "public.zella_call_sample_open(uuid,uuid,text)": "92b6e3ee888592f00dcc62ea0c1d8e16",
    "public.zella_call_sample_verdict(uuid,uuid,text,text)": "f02107ad741fe312521b83f834795bab",
    "public.zella_call_samples_summary(uuid,date)": "163115d9c931f9a8e2772e562552e673"
  }';
begin
  if to_regprocedure('public.zella_sensitive_industry(uuid)') is null or to_regprocedure('public.zella_platform_is_approver(uuid)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing (apply sql/zella_platform_approvers.sql first)';
  end if;
  if to_regclass('public.call_samples') is not null and not exists (
       select 1 from pg_description where objoid = to_regclass('public.call_samples') and objsubid = 0 and description like 'Zella Voice weekly call samples%') then
    raise exception 'VERSION_MISMATCH: a different call_samples table already exists';
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
end $$;

-- 1
create table if not exists public.call_samples (
  id uuid primary key default gen_random_uuid(),
  week_start date not null check (extract(isodow from week_start) = 1),
  business_id uuid not null references public.businesses (id) on delete cascade,
  call_id uuid not null unique references public.calls (id) on delete cascade,
  status text not null default 'waiting' check (status in ('waiting', 'reviewed')),
  verdict text check (verdict in ('right', 'wrong_fact', 'should_take_message', 'other')),
  note text check (note is null or length(note) <= 500),
  reviewed_by uuid,
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  constraint call_samples_reviewed check ((status = 'reviewed') = (verdict is not null and reviewed_at is not null))
);
comment on table public.call_samples is 'Zella Voice weekly call samples for review (AI-17, AP12, AA5) (sql/zella_call_samples.sql)';
create index if not exists call_samples_week_idx on public.call_samples (week_start, status, created_at);
create index if not exists call_samples_business_idx on public.call_samples (business_id);
alter table public.call_samples enable row level security;
revoke all on table public.call_samples from public, anon, authenticated, service_role;
grant select on table public.call_samples to service_role;

-- phone numbers (last 4 kept), emails, and the call's own customer's first and last name
create or replace function public.zella_mask_call_text(p_text text, p_customer uuid)
returns text language plpgsql stable security definer set search_path = public as $$
declare v text := p_text; n text;
begin
  if v is null then return null; end if;
  v := regexp_replace(v, '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}', '[email]', 'g');
  v := regexp_replace(v, '\+?\(?[0-9][0-9 ().-]{5,}([0-9]{4})', '[number ending \1]', 'g');
  for n in select x from public.customers c, unnest(array[c.first_name, c.last_name]) x where c.id = p_customer and length(btrim(coalesce(x, ''))) >= 2 loop
    v := regexp_replace(v, '\m' || regexp_replace(btrim(n), '([^A-Za-z0-9 ])', '\\\1', 'g') || '\M', '[name]', 'gi');
  end loop;
  return v;
end $$;

-- 2
create or replace function public.zella_call_samples_build(p_week_start date default null)
returns integer language plpgsql security definer set search_path = public as $$
declare v_week date := coalesce(p_week_start, date_trunc('week', now() at time zone 'UTC')::date); n integer;
begin
  if extract(isodow from v_week) <> 1 then raise exception 'NOT_A_MONDAY'; end if;
  if exists (select 1 from public.call_samples where week_start = v_week) then return 0; end if;
  with eligible as (
    select c.id, c.business_id, row_number() over (partition by c.business_id order by md5(c.id::text || v_week::text)) rn,
           count(*) over (partition by c.business_id) total
      from public.calls c join public.businesses b on b.id = c.business_id
     where c.direction = 'inbound' and c.ai_handled and c.status in ('answered', 'completed')
       and coalesce(c.started_at, c.created_at) >= (v_week - 7)::timestamp at time zone 'UTC'
       and coalesce(c.started_at, c.created_at) < v_week::timestamp at time zone 'UTC'
       and b.onboarding_status = 'active' and b.is_active and b.suspended_at is null and b.cancelled_at is null
       and not public.zella_sensitive_industry(b.id)),
  picked as (select id, business_id from eligible where rn <= least(5, ceil(total * 0.02)) order by md5(id::text || 'pick' || v_week::text) limit 200)
  insert into public.call_samples (week_start, business_id, call_id)
  select v_week, business_id, id from picked on conflict (call_id) do nothing;
  get diagnostics n = row_count;
  return n;
end $$;

-- 3
create or replace function public.zella_call_samples(p_actor uuid, p_week date default null, p_limit integer default 50, p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_week date := coalesce(p_week, date_trunc('week', now() at time zone 'UTC')::date);
begin
  if not public.zella_actor_can(p_actor, 'calls.content') then raise exception 'NOT_ALLOWED'; end if;
  return jsonb_build_object('week_start', v_week,
    'total', (select count(*) from public.call_samples where week_start = v_week),
    'reviewed', (select count(*) from public.call_samples where week_start = v_week and status = 'reviewed'),
    'samples', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'business_id', s.business_id, 'business_name', b.name,
                  'industry', i.name, 'at', coalesce(c.started_at, c.created_at), 'seconds', c.duration_seconds, 'status', s.status,
                  'verdict', s.verdict, 'note', s.note, 'reviewed_at', s.reviewed_at) order by (s.status = 'waiting') desc, s.created_at, s.id)
       from (select * from public.call_samples where week_start = v_week order by (status = 'waiting') desc, created_at, id
             limit least(greatest(coalesce(p_limit, 50), 1), 100) offset greatest(coalesce(p_offset, 0), 0)) s
       join public.calls c on c.id = s.call_id join public.businesses b on b.id = s.business_id left join public.industries i on i.id = b.industry_id), '[]'::jsonb));
end $$;

create or replace function public.zella_call_sample_open(p_actor uuid, p_id uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare s public.call_samples; c public.calls; v_reason text;
begin
  if not public.zella_actor_can(p_actor, 'calls.content') then raise exception 'NOT_ALLOWED'; end if;
  v_reason := public.zella_admin_reason(p_reason);
  select * into s from public.call_samples where id = p_id;
  if s.id is null then raise exception 'NOT_FOUND'; end if;
  if public.zella_sensitive_industry(s.business_id) then raise exception 'NOT_ALLOWED'; end if;   -- never, even if sampled before a change of industry
  select * into c from public.calls where id = s.call_id and business_id = s.business_id;
  if c.id is null then raise exception 'NOT_FOUND'; end if;
  perform public.zella_actor_audit(p_actor, 'calls.sample_transcript_opened', 'call', c.id, s.business_id, null,
    jsonb_build_object('sample', s.id, 'reason', v_reason));
  return jsonb_build_object('id', s.id, 'transcript', public.zella_mask_call_text(c.transcript, c.customer_id),
    'summary', public.zella_mask_call_text(c.summary, c.customer_id), 'masked', true);
end $$;

create or replace function public.zella_call_sample_verdict(p_actor uuid, p_id uuid, p_verdict text, p_note text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare s public.call_samples; v_note text := nullif(left(btrim(coalesce(p_note, '')), 500), '');
begin
  if not public.zella_actor_can(p_actor, 'calls.content') then raise exception 'NOT_ALLOWED'; end if;
  if p_verdict is null or p_verdict not in ('right', 'wrong_fact', 'should_take_message', 'other') then raise exception 'INVALID_VERDICT'; end if;
  if p_verdict in ('wrong_fact', 'other') and v_note is null then raise exception 'NOTE_REQUIRED'; end if;
  select * into s from public.call_samples where id = p_id for update;
  if s.id is null then raise exception 'NOT_FOUND'; end if;
  if s.status = 'reviewed' then raise exception 'ALREADY_REVIEWED'; end if;
  update public.call_samples set status = 'reviewed', verdict = p_verdict,
         note = public.zella_mask_call_text(v_note, (select c.customer_id from public.calls c where c.id = s.call_id and c.business_id = s.business_id)),
         reviewed_by = p_actor, reviewed_at = now() where id = s.id returning * into s;
  perform public.zella_actor_audit(p_actor, 'calls.sample_reviewed', 'call_sample', s.id, s.business_id, null, jsonb_build_object('verdict', p_verdict));
  if p_verdict = 'wrong_fact' then
    perform public.zella_platform_alert('call_sample_wrong_fact', 'A sampled call gave a wrong fact',
      'A reviewer marked a sampled call as a wrong fact. Open the weekly sample summary to see it.', 'warning', s.business_id, s.id::text,
      jsonb_build_object('sample', s.id, 'for', 'owner_and_partner'));
  end if;
  return jsonb_build_object('id', s.id, 'status', s.status, 'verdict', s.verdict);
end $$;

-- 4
create or replace function public.zella_call_samples_summary(p_actor uuid, p_week date default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_week date := coalesce(p_week, date_trunc('week', now() at time zone 'UTC')::date);
begin
  if not public.zella_platform_is_approver(p_actor) then raise exception 'APPROVER_REQUIRED'; end if;
  return jsonb_build_object('week_start', v_week,
    'total', (select count(*) from public.call_samples where week_start = v_week),
    'reviewed', (select count(*) from public.call_samples where week_start = v_week and status = 'reviewed'),
    'by_verdict', coalesce((select jsonb_object_agg(verdict, n) from (select verdict, count(*) n from public.call_samples
                             where week_start = v_week and verdict is not null group by verdict) x), '{}'::jsonb),
    'wrong_facts', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'business_id', s.business_id, 'business_name', b.name, 'note', s.note,
                     'reviewed_at', s.reviewed_at, 'reviewed_by_email', (select u.email from auth.users u where u.id = s.reviewed_by)) order by s.reviewed_at)
                   from public.call_samples s join public.businesses b on b.id = s.business_id
                  where s.week_start = v_week and s.verdict = 'wrong_fact'), '[]'::jsonb));
end $$;

revoke all on function public.zella_mask_call_text(text, uuid), public.zella_call_samples_build(date), public.zella_call_samples(uuid, date, integer, integer),
  public.zella_call_sample_open(uuid, uuid, text), public.zella_call_sample_verdict(uuid, uuid, text, text), public.zella_call_samples_summary(uuid, date)
  from public, anon, authenticated;
grant execute on function public.zella_call_samples_build(date), public.zella_call_samples(uuid, date, integer, integer),
  public.zella_call_sample_open(uuid, uuid, text), public.zella_call_sample_verdict(uuid, uuid, text, text), public.zella_call_samples_summary(uuid, date)
  to service_role;

-- 5
do $$ declare v_id bigint; begin
  -- two steps: cron.job is only named once the cron schema is known to exist (a database without pg_cron skips this)
  if to_regnamespace('cron') is not null then
    if not exists (select 1 from cron.job where jobname = 'zella_call_samples_build') then
      v_id := cron.schedule('zella_call_samples_build', '17 6 * * 1', 'select public.zella_call_samples_build(null)');
      if to_regprocedure('cron.alter_job(bigint,text,text,text,text,boolean)') is not null then
        perform cron.alter_job(job_id := v_id, active := false);
      else
        update cron.job set active = false where jobid = v_id;
      end if;
    end if;
  end if;
end $$;

commit;
