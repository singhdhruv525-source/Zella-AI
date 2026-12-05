-- What zella_complete_reminder(uuid, boolean, text) does, case by case (test data only; rolled back at the end).
-- Printed the same before and after sql/zella_reminder_retry_wait.sql: the three argument version is unchanged.
begin;
insert into public.businesses (id, name) values ('d1290000-0000-0000-0000-000000000001', 'Test Reminder Waits');
insert into public.appointments (id, business_id, title, status, start_time, end_time)
  values ('d1290000-0000-0000-0000-0000000000a1', 'd1290000-0000-0000-0000-000000000001', 'Visit', 'confirmed', now() + interval '2 days', now() + interval '2 days 1 hour');
delete from public.appointment_reminders where appointment_id = 'd1290000-0000-0000-0000-0000000000a1';
insert into public.appointment_reminders (id, business_id, appointment_id, kind, channel, hours_before, due_at, status, attempts) values
  ('d1290000-0000-0000-0000-000000000011', 'd1290000-0000-0000-0000-000000000001', 'd1290000-0000-0000-0000-0000000000a1', 'reminder', 'email', 1, now(), 'sending', 1),
  ('d1290000-0000-0000-0000-000000000012', 'd1290000-0000-0000-0000-000000000001', 'd1290000-0000-0000-0000-0000000000a1', 'reminder', 'email', 2, now(), 'sending', 2),
  ('d1290000-0000-0000-0000-000000000013', 'd1290000-0000-0000-0000-000000000001', 'd1290000-0000-0000-0000-0000000000a1', 'reminder', 'email', 3, now(), 'sending', 1),
  ('d1290000-0000-0000-0000-000000000014', 'd1290000-0000-0000-0000-000000000001', 'd1290000-0000-0000-0000-0000000000a1', 'reminder', 'email', 4, now(), 'sent', 1);
select 'retry', public.zella_complete_reminder('d1290000-0000-0000-0000-000000000011', false, 'The email provider returned 500.');
select 'last', public.zella_complete_reminder('d1290000-0000-0000-0000-000000000012', false, repeat('x', 400));
select 'ok', public.zella_complete_reminder('d1290000-0000-0000-0000-000000000013', true);
select 'done already', public.zella_complete_reminder('d1290000-0000-0000-0000-000000000014', false, 'late');
select 'two args', public.zella_complete_reminder('d1290000-0000-0000-0000-000000000011', false);
select right(id::text, 2), status, round(extract(epoch from due_at - now()) / 60), length(error), left(error, 40), sent_at is not null
  from public.appointment_reminders where appointment_id = 'd1290000-0000-0000-0000-0000000000a1' order by id;
select 'alerts', count(*), min(kind), min(title) from public.staff_notifications where business_id = 'd1290000-0000-0000-0000-000000000001';
do $$ begin perform public.zella_complete_reminder('d1290000-0000-0000-0000-0000000000ff', false, 'x'); exception when others then raise notice 'unknown: %', sqlerrm; end $$;
rollback;
