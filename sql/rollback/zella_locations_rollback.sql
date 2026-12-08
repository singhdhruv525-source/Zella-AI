-- Rollback of sql/zella_locations.sql: removes the location_id columns, their foreign keys, indexes and fill triggers,
-- the new-business trigger, the policies, the functions, member_locations, location_settings and locations, and the
-- business_members (business_id, id) key this file added. Everything else is exactly as before.
-- Refuses, changing nothing:
--   ROLLBACK_DRIFT    a function this file made has changed since
--   ROLLBACK_BLOCKED  a business has a location other than its main, a setting changed for a location, a member limited
--                     to locations, a paused location, a main location renamed by someone, or a row pointing at a location other than its
--                     business's main: that is customer data and a rollback never deletes it (DB-4). The owner decides.
--   ROLLBACK_ORDER    a later locations file (zella_location_*.sql) is still applied: roll that back first.
-- Main locations made by the migration hold nothing but the business's own name, so they are dropped with the table.
-- Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- businesses, business_members, business_phone_numbers, appointments, callbacks and calls carry the voice and call path: wait at most 2 seconds for a lock on them, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare f record; t text; v boolean;
  owned constant jsonb := '{
    "public.zella_location_main(uuid)": "b9ea22ed67fc0f6ce62667f7615e7a6e",
    "public.zella_location_new_business_trg()": "cef39290b63b944f1d4cd38a80f70e19",
    "public.zella_location_fill_trg()": "6d4ed52443d1e0f790c13430aa96107d",
    "public.zella_location_actor(uuid,text[],text,text)": "e10abb28c0dd24099420ac29375599b0",
    "public.zella_location_visible(uuid)": "304255751260490057c3a6828378eb6c",
    "public.zella_location_business_value(uuid,text)": "ada41434bf415505257b135d2af094bd",
    "public.zella_location_setting_check(uuid,text,jsonb)": "83a5e15143945dc2f5fdd52339fdaa11",
    "public.zella_location_effective(uuid,text)": "1fa3015027810ad70db62460d8f8d7aa",
    "public.zella_locations_list(uuid,integer,integer)": "33503bd26ad8f8d43712c34a6212ebf3",
    "public.zella_location_settings(uuid)": "30551b2bbee28ac17c766bb53cdee524",
    "public.zella_location_setting_set(uuid,text,jsonb,text)": "920af8176004bfca7b0f169a3a25d1b6",
    "public.zella_location_setting_reset(uuid,text,text)": "b58261b47ea1b383aa1cd7569fa9ddee",
    "public.zella_member_locations_set(uuid,uuid[],text,uuid[])": "f8d39cbf96550923e7e71f296f3980f5",
    "public.zella_member_locations(uuid)": "09092ea24589e169f04f4c0ea6034557",
    "public.zella_member_locations_body(uuid)": "811cf9f6b967c0eb8f372dcfcad41056",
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
  -- writers wait until this rollback commits (then find the tables gone), so nothing is written between the checks and the drops
  -- the tables whose triggers write or read locations first, in the order their writers take them (a new business, then
  -- its main location; a row, then its location), so a writer never holds one while this rollback holds the other
  lock table public.businesses in share row exclusive mode;
  lock table public.appointments, public.calls, public.callbacks, public.resources, public.business_phone_numbers in access exclusive mode;
  lock table public.locations, public.location_settings, public.member_locations in access exclusive mode;
  if exists (select 1 from public.locations where not is_main) then raise exception 'ROLLBACK_BLOCKED: a business has a location other than its main'; end if;
  if exists (select 1 from public.location_settings) then raise exception 'ROLLBACK_BLOCKED: a setting is changed for a location'; end if;
  if exists (select 1 from public.member_locations) then raise exception 'ROLLBACK_BLOCKED: a member is limited to locations'; end if;
  -- a pause (when, until, why) is the owner's decision, kept like any other customer data
  if exists (select 1 from public.locations where status = 'paused' or paused_at is not null or paused_until is not null or pause_reason is not null) then
    raise exception 'ROLLBACK_BLOCKED: a location is paused';
  end if;
  -- against the name each main was seeded with (seed_name), not the business's name today: a business renamed since
  -- leaves its untouched main droppable, and a main renamed since (or one with no seed name) is never dropped
  if exists (select 1 from public.locations l where l.name is distinct from l.seed_name) then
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
drop function if exists public.zella_member_locations_body(uuid);
drop function if exists public.zella_member_locations_set(uuid, uuid[], text, uuid[]);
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
do $$ begin   -- only when sql/zella_locations.sql added it
  if exists (select 1 from pg_constraint where conname = 'business_members_business_id_id_key' and conrelid = 'public.business_members'::regclass
              and obj_description(oid, 'pg_constraint') = 'Zella Voice: added by sql/zella_locations.sql') then
    alter table public.business_members drop constraint business_members_business_id_id_key;
  end if;
end $$;

commit;
