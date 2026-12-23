-- Only owners, admins and managers assign records, and staff can't give anyone access to private record details
-- (sql/zella_private_record_access.sql; owner decision D-91, 4 Dec 2026; TEN-9, PRV-3, ARCHITECTURE §27).
-- 1. Staff never assign or claim a record, ordinary or private: no assignee on a record they create, no change of
--    assignee on any record (ASSIGN_NOT_ALLOWED). They still work on, update and close what is assigned to them.
-- 2. Private details are a record's sensitive values (crm_record_secrets) and private files. Assigned staff read them
--    while the record is assigned to them or while an open record assigned to them links to it. Staff can't widen that
--    access by changing a link, a due date or reopening work (PRIVATE_ACCESS_GRANT).
-- Owners, admins, managers and server code (no signed-in person) may do both. Run on an isolated database only.
\set ON_ERROR_STOP on
begin;
insert into public.industries (id, name, slug) values ('c7a00000-0000-0000-0000-000000000001', 'Plumbing PA', 'plumbing-pa') on conflict do nothing;
-- only a launched industry takes businesses today; the state this test also runs on (tests/security/run.sh) has no such column
do $$ begin
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'industries' and column_name = 'launch_state') then
    execute 'update public.industries set launch_state = ''launched'' where slug = ''plumbing-pa''';
  end if;
end $$;
insert into auth.users (id, email, email_confirmed_at) values
 ('c7a00000-0000-0000-0000-00000000000a', 'own@pa.test', now()), ('c7a00000-0000-0000-0000-00000000000b', 'mgr@pa.test', now()),
 ('c7a00000-0000-0000-0000-00000000000c', 'tech1@pa.test', now()), ('c7a00000-0000-0000-0000-00000000000d', 'tech2@pa.test', now()),
 ('c7a00000-0000-0000-0000-00000000000e', 'view@pa.test', now()), ('c7a00000-0000-0000-0000-00000000000f', 'other@pa.test', now()),
 ('c7a00000-0000-0000-0000-000000000010', 'admin@pa.test', now());
insert into public.businesses (id, name, timezone, is_active, onboarding_status, industry_id) values
 ('c7a00000-0000-0000-0000-0000000000a1', 'Pipe Co PA', 'UTC', true, 'active', 'c7a00000-0000-0000-0000-000000000001'),
 ('c7a00000-0000-0000-0000-0000000000b1', 'Other Pipe PA', 'UTC', true, 'active', 'c7a00000-0000-0000-0000-000000000001');
insert into public.business_members (business_id, user_id, role, status)
select 'c7a00000-0000-0000-0000-0000000000a1'::uuid, u::uuid, r, 'active' from (values
 ('c7a00000-0000-0000-0000-00000000000a', 'owner'), ('c7a00000-0000-0000-0000-00000000000b', 'manager'),
 ('c7a00000-0000-0000-0000-00000000000c', 'staff'), ('c7a00000-0000-0000-0000-00000000000d', 'staff'),
 ('c7a00000-0000-0000-0000-00000000000e', 'viewer'), ('c7a00000-0000-0000-0000-000000000010', 'admin')) v(u, r)
union all select 'c7a00000-0000-0000-0000-0000000000b1', 'c7a00000-0000-0000-0000-00000000000f', 'owner', 'active';
insert into public.crm_record_types (business_id, key, singular, plural, statuses, closed_statuses, fields, enabled)
select b::uuid, k, k, k, s::jsonb, c::text[], f::jsonb, true from (values
 ('c7a00000-0000-0000-0000-0000000000a1', 'properties', '[{"key":"active","label":"Active"}]', '{}',
   '[{"key":"address","label":"Address","type":"text"},{"key":"access","label":"Access instructions","type":"text","sensitive":true}]'),
 ('c7a00000-0000-0000-0000-0000000000a1', 'jobs', '[{"key":"new","label":"New"},{"key":"done","label":"Done"}]', '{done}',
   '[{"key":"property","label":"Property","type":"record","target":"properties"},{"key":"unit","label":"Unit","type":"record","target":"units"},{"key":"notes","label":"Notes","type":"text"}]'),
 -- no private field: a record of this type is private only when it holds a private file
 ('c7a00000-0000-0000-0000-0000000000a1', 'units', '[{"key":"open","label":"Open"}]', '{}', '[{"key":"model","label":"Model","type":"text"}]'),
 ('c7a00000-0000-0000-0000-0000000000a1', 'tasks', '[{"key":"open","label":"Open"},{"key":"done","label":"Done"}]', '{done}', '[]'),
 ('c7a00000-0000-0000-0000-0000000000b1', 'properties', '[{"key":"active","label":"Active"}]', '{}', '[]')
) v(b, k, s, c, f);
insert into public.crm_records (id, business_id, type_key, title, status) values
 ('c7a00000-0000-0000-0000-0000000000f1', 'c7a00000-0000-0000-0000-0000000000b1', 'properties', 'B house', 'active'),
 -- a unit with a private file, and a unit with nothing private
 ('c7a00000-0000-0000-0000-0000000000e1', 'c7a00000-0000-0000-0000-0000000000a1', 'units', 'Boiler', 'open'),
 ('c7a00000-0000-0000-0000-0000000000e2', 'c7a00000-0000-0000-0000-0000000000a1', 'units', 'Spare boiler', 'open'),
 ('c7a00000-0000-0000-0000-0000000000e3', 'c7a00000-0000-0000-0000-0000000000a1', 'tasks', 'Order parts', 'open');
-- an ordinary task the manager gave tech1
insert into public.crm_records (id, business_id, type_key, title, status, assigned_to) values
 ('c7a00000-0000-0000-0000-0000000000e4', 'c7a00000-0000-0000-0000-0000000000a1', 'tasks', 'Sweep the van', 'open', 'c7a00000-0000-0000-0000-00000000000c');
insert into public.crm_record_files (business_id, record_id, path, file_name, mime_type, size_bytes, kind, private, status) values
 ('c7a00000-0000-0000-0000-0000000000a1', 'c7a00000-0000-0000-0000-0000000000e1', 'c7a00000-0000-0000-0000-0000000000a1/c7a00000-0000-0000-0000-0000000000e1/x.jpg',
  'alarm-code.jpg', 'image/jpeg', 100, 'photo', true, 'ready');
create temp table ids (k text primary key, id uuid) on commit drop;
grant all on ids to authenticated, service_role;

-- pg_temp.refused(sql, what, code): the statement must fail with exactly that code
create function pg_temp.refused(p_sql text, p_what text, p_code text default 'PRIVATE_ACCESS_GRANT') returns void language plpgsql as $$
begin
  begin execute p_sql;
  exception when others then
    if sqlerrm = p_code then return; end if;
    raise exception '%: expected %, got %', p_what, p_code, sqlerrm;
  end;
  raise exception 'staff did it: %', p_what;
end $$;
grant execute on function pg_temp.refused(text, text, text) to authenticated, service_role;
create function pg_temp.as_user(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
grant execute on function pg_temp.as_user(uuid) to authenticated, service_role;
-- the refusal for changing the assignee of a record that is another person's: since sql/zella_staff_own_work.sql (D-231) staff can't
-- change such a record at all, so it is said first; before that file, that staff can't assign. Exactly one of them in each state
create function pg_temp.theirs() returns text language sql stable as $$
  select case when to_regprocedure('public.zella_staff_may_work(uuid,uuid,boolean)') is null then 'ASSIGN_NOT_ALLOWED' else 'NOT_YOURS' end $$;
grant execute on function pg_temp.theirs() to authenticated, service_role;
set local role authenticated;

-- the manager sets things up: a property with a gate code, a property with no code yet, tech1's job today, tech2's job
-- in ten days, and an unassigned job at the property
select pg_temp.as_user('c7a00000-0000-0000-0000-00000000000b');
insert into ids select 'prop', (public.zella_save_record('c7a00000-0000-0000-0000-0000000000a1', 'properties', null, '1 Main St', null, null, null, null,
  '{"address":"1 Main St","access":"Gate 4321"}') ->> 'id')::uuid;
insert into ids select 'prop2', (public.zella_save_record('c7a00000-0000-0000-0000-0000000000a1', 'properties', null, '2 Main St', null, null, null, null,
  '{"address":"2 Main St"}') ->> 'id')::uuid;
insert into ids select 'job', (public.zella_save_record('c7a00000-0000-0000-0000-0000000000a1', 'jobs', null, 'Leak', null, null,
  'c7a00000-0000-0000-0000-00000000000c', date_trunc('minute', now()) + interval '2 hours', jsonb_build_object('property', (select id from ids where k = 'prop'))) ->> 'id')::uuid;
insert into ids select 'future', (public.zella_save_record('c7a00000-0000-0000-0000-0000000000a1', 'jobs', null, 'Service', null, null,
  'c7a00000-0000-0000-0000-00000000000d', date_trunc('minute', now()) + interval '10 days', jsonb_build_object('property', (select id from ids where k = 'prop'))) ->> 'id')::uuid;
insert into ids select 'open', (public.zella_save_record('c7a00000-0000-0000-0000-0000000000a1', 'jobs', null, 'Unassigned', null, null,
  null, null, jsonb_build_object('property', (select id from ids where k = 'prop'))) ->> 'id')::uuid;
do $$ begin
  assert (public.zella_record_secrets((select id from ids where k = 'prop')) #>> '{values,access}') = 'Gate 4321', 'the manager reads the code';
end $$;

-- ---- tech2 (staff) tries every way to reach the gate code or the alarm photo: each is refused and changes nothing
select pg_temp.as_user('c7a00000-0000-0000-0000-00000000000d');
do $$
declare
  b uuid := 'c7a00000-0000-0000-0000-0000000000a1'; me uuid := 'c7a00000-0000-0000-0000-00000000000d';
  tech1 uuid := 'c7a00000-0000-0000-0000-00000000000c';
  p uuid := (select id from ids where k = 'prop'); p2 uuid := (select id from ids where k = 'prop2');
  j uuid := (select id from ids where k = 'job'); f uuid := (select id from ids where k = 'future'); o uuid := (select id from ids where k = 'open');
  unit uuid := 'c7a00000-0000-0000-0000-0000000000e1';
  due_f timestamptz := (select due_at from public.crm_records where id = (select id from ids where k = 'future'));
begin
  assert not (public.zella_record_secrets(p) ->> 'allowed')::boolean, 'before: tech2 can''t read the code';
  perform pg_temp.refused(format($q$select public.zella_save_record(%L, 'properties', %L, '1 Main St', null, null, %L, null, '{"address":"1 Main St"}')$q$, b, p, me),
    'assign the property to themselves', 'ASSIGN_NOT_ALLOWED');
  perform pg_temp.refused(format($q$select public.zella_save_record(%L, 'properties', %L, '1 Main St', null, null, %L, null, '{"address":"1 Main St"}')$q$, b, p, tech1),
    'assign the property to another staff member', 'ASSIGN_NOT_ALLOWED');
  perform pg_temp.refused(format($q$select public.zella_save_record(%L, 'jobs', null, 'Look around', null, null, %L, null, %L)$q$, b, me, jsonb_build_object('property', p)),
    'create a job for themselves at the property', 'ASSIGN_NOT_ALLOWED');
  perform pg_temp.refused(format($q$select public.zella_save_record(%L, 'jobs', %L, 'Unassigned', null, null, %L, null, %L)$q$, b, o, me, jsonb_build_object('property', p)),
    'take the unassigned job at the property', 'ASSIGN_NOT_ALLOWED');
  perform pg_temp.refused(format($q$select public.zella_save_record(%L, 'jobs', %L, 'Leak', null, null, %L, %L, %L)$q$, b, j, me,
      (select due_at from public.crm_records where id = j), jsonb_build_object('property', p)), 'take tech1''s job', pg_temp.theirs());
  perform pg_temp.refused(format($q$select public.zella_save_record(%L, 'jobs', %L, 'Service', null, null, %L, null, %L)$q$, b, f, me, jsonb_build_object('property', p)),
    'make their own job in ten days undated (always open)');
  perform pg_temp.refused(format($q$select public.zella_save_record(%L, 'jobs', %L, 'Service', null, null, %L, %L, %L)$q$, b, f, me, now(), jsonb_build_object('property', p)),
    'move their own job in ten days to today');
  perform pg_temp.refused(format($q$select public.zella_save_record(%L, 'jobs', %L, 'Service', null, null, %L, %L, %L)$q$, b, f, me, due_f, jsonb_build_object('property', p2)),
    'point their own job at another property');
  perform pg_temp.refused(format($q$select public.zella_save_record(%L, 'jobs', %L, 'Service', null, null, %L, %L, %L)$q$, b, f, me, due_f,
      jsonb_build_object('property', p, 'unit', unit)), 'link their own job to a unit with a private file');
  -- a record with nothing private yet: a private file added to it later would be readable through the link (CodeAnt on
  -- #255, 9 Dec 2026), so every new link counts, not only links to records that hold private details now
  perform pg_temp.refused(format($q$select public.zella_save_record(%L, 'jobs', %L, 'Service', null, null, %L, %L, %L)$q$, b, f, me, due_f,
      jsonb_build_object('property', p, 'unit', 'c7a00000-0000-0000-0000-0000000000e2')), 'link their own job to a unit with nothing private yet');
  perform pg_temp.refused(format($q$select public.zella_save_record(%L, 'units', %L, 'Boiler', null, null, %L, null, '{}')$q$, b, unit, me),
    'assign the unit with a private file to themselves', 'ASSIGN_NOT_ALLOWED');
  perform pg_temp.refused(format($q$select public.zella_save_record(%L, 'properties', null, '3 Main St', null, null, %L, null, '{"address":"3 Main St"}')$q$, b, me),
    'create a property (a type with a private field) assigned to themselves', 'ASSIGN_NOT_ALLOWED');
  assert not (public.zella_record_secrets(p) ->> 'allowed')::boolean, 'after: tech2 still can''t read the code';
  assert not exists (select 1 from public.crm_record_files where record_id = unit), 'after: tech2 still can''t see the private file';
  assert (select assigned_to from public.crm_records where id = j) = tech1 and (select assigned_to from public.crm_records where id = o) is null
     and (select assigned_to from public.crm_records where id = p) is null, 'nothing was reassigned';
  assert (select due_at from public.crm_records where id = f) = due_f, 'the job in ten days keeps its date';
  -- another business: refused as before
  begin perform public.zella_save_record('c7a00000-0000-0000-0000-0000000000b1', 'properties', 'c7a00000-0000-0000-0000-0000000000f1', 'B house', null, null, me, null, '{}');
    raise exception 'assigned another business''s record';
  exception when others then if sqlerrm not like 'NOT_ALLOWED%' then raise; end if; end;
end $$;

-- ---- ordinary records (nothing private): staff still can't assign or claim them (D-91)
do $$
declare
  b uuid := 'c7a00000-0000-0000-0000-0000000000a1'; me uuid := 'c7a00000-0000-0000-0000-00000000000d';
  tech1 uuid := 'c7a00000-0000-0000-0000-00000000000c';
  t uuid := 'c7a00000-0000-0000-0000-0000000000e3'; t1 uuid := 'c7a00000-0000-0000-0000-0000000000e4';
begin
  perform pg_temp.refused(format($q$select public.zella_save_record(%L, 'tasks', %L, 'Order parts', null, null, %L, null, '{}')$q$, b, t, me),
    'claim the unassigned ordinary task', 'ASSIGN_NOT_ALLOWED');
  perform pg_temp.refused(format($q$select public.zella_save_record(%L, 'tasks', %L, 'Order parts', null, null, %L, null, '{}')$q$, b, t, tech1),
    'assign the ordinary task to another person', 'ASSIGN_NOT_ALLOWED');
  perform pg_temp.refused(format($q$select public.zella_save_record(%L, 'tasks', null, 'Buy tape', null, null, %L, null, '{}')$q$, b, me),
    'create an ordinary task assigned to themselves', 'ASSIGN_NOT_ALLOWED');
  perform pg_temp.refused(format($q$select public.zella_save_record(%L, 'units', %L, 'Spare boiler', null, null, %L, null, '{}')$q$, b,
    'c7a00000-0000-0000-0000-0000000000e2', me), 'claim a unit with nothing private', 'ASSIGN_NOT_ALLOWED');
  perform pg_temp.refused(format($q$select public.zella_save_record(%L, 'tasks', %L, 'Sweep the van', null, null, %L, null, '{}')$q$, b, t1, me),
    'take tech1''s ordinary task', pg_temp.theirs());
  perform pg_temp.refused(format($q$select public.zella_save_record(%L, 'tasks', %L, 'Sweep the van', null, null, null, null, '{}')$q$, b, t1),
    'take tech1 off their ordinary task', pg_temp.theirs());
  assert (select assigned_to from public.crm_records where id = t) is null and (select assigned_to from public.crm_records where id = t1) = tech1,
    'no ordinary record was assigned or unassigned by staff';
end $$;

-- ---- what staff still do: create unassigned work, edit their own assigned work, add notes
do $$
declare
  b uuid := 'c7a00000-0000-0000-0000-0000000000a1'; me uuid := 'c7a00000-0000-0000-0000-00000000000d';
  p uuid := (select id from ids where k = 'prop'); f uuid := (select id from ids where k = 'future');
  due_f timestamptz := (select due_at from public.crm_records where id = (select id from ids where k = 'future'));
begin
  perform public.zella_save_record(b, 'tasks', null, 'Buy tape', null, null, null, null, '{}');
  perform public.zella_save_record(b, 'tasks', 'c7a00000-0000-0000-0000-0000000000e3', 'Order more parts', null, null, null, null, '{}');
  perform public.zella_save_record(b, 'jobs', null, 'Quote', null, null, null, null, jsonb_build_object('property', p));
  -- their own job: edit the title and notes (same date and link), add a note
  perform public.zella_save_record(b, 'jobs', f, 'Annual service', null, null, me, due_f, jsonb_build_object('property', p, 'notes', 'Bring filters'));
  assert public.zella_add_record_note(f, 'Called ahead');
  -- a property's ordinary fields, with no assignee
  perform public.zella_save_record(b, 'properties', p, '1 Main Street', null, null, null, null, '{"address":"1 Main Street"}');
end $$;

-- ---- tech1 works what the manager gave them: an ordinary task (edit, close) and a job (reads the code, edits, closes,
-- can't reopen)
select pg_temp.as_user('c7a00000-0000-0000-0000-00000000000c');
do $$
declare
  b uuid := 'c7a00000-0000-0000-0000-0000000000a1'; me uuid := 'c7a00000-0000-0000-0000-00000000000c';
  p uuid := (select id from ids where k = 'prop'); j uuid := (select id from ids where k = 'job');
  due_j timestamptz := (select due_at from public.crm_records where id = (select id from ids where k = 'job'));
begin
  perform public.zella_save_record(b, 'tasks', 'c7a00000-0000-0000-0000-0000000000e4', 'Sweep and wash the van', null, null, me, null, '{}');
  assert public.zella_set_record_status('c7a00000-0000-0000-0000-0000000000e4', 'done'), 'staff close their own ordinary task';
  assert (public.zella_record_secrets(p) #>> '{values,access}') = 'Gate 4321', 'tech1 reads the code for today''s job';
  perform public.zella_save_record(b, 'jobs', j, 'Leak under sink', null, null, me, due_j, jsonb_build_object('property', p));
  -- an hour earlier or later is still a new window: only a manager moves it
  perform pg_temp.refused(format($q$select public.zella_save_record(%L, 'jobs', %L, 'Leak', null, null, %L, %L, %L)$q$, b, j, me, due_j + interval '1 hour',
    jsonb_build_object('property', p)), 'move their job to a new time');
  assert public.zella_set_record_status(j, 'done'), 'staff close their own job';
  assert not (public.zella_record_secrets(p) ->> 'allowed')::boolean, 'access ends when the job is done';
  perform pg_temp.refused(format('select public.zella_set_record_status(%L, %L)', j, 'new'), 'reopen the closed job');
  perform pg_temp.refused(format($q$select public.zella_save_record(%L, 'jobs', %L, 'Leak', 'new', null, %L, %L, %L)$q$, b, j, me, due_j,
    jsonb_build_object('property', p)), 'reopen the closed job by saving it');
  assert (select status from public.crm_records where id = j) = 'done', 'the job stays closed';
end $$;

-- ---- owner, admin and manager grant access; staff then read it; server code (no signed-in person) also may
select pg_temp.as_user('c7a00000-0000-0000-0000-00000000000b');
do $$ begin
  perform public.zella_set_record_status((select id from ids where k = 'job'), 'new');
  perform public.zella_save_record('c7a00000-0000-0000-0000-0000000000a1', 'units', 'c7a00000-0000-0000-0000-0000000000e1', 'Boiler', null, null,
    'c7a00000-0000-0000-0000-00000000000d', null, '{}');
end $$;
select pg_temp.as_user('c7a00000-0000-0000-0000-000000000010');
do $$ begin
  perform public.zella_save_record('c7a00000-0000-0000-0000-0000000000a1', 'jobs', (select id from ids where k = 'open'), 'Unassigned', null, null,
    'c7a00000-0000-0000-0000-00000000000d', null, jsonb_build_object('property', (select id from ids where k = 'prop')));
end $$;
select pg_temp.as_user('c7a00000-0000-0000-0000-00000000000d');
do $$
declare o uuid := (select id from ids where k = 'open'); p uuid := (select id from ids where k = 'prop');
begin
  assert (public.zella_record_secrets(p) #>> '{values,access}') = 'Gate 4321', 'tech2 reads the code once an admin gave them the job';
  assert (select count(*) from public.crm_record_files where record_id = 'c7a00000-0000-0000-0000-0000000000e1') = 1, 'tech2 sees the private file once the manager assigned them';
  -- narrowing their own access: give it a date, unlink it (still theirs); taking themselves off is the manager's
  perform public.zella_save_record('c7a00000-0000-0000-0000-0000000000a1', 'jobs', o, 'Unassigned', null, null,
    'c7a00000-0000-0000-0000-00000000000d', now() + interval '20 days', jsonb_build_object('property', p));
  assert not (public.zella_record_secrets(p) ->> 'allowed')::boolean, 'a date 20 days out ends today''s access';
  perform public.zella_save_record('c7a00000-0000-0000-0000-0000000000a1', 'jobs', o, 'Unassigned', null, null,
    'c7a00000-0000-0000-0000-00000000000d', null, '{}');
  perform pg_temp.refused($q$select public.zella_save_record('c7a00000-0000-0000-0000-0000000000a1', 'units', 'c7a00000-0000-0000-0000-0000000000e1', 'Boiler', null, null, null, null, '{}')$q$,
    'take themselves off the unit', 'ASSIGN_NOT_ALLOWED');
end $$;
select pg_temp.as_user('c7a00000-0000-0000-0000-00000000000b');
do $$ begin
  -- a manager assigns an ordinary task
  perform public.zella_save_record('c7a00000-0000-0000-0000-0000000000a1', 'tasks', 'c7a00000-0000-0000-0000-0000000000e3', 'Order more parts', null, null,
    'c7a00000-0000-0000-0000-00000000000c', null, '{}');
end $$;
select pg_temp.as_user('c7a00000-0000-0000-0000-00000000000a');
do $$ begin
  perform public.zella_save_record('c7a00000-0000-0000-0000-0000000000a1', 'properties', (select id from ids where k = 'prop'), '1 Main Street', null, null,
    'c7a00000-0000-0000-0000-00000000000c', null, '{"address":"1 Main Street"}');
end $$;
-- server code (the service key: no signed-in person) is trusted, as for every other server write
set local role service_role;
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
do $$ begin
  perform public.zella_crm_write_record(null, 'workflow', 'c7a00000-0000-0000-0000-0000000000a1', 'properties', (select id from ids where k = 'prop2'), '2 Main St',
    null, null, 'c7a00000-0000-0000-0000-00000000000d', null, '{"address":"2 Main St"}');
end $$;
-- the viewer still can't write at all
set local role authenticated;
select pg_temp.as_user('c7a00000-0000-0000-0000-00000000000e');
do $$ begin
  begin perform public.zella_save_record('c7a00000-0000-0000-0000-0000000000a1', 'tasks', 'c7a00000-0000-0000-0000-0000000000e3', 'x', null, null, null, null, '{}');
    raise exception 'viewer wrote';
  exception when others then if sqlerrm not like 'NOT_ALLOWED%' then raise; end if; end;
  begin perform public.zella_save_record('c7a00000-0000-0000-0000-0000000000a1', 'tasks', 'c7a00000-0000-0000-0000-0000000000e3', 'Order more parts', null, null,
      'c7a00000-0000-0000-0000-00000000000e', null, '{}');
    raise exception 'viewer assigned a record';
  exception when others then if sqlerrm not like 'NOT_ALLOWED%' then raise; end if; end;
end $$;

reset role;
do $$ begin
  assert (select assigned_to from public.crm_records where id = (select id from ids where k = 'prop')) = 'c7a00000-0000-0000-0000-00000000000c', 'the owner assigned the property';
  assert (select assigned_to from public.crm_records where id = (select id from ids where k = 'prop2')) = 'c7a00000-0000-0000-0000-00000000000d', 'server code assigned';
  assert (select assigned_to from public.crm_records where id = 'c7a00000-0000-0000-0000-0000000000e3') = 'c7a00000-0000-0000-0000-00000000000c', 'the manager assigned the ordinary task';
end $$;
-- an un-archive re-runs the check (reviewer P3 on #255, 9 Dec 2026): no path lets a signed-in person un-archive a record
-- today, but one that does must not hand back access the trigger never checked. Fixture by server code (no signed-in
-- person): tech2's archived job at the property with the gate code; then tech2 (a signed-in staff member) un-archives it.
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
with x as (
  insert into public.crm_records (business_id, type_key, title, status, assigned_to, data, archived_at)
  values ('c7a00000-0000-0000-0000-0000000000a1', 'jobs', 'Old visit', 'new', 'c7a00000-0000-0000-0000-00000000000d',
          jsonb_build_object('property', (select id from ids where k = 'prop')), now())
  returning id)
insert into ids select 'archived', id from x;
select pg_temp.as_user('c7a00000-0000-0000-0000-00000000000d');
select pg_temp.refused(format('update public.crm_records set archived_at = null where id = %L', (select id from ids where k = 'archived')),
  'un-archive their job that links to the property with the gate code');
-- a field that becomes a record link (reviewer P3 on #255): tech2's open job stores a property's id under a key no field
-- uses yet (server code wrote it); making that key a link field would give tech2 the gate code, so it is refused, by
-- server code too. A new link field no assigned staff record holds a value for is still added by a manager.
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
update public.crm_records set data = data || jsonb_build_object('spare', (select id from ids where k = 'prop'))
 where id = (select id from ids where k = 'open');
select pg_temp.refused($q$update public.crm_record_types set fields = fields || '[{"key":"spare","label":"Spare","type":"record","target":"properties"}]'::jsonb
  where business_id = 'c7a00000-0000-0000-0000-0000000000a1' and key = 'jobs'$q$, 'make a stored id a link to the property with the gate code');
set local role authenticated;
select pg_temp.as_user('c7a00000-0000-0000-0000-00000000000b');
do $$ begin
  perform public.zella_save_record_type('c7a00000-0000-0000-0000-0000000000a1', 'jobs', jsonb_build_object('fields',
    (select fields from public.crm_record_types where business_id = 'c7a00000-0000-0000-0000-0000000000a1' and key = 'jobs')
    || '[{"key":"site","label":"Site","type":"record","target":"properties"}]'::jsonb));
  assert (select count(*) from public.crm_record_types t, jsonb_array_elements(t.fields) f
           where t.business_id = 'c7a00000-0000-0000-0000-0000000000a1' and t.key = 'jobs' and f ->> 'key' = 'site') = 1, 'a manager adds a new link field';
end $$;
reset role;
select 'PASS only owners, admins, managers and server code assign records: staff refused 14 ways to assign, claim or unassign (ordinary and private), and 6 ways plus 2 reopen paths and an un-archive to widen private access, and a field made a link over a stored id; staff still create unassigned work and edit and close their own; viewers and other businesses refused';
rollback;
