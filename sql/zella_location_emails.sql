-- Zella Voice: a confirmation email for every location and number change, through the existing path only (ARC-7):
-- the catalogue (web/supabase/functions/_shared/businessEmails.js, codes P1 to P15 and the existing S7, strict: a
-- missing fact stops the email) and the platform outbox (zella_queue_platform_email), which holds everything while
-- email_live is off (NN-3, ARC-8). The wording is a draft the owner approves (COM-9): docs/admin/EMAIL_DRAFTS_LOCATIONS.md.
-- Purpose:
--   1. location_email_intents: one row per event, written by a trigger in the same transaction as the change, keyed
--      email:<code>:<event> per business, so a retried action never queues twice. It holds the facts (dates and times
--      already written in the location's or the business's own time zone, AA21, never UTC) and the people it is for.
--   2. To whom: the business's active owners; also the admin who made the change, when an admin did; a staff location
--      change goes only to the person affected (P15). Never anyone of another business (TEN-7).
--   3. platform-emails (web/supabase/functions/platform-emails/logic.ts) claims the intents
--      (zella_location_email_claim, service role), renders each person's copy from the catalogue and queues it in the
--      outbox with the key email:<code>:<event>:<person>; zella_location_email_done records the result (a missing fact:
--      held, never sent with a gap).
--   4. Events: P1 location added and setting up; P2 paid location asked for; P3 declined; P4 live (its number, hours and
--      first call it can take); P5 paused (with the resume date when set); P6 resumed; P7 closed (bookings moved and
--      canceled, number held 30 days and the date to choose); P8 the reminder 7 days before the hold ends (scheduled
--      job zella_location_email_sweep); P9 the outcome (kept, moved, released); P10 main location changed; P11 new
--      number ordered; S7 number connected (the existing email, reused); P12 forwarding verified by the test call;
--      P13 a number moved to or from the business (AA14); P14 a number released; P15 where a person works changed.
--      The "please confirm a charge" email is the billing work's (claude/location-number-billing), not here.
-- Note (ARC-7): billing_email_intents (sql/zella_stripe_emails.sql) is the same kind of queue for billing codes A to I
-- with owners only; the two can be joined into one platform intent queue when the billing work lands.
-- Dependencies: sql/zella_platform_emails.sql (live), every earlier locations file (this is the last).
-- Version guard (DB-3): every function here must be absent or exactly this file's. Safe to run twice.
-- Verify: tests/location_emails/run.sh and the platform-emails Deno tests. Rollback: sql/rollback/zella_location_emails_rollback.sql.
-- Needs the owner's approval before production (NN-4), and the owner's approval of the wording before email_live.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- businesses and business_phone_numbers carry the voice and call path: wait at most 2 seconds for a lock on them, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare f record;
  owned constant jsonb := '{
    "public.zella_location_when(timestamptz,text)": "989aa29e2ea0ef22a37c243d143f20f8",
    "public.zella_location_phone_text(text)": "11f559b73bea301b06671526107f802f",
    "public.zella_location_email(uuid,text,text,jsonb,jsonb)": "3f9527bf66e90683b6429e822d6a5cf7",
    "public.zella_location_email_people(uuid,uuid)": "091fbcb70f7ceaebd5cea4631e397bea",
    "public.zella_location_hours_text(uuid)": "8fc68d8793010d336ec46582c421efd3",
    "public.zella_location_email_locations_trg()": "7b3b5b3129aac89d68d52dbad811955b",
    "public.zella_location_email_requests_trg()": "55afda6e59c05182b774bcc1531fe537",
    "public.zella_location_email_holds_trg()": "dcdab5677a9dc1c16d45755ecda2a5e7",
    "public.zella_location_email_numbers_trg()": "7574191aa581d223a47dfae0401f69b5",
    "public.zella_location_email_phone_trg()": "d4ca352437607622903afc60e3677efd",
    "public.zella_location_email_orders_trg()": "6995734b234b6845afa2aa436928d1ef",
    "public.zella_location_email_people_trg()": "5dd0ce1c58bffb2a2fb6c6273271acea",
    "public.zella_location_email_sweep()": "d502649d18b94b4817b1c744ab6742ca",
    "public.zella_location_email_claim(integer)": "a3d1d13075f4a6c310db3db58a5d5435",
    "public.zella_location_email_done(uuid,text,text)": "2b8765868ee8e797e24aeb6de7f4ee36",
    "public.zella_location_email_requeue(uuid,uuid,text)": "f14fe066aeb62793d6a909999c5f9826"
  }';
begin
  if to_regprocedure('public.zella_queue_platform_email(uuid,text,text,text,text,text,text,boolean,uuid,text[])') is null
     or to_regclass('public.location_number_choices') is null or to_regclass('public.location_close_moves') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_platform_emails.sql and every earlier locations file first';
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(owned) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
end $$;

create table if not exists public.location_email_intents (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses (id) on delete cascade,
  code text not null check (code ~ '^(P[0-9]{1,2}|S7)$'),
  dedupe_key text not null check (dedupe_key ~ '^email:(P[0-9]{1,2}|S7):.+' and length(dedupe_key) <= 250),
  data jsonb not null default '{}'::jsonb,
  people jsonb not null check (jsonb_typeof(people) = 'array' and jsonb_array_length(people) between 1 and 50),
  status text not null default 'pending' check (status in ('pending', 'claimed', 'queued', 'held')),
  error text check (error is null or length(error) <= 300),
  claimed_at timestamptz,
  queued_at timestamptz,
  created_at timestamptz not null default now(),
  unique (business_id, dedupe_key)
);
comment on table public.location_email_intents is 'Zella Voice location and number emails waiting to be written into the platform outbox (sql/zella_location_emails.sql)';
create index if not exists location_email_intents_due_idx on public.location_email_intents (created_at) where status in ('pending', 'claimed');
alter table public.location_email_intents enable row level security;
revoke all on table public.location_email_intents from public, anon, authenticated;
-- one number per transition (a pause, a resume, a main change, a verification, a number move), taken when its trigger
-- fires: two transitions never share a key, even inside one transaction where now() is the same for both
create sequence if not exists public.location_email_event_seq;
revoke all on sequence public.location_email_event_seq from public, anon, authenticated;

-- a moment in words on that place's own clock: "4 Jan 2027 at 9:00 AM, Chicago time" (AA21; never UTC)
create or replace function public.zella_location_when(p_at timestamptz, p_tz text)
returns text language plpgsql stable set search_path = '' as $$
declare v_tz text := coalesce(nullif(p_tz, ''), 'America/New_York');
begin
  if p_at is null then return null; end if;
  begin perform p_at at time zone v_tz; exception when others then v_tz := 'America/New_York'; end;
  return to_char(p_at at time zone v_tz, 'FMDD Mon YYYY "at" FMHH12:MI AM') || ', ' || replace(split_part(v_tz, '/', 2), '_', ' ') || ' time';
end $$;
revoke all on function public.zella_location_when(timestamptz, text) from public, anon, authenticated;

-- a US number as the emails write it: (555) 555 0142 (no hyphens, the writing rules); anything else as it is
create or replace function public.zella_location_phone_text(p_e164 text)
returns text language sql immutable set search_path = '' as $$
  select case when p_e164 ~ '^\+1[0-9]{10}$' then '(' || substr(p_e164, 3, 3) || ') ' || substr(p_e164, 6, 3) || ' ' || substr(p_e164, 9, 4) else p_e164 end;
$$;
revoke all on function public.zella_location_phone_text(text) from public, anon, authenticated;

-- the owners, and the acting admin when an admin made the change
create or replace function public.zella_location_email_people(p_business uuid, p_actor uuid)
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('user_id', m.user_id, 'role', m.role) order by m.role desc, m.created_at), '[]'::jsonb)
    from public.business_members m
   where m.business_id = p_business and m.status = 'active' and (m.role = 'owner' or (m.role = 'admin' and m.user_id = p_actor));
$$;
revoke all on function public.zella_location_email_people(uuid, uuid) from public, anon, authenticated;

-- one intent per event; the same event again changes nothing. p_people null: owners (and the acting admin)
create or replace function public.zella_location_email(p_business uuid, p_code text, p_event text, p_data jsonb, p_people jsonb default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid; v_people jsonb := coalesce(p_people, public.zella_location_email_people(p_business, auth.uid()));
begin
  if jsonb_array_length(v_people) = 0 then return null; end if;
  insert into public.location_email_intents (business_id, code, dedupe_key, data, people)
  values (p_business, p_code, 'email:' || p_code || ':' || p_event,
          jsonb_strip_nulls(jsonb_build_object('business', (select b.name from public.businesses b where b.id = p_business))) || coalesce(p_data, '{}'::jsonb), v_people)
  on conflict (business_id, dedupe_key) do nothing returning id into v;
  return v;
end $$;
revoke all on function public.zella_location_email(uuid, text, text, jsonb, jsonb) from public, anon, authenticated;

create or replace function public.zella_location_hours_text(p_location uuid)
returns text language sql stable security definer set search_path = public as $$
  select coalesce(string_agg((array['Sun','Mon','Tue','Wed','Thu','Fri','Sat'])[(h ->> 'weekday')::int + 1] || ' '
           || to_char((h ->> 'opens')::time, 'FMHH12:MI AM') || ' to ' || to_char((h ->> 'closes')::time, 'FMHH12:MI AM'), ', '
           order by ((h ->> 'weekday')::int + 6) % 7, h ->> 'opens'), 'Not set yet')
    from jsonb_array_elements(coalesce(public.zella_location_effective(p_location, 'hours'), '[]')) h;
$$;
revoke all on function public.zella_location_hours_text(uuid) from public, anon, authenticated;

-- locations: added (P1), live (P4), paused (P5), resumed (P6), closed (P7), main changed (P10); runs at commit
create or replace function public.zella_location_email_locations_trg()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_tz text; v_addr jsonb; v_open jsonb; v_phone text; v_by text; m record; h record; v_old text;
begin
  v_tz := coalesce(public.zella_location_effective(new.id, 'time_zone') #>> '{}', 'America/New_York');
  v_by := coalesce((select nullif(btrim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')), '') from public.profiles p where p.id = auth.uid()),
                   case when auth.uid() is null then 'Zella Voice' else 'Your team' end);
  if tg_op = 'INSERT' then
    if new.status = 'setting_up' and not new.is_main then
      v_addr := public.zella_location_effective(new.id, 'address');
      perform public.zella_location_email(new.business_id, 'P1', new.id::text, jsonb_build_object('location', new.name,
        'locationAddress', coalesce(nullif(concat_ws(', ', nullif(v_addr ->> 'line1', ''), nullif(v_addr ->> 'city', ''), nullif(v_addr ->> 'state', '')), ''), 'Not set yet'),
        'nextStep', 'finish its go live checks, starting with its number'));
    end if;
    return null;
  end if;
  if new.status = 'active' and old.status = 'setting_up' then
    select n.e164 into v_phone from public.business_phone_numbers n where n.business_id = new.business_id and n.location_id = new.id and n.status = 'active' order by n.created_at limit 1;
    v_open := public.zella_location_open_at(new.id, now());
    perform public.zella_location_email(new.business_id, 'P4', new.id::text, jsonb_build_object('location', new.name, 'phone', public.zella_location_phone_text(v_phone),
      'hours', public.zella_location_hours_text(new.id),
      'firstCall', case when coalesce((v_open ->> 'open')::boolean, false) then 'Now' else public.zella_location_when((v_open ->> 'next_open')::timestamptz, v_tz) end));
  elsif new.status = 'paused' and old.status <> 'paused' then
    perform public.zella_location_email(new.business_id, 'P5', new.id::text || ':' || nextval('public.location_email_event_seq'),
      jsonb_strip_nulls(jsonb_build_object('location', new.name, 'changedBy', v_by,
        'resumeDate', case when new.paused_until is not null then public.zella_location_when(new.paused_until, v_tz) end)));
  elsif new.status = 'active' and old.status = 'paused' then
    perform public.zella_location_email(new.business_id, 'P6', new.id::text || ':' || nextval('public.location_email_event_seq'),
      jsonb_build_object('location', new.name, 'time', public.zella_location_when(now(), v_tz)));
  elsif new.status = 'closed' and old.status <> 'closed' then
    select coalesce(sum(x.moved), 0) as moved, coalesce(sum(x.cancelled), 0) as cancelled into m from public.location_close_moves x where x.location_id = new.id;
    select min(n.e164) as phone, min(k.held_until) as held_until into h from public.location_number_holds k join public.business_phone_numbers n on n.id = k.number_id
     where k.location_id = new.id and k.status = 'held';
    perform public.zella_location_email(new.business_id, 'P7', new.id::text, jsonb_strip_nulls(jsonb_build_object('location', new.name,
      'moved', m.moved, 'cancelled', m.cancelled, 'phone', public.zella_location_phone_text(h.phone), 'holdUntil', public.zella_location_when(h.held_until, v_tz))));
  end if;
  if old.is_main and not new.is_main then
    perform set_config('zella.loc_old_main', new.name, true);   -- make main clears the old one first
  end if;
  if new.is_main and not old.is_main then
    v_old := nullif(current_setting('zella.loc_old_main', true), '');
    perform public.zella_location_email(new.business_id, 'P10', new.id::text || ':' || nextval('public.location_email_event_seq'),
      jsonb_build_object('newMain', new.name, 'oldMain', coalesce(v_old, 'another location'), 'changedBy', v_by,
                         'time', public.zella_location_when(now(), v_tz)));
  end if;
  return null;
end $$;
revoke all on function public.zella_location_email_locations_trg() from public, anon, authenticated;
-- deferred to the end of the transaction, so the email sees everything the action wrote (the closed location's held
-- number, the new location's address)
drop trigger if exists zella_location_email on public.locations;
create constraint trigger zella_location_email after insert or update of status, is_main on public.locations
  deferrable initially deferred for each row execute function public.zella_location_email_locations_trg();

-- paid extra requests: asked for (P2), declined (P3)
create or replace function public.zella_location_email_requests_trg()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    perform public.zella_location_email(new.business_id, 'P2', new.id::text,
      jsonb_build_object('location', new.name, 'price', public.zella_usd_text(new.price_cents) || ' a month'),
      public.zella_location_email_people(new.business_id, new.requested_by));
  elsif new.status = 'rejected' and old.status <> 'rejected' then
    perform public.zella_location_email(new.business_id, 'P3', new.id::text, jsonb_build_object('location', new.name),
      public.zella_location_email_people(new.business_id, new.requested_by));
  end if;
  return null;
end $$;
revoke all on function public.zella_location_email_requests_trg() from public, anon, authenticated;
drop trigger if exists zella_location_email on public.location_requests;
create trigger zella_location_email after insert or update of status on public.location_requests for each row execute function public.zella_location_email_requests_trg();

-- held numbers: the owner's choice (P9)
create or replace function public.zella_location_email_holds_trg()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status <> 'held' and old.status = 'held' then
    perform public.zella_location_email(new.business_id, 'P9', new.id::text, jsonb_strip_nulls(jsonb_build_object(
      'phone', public.zella_location_phone_text((select n.e164 from public.business_phone_numbers n where n.id = new.number_id)),
      'outcome', case new.status when 'kept' then 'kept' when 'moved' then 'moved' else 'released' end,
      'target', (select l.name from public.locations l where l.id = new.target_location_id and l.business_id = new.business_id))));
  end if;
  return null;
end $$;
revoke all on function public.zella_location_email_holds_trg() from public, anon, authenticated;
drop trigger if exists zella_location_email on public.location_number_holds;
create trigger zella_location_email after update of status on public.location_number_holds for each row execute function public.zella_location_email_holds_trg();

-- number choices: ordered (P11), connected (S7, reused), forwarding verified (P12)
create or replace function public.zella_location_email_numbers_trg()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_name text := (select l.name from public.locations l where l.id = new.location_id and l.business_id = new.business_id);
        v_tz text := coalesce(public.zella_location_effective(new.location_id, 'time_zone') #>> '{}', 'America/New_York');
begin
  if new.status is not distinct from old.status then return null; end if;
  if new.status = 'ordered' then
    perform public.zella_location_email(new.business_id, 'P11', coalesce(new.number_order_id::text, new.location_id::text), jsonb_build_object('location', v_name, 'phone', public.zella_location_phone_text(new.e164)));
  elsif new.status = 'assigned' then
    perform public.zella_location_email(new.business_id, 'S7', new.location_id::text || ':' || new.e164, jsonb_build_object('phone', public.zella_location_phone_text(new.e164), 'location', v_name));
  elsif new.status = 'forward_verified' then
    perform public.zella_location_email(new.business_id, 'P12', new.location_id::text || ':' || nextval('public.location_email_event_seq'),
      jsonb_build_object('location', v_name, 'phone', public.zella_location_phone_text(new.e164), 'time', public.zella_location_when(new.verified_at, v_tz)));
  end if;
  return null;
end $$;
revoke all on function public.zella_location_email_numbers_trg() from public, anon, authenticated;
drop trigger if exists zella_location_email on public.location_number_choices;
create trigger zella_location_email after update of status on public.location_number_choices for each row execute function public.zella_location_email_numbers_trg();

-- a number moved between businesses (AA14): each side hears about its own side only (P13)
create or replace function public.zella_location_email_phone_trg()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_key text := new.id::text || ':' || nextval('public.location_email_event_seq');
begin
  if new.business_id is not distinct from old.business_id then return null; end if;
  perform public.zella_location_email(old.business_id, 'P13', v_key || ':out', jsonb_build_object('phone', public.zella_location_phone_text(new.e164), 'direction', 'out',
    'time', public.zella_location_when(now(), (select b.timezone from public.businesses b where b.id = old.business_id))), public.zella_location_email_people(old.business_id, null));
  perform public.zella_location_email(new.business_id, 'P13', v_key || ':in', jsonb_build_object('phone', public.zella_location_phone_text(new.e164), 'direction', 'in',
    -- only a location of the receiving business is ever named (a location_id left from the other business is not)
    'location', coalesce((select l.name from public.locations l where l.id = new.location_id and l.business_id = new.business_id),
                         (select l.name from public.locations l where l.business_id = new.business_id and l.is_main)),
    'time', public.zella_location_when(now(), (select b.timezone from public.businesses b where b.id = new.business_id))), public.zella_location_email_people(new.business_id, null));
  return null;
end $$;
revoke all on function public.zella_location_email_phone_trg() from public, anon, authenticated;
drop trigger if exists zella_location_email on public.business_phone_numbers;
create trigger zella_location_email after update of business_id on public.business_phone_numbers for each row execute function public.zella_location_email_phone_trg();

-- a release order completed (P14)
create or replace function public.zella_location_email_orders_trg()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.kind = 'release' and new.status = 'completed' and old.status <> 'completed' and new.business_id is not null then
    perform public.zella_location_email(new.business_id, 'P14', new.id::text, jsonb_build_object('phone', public.zella_location_phone_text(new.e164),
      'time', public.zella_location_when(now(), (select b.timezone from public.businesses b where b.id = new.business_id))), public.zella_location_email_people(new.business_id, null));
  end if;
  return null;
end $$;
revoke all on function public.zella_location_email_orders_trg() from public, anon, authenticated;
drop trigger if exists zella_location_email on public.number_orders;
create trigger zella_location_email after update of status on public.number_orders for each row execute function public.zella_location_email_orders_trg();

-- where a person works (P15): only to that person, once per change (statement level, keyed by the transaction)
create or replace function public.zella_location_email_people_trg()
returns trigger language plpgsql security definer set search_path = public as $$
declare r record; v_by text; v_list text;
begin
  v_by := coalesce((select nullif(btrim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')), '') from public.profiles p where p.id = auth.uid()), 'Your team');
  if tg_table_name = 'member_locations' then
    for r in select distinct m.id, m.business_id, m.user_id, m.role from changed c join public.business_members m on m.id = c.member_id where m.status = 'active' loop
      v_list := coalesce((select string_agg(l.name, ', ' order by l.name) from public.member_locations x join public.locations l on l.id = x.location_id and l.business_id = x.business_id
                           where x.member_id = r.id), 'All locations');
      perform public.zella_location_email(r.business_id, 'P15', 'member:' || r.id || ':' || txid_current(), jsonb_build_object('changedBy', v_by,
        'locations', v_list), jsonb_build_array(jsonb_build_object('user_id', r.user_id, 'role', r.role)));
      -- a replacement is a delete then an insert in one transaction: the one email keeps the list as it is after the last
      update public.location_email_intents set data = data || jsonb_build_object('locations', v_list)
       where business_id = r.business_id and dedupe_key = 'email:P15:member:' || r.id || ':' || txid_current() and status = 'pending';
    end loop;
  else
    for r in select distinct s.id, s.business_id from changed c join public.staff_members s on s.id = c.staff_id where s.email is not null and s.is_active loop
      v_list := coalesce((select string_agg(l.name, ', ' order by l.name) from public.staff_locations x join public.locations l on l.id = x.location_id and l.business_id = x.business_id
                           where x.staff_id = r.id), 'All locations');
      perform public.zella_location_email(r.business_id, 'P15', 'staff:' || r.id || ':' || txid_current(), jsonb_build_object('changedBy', v_by,
        'locations', v_list), jsonb_build_array(jsonb_build_object('staff_id', r.id, 'role', 'staff')));
      update public.location_email_intents set data = data || jsonb_build_object('locations', v_list)
       where business_id = r.business_id and dedupe_key = 'email:P15:staff:' || r.id || ':' || txid_current() and status = 'pending';
    end loop;
  end if;
  return null;
end $$;
revoke all on function public.zella_location_email_people_trg() from public, anon, authenticated;
drop trigger if exists zella_location_email_ins on public.member_locations;
drop trigger if exists zella_location_email_del on public.member_locations;
create trigger zella_location_email_ins after insert on public.member_locations referencing new table as changed for each statement execute function public.zella_location_email_people_trg();
create trigger zella_location_email_del after delete on public.member_locations referencing old table as changed for each statement execute function public.zella_location_email_people_trg();
drop trigger if exists zella_location_email_ins on public.staff_locations;
drop trigger if exists zella_location_email_del on public.staff_locations;
create trigger zella_location_email_ins after insert on public.staff_locations referencing new table as changed for each statement execute function public.zella_location_email_people_trg();
create trigger zella_location_email_del after delete on public.staff_locations referencing old table as changed for each statement execute function public.zella_location_email_people_trg();

-- the reminder 7 days before a hold ends (P8); a database scheduled job (ARC-5). Server only.
create or replace function public.zella_location_email_sweep()
returns integer language plpgsql security definer set search_path = public as $$
declare r record; n integer := 0;
begin
  for r in select k.id, k.business_id, k.held_until, n2.e164, l.name, l.id as location_id from public.location_number_holds k
             join public.business_phone_numbers n2 on n2.id = k.number_id join public.locations l on l.id = k.location_id
            where k.status = 'held' and k.held_until > now() and k.held_until <= now() + interval '7 days'
            order by k.held_until, k.id loop
    -- a reminder already written returns null (one key per hold) and isn't counted; at most 500 new ones a run, so a
    -- later hold is never starved behind earlier ones (read through the writer, whichever intent queue it writes to)
    if public.zella_location_email(r.business_id, 'P8', r.id::text || ':d7', jsonb_build_object('location', r.name, 'phone', public.zella_location_phone_text(r.e164),
         'holdUntil', public.zella_location_when(r.held_until, coalesce(public.zella_location_effective(r.location_id, 'time_zone') #>> '{}', 'America/New_York'))),
         public.zella_location_email_people(r.business_id, null)) is not null then
      n := n + 1;
      exit when n >= 500;
    end if;
  end loop;
  return n;
end $$;
revoke all on function public.zella_location_email_sweep() from public, anon, authenticated;

-- the worker takes due intents with each person's address (resolved now, from this business only)
create or replace function public.zella_location_email_claim(p_limit integer default 20)
returns table (id uuid, business_id uuid, code text, dedupe_key text, data jsonb, recipients jsonb)
language plpgsql security definer set search_path = public as $$
declare v_app text := nullif(trim(public.zella_setting('app_base_url', '""'::jsonb) #>> '{}'), '');
begin
  return query
  with due as (select i.id from public.location_email_intents i
                where i.status = 'pending' or (i.status = 'claimed' and i.claimed_at < now() - interval '10 minutes')
                order by i.created_at limit greatest(1, least(coalesce(p_limit, 20), 100)) for update skip locked)
  update public.location_email_intents i set status = 'claimed', claimed_at = now() from due where i.id = due.id
  returning i.id, i.business_id, i.code, i.dedupe_key, i.data || jsonb_strip_nulls(jsonb_build_object('appUrl', v_app)),
    coalesce((select jsonb_agg(x.r) from (
      select jsonb_build_object('key', u.id, 'user_id', u.id, 'email', u.email, 'role', m.role) as r
        from jsonb_array_elements(i.people) p join public.business_members m on m.user_id = (p ->> 'user_id')::uuid and m.business_id = i.business_id and m.status = 'active'
          -- still allowed now: an owner, or the admin who made the change and is still an admin (a demoted person gets none)
          -- P15 is about the person themself, so it reaches them whatever their role
          and (i.code = 'P15' or m.role = 'owner' or (m.role = 'admin' and (p ->> 'role') = 'admin'))
        join auth.users u on u.id = m.user_id where u.email is not null
      union all
      select jsonb_build_object('key', s.id, 'user_id', null, 'email', s.email, 'role', 'staff')
        from jsonb_array_elements(i.people) p join public.staff_members s on s.id = (p ->> 'staff_id')::uuid and s.business_id = i.business_id
       where s.email is not null) x), '[]'::jsonb);
end $$;

create or replace function public.zella_location_email_done(p_id uuid, p_status text, p_error text) returns void
language sql security definer set search_path = public as $$
  update public.location_email_intents set status = case when p_status in ('queued', 'held') then p_status else 'pending' end, error = left(p_error, 300),
         queued_at = case when p_status = 'queued' then now() end where id = p_id and status = 'claimed';
$$;
revoke all on function public.zella_location_email_claim(integer), public.zella_location_email_done(uuid, text, text) from public, anon, authenticated;
grant execute on function public.zella_location_email_claim(integer), public.zella_location_email_done(uuid, text, text) to service_role;

-- a held intent back to the worker (owner decision, 4 Dec 2026): server only, for an admin with businesses.manage who
-- fixed what held it, with a reason; audited. It goes back to pending, so the worker reads its people and facts again
-- and the outbox runs every consent, opt-out and dispatch check again. Idempotent: one already waiting is left as it
-- is; one already in the outbox (queued) is never sent again
create or replace function public.zella_location_email_requeue(p_actor uuid, p_id uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare i public.location_email_intents; v_reason text;
begin
  if p_actor is null or not coalesce(public.zella_actor_can(p_actor, 'businesses.manage'), false) then raise exception 'NOT_ALLOWED'; end if;
  v_reason := public.zella_admin_reason(p_reason);
  select * into i from public.location_email_intents where id = p_id for update;
  if i.id is null then raise exception 'NOT_FOUND'; end if;
  if i.status = 'queued' then return jsonb_build_object('id', i.id, 'result', 'already_sent'); end if;
  if i.status <> 'held' then return jsonb_build_object('id', i.id, 'result', 'already_waiting'); end if;
  update public.location_email_intents set status = 'pending', error = null, claimed_at = null where id = i.id;
  perform public.zella_actor_audit(p_actor, 'location.email_requeued', 'location_email_intent', i.id, i.business_id,
    jsonb_build_object('status', 'held', 'error', i.error), jsonb_build_object('status', 'pending', 'code', i.code, 'reason', v_reason));
  return jsonb_build_object('id', i.id, 'result', 'requeued');
end $$;
revoke all on function public.zella_location_email_requeue(uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.zella_location_email_requeue(uuid, uuid, text) to service_role;

do $$ begin
  if to_regclass('cron.job') is not null then   -- nested: cron.job is read only where pg_cron is installed
    if not exists (select 1 from cron.job where jobname = 'zella_location_email_sweep') then
      perform cron.schedule('zella_location_email_sweep', '41 * * * *', 'select public.zella_location_email_sweep()');
    end if;
  end if;
end $$;

commit;
