-- Rollback of sql/zella_location_screens.sql: drops the eight functions and staff_locations.
-- Refuses, changing nothing: ROLLBACK_DRIFT (a function changed since); ROLLBACK_BLOCKED (a staff member is linked to
-- locations: customer data, DB-4). Reads only otherwise. Safe to run twice.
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
    "public.zella_staff_locations_set(uuid,uuid[],text,uuid[])": "620b8d3d26bbad89e83dcfcabc3eee4a",
    "public.zella_location_period_next(date,time,time,text,timestamptz)": "0b3bcbca77679b3c66307d23f1f99c74",
    "public.zella_location_local_first(timestamp,text,timestamptz)": "b56a5cb83290ac5b9001c29244cd6134",
    "public.zella_location_open_at(uuid,timestamptz)": "10ae1448a7d77d4d06b68a6228a2ddb1",
    "public.zella_location_waiting(uuid)": "c467159da68456b6a95c05ed2d6a8f46",
    "public.zella_location_staff(uuid)": "9f5c07966c35f0c94559de67190f0d37",
    "public.zella_location_calls_today(uuid)": "fc4e32bab7f053aa8e5384e83081cbf5",
    "public.zella_location_card(uuid)": "87339657e594c9a330c1f10b7cf182c0",
    "public.zella_location_cards(uuid,integer,integer)": "5c75d3e845d585c6063fba3551db1afb",
    "public.zella_location_history(uuid,integer,timestamptz,uuid)": "f96704ac8a0364218001aad49b5ef736"
  }';
begin
  if to_regclass('public.location_close_moves') is not null then raise exception 'ROLLBACK_ORDER: roll back sql/zella_location_close_choices.sql first'; end if;
  if to_regclass('public.location_email_intents') is not null then   -- its staff link emails are triggers on staff_locations
    raise exception 'ROLLBACK_ORDER: roll back sql/zella_location_emails.sql first';
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(owned) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_location_screens.sql', f.sig;
    end if;
  end loop;
  if to_regclass('public.staff_locations') is not null then
    lock table public.staff_locations in access exclusive mode;   -- held to commit: no link is saved between this check and the drop
    execute 'select exists (select 1 from public.staff_locations)' into v;
    if v then raise exception 'ROLLBACK_BLOCKED: staff are linked to locations'; end if;
  end if;
end $$;
drop function if exists public.zella_location_history(uuid, integer, timestamptz, uuid);
drop function if exists public.zella_location_cards(uuid, integer, integer);
drop function if exists public.zella_location_card(uuid);
drop function if exists public.zella_location_calls_today(uuid);
drop function if exists public.zella_location_staff(uuid);
drop function if exists public.zella_location_waiting(uuid);
drop function if exists public.zella_location_open_at(uuid, timestamptz);
drop function if exists public.zella_location_period_next(date, time, time, text, timestamptz);
drop function if exists public.zella_location_local_first(timestamp, text, timestamptz);
drop function if exists public.zella_staff_locations_set(uuid, uuid[], text, uuid[]);
drop table if exists public.staff_locations;
commit;
