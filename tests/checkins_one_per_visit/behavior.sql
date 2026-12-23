-- At most one after-visit check-in per visit (owner decision PL7, 5 Dec 2026; COM-4). Fake values only (SEC-4).
-- Run inside one transaction on an isolated database; rolled back at the end, so it leaves nothing behind.
\set ON_ERROR_STOP on
begin;
insert into auth.users (id, email, email_confirmed_at) values
  ('c1000000-0000-0000-0000-000000000001', 'owner@checkins.test', now()),
  ('c1000000-0000-0000-0000-000000000002', 'owner-b@checkins.test', now());
insert into public.profiles (id) select id from auth.users where email like '%@checkins.test' on conflict do nothing;
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values
  ('c1000000-0000-0000-0000-000000000010', 'Check-ins A', 'UTC', true, 'active'),
  ('c1000000-0000-0000-0000-000000000020', 'Check-ins B', 'UTC', true, 'active');
insert into public.business_members (business_id, user_id, role, status) values
  ('c1000000-0000-0000-0000-000000000010', 'c1000000-0000-0000-0000-000000000001', 'owner', 'active'),
  ('c1000000-0000-0000-0000-000000000020', 'c1000000-0000-0000-0000-000000000002', 'owner', 'active');
insert into public.customers (id, business_id, first_name, phone) values
  ('c1000000-0000-0000-0000-000000000011', 'c1000000-0000-0000-0000-000000000010', 'Ana', '+15555550101');
insert into public.appointments (id, business_id, customer_id, title, start_time, end_time, status) values
  ('c1000000-0000-0000-0000-000000000012', 'c1000000-0000-0000-0000-000000000010', 'c1000000-0000-0000-0000-000000000011', 'Visit',
   now() - interval '4 days', now() - interval '4 days' + interval '1 hour', 'completed');

create function pg_temp.refused(p_sql text, p_code text) returns boolean language plpgsql as $$
begin
  execute p_sql;
  return false;
exception when others then
  return sqlerrm like p_code || '%';
end $$;

-- 1. the choice that allows more is gone: an owner can't save "after every visit" (all)
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"c1000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
do $$ begin
  assert pg_temp.refused($q$select public.zella_set_message_policy('c1000000-0000-0000-0000-000000000010', '{"after_visit":"all"}')$q$, 'BAD_POLICY'),
    'an owner can no longer choose a check-in after every visit (all)';
  assert (public.zella_set_message_policy('c1000000-0000-0000-0000-000000000010', '{"after_visit":"one"}') ->> 'after_visit') = 'one',
    'one check-in per visit is still accepted';
  assert pg_temp.refused($q$select public.zella_set_message_policy('c1000000-0000-0000-0000-000000000020', '{"after_visit":"one"}')$q$, 'NOT_ALLOWED'),
    'another business''s owner still can''t change this business''s policy (TEN-3)';
end $$;
select 'PASS an owner can no longer choose more than one check-in per visit; one is still accepted; other businesses refused';
reset role;

-- 2. a business that saved "all" before this change: the saved value is kept as it was (DB-5) and the ceiling wins
update public.businesses set setup_data = jsonb_set(coalesce(setup_data, '{}'::jsonb), '{message_policy}', '{"after_visit":"all","check_in_hours":12}')
 where id = 'c1000000-0000-0000-0000-000000000010';
do $$ begin
  assert public.zella_message_policy_for('c1000000-0000-0000-0000-000000000010') ->> 'after_visit' = 'one',
    'the business''s policy reads one check-in per visit even with "all" saved';
  assert (select setup_data -> 'message_policy' ->> 'after_visit' from public.businesses where id = 'c1000000-0000-0000-0000-000000000010') = 'all',
    'the saved value itself is not rewritten';
end $$;
select 'PASS a saved "all" is kept as it was and the policy reads one check-in per visit';

-- 3. one visit, two check-ins: the second is held back with its reason, even with "all" saved and outside the window
insert into public.followup_tasks (id, business_id, customer_id, appointment_id, kind, channel, due_at, created_at)
values ('c1000000-0000-0000-0000-000000000031', 'c1000000-0000-0000-0000-000000000010', 'c1000000-0000-0000-0000-000000000011',
        'c1000000-0000-0000-0000-000000000012', 'feedback_request', 'sms', now() - interval '3 days', now() - interval '3 days');
update public.followup_tasks set status = 'done' where id = 'c1000000-0000-0000-0000-000000000031';
insert into public.followup_tasks (id, business_id, customer_id, appointment_id, kind, channel, due_at)
values ('c1000000-0000-0000-0000-000000000032', 'c1000000-0000-0000-0000-000000000010', 'c1000000-0000-0000-0000-000000000011',
        'c1000000-0000-0000-0000-000000000012', 'post_appointment_follow_up', 'sms', now());
do $$ begin
  assert (select status from public.followup_tasks where id = 'c1000000-0000-0000-0000-000000000031') = 'done', 'the first check-in went';
  assert (select status || '/' || outcome || '/' || outcome_notes from public.followup_tasks where id = 'c1000000-0000-0000-0000-000000000032')
         = 'skipped/policy/They already had a check in after their visit.',
    'a second check-in for the same visit is skipped with its reason (AUT-4), even 3 days later and with "all" saved';
end $$;
select 'PASS a second check-in for the same visit is skipped with its reason, outside the window and with "all" saved';

-- 4. a check-in for a different visit later on still goes (one per visit, not one ever)
insert into public.appointments (id, business_id, customer_id, title, start_time, end_time, status) values
  ('c1000000-0000-0000-0000-000000000013', 'c1000000-0000-0000-0000-000000000010', 'c1000000-0000-0000-0000-000000000011', 'Visit',
   now() - interval '2 hours', now() - interval '1 hour', 'completed');
insert into public.followup_tasks (id, business_id, customer_id, appointment_id, kind, channel, due_at)
values ('c1000000-0000-0000-0000-000000000033', 'c1000000-0000-0000-0000-000000000010', 'c1000000-0000-0000-0000-000000000011',
        'c1000000-0000-0000-0000-000000000013', 'feedback_request', 'sms', now());
do $$ begin
  assert (select status from public.followup_tasks where id = 'c1000000-0000-0000-0000-000000000033') = 'pending',
    'the next visit''s check-in still goes';
end $$;
select 'PASS a later visit gets its own check-in';

-- 5. a message that is not a check-in for the visit is never held back by this (a reminder, a confirmation)
insert into public.followup_tasks (id, business_id, customer_id, appointment_id, kind, channel, due_at)
values ('c1000000-0000-0000-0000-000000000034', 'c1000000-0000-0000-0000-000000000010', 'c1000000-0000-0000-0000-000000000011',
        'c1000000-0000-0000-0000-000000000012', 'reschedule_confirmation', 'sms', now());
do $$ begin
  assert (select status from public.followup_tasks where id = 'c1000000-0000-0000-0000-000000000034') = 'pending', 'other messages are untouched';
end $$;
select 'PASS messages that are not check-ins are untouched';

-- 6. a task that is not a check-in (on the same visit, just now) never holds a check-in back: only check-ins count
insert into public.appointments (id, business_id, customer_id, title, start_time, end_time, status) values
  ('c1000000-0000-0000-0000-000000000014', 'c1000000-0000-0000-0000-000000000010', 'c1000000-0000-0000-0000-000000000011', 'Visit',
   now() - interval '2 hours', now() - interval '1 hour', 'completed');
delete from public.followup_tasks where business_id = 'c1000000-0000-0000-0000-000000000010' and id <> 'c1000000-0000-0000-0000-000000000035';
insert into public.followup_tasks (id, business_id, customer_id, appointment_id, kind, channel, due_at)
values ('c1000000-0000-0000-0000-000000000035', 'c1000000-0000-0000-0000-000000000010', 'c1000000-0000-0000-0000-000000000011',
        'c1000000-0000-0000-0000-000000000014', 'reschedule_confirmation', 'sms', now());
insert into public.followup_tasks (id, business_id, customer_id, appointment_id, kind, channel, due_at)
values ('c1000000-0000-0000-0000-000000000036', 'c1000000-0000-0000-0000-000000000010', 'c1000000-0000-0000-0000-000000000011',
        'c1000000-0000-0000-0000-000000000014', 'feedback_request', 'sms', now());
do $$ begin
  assert (select status from public.followup_tasks where id = 'c1000000-0000-0000-0000-000000000036') = 'pending',
    'a check-in was held back by a task that is not a check-in';
end $$;
select 'PASS a task that is not a check-in, on the same visit, never holds a check-in back';

-- 7. the industry "after a visit" automation queues its check-in with the visit it is about (CodeAnt P1 on #285): a
-- later check-in for that same visit is held back even outside the window. A booking of another business (TEN-5) or
-- of another customer is never taken as the visit: that check-in is queued with no visit.
insert into public.customers (id, business_id, first_name, phone) values
  ('c1000000-0000-0000-0000-000000000015', 'c1000000-0000-0000-0000-000000000010', 'Cy', '+15555550103'),
  ('c1000000-0000-0000-0000-000000000025', 'c1000000-0000-0000-0000-000000000020', 'Di', '+15555550104');
insert into public.appointments (id, business_id, customer_id, title, start_time, end_time, status) values
  ('c1000000-0000-0000-0000-000000000016', 'c1000000-0000-0000-0000-000000000010', 'c1000000-0000-0000-0000-000000000015', 'Visit',
   now() - interval '4 days', now() - interval '4 days' + interval '1 hour', 'completed');
select public.zella_industry_act('c1000000-0000-0000-0000-000000000010', '{"message":"Thanks for {title}."}',
  'c1000000-0000-0000-0000-000000000015', 'c1000000-0000-0000-0000-000000000016', 'your visit', 'completed', null);
select public.zella_industry_act('c1000000-0000-0000-0000-000000000020', '{"message":"Thanks for {title}."}',
  'c1000000-0000-0000-0000-000000000025', 'c1000000-0000-0000-0000-000000000016', 'your visit', 'completed', null);
insert into public.customers (id, business_id, first_name, phone) values
  ('c1000000-0000-0000-0000-000000000017', 'c1000000-0000-0000-0000-000000000010', 'Ed', '+15555550105');
select public.zella_industry_act('c1000000-0000-0000-0000-000000000010', '{"message":"Thanks for {title}."}',
  'c1000000-0000-0000-0000-000000000017', 'c1000000-0000-0000-0000-000000000016', 'your visit', 'completed', null);
do $$ begin
  assert (select appointment_id from public.followup_tasks where customer_id = 'c1000000-0000-0000-0000-000000000015'
           and kind = 'record_status_update') = 'c1000000-0000-0000-0000-000000000016',
    'the automation''s check-in names the visit it is about';
  assert (select count(*) from public.followup_tasks where customer_id = 'c1000000-0000-0000-0000-000000000025'
           and kind = 'record_status_update' and appointment_id is null) = 1,
    'another business''s booking is never taken as the visit (TEN-5)';
  assert (select count(*) from public.followup_tasks where customer_id = 'c1000000-0000-0000-0000-000000000017'
           and kind = 'record_status_update' and appointment_id is null) = 1,
    'another customer''s booking is never taken as this customer''s visit';
end $$;
update public.followup_tasks set status = 'done', created_at = now() - interval '3 days'
 where customer_id = 'c1000000-0000-0000-0000-000000000015' and kind = 'record_status_update';
insert into public.followup_tasks (id, business_id, customer_id, appointment_id, kind, channel, due_at)
values ('c1000000-0000-0000-0000-000000000037', 'c1000000-0000-0000-0000-000000000010', 'c1000000-0000-0000-0000-000000000015',
        'c1000000-0000-0000-0000-000000000016', 'feedback_request', 'sms', now());
do $$ begin
  assert (select status || '/' || outcome from public.followup_tasks where id = 'c1000000-0000-0000-0000-000000000037') = 'skipped/policy',
    'a second check-in for a visit the automation already checked in on is held back, outside the window';
end $$;
select 'PASS the automation''s check-in names its visit, so a later check-in for that visit is held back; another business''s booking is never the visit';

-- 8. the same automation in draft mode (CodeAnt P1 on #285): a person approves the draft, and the message it queues is
-- that visit's check-in, so it is held back when the visit already had one
insert into public.customers (id, business_id, first_name, phone) values
  ('c1000000-0000-0000-0000-000000000018', 'c1000000-0000-0000-0000-000000000010', 'Flo', '+15555550106');
insert into public.appointments (id, business_id, customer_id, title, start_time, end_time, status) values
  ('c1000000-0000-0000-0000-000000000019', 'c1000000-0000-0000-0000-000000000010', 'c1000000-0000-0000-0000-000000000018', 'Visit',
   now() - interval '4 days', now() - interval '4 days' + interval '1 hour', 'completed');
insert into public.followup_tasks (id, business_id, customer_id, appointment_id, kind, channel, due_at, created_at)
values ('c1000000-0000-0000-0000-000000000038', 'c1000000-0000-0000-0000-000000000010', 'c1000000-0000-0000-0000-000000000018',
        'c1000000-0000-0000-0000-000000000019', 'feedback_request', 'sms', now() - interval '3 days', now() - interval '3 days');
update public.followup_tasks set status = 'done' where id = 'c1000000-0000-0000-0000-000000000038';
select public.zella_industry_act('c1000000-0000-0000-0000-000000000010', '{"message":"Thanks for {title}.","mode":"draft"}',
  'c1000000-0000-0000-0000-000000000018', 'c1000000-0000-0000-0000-000000000019', 'your visit', 'completed', null);
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"c1000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select public.zella_decide_draft((select id from public.message_drafts where customer_id = 'c1000000-0000-0000-0000-000000000018'), true, null);
reset role;
do $$ begin
  assert (select appointment_id || '/' || status || '/' || outcome from public.followup_tasks
           where customer_id = 'c1000000-0000-0000-0000-000000000018' and kind = 'record_status_update')
         = 'c1000000-0000-0000-0000-000000000019/skipped/policy',
    'an approved after-visit draft is that visit''s check-in, held back when the visit already had one';
end $$;
select 'PASS an approved after-visit draft names its visit and is held back when the visit already had a check-in';

-- 9. a failed check-in retried by Zella Voice (CodeAnt P1 on #285): when the visit has had another check-in since, the
-- retry is refused and nothing changes
insert into public.appointments (id, business_id, customer_id, title, start_time, end_time, status) values
  ('c1000000-0000-0000-0000-00000000001a', 'c1000000-0000-0000-0000-000000000010', 'c1000000-0000-0000-0000-000000000018', 'Visit',
   now() - interval '2 hours', now() - interval '1 hour', 'completed');
insert into public.followup_tasks (id, business_id, customer_id, appointment_id, kind, channel, due_at)
values ('c1000000-0000-0000-0000-000000000039', 'c1000000-0000-0000-0000-000000000010', 'c1000000-0000-0000-0000-000000000018',
        'c1000000-0000-0000-0000-00000000001a', 'feedback_request', 'sms', now());
update public.followup_tasks set status = 'failed' where id = 'c1000000-0000-0000-0000-000000000039';
insert into public.followup_tasks (id, business_id, customer_id, appointment_id, kind, channel, due_at)
values ('c1000000-0000-0000-0000-00000000003a', 'c1000000-0000-0000-0000-000000000010', 'c1000000-0000-0000-0000-000000000018',
        'c1000000-0000-0000-0000-00000000001a', 'post_appointment_follow_up', 'sms', now());
do $$ begin
  assert (select status from public.followup_tasks where id = 'c1000000-0000-0000-0000-00000000003a') = 'pending', 'the next check-in went (the failed one counts for nothing)';
  assert pg_temp.refused($q$update public.followup_tasks set status = 'pending' where id = 'c1000000-0000-0000-0000-000000000039'$q$, 'NOT_RETRYABLE'),
    'a failed check-in can''t be put back when the visit had another check-in since';
  assert (select status from public.followup_tasks where id = 'c1000000-0000-0000-0000-000000000039') = 'failed', 'the refused retry changed nothing';
  update public.followup_tasks set status = 'pending' where id = 'c1000000-0000-0000-0000-000000000038' and false;   -- no-op
end $$;
select 'PASS a failed check-in can''t be retried once the visit had another check-in';

-- 10. an approved draft that asks for a review stays a review request (CodeAnt P2 on #285): its text carries the
-- business's review link, so it is marked review, as the automation marks it outside draft mode, and the visit's one
-- check-in never holds it back (the visit above already had its check-in)
update public.businesses set setup_data = jsonb_set(setup_data, '{review_link}', '"https://reviews.example/checkins-a"')
 where id = 'c1000000-0000-0000-0000-000000000010';
select public.zella_industry_act('c1000000-0000-0000-0000-000000000010', '{"message":"Tell us how it went: {review_link}","mode":"draft"}',
  'c1000000-0000-0000-0000-000000000018', 'c1000000-0000-0000-0000-000000000019', 'your visit', 'completed', null);
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"c1000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select public.zella_decide_draft((select id from public.message_drafts where customer_id = 'c1000000-0000-0000-0000-000000000018'
                                   and status = 'pending' and body like '%reviews.example%'), true, null);
reset role;
do $$ begin
  assert (select appointment_id || '/' || status || '/' || (vars ->> 'review') from public.followup_tasks
           where customer_id = 'c1000000-0000-0000-0000-000000000018' and kind = 'record_status_update' and vars ->> 'status_line' like '%reviews.example%')
         = 'c1000000-0000-0000-0000-000000000019/pending/true',
    'an approved review-request draft is marked review and is not held back by the visit''s check-in';
end $$;
select 'PASS an approved draft asking for a review stays a review request and is never counted as the visit''s check-in';

-- 11. a draft about something other than a visit (its entity is not a booking) whose text carries the review link is a
-- review request too, so with review requests off it is skipped when approved, as the automation's own message is
-- (backend review of #285: before this file such a draft went as a plain status update, whatever review_request said)
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"c1000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select public.zella_set_message_policy('c1000000-0000-0000-0000-000000000010', '{"review_request":"off"}');
reset role;
select public.zella_industry_act('c1000000-0000-0000-0000-000000000010', '{"message":"Your order is ready. Rate us: {review_link}","mode":"draft"}',
  'c1000000-0000-0000-0000-000000000018', 'c1000000-0000-0000-0000-000000000018', 'your order', 'completed', null);
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"c1000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select public.zella_decide_draft((select id from public.message_drafts where customer_id = 'c1000000-0000-0000-0000-000000000018'
                                   and status = 'pending' and body like '%order is ready%'), true, null);
reset role;
do $$ begin
  assert (select coalesce(appointment_id::text, 'none') || '/' || status || '/' || outcome || '/' || (vars ->> 'review') || '/' || outcome_notes
            from public.followup_tasks
           where customer_id = 'c1000000-0000-0000-0000-000000000018' and kind = 'record_status_update' and vars ->> 'status_line' like '%order is ready%')
         = 'none/skipped/policy/true/Review requests are off for this business.',
    'an approved non-visit draft carrying the review link is skipped while review requests are off';
end $$;
select 'PASS an approved non-visit draft carrying the review link is skipped while review requests are off';
-- 12. the review link changed while a review-request draft waited (CodeAnt nitpicks on #285): the draft's text carries
-- the old link, but it was made as a review request, so it stays one when approved, and with review requests off it is
-- skipped, never sent as a plain update. 13. the same with the link removed
select public.zella_industry_act('c1000000-0000-0000-0000-000000000010', '{"message":"Your repair is done. Rate us: {review_link}","mode":"draft"}',
  'c1000000-0000-0000-0000-000000000018', 'c1000000-0000-0000-0000-000000000018', 'your repair', 'completed', null);
select public.zella_industry_act('c1000000-0000-0000-0000-000000000010', '{"message":"Your quote is done. Rate us: {review_link}","mode":"draft"}',
  'c1000000-0000-0000-0000-000000000018', 'c1000000-0000-0000-0000-000000000018', 'your quote', 'completed', null);
update public.businesses set setup_data = jsonb_set(setup_data, '{review_link}', '"https://reviews.example/checkins-a-new"')
 where id = 'c1000000-0000-0000-0000-000000000010';
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"c1000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select public.zella_decide_draft((select id from public.message_drafts where customer_id = 'c1000000-0000-0000-0000-000000000018'
                                   and status = 'pending' and body like '%repair is done%'), true, null);
reset role;
update public.businesses set setup_data = setup_data - 'review_link' where id = 'c1000000-0000-0000-0000-000000000010';
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"c1000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select public.zella_decide_draft((select id from public.message_drafts where customer_id = 'c1000000-0000-0000-0000-000000000018'
                                   and status = 'pending' and body like '%quote is done%'), true, null);
reset role;
do $$ begin
  assert (select status || '/' || outcome || '/' || (vars ->> 'review') from public.followup_tasks
           where customer_id = 'c1000000-0000-0000-0000-000000000018' and kind = 'record_status_update' and vars ->> 'status_line' like '%repair is done%')
         = 'skipped/policy/true',
    'a review-request draft approved after the review link changed is still a review request (skipped while they are off)';
  assert (select status || '/' || outcome || '/' || (vars ->> 'review') from public.followup_tasks
           where customer_id = 'c1000000-0000-0000-0000-000000000018' and kind = 'record_status_update' and vars ->> 'status_line' like '%quote is done%')
         = 'skipped/policy/true',
    'a review-request draft approved after the review link was removed is still a review request (skipped while they are off)';
end $$;
select 'PASS a review-request draft stays one when the review link changes or is removed before it is approved';

-- 14. a work order's "service completed" check-in names the booking linked to the work order (CodeAnt on #285): a
-- later check-in for that booking is held back, even after the customer window (check_in_hours) has passed
insert into public.customers (id, business_id, first_name, phone) values
  ('c1000000-0000-0000-0000-000000000041', 'c1000000-0000-0000-0000-000000000010', 'Wo', '+15555550141');
insert into public.crm_record_types (business_id, key, singular, plural, statuses) values
  ('c1000000-0000-0000-0000-000000000010', 'work_orders', 'Work order', 'Work orders', '["open", "completed"]');
insert into public.crm_records (id, business_id, type_key, title, status, customer_id) values
  ('c1000000-0000-0000-0000-000000000042', 'c1000000-0000-0000-0000-000000000010', 'work_orders', 'Boiler service', 'open', 'c1000000-0000-0000-0000-000000000041');
insert into public.appointments (id, business_id, customer_id, title, start_time, end_time, status) values
  ('c1000000-0000-0000-0000-000000000043', 'c1000000-0000-0000-0000-000000000010', 'c1000000-0000-0000-0000-000000000041', 'Boiler visit',
   now() - interval '9 days', now() - interval '9 days' + interval '1 hour', 'completed');
-- the booking is for the work order (appointments.record_id, set directly: zella_set_appointment_record's checks are
-- not what is tested here)
alter table public.appointments disable trigger user;
update public.appointments set record_id = 'c1000000-0000-0000-0000-000000000042' where id = 'c1000000-0000-0000-0000-000000000043';
alter table public.appointments enable trigger user;
update public.crm_records set status = 'completed' where id = 'c1000000-0000-0000-0000-000000000042';
do $$ begin
  assert (select appointment_id from public.followup_tasks where customer_id = 'c1000000-0000-0000-0000-000000000041' and kind = 'service_completed')
         = 'c1000000-0000-0000-0000-000000000043',
    'the work order''s service completed check-in names the booking linked to the work order';
end $$;
-- the customer window has passed since (it was queued 8 days ago)
update public.followup_tasks set created_at = now() - interval '8 days', status = 'done'
 where customer_id = 'c1000000-0000-0000-0000-000000000041' and kind = 'service_completed';
insert into public.followup_tasks (id, business_id, customer_id, appointment_id, kind, channel, due_at)
values ('c1000000-0000-0000-0000-000000000044', 'c1000000-0000-0000-0000-000000000010', 'c1000000-0000-0000-0000-000000000041',
        'c1000000-0000-0000-0000-000000000043', 'feedback_request', 'sms', now());
do $$ begin
  assert (select status || '/' || outcome from public.followup_tasks where id = 'c1000000-0000-0000-0000-000000000044') = 'skipped/policy',
    'a later check-in for the work order''s booking is held back once the service completed check-in went';
end $$;
select 'PASS a work order''s service completed check-in names its booking, and that booking gets no second check-in';

-- 15. Zella Voice's admin retry check says no when the visit has had another check-in since (CodeAnt nitpick on #285):
-- the screen doesn't offer Retry that the database would then refuse (section 9's failed check-in, 039)
insert into public.sms_messages (id, business_id, direction, status, customer_id, to_number, metadata)
  select 'c1000000-0000-0000-0000-000000000045', t.business_id, 'outbound', 'failed', t.customer_id, c.phone, jsonb_build_object('task_id', t.id)
    from public.followup_tasks t join public.customers c on c.id = t.customer_id where t.id = 'c1000000-0000-0000-0000-000000000039';
do $$ declare r jsonb := public.zella_admin_message_retry_check('sms', 'c1000000-0000-0000-0000-000000000045'); begin
  assert r ->> 'ok' = 'false' and r ->> 'why' = 'They already had a check in after their visit.',
    'the retry check refuses a failed check-in whose visit had another check-in since: ' || r::text;
end $$;
update public.followup_tasks set status = 'cancelled' where id = 'c1000000-0000-0000-0000-00000000003a';
do $$ declare r jsonb := public.zella_admin_message_retry_check('sms', 'c1000000-0000-0000-0000-000000000045'); begin
  assert r ->> 'ok' = 'true', 'with the other check-in cancelled, the failed one can be retried: ' || r::text;
end $$;
select 'PASS the admin retry check refuses a failed check-in whose visit had another check-in since, and allows it otherwise';
rollback;
