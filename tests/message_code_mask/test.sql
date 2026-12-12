-- sql/zella_message_code_mask.sql: booking codes are masked when message history is read; stored rows never change.
-- Two businesses (TEN-7) and every member role. Test rows only; everything is rolled back.
\set ON_ERROR_STOP on
begin;
insert into auth.users (id, email, invited_at) values
  ('e1000000-0000-0000-0000-0000000000a1', 'owner-a@example.com', now()), ('e1000000-0000-0000-0000-0000000000a2', 'staff-a@example.com', now()),
  ('e1000000-0000-0000-0000-0000000000a3', 'viewer-a@example.com', now()), ('e1000000-0000-0000-0000-0000000000b1', 'owner-b@example.com', now()),
  ('e1000000-0000-0000-0000-0000000000f1', 'zv-owner@example.com', now()),
  ('e1000000-0000-0000-0000-0000000000a4', 'mfa-staff-a@example.com', now()), ('e1000000-0000-0000-0000-0000000000a5', 'suspended-a@example.com', now());
insert into public.platform_admins (user_id, role) values ('e1000000-0000-0000-0000-0000000000f1', 'zella_owner');
insert into public.businesses (id, name) values ('e2000000-0000-0000-0000-00000000000a', 'Codes A'), ('e2000000-0000-0000-0000-00000000000b', 'Codes B');
insert into public.business_members (business_id, user_id, role, status) values
  ('e2000000-0000-0000-0000-00000000000a', 'e1000000-0000-0000-0000-0000000000a1', 'owner', 'active'),
  ('e2000000-0000-0000-0000-00000000000a', 'e1000000-0000-0000-0000-0000000000a2', 'staff', 'active'),
  ('e2000000-0000-0000-0000-00000000000a', 'e1000000-0000-0000-0000-0000000000a3', 'viewer', 'active'),
  ('e2000000-0000-0000-0000-00000000000b', 'e1000000-0000-0000-0000-0000000000b1', 'owner', 'active'),
  -- a staff member with an authenticator (needs a code each session) and a suspended one
  ('e2000000-0000-0000-0000-00000000000a', 'e1000000-0000-0000-0000-0000000000a4', 'staff', 'active'),
  ('e2000000-0000-0000-0000-00000000000a', 'e1000000-0000-0000-0000-0000000000a5', 'staff', 'suspended');
insert into auth.mfa_factors (id, user_id, factor_type, status) values (gen_random_uuid(), 'e1000000-0000-0000-0000-0000000000a4', 'totp', 'verified');
-- each outgoing row goes to its own customer's number or address (the dispatch destination rule, applied 8 Dec 2026)
insert into public.customers (id, business_id, first_name, phone, email) values
  ('e3000000-0000-0000-0000-00000000000a', 'e2000000-0000-0000-0000-00000000000a', 'Ana', '+15550100201', 'ana@example.com'),
  ('e3000000-0000-0000-0000-00000000000b', 'e2000000-0000-0000-0000-00000000000b', 'Ben', '+15550100202', 'ben@example.com');
insert into public.sms_messages (id, business_id, customer_id, direction, status, to_number, message_body, metadata) values
  ('e4000000-0000-0000-0000-0000000000a1', 'e2000000-0000-0000-0000-00000000000a', 'e3000000-0000-0000-0000-00000000000a', 'outbound', 'sent', '+15550100201',
   'See you Friday at 3. Your confirmation code is K7Q2MP. Reply STOP to stop.', '{"body": "Your confirmation code is K7Q2MP.", "dedupe_key": "zt-1"}'),
  ('e4000000-0000-0000-0000-0000000000a2', 'e2000000-0000-0000-0000-00000000000a', 'e3000000-0000-0000-0000-00000000000a', 'inbound', 'received', null,
   'Thanks, see you then', '{}'),
  ('e4000000-0000-0000-0000-0000000000b1', 'e2000000-0000-0000-0000-00000000000b', 'e3000000-0000-0000-0000-00000000000b', 'outbound', 'sent', '+15550100202',
   'Booked. Your confirmation code is ZX9W4H.', '{}');
insert into public.email_messages (id, business_id, customer_id, direction, status, to_email, subject, body_text, body_html) values
  ('e5000000-0000-0000-0000-0000000000a1', 'e2000000-0000-0000-0000-00000000000a', 'e3000000-0000-0000-0000-00000000000a', 'outbound', 'sent', 'ana@example.com',
   'Your booking', 'Friday at 3. Your confirmation code is K7Q2MP.', '<p>Friday at 3. Your confirmation code is K7Q2MP.</p>');
create temp table raw_before as select 's' k, md5(row(s.*)::text) h from public.sms_messages s where id::text like 'e4%' union all
  select 'e', md5(row(e.*)::text) from public.email_messages e where id::text like 'e5%';

create function pg_temp.as_user(p uuid, p_aal text default 'aal2') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated', 'aal', p_aal)::text, true) $$;

set local role authenticated;
do $$
declare u uuid; r text; j jsonb;
begin
  -- every role of A reads A's history masked, and only A's
  foreach u in array array['e1000000-0000-0000-0000-0000000000a1', 'e1000000-0000-0000-0000-0000000000a2', 'e1000000-0000-0000-0000-0000000000a3']::uuid[] loop
    perform pg_temp.as_user(u);
    select string_agg(message_body, ' | ' order by direction desc) into r from public.sms_message_log where id::text like 'e4%';
    assert r = 'See you Friday at 3. Your confirmation code is ••••••. Reply STOP to stop. | Thanks, see you then', 'sms for ' || u || ': ' || coalesce(r, 'none');
    assert not exists (select 1 from public.sms_message_log where metadata ? 'body'), 'a body copy in metadata for ' || u;
    assert (select metadata ->> 'dedupe_key' from public.sms_message_log where id = 'e4000000-0000-0000-0000-0000000000a1') = 'zt-1', 'other metadata lost';
    select body_text || ' | ' || body_html into r from public.email_message_log where id = 'e5000000-0000-0000-0000-0000000000a1';
    assert r = 'Friday at 3. Your confirmation code is ••••••. | <p>Friday at 3. Your confirmation code is ••••••.</p>', 'email for ' || u || ': ' || coalesce(r, 'none');
  end loop;

  -- a member who needs a code but signed in without one, and a suspended member, get none of A's rows from either view
  perform pg_temp.as_user('e1000000-0000-0000-0000-0000000000a4', 'aal1');
  assert not exists (select 1 from public.sms_message_log where id::text like 'e4%'), 'sms rows without the code (aal1)';
  assert not exists (select 1 from public.email_message_log where id::text like 'e5%'), 'email rows without the code (aal1)';
  perform pg_temp.as_user('e1000000-0000-0000-0000-0000000000a4', 'aal2');
  assert (select count(*) from public.sms_message_log where id::text like 'e4%') = 2, 'the same member with the code sees A''s texts';
  assert (select count(*) from public.email_message_log where id::text like 'e5%') = 1, 'the same member with the code sees A''s email';
  perform pg_temp.as_user('e1000000-0000-0000-0000-0000000000a5');
  assert not exists (select 1 from public.sms_message_log where id::text like 'e4%'), 'a suspended member read texts';
  assert not exists (select 1 from public.email_message_log where id::text like 'e5%'), 'a suspended member read email';

  -- another business's owner sees only B's rows (masked), never A's
  perform pg_temp.as_user('e1000000-0000-0000-0000-0000000000b1');
  assert (select string_agg(message_body, ',') from public.sms_message_log where id::text like 'e4%') = 'Booked. Your confirmation code is ••••••.', 'B''s view';
  assert not exists (select 1 from public.email_message_log where id = 'e5000000-0000-0000-0000-0000000000a1'), 'B read A''s email';

  -- the customer timeline and the customer export are masked too
  perform pg_temp.as_user('e1000000-0000-0000-0000-0000000000a1');
  j := public.zella_customer_timeline('e2000000-0000-0000-0000-00000000000a', 'e3000000-0000-0000-0000-00000000000a', 50);
  assert j::text like '%code is ••••••%' and j::text not like '%K7Q2MP%', 'timeline: ' || j::text;
  j := public.zella_export_customer_data('e2000000-0000-0000-0000-00000000000a', 'e3000000-0000-0000-0000-00000000000a');
  assert j::text like '%code is ••••••%' and j::text not like '%K7Q2MP%', 'export';
  -- B's owner can't use A's timeline
  perform pg_temp.as_user('e1000000-0000-0000-0000-0000000000b1');
  begin
    perform public.zella_customer_timeline('e2000000-0000-0000-0000-00000000000a', 'e3000000-0000-0000-0000-00000000000a', 50);
    raise exception 'B read A''s timeline';
  exception when raise_exception then if sqlerrm <> 'NOT_ALLOWED' then raise; end if;
  end;

  -- a Zella Voice admin reading the message with its content sees it masked
  perform pg_temp.as_user('e1000000-0000-0000-0000-0000000000f1');
  j := public.zella_admin_message_detail('sms', 'e4000000-0000-0000-0000-0000000000a1', true);
  assert j #>> '{content,body}' like '%code is ••••••%', 'admin sms: ' || coalesce(j::text, 'null');
  j := public.zella_admin_message_detail('email', 'e5000000-0000-0000-0000-0000000000a1', true);
  assert j::text not like '%K7Q2MP%', 'admin email: ' || j::text;
end $$;
reset role;
do $$ begin
  -- the stored rows never changed
  assert (select count(*) from raw_before b join lateral (select md5(row(s.*)::text) h from public.sms_messages s where id::text like 'e4%'
            union all select md5(row(e.*)::text) from public.email_messages e where id::text like 'e5%') n on n.h = b.h) = 4, 'a stored row changed';
  assert (select message_body from public.sms_messages where id = 'e4000000-0000-0000-0000-0000000000a1') like '%K7Q2MP%', 'the stored message lost its code';
end $$;
-- anonymous callers can't read the views
set local role anon;
do $$ begin
  begin perform 1 from public.sms_message_log; raise exception 'anon read the view'; exception when insufficient_privilege then null; end;
end $$;
reset role;
select 'PASS message history: codes masked for every role and reader, other business unaffected, stored rows unchanged';
rollback;
