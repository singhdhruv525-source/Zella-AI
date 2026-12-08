-- Zella Voice: the "Setup test calls" live switch and the record of each test call asked for (owner decision AA6,
-- 2 Dec 2026; rules COM-11, SUP-4, NN-3, ARC-8). COM-11 needs a passed test call before forwarding goes live; NN-3
-- says nothing reaches the real world without the owner's approval. AA6: a live switch, off by default, switched on
-- only by the owner and the partner together (sql/zella_platform_approvers.sql).
--   1. live_switch_catalog gets setup_test_calls_live, and platform_settings gets it as false. Nothing switches it on
--      here; zella_live_switch_request_on and zella_live_switch_decide do, with both people.
--   2. setup_test_calls: one row per test call asked for. Each belongs to one business (business_id) for good. A Zella
--      Voice number it names must be that business's own when it is asked for (checked in 3); the row keeps the number
--      called (destination) and own_zella_number, not a key to the number, so moving the number to another business
--      later (sql/zella_number_moves.sql) is never blocked and never takes this business's history with it (TEN-1, TEN-5).
--   3. zella_setup_test_call_request(actor, business, number, reason): an admin with businesses.manage, for a business
--      still in setup (not active, paused, failed or cancelled), only to the business's own phone (businesses.phone,
--      a valid US number) or one of its own Zella Voice numbers; never a number typed in. At most 5 a business in 24
--      hours (TOO_MANY). With the switch off the row is a dry run (mode dry_run); with it on, mode requested. This
--      function only records: nothing here or in the repository places a call. Audited
--      (telephony.setup_test_call_requested). zella_setup_test_calls(actor, business) lists them (businesses.view),
--      numbers masked to the last 4 digits.
-- Synthetic test calls to Zella Voice owned numbers (AP8) keep their own switch and are not built here.
-- Who can do what after it: admins with businesses.manage record test call requests; nobody places a call.
-- Every function here is new: absent or exactly this file's version, otherwise VERSION_MISMATCH. Safe to run twice.
-- Needs sql/zella_live_switches.sql (live_switch_catalog). Verify: tests/aiphone_setup_test_calls/run.sh.
-- Rollback: sql/rollback/zella_setup_test_calls_rollback.sql.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- businesses carries the voice and call path: wait at most 2 seconds for a lock on it, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare
  f record;
  mine constant jsonb := '{
    "public.zella_setup_test_call_request(uuid,uuid,uuid,text)": "8e497e28883c02dc324c15e7c5ca45dd",
    "public.zella_setup_test_calls(uuid,uuid)": "48e2510f5e7ad80fbe2fa6a8a4c09c9e"
  }';
begin
  if to_regclass('public.live_switch_catalog') is null or to_regprocedure('public.zella_actor_can(uuid,text)') is null
     or to_regprocedure('public.zella_actor_audit(uuid,text,text,uuid,uuid,jsonb,jsonb)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing (apply sql/zella_live_switches.sql first)';
  end if;
  if to_regclass('public.setup_test_calls') is not null and not exists (
       select 1 from pg_description where objoid = to_regclass('public.setup_test_calls') and objsubid = 0 and description like 'Zella Voice setup test calls%') then
    raise exception 'VERSION_MISMATCH: a different setup_test_calls table already exists';
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
end $$;

-- 1
insert into public.live_switch_catalog (key, sort) values ('setup_test_calls_live', 175) on conflict (key) do nothing;
insert into public.platform_settings (key, value) values ('setup_test_calls_live', 'false'::jsonb) on conflict (key) do nothing;

-- 2
create table if not exists public.setup_test_calls (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses (id) on delete cascade,
  own_zella_number boolean not null default false,
  destination text not null check (destination ~ '^\+1[2-9][0-9]{9}$'),
  mode text not null check (mode in ('dry_run', 'requested')),
  reason text not null check (length(reason) between 3 and 300),
  requested_by uuid not null,
  created_at timestamptz not null default now()
);
comment on table public.setup_test_calls is 'Zella Voice setup test calls asked for (AA6); nothing here places a call (sql/zella_setup_test_calls.sql)';
create index if not exists setup_test_calls_business_idx on public.setup_test_calls (business_id, created_at desc);
alter table public.setup_test_calls enable row level security;
revoke all on table public.setup_test_calls from public, anon, authenticated, service_role;
grant select on table public.setup_test_calls to service_role;

-- 3
create or replace function public.zella_setup_test_call_request(p_actor uuid, p_business uuid, p_number uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare b public.businesses; v_reason text; v_dest text; v_live boolean; t public.setup_test_calls;
begin
  if not public.zella_actor_can(p_actor, 'businesses.manage') then raise exception 'NOT_ALLOWED'; end if;
  v_reason := public.zella_admin_reason(p_reason);
  select * into b from public.businesses where id = p_business for update;
  if b.id is null then raise exception 'BUSINESS_NOT_FOUND'; end if;
  if b.cancelled_at is not null or b.onboarding_status in ('active', 'paused', 'failed') then raise exception 'NOT_IN_SETUP'; end if;
  if p_number is null then
    v_dest := regexp_replace(coalesce(b.phone, ''), '[^0-9+]', '', 'g');
    if v_dest ~ '^[2-9][0-9]{9}$' then v_dest := '+1' || v_dest; elsif v_dest ~ '^1[2-9][0-9]{9}$' then v_dest := '+' || v_dest; end if;
    if v_dest !~ '^\+1[2-9][0-9]{9}$' then raise exception 'NO_BUSINESS_NUMBER'; end if;
  else
    select e164 into v_dest from public.business_phone_numbers where id = p_number and business_id = b.id;
    if v_dest is null then raise exception 'NUMBER_NOT_FOUND'; end if;   -- another business's number reads as not found (TEN-3)
    if v_dest !~ '^\+1[2-9][0-9]{9}$' then raise exception 'NOT_A_US_NUMBER'; end if;
  end if;
  if (select count(*) from public.setup_test_calls where business_id = b.id and created_at > now() - interval '24 hours') >= 5 then
    raise exception 'TOO_MANY';
  end if;
  v_live := coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'setup_test_calls_live'), false);
  insert into public.setup_test_calls (business_id, own_zella_number, destination, mode, reason, requested_by)
  values (b.id, p_number is not null, v_dest, case when v_live then 'requested' else 'dry_run' end, v_reason, p_actor) returning * into t;
  perform public.zella_actor_audit(p_actor, 'telephony.setup_test_call_requested', 'setup_test_call', t.id, b.id, null,
    jsonb_build_object('mode', t.mode, 'to', '…' || right(v_dest, 4), 'own_number', p_number is not null, 'reason', v_reason));
  return jsonb_build_object('id', t.id, 'mode', t.mode, 'to', '…' || right(v_dest, 4), 'created_at', t.created_at);
end $$;

create or replace function public.zella_setup_test_calls(p_actor uuid, p_business uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.zella_actor_can(p_actor, 'businesses.view') then raise exception 'NOT_ALLOWED'; end if;
  return jsonb_build_object(
    'switch_on', coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'setup_test_calls_live'), false),
    'calls', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'mode', t.mode, 'to', '…' || right(t.destination, 4),
                         'own_zella_number', t.own_zella_number, 'reason', t.reason, 'created_at', t.created_at,
                         'requested_by_email', (select u.email from auth.users u where u.id = t.requested_by)) order by t.created_at desc)
                       from (select * from public.setup_test_calls where business_id = p_business order by created_at desc limit 50) t), '[]'::jsonb));
end $$;

revoke all on function public.zella_setup_test_call_request(uuid, uuid, uuid, text), public.zella_setup_test_calls(uuid, uuid) from public, anon, authenticated;
grant execute on function public.zella_setup_test_call_request(uuid, uuid, uuid, text), public.zella_setup_test_calls(uuid, uuid) to service_role;

commit;
