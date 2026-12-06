-- Phone messages (zella_ai_voice, action 'message') are linked to an existing customer only on a real match (owner
-- decision D-128). Run on an ISOLATED database only, through tests/message_caller_match/run.sh. Made up people and
-- numbers (+1555555xxxx); everything is rolled back. One PASS line per check.
\set ON_ERROR_STOP on
begin;
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values
  ('0a100000-0000-0000-0000-0000000000a1', 'Message Match A', 'UTC', true, 'active'),
  ('0a100000-0000-0000-0000-0000000000a2', 'Message Match B', 'UTC', true, 'active');
insert into public.customers (id, business_id, first_name, last_name, phone) values
  ('0a100000-0000-0000-0000-0000000000c1', '0a100000-0000-0000-0000-0000000000a1', 'Ana', 'López', '+15555550401'),
  ('0a100000-0000-0000-0000-0000000000c2', '0a100000-0000-0000-0000-0000000000a1', 'Solo', null, '+15555550402'),
  ('0a100000-0000-0000-0000-0000000000c3', '0a100000-0000-0000-0000-0000000000a1', 'Twin', 'One', '+15555550403'),
  ('0a100000-0000-0000-0000-0000000000c4', '0a100000-0000-0000-0000-0000000000a1', 'Twin', 'Two', '(555) 555-0403'),
  ('0a100000-0000-0000-0000-0000000000c5', '0a100000-0000-0000-0000-0000000000a1', 'Jan', 'Dvořák', '+15555550405'),
  ('0a100000-0000-0000-0000-0000000000c6', '0a100000-0000-0000-0000-0000000000a1', 'Cora', 'Bell', '+15555550406'),
  -- another business's customer: never matched or touched by business A's calls
  ('0a100000-0000-0000-0000-0000000000c9', '0a100000-0000-0000-0000-0000000000a2', 'Ben', 'Ruiz', '+15555550404');
insert into auth.users (id, email, email_confirmed_at) values ('0a100000-0000-0000-0000-0000000000e1', 'owner@msgmatch.test', now());
insert into public.profiles (id) values ('0a100000-0000-0000-0000-0000000000e1') on conflict do nothing;
insert into public.business_members (business_id, user_id, role, status) values
  ('0a100000-0000-0000-0000-0000000000a1', '0a100000-0000-0000-0000-0000000000e1', 'owner', 'active');
insert into public.calls (id, business_id, direction, status, from_number, external_call_id) values
  ('0a100000-0000-0000-0000-0000000000d1', '0a100000-0000-0000-0000-0000000000a1', 'inbound', 'answered', '+15555550499', 'msg-match-call-1'),
  ('0a100000-0000-0000-0000-0000000000d2', '0a100000-0000-0000-0000-0000000000a1', 'inbound', 'answered', '+15555550401', 'msg-match-call-2');

create function pg_temp.check(p_ok boolean, p_name text) returns text language plpgsql as $$
begin
  if p_ok is not true then raise exception 'FAILED: %', p_name; end if;
  return 'PASS ' || p_name;
end $$;
create temp table r (k text primary key, v jsonb);
-- Cora already has a live callback for her number, for both reasons a message can make (open or after hours)
insert into public.callbacks (business_id, customer_id, reason, status, contact_number, summary, due_at, created_by)
select '0a100000-0000-0000-0000-0000000000a1', '0a100000-0000-0000-0000-0000000000c6', x, 'scheduled', '+15555550406',
       'Cora: please call about my booking', now() + interval '1 hour', 'staff'
  from unnest(array['requested', 'after_hours']) x;
create function pg_temp.msg(p_key text, p_call text, p_args jsonb) returns void language sql as $$
  insert into r values (p_key, public.zella_ai_voice(p_call, '0a100000-0000-0000-0000-0000000000a1', 'message', p_args));
$$;
create function pg_temp.linked(p_key text) returns uuid language sql as $$
  select m.customer_id from public.call_messages m where m.id = (select (v ->> 'message_id')::uuid from r where k = p_key);
$$;
create function pg_temp.lead_of(p_key text) returns boolean language sql as $$   -- linked to a new 'phone message' lead
  select exists (select 1 from public.customers c where c.id = pg_temp.linked(p_key) and c.source = 'phone message');
$$;

-- 1. the finding: an unrecognized caller says Ana's number with a wrong name
select pg_temp.msg('wrong', 'msg-match-call-1', '{"message": "Please call me back", "name": "Bob Smith", "phone": "+15555550401"}');
select pg_temp.check(pg_temp.linked('wrong') is distinct from '0a100000-0000-0000-0000-0000000000c1',
                     'a customer''s number with a wrong name doesn''t put the message on that customer');
select pg_temp.check(pg_temp.lead_of('wrong'), 'it goes to a new phone message lead instead');
select pg_temp.check(exists (select 1 from public.duplicate_reviews d where d.business_id = '0a100000-0000-0000-0000-0000000000a1'
                       and d.customer_id = '0a100000-0000-0000-0000-0000000000c1' and d.incoming ->> 'duplicate_customer_id' = pg_temp.linked('wrong')::text
                       and d.status = 'open'),
                     'the new lead is flagged in duplicate review against the customer whose number matched');
select pg_temp.check(exists (select 1 from public.crm_tasks t where t.customer_id = pg_temp.linked('wrong') and t.kind = 'duplicate_review'),
                     'staff get a duplicate review task on the new lead');
select pg_temp.check((select first_name = 'Ana' and last_name = 'López' from public.customers where id = '0a100000-0000-0000-0000-0000000000c1'),
                     'the existing customer is unchanged');
-- the number the caller gave is kept on the lead's notes, the review and the callback, never in its phone field, so
-- the real customer's number still matches only them (D-128, owner 5 Dec 2026)
select pg_temp.check((select phone is null and notes like '%+15555550401%' from public.customers where id = pg_temp.linked('wrong')),
                     'the new lead keeps the number given in its notes, not its phone field');
select pg_temp.check((select d.incoming ->> 'phone' = '+15555550401' from public.duplicate_reviews d where d.incoming ->> 'duplicate_customer_id' = pg_temp.linked('wrong')::text),
                     'the duplicate review keeps the number given');
select pg_temp.check(exists (select 1 from public.callbacks cb where cb.business_id = '0a100000-0000-0000-0000-0000000000a1'
                       and cb.contact_number = '+15555550401' and cb.call_id = '0a100000-0000-0000-0000-0000000000d1'
                       and cb.customer_id is distinct from '0a100000-0000-0000-0000-0000000000c1'),
                     'the callback goes to the number given, not on the existing customer');
select pg_temp.check((select count(*) = 1 from public.customers c where c.business_id = '0a100000-0000-0000-0000-0000000000a1'
                       and public.zella_digits(c.phone) = public.zella_digits('+15555550401')),
                     'the customer''s number still belongs to that customer alone');

-- 2. the number and the full name match (case, accents and spaces ignored): linked
select pg_temp.msg('full', 'msg-match-call-1', '{"message": "Moving my visit", "name": "  ana   LOPEZ ", "phone": "+1 555 555 0401"}');
select pg_temp.check(pg_temp.linked('full') = '0a100000-0000-0000-0000-0000000000c1', 'the number and full name of a customer link the message to them');
-- 3. first name only: not enough
select pg_temp.msg('first', 'msg-match-call-1', '{"message": "Hello", "name": "Ana", "phone": "+15555550401"}');
select pg_temp.check(pg_temp.lead_of('first'), 'the number and first name only make a new lead');
-- 4. no name given: not enough
select pg_temp.msg('noname', 'msg-match-call-1', '{"message": "Hello there", "phone": "+15555550401"}');
select pg_temp.check(pg_temp.lead_of('noname'), 'the number with no name makes a new lead');
-- 5. a customer with no last name on file can't be matched by name
select pg_temp.msg('solo', 'msg-match-call-1', '{"message": "Hello there", "name": "Solo", "phone": "+15555550402"}');
select pg_temp.check(pg_temp.lead_of('solo'), 'a customer without a last name on file is never matched by name');
-- 6. a number two customers share: never linked to either; reviewed against nobody in particular
select pg_temp.msg('twin', 'msg-match-call-1', '{"message": "Hello there", "name": "Twin One", "phone": "+15555550403"}');
select pg_temp.check(pg_temp.lead_of('twin'), 'a number two customers share makes a new lead');
-- 7. another business's customer: business A's call never reaches them
select pg_temp.msg('other', 'msg-match-call-1', '{"message": "Hello there", "name": "Ben Ruiz", "phone": "+15555550404"}');
select pg_temp.check(pg_temp.linked('other') is null, 'another business''s customer''s number and name link nothing');
select pg_temp.check(not exists (select 1 from public.customers where business_id = '0a100000-0000-0000-0000-0000000000a2' and id <> '0a100000-0000-0000-0000-0000000000c9')
                     and not exists (select 1 from public.duplicate_reviews where business_id = '0a100000-0000-0000-0000-0000000000a2'),
                     'nothing is written to the other business');
-- 8. a number nobody has: unlinked, as before, and no lead
select count(*) as before_leads from public.customers where source = 'phone message' \gset
select pg_temp.msg('unknown', 'msg-match-call-1', '{"message": "Hello there", "name": "New Person", "phone": "+15555550488"}');
select pg_temp.check(pg_temp.linked('unknown') is null and (select count(*) from public.customers where source = 'phone message') = :before_leads,
                     'a number nobody has stays unlinked and makes no lead');
-- 9. recognized by caller ID, giving their own number or none: linked as before
select pg_temp.msg('known', 'msg-match-call-2', '{"message": "It is Ana again"}');
select pg_temp.check(pg_temp.linked('known') = '0a100000-0000-0000-0000-0000000000c1', 'a caller recognized by caller ID is linked as before');
-- 10. recognized by caller ID but giving another customer's number: the rule applies to that number
select pg_temp.msg('knownother', 'msg-match-call-2', '{"message": "For my neighbour", "name": "Someone", "phone": "+15555550402"}');
select pg_temp.check(pg_temp.lead_of('knownother'), 'a recognized caller giving another customer''s number gets the same check');

-- 11. the caller hears the same thing whatever matched (AI-5, SEC-21)
select pg_temp.check((select count(distinct v ->> 'say') = 1 and bool_and(v ->> 'status' = 'message_saved') from r),
                     'every answer is the same, linked or not');
-- 12. nobody but the database owner calls the matching function
select pg_temp.check(not has_function_privilege('authenticated', 'public.zella_message_customer(uuid,text,text,text)', 'execute')
                     and not has_function_privilege('anon', 'public.zella_message_customer(uuid,text,text,text)', 'execute')
                     and not has_function_privilege('service_role', 'public.zella_message_customer(uuid,text,text,text)', 'execute'),
                     'signed-in people, the public and the server key can''t call the matching function');

-- 13. a live callback already on a customer's number: a message that isn't verified as theirs never rewrites or
-- re-points it (CodeAnt P1 on #678)
select pg_temp.msg('cbclash', 'msg-match-call-1', '{"message": "Call me now", "name": "Not Cora", "phone": "+15555550406"}');
select pg_temp.check(pg_temp.lead_of('cbclash'), 'a wrong name with a number that has a live callback makes a new lead');
select pg_temp.check((select count(*) = 2 and bool_and(customer_id = '0a100000-0000-0000-0000-0000000000c6'
                             and summary = 'Cora: please call about my booking' and call_id is null)
                        from public.callbacks where business_id = '0a100000-0000-0000-0000-0000000000a1'
                         and public.zella_digits(contact_number) = public.zella_digits('+15555550406')),
                     'the customer''s live callback keeps its customer, summary and call');
-- 14. accents beyond a fixed list are ignored too (CodeAnt on #678): Dvorak matches Dvořák
select pg_temp.msg('accent', 'msg-match-call-1', '{"message": "Hello", "name": "jan dvorak", "phone": "+15555550405"}');
select pg_temp.check(pg_temp.linked('accent') = '0a100000-0000-0000-0000-0000000000c5', 'a name said without its accents matches (Dvorak, Dvořák)');
-- 15. the duplicate review works with the review screen's buttons (CodeAnt P2s on #678): "Same person: merge" moves
-- the lead's message to the customer and closes the review task; "Different person" keeps the lead and adds no one
select id as wrong_review from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.linked('wrong')::text \gset
-- Ana also has a duplicate review task of her own, for another review: resolving this one never closes it (CodeAnt P2 on #678)
insert into public.crm_tasks (business_id, customer_id, kind, title, status, priority, due_at, source)
values ('0a100000-0000-0000-0000-0000000000a1', '0a100000-0000-0000-0000-0000000000c1', 'duplicate_review', 'Another review of Ana', 'open', 'normal', now() + interval '1 day', 'staff')
returning id as ana_task \gset
select id as wrong_task from public.crm_tasks where customer_id = pg_temp.linked('wrong') and kind = 'duplicate_review' and status = 'open' \gset
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"0a100000-0000-0000-0000-0000000000e1","role":"authenticated","aal":"aal2"}', true);
select public.zella_resolve_duplicate(:'wrong_review', 'merge');
reset role;
select pg_temp.check((select customer_id from public.call_messages where id = (select (v ->> 'message_id')::uuid from r where k = 'wrong'))
                       = '0a100000-0000-0000-0000-0000000000c1',
                     'merge moves the lead''s message to the customer');
select pg_temp.check((select status = 'done' from public.crm_tasks where id = :'wrong_task'),
                     'merge closes the review task');
select pg_temp.check((select status = 'open' from public.crm_tasks where id = :'ana_task'),
                     'merge leaves the customer''s task for another review open');
select count(*) as before_people from public.customers where business_id = '0a100000-0000-0000-0000-0000000000a1' \gset
select id as first_review from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.linked('first')::text \gset
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"0a100000-0000-0000-0000-0000000000e1","role":"authenticated","aal":"aal2"}', true);
select public.zella_resolve_duplicate(:'first_review', 'keep_separate');
reset role;
select pg_temp.check((select count(*) from public.customers where business_id = '0a100000-0000-0000-0000-0000000000a1') = :before_people
                       and (select phone is null from public.customers where id = pg_temp.linked('first')),
                     'different person keeps the lead as it is and adds no one with the customer''s number');
select pg_temp.check(not exists (select 1 from public.crm_tasks where customer_id = pg_temp.linked('first') and kind = 'duplicate_review' and status = 'open'),
                     'different person closes the review task');
-- 16. a live callback on the number that is linked to no customer: a message not verified as anyone's never rewrites
--     it (its summary and call stay) and never adds a second one (CodeAnt P2 on #678)
insert into public.customers (id, business_id, first_name, last_name, phone) values
  ('0a100000-0000-0000-0000-0000000000c7', '0a100000-0000-0000-0000-0000000000a1', 'Dee', 'Park', '+15555550407');
insert into public.callbacks (business_id, customer_id, reason, status, contact_number, summary, due_at, created_by)
values ('0a100000-0000-0000-0000-0000000000a1', null, 'requested', 'scheduled', '+15555550407', 'Unlinked: call back about the quote', now() + interval '1 hour', 'staff'),
       ('0a100000-0000-0000-0000-0000000000a1', null, 'after_hours', 'scheduled', '+15555550407', 'Unlinked: call back about the quote', now() + interval '1 hour', 'staff');
select pg_temp.msg('unlinkedcb', 'msg-match-call-1', '{"message": "Overwrite me", "name": "Not Dee", "phone": "+15555550407"}');
select pg_temp.check((select count(*) = 2 and bool_and(summary = 'Unlinked: call back about the quote' and call_id is null and customer_id is null)
                        from public.callbacks where business_id = '0a100000-0000-0000-0000-0000000000a1' and contact_number = '+15555550407'
                         and status not in ('completed', 'cancelled', 'needs_review')),
                     'a live callback linked to nobody keeps its words and call, and no second one is added');
-- 16b. a number nobody has, whose live callback (an earlier unknown caller's, linked to nobody) is already there: a
--      second unknown caller's message never rewrites it either (senior review on #678)
insert into public.callbacks (business_id, customer_id, reason, status, contact_number, summary, due_at, created_by, created_at)
select '0a100000-0000-0000-0000-0000000000a1', null, x, 'scheduled', '+15555550477', 'First unknown caller', now() + interval '1 hour', 'ai', now() - interval '1 hour'
  from unnest(array['requested', 'after_hours']) x;
select pg_temp.msg('unknown2', 'msg-match-call-1', '{"message": "Overwrite me too", "name": "Someone Else", "phone": "+15555550477"}');
select pg_temp.check(pg_temp.linked('unknown2') is null
                       and (select count(*) = 2 and bool_and(summary = 'First unknown caller' and call_id is null and customer_id is null)
                              from public.callbacks where business_id = '0a100000-0000-0000-0000-0000000000a1' and contact_number = '+15555550477'),
                     'a number nobody has: an earlier unknown caller''s callback keeps its words and call');
-- 17. a number two customers share: one review against each of them, so "Same person: merge" works with the right one;
--     merging closes the lead's other reviews (CodeAnt P2 on #678)
select pg_temp.check((select count(*) = 2 and count(distinct d.customer_id) = 2 and bool_and(d.customer_id in ('0a100000-0000-0000-0000-0000000000c3', '0a100000-0000-0000-0000-0000000000c4'))
                        from public.duplicate_reviews d where d.incoming ->> 'duplicate_customer_id' = pg_temp.linked('twin')::text and d.status = 'open'),
                     'a shared number gives one open review against each customer who has it');
select id as twin_review from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.linked('twin')::text
   and customer_id = '0a100000-0000-0000-0000-0000000000c4' \gset
select id as twin_other from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.linked('twin')::text
   and customer_id = '0a100000-0000-0000-0000-0000000000c3' \gset
select pg_temp.linked('twin') as twin_lead \gset
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"0a100000-0000-0000-0000-0000000000e1","role":"authenticated","aal":"aal2"}', true);
select public.zella_resolve_duplicate(:'twin_other', 'keep_separate');
reset role;
select pg_temp.check(exists (select 1 from public.crm_tasks where customer_id = :'twin_lead' and kind = 'duplicate_review' and status = 'open'),
                     'with one of the lead''s reviews still open, its task stays open');
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"0a100000-0000-0000-0000-0000000000e1","role":"authenticated","aal":"aal2"}', true);
select public.zella_resolve_duplicate(:'twin_review', 'merge');
reset role;
select pg_temp.check((select status = 'archived' and metadata ->> 'merged_into' = '0a100000-0000-0000-0000-0000000000c4' from public.customers where id = :'twin_lead')
                       and not exists (select 1 from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = :'twin_lead' and status = 'open'),
                     'merging with the chosen customer works and closes the lead''s other review');
rollback;
