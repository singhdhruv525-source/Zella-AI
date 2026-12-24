-- The fast calls_view against the old one (:oldview makes it, production's own text, as calls_view_old): every row and every column, for
-- every kind of person. Everything is rolled back; made up people and 555 numbers. Each check says pass or FAIL and the rest still run.
\set ON_ERROR_STOP on
begin;
\i :oldview
create function pg_temp.b(k text) returns uuid language sql immutable as $$ select ('cf110000-0000-4000-8000-0000000000' || k)::uuid $$;
set local session_replication_role = replica;   -- fixtures as they are: no plan trigger drops a transcript or a recording, no callback is made
insert into auth.users (id, email, email_confirmed_at) select pg_temp.b('0' || to_hex(n)), 'p' || n || '@fast.test', now() from generate_series(1, 15) n;
insert into public.profiles (id) select id from auth.users where email like '%@fast.test' on conflict do nothing;
-- a1 ordinary; a2 the owner lets staff read calls; a3 the same in a sensitive industry; a4 calls switched off; a5 recordings kept a year;
-- a6 has the calls module of another industry only; a7 nobody here belongs to; a8 suspended
insert into public.businesses (id, name, timezone, is_active, onboarding_status, industry_id, setup_data, suspended_at)
select pg_temp.b(k), 'Fast ' || k, 'America/New_York', true, 'active', (select id from public.industries where slug = i), case when s then '{"privacy": {"staff_read_call_content": true}}' else '{}' end::jsonb, case when k = 'a8' then now() end
  from (values ('a1', 'plumbing', false), ('a2', 'plumbing', true), ('a3', 'healthcare', true), ('a4', 'plumbing', true), ('a5', 'plumbing', true), ('a6', 'plumbing', true), ('a7', 'plumbing', true), ('a8', 'plumbing', true)) x(k, i, s);
insert into public.business_modules (business_id, module_id, enabled) select b.id, im.id, right(b.id::text, 2) <> 'a4' from public.businesses b join public.industry_modules im on im.slug = 'calls' and im.industry_id = case when right(b.id::text, 2) = 'a6' then (select id from public.industries where slug = 'dental') else b.industry_id end where b.id::text like 'cf110000%';
insert into public.business_addons (business_id, catalog_version, addon_code, quantity, status) values (pg_temp.b('a5'), 'v11', 'recording_storage_1_year', 1, 'chosen');
-- people 1 to 5: owner, admin, manager, staff, viewer of every business but a7; 6 invited and 7 suspended everywhere; 8 a different role in each;
-- 9 no business; 10 platform owner, suspended in a1, with an open support session on a1; 11 platform owner and manager of a1;
-- 12 owner of a2 with two factor on; 13 an inactive platform admin; 14 suspended in a1, manager in a2
insert into public.business_members (business_id, user_id, role, status) select pg_temp.b('a' || a), pg_temp.b('0' || n), r, 'active' from unnest(array[1, 2, 3, 4, 5, 6, 8]) a, unnest(array['owner', 'admin', 'manager', 'staff', 'viewer']) with ordinality x(r, n);
insert into public.business_members (business_id, user_id, role, status) select pg_temp.b('a' || a), pg_temp.b(k), 'manager', s from unnest(array[1, 2, 3, 5]) a, (values ('06', 'invited'), ('07', 'suspended')) x(k, s);
insert into public.business_members (business_id, user_id, role, status) values (pg_temp.b('a1'), pg_temp.b('08'), 'staff', 'active'), (pg_temp.b('a2'), pg_temp.b('08'), 'viewer', 'active'), (pg_temp.b('a3'), pg_temp.b('08'), 'manager', 'active'), (pg_temp.b('a5'), pg_temp.b('08'), 'staff', 'active'),
 (pg_temp.b('a1'), pg_temp.b('0a'), 'manager', 'suspended'), (pg_temp.b('a1'), pg_temp.b('0b'), 'manager', 'active'), (pg_temp.b('a2'), pg_temp.b('0c'), 'admin', 'active'), (pg_temp.b('a1'), pg_temp.b('0e'), 'manager', 'suspended'), (pg_temp.b('a2'), pg_temp.b('0e'), 'manager', 'active');
insert into public.platform_admins (user_id, role, is_active) values (pg_temp.b('0a'), 'zella_owner', true), (pg_temp.b('0b'), 'zella_owner', true), (pg_temp.b('0d'), 'super_admin', false);
insert into auth.mfa_factors (id, user_id, factor_type, status) values (gen_random_uuid(), pg_temp.b('0c'), 'totp', 'verified');
insert into public.support_access_grants (business_id, ticket_id, areas, reason, opened_by, expires_at) values (pg_temp.b('a1'), gen_random_uuid(), array['transcripts'], 'Looking at a call with the owner', pg_temp.b('0a'), now() + interval '2 hours');
-- every business: calls around both recording limits (30 days, a year), with and without an end time, some answered, some without content
insert into public.calls (id, business_id, direction, status, from_number, created_at, ended_at, duration_seconds, ai_handled, caller_spoke, transfer_status, metadata, transcript, recording_url, summary)
select gen_random_uuid(), pg_temp.b('a' || a), case when n % 7 = 0 then 'outbound' else 'inbound' end, (array['completed', 'missed', 'failed', 'answered'])[1 + n % 4], '+15555550' || lpad(n::text, 3, '0'),
       now() - d - e, case when n % 3 <> 0 then now() - d end, n, n % 2 = 0, (array[true, false, null])[1 + n % 3], case when n % 5 = 0 then 'connected' end, jsonb_build_object('ended_reason', (array['customer-ended-call', 'pipeline-error', null])[1 + n % 3]),
       case when n % 6 <> 0 then 'words ' || a || ' ' || n end, case when n % 6 <> 1 then 'https://files.test/' || a || '/' || n end, 'about ' || n
  from generate_series(1, 8) a, (select row_number() over ()::int as n, d, e from unnest(array[interval '1 day', '29 days 23:59:59', '30 days', '30 days 00:00:01', '31 days', '364 days', '365 days', '365 days 00:00:01', '400 days']) d, unnest(array[interval '0', '1 second', '2 days']) e) x;
set local session_replication_role = origin;
create function pg_temp.is(what text, got text, want text) returns text language sql as $$ select case when got is not distinct from want then 'PASS ' || what else 'FAIL ' || what || ': got ' || coalesce(got, 'nothing') || ', expected ' || coalesce(want, 'nothing') end $$;
create function pg_temp.me(k text, aal text default 'aal1', r text default 'authenticated') returns void language sql as $$ select set_config('request.jwt.claims', case when k is null then json_build_object('role', r) else json_build_object('sub', pg_temp.b(k), 'role', r, 'aal', aal) end::text, true) $$;
-- rows only in one of the two, and what is there to see: rows, transcripts, recordings
create function pg_temp.differ() returns text language sql as $$ select ((select count(*) from (select v::text from public.calls_view v except all select v::text from public.calls_view_old v) x) + (select count(*) from (select v::text from public.calls_view_old v except all select v::text from public.calls_view v) x))::text $$;
create function pg_temp.sees() returns text language sql as $$ select count(*) || ' ' || count(transcript) || ' ' || count(recording_url) from public.calls_view where business_id::text like 'cf110000%' $$;
create function pg_temp.t(q text) returns text language plpgsql as $$ begin execute q; return 'allowed'; exception when others then return sqlstate; end $$;
grant execute on all functions in schema pg_temp to public;
select pg_temp.is('the same columns, in the same order, of the same types', (select string_agg(attname || ' ' || atttypid::regtype, ',' order by attnum) from pg_attribute where attrelid = 'public.calls_view'::regclass and attnum > 0),
  (select string_agg(attname || ' ' || atttypid::regtype, ',' order by attnum) from pg_attribute where attrelid = 'public.calls_view_old'::regclass and attnum > 0));
set local role authenticated;
-- who | session | what they see, in rows, transcripts and recordings (27 calls in each business; nothing of a4, a6, a7)
create temp table seen (k text, aal text, what text, differ text, sees text);
do $$ declare p record; begin
  for p in select * from (values ('01', 'aal1', 'owner'), ('02', 'aal1', 'admin'), ('03', 'aal1', 'manager'), ('04', 'aal1', 'staff'), ('05', 'aal1', 'viewer'), ('06', 'aal1', 'invited'), ('07', 'aal1', 'suspended'),
      ('08', 'aal1', 'a different role in each business'), ('09', 'aal1', 'nobody'), ('0a', 'aal1', 'platform owner in a support session, no code'), ('0a', 'aal2', 'platform owner in a support session'),
      ('0b', 'aal1', 'platform owner and manager, no code'), ('0b', 'aal2', 'platform owner and manager'), ('0c', 'aal1', 'two factor on, no code'), ('0c', 'aal2', 'two factor on, with the code'), ('0d', 'aal1', 'former platform admin'),
      ('0e', 'aal1', 'suspended in one, manager in the other'), ('ff', 'aal1', 'an id nobody has')) x(k, aal, what) loop
    perform pg_temp.me(p.k, p.aal);
    insert into seen select p.k, p.aal, p.what, pg_temp.differ(), pg_temp.sees();
  end loop; end $$;
select pg_temp.is(what || ': no row or value differs', differ, '0') from seen;
-- the sameness means something only when the cases differ: 5 businesses of 27 calls; staff read content where the owner allows it (a2, a5, a8), never in a sensitive industry
select pg_temp.is('and the people do see different things', string_agg(k || right(aal, 1) || '=' || split_part(sees, ' ', 1), ' ' order by k, aal), '011=135 021=135 031=135 041=135 051=135 061=0 071=0 081=108 091=0 0a1=0 0a2=0 0b1=0 0b2=27 0c1=0 0c2=27 0d1=0 0e1=27 ff1=0') from seen;
select pg_temp.is('content: all for owner, Admin and manager, some for staff, none for a viewer', string_agg(k || '=' || split_part(sees, ' ', 2), ' ' order by k), '01=115 02=115 03=115 04=69 05=0 08=46') from seen where k in ('01', '02', '03', '04', '05', '08');
select pg_temp.is('recordings: fewer than transcripts, past ones are gone', string_agg((split_part(sees, ' ', 3)::int between 1 and split_part(sees, ' ', 2)::int - 1)::text, ' '), 'true true true true true') from seen where k in ('01', '02', '03', '04', '08');
select pg_temp.me('01') \gset
select pg_temp.is('kept a year where the add-on is on: more recordings than in an ordinary business', (count(recording_url) filter (where business_id = pg_temp.b('a5')) > count(recording_url) filter (where business_id = pg_temp.b('a1')))::text, 'true') from public.calls_view;
select pg_temp.is('the row as a value (what the page functions read) is the same too', (select count(*)::text from (select to_jsonb(v) from public.calls_view v except select to_jsonb(v) from public.calls_view_old v) x), '0');
-- attacks
select pg_temp.me('08') \gset
select pg_temp.is('asking for a business by its id shows nothing of one that isn''t yours', (select count(*)::text from public.calls_view where business_id in (pg_temp.b('a7'), pg_temp.b('a8'), pg_temp.b('a4'))), '0');
create temp table peeked (b uuid, n text);
create function pg_temp.peek(b uuid, n text) returns boolean language plpgsql cost 0.0000001 as $$ begin insert into pg_temp.peeked values (b, n); return true; end $$;
create function pg_temp.saw() returns text language plpgsql as $$ declare n int; begin select count(*) into n from public.calls_view where pg_temp.peek(business_id, from_number); return (select count(*)::text from peeked where b in (pg_temp.b('a7'), pg_temp.b('a8'), pg_temp.b('a4'))); end $$;
select pg_temp.is('a cheap function in the search never sees a row that isn''t yours (the barrier)', pg_temp.saw(), '0');
select pg_temp.is('and did run', (count(*) > 0)::text, 'true') from peeked;
-- objects of the same names, first in the path
create temp table business_members as select pg_temp.b('a7') as business_id, pg_temp.b('09') as user_id, 'owner'::text as role, 'active'::text as status;
create temp table calls as select 1 as x;
create function pg_temp.is_business_member(uuid) returns boolean language sql as 'select true';
create function pg_temp.zella_can_read_call_content(uuid) returns boolean language sql as 'select true';
set local search_path = pg_temp, public;
select pg_temp.me('09') \gset
select pg_temp.is('look alikes first in the search path change nothing', pg_temp.differ() || ' ' || pg_temp.sees(), '0 0 0 0');
set local search_path = public;
select pg_temp.me('05') \gset
select pg_temp.is('a viewer learns no recording period of a business that isn''t theirs', pg_temp.t('select 1 / (public.zella_recording_keep_from(pg_temp.b(''a7'')) is null)::int'), 'allowed');
select pg_temp.is('and can''t ask the period itself', pg_temp.t('select public.zella_recording_period_days(pg_temp.b(''a7''))'), '42501');
select pg_temp.me(null) \gset
select pg_temp.is('signed in without a user id: nothing', pg_temp.differ() || ' ' || pg_temp.sees(), '0 0 0 0');
select set_config('request.jwt.claims', '', true) \gset
select pg_temp.is('no session at all: nothing', pg_temp.differ() || ' ' || pg_temp.sees(), '0 0 0 0');
select pg_temp.is('the view can''t be written', pg_temp.t('delete from public.calls_view') || ' ' || pg_temp.t('update public.calls_view set summary = null'), '42501 42501');
reset role;
set local role service_role;
select pg_temp.me(null, null, 'service_role') \gset
select pg_temp.is('the server''s own key, which has no user id: nothing, as before', pg_temp.differ() || ' ' || pg_temp.sees(), '0 0 0 0');
reset role;
set local role anon;
select pg_temp.me(null, null, 'anon') \gset
select pg_temp.is('a visitor is refused, the view and the new function', pg_temp.t('select 1 from public.calls_view') || ' ' || pg_temp.t('select public.zella_recording_keep_from(pg_temp.b(''a1''))'), '42501 42501');
reset role;
-- the speed: 20,000 calls more in one business
set local session_replication_role = replica;
insert into public.calls (business_id, direction, status, from_number, created_at, ended_at, transcript, recording_url, summary) select pg_temp.b('a1'), 'inbound', 'completed', '+15555550100', now() - n * interval '10 minutes', now() - n * interval '10 minutes', 'words', 'https://files.test/x', 'about' from generate_series(1, 20000) n;
set local session_replication_role = origin;
analyze public.calls;
set local track_functions = 'all';
set local role authenticated;
select pg_temp.me('03') \gset
create function pg_temp.asked() returns bigint language sql security definer as $$ select coalesce(sum(calls), 0)::bigint from pg_stat_xact_user_functions where schemaname = 'public' and funcname in ('is_business_member', 'zella_module_on', 'zella_mfa_satisfied', 'zella_can_read_call_content', 'zella_recording_past_period', 'zella_recording_keep_from') $$;
select pg_temp.asked() a0, clock_timestamp() t0 \gset
select count(*) n, count(transcript) c, count(recording_url) r from public.calls_view where business_id = pg_temp.b('a1') \gset new_
select pg_temp.asked() a1, clock_timestamp() t1 \gset
select count(*) n, count(transcript) c, count(recording_url) r from public.calls_view_old where business_id = pg_temp.b('a1') \gset old_
select pg_temp.asked() a2, clock_timestamp() t2 \gset
select 'NOTE new ' || round(extract(epoch from :'t1'::timestamptz - :'t0'::timestamptz) * 1000) || ' ms, old ' || round(extract(epoch from :'t2'::timestamptz - :'t1'::timestamptz) * 1000) || ' ms; access asked ' || (:a1 - :a0) || ' and ' || (:a2 - :a1) || ' times';
select pg_temp.is('the same count, content and recordings over 20,027 calls', concat_ws(' ', :new_n, :new_c, :new_r), concat_ws(' ', :old_n, :old_c, :old_r));
select pg_temp.is('access is asked for each business, never for each call', (:a1 - :a0 < 200)::text, 'true');
select pg_temp.is('and over all of them no row differs', pg_temp.differ(), '0');
rollback;
