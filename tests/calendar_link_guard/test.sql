-- sql/zella_calendar_link_guard.sql: members book and edit appointments as before, but never set the calendar event
-- id, change an appointment's id or move it to another business. Two businesses (TEN-7). Rolled back.
\set ON_ERROR_STOP on
begin;
insert into auth.users (id, email, email_confirmed_at) values
  ('0cc00000-0000-0000-0000-000000000001', 'staff-a@example.com', now()),
  ('0cc00000-0000-0000-0000-000000000002', 'owner-ab@example.com', now());
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values
  ('0cc00000-0000-0000-0000-00000000000a', 'Calendar A', 'UTC', true, 'active'),
  ('0cc00000-0000-0000-0000-00000000000b', 'Calendar B', 'UTC', true, 'active');
insert into public.business_members (business_id, user_id, role, status) values
  ('0cc00000-0000-0000-0000-00000000000a', '0cc00000-0000-0000-0000-000000000001', 'staff', 'active'),
  ('0cc00000-0000-0000-0000-00000000000a', '0cc00000-0000-0000-0000-000000000002', 'owner', 'active'),
  ('0cc00000-0000-0000-0000-00000000000b', '0cc00000-0000-0000-0000-000000000002', 'owner', 'active');
-- B's appointment, made by the server
insert into public.appointments (id, business_id, title, status, start_time, end_time) values
  ('0cc00000-0000-0000-0000-0000000000b1', '0cc00000-0000-0000-0000-00000000000b', 'B visit', 'confirmed', now() + interval '3 days', now() + interval '3 days 1 hour');
-- what the pending Locations work adds (a column this check must not care about)
alter table public.appointments add column if not exists zt_location_id uuid;

create function pg_temp.refused(p_sql text) returns text language plpgsql as $$
begin execute p_sql; return 'allowed';
exception when insufficient_privilege then return sqlerrm; end $$;

set local role authenticated;
set local request.jwt.claims = '{"sub":"0cc00000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}';
do $$
declare v uuid; r text; n integer;
begin
  -- staff book and edit as before, also sending the unchanged id and business (as the booking panel does)
  insert into public.appointments (business_id, title, status, start_time, end_time, zt_location_id)
  values ('0cc00000-0000-0000-0000-00000000000a', 'A visit', 'confirmed', now() + interval '2 days', now() + interval '2 days 1 hour', gen_random_uuid())
  returning id into v;
  update public.appointments set title = 'A visit edited', id = v, business_id = '0cc00000-0000-0000-0000-00000000000a' where id = v;
  assert (select title from public.appointments where id = v) = 'A visit edited', 'a normal edit was refused';

  r := pg_temp.refused($q$insert into public.appointments (business_id, title, status, start_time, end_time, external_event_id)
         values ('0cc00000-0000-0000-0000-00000000000a', 'Other', 'confirmed', now() + interval '4 days', now() + interval '4 days 1 hour', 'unrelated-event')$q$);
  assert r = 'CALENDAR_LINK_SERVER_ONLY', 'insert with an event id: ' || r;
  r := pg_temp.refused(format($q$update public.appointments set external_event_id = 'unrelated-event' where id = %L$q$, v));
  assert r = 'CALENDAR_LINK_SERVER_ONLY', 'event id changed: ' || r;
  r := pg_temp.refused(format($q$update public.appointments set id = gen_random_uuid() where id = %L$q$, v));
  assert r = 'CALENDAR_LINK_SERVER_ONLY', 'id changed: ' || r;
  -- another business's appointment is out of reach (row security: nothing to update)
  update public.appointments set title = 'hijacked' where id = '0cc00000-0000-0000-0000-0000000000b1';
  get diagnostics n = row_count;
  assert n = 0, 'staff of A changed B''s appointment';
end $$;
-- a member of both businesses can't move an appointment from one to the other
set local request.jwt.claims = '{"sub":"0cc00000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal2"}';
do $$
declare r text;
begin
  r := pg_temp.refused($q$update public.appointments set business_id = '0cc00000-0000-0000-0000-00000000000a' where id = '0cc00000-0000-0000-0000-0000000000b1'$q$);
  assert r = 'CALENDAR_LINK_SERVER_ONLY', 'business moved: ' || r;
end $$;
reset role;
-- the server (calendar sync) still saves the event id
set local role service_role;
update public.appointments set external_event_id = 'verified-event' where title = 'A visit edited';
reset role;
do $$ begin
  assert (select external_event_id from public.appointments where title = 'A visit edited') = 'verified-event', 'the server could not save the event id';
  assert (select business_id from public.appointments where id = '0cc00000-0000-0000-0000-0000000000b1') = '0cc00000-0000-0000-0000-00000000000b', 'B''s appointment moved';
end $$;
select 'PASS calendar link guard: members book and edit, never set the event id or change an appointment''s id or business; other business untouched; server still links';
rollback;
