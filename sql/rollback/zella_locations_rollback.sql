-- Rollback of sql/zella_locations.sql: removes the location_id columns, their foreign keys, indexes and fill triggers,
-- the new-business trigger, the policies, the functions, member_locations, location_settings and locations, and the
-- business_members (business_id, id) key this file added. Everything else is exactly as before.
-- Refuses, changing nothing:
--   ROLLBACK_DRIFT    a function this file made has changed since
--   ROLLBACK_BLOCKED  a business has a location other than its main, a setting changed for a location, a member limited
--                     to locations, a main location renamed by someone, or a row pointing at a location other than its
--                     business's main: that is customer data and a rollback never deletes it (DB-4). The owner decides.
--   ROLLBACK_ORDER    a later locations file (zella_location_*.sql) is still applied: roll that back first.
-- Main locations made by the migration hold nothing but the business's own name, so they are dropped with the table.
-- Safe to run twice.
begin;

do $$
declare f record; t text; v boolean;
  owned constant jsonb := '{
    "public.zella_location_main(uuid)": "b9ea22ed67fc0f6ce62667f7615e7a6e",
    "public.zella_location_new_business_trg()": "abdf648d3032a6add138d6d94ef0363f",
    "public.zella_location_fill_trg()": "508a984a8ef75d8fd72e16eb708caecc",
    "public.zella_location_actor(uuid,text[],text,text)": "e10abb28c0dd24099420ac29375599b0",
    "public.zella_location_visible(uuid)": "304255751260490057c3a6828378eb6c",
    "public.zella_location_business_value(uuid,text)": "b7d0624ee3875d856d514ca8526c6b6a",
    "public.zella_location_setting_check(uuid,text,jsonb)": "b9b646b0a4cb1040da2674647ea6f836",
    "public.zella_location_effective(uuid,text)": "1fa3015027810ad70db62460d8f8d7aa",
    "public.zella_locations_list(uuid,integer,integer)": "6ee68705e6b2d80b16a2015f10d69c74",
    "public.zella_location_settings(uuid)": "966ec70c3511a078a6021c6f5775d6a2",
    "public.zella_location_setting_set(uuid,text,jsonb,text)": "36c37275eecc76fe48644b7b7ec99960",
    "public.zella_location_setting_reset(uuid,text,text)": "9ced17ae3bf0d6457c250e416a76996c",
    "public.zella_member_locations_set(uuid,uuid[],text)": "6a2fdf0efdc734098fb4951b3bac5fd5",
    "public.zella_member_locations(uuid)": "3ef0ab2e18114c106d50247ff2d92274",
    "public.zella_location_backfill(text,integer)": "d02885514fa2011c91279ef691524794"
  }';
begin
  if to_regclass('public.resource_reservations') is not null or to_regclass('public.location_requests') is not null
     or to_regclass('public.location_go_live_checks') is not null or to_regclass('public.location_pilot') is not null
     or to_regprocedure('public.zella_appointment_time_zone(uuid)') is not null then
    raise exception 'ROLLBACK_ORDER: roll back the later locations files first';
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(owned) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_locations.sql', f.sig;
    end if;
  end loop;
  if to_regclass('public.locations') is null then return; end if;
  if exists (select 1 from public.locations where not is_main) then raise exception 'ROLLBACK_BLOCKED: a business has a location other than its main'; end if;
  if exists (select 1 from public.location_settings) then raise exception 'ROLLBACK_BLOCKED: a setting is changed for a location'; end if;
  if exists (select 1 from public.member_locations) then raise exception 'ROLLBACK_BLOCKED: a member is limited to locations'; end if;
  if exists (select 1 from public.locations l join public.businesses b on b.id = l.business_id
              where l.name not in (coalesce(nullif(left(btrim(b.name), 80), ''), 'Main'), 'Main')) then
    raise exception 'ROLLBACK_BLOCKED: a main location was renamed';
  end if;
  foreach t in array array['appointments', 'calls', 'callbacks', 'resources', 'business_phone_numbers'] loop
    if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = t and column_name = 'location_id') then
      execute format('select exists (select 1 from public.%I x join public.locations l on l.id = x.location_id where not l.is_main)', t) into v;
      if v then raise exception 'ROLLBACK_BLOCKED: % has a row at a location other than the main', t; end if;
    end if;
  end loop;
end $$;

do $$
declare t text;
begin
  foreach t in array array['appointments', 'calls', 'callbacks', 'resources', 'business_phone_numbers'] loop
    execute format('drop trigger if exists zella_location_fill on public.%I', t);
    execute format('alter table public.%I drop constraint if exists %I', t, t || '_location_fkey');
    execute format('drop index if exists public.%I', t || '_location_idx');
    execute format('alter table public.%I drop column if exists location_id', t);
  end loop;
end $$;
drop trigger if exists zella_location_new_business on public.businesses;

drop function if exists public.zella_member_locations(uuid);
drop function if exists public.zella_member_locations_set(uuid, uuid[], text);
drop function if exists public.zella_location_setting_reset(uuid, text, text);
drop function if exists public.zella_location_setting_set(uuid, text, jsonb, text);
drop function if exists public.zella_location_settings(uuid);
drop function if exists public.zella_locations_list(uuid, integer, integer);
drop function if exists public.zella_location_effective(uuid, text);
drop function if exists public.zella_location_setting_check(uuid, text, jsonb);
drop function if exists public.zella_location_business_value(uuid, text);
drop function if exists public.zella_location_backfill(text, integer);
drop function if exists public.zella_location_fill_trg();
drop function if exists public.zella_location_new_business_trg();
drop function if exists public.zella_location_main(uuid);
drop table if exists public.member_locations;
drop table if exists public.location_settings;
drop table if exists public.locations;
drop function if exists public.zella_location_visible(uuid);
drop function if exists public.zella_location_actor(uuid, text[], text, text);
alter table public.business_members drop constraint if exists business_members_business_id_id_key;

commit;
