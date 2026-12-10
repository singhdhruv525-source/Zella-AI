-- Zella Voice: locations, step 5. Each new location's own go-live checklist (SUP-4, AA11): the ten steps of the
-- approved design plus AA11's services, location knowledge and owner sign-off, and the setup test call behind the
-- "Setup test calls" live switch (AA6). A location goes live only when every blocking step is done.
-- The main location keeps the business's own checklist (it is the business); this applies to the others.
-- Purpose:
--   1. zella_location_go_live_state(location): the ten steps, each done, to_do or warning, from what the database holds:
--      number (an active number at the location, COM-11), hours, transfers, greeting, texting (the business's one
--      texting registration approved, LO12; "not recorded" when the registration table is absent), services, location
--      knowledge (at least one answer for this location), staff (a warning only, never blocking, LO7; staff are not yet
--      linked to locations, so this counts the business's active staff), test call (the latest one passed), owner
--      sign-off. Returns the next step in words-ready codes and whether it is ready.
--   2. zella_location_signoff(location, reason): the business's owner only, after every other blocking step is done.
--      Platform admins can't sign off for the owner.
--   3. zella_location_test_call_request(location, reason): a platform admin with businesses.manage, a two step sign in
--      and a reason, only while the live switch setup_test_calls_enabled is on (off by default; on needs the owner and
--      the partner, AA2), only for a location still setting up, and only to that location's own active number. It
--      records the request (logged and audited); placing the call is a worker behind the same switch, not built here,
--      so nothing reaches the real world from this file (NN-3). zella_location_test_call_result(id, passed, note) is
--      the server's report (service role only).
--   4. zella_location_go_live(location, reason): the business's owner or admin, or a platform admin with a reason; only
--      while the business is the pilot; every blocking step done. Status becomes active, went_live_at is set and, for a
--      paid extra location, its metered days start (LO5, zella_location_extra_open). Audited.
-- Still not wired: no call is answered differently because a location is live (the voice path reads no location yet).
-- Dependencies: sql/zella_location_lifecycle.sql, sql/zella_location_pilot.sql, sql/zella_live_switches.sql.
-- Version guard (DB-3): every function here must be absent or exactly this file's. Safe to run twice; the switch is
-- never turned on here. Verify: tests/location_go_live/run.sh. Rollback: sql/rollback/zella_location_go_live_rollback.sql.
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- business_phone_numbers carries the voice and call path: wait at most 2 seconds for a lock on it, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare f record;
  owned constant jsonb := '{
    "public.zella_location_go_live_steps(uuid)": "80cc9f710b98270a968134ce5b12832e",
    "public.zella_location_go_live_state(uuid)": "812dd61b882b27f6ef05b5dd1f8e40f7",
    "public.zella_location_signoff(uuid,text)": "fd3f09abf8bc323b4e5b2f0904233118",
    "public.zella_location_test_call_request(uuid,text)": "f2310d25808ba36718ae5558b5be42ab",
    "public.zella_location_test_call_result(uuid,boolean,text)": "a9e151f7bf08117cbea9a2f08e3b2d75",
    "public.zella_location_go_live(uuid,text)": "bf9bf567525b02e683bbcf09c10c981c"
  }';
begin
  if to_regprocedure('public.zella_location_extra_open(uuid)') is null or to_regprocedure('public.zella_location_pilot_on(uuid)') is null
     or to_regclass('public.live_switch_catalog') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_location_lifecycle.sql and sql/zella_live_switches.sql first';
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(owned) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want
       and not (f.sig = 'public.zella_location_go_live_steps(uuid)' and md5(pg_get_functiondef(f.sig::regprocedure)) = '7702c6c60b54c69645c7051cd2c548c6') then   -- sql/zella_location_numbers.sql's
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
end $$;

insert into public.live_switch_catalog (key, sort) values ('setup_test_calls_enabled', 190) on conflict (key) do nothing;
insert into public.platform_settings (key, value) values ('setup_test_calls_enabled', 'false'::jsonb) on conflict (key) do nothing;

create table if not exists public.location_go_live_checks (
  business_id uuid not null,
  location_id uuid not null,
  step text not null check (step in ('owner_signoff')),
  done_by uuid not null,
  reason text check (reason is null or length(reason) <= 300),
  done_at timestamptz not null default now(),
  primary key (location_id, step),
  constraint location_go_live_checks_location_fkey foreign key (business_id, location_id) references public.locations (business_id, id)
);
comment on table public.location_go_live_checks is 'Zella Voice go-live steps a person confirms for a location (sql/zella_location_go_live.sql)';
create index if not exists location_go_live_checks_business_idx on public.location_go_live_checks (business_id, location_id);
alter table public.location_go_live_checks enable row level security;
revoke all on table public.location_go_live_checks from public, anon, authenticated;

create table if not exists public.location_test_calls (
  id uuid primary key default gen_random_uuid(),
  -- request order: given at insert, under the location's lock, so the latest request is the highest (created_at is the
  -- transaction's start and can be earlier than a request that committed before it)
  seq bigint generated always as identity,
  business_id uuid not null,
  location_id uuid not null,
  number_id uuid not null references public.business_phone_numbers (id),
  reason text not null check (length(reason) between 3 and 300),
  requested_by uuid not null,
  status text not null default 'requested' check (status in ('requested', 'passed', 'failed')),
  note text check (note is null or length(note) <= 300),
  created_at timestamptz not null default now(),
  finished_at timestamptz,
  constraint location_test_calls_location_fkey foreign key (business_id, location_id) references public.locations (business_id, id)
);
comment on table public.location_test_calls is 'Zella Voice setup test calls to a location''s own number, every one logged (sql/zella_location_go_live.sql)';
create unique index if not exists location_test_calls_one_open on public.location_test_calls (location_id) where status = 'requested';
create index if not exists location_test_calls_location_idx on public.location_test_calls (business_id, location_id, created_at desc);
alter table public.location_test_calls enable row level security;
revoke all on table public.location_test_calls from public, anon, authenticated;

-- the ten steps; server helper (callers authorize first)
-- created here unless sql/zella_location_numbers.sql already changed it (running this file again keeps that version)
do $outer$ begin
  if md5(pg_get_functiondef(to_regprocedure('public.zella_location_go_live_steps(uuid)'))) = '7702c6c60b54c69645c7051cd2c548c6' then return; end if;
  execute $sql$
create or replace function public.zella_location_go_live_steps(p_location uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $fn$
declare l public.locations; v_text text; v_staff integer; v_tc text; v jsonb; s jsonb := '[]';
begin
  select * into l from public.locations where id = p_location;
  if l.id is null then return null; end if;
  s := s || jsonb_build_object('step', 'number', 'blocking', true, 'state', case when exists (select 1 from public.business_phone_numbers n
          where n.business_id = l.business_id and n.location_id = l.id and n.status = 'active') then 'done' else 'to_do' end);
  v := public.zella_location_effective(l.id, 'hours');
  s := s || jsonb_build_object('step', 'hours', 'blocking', true, 'state', case when jsonb_typeof(v) = 'array' and jsonb_array_length(v) > 0 then 'done' else 'to_do' end);
  v := public.zella_location_effective(l.id, 'transfers');
  s := s || jsonb_build_object('step', 'transfers', 'blocking', true, 'state', case when coalesce(v ->> 'transfer_number', '') <> '' then 'done' else 'to_do' end);
  s := s || jsonb_build_object('step', 'greeting', 'blocking', true, 'state',
          case when length(btrim(coalesce(public.zella_location_effective(l.id, 'greeting') #>> '{}', ''))) > 0 then 'done' else 'to_do' end);
  if to_regclass('public.texting_registrations') is not null then
    execute 'select status from public.texting_registrations where business_id = $1' into v_text using l.business_id;
  end if;
  s := s || jsonb_build_object('step', 'texting', 'blocking', true, 'state', case when v_text = 'approved' then 'done' else 'to_do' end,
          'detail', case when to_regclass('public.texting_registrations') is null then 'not_recorded' else coalesce(v_text, 'not_started') end);
  v := public.zella_location_effective(l.id, 'services');
  s := s || jsonb_build_object('step', 'services', 'blocking', true, 'state', case when jsonb_typeof(v) = 'array' and jsonb_array_length(v) > 0 then 'done' else 'to_do' end);
  v := public.zella_location_effective(l.id, 'knowledge');
  s := s || jsonb_build_object('step', 'knowledge', 'blocking', true, 'state', case when jsonb_typeof(v) = 'array' and jsonb_array_length(v) > 0 then 'done' else 'to_do' end);
  select count(*) into v_staff from public.staff_members m where m.business_id = l.business_id and m.is_active;
  s := s || jsonb_build_object('step', 'staff', 'blocking', false, 'state', case when v_staff > 0 then 'done' else 'warning' end,
          'detail', 'business_wide', 'count', v_staff);
  select t.status into v_tc from public.location_test_calls t where t.location_id = l.id order by t.seq desc limit 1;
  s := s || jsonb_build_object('step', 'test_call', 'blocking', true, 'state', case when v_tc = 'passed' then 'done' else 'to_do' end,
          'detail', coalesce(v_tc, 'none'));
  s := s || jsonb_build_object('step', 'owner_signoff', 'blocking', true, 'state',
          case when exists (select 1 from public.location_go_live_checks c where c.location_id = l.id and c.step = 'owner_signoff') then 'done' else 'to_do' end);
  return s;
end $fn$;
$sql$;
end $outer$;
revoke all on function public.zella_location_go_live_steps(uuid) from public, anon, authenticated;

create or replace function public.zella_location_go_live_state(p_location uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare l public.locations; a jsonb; s jsonb;
begin
  select * into l from public.locations where id = p_location;
  if l.id is null then raise exception 'NOT_ALLOWED'; end if;
  a := public.zella_location_actor(l.business_id, array['owner', 'admin', 'manager'], 'businesses.view', null);
  if a ->> 'kind' = 'member' and not public.zella_location_visible(l.id) then raise exception 'NOT_ALLOWED'; end if;
  if l.is_main then
    return jsonb_build_object('location_id', l.id, 'status', l.status, 'uses_business_checklist', true);
  end if;
  s := public.zella_location_go_live_steps(l.id);
  return jsonb_build_object('location_id', l.id, 'status', l.status, 'uses_business_checklist', false, 'steps', s,
    'done', (select count(*) from jsonb_array_elements(s) x where x ->> 'state' = 'done'), 'total', jsonb_array_length(s),
    'ready', not exists (select 1 from jsonb_array_elements(s) x where (x ->> 'blocking')::boolean and x ->> 'state' <> 'done'),
    'next', (select x ->> 'step' from jsonb_array_elements(s) with ordinality x(x, n) where (x ->> 'blocking')::boolean and x ->> 'state' <> 'done' order by n limit 1),
    'test_calls_on', coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'setup_test_calls_enabled'), false));
end $$;
revoke all on function public.zella_location_go_live_state(uuid) from public, anon;
grant execute on function public.zella_location_go_live_state(uuid) to authenticated;

create or replace function public.zella_location_signoff(p_location uuid, p_reason text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare l public.locations; a jsonb;
begin
  select * into l from public.locations where id = p_location for update;
  if l.id is null then raise exception 'NOT_ALLOWED'; end if;
  a := public.zella_location_actor(l.business_id, array['owner'], null, p_reason);   -- the business owner only (AA11)
  if l.status <> 'setting_up' or l.is_main then raise exception 'NOT_IN_SETUP'; end if;
  if exists (select 1 from jsonb_array_elements(public.zella_location_go_live_steps(l.id)) x
              where (x ->> 'blocking')::boolean and x ->> 'step' <> 'owner_signoff' and x ->> 'state' <> 'done') then
    raise exception 'STEPS_NOT_DONE';
  end if;
  insert into public.location_go_live_checks (business_id, location_id, step, done_by, reason)
  values (l.business_id, l.id, 'owner_signoff', auth.uid(), a ->> 'reason') on conflict (location_id, step) do nothing;
  perform public.zella_actor_audit(auth.uid(), 'location.owner_signed_off', 'location', l.id, l.business_id, null, jsonb_build_object('reason', a ->> 'reason'));
  return public.zella_location_go_live_state(l.id);
end $$;
revoke all on function public.zella_location_signoff(uuid, text) from public, anon;
grant execute on function public.zella_location_signoff(uuid, text) to authenticated;

create or replace function public.zella_location_test_call_request(p_location uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare l public.locations; v_reason text; v_number uuid; v_id uuid; v_clash boolean;
begin
  select * into l from public.locations where id = p_location;
  if l.id is null or auth.uid() is null or not public.zella_admin_can('businesses.manage') or not public.zella_mfa_satisfied() then raise exception 'NOT_ALLOWED'; end if;
  v_reason := public.zella_admin_reason(p_reason);
  -- the switch row stays share locked to the insert: turning it off waits for this request, or this request waits and sees it off
  if not coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'setup_test_calls_enabled' for share), false) then
    raise exception 'SETUP_TEST_CALLS_OFF';
  end if;
  select * into l from public.locations where id = p_location for update;   -- a go-live in flight finishes first; then it is no longer in setup
  if l.status <> 'setting_up' then raise exception 'NOT_IN_SETUP'; end if;
  select n.id into v_number from public.business_phone_numbers n where n.business_id = l.business_id and n.location_id = l.id and n.status = 'active'
   order by n.created_at limit 1;
  if v_number is null then raise exception 'NO_NUMBER'; end if;
  if exists (select 1 from public.location_test_calls where location_id = l.id and status = 'requested') then raise exception 'TEST_CALL_OPEN'; end if;
  -- a forwarded number another business has or forwards (sql/zella_location_numbers.sql, once applied): no call is asked
  -- for; the answer is the generic "can't verify this number yet" (it never says why), and the team is alerted
  if to_regprocedure('public.zella_location_number_clash(uuid)') is not null then
    execute 'select public.zella_location_number_clash($1)' into v_clash using l.id;
    if v_clash then
      perform public.zella_platform_alert('location_number_clash', 'A location''s forwarding number is another business''s',
        'The setup test call was not asked for. Check the number with the business before anything else.', 'urgent', l.business_id, l.id::text,
        jsonb_build_object('location_id', l.id));
      perform public.zella_actor_audit(auth.uid(), 'location.test_call_refused', 'location', l.id, l.business_id, null,
        jsonb_build_object('location_id', l.id, 'why', 'cant_verify_yet'));
      return jsonb_build_object('result', 'cant_verify_yet', 'location_id', l.id);
    end if;
  end if;
  insert into public.location_test_calls (business_id, location_id, number_id, reason, requested_by) values (l.business_id, l.id, v_number, v_reason, auth.uid())
  returning id into v_id;
  perform public.zella_actor_audit(auth.uid(), 'location.test_call_requested', 'location_test_call', v_id, l.business_id, null,
    jsonb_build_object('location_id', l.id, 'number_id', v_number, 'reason', v_reason));
  return jsonb_build_object('result', 'requested', 'test_call_id', v_id);
end $$;
revoke all on function public.zella_location_test_call_request(uuid, text) from public, anon;
grant execute on function public.zella_location_test_call_request(uuid, text) to authenticated;

create or replace function public.zella_location_test_call_result(p_test_call uuid, p_passed boolean, p_note text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare t public.location_test_calls;
begin
  if p_passed is null then raise exception 'DECISION_REQUIRED'; end if;
  select * into t from public.location_test_calls where id = p_test_call for update;
  if t.id is null then raise exception 'NOT_FOUND'; end if;
  if t.status <> 'requested' then raise exception 'ALREADY_RECORDED'; end if;
  update public.location_test_calls set status = case when p_passed then 'passed' else 'failed' end, note = left(btrim(p_note), 300), finished_at = now() where id = t.id;
  perform public.zella_actor_audit(null, 'location.test_call_result', 'location_test_call', t.id, t.business_id, jsonb_build_object('status', 'requested'),
    jsonb_build_object('status', case when p_passed then 'passed' else 'failed' end));
  return jsonb_build_object('result', case when p_passed then 'passed' else 'failed' end, 'test_call_id', t.id);
end $$;
revoke all on function public.zella_location_test_call_result(uuid, boolean, text) from public, anon, authenticated;
grant execute on function public.zella_location_test_call_result(uuid, boolean, text) to service_role;

create or replace function public.zella_location_go_live(p_location uuid, p_reason text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare l public.locations; a jsonb; st jsonb;
begin
  select * into l from public.locations where id = p_location;
  if l.id is null then raise exception 'NOT_ALLOWED'; end if;
  a := public.zella_location_actor(l.business_id, array['owner', 'admin'], 'businesses.manage', p_reason);
  -- a platform admin also needs businesses.view: going live reads the checklist (zella_location_go_live_state)
  if a ->> 'kind' = 'platform' and not public.zella_admin_can('businesses.view') then raise exception 'NOT_ALLOWED'; end if;
  select * into l from public.locations where id = p_location for update;
  if l.status <> 'setting_up' or l.is_main then raise exception 'NOT_IN_SETUP'; end if;
  if not public.zella_location_pilot_on(l.business_id) then raise exception 'LOCATIONS_NOT_ENABLED'; end if;
  -- a number choice change in flight finishes first and is read as committed; one after waits until this commits
  -- (nested: the table exists once sql/zella_location_numbers.sql is applied)
  if to_regclass('public.location_number_choices') is not null then
    perform 1 from public.location_number_choices where location_id = l.id for share;
  end if;
  st := public.zella_location_go_live_state(l.id);
  if not (st ->> 'ready')::boolean then raise exception 'NOT_READY' using detail = 'next: ' || (st ->> 'next'); end if;
  update public.locations set status = 'active', went_live_at = now(), updated_at = now() where id = l.id;
  perform public.zella_location_extra_open(l.id);
  perform public.zella_actor_audit(auth.uid(), 'location.went_live', 'location', l.id, l.business_id, jsonb_build_object('status', 'setting_up'),
    jsonb_build_object('status', 'active', 'extra', l.is_extra, 'by', a ->> 'kind', 'reason', a ->> 'reason'));
  return jsonb_build_object('result', 'live', 'location_id', l.id, 'extra_days_started', l.is_extra);
end $$;
revoke all on function public.zella_location_go_live(uuid, text) from public, anon;
grant execute on function public.zella_location_go_live(uuid, text) to authenticated;

commit;
