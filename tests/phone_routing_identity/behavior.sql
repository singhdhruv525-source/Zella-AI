-- A registered number's routing identifiers (its E.164 number and its saved voice provider phone ID) never change in
-- place (TEN-11, NN-6; number moves stay the only way a number changes business). Run on an ISOLATED database only,
-- through tests/phone_routing_identity/run.sh. Everything is rolled back. One PASS line per check.
\set ON_ERROR_STOP on
begin;
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values
  ('0f000000-0000-0000-0000-0000000000a1', 'Routing A', 'UTC', true, 'active'),
  ('0f000000-0000-0000-0000-0000000000a2', 'Routing B', 'UTC', true, 'active');
insert into public.business_phone_numbers (id, business_id, e164, vapi_phone_number_id, label, status) values
  ('0f000000-0000-0000-0000-0000000000b1', '0f000000-0000-0000-0000-0000000000a1', '+15555550301', 'vapi-test-a', 'Main', 'active'),
  ('0f000000-0000-0000-0000-0000000000b2', '0f000000-0000-0000-0000-0000000000a2', '+15555550302', 'vapi-test-b', 'Main', 'active'),
  ('0f000000-0000-0000-0000-0000000000b3', '0f000000-0000-0000-0000-0000000000a1', '+15555550303', null, 'Second', 'active');

create function pg_temp.check(p_ok boolean, p_name text) returns text language plpgsql as $$
begin
  if p_ok is not true then raise exception 'FAILED: %', p_name; end if;
  return 'PASS ' || p_name;
end $$;
create function pg_temp.refused(p_sql text) returns boolean language plpgsql as $$
begin
  execute p_sql;
  return false;
exception when check_violation then
  return sqlerrm = 'PHONE_ROUTING_ID_IMMUTABLE';
end $$;

-- 1. the finding: B's row can't take A's number once A's row lets it go, nor be re-pointed at all
select pg_temp.check(pg_temp.refused($q$update public.business_phone_numbers set e164 = '+15555550399' where id = '0f000000-0000-0000-0000-0000000000b1'$q$),
                     'a registered number can''t be changed in place');
select pg_temp.check(pg_temp.refused($q$update public.business_phone_numbers set vapi_phone_number_id = 'vapi-test-other' where id = '0f000000-0000-0000-0000-0000000000b1'$q$),
                     'a saved voice provider ID can''t be replaced');
select pg_temp.check(pg_temp.refused($q$update public.business_phone_numbers set vapi_phone_number_id = null where id = '0f000000-0000-0000-0000-0000000000b1'$q$),
                     'a saved voice provider ID can''t be cleared');
select pg_temp.check((select e164 = '+15555550301' and vapi_phone_number_id = 'vapi-test-a' from public.business_phone_numbers where id = '0f000000-0000-0000-0000-0000000000b1'),
                     'the identifiers are unchanged after the refused edits');

-- 2. what stays allowed
update public.business_phone_numbers set vapi_phone_number_id = 'vapi-test-a2' where id = '0f000000-0000-0000-0000-0000000000b3';
select pg_temp.check((select vapi_phone_number_id = 'vapi-test-a2' from public.business_phone_numbers where id = '0f000000-0000-0000-0000-0000000000b3'),
                     'a first voice provider link is allowed');
update public.business_phone_numbers set label = 'Front desk', e164 = e164, vapi_phone_number_id = vapi_phone_number_id where id = '0f000000-0000-0000-0000-0000000000b1';
select pg_temp.check((select label = 'Front desk' from public.business_phone_numbers where id = '0f000000-0000-0000-0000-0000000000b1'),
                     'a label edit that rewrites the same identifiers is allowed');
-- 1b. the business changes only inside a database function (the number move): never by a direct write with the server
-- key or a signed-in session (CodeAnt, PR #263)
create function pg_temp.refused_as(p_role text, p_sql text) returns boolean language plpgsql as $$
begin
  execute format('set local role %I', p_role);
  execute p_sql;
  reset role;
  return false;
exception when check_violation then
  reset role;
  return sqlerrm = 'PHONE_NUMBER_MOVE_REQUIRED';
end $$;
grant execute on function pg_temp.refused_as(text, text) to service_role;
select pg_temp.check(pg_temp.refused_as('service_role', $q$update public.business_phone_numbers set business_id = '0f000000-0000-0000-0000-0000000000a2' where id = '0f000000-0000-0000-0000-0000000000b1'$q$),
                     'the server key can''t move a number to another business by a direct write');
select pg_temp.check((select business_id = '0f000000-0000-0000-0000-0000000000a1' from public.business_phone_numbers where id = '0f000000-0000-0000-0000-0000000000b1'),
                     'the number is still with its business after the refused write');
update public.business_phone_numbers set status = 'paused' where id = '0f000000-0000-0000-0000-0000000000b1';
-- a number move runs as its security definer function's owner (here: the database owner)
update public.business_phone_numbers set business_id = '0f000000-0000-0000-0000-0000000000a2' where id = '0f000000-0000-0000-0000-0000000000b1';
select pg_temp.check((select business_id = '0f000000-0000-0000-0000-0000000000a2' and e164 = '+15555550301' and vapi_phone_number_id = 'vapi-test-a'
                        from public.business_phone_numbers where id = '0f000000-0000-0000-0000-0000000000b1'),
                     'a number move changes the business and keeps both identifiers');
insert into public.business_phone_numbers (business_id, e164, vapi_phone_number_id, status) values ('0f000000-0000-0000-0000-0000000000a2', '+15555550304', 'vapi-test-b2', 'active');
select pg_temp.check(true, 'a new number is registered');
delete from public.business_phone_numbers where id = '0f000000-0000-0000-0000-0000000000b2';
select pg_temp.check(not exists (select 1 from public.business_phone_numbers where id = '0f000000-0000-0000-0000-0000000000b2'), 'a released number is removed');
rollback;
