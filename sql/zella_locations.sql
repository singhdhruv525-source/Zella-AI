-- Zella Voice: locations, step 1 (expand, DB-6). Every business gets exactly one location, named after the business
-- (REQ-LOC-01, LO10); a location's settings are the business's unless changed for that location (AA10, REQ-LOC-09,
-- ARC-6: platform -> industry -> business -> location -> record); members can later be limited to chosen locations
-- (REQ-LOC-06), and today's members keep every location (LO11); appointments, calls, callbacks, resources and phone
-- numbers get a nullable location_id (REQ-LOC-05).
-- Nothing a receptionist knows or does changes: no voice, booking, message or routing function reads a location yet
-- (LO14: that waits for the pilot). The business's own hours, greeting, transfers, services, address and time zone stay
-- where they are and stay the truth; a location only stores what is changed for it.
-- Purpose:
--   1. locations (tenant owned, TEN-10): name, main flag, status (setting_up, active, paused, closed), pause and close
--      details. unique (business_id, id) so children use composite foreign keys (TEN-5, REQ-DB-ISO-03). At most one main
--      per business, open names unique per business. A trigger gives every new business its main location; this file
--      gives every existing business one (status active: it is the business itself, so the business's own go-live
--      checklist stays its checklist). No row is ever deleted by a function; a closed location keeps its history.
--   2. location_settings: only the overrides, one row per location and setting (time_zone, address, hours, closures,
--      greeting, transfers, services, knowledge). zella_location_settings(location) returns each setting with its
--      effective value and "same_as_business" or "changed_here". Closed days add to the business's (a holiday entered
--      once for all locations stays on the business); knowledge exists only per location.
--   3. member_locations: a manager, staff member or viewer limited to chosen locations. No rows = every location, so
--      nobody's access changes (LO11). Owners and admins always see every location and can't be limited. There is no
--      "limited to none" state: the last limit is removed by setting the list to all (fail closed, SEC-9).
--   4. location_id (nullable, expand) on appointments, calls, callbacks, resources and business_phone_numbers, each with
--      a composite foreign key to locations (business_id, id) and an index (DB-15). New rows are filled by a trigger:
--      a call from the called number's location, a callback from its call's, everything else the main location; a
--      phone number moved to another business gets that business's main location. Existing rows are NOT rewritten
--      here (DB-5): zella_location_backfill(table, batch) fills them in batches once the owner approves.
--   5. Functions (authorize first, pinned search_path, stable codes, DB-12): zella_locations_list(business, limit,
--      offset), zella_location_settings(location), zella_location_setting_set(location, key, value, reason),
--      zella_location_setting_reset(location, key, reason), zella_member_locations_set(member, locations[], reason, expected[]: STALE when they changed since),
--      zella_member_locations(business). Writes: the business's owner or admin, or a platform admin with
--      businesses.manage, a verified two step sign in and a reason (LO9, TEN-6). Every write is audited (DB-13);
--      transfer numbers are recorded as "changed" only.
-- Dependencies: businesses, business_members, appointments, calls, callbacks, resources, business_phone_numbers,
-- business_hours, business_closures, business_languages, ai_agents, ai_agent_configs, audit_logs, zella_admin_can,
-- zella_admin_reason, zella_mfa_satisfied, zella_actor_audit (all live).
-- Who can do what after it: members read the locations they can see; owners and admins change location settings and
-- member limits; managers read settings (transfer numbers masked); staff and viewers read only the list. Platform admins
-- read with businesses.view and change with businesses.manage, both with a two step sign in; changes need a reason.
-- Signed out callers: nothing. Tables: row security on, read policies for members, no client writes.
-- Version guard (DB-3): every table this file needs must exist; every function this file creates must be absent or
-- exactly this file's (md5 below); a locations table without this file's comment is refused. Safe to run twice.
-- Production note (staged apply, so the large tables are not blocked by index builds inside this transaction): in the
-- approved window, outside any transaction, first run
--   alter table public.calls add column if not exists location_id uuid;
--   alter table public.appointments add column if not exists location_id uuid;
--   create index concurrently if not exists calls_location_idx on public.calls (business_id, location_id);
--   create index concurrently if not exists appointments_location_idx on public.appointments (business_id, location_id);
-- then check both are valid (a failed concurrent build leaves an invalid index under the same name):
--   select indexrelid::regclass, indisvalid from pg_index where indexrelid in ('public.calls_location_idx'::regclass, 'public.appointments_location_idx'::regclass);
-- an invalid one is dropped (drop index concurrently if exists public.<name>) and built again concurrently; this file
-- refuses to continue while either is invalid (INDEX_INVALID).
-- Then apply this file: its "if not exists" steps keep those indexes and build only the small ones. The rollback removes
-- them too, back to the state before the staged steps (checked on an isolated copy).
-- Verify: tests/locations/run.sh. Rollback: sql/rollback/zella_locations_rollback.sql (refuses once any business has a
-- second location, a changed setting, a member limit or a row pointing at a location other than its main; DB-4).
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- businesses, business_members, business_phone_numbers, appointments, callbacks and calls carry the voice and call path: wait at most 2 seconds for a lock on them, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare f record;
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
  if to_regclass('public.businesses') is null or to_regclass('public.business_members') is null or to_regclass('public.appointments') is null
     or to_regclass('public.calls') is null or to_regclass('public.callbacks') is null or to_regclass('public.resources') is null
     or to_regclass('public.business_phone_numbers') is null or to_regclass('public.business_hours') is null
     or to_regclass('public.business_closures') is null or to_regclass('public.business_languages') is null
     or to_regclass('public.ai_agent_configs') is null or to_regclass('public.audit_logs') is null
     or to_regprocedure('public.zella_admin_can(text)') is null or to_regprocedure('public.zella_admin_reason(text)') is null
     or to_regprocedure('public.zella_mfa_satisfied()') is null
     or to_regprocedure('public.zella_actor_audit(uuid,text,text,uuid,uuid,jsonb,jsonb)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  if to_regclass('public.locations') is not null and coalesce(obj_description(to_regclass('public.locations'), 'pg_class'), '')
       not like 'Zella Voice locations of a business%' then
    raise exception 'VERSION_MISMATCH: a different locations table already exists';
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(owned) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 1. locations
-- ---------------------------------------------------------------------------------------------------------------
create table if not exists public.locations (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses (id) on delete cascade,
  name text not null check (length(name) between 1 and 80 and name = btrim(name)),
  is_main boolean not null default false,
  status text not null default 'setting_up' check (status in ('setting_up', 'active', 'paused', 'closed')),
  paused_at timestamptz,
  paused_until timestamptz,
  pause_reason text check (pause_reason is null or length(pause_reason) between 3 and 300),
  closed_at timestamptz,
  close_reason text check (close_reason is null or length(close_reason) between 3 and 300),
  created_by uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  seed_name text,
  constraint locations_business_id_id_key unique (business_id, id),
  constraint locations_main_open check (not (is_main and status = 'closed')),
  constraint locations_paused_state check ((status = 'paused') = (paused_at is not null)),
  constraint locations_closed_state check ((status = 'closed') = (closed_at is not null and close_reason is not null))
);
comment on table public.locations is 'Zella Voice locations of a business (sql/zella_locations.sql): one main per business, history kept';
create unique index if not exists locations_one_main on public.locations (business_id) where is_main;
create unique index if not exists locations_open_name on public.locations (business_id, lower(name)) where status <> 'closed';
create index if not exists locations_business_status_idx on public.locations (business_id, status);
alter table public.locations enable row level security;
revoke all on table public.locations from public, anon, authenticated;

-- 2. overrides only
create table if not exists public.location_settings (
  business_id uuid not null,
  location_id uuid not null,
  setting_key text not null check (setting_key in ('time_zone', 'address', 'hours', 'closures', 'greeting', 'transfers', 'services', 'knowledge')),
  value jsonb not null,
  updated_by uuid,
  updated_at timestamptz not null default now(),
  primary key (location_id, setting_key),
  constraint location_settings_location_fkey foreign key (business_id, location_id) references public.locations (business_id, id) on delete cascade
);
comment on table public.location_settings is 'Zella Voice settings changed for one location; everything else is the business''s (sql/zella_locations.sql)';
create index if not exists location_settings_business_idx on public.location_settings (business_id, location_id);
alter table public.location_settings enable row level security;
revoke all on table public.location_settings from public, anon, authenticated;

-- 3. member limits (composite keys need business_members (business_id, id))
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'business_members_business_id_id_key' and conrelid = 'public.business_members'::regclass) then
    alter table public.business_members add constraint business_members_business_id_id_key unique (business_id, id);
    -- marked, so the rollback removes the key only when this file added it (DB-4: a key that was there before stays)
    comment on constraint business_members_business_id_id_key on public.business_members is 'Zella Voice: added by sql/zella_locations.sql';
  end if;
end $$;
create table if not exists public.member_locations (
  business_id uuid not null,
  member_id uuid not null,
  location_id uuid not null,
  created_by uuid,
  created_at timestamptz not null default now(),
  primary key (member_id, location_id),
  constraint member_locations_business_member_location_key unique (business_id, member_id, location_id),
  constraint member_locations_member_fkey foreign key (business_id, member_id) references public.business_members (business_id, id) on delete cascade,
  constraint member_locations_location_fkey foreign key (business_id, location_id) references public.locations (business_id, id) on delete cascade
);
comment on table public.member_locations is 'Zella Voice members limited to chosen locations; no rows means every location (sql/zella_locations.sql)';
create index if not exists member_locations_location_idx on public.member_locations (business_id, location_id);
alter table public.member_locations enable row level security;
revoke all on table public.member_locations from public, anon, authenticated;

create or replace function public.zella_location_main(p_business uuid)
returns uuid language sql stable security definer set search_path = public as $$
  select l.id from public.locations l where l.business_id = p_business and l.is_main;
$$;
revoke all on function public.zella_location_main(uuid) from public, anon, authenticated;

-- a new business gets its main location at once. Installed before the seed below, in the same transaction: a business
-- committed while the seed runs is covered by the trigger or by the seed (the seed skips one that already has its main)
create or replace function public.zella_location_new_business_trg()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_name text := coalesce(nullif(btrim(left(btrim(new.name), 80)), ''), 'Main');
begin
  insert into public.locations (business_id, name, is_main, status, seed_name)
  values (new.id, v_name, true, 'active', v_name)
  on conflict do nothing;
  return null;
end $$;
revoke all on function public.zella_location_new_business_trg() from public, anon, authenticated;
drop trigger if exists zella_location_new_business on public.businesses;
create trigger zella_location_new_business after insert on public.businesses for each row execute function public.zella_location_new_business_trg();

-- every business has its main location (REQ-LOC-01), named after the business (LO10); seed_name keeps the name it was
-- given, so the rollback can tell an untouched main from one renamed since, whatever happens to the business's name
insert into public.locations (business_id, name, is_main, status, seed_name)
select b.id, btrim(left(btrim(b.name), 80)), true, 'active', btrim(left(btrim(b.name), 80)) from public.businesses b
 where not exists (select 1 from public.locations l where l.business_id = b.id and l.is_main) and length(btrim(b.name)) > 0;
insert into public.locations (business_id, name, is_main, status, seed_name)
select b.id, 'Main', true, 'active', 'Main' from public.businesses b
 where not exists (select 1 from public.locations l where l.business_id = b.id and l.is_main);

-- ---------------------------------------------------------------------------------------------------------------
-- 4. location_id on the five tables (nullable during expand), composite foreign keys, indexes, fill trigger
-- ---------------------------------------------------------------------------------------------------------------
alter table public.appointments add column if not exists location_id uuid;
alter table public.calls add column if not exists location_id uuid;
alter table public.callbacks add column if not exists location_id uuid;
alter table public.resources add column if not exists location_id uuid;
alter table public.business_phone_numbers add column if not exists location_id uuid;
do $$
declare t text;
begin
  foreach t in array array['appointments', 'calls', 'callbacks', 'resources', 'business_phone_numbers'] loop
    if not exists (select 1 from pg_constraint where conname = t || '_location_fkey' and conrelid = ('public.' || t)::regclass) then
      execute format('alter table public.%I add constraint %I foreign key (business_id, location_id) references public.locations (business_id, id)', t, t || '_location_fkey');
    end if;
    if exists (select 1 from pg_index i where i.indexrelid = to_regclass('public.' || t || '_location_idx') and not i.indisvalid) then
      raise exception 'INDEX_INVALID: public.%_location_idx is invalid (a failed concurrent build): drop it and build it again concurrently first', t;
    end if;
    execute format('create index if not exists %I on public.%I (business_id, location_id)', t || '_location_idx', t);
  end loop;
end $$;

create or replace function public.zella_location_fill_trg()
returns trigger language plpgsql security definer set search_path = public as $$
declare v uuid; v_status text;
begin
  if tg_op = 'UPDATE' then
    if new.business_id is not distinct from old.business_id then return new; end if;
    if new.location_id is not distinct from old.location_id then new.location_id := null; end if;   -- moved to another business
  end if;
  if new.location_id is not null and tg_table_name <> 'callbacks' then return new; end if;
  if new.location_id is not null then v := new.location_id;
  elsif tg_table_name = 'calls' then
    select p.location_id into v from public.business_phone_numbers p
     where p.business_id = new.business_id and p.e164 = (to_jsonb(new) ->> 'to_number') and p.location_id is not null limit 1;
  elsif tg_table_name = 'callbacks' and (to_jsonb(new) ->> 'call_id') is not null then
    select c.location_id into v from public.calls c where c.id = (to_jsonb(new) ->> 'call_id')::uuid and c.business_id = new.business_id;
  end if;
  -- a new callback never lands at a closed location. It takes the business row in share mode, the row a close and a main
  -- change hold for update: one in flight finishes first, and the location and the main are then read as committed (a
  -- main change and a close of the old main in one transaction included). A close that comes after waits for this
  -- insert and counts it (OPEN_CALLBACKS). A closed location gives way to the main location.
  if tg_table_name = 'callbacks' then
    perform 1 from public.businesses b where b.id = new.business_id for share;
    if v is not null then
      select l.status into v_status from public.locations l where l.id = v;
      if v_status = 'closed' then v := null; end if;
    end if;
  end if;
  new.location_id := coalesce(v, (select l.id from public.locations l where l.business_id = new.business_id and l.is_main));
  return new;
end $$;
revoke all on function public.zella_location_fill_trg() from public, anon, authenticated;
do $$
declare t text;
begin
  foreach t in array array['appointments', 'calls', 'callbacks', 'resources', 'business_phone_numbers'] loop
    execute format('drop trigger if exists zella_location_fill on public.%I', t);
    execute format('create trigger zella_location_fill before insert or update of business_id on public.%I for each row execute function public.zella_location_fill_trg()', t);
  end loop;
end $$;

-- the owner-approved batch fill of existing rows (DB-5: not run by this file). Server only.
create or replace function public.zella_location_backfill(p_table text, p_batch integer)
returns integer language plpgsql security definer set search_path = public as $$
declare n integer;
begin
  if p_table not in ('appointments', 'calls', 'callbacks', 'resources', 'business_phone_numbers') then raise exception 'BAD_INPUT'; end if;
  if p_batch is null or p_batch < 1 or p_batch > 10000 then raise exception 'BAD_INPUT'; end if;
  execute format('with x as (select t.ctid from public.%I t where t.location_id is null limit %s for update skip locked)
                  update public.%I t set location_id = l.id from x, public.locations l
                   where t.ctid = x.ctid and l.business_id = t.business_id and l.is_main', p_table, p_batch, p_table);
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function public.zella_location_backfill(text, integer) from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------------------------
-- 5. authorization (one place), visibility, settings, member limits
-- ---------------------------------------------------------------------------------------------------------------
-- p_roles: the business roles allowed; p_permission: the platform permission allowed (null: none). Returns
-- {actor, kind: member|platform, role, reason}. A platform admin needs a two step sign in and, for a write
-- (p_reason not null or the permission ends in .manage), a reason. Fails closed (SEC-9).
create or replace function public.zella_location_actor(p_business uuid, p_roles text[], p_permission text, p_reason text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_role text;
begin
  if auth.uid() is null or p_business is null then raise exception 'NOT_ALLOWED'; end if;
  select m.role into v_role from public.business_members m
   where m.business_id = p_business and m.user_id = auth.uid() and m.status = 'active';
  if v_role is not null and v_role = any (p_roles) then
    return jsonb_build_object('actor', auth.uid(), 'kind', 'member', 'role', v_role,
                              'reason', nullif(left(btrim(coalesce(p_reason, '')), 300), ''));
  end if;
  if p_permission is not null and public.zella_admin_can(p_permission) and public.zella_mfa_satisfied()
     and exists (select 1 from public.businesses b where b.id = p_business) then
    return jsonb_build_object('actor', auth.uid(), 'kind', 'platform', 'role', null,
                              'reason', case when p_permission like '%.manage' or p_reason is not null then public.zella_admin_reason(p_reason) end);
  end if;
  raise exception 'NOT_ALLOWED';
end $$;
revoke all on function public.zella_location_actor(uuid, text[], text, text) from public, anon, authenticated;

-- can the signed in member see this location? owners and admins: every location; others: unless limited elsewhere
create or replace function public.zella_location_visible(p_location uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.locations l join public.business_members m on m.business_id = l.business_id
     where l.id = p_location and m.user_id = auth.uid() and m.status = 'active'
       and (m.role in ('owner', 'admin')
            or not exists (select 1 from public.member_locations x where x.member_id = m.id)
            or exists (select 1 from public.member_locations x where x.member_id = m.id and x.location_id = l.id)));
$$;
revoke all on function public.zella_location_visible(uuid) from public, anon;
grant execute on function public.zella_location_visible(uuid) to authenticated;

drop policy if exists locations_member_read on public.locations;
create policy locations_member_read on public.locations for select to authenticated using (public.zella_location_visible(id));
-- transfer numbers: owners and admins only, as zella_location_settings masks them for managers (section 27)
drop policy if exists location_settings_manager_read on public.location_settings;
create policy location_settings_manager_read on public.location_settings for select to authenticated
  using (public.zella_location_visible(location_id) and exists (select 1 from public.business_members m where m.business_id = location_settings.business_id
         and m.user_id = auth.uid() and m.status = 'active'
         and (m.role in ('owner', 'admin') or (m.role = 'manager' and location_settings.setting_key <> 'transfers'))));
drop policy if exists member_locations_read on public.member_locations;
create policy member_locations_read on public.member_locations for select to authenticated
  using (exists (select 1 from public.business_members m where m.business_id = member_locations.business_id and m.user_id = auth.uid() and m.status = 'active'
                  and (m.role in ('owner', 'admin') or m.id = member_locations.member_id)));
grant select on table public.locations, public.location_settings, public.member_locations to authenticated;

-- the business's own value of a setting (what "same as the business" means); one reader per setting (ARC-7)
create or replace function public.zella_location_business_value(p_business uuid, p_key text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v jsonb;
begin
  case p_key
    when 'time_zone' then select to_jsonb(b.timezone) into v from public.businesses b where b.id = p_business;
    when 'address' then
      select jsonb_build_object('line1', b.address_line_1, 'line2', b.address_line_2, 'city', b.city, 'state', b.state,
                                'postal_code', b.postal_code, 'country', b.country) into v from public.businesses b where b.id = p_business;
    when 'hours' then
      select coalesce(jsonb_agg(jsonb_build_object('weekday', h.weekday, 'opens', to_char(h.opens, 'HH24:MI'), 'closes', to_char(h.closes, 'HH24:MI'))
                                order by h.weekday, h.opens), '[]'::jsonb) into v from public.business_hours h where h.business_id = p_business;
    when 'closures' then
      select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('starts_on', c.starts_on, 'ends_on', c.ends_on, 'label', c.label,
                                                     'opens', to_char(c.opens, 'HH24:MI'), 'closes', to_char(c.closes, 'HH24:MI'))) order by c.starts_on), '[]'::jsonb)
        into v from public.business_closures c where c.business_id = p_business;
    when 'greeting' then select to_jsonb(g.greeting) into v from public.business_languages g where g.business_id = p_business;
    when 'transfers' then
      select jsonb_build_object('transfer_number', coalesce(nullif(cfg.escalation_rules ->> 'transfer_number', ''), nullif(cfg.escalation_rules #>> '{transfer_to,phone}', '')),
                                'fallback_number', nullif(cfg.escalation_rules ->> 'fallback_number', ''))
        into v from public.ai_agents ag join public.ai_agent_configs cfg on cfg.agent_id = ag.id
       where ag.business_id = p_business and ag.is_default order by cfg.updated_at desc nulls last limit 1;
    when 'services' then
      select coalesce(jsonb_agg(s ->> 'name' order by s ->> 'name'), '[]'::jsonb) into v
        from (select cfg.knowledge_base -> 'services' as svc from public.ai_agents ag join public.ai_agent_configs cfg on cfg.agent_id = ag.id
               where ag.business_id = p_business and ag.is_default order by cfg.updated_at desc nulls last limit 1) x,
             jsonb_array_elements(case when jsonb_typeof(x.svc) = 'array' then x.svc else '[]' end) s
       where coalesce(s ->> 'name', '') <> '';
    when 'knowledge' then v := null;   -- location knowledge exists only per location (REQ-LOC-03)
    else raise exception 'BAD_SETTING';
  end case;
  return case when v = 'null'::jsonb then null else v end;
end $$;
revoke all on function public.zella_location_business_value(uuid, text) from public, anon, authenticated;

-- validates a value for a setting; returns it cleaned. INVALID_SETTING otherwise (SEC-13 allow list)
create or replace function public.zella_location_setting_check(p_business uuid, p_key text, p_value jsonb)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare e jsonb; v_names text[]; v_out jsonb := '[]'; t text;
begin
  case p_key
    when 'time_zone' then
      if jsonb_typeof(p_value) <> 'string' or not exists (select 1 from pg_timezone_names z where z.name = p_value #>> '{}' and z.name like '%/%') then
        raise exception 'INVALID_SETTING' using detail = 'time_zone';
      end if;
      return p_value;
    when 'address' then
      if jsonb_typeof(p_value) <> 'object' or exists (select 1 from jsonb_object_keys(p_value) k where k not in ('line1', 'line2', 'city', 'state', 'postal_code', 'country'))
         or exists (select 1 from jsonb_each(p_value) x where jsonb_typeof(x.value) not in ('string', 'null') or length(x.value #>> '{}') > 200)
         or length(btrim(coalesce(p_value ->> 'line1', ''))) = 0 then
        raise exception 'INVALID_SETTING' using detail = 'address';
      end if;
      return jsonb_strip_nulls(p_value);
    when 'hours' then
      if jsonb_typeof(p_value) <> 'array' or jsonb_array_length(p_value) > 21 then raise exception 'INVALID_SETTING' using detail = 'hours'; end if;
      for e in select * from jsonb_array_elements(p_value) loop
        if jsonb_typeof(e) <> 'object' or coalesce(e ->> 'weekday', '') !~ '^[0-6]$'
           or coalesce(e ->> 'opens', '') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or coalesce(e ->> 'closes', '') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
           or (e ->> 'closes')::time <= (e ->> 'opens')::time then
          raise exception 'INVALID_SETTING' using detail = 'hours';
        end if;
        v_out := v_out || jsonb_build_array(jsonb_build_object('weekday', (e ->> 'weekday')::int, 'opens', e ->> 'opens', 'closes', e ->> 'closes'));
      end loop;
      if exists (select 1 from jsonb_array_elements(v_out) with ordinality a(a, i), jsonb_array_elements(v_out) with ordinality b(b, j)
                  where i <> j and a ->> 'weekday' = b ->> 'weekday' and (a ->> 'opens')::time < (b ->> 'closes')::time and (b ->> 'opens')::time < (a ->> 'closes')::time) then
        raise exception 'INVALID_SETTING' using detail = 'hours overlap';
      end if;
      return v_out;
    when 'closures' then
      if jsonb_typeof(p_value) <> 'array' or jsonb_array_length(p_value) > 60 then raise exception 'INVALID_SETTING' using detail = 'closures'; end if;
      for e in select * from jsonb_array_elements(p_value) loop
        if jsonb_typeof(e) <> 'object' or coalesce(e ->> 'starts_on', '') !~ '^\d{4}-\d{2}-\d{2}$' or coalesce(e ->> 'ends_on', '') !~ '^\d{4}-\d{2}-\d{2}$'
           or length(coalesce(e ->> 'label', '')) > 80 then
          raise exception 'INVALID_SETTING' using detail = 'closures';
        end if;
        begin
          if (e ->> 'ends_on')::date < (e ->> 'starts_on')::date then raise exception 'INVALID_SETTING' using detail = 'closures'; end if;
        exception when datetime_field_overflow or invalid_datetime_format then raise exception 'INVALID_SETTING' using detail = 'closures';
        end;
        v_out := v_out || jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('starts_on', e ->> 'starts_on', 'ends_on', e ->> 'ends_on', 'label', nullif(btrim(e ->> 'label'), ''))));
      end loop;
      return v_out;
    when 'greeting' then
      if jsonb_typeof(p_value) <> 'string' or length(btrim(p_value #>> '{}')) not between 1 and 300 then raise exception 'INVALID_SETTING' using detail = 'greeting'; end if;
      return to_jsonb(btrim(p_value #>> '{}'));
    when 'transfers' then
      -- the business's shape (zella_transfer_destination reads transfer_number and fallback_number); US numbers only
      if jsonb_typeof(p_value) <> 'object' or exists (select 1 from jsonb_object_keys(p_value) k where k not in ('transfer_number', 'fallback_number'))
         or coalesce(p_value ->> 'transfer_number', '') !~ '^\+1[2-9][0-9]{9}$'
         or (p_value ? 'fallback_number' and jsonb_typeof(p_value -> 'fallback_number') <> 'null' and coalesce(p_value ->> 'fallback_number', '') !~ '^\+1[2-9][0-9]{9}$') then
        raise exception 'INVALID_SETTING' using detail = 'transfers';
      end if;
      return jsonb_strip_nulls(p_value);
    when 'services' then
      -- the names of the business's services offered here (a subset)
      select array_agg(lower(x)) into v_names from jsonb_array_elements_text(coalesce(public.zella_location_business_value(p_business, 'services'), '[]')) x;
      if jsonb_typeof(p_value) <> 'array' or jsonb_array_length(p_value) > 100 then raise exception 'INVALID_SETTING' using detail = 'services'; end if;
      for e in select * from jsonb_array_elements(p_value) loop
        if jsonb_typeof(e) <> 'string' or not (lower(e #>> '{}') = any (coalesce(v_names, '{}'))) then raise exception 'INVALID_SETTING' using detail = 'services'; end if;
        t := e #>> '{}';
        if not v_out @> jsonb_build_array(t) then v_out := v_out || jsonb_build_array(t); end if;
      end loop;
      return v_out;
    when 'knowledge' then
      if jsonb_typeof(p_value) <> 'array' or jsonb_array_length(p_value) > 20 then raise exception 'INVALID_SETTING' using detail = 'knowledge'; end if;
      for e in select * from jsonb_array_elements(p_value) loop
        if jsonb_typeof(e) <> 'object' or exists (select 1 from jsonb_object_keys(e) k where k not in ('question', 'answer'))
           or length(btrim(coalesce(e ->> 'question', ''))) not between 3 and 200 or length(btrim(coalesce(e ->> 'answer', ''))) not between 1 and 1000 then
          raise exception 'INVALID_SETTING' using detail = 'knowledge';
        end if;
        v_out := v_out || jsonb_build_array(jsonb_build_object('question', btrim(e ->> 'question'), 'answer', btrim(e ->> 'answer')));
      end loop;
      return v_out;
    else raise exception 'BAD_SETTING';
  end case;
end $$;
revoke all on function public.zella_location_setting_check(uuid, text, jsonb) from public, anon, authenticated;

-- the effective value at a location: the override, else the business's; closed days add to the business's
create or replace function public.zella_location_effective(p_location uuid, p_key text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_biz uuid; v_over jsonb; v_base jsonb;
begin
  select l.business_id into v_biz from public.locations l where l.id = p_location;
  if v_biz is null then return null; end if;
  select s.value into v_over from public.location_settings s where s.location_id = p_location and s.setting_key = p_key;
  if p_key = 'knowledge' then return v_over; end if;
  v_base := public.zella_location_business_value(v_biz, p_key);
  if p_key = 'closures' then return coalesce(v_base, '[]') || coalesce(v_over, '[]'); end if;
  return coalesce(v_over, v_base);
end $$;
revoke all on function public.zella_location_effective(uuid, text) from public, anon, authenticated;

create or replace function public.zella_locations_list(p_business uuid, p_limit integer default 50, p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a jsonb; v_items jsonb; v_total integer; v_all integer;
begin
  a := public.zella_location_actor(p_business, array['owner', 'admin', 'manager', 'staff', 'viewer'], 'businesses.view', null);
  if p_limit is null or p_limit < 1 or p_limit > 100 or p_offset is null or p_offset < 0 then raise exception 'BAD_INPUT'; end if;
  select count(*) into v_all from public.locations l where l.business_id = p_business;
  with vis as (
    select l.* from public.locations l
     where l.business_id = p_business and (a ->> 'kind' = 'platform' or public.zella_location_visible(l.id))
  )
  select (select count(*) from vis),
         coalesce((select jsonb_agg(x.j order by x.closed, x.main desc, x.name, x.id) from (
           select v.status = 'closed' as closed, v.is_main as main, lower(v.name) as name, v.id,
                  jsonb_build_object('id', v.id, 'name', v.name, 'is_main', v.is_main, 'status', v.status,
                    -- a paid extra (sql/zella_location_lifecycle.sql adds the column; false before it is applied)
                    'is_extra', coalesce((to_jsonb(v) ->> 'is_extra')::boolean, false),
                    'time_zone', public.zella_location_effective(v.id, 'time_zone') #>> '{}',
                    'paused_until', v.paused_until, 'closed_at', v.closed_at, 'created_at', v.created_at,
                    'changed_settings', (select coalesce(jsonb_agg(s.setting_key order by s.setting_key), '[]') from public.location_settings s where s.location_id = v.id),
                    'numbers', (select coalesce(jsonb_agg(jsonb_build_object('id', n.id, 'e164', n.e164, 'status', n.status) order by n.created_at), '[]')
                                  from public.business_phone_numbers n where n.business_id = p_business and n.location_id = v.id)) as j
             from vis v order by v.status = 'closed', v.is_main desc, lower(v.name), v.id limit p_limit offset p_offset) x), '[]')
    into v_total, v_items;
  return jsonb_build_object('business_id', p_business, 'total', v_total, 'all_locations', v_all, 'items', v_items,
                            'limit', p_limit, 'offset', p_offset);
end $$;
revoke all on function public.zella_locations_list(uuid, integer, integer) from public, anon;
grant execute on function public.zella_locations_list(uuid, integer, integer) to authenticated;

create or replace function public.zella_location_settings(p_location uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare l public.locations; a jsonb; k text; v_over jsonb; v_eff jsonb; v_items jsonb := '[]'; v_mask boolean;
begin
  select * into l from public.locations where id = p_location;
  if l.id is null then raise exception 'NOT_ALLOWED'; end if;
  a := public.zella_location_actor(l.business_id, array['owner', 'admin', 'manager'], 'businesses.view', null);
  if a ->> 'kind' = 'member' and not public.zella_location_visible(l.id) then
    -- a member limited to other locations reads this one only as a platform admin (NOT_ALLOWED otherwise)
    a := public.zella_location_actor(l.business_id, array[]::text[], 'businesses.view', null);
  end if;
  v_mask := a ->> 'role' = 'manager';   -- transfer numbers: owners and admins only (section 27)
  foreach k in array array['time_zone', 'address', 'hours', 'closures', 'greeting', 'transfers', 'services', 'knowledge'] loop
    select s.value into v_over from public.location_settings s where s.location_id = l.id and s.setting_key = k;
    v_eff := public.zella_location_effective(l.id, k);
    if k = 'transfers' and v_mask and v_eff is not null then
      v_eff := jsonb_strip_nulls(jsonb_build_object('transfer_number', case when v_eff ? 'transfer_number' then '•••' || right(v_eff ->> 'transfer_number', 4) end,
                                                    'fallback_number', case when v_eff ? 'fallback_number' then '•••' || right(v_eff ->> 'fallback_number', 4) end));
    end if;
    v_items := v_items || jsonb_build_array(jsonb_build_object('key', k, 'value', v_eff,
      'state', case when v_over is not null then 'changed_here' else 'same_as_business' end));
    v_over := null;
  end loop;
  return jsonb_build_object('location_id', l.id, 'business_id', l.business_id, 'name', l.name, 'status', l.status,
                            'can_edit', a ->> 'kind' = 'platform' and public.zella_admin_can('businesses.manage') or a ->> 'role' in ('owner', 'admin'),
                            'settings', v_items);
end $$;
revoke all on function public.zella_location_settings(uuid) from public, anon;
grant execute on function public.zella_location_settings(uuid) to authenticated;

create or replace function public.zella_location_setting_set(p_location uuid, p_key text, p_value jsonb, p_reason text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare l public.locations; a jsonb; v_clean jsonb; v_old jsonb;
begin
  select * into l from public.locations where id = p_location;
  if l.id is null then raise exception 'NOT_ALLOWED'; end if;
  a := public.zella_location_actor(l.business_id, array['owner', 'admin'], 'businesses.manage', p_reason);
  select * into l from public.locations where id = p_location for update;   -- one writer per location; a close waits or wins
  if l.status = 'closed' then raise exception 'LOCATION_CLOSED'; end if;
  if p_key is null or p_key not in ('time_zone', 'address', 'hours', 'closures', 'greeting', 'transfers', 'services', 'knowledge') then raise exception 'BAD_SETTING'; end if;
  if p_value is null or jsonb_typeof(p_value) = 'null' then raise exception 'INVALID_SETTING'; end if;
  v_clean := public.zella_location_setting_check(l.business_id, p_key, p_value);
  select s.value into v_old from public.location_settings s where s.location_id = l.id and s.setting_key = p_key for update;
  insert into public.location_settings (business_id, location_id, setting_key, value, updated_by, updated_at)
  values (l.business_id, l.id, p_key, v_clean, auth.uid(), now())
  on conflict (location_id, setting_key) do update set value = excluded.value, updated_by = excluded.updated_by, updated_at = now();
  perform public.zella_actor_audit(auth.uid(), 'location.setting_changed', 'location', l.id, l.business_id,
    jsonb_build_object('key', p_key, 'state', case when v_old is null then 'same_as_business' else 'changed_here' end,
                       'value', case when p_key = 'transfers' then null else v_old end),
    jsonb_build_object('key', p_key, 'state', 'changed_here', 'value', case when p_key = 'transfers' then '"changed"'::jsonb else v_clean end,
                       'by', a ->> 'kind', 'reason', a ->> 'reason'));
  return public.zella_location_settings(l.id);
end $$;
revoke all on function public.zella_location_setting_set(uuid, text, jsonb, text) from public, anon;
grant execute on function public.zella_location_setting_set(uuid, text, jsonb, text) to authenticated;

create or replace function public.zella_location_setting_reset(p_location uuid, p_key text, p_reason text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare l public.locations; a jsonb; v_old jsonb;
begin
  select * into l from public.locations where id = p_location;
  if l.id is null then raise exception 'NOT_ALLOWED'; end if;
  a := public.zella_location_actor(l.business_id, array['owner', 'admin'], 'businesses.manage', p_reason);
  select * into l from public.locations where id = p_location for update;   -- one writer per location; a close waits or wins
  if l.status = 'closed' then raise exception 'LOCATION_CLOSED'; end if;
  if p_key is null or p_key not in ('time_zone', 'address', 'hours', 'closures', 'greeting', 'transfers', 'services', 'knowledge') then raise exception 'BAD_SETTING'; end if;
  delete from public.location_settings s where s.location_id = l.id and s.setting_key = p_key returning s.value into v_old;
  if v_old is not null then
    perform public.zella_actor_audit(auth.uid(), 'location.setting_reset', 'location', l.id, l.business_id,
      jsonb_build_object('key', p_key, 'state', 'changed_here', 'value', case when p_key = 'transfers' then null else v_old end),
      jsonb_build_object('key', p_key, 'state', 'same_as_business', 'by', a ->> 'kind', 'reason', a ->> 'reason'));
  end if;
  return public.zella_location_settings(l.id);
end $$;
revoke all on function public.zella_location_setting_reset(uuid, text, text) from public, anon;
grant execute on function public.zella_location_setting_reset(uuid, text, text) to authenticated;

-- limit a manager, staff member or viewer to chosen locations; an empty list (or null) means every location again
-- p_expected: the locations the person saw (empty: all); if the saved ones differ now, STALE and nothing changes (owner
-- decision, 4 Dec 2026). Null: not checked (older callers)
create or replace function public.zella_member_locations_set(p_member uuid, p_locations uuid[], p_reason text default null, p_expected uuid[] default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare m public.business_members; a jsonb; v_old uuid[]; v_new uuid[];
begin
  select * into m from public.business_members where id = p_member;
  if m.id is null then raise exception 'NOT_ALLOWED'; end if;
  a := public.zella_location_actor(m.business_id, array['owner', 'admin'], 'businesses.manage', p_reason);
  if m.role in ('owner', 'admin') then raise exception 'ROLE_SEES_ALL_LOCATIONS'; end if;
  -- a missing location is refused, never read as "every location" (SEC-9); an empty list (or null) still means all
  if exists (select 1 from unnest(coalesce(p_locations, '{}')) x where x is null) then raise exception 'BAD_INPUT'; end if;
  v_new := (select array_agg(distinct x order by x) from unnest(coalesce(p_locations, '{}')) x where x is not null);
  if cardinality(coalesce(v_new, '{}')) > 0 then
    -- lock the chosen locations first (a close locks the row too): the status check then runs after a close commits,
    -- or the close waits for this save and sees the limit; a limit never points at a closed location
    perform 1 from public.locations l where l.id = any (v_new) and l.business_id = m.business_id order by l.id for share;
    if exists (select 1 from unnest(v_new) x where not exists (select 1 from public.locations l where l.id = x and l.business_id = m.business_id and l.status <> 'closed')) then
      raise exception 'LOCATION_NOT_IN_BUSINESS';
    end if;
  end if;
  perform 1 from public.business_members where id = m.id for update;
  v_old := (select array_agg(x.location_id order by x.location_id) from public.member_locations x where x.member_id = m.id);
  -- answered with the body, not the view-gated read: an operator with businesses.manage alone gets the answer too
  if v_old is not distinct from v_new then return public.zella_member_locations_body(m.business_id); end if;
  if p_expected is not null and v_old is distinct from (select array_agg(distinct x order by x) from unnest(p_expected) x where x is not null) then
    raise exception 'STALE' using hint = 'Where this person works changed since you opened it. Reload and try again.';
  end if;
  delete from public.member_locations x where x.member_id = m.id;
  insert into public.member_locations (business_id, member_id, location_id, created_by)
  select m.business_id, m.id, x, auth.uid() from unnest(coalesce(v_new, '{}')) x;
  perform public.zella_actor_audit(auth.uid(), 'location.member_limits_changed', 'business_member', m.id, m.business_id,
    jsonb_build_object('locations', coalesce(to_jsonb(v_old), '"all"')), jsonb_build_object('locations', coalesce(to_jsonb(v_new), '"all"'),
    'by', a ->> 'kind', 'reason', a ->> 'reason'));
  return public.zella_member_locations_body(m.business_id);
end $$;
revoke all on function public.zella_member_locations_set(uuid, uuid[], text, uuid[]) from public, anon;
grant execute on function public.zella_member_locations_set(uuid, uuid[], text, uuid[]) to authenticated;

-- who is limited where (server helper; callers authorize first)
create or replace function public.zella_member_locations_body(p_business uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  return jsonb_build_object('business_id', p_business, 'members', coalesce((
    select jsonb_agg(jsonb_build_object('member_id', m.id, 'role', m.role,
             'locations', case when m.role in ('owner', 'admin') or not exists (select 1 from public.member_locations x where x.member_id = m.id) then '"all"'::jsonb
                               else (select jsonb_agg(x.location_id order by x.location_id) from public.member_locations x where x.member_id = m.id) end)
             order by m.created_at)
      from public.business_members m where m.business_id = p_business and m.status = 'active'), '[]'));
end $$;
revoke all on function public.zella_member_locations_body(uuid) from public, anon, authenticated;

create or replace function public.zella_member_locations(p_business uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a jsonb;
begin
  a := public.zella_location_actor(p_business, array['owner', 'admin'], 'businesses.view', null);
  return public.zella_member_locations_body(p_business);
end $$;
revoke all on function public.zella_member_locations(uuid) from public, anon;
grant execute on function public.zella_member_locations(uuid) to authenticated;

commit;
