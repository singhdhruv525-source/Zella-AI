-- A callback belongs to the right customer (sql/zella_callback_customer.sql): a request is never merged into another
-- customer's callback, a customer is never picked from a number a caller only said (D-128), and a callback never links
-- to another business's customer or appointment (TEN-5). Run on an ISOLATED database only, through
-- tests/callback_customer/run.sh. Made up people and numbers (+1555555xxxx); everything is rolled back. One PASS line
-- per check.
\set ON_ERROR_STOP on
begin;
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values
  ('0c500000-0000-0000-0000-0000000000a1', 'Callback Owner A', 'UTC', true, 'active'),
  ('0c500000-0000-0000-0000-0000000000a2', 'Callback Owner B', 'UTC', true, 'active');
insert into public.customers (id, business_id, first_name, last_name, phone) values
  ('0c500000-0000-0000-0000-0000000000c1', '0c500000-0000-0000-0000-0000000000a1', 'Ana', 'Lee', '+15555550601'),
  ('0c500000-0000-0000-0000-0000000000c2', '0c500000-0000-0000-0000-0000000000a1', 'Ben', 'Ortiz', '+15555550602'),
  -- two people on one family phone
  ('0c500000-0000-0000-0000-0000000000c3', '0c500000-0000-0000-0000-0000000000a1', 'Cy', 'Park', '+15555550603'),
  ('0c500000-0000-0000-0000-0000000000c4', '0c500000-0000-0000-0000-0000000000a1', 'Dee', 'Park', '(555) 555-0603'),
  -- another business's customer, with Ana's number
  ('0c500000-0000-0000-0000-0000000000c9', '0c500000-0000-0000-0000-0000000000a2', 'Eve', 'Moss', '+15555550601');
insert into public.appointments (id, business_id, customer_id, title, start_time, end_time) values
  ('0c500000-0000-0000-0000-0000000000f9', '0c500000-0000-0000-0000-0000000000a2', '0c500000-0000-0000-0000-0000000000c9', 'B visit', now() + interval '1 day', now() + interval '1 day 30 minutes');
insert into auth.users (id, email, email_confirmed_at) values ('0c500000-0000-0000-0000-0000000000e1', 'owner@cbcust.test', now()),
  ('0c500000-0000-0000-0000-0000000000e2', 'viewer@cbcust.test', now()), ('0c500000-0000-0000-0000-0000000000e3', 'staff@cbcust.test', now());
insert into public.profiles (id) values ('0c500000-0000-0000-0000-0000000000e1'), ('0c500000-0000-0000-0000-0000000000e2'), ('0c500000-0000-0000-0000-0000000000e3')
  on conflict do nothing;
insert into public.business_members (business_id, user_id, role, status) values
  ('0c500000-0000-0000-0000-0000000000a1', '0c500000-0000-0000-0000-0000000000e1', 'owner', 'active'),
  ('0c500000-0000-0000-0000-0000000000a1', '0c500000-0000-0000-0000-0000000000e2', 'viewer', 'active'),
  ('0c500000-0000-0000-0000-0000000000a1', '0c500000-0000-0000-0000-0000000000e3', 'staff', 'active');
-- the receptionist: emergencies on, no transfer number (so a request for a person becomes a callback)
insert into public.ai_agents (id, business_id, name, agent_type, is_default) values
  ('0c500000-0000-0000-0000-0000000000b1', '0c500000-0000-0000-0000-0000000000a1', 'Receptionist', 'receptionist', true);
insert into public.ai_agent_configs (agent_id, business_id, escalation_rules) values
  ('0c500000-0000-0000-0000-0000000000b1', '0c500000-0000-0000-0000-0000000000a1', '{"emergency_enabled": true, "transfer_enabled": true}');
-- calls: Ana calling from her own number (caller ID verified), and an unknown number
insert into public.calls (id, business_id, direction, status, from_number, external_call_id) values
  ('0c500000-0000-0000-0000-0000000000d1', '0c500000-0000-0000-0000-0000000000a1', 'inbound', 'answered', '+15555550601', 'cbcust-ana'),
  ('0c500000-0000-0000-0000-0000000000d2', '0c500000-0000-0000-0000-0000000000a1', 'inbound', 'answered', '+15555550699', 'cbcust-unknown'),
  ('0c500000-0000-0000-0000-0000000000d3', '0c500000-0000-0000-0000-0000000000a1', 'inbound', 'answered', '+15555550698', 'cbcust-unknown2'),
  ('0c500000-0000-0000-0000-0000000000d4', '0c500000-0000-0000-0000-0000000000a1', 'inbound', 'answered', '+15555550601', 'cbcust-ana2'),
  ('0c500000-0000-0000-0000-0000000000d5', '0c500000-0000-0000-0000-0000000000a1', 'inbound', 'answered', '+15555550694', 'cbcust-unknown3');

create function pg_temp.check(p_ok boolean, p_name text) returns text language plpgsql as $$
begin
  if p_ok is not true then raise exception 'FAILED: %', p_name; end if;
  return 'PASS ' || p_name;
end $$;
-- live callbacks on a number and reason
-- sql/zella_one_callback_per_transfer.sql (D-95) applied: one callback per call for a refused or failed transfer.
-- Read from zella_create_callback itself (one of that file's two versions, or sql/zella_emergency_callback_late_failure.sql's
-- on them, which keeps D-95's merge), never from an archive row
create function pg_temp.d95() returns boolean language sql as $$
  select md5(pg_get_functiondef('public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)'::regprocedure)) in ('b4101afb7bd7287d40e8f73e877719b4', '2390e0c9ea43b34471c738d53e7aa705', '0c1142fb262d5883b2b7545d9766ec3f', '5f43e8e3122f1e88f58bd4f3d1d92bd4');
$$;
create function pg_temp.live(p_number text, p_reason text) returns table (id uuid, customer_id uuid, summary text, priority text, call_id uuid)
language sql as $$
  select c.id, c.customer_id, c.summary, c.priority, c.call_id from public.callbacks c
   where c.business_id = '0c500000-0000-0000-0000-0000000000a1' and public.zella_digits(c.contact_number) = public.zella_digits(p_number)
     and c.reason = p_reason and c.status not in ('completed', 'cancelled', 'needs_review') order by c.created_at, c.id;
$$;
-- staff "Add callback", signed in as business A's owner
create function pg_temp.staff_add(p_number text, p_summary text, p_customer uuid, p_priority text default 'normal',
                                   p_user uuid default '0c500000-0000-0000-0000-0000000000e1') returns uuid language plpgsql as $$
declare v uuid;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  execute 'set local role authenticated';
  v := public.zella_staff_create_callback('0c500000-0000-0000-0000-0000000000a1', p_number, p_summary, null, p_customer, p_priority);
  execute 'reset role';
  return v;
end $$;
-- the open callbacks a call made, whatever their reason (a failed transfer's own callback may hold the request, D-95)
create function pg_temp.of_call(p_call uuid) returns table (id uuid, customer_id uuid, summary text, note text)
language sql as $$
  select c.id, c.customer_id, c.summary, c.note from public.callbacks c
   where c.call_id = p_call and c.status not in ('completed', 'cancelled', 'needs_review');
$$;
create function pg_temp.voice(p_call text, p_action text, p_args jsonb) returns jsonb language sql as $$
  select public.zella_ai_voice(p_call, '0c500000-0000-0000-0000-0000000000a1', p_action, p_args);
$$;
create temp table said (k text primary key, v jsonb);
create function pg_temp.refused(p_sql text) returns text language plpgsql as $$
begin execute p_sql; return 'ran'; exception when others then return sqlstate || ' ' || sqlerrm; end $$;

-- 1. two customers on one phone: each gets their own callback; the first is never rewritten or re-pointed
select pg_temp.staff_add('+15555550603', 'Cy: about the gutter quote', '0c500000-0000-0000-0000-0000000000c3');
select pg_temp.staff_add('(555) 555-0603', 'Dee: moving her visit', '0c500000-0000-0000-0000-0000000000c4', 'high');
select pg_temp.check((select count(*) = 2 from pg_temp.live('+15555550603', 'requested')),
                     'two customers on one phone get a callback each');
select pg_temp.check((select summary = 'Cy: about the gutter quote' and priority = 'normal' from pg_temp.live('+15555550603', 'requested')
                       where customer_id = '0c500000-0000-0000-0000-0000000000c3'),
                     'the first customer''s callback keeps its words and priority');
select pg_temp.check((select summary = 'Dee: moving her visit' and priority = 'high' from pg_temp.live('+15555550603', 'requested')
                       where customer_id = '0c500000-0000-0000-0000-0000000000c4'),
                     'the second customer''s request is on their own callback');

-- 2. the same customer again: merged into their one live callback, as before (latest words, highest priority)
select pg_temp.staff_add('+15555550603', 'Cy: also the fence', '0c500000-0000-0000-0000-0000000000c3', 'high');
select pg_temp.check((select count(*) = 1 and bool_and(summary = 'Cy: also the fence' and priority = 'high') from pg_temp.live('+15555550603', 'requested')
                       where customer_id = '0c500000-0000-0000-0000-0000000000c3'),
                     'a second request from the same customer is merged into their callback');

-- 3. an unknown caller twice on one number (a system path, no customer): one callback, as before
select public.zella_create_callback('0c500000-0000-0000-0000-0000000000a1', '+15555550698', 'missed_call', 'normal', 'Missed call 1', null, null,
                                    '0c500000-0000-0000-0000-0000000000d3', null, 'system');
select public.zella_create_callback('0c500000-0000-0000-0000-0000000000a1', '+15555550698', 'missed_call', 'normal', 'Missed call 2', null, null,
                                    '0c500000-0000-0000-0000-0000000000d3', null, 'system');
select pg_temp.check((select count(*) = 1 and bool_and(customer_id is null and summary = 'Missed call 2') from pg_temp.live('+15555550698', 'missed_call')),
                     'two requests from an unknown caller on one number stay one callback');

-- 3b. an unknown caller's callbacks combine only when the same caller ID shows them (owner, 6 Dec 2026)
--     the same unknown caller ID asking twice for a person, with the number it shows: one callback
insert into said values ('same-id-1', pg_temp.voice('cbcust-unknown2', 'transfer', '{"phone": "+15555550698", "reason": "First ask"}')),
                        ('same-id-2', pg_temp.voice('cbcust-unknown2', 'transfer', '{"phone": "+15555550698", "reason": "Second ask"}'));
-- (with sql/zella_one_callback_per_transfer.sql applied, D-95: the calls trigger's 'transfer_failed' and the action's
-- 'needs_human' of one call are one callback, so the reason may be either; still exactly one, with both asks)
select pg_temp.check(case when not pg_temp.d95() then (select count(*) = 1 from pg_temp.live('+15555550698', 'needs_human'))
                          else (select count(*) = 1 and bool_and(c.note like '%First ask%' and c.note like '%Second ask%'
                                                                 and public.zella_digits(c.contact_number) = public.zella_digits('+15555550698'))
                                  from public.callbacks c join public.calls k on k.id = c.call_id
                                 where k.external_call_id = 'cbcust-unknown2' and c.reason in ('needs_human', 'transfer_failed')
                                   and c.status not in ('completed', 'cancelled', 'needs_review')) end,
                     'an unknown caller asking twice from the same caller ID is one callback');
--     two different callers saying the same unknown number: two callbacks, neither rewrites the other
insert into said values ('two-ids-1', pg_temp.voice('cbcust-unknown', 'transfer', '{"phone": "+15555550693", "reason": "Caller one"}')),
                        ('two-ids-2', pg_temp.voice('cbcust-unknown3', 'transfer', '{"phone": "+15555550693", "reason": "Caller two"}'));
-- (with D-95's file each call keeps its own one callback, on its caller ID; the number said and the words are in its
-- note, never on the other caller's callback)
select pg_temp.check(case when not pg_temp.d95() then (select count(*) = 2 and count(distinct summary) = 2 from pg_temp.live('+15555550693', 'needs_human'))
                          else (select count(*) = 2 and count(distinct c.id) = 2
                                       and bool_and(c.note like '%+15555550693%' and (c.note like '%Caller one%') = (k.external_call_id = 'cbcust-unknown')
                                                    and (c.note like '%Caller two%') = (k.external_call_id = 'cbcust-unknown3'))
                                  from public.callbacks c join public.calls k on k.id = c.call_id
                                 where k.external_call_id in ('cbcust-unknown', 'cbcust-unknown3') and c.reason in ('needs_human', 'transfer_failed')
                                   and c.status not in ('completed', 'cancelled', 'needs_review')) end,
                     'two callers saying the same unknown number get a callback each');
--     a number staff typed in is trusted (owner, 6 Dec 2026): staff adding it twice is one callback, and a later call
--     from that number by an unknown caller combines into it
select pg_temp.staff_add('+15555550692', 'Unknown number, first note', null);
select pg_temp.staff_add('+15555550692', 'Unknown number, second note', null);
select pg_temp.check((select count(*) = 1 from pg_temp.live('+15555550692', 'requested')),
                     'a number staff typed in twice is one callback');
insert into public.calls (id, business_id, direction, status, from_number, external_call_id) values
  ('0c500000-0000-0000-0000-0000000000d7', '0c500000-0000-0000-0000-0000000000a1', 'inbound', 'answered', '+15555550692', 'cbcust-staffnumber');
select public.zella_create_callback('0c500000-0000-0000-0000-0000000000a1', '+15555550692', 'requested', 'normal', 'Called from that number', null, null, '0c500000-0000-0000-0000-0000000000d7', null, 'phone_assistant', null);
select pg_temp.check((select count(*) = 1 and bool_and(summary = 'Called from that number' and call_id = '0c500000-0000-0000-0000-0000000000d7') from pg_temp.live('+15555550692', 'requested')),
                     'a later call from a number staff typed in combines into the staff''s callback');
--     a number with no call that nobody at the business entered (the receptionist's, with no call) stays apart
select public.zella_create_callback('0c500000-0000-0000-0000-0000000000a1', '+15555550689', 'after_hours', 'normal', 'Said, no call, first', null, null, null, null, 'ai', null);
select public.zella_create_callback('0c500000-0000-0000-0000-0000000000a1', '+15555550689', 'after_hours', 'normal', 'Said, no call, second', null, null, null, null, 'ai', null);
select pg_temp.check((select count(*) = 2 from pg_temp.live('+15555550689', 'after_hours')),
                     'a number with no call from the receptionist is never merged into another callback');

-- 3c. Add callback is for owners, admins, managers and staff; a viewer is refused and nothing is written (TEN-9)
select pg_temp.check(pg_temp.refused($q$select pg_temp.staff_add('+15555550691', 'Viewer tries', null, 'normal', '0c500000-0000-0000-0000-0000000000e2')$q$) like '%NOT_ALLOWED%'
                     and not exists (select 1 from public.callbacks where contact_number = '+15555550691'),
                     'a viewer can''t add a callback (NOT_ALLOWED), nothing written');
select pg_temp.staff_add('+15555550690', 'Staff adds one', null, 'normal', '0c500000-0000-0000-0000-0000000000e3');
select pg_temp.check(exists (select 1 from public.callbacks where contact_number = '+15555550690'), 'staff can still add a callback');

-- 4. a missed call from a customer's own number (verified caller ID) is still linked to them
select public.zella_create_callback('0c500000-0000-0000-0000-0000000000a1', '+15555550601', 'missed_call', 'normal', 'Missed call. Call them back.', null, null,
                                    '0c500000-0000-0000-0000-0000000000d1', null, 'system');
select pg_temp.check((select customer_id = '0c500000-0000-0000-0000-0000000000c1' from pg_temp.live('+15555550601', 'missed_call')),
                     'a missed call from a customer''s own number is linked to them (caller ID)');

-- 5. staff typing a customer's number without picking them: the business's own entry, still linked
select pg_temp.staff_add('+15555550602', 'Call Ben about the invoice', null);
select pg_temp.check((select customer_id = '0c500000-0000-0000-0000-0000000000c2' from pg_temp.live('+15555550602', 'requested')),
                     'staff entering a customer''s number is linked to that customer');

-- 6. the receptionist, an unknown caller asking for a person and saying Ana's number: not linked to Ana, and Ana's own
--    live callback for a person is untouched
insert into public.callbacks (business_id, customer_id, reason, priority, status, contact_number, summary, due_at, created_by)
values ('0c500000-0000-0000-0000-0000000000a1', '0c500000-0000-0000-0000-0000000000c1', 'needs_human', 'normal', 'scheduled', '+15555550601',
        'Ana: please call about my deposit', now() + interval '1 hour', 'staff');
insert into said values ('transfer-said', pg_temp.voice('cbcust-unknown', 'transfer', '{"phone": "+15555550601", "reason": "Wants a person"}'));
select pg_temp.check((select summary = 'Ana: please call about my deposit' and priority = 'normal' and call_id is null
                        from pg_temp.live('+15555550601', 'needs_human') where customer_id = '0c500000-0000-0000-0000-0000000000c1'),
                     'a caller saying a customer''s number never rewrites that customer''s callback (transfer)');
select pg_temp.check((select count(*) >= 1 and bool_and(customer_id is null) from pg_temp.of_call('0c500000-0000-0000-0000-0000000000d2')),
                     'the caller''s request is on a callback of their own call, linked to no customer (transfer)');

-- 7. an emergency from an unknown caller saying Ben's number: the message and the callback aren't linked to Ben
insert into said values ('emergency-said', pg_temp.voice('cbcust-unknown3', 'emergency', '{"phone": "+15555550602", "summary": "Water everywhere", "name": "Someone"}'));
select pg_temp.check((select customer_id is null from public.call_messages where call_id = '0c500000-0000-0000-0000-0000000000d5' and kind = 'emergency'),
                     'an emergency message from an unknown caller isn''t linked to the customer whose number they said');
select pg_temp.check((select bool_and(customer_id is null) and bool_or(summary like 'EMERGENCY - %' or note like '%EMERGENCY - %') from pg_temp.of_call('0c500000-0000-0000-0000-0000000000d5')),
                     'its urgent callbacks aren''t linked to that customer either');
select pg_temp.check(not exists (select 1 from public.callbacks where customer_id = '0c500000-0000-0000-0000-0000000000c2' and reason = 'needs_human'),
                     'nothing urgent is put on that customer''s page');

-- 8. an emergency from Ana's own phone, giving another number to call: linked to Ana from caller ID
insert into said values ('emergency-ana', pg_temp.voice('cbcust-ana', 'emergency', '{"phone": "+15555550697", "summary": "Gas smell", "name": "Ana"}'));
select pg_temp.check((select customer_id = '0c500000-0000-0000-0000-0000000000c1' from public.call_messages where call_id = '0c500000-0000-0000-0000-0000000000d1' and kind = 'emergency'),
                     'an emergency from a customer''s own phone is linked to them (caller ID)');
select pg_temp.check((select customer_id = '0c500000-0000-0000-0000-0000000000c1' from pg_temp.live('+15555550697', 'needs_human')),
                     'its callback, to the number they gave, is linked to them too');

-- 9. a request for a person from Ana's own phone, giving her own number: linked to Ana (the number is the caller ID)
insert into said values ('transfer-ana', pg_temp.voice('cbcust-ana2', 'transfer', '{"phone": "+15555550601", "reason": "Wants a person"}'));
select pg_temp.check((select count(*) >= 1 and bool_and(customer_id = '0c500000-0000-0000-0000-0000000000c1') from pg_temp.of_call('0c500000-0000-0000-0000-0000000000d4')),
                     'a request for a person from a customer''s own phone is linked to them');

-- 10. what the caller hears is the same whether the number they said is a customer's or nobody's (AI-5)
insert into said values ('transfer-nobody', pg_temp.voice('cbcust-unknown', 'transfer', '{"phone": "+15555550696", "reason": "Wants a person"}'));
insert into said values ('emergency-nobody', pg_temp.voice('cbcust-unknown3', 'emergency', '{"phone": "+15555550695", "summary": "Water everywhere", "name": "Someone"}'));
select pg_temp.check((select v - 'callback_id' - 'message_id' from said where k = 'transfer-said') = (select v - 'callback_id' - 'message_id' from said where k = 'transfer-nobody')
                     and (select v - 'callback_id' - 'message_id' from said where k = 'emergency-said') = (select v - 'callback_id' - 'message_id' from said where k = 'emergency-nobody'),
                     'the caller hears the same answer whether or not the number they said is a customer''s');

-- 11. the AI booking request with a number and no customer (no call): not linked by that number
select public.zella_request_appointment('0c500000-0000-0000-0000-0000000000a1', null, '+15555550602', 'Haircut', now() + interval '2 days', null);
select pg_temp.check((select count(*) = 1 and bool_and(customer_id is null) from pg_temp.live('+15555550602', 'appointment_request')),
                     'an AI booking request with a number only isn''t linked to that number''s customer');

-- 12. another business's customer or appointment: refused, nothing written (TEN-5)
select pg_temp.check(pg_temp.refused($q$select pg_temp.staff_add('+15555550601', 'Linking B''s customer', '0c500000-0000-0000-0000-0000000000c9')$q$) like '23514 TENANT_MISMATCH%',
                     'staff can''t link a callback to another business''s customer (TENANT_MISMATCH)');
select pg_temp.check(pg_temp.refused($q$select public.zella_create_callback('0c500000-0000-0000-0000-0000000000a1', '+15555550601', 'appointment_request', 'normal', 'x', null, null, null, '0c500000-0000-0000-0000-0000000000f9', 'system')$q$) like '23514 TENANT_MISMATCH%',
                     'a callback can''t link to another business''s appointment (TENANT_MISMATCH)');
select pg_temp.check(not exists (select 1 from public.callbacks where customer_id = '0c500000-0000-0000-0000-0000000000c9')
                     and not exists (select 1 from public.callbacks where business_id = '0c500000-0000-0000-0000-0000000000a2'),
                     'the other business''s customer and callbacks are untouched');

-- 13. a customer's own text reply (a verified number) still links to them
select public.zella_create_callback('0c500000-0000-0000-0000-0000000000a1', '+15555550602', 'after_hours', 'normal', 'Text reply', null, null, null, null, 'customer_reply');
select pg_temp.check((select customer_id = '0c500000-0000-0000-0000-0000000000c2' from pg_temp.live('+15555550602', 'after_hours')),
                     'a customer''s own text reply is linked to them');
-- 14. two customers on one phone each have a live callback; merging the customers, or linking a callback to a customer
--     who already has one on that number and reason, combines them instead of failing (CodeAnt on #725). Every path
--     that changes a callback's customer is covered: the customer merge and the end-of-call link both change
--     callbacks.customer_id, and the database combines a collision there, once.
insert into public.customers (id, business_id, first_name, last_name, phone) values
  ('0c500000-0000-0000-0000-0000000000c5', '0c500000-0000-0000-0000-0000000000a1', 'Fay', 'Ruiz', '+15555550607'),
  ('0c500000-0000-0000-0000-0000000000c6', '0c500000-0000-0000-0000-0000000000a1', 'Gus', 'Ruiz', '(555) 555-0607');
select pg_temp.staff_add('+15555550607', 'Fay: roof leak', '0c500000-0000-0000-0000-0000000000c5');
select pg_temp.staff_add('(555) 555-0607', 'Gus: invoice question', '0c500000-0000-0000-0000-0000000000c6', 'urgent');
create function pg_temp.merge(p_keep uuid, p_drop uuid) returns jsonb language plpgsql as $$
declare v jsonb;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', '0c500000-0000-0000-0000-0000000000e1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  execute 'set local role authenticated';
  v := public.zella_merge_customers('0c500000-0000-0000-0000-0000000000a1', p_keep, p_drop);
  execute 'reset role';
  return v;
end $$;
insert into said values ('merge', pg_temp.merge('0c500000-0000-0000-0000-0000000000c5', '0c500000-0000-0000-0000-0000000000c6'));
select pg_temp.check(not (select v -> 'tables_skipped' from said where k = 'merge') ? 'callbacks'
                     and not exists (select 1 from public.callbacks where customer_id = '0c500000-0000-0000-0000-0000000000c6'),
                     'merging two customers who share a phone and each have a live callback moves every callback to the kept customer');
select pg_temp.check((select count(*) = 1 and bool_and(c.customer_id = '0c500000-0000-0000-0000-0000000000c5' and c.priority = 'urgent'
                             and c.summary = 'Fay: roof leak' and c.note like '%Gus: invoice question%')
                        from public.callbacks c where c.business_id = '0c500000-0000-0000-0000-0000000000a1' and public.zella_digits(c.contact_number) = public.zella_digits('+15555550607')
                         and c.status not in ('completed', 'cancelled', 'needs_review'))
                     and (select count(*) = 1 and bool_and(c.customer_id = '0c500000-0000-0000-0000-0000000000c5' and c.outcome = 'combined' and c.auto_call = false)
                        from public.callbacks c where c.business_id = '0c500000-0000-0000-0000-0000000000a1' and public.zella_digits(c.contact_number) = public.zella_digits('+15555550607')
                         and c.status = 'cancelled'),
                     'the two become one live callback for the kept customer (more urgent priority, the other request kept in its note); the other is closed as combined');
-- the end-of-call link (zella_record_inbound_call): an unknown caller ID's callback is linked to the customer the call
-- found, who already has a live callback on that number and reason
insert into public.calls (id, business_id, direction, status, from_number, external_call_id) values
  ('0c500000-0000-0000-0000-0000000000d6', '0c500000-0000-0000-0000-0000000000a1', 'inbound', 'answered', '+15555550608', 'cbcust-unknown6');
select public.zella_create_callback('0c500000-0000-0000-0000-0000000000a1', '+15555550608', 'missed_call', 'normal', 'Missed call from caller ID', null, null, '0c500000-0000-0000-0000-0000000000d6', null, 'phone_assistant', null);
insert into public.customers (id, business_id, first_name, last_name, phone) values
  ('0c500000-0000-0000-0000-0000000000c7', '0c500000-0000-0000-0000-0000000000a1', 'Hal', 'Noor', '+15555550608');
select public.zella_create_callback('0c500000-0000-0000-0000-0000000000a1', '+15555550608', 'missed_call', 'high', 'Hal: missed call earlier', null, '0c500000-0000-0000-0000-0000000000c7', null, null, 'system', null);
update public.callbacks set customer_id = '0c500000-0000-0000-0000-0000000000c7' where call_id = '0c500000-0000-0000-0000-0000000000d6' and customer_id is null;
select pg_temp.check((select count(*) = 1 and bool_and(customer_id = '0c500000-0000-0000-0000-0000000000c7') from pg_temp.live('+15555550608', 'missed_call'))
                     and exists (select 1 from public.callbacks where call_id = '0c500000-0000-0000-0000-0000000000d6' and status = 'cancelled' and outcome = 'combined'
                                   and customer_id = '0c500000-0000-0000-0000-0000000000c7'),
                     'linking a callback to a customer who already has a live one on that number and reason combines them instead of failing');
-- a callback being dialed (in progress, or claimed by the outbound worker in the last 15 minutes) is never cancelled:
-- if the moving one is being dialed, it is kept and the other is closed as combined; if both are, nothing is combined
-- and the merge reports callbacks as skipped (a re-run completes once a call ends)
insert into public.customers (id, business_id, first_name, last_name, phone) values
  ('0c500000-0000-0000-0000-0000000000c8', '0c500000-0000-0000-0000-0000000000a1', 'Ivy', 'Cole', '+15555550609'),
  ('0c500000-0000-0000-0000-0000000000ca', '0c500000-0000-0000-0000-0000000000a1', 'Jon', 'Cole', '+15555550609'),
  ('0c500000-0000-0000-0000-0000000000cb', '0c500000-0000-0000-0000-0000000000a1', 'Kai', 'Wu', '+15555550610'),
  ('0c500000-0000-0000-0000-0000000000cc', '0c500000-0000-0000-0000-0000000000a1', 'Lu', 'Wu', '+15555550610');
insert into said values ('ivy', to_jsonb(pg_temp.staff_add('+15555550609', 'Ivy: quote', '0c500000-0000-0000-0000-0000000000c8')));
insert into said values ('jon', to_jsonb(pg_temp.staff_add('+15555550609', 'Jon: being dialed', '0c500000-0000-0000-0000-0000000000ca')));
update public.callbacks set status = 'in_progress', locked_at = now() where id = (select (v #>> '{}')::uuid from said where k = 'jon');
insert into said values ('merge2', pg_temp.merge('0c500000-0000-0000-0000-0000000000c8', '0c500000-0000-0000-0000-0000000000ca'));
select pg_temp.check((select status = 'in_progress' and locked_at is not null and customer_id = '0c500000-0000-0000-0000-0000000000c8' and note like '%Ivy: quote%'
                        from public.callbacks where id = (select (v #>> '{}')::uuid from said where k = 'jon'))
                     and (select status = 'cancelled' and outcome = 'combined' from public.callbacks where id = (select (v #>> '{}')::uuid from said where k = 'ivy')),
                     'a callback being dialed is kept when combining (the other is closed as combined), never cancelled mid-call');
insert into said values ('kai', to_jsonb(pg_temp.staff_add('+15555550610', 'Kai: dialing', '0c500000-0000-0000-0000-0000000000cb')));
insert into said values ('lu', to_jsonb(pg_temp.staff_add('+15555550610', 'Lu: dialing', '0c500000-0000-0000-0000-0000000000cc')));
update public.callbacks set status = 'scheduled', locked_at = now() where id in (select (v #>> '{}')::uuid from said where k in ('kai', 'lu'));
insert into said values ('merge3', pg_temp.merge('0c500000-0000-0000-0000-0000000000cb', '0c500000-0000-0000-0000-0000000000cc'));
select pg_temp.check((select v -> 'tables_skipped' from said where k = 'merge3') ? 'callbacks'
                     and (select count(*) = 2 and bool_and(status = 'scheduled') from public.callbacks where id in (select (v #>> '{}')::uuid from said where k in ('kai', 'lu'))),
                     'when both are being dialed, nothing is combined or cancelled, and the merge reports callbacks as skipped');
-- a customer whose id is the all-zero uuid (a member can insert one) is still a customer of its own: their request never
-- merges into an unknown caller's callback on that number (no stand-in value for "no customer"; CodeAnt on #725)
insert into public.calls (id, business_id, direction, status, from_number, external_call_id) values
  ('0c500000-0000-0000-0000-0000000000d8', '0c500000-0000-0000-0000-0000000000a1', 'inbound', 'answered', '+15555550614', 'cbcust-unknown8');
select public.zella_create_callback('0c500000-0000-0000-0000-0000000000a1', '+15555550614', 'requested', 'normal', 'Unknown caller ID', null, null, '0c500000-0000-0000-0000-0000000000d8', null, 'phone_assistant', null);
insert into public.customers (id, business_id, first_name, last_name, phone) values
  ('00000000-0000-0000-0000-000000000000', '0c500000-0000-0000-0000-0000000000a1', 'Nil', 'Id', '+15555550615');
select pg_temp.staff_add('+15555550614', 'Request for the all-zero customer', '00000000-0000-0000-0000-000000000000');
select pg_temp.check((select count(*) = 2 and count(*) filter (where customer_id = '00000000-0000-0000-0000-000000000000' and summary = 'Request for the all-zero customer') = 1
                             and count(*) filter (where customer_id is null and summary = 'Unknown caller ID') = 1 from pg_temp.live('+15555550614', 'requested')),
                     'a customer with the all-zero id gets their own callback, never merged into an unknown caller''s');
-- a number with no digits ("unknown", a withheld caller ID) has no key: such callbacks are made as before and never merge
-- with each other (CodeAnt on #725). A missed call from a withheld number still marks the call and leaves its callback
-- (COM-13's trace for staff): the system path never fails on it (backend review)
select pg_temp.staff_add('unknown', 'No digits, first', null);
select pg_temp.staff_add('n/a', 'No digits, second', null);
select pg_temp.check((select count(*) = 2 from public.callbacks where business_id = '0c500000-0000-0000-0000-0000000000a1' and summary like 'No digits, %'
                        and status not in ('completed', 'cancelled', 'needs_review')),
                     'two callbacks with numbers that have no digits stay separate, neither overwrites the other');
insert into public.calls (id, business_id, direction, status, from_number, external_call_id) values
  ('0c500000-0000-0000-0000-0000000000da', '0c500000-0000-0000-0000-0000000000a1', 'inbound', 'answered', 'anonymous', 'cbcust-withheld1'),
  ('0c500000-0000-0000-0000-0000000000db', '0c500000-0000-0000-0000-0000000000a1', 'inbound', 'answered', 'anonymous', 'cbcust-withheld2');
update public.calls set status = 'missed' where id in ('0c500000-0000-0000-0000-0000000000da', '0c500000-0000-0000-0000-0000000000db');
select pg_temp.check((select count(*) = 2 from public.calls where id in ('0c500000-0000-0000-0000-0000000000da', '0c500000-0000-0000-0000-0000000000db') and status = 'missed')
                     and case when position('missed_call_hidden_number' in pg_get_functiondef('public.zella_calls_to_callbacks()'::regprocedure)) = 0
                       then (select count(distinct call_id) = 2 from public.callbacks where call_id in ('0c500000-0000-0000-0000-0000000000da', '0c500000-0000-0000-0000-0000000000db'))
                       -- since D-286 (sql/zella_call_answered.sql): no automated callback, there is nothing to call; the team is told once per call
                       else not exists (select 1 from public.callbacks where call_id in ('0c500000-0000-0000-0000-0000000000da', '0c500000-0000-0000-0000-0000000000db'))
                         and (select count(distinct entity_id) = 2 and count(*) = 2 from public.staff_notifications where kind = 'missed_call_hidden_number'
                               and entity_id::text in ('0c500000-0000-0000-0000-0000000000da', '0c500000-0000-0000-0000-0000000000db')) end,
                     'missed calls from withheld numbers are marked missed, each with its own callback, never merged (since D-286: no callback, the team is told of each)');
-- another business is never touched by a combine
select pg_temp.check(not exists (select 1 from public.callbacks where business_id = '0c500000-0000-0000-0000-0000000000a2'),
                     'combining never touches another business''s callbacks');
select 'ALL PASSED';
rollback;
