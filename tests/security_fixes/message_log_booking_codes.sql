insert into public.businesses (id, name, timezone, is_active)
values ('b0000000-0000-0000-0000-000000000001', 'Booking logs test', 'UTC', true);
insert into public.customers (id, business_id, first_name)
values ('c0000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-000000000001', 'Pat');
insert into auth.users (id, email)
values ('a0000000-0000-0000-0000-000000000001', 'viewer@example.test');
insert into public.business_members (business_id, user_id, role, status)
values ('b0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000001', 'viewer', 'active');
insert into public.appointments (id, business_id, customer_id, title, start_time, end_time)
values ('d0000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-000000000001',
        'c0000000-0000-0000-0000-000000000001', 'Visit', now() + interval '2 days', now() + interval '2 days 1 hour');

select public.zella_confirmation_code_line('d0000000-0000-0000-0000-000000000001') as code_line \gset
select set_config('test.booking_code_line', :'code_line', false) is not null;
select set_config('request.jwt.claims', '{"sub":"a0000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', false) is not null;

-- Same payload through both existing logger RPCs, first before and then after apply.
prepare log_sms(text, text) as
  select public.zella_log_outbound_sms('b0000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-000000000001',
    '+15555550100', '', 'Visit booked.' || $2 || ' Reply STOP to opt out.', $1, 'dry_run');
prepare log_email(text, text) as
  select public.zella_log_outbound_email('b0000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-000000000001',
    'customer@example.test', '', 'Visit booked.' || $2, 'See you soon.' || $2, '<p>See you soon.' || $2 || '</p>', $1, 'dry_run');

set role service_role;
execute log_sms('booking:before', :'code_line');
execute log_email('booking:before', :'code_line');
reset role;

set role authenticated;
do $$ begin
  assert not exists (select from public.appointment_confirmation_codes), 'viewer cannot read original codes';
  assert exists (select from public.sms_messages where strpos(message_body, current_setting('test.booking_code_line')) > 0),
    'viewer could read the code in SMS history before the fix';
  assert exists (select from public.email_messages where strpos(body_text, current_setting('test.booking_code_line')) > 0
    and strpos(body_html, current_setting('test.booking_code_line')) > 0), 'viewer could read the code in both email bodies';
end $$;
reset role;

\ir ../../sql/zella_message_log_booking_codes.sql
\ir ../../sql/zella_message_log_booking_codes.sql

set role service_role;
execute log_sms('booking:after', :'code_line');
execute log_email('booking:after', :'code_line');
execute log_sms('booking:ordinary', ' No code in this message.');
-- Exercise the body update used by email retry and the SMS logger limit.
update public.email_messages set body_html = '<p>' || :'code_line' || '</p>'
where metadata ->> 'dedupe_key' = 'booking:after';
select public.zella_log_outbound_sms('b0000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-000000000001',
  '+15555550100', '', repeat('x', 1603 - length(:'code_line')) || :'code_line', 'booking:truncated', 'dry_run');
reset role;

set role authenticated;
do $$ begin
  assert (select count(*) from public.sms_messages where message_body = 'Visit booked. Your confirmation code is ******. Reply STOP to opt out.') = 2,
    'both existing and newly logged SMS are masked';
  assert (select count(*) from public.email_messages where subject = 'Visit booked. Your confirmation code is ******.'
    and body_text = 'See you soon. Your confirmation code is ******.' and body_html like '%Your confirmation code is ******.%') = 2,
    'both existing and newly logged email fields are masked, including a body rewrite';
  assert (select message_body = 'Visit booked. No code in this message. Reply STOP to opt out.' from public.sms_messages
          where metadata ->> 'dedupe_key' = 'booking:ordinary'), 'unrelated message unchanged';
  assert (select length(message_body) = 1600 and right(message_body, 4) = '****' from public.sms_messages
          where metadata ->> 'dedupe_key' = 'booking:truncated'), 'partial code masked within the logger limit';
  assert public.zella_customer_timeline('b0000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-000000000001')::text
    like '%Your confirmation code is ******.%', 'viewer still sees masked excerpts';
end $$;
reset role;

do $$ begin
  assert public.zella_confirmation_code_line('d0000000-0000-0000-0000-000000000001') = current_setting('test.booking_code_line'),
    'customer delivery source is unchanged';
end $$;

\ir ../../sql/rollback/zella_message_log_booking_codes_rollback.sql
\ir ../../sql/rollback/zella_message_log_booking_codes_rollback.sql
do $$ begin
  assert to_regprocedure('public.zella_mask_outbound_booking_code_trg()') is null, 'rollback removes storage triggers and helper';
  assert exists (select from public.sms_messages where message_body like '%Your confirmation code is ******.%'),
    'rollback does not re-expose historical codes';
end $$;
\echo PASS booking code history and rollback
