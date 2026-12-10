-- Rollback of sql/zella_location_go_live.sql: drops the six functions, location_test_calls, location_go_live_checks,
-- the setup_test_calls_enabled setting and its catalog row.
-- Refuses, changing nothing: ROLLBACK_DRIFT (a function changed since); ROLLBACK_BLOCKED (a test call was logged, an
-- owner signed off, the switch is on or a request to turn it on is open: records and live state, DB-4). Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare f record; v boolean;
  owned constant jsonb := '{
    "public.zella_location_go_live_steps(uuid)": "80cc9f710b98270a968134ce5b12832e",
    "public.zella_location_go_live_state(uuid)": "812dd61b882b27f6ef05b5dd1f8e40f7",
    "public.zella_location_signoff(uuid,text)": "fd3f09abf8bc323b4e5b2f0904233118",
    "public.zella_location_test_call_request(uuid,text)": "f2310d25808ba36718ae5558b5be42ab",
    "public.zella_location_test_call_result(uuid,boolean,text)": "a9e151f7bf08117cbea9a2f08e3b2d75",
    "public.zella_location_go_live(uuid,text)": "bf9bf567525b02e683bbcf09c10c981c"
  }';
begin
  if to_regclass('public.location_number_choices') is not null then raise exception 'ROLLBACK_ORDER: roll back sql/zella_location_numbers.sql first'; end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(owned) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_location_go_live.sql', f.sig;
    end if;
  end loop;
  -- held to commit: the switch row, new switch requests and both record tables, so nothing is turned on, asked for or
  -- recorded between these checks and the drops (a test call request in flight waits, then fails)
  -- first the switch catalog, which a request to turn a switch on reads before it writes: a request already past that
  -- read finishes first (and then blocks this rollback); a later one waits and finds the switch gone (UNKNOWN_SWITCH)
  lock table public.live_switch_catalog in access exclusive mode;
  perform 1 from public.platform_settings where key = 'setup_test_calls_enabled' for update;
  if to_regclass('public.live_switch_requests') is not null then lock table public.live_switch_requests in share row exclusive mode; end if;
  if to_regclass('public.location_test_calls') is not null then
    lock table public.location_test_calls, public.location_go_live_checks in access exclusive mode;
  end if;
  if exists (select 1 from public.platform_settings where key = 'setup_test_calls_enabled' and value = 'true'::jsonb)
     or (to_regclass('public.live_switch_requests') is not null
         and exists (select 1 from public.live_switch_requests where switch_key = 'setup_test_calls_enabled' and status = 'requested'
                      and expires_at >= now())) then   -- an expired request can't be approved any more, so it doesn't block
    raise exception 'ROLLBACK_BLOCKED: the Setup test calls switch is on or asked for';
  end if;
  if to_regclass('public.location_test_calls') is not null then
    execute 'select exists (select 1 from public.location_test_calls) or exists (select 1 from public.location_go_live_checks)' into v;
    if v then raise exception 'ROLLBACK_BLOCKED: test calls or owner sign-offs are recorded'; end if;
  end if;
end $$;

drop function if exists public.zella_location_go_live(uuid, text);
drop function if exists public.zella_location_test_call_result(uuid, boolean, text);
drop function if exists public.zella_location_test_call_request(uuid, text);
drop function if exists public.zella_location_signoff(uuid, text);
drop function if exists public.zella_location_go_live_state(uuid);
drop function if exists public.zella_location_go_live_steps(uuid);
drop table if exists public.location_test_calls;
drop table if exists public.location_go_live_checks;
delete from public.platform_settings where key = 'setup_test_calls_enabled';
delete from public.live_switch_catalog where key = 'setup_test_calls_enabled';

commit;
