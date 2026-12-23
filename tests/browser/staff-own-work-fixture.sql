-- Fixture for tests/browser/staff-own-work.cjs, after tests/browser/record-assign-fixture.sql (same made up business): a lead and a
-- callback for the staff member, and one of each for the manager. Isolated browser databases only.
insert into public.customers (id, business_id, first_name, last_name, phone, lead_stage) values
 ('d9100000-0000-0000-0000-0000000002a1', 'd9100000-0000-0000-0000-0000000000a1', 'Lee', 'Mine', '+15555550111', 'new'),
 ('d9100000-0000-0000-0000-0000000002a2', 'd9100000-0000-0000-0000-0000000000a1', 'Pat', 'Theirs', '+15555550112', 'new');
delete from public.callbacks where business_id = 'd9100000-0000-0000-0000-0000000000a1';
insert into public.callbacks (id, business_id, customer_id, reason, status, contact_number, due_at)
 select ('d9100000-0000-0000-0000-0000000003a' || n)::uuid, 'd9100000-0000-0000-0000-0000000000a1', ('d9100000-0000-0000-0000-0000000002a' || n)::uuid, 'other', 'new', '+1555555011' || n, now() - interval '5 minutes'
   from unnest(array['1', '2']) n;
-- the assignment rules gave them to someone: put each where the checks expect it
update public.customers set assigned_to = case first_name when 'Lee' then 'd9100000-0000-0000-0000-00000000000c'::uuid else 'd9100000-0000-0000-0000-00000000000b'::uuid end where business_id = 'd9100000-0000-0000-0000-0000000000a1';
update public.callbacks set assigned_to = case right(id::text, 1) when '1' then 'd9100000-0000-0000-0000-00000000000c'::uuid else 'd9100000-0000-0000-0000-00000000000b'::uuid end where business_id = 'd9100000-0000-0000-0000-0000000000a1';
