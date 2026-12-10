-- Rollback of sql/zella_location_pilot.sql: drops the four functions, the catalog row and the two platform settings.
-- Refuses, changing nothing: ROLLBACK_DRIFT (a function changed since), ROLLBACK_ORDER (sql/zella_location_lifecycle.sql
-- still applied), ROLLBACK_BLOCKED (the pilot switch is on, a pilot business is named, or a request to turn the switch
-- on is open: the owner and the partner turn it off and clear it first). Audit rows stay. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare f record;
  owned constant jsonb := '{
    "public.zella_business_regulated(uuid)": "043ee8c8dc16da4187bfbd01f3983254",
    "public.zella_location_pilot_problem(uuid,boolean)": "1d164adc7b5d7654d8b3eabd11c76a67",
    "public.zella_location_pilot_on(uuid)": "927752311e1d57f1cf6de32d41c056bf",
    "public.zella_location_pilot_set(uuid,text)": "0ea940dc660a09cd10b4bcd49e9687f6",
    "public.zella_location_pilot_state()": "561a20c9dc7967c0ecc1d20ce5099d3e"
  }';
begin
  if to_regclass('public.location_requests') is not null then raise exception 'ROLLBACK_ORDER: roll back sql/zella_location_lifecycle.sql first'; end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(owned) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_location_pilot.sql', f.sig;
    end if;
  end loop;
  -- held to commit: the two setting rows and new switch requests, so no pilot is named or switched on between these checks
  -- and the deletes
  -- first the switch catalog, which a request to turn a switch on reads before it writes: a request already past that
  -- read finishes first (and then blocks this rollback); a later one waits and finds the switch gone (UNKNOWN_SWITCH)
  lock table public.live_switch_catalog in access exclusive mode;
  perform 1 from public.platform_settings where key in ('locations_pilot_enabled', 'locations_pilot_business') for update;
  if to_regclass('public.live_switch_requests') is not null then lock table public.live_switch_requests in share row exclusive mode; end if;
  if exists (select 1 from public.platform_settings where (key = 'locations_pilot_enabled' and value = 'true'::jsonb)
                                                        or (key = 'locations_pilot_business' and value <> 'null'::jsonb)) then
    raise exception 'ROLLBACK_BLOCKED: the Locations pilot is on or a pilot business is named';
  end if;
  if to_regclass('public.live_switch_requests') is not null then   -- nested: the query is planned only when the table exists
    if exists (select 1 from public.live_switch_requests where switch_key = 'locations_pilot_enabled' and status = 'requested'
                and expires_at >= now()) then   -- an expired request can't be approved any more, so it doesn't block
      raise exception 'ROLLBACK_BLOCKED: a request to turn the Locations pilot on is open';
    end if;
  end if;
end $$;

drop function if exists public.zella_location_pilot_state();
drop function if exists public.zella_location_pilot_set(uuid, text);
drop function if exists public.zella_location_pilot_on(uuid);
drop function if exists public.zella_location_pilot_problem(uuid, boolean);
drop function if exists public.zella_business_regulated(uuid);
delete from public.platform_settings where key in ('locations_pilot_enabled', 'locations_pilot_business');
delete from public.live_switch_catalog where key = 'locations_pilot_enabled';

commit;
