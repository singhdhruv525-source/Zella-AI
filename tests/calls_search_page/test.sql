-- The Calls list's search and days, as each person sees them. Everything is rolled back; made up people and 555 numbers.
\set ON_ERROR_STOP on
begin;
insert into auth.users (id, email, email_confirmed_at) select ('ca110000-0000-4000-8000-00000000000' || n)::uuid, 'p' || n || '@calls.test', now() from generate_series(1, 5) n;
insert into public.profiles (id) select id from auth.users where email like '%@calls.test' on conflict do nothing;
insert into public.businesses (id, name, timezone, is_active, onboarding_status, industry_id) values
 ('ca110000-0000-4000-8000-0000000000a1', 'Calls A', 'America/New_York', true, 'active', (select id from public.industries where slug = 'plumbing')),
 ('ca110000-0000-4000-8000-0000000000b1', 'Calls B', 'America/New_York', true, 'active', (select id from public.industries where slug = 'plumbing'));
insert into public.business_members (business_id, user_id, role, status) values
 ('ca110000-0000-4000-8000-0000000000a1', 'ca110000-0000-4000-8000-000000000001', 'owner', 'active'), ('ca110000-0000-4000-8000-0000000000a1', 'ca110000-0000-4000-8000-000000000002', 'staff', 'active'),
 ('ca110000-0000-4000-8000-0000000000a1', 'ca110000-0000-4000-8000-000000000003', 'viewer', 'active'), ('ca110000-0000-4000-8000-0000000000b1', 'ca110000-0000-4000-8000-000000000004', 'owner', 'active');
insert into public.business_modules (business_id, module_id, enabled) select b.id, im.id, true from public.businesses b join public.industry_modules im on im.industry_id = b.industry_id and im.slug = 'calls' where b.id::text like 'ca110000%'
  on conflict (business_id, module_id) do update set enabled = true;
insert into public.customers (id, business_id, first_name, last_name, company_name, phone) values
 ('ca110000-0000-4000-8000-0000000000c1', 'ca110000-0000-4000-8000-0000000000a1', 'Zoe', 'Exemplar', null, '+15555550101'),
 ('ca110000-0000-4000-8000-0000000000c2', 'ca110000-0000-4000-8000-0000000000a1', null, null, 'Sample 100% Works', '+15555550102'),
 ('ca110000-0000-4000-8000-0000000000c3', 'ca110000-0000-4000-8000-0000000000b1', 'Zoe', 'Exemplar', null, '+15555550103');
-- A: 60 plain calls a day apart, one of Zoe's older than all of them, and a few special ones; B: one like Zoe's
insert into public.calls (business_id, direction, status, from_number, created_at, summary, ai_handled)
select 'ca110000-0000-4000-8000-0000000000a1', 'inbound', 'completed', '+1555444' || lpad(n::text, 4, '0'), timestamptz '2026-12-20 12:00+00' - n * interval '1 day', 'Asked for opening hours', true from generate_series(1, 60) n;
-- the business's plan keeps transcripts (made up here: the trigger that leaves them out is off for these three rows)
alter table public.calls disable trigger zella_calls_recording_plan;
insert into public.calls (id, business_id, customer_id, direction, status, from_number, created_at, summary, transcript, ai_handled) values
 ('ca110000-0000-4000-8000-0000000000d1', 'ca110000-0000-4000-8000-0000000000a1', 'ca110000-0000-4000-8000-0000000000c1', 'inbound', 'completed', '+15555550101', '2026-01-05 12:00+00', 'Wants a refund', 'Caller: about the zebra tiles', true),
 ('ca110000-0000-4000-8000-0000000000d2', 'ca110000-0000-4000-8000-0000000000a1', 'ca110000-0000-4000-8000-0000000000c2', 'inbound', 'missed', '+15555550102', '2026-12-10 05:00+00', null, null, false),
 ('ca110000-0000-4000-8000-0000000000d3', 'ca110000-0000-4000-8000-0000000000b1', 'ca110000-0000-4000-8000-0000000000c3', 'inbound', 'missed', '+15555550103', '2026-12-11 12:00+00', 'Wants a refund', null, false);
alter table public.calls enable trigger zella_calls_recording_plan;
-- a missed call gets a callback by itself; this one's is taken away, so it is still waiting for someone
delete from public.callbacks where call_id = 'ca110000-0000-4000-8000-0000000000d2';
delete from public.followup_tasks where call_id = 'ca110000-0000-4000-8000-0000000000d2';
create function pg_temp.me(n int) returns void language sql as $$ select set_config('request.jwt.claims', json_build_object('sub', 'ca110000-0000-4000-8000-00000000000' || n, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
create function pg_temp.ids(j jsonb) returns text language sql as $$ select coalesce(string_agg(right(r ->> 'id', 2), ',' order by o), '') from jsonb_array_elements(j -> 'rows') with ordinality x(r, o) $$;
create function pg_temp.is(what text, got text, want text) returns text language plpgsql as $$ begin if got is distinct from want then raise exception '%: got %, expected %', what, got, want; end if; return 'PASS ' || what; end $$;
create function pg_temp.refused(q text) returns text language plpgsql as $$ begin execute q; return 'allowed'; exception when others then return sqlerrm; end $$;
set local role authenticated;
select pg_temp.me(1) \gset
\set A '''ca110000-0000-4000-8000-0000000000a1'''
select pg_temp.is('the owner sees all 62 calls', public.zella_calls_search_page(:A) ->> 'total', '62');
select pg_temp.is('without search it answers exactly what zella_calls_page does, for every filter', bool_and(a - 'missed_open' = b - 'missed_open' and (f <> 'all' or t or a = b))::text, 'true')
  from (select f, t, public.zella_calls_search_page(:A, f, t) a, public.zella_calls_page(:A, f, t) b from unnest(array['all', 'answered', 'missed', 'ai', 'human', 'recorded']) f, unnest(array[true, false]) t) q;
select pg_temp.is('a caller''s name finds a call older than the first two pages', pg_temp.ids(public.zella_calls_search_page(:A, p_search => 'zoe exem')), 'd1');
select pg_temp.is('a company name, with a percent sign taken as written', pg_temp.ids(public.zella_calls_search_page(:A, p_search => '100% w')), 'd2');
select pg_temp.is('a percent sign alone doesn''t match everything', public.zella_calls_search_page(:A, p_search => '%') ->> 'total', '1');
select pg_temp.is('what they asked', pg_temp.ids(public.zella_calls_search_page(:A, p_search => 'REFUND')), 'd1');
select pg_temp.is('a number, however it is written', pg_temp.ids(public.zella_calls_search_page(:A, p_search => '(555) 555-0101')) || ' ' || pg_temp.ids(public.zella_calls_search_page(:A, p_search => '1 555 555 0101')), 'd1 d1');
select pg_temp.is('fewer than four digits never search numbers', public.zella_calls_search_page(:A, p_search => '555') ->> 'total', '0');
select pg_temp.is('the transcript is searched on the Transcripts tab only', pg_temp.ids(public.zella_calls_search_page(:A, p_transcripts_only => true, p_search => 'zebra')) || '|' || pg_temp.ids(public.zella_calls_search_page(:A, p_search => 'zebra')), 'd1|');
reset role;
insert into public.calls (id, business_id, customer_id, direction, status, from_number, to_number, created_at, summary) values ('ca110000-0000-4000-8000-0000000000d4', :A, 'ca110000-0000-4000-8000-0000000000c1', 'outbound', 'completed', '+15555550199', '+15555550101', '2026-01-04 12:00+00', 'Called back');
set local role authenticated;
select pg_temp.is('outgoing: only the calls made to customers', pg_temp.ids(public.zella_calls_search_page(:A, 'outgoing')) || '|' || (public.zella_calls_search_page(:A, 'outgoing') ->> 'total'), 'd4|1');
reset role; delete from public.calls where id = 'ca110000-0000-4000-8000-0000000000d4'; set local role authenticated;
select pg_temp.is('days: from the first moment, up to but not the last', pg_temp.ids(public.zella_calls_search_page(:A, 'missed', p_from => '2026-12-10 05:00+00', p_to => '2026-12-11 05:00+00')) || '|' || pg_temp.ids(public.zella_calls_search_page(:A, 'missed', p_from => '2026-12-09 05:00+00', p_to => '2026-12-10 05:00+00')), 'd2|');
select pg_temp.is('missed calls waiting are counted whatever is searched', public.zella_calls_search_page(:A, p_search => 'zoe') ->> 'missed_open', '1');
do $$ declare c jsonb; r jsonb; seen text[] := '{}'; n int := 0; begin
  loop r := public.zella_calls_search_page('ca110000-0000-4000-8000-0000000000a1', p_search => 'opening', p_limit => 25, p_after => c);
    seen := seen || array(select x ->> 'id' from jsonb_array_elements(r -> 'rows') x); n := n + 1; c := r -> 'next'; exit when c is null or c = 'null'::jsonb or n > 9; end loop;
  if n <> 3 or cardinality(seen) <> 60 or (select count(distinct x) from unnest(seen) x) <> 60 then raise exception 'paging: % pages, % rows', n, cardinality(seen); end if; end $$;
select 'PASS a search is paged: 60 calls on 3 pages, each once';
reset role;
insert into public.followup_tasks (business_id, customer_id, call_id, kind, due_at, status) select :A, 'ca110000-0000-4000-8000-0000000000c1', 'ca110000-0000-4000-8000-0000000000d1', 'no_show', '2026-01-06 12:00+00'::timestamptz + n * interval '1 day', (array['done', 'skipped', 'pending'])[n] from generate_series(1, 3) n;
set local role authenticated;
select pg_temp.me(1) \gset
select pg_temp.is('a finished follow up is done, a waiting one isn''t', (select string_agg(f ->> 'done', ',') from jsonb_array_elements(public.zella_calls_search_page(:A, p_search => 'refund') #> '{rows,0,follow_ups}') f where f ->> 'kind' = 'followup'), 'true,true,false');
select pg_temp.is('bad input is refused', pg_temp.refused('select public.zella_calls_search_page(''ca110000-0000-4000-8000-0000000000a1'', ''nope'')') || ' ' || pg_temp.refused('select public.zella_calls_search_page(''ca110000-0000-4000-8000-0000000000a1'', p_from => now(), p_to => now())') || ' '
  || pg_temp.refused('select public.zella_calls_search_page(''ca110000-0000-4000-8000-0000000000a1'', p_after => ''{"t":"x"}'')'), 'BAD_FILTER BAD_FILTER BAD_CURSOR');
select pg_temp.me(2) \gset
select pg_temp.is('staff find by name and summary, never by a transcript they may not read', pg_temp.ids(public.zella_calls_search_page(:A, p_search => 'zoe')) || '|' || pg_temp.ids(public.zella_calls_search_page(:A, p_transcripts_only => true, p_search => 'zebra')), 'd1|');
select pg_temp.me(3) \gset
select pg_temp.is('a viewer reads the list, and never finds by transcript', (public.zella_calls_search_page(:A) ->> 'total') || '|' || pg_temp.ids(public.zella_calls_search_page(:A, p_transcripts_only => true, p_search => 'zebra')), '62|');
select pg_temp.me(4) \gset
select pg_temp.is('another business''s owner is refused, and finds only their own', pg_temp.refused('select public.zella_calls_search_page(''ca110000-0000-4000-8000-0000000000a1'', p_search => ''zoe'')') || ' ' || pg_temp.ids(public.zella_calls_search_page('ca110000-0000-4000-8000-0000000000b1', p_search => 'zoe')), 'NOT_A_MEMBER d3');
select pg_temp.me(5) \gset
select pg_temp.is('someone in no business is refused', pg_temp.refused('select public.zella_calls_search_page(''ca110000-0000-4000-8000-0000000000a1'')'), 'NOT_A_MEMBER');
reset role;
-- speed: 20,000 calls and as many customers in one business
insert into public.customers (id, business_id, first_name, last_name) select md5('cp' || n)::uuid, :A, 'Person' || n, 'Sample' from generate_series(1, 20000) n;
insert into public.calls (business_id, customer_id, direction, status, created_at, summary) select :A, md5('cp' || n)::uuid, 'inbound', 'completed', now() - n * interval '7 minutes', 'Question ' || n from generate_series(1, 20000) n;
analyze public.calls; analyze public.customers;
set local role authenticated;
select pg_temp.me(1) \gset
-- against zella_calls_page on the same rows at the same moment, so a busy computer slows both: the time is calls_view's own checks
do $$ declare t timestamptz; r jsonb; old numeric; new numeric; begin
  t := clock_timestamp(); perform public.zella_calls_page('ca110000-0000-4000-8000-0000000000a1'); old := extract(epoch from clock_timestamp() - t) * 1000;
  t := clock_timestamp(); r := public.zella_calls_search_page('ca110000-0000-4000-8000-0000000000a1', p_search => 'person199'); new := extract(epoch from clock_timestamp() - t) * 1000;
  if (r ->> 'total')::int <> 111 or new > 2 * old + 250 then raise exception 'speed: % rows, % ms, the list without search % ms', r ->> 'total', round(new), round(old); end if;
end $$;
select 'PASS a search over 20,000 calls costs about what the list without one does';
rollback;
