-- Rollback of sql/zella_location_screens.sql: drops the eight functions and staff_locations.
-- Refuses, changing nothing: ROLLBACK_DRIFT (a function changed since); ROLLBACK_BLOCKED (a staff member is linked to
-- locations: customer data, DB-4). Reads only otherwise. Safe to run twice.
begin;
do $$
declare f record; v boolean;
  owned constant jsonb := '{
    "public.zella_staff_locations_set(uuid,uuid[],text)": "5302ab7fcef107218155208499c54647",
    "public.zella_location_open_at(uuid,timestamptz)": "ee601330a848e20adb8cc587206daa77",
    "public.zella_location_waiting(uuid)": "c467159da68456b6a95c05ed2d6a8f46",
    "public.zella_location_staff(uuid)": "9f5c07966c35f0c94559de67190f0d37",
    "public.zella_location_calls_today(uuid)": "d9428cdb2375a2b92fbe72fb2064efe7",
    "public.zella_location_card(uuid)": "87339657e594c9a330c1f10b7cf182c0",
    "public.zella_location_cards(uuid,integer,integer)": "5c75d3e845d585c6063fba3551db1afb",
    "public.zella_location_history(uuid,integer,timestamptz)": "263faf27cdfc1b9c581784e464522585"
  }';
begin
  if to_regclass('public.location_close_moves') is not null then raise exception 'ROLLBACK_ORDER: roll back sql/zella_location_close_choices.sql first'; end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(owned) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_location_screens.sql', f.sig;
    end if;
  end loop;
  if to_regclass('public.staff_locations') is not null then
    execute 'select exists (select 1 from public.staff_locations)' into v;
    if v then raise exception 'ROLLBACK_BLOCKED: staff are linked to locations'; end if;
  end if;
end $$;
drop function if exists public.zella_location_history(uuid, integer, timestamptz);
drop function if exists public.zella_location_cards(uuid, integer, integer);
drop function if exists public.zella_location_card(uuid);
drop function if exists public.zella_location_calls_today(uuid);
drop function if exists public.zella_location_staff(uuid);
drop function if exists public.zella_location_waiting(uuid);
drop function if exists public.zella_location_open_at(uuid, timestamptz);
drop function if exists public.zella_staff_locations_set(uuid, uuid[], text);
drop table if exists public.staff_locations;
commit;
