-- A task's title and its details, through the functions people and the receptionist use. Everything is rolled back; made up people, 555 numbers.
\set ON_ERROR_STOP on
begin;
insert into auth.users (id, email, email_confirmed_at) select ('ca220000-0000-4000-8000-00000000000' || n)::uuid, 'p' || n || '@tasks.test', now() from generate_series(1, 2) n;
insert into public.profiles (id) select id from auth.users where email like '%@tasks.test' on conflict do nothing;
-- live without the steps a real business goes through (the fallback number rule has its own suite)
set local session_replication_role = replica;
insert into public.businesses (id, name, timezone, is_active, onboarding_status, industry_id) values
 ('ca220000-0000-4000-8000-0000000000a1', 'Tasks A', 'America/New_York', true, 'active', (select id from public.industries where slug = 'plumbing'));
set local session_replication_role = origin;
insert into public.business_members (business_id, user_id, role, status) values
 ('ca220000-0000-4000-8000-0000000000a1', 'ca220000-0000-4000-8000-000000000001', 'owner', 'active'), ('ca220000-0000-4000-8000-0000000000a1', 'ca220000-0000-4000-8000-000000000002', 'viewer', 'active');
create function pg_temp.me(n int) returns void language sql as $$ select set_config('request.jwt.claims', json_build_object('sub', 'ca220000-0000-4000-8000-00000000000' || n, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
create function pg_temp.is(what text, got text, want text) returns text language plpgsql as $$ begin if got is distinct from want then raise exception '%: got %, expected %', what, got, want; end if; return 'PASS ' || what; end $$;
create function pg_temp.refused(q text) returns text language plpgsql as $$ begin execute q; return 'allowed'; exception when others then return sqlerrm; end $$;
\set A '''ca220000-0000-4000-8000-0000000000a1'''
create function pg_temp.saved(id uuid) returns text language sql security definer as $$ select title || '|' || coalesce(body, '') from public.crm_tasks t where t.id = saved.id $$;
create function pg_temp.made(title text, body text default null) returns text language plpgsql as $$ declare v uuid; begin
  v := public.zella_create_task('ca220000-0000-4000-8000-0000000000a1', null, 'follow_up', title, body, 'normal', now() - interval '3 days', null, 'ai'); return pg_temp.saved(v); end $$;
select pg_temp.is('every usual form of a US number moves to the details', string_agg(distinct split_part(pg_temp.made('Call follow up: ring ' || n || ' back'), '|', 1), ' / '), 'Call follow up: ring this number back')
  from unnest(array['+15555550101', '(555) 555-0101', '(555) 555 0101', '555-555-0101', '555.555.0101', '5555550101', '1 555 555 0101', '+44 20 7946 0958', '+442079460958']) n;
-- every space a browser counts as one (JavaScript's \s, as web/src/crm/taskTitle.js reads it): tab, line ends, no-break, thin, ideographic ...
create temp table spaces as select n, chr(n) c from unnest(array[9, 10, 11, 12, 13, 32, 160, 5760, 8192, 8193, 8194, 8195, 8196, 8197, 8198, 8199, 8200, 8201, 8202, 8232, 8233, 8239, 8287, 12288, 65279]) n;
select pg_temp.is('whatever space is between its digits', coalesce(string_agg(to_hex(n), ' ' order by n) filter (where pg_temp.made('Ring 555' || c || '555' || c || '0101 back') is distinct from 'Ring this number back|Number: 555' || c || '555' || c || '0101'
    or split_part(pg_temp.made('Ring +44' || c || '20' || c || '7946 0958'), '|', 1) <> 'Ring this number' or split_part(pg_temp.made('Ring 1' || c || '(555)' || c || '555-0101'), '|', 1) <> 'Ring this number'), 'all of ' || count(*)), 'all of 25') from spaces;
select pg_temp.is('and however loosely it is written', string_agg(distinct split_part(pg_temp.made('Ring ' || n || ' back'), '|', 1), ' / '), 'Ring this number back')
  from unnest(array['555  555  0101', '555 - 555 - 0101', '555 . 555 . 0101', '(555)  555 - 0101', '1 - 555 - 555 - 0101', '+1  (555)  555 - 0101', '+44  20  7946  0958', E'555 -\u00a0555 -\t0101', '555      555      0101']) n;
select pg_temp.is('and is kept there', pg_temp.made('Ring +15555550101', 'They asked for a quote.'), E'Ring this number|They asked for a quote.\nNumber: +15555550101');
select pg_temp.is('once, when the details have it already', pg_temp.made('Ring 555-555-0101', 'Number: 555-555-0101'), 'Ring this number|Number: 555-555-0101');
select pg_temp.is('two numbers, both kept', pg_temp.made('Ring +15555550101 or 555-555-0102'), E'Ring this number or this number|Number: +15555550101\nNumber: 555-555-0102');
select pg_temp.is('dates, amounts, codes and short numbers stay', bool_and(pg_temp.made(t) = t || '|')::text, 'true')
  from unnest(array['Order 12 boxes', 'Invoice 20261223', 'Meet 2026-12-23 10:30', 'Unit 555-0101', 'Order 123456789012345678', 'Quote still open after 3 follow ups: Roof 2026', 'Codes 12 - 345 - 6789', 'Lots 2234 - 567 - 8901', 'Up +3 since 2025']) t;
set local role authenticated;
select pg_temp.me(1) \gset
select pg_temp.is('a task a person types', pg_temp.saved(public.zella_staff_create_task(:A, null, 'Text 555 555 0101')), E'Text this number|Number: 555 555 0101');
select pg_temp.me(2) \gset
select pg_temp.is('a viewer is still refused', pg_temp.refused('select public.zella_staff_create_task(''ca220000-0000-4000-8000-0000000000a1'', null, ''x'')'), 'NOT_ALLOWED');
reset role;
update public.crm_tasks set title = 'Now ring 555-555-0103' where title = 'Text this number';
select pg_temp.is('a title that changes too', string_agg(title || '|' || body, ''), E'Now ring this number|Number: 555 555 0101\nNumber: 555-555-0103') from public.crm_tasks where title like 'Now ring%';
select public.zella_check_overdue_tasks(500) \gset
select pg_temp.is('so no overdue notice carries a number', (count(*) > 0)::text || ' ' || count(*) filter (where concat_ws(' ', title, body) ~ '555\)?[ .-]?555|7946')::text, 'true 0') from public.staff_notifications where business_id = :A and kind in ('task_overdue', 'task_escalated');
rollback;
