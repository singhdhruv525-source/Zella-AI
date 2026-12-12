-- sql/zella_record_suggestion_tenant.sql: a booking's suggested record stays inside its business and only the
-- database sets it (audit finding F-03). Two businesses, mixed records. Rolled back at the end.
\set ON_ERROR_STOP on
begin;
insert into public.industries (id, name, slug) values ('7b000000-0000-4000-8000-000000000001', 'Suggestion test', 'zti-suggestion') on conflict do nothing;
insert into auth.users (id, email, email_confirmed_at) values
 ('7b000000-0000-4000-8000-0000000000a2', 'manager-a@example.com', now()), ('7b000000-0000-4000-8000-0000000000b2', 'manager-b@example.com', now());
insert into public.businesses (id, name, timezone, is_active, onboarding_status, industry_id) values
 ('7b000000-0000-4000-8000-00000000000a', 'Business A', 'UTC', true, 'active', '7b000000-0000-4000-8000-000000000001'),
 ('7b000000-0000-4000-8000-00000000000b', 'Business B', 'UTC', true, 'active', '7b000000-0000-4000-8000-000000000001');
insert into public.business_members (business_id, user_id, role, status) values
 ('7b000000-0000-4000-8000-00000000000a', '7b000000-0000-4000-8000-0000000000a2', 'manager', 'active'),
 ('7b000000-0000-4000-8000-00000000000b', '7b000000-0000-4000-8000-0000000000b2', 'manager', 'active');
insert into public.customers (id, business_id, first_name, phone) values
 ('7b000000-0000-4000-8000-0000000000ca', '7b000000-0000-4000-8000-00000000000a', 'Ann', '+15555550101'),
 ('7b000000-0000-4000-8000-0000000000cb', '7b000000-0000-4000-8000-00000000000b', 'Bea', '+15555550102');
insert into public.crm_record_types (business_id, key, singular, plural, statuses, appointment_link) values
 ('7b000000-0000-4000-8000-00000000000a', 'pets', 'Pet', 'Pets', '["active"]', true),
 ('7b000000-0000-4000-8000-00000000000b', 'pets', 'Pet', 'Pets', '["active"]', true);
insert into public.crm_records (id, business_id, type_key, title, status, customer_id) values
 ('7b000000-0000-4000-8000-0000000003ca', '7b000000-0000-4000-8000-00000000000a', 'pets', 'Rex (A)', 'active', '7b000000-0000-4000-8000-0000000000ca'),
 ('7b000000-0000-4000-8000-0000000003cb', '7b000000-0000-4000-8000-00000000000b', 'pets', 'B PRIVATE RECORD TITLE', 'active', null);
-- inserted by the server: the suggestion is computed from A's own records
insert into public.appointments (id, business_id, customer_id, title, start_time, end_time) values
 ('7b000000-0000-4000-8000-0000000002ca', '7b000000-0000-4000-8000-00000000000a', '7b000000-0000-4000-8000-0000000000ca', 'Visit A', now() + interval '2 days', now() + interval '2 days 1 hour');
do $$ begin
  assert (select record_suggested_id from public.appointments where id = '7b000000-0000-4000-8000-0000000002ca') = '7b000000-0000-4000-8000-0000000003ca',
    'same business: the suggestion is still computed on insert';
end $$;

set local role authenticated;
do $$ begin perform set_config('request.jwt.claims', '{"sub":"7b000000-0000-4000-8000-0000000000a2","role":"authenticated","aal":"aal2"}', true); end $$;
do $$ declare j jsonb; begin
  -- F-03: A's manager points A's booking at B's record directly, then lists bookings needing a record
  update public.appointments set record_suggested_id = '7b000000-0000-4000-8000-0000000003cb' where id = '7b000000-0000-4000-8000-0000000002ca';
  assert (select record_suggested_id from public.appointments where id = '7b000000-0000-4000-8000-0000000002ca') = '7b000000-0000-4000-8000-0000000003ca',
    'F-03: a member cannot set the suggestion (it keeps the database''s value)';
  j := public.zella_appointments_needing_record('7b000000-0000-4000-8000-00000000000a', 7);
  assert j::text not like '%B PRIVATE RECORD TITLE%' and j::text not like '%7b000000-0000-4000-8000-0000000003cb%', 'F-03: B''s record never reaches A';
  assert j::text like '%Rex (A)%', 'same business: A still sees its own suggestion';
  -- clearing it is allowed (FOLLOWUPS deploy blocker from #698, 6 Dec 2026: customer erasure clears the suggestions
  -- that point at the erased customer's records); clearing shows nobody anything. Setting a value again is still
  -- refused: the cleared suggestion stays cleared
  update public.appointments set record_suggested_id = null where id = '7b000000-0000-4000-8000-0000000002ca';
  assert (select record_suggested_id from public.appointments where id = '7b000000-0000-4000-8000-0000000002ca') is null, 'a suggestion can be cleared';
  update public.appointments set record_suggested_id = '7b000000-0000-4000-8000-0000000003ca' where id = '7b000000-0000-4000-8000-0000000002ca';
  assert (select record_suggested_id from public.appointments where id = '7b000000-0000-4000-8000-0000000002ca') is null, 'a cleared suggestion cannot be set again by a member';
  -- nor can a booking be inserted with B's record suggested
  insert into public.appointments (id, business_id, title, start_time, end_time, record_suggested_id) values
   ('7b000000-0000-4000-8000-0000000002cc', '7b000000-0000-4000-8000-00000000000a', 'Visit A2', now() + interval '3 days', now() + interval '3 days 1 hour', '7b000000-0000-4000-8000-0000000003cb');
  assert (select record_suggested_id from public.appointments where id = '7b000000-0000-4000-8000-0000000002cc') is null, 'a value sent on insert is dropped';
  -- the confirmed link to B's record is still refused (unchanged behaviour)
  begin
    perform public.zella_set_appointment_record('7b000000-0000-4000-8000-0000000002ca', '7b000000-0000-4000-8000-0000000003cb');
    raise exception 'linked B''s record';
  exception when others then if sqlerrm not like '%BAD_RECORD%' then raise; end if; end;
  -- linking A's own record still works and clears the suggestion
  perform public.zella_set_appointment_record('7b000000-0000-4000-8000-0000000002ca', '7b000000-0000-4000-8000-0000000003ca');
  assert (select (record_id, record_suggested_id) is not distinct from ('7b000000-0000-4000-8000-0000000003ca'::uuid, null::uuid) from public.appointments where id = '7b000000-0000-4000-8000-0000000002ca'),
    'same business: linking works';
end $$;
reset role;

-- server code (service credential) cannot set it either; changing the customer clears it
set local role service_role;
do $$ begin
  update public.appointments set record_id = null where id = '7b000000-0000-4000-8000-0000000002ca';
  update public.appointments set record_suggested_id = '7b000000-0000-4000-8000-0000000003cb' where id = '7b000000-0000-4000-8000-0000000002ca';
  assert (select record_suggested_id from public.appointments where id = '7b000000-0000-4000-8000-0000000002ca') is distinct from '7b000000-0000-4000-8000-0000000003cb',
    'the service credential cannot set B''s record either';
end $$;
reset role;

-- moving a booking to another business clears the suggestion and checks the linked record again
do $$ begin
  update public.appointments set record_id = '7b000000-0000-4000-8000-0000000003ca' where id = '7b000000-0000-4000-8000-0000000002ca';
  begin
    update public.appointments set business_id = '7b000000-0000-4000-8000-00000000000b', customer_id = null where id = '7b000000-0000-4000-8000-0000000002ca';
    raise exception 'moved a booking to B with A''s record linked';
  exception when others then if sqlerrm not like '%BAD_RECORD%' then raise; end if; end;
  update public.appointments set business_id = '7b000000-0000-4000-8000-00000000000b', customer_id = null where id = '7b000000-0000-4000-8000-0000000002cc';
  assert (select record_suggested_id from public.appointments where id = '7b000000-0000-4000-8000-0000000002cc') is null, 'a business change clears the suggestion';
end $$;
-- a booking stored with both a link and a same business suggestion (only a direct write before this file could leave
-- that; the mismatch check lets it through): unlinking the record clears the suggestion too, so a stale one never
-- comes back as if it were current (CodeAnt on #711)
set local session_replication_role = replica;   -- the test sets up the old state without the trigger
update public.appointments set record_suggested_id = '7b000000-0000-4000-8000-0000000003ca' where id = '7b000000-0000-4000-8000-0000000002ca';
set local session_replication_role = origin;
do $$ begin
  assert (select (record_id, record_suggested_id) is not distinct from ('7b000000-0000-4000-8000-0000000003ca'::uuid, '7b000000-0000-4000-8000-0000000003ca'::uuid)
            from public.appointments where id = '7b000000-0000-4000-8000-0000000002ca'), 'set up: link and suggestion both stored';
  update public.appointments set record_id = null where id = '7b000000-0000-4000-8000-0000000002ca';
  assert (select record_suggested_id from public.appointments where id = '7b000000-0000-4000-8000-0000000002ca') is null,
    'unlinking the record clears a stored suggestion';
end $$;
-- deleting a suggested record: the foreign key (on delete set null) clears the suggestion, and the delete goes through
-- (CodeAnt on #711); the trigger keeps refusing direct writes only
insert into public.customers (id, business_id, first_name, phone) values
 ('7b000000-0000-4000-8000-0000000000cc', '7b000000-0000-4000-8000-00000000000a', 'Cal', '+15555550103');
insert into public.crm_records (id, business_id, type_key, title, status, customer_id) values
 ('7b000000-0000-4000-8000-0000000003cc', '7b000000-0000-4000-8000-00000000000a', 'pets', 'Tess (A)', 'active', '7b000000-0000-4000-8000-0000000000cc');
insert into public.appointments (id, business_id, customer_id, title, start_time, end_time) values
 ('7b000000-0000-4000-8000-0000000002cd', '7b000000-0000-4000-8000-00000000000a', '7b000000-0000-4000-8000-0000000000cc', 'Visit A3', now() + interval '4 days', now() + interval '4 days 1 hour');
do $$ begin
  assert (select record_suggested_id from public.appointments where id = '7b000000-0000-4000-8000-0000000002cd') = '7b000000-0000-4000-8000-0000000003cc',
    'set up: the new booking suggests Tess';
  delete from public.crm_records where id = '7b000000-0000-4000-8000-0000000003cc';
  assert (select record_suggested_id from public.appointments where id = '7b000000-0000-4000-8000-0000000002cd') is null,
    'deleting the suggested record clears the suggestion';
end $$;
select 'PASS record suggestion: members and server code cannot set it, B''s record never reaches A, moves re-check the link, unlinking clears a stale suggestion, deleting the suggested record clears it, same business still works';
rollback;
