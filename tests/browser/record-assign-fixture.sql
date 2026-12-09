-- Fixture for tests/browser/record-assign.cjs (owner decision D-91): one synthetic plumbing business with an owner, a
-- manager and a staff member (ids d9100000…, *@d91.test), a Jobs record type, a job assigned to the staff member and an
-- unassigned job. Load into an ISOLATED browser database only (tests/browser/crawl-db.sh, or any isolated copy of the production schema with the industries). Never run against production.
begin;
insert into auth.users (id, email, email_confirmed_at) values
 ('d9100000-0000-0000-0000-00000000000a', 'owner@d91.test', now()), ('d9100000-0000-0000-0000-00000000000b', 'manager@d91.test', now()),
 ('d9100000-0000-0000-0000-00000000000c', 'staff@d91.test', now());
insert into public.profiles (id, first_name, last_name) values
 ('d9100000-0000-0000-0000-00000000000a', 'Olivia', 'Owner'), ('d9100000-0000-0000-0000-00000000000b', 'Maya', 'Manager'),
 ('d9100000-0000-0000-0000-00000000000c', 'Sam', 'Staff')
on conflict (id) do update set first_name = excluded.first_name, last_name = excluded.last_name;
insert into public.businesses (id, name, timezone, is_active, onboarding_status, industry_id) values
 ('d9100000-0000-0000-0000-0000000000a1', 'D91 Plumbing', 'America/New_York', true, 'active', (select id from public.industries where slug = 'plumbing' limit 1));
insert into public.business_members (business_id, user_id, role, status) values
 ('d9100000-0000-0000-0000-0000000000a1', 'd9100000-0000-0000-0000-00000000000a', 'owner', 'active'),
 ('d9100000-0000-0000-0000-0000000000a1', 'd9100000-0000-0000-0000-00000000000b', 'manager', 'active'),
 ('d9100000-0000-0000-0000-0000000000a1', 'd9100000-0000-0000-0000-00000000000c', 'staff', 'active');
insert into public.crm_record_types (business_id, key, singular, plural, statuses, closed_statuses, fields, columns) values
 ('d9100000-0000-0000-0000-0000000000a1', 'd91jobs', 'Job', 'Jobs', '[{"key":"open","label":"Open"},{"key":"done","label":"Done"}]', '{done}',
  '[{"key":"details","label":"Details","type":"longtext"}]', '{details}')
on conflict (business_id, key) do update set statuses = excluded.statuses, closed_statuses = excluded.closed_statuses, fields = excluded.fields,
  columns = excluded.columns, enabled = true;
insert into public.crm_records (id, business_id, type_key, title, status, assigned_to, data) values
 ('d9100000-0000-0000-0000-0000000001a1', 'd9100000-0000-0000-0000-0000000000a1', 'd91jobs', 'Fix the kitchen tap', 'open', 'd9100000-0000-0000-0000-00000000000c', '{"details":"Dripping tap"}'),
 ('d9100000-0000-0000-0000-0000000001a2', 'd9100000-0000-0000-0000-0000000000a1', 'd91jobs', 'Quote a new boiler', 'open', null, '{}');
commit;
