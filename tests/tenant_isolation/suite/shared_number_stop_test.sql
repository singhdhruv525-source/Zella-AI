-- applies: sql/zella_shared_number_stop.sql
-- Owner decision D-178 (NN-8): a STOP to the shared texting number, routed for Business A, opts the sender out of texts
-- from A and from B (both texted them in the last 90 days), never from C (its text was 91 days ago). Only texts; no
-- signed-in member of any business can run the router or read its routing rows.
-- the sender number is changed only by a Zella Voice owner, with a reason (sql/zella_sender_setting_rules.sql): a fake one here
insert into auth.users (id, email, email_confirmed_at) values ('7e000000-0000-4000-8000-0000000000f1', 'zv-owner@example.com', now());
insert into auth.identities (id, user_id, provider, email, identity_data) values (gen_random_uuid(), '7e000000-0000-4000-8000-0000000000f1', 'email', 'zv-owner@example.com', '{"email":"zv-owner@example.com","email_verified":true}');
insert into public.platform_admins (user_id, role, is_active) values ('7e000000-0000-4000-8000-0000000000f1', 'zella_owner', true);
select public.zella_admin_sender_setting_save('7e000000-0000-4000-8000-0000000000f1', 'sms_from_number', '+15555550199', 'three business suite test number') is not null;
-- each business's earlier text went to its own customer with that number (an outgoing text must name its customer or
-- go to a member: sql/zella_dispatch_destination.sql, F-05)
insert into public.customers (id, business_id, first_name, phone)
select ('7e000000-0000-4000-8000-0000000009d' || b)::uuid, ('7e000000-0000-4000-8000-00000000000' || b)::uuid, 'Shared ' || b, '+15556680123'
  from unnest(array['a', 'b', 'c']) b;
insert into public.sms_messages (business_id, customer_id, direction, status, from_number, to_number, message_body, created_at)
select ('7e000000-0000-4000-8000-00000000000' || b)::uuid, ('7e000000-0000-4000-8000-0000000009d' || b)::uuid, 'outbound', 'sent', '+15555550199', '+15556680123', 'x', now() - d
  from (values ('a', interval '3 days'), ('b', interval '60 days'), ('c', interval '91 days')) v(b, d);
insert into public.automation_events (id, business_id, event_type, source, idempotency_key, payload) values
 ('7e000000-0000-4000-8000-0000000004ca', '7e000000-0000-4000-8000-00000000000a', 'message.received', 'telnyx', 'zti-suite-stop-a',
  '{"channel": "sms", "from": "+15556680123", "to": "+15555550199", "body": "STOP"}');
set local role authenticated;
select pg_temp.zti_as('7e000000-0000-4000-8000-0000000000a1');   -- A's owner
do $$ begin
  begin perform public.zella_route_inbound_sms_event('7e000000-0000-4000-8000-0000000004ca'); raise exception 'a member ran the router';
  exception when insufficient_privilege then null; end;
  begin perform public.zella_shared_number_stop('+15556680123', 'STOP'); raise exception 'a member ran the rule';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
set local role service_role;   -- the n8n Event Router: service key, no signed-in user
select set_config('request.jwt.claims', '{"role": "service_role"}', true) is not null;
select public.zella_route_inbound_sms_event('7e000000-0000-4000-8000-0000000004ca') is not null;
reset role;
do $$ declare got text; begin
  select string_agg(distinct b.name || ':' || c.purpose, ',') into got from public.contact_consents c join public.businesses b on b.id = c.business_id
   where c.phone_digits = '5556680123' and c.status = 'opted_out' and c.channel = 'sms';
  assert got = 'Business A:marketing,Business A:transactional,Business B:marketing,Business B:transactional', 'A and B opted out of texts, C not: ' || coalesce(got, '-');
  assert not exists (select 1 from public.contact_consents where phone_digits = '5556680123' and (channel <> 'sms' or business_id = '7e000000-0000-4000-8000-00000000000c')),
    'no other channel, nothing for C';
end $$;
set local role authenticated;
select pg_temp.zti_as('7e000000-0000-4000-8000-0000000000b1');   -- B's owner
do $$ begin
  begin perform 1 from public.inbound_sms_routes; raise exception 'a member read the routing rows';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select 'PASS D-178 shared number STOP: routed for A, opts out of texts from A and B (texted in 90 days), not C; members cannot run it or read its rows';
