-- Zella Voice: nothing new is attached to an erased customer's conversation (owner decision D-232: late details for an
-- erased customer are thrown away; D-139, PRV-5). Isolated build of production's schema only (QA-1); fake values
-- (SEC-4); rolled back at the end. After the erasure, a message added to the customer's existing conversation (a staff
-- reply through zella_meta_staff_reply, a plain insert as the app or a workflow makes, an inbound one) and a Meta reply
-- queued for it are refused with CUSTOMER_ERASED, and nothing is written. Another customer's conversation in the same
-- business still takes messages and replies (TEN-7). Raises TEST_FAIL on the first problem.
begin;
do $$
declare biz uuid; owner uuid; target uuid; other uuid; conv uuid; conv2 uuid; e text; n integer;
begin
  insert into public.businesses (name, industry_id, is_active) select 'Late writes test', id, true from public.industries limit 1 returning id into biz;
  insert into auth.users (id, email, email_confirmed_at) values (gen_random_uuid(), 'late-owner-' || gen_random_uuid() || '@example.com', now()) returning id into owner;
  insert into public.business_members (business_id, user_id, role, status) values (biz, owner, 'owner', 'active');
  insert into public.customers (business_id, first_name, phone) values (biz, 'LATESECRET', '+15555550170') returning id into target;
  insert into public.customers (business_id, first_name, phone) values (biz, 'Neighbour', '+15555550171') returning id into other;
  insert into public.conversations (business_id, customer_id, channel, last_inbound_at) values (biz, target, 'messenger', now()) returning id into conv;
  insert into public.conversations (business_id, customer_id, channel, last_inbound_at) values (biz, other, 'messenger', now()) returning id into conv2;
  insert into public.conversation_messages (conversation_id, business_id, sender_type, content) values (conv, biz, 'customer', 'LATESECRET before');

  perform set_config('request.jwt.claims', json_build_object('sub', owner, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  perform public.zella_erase_customer(biz, target);
  perform set_config('request.jwt.claims', '', true);

  -- a message added to the erased customer's conversation afterwards
  begin
    insert into public.conversation_messages (conversation_id, business_id, sender_type, content) values (conv, biz, 'customer', 'LATESECRET after');
    e := 'written';
  exception when others then e := sqlerrm;
  end;
  if e is distinct from 'CUSTOMER_ERASED' then raise exception 'TEST_FAIL a late message: %', e; end if;
  -- a Meta reply queued for it
  begin
    insert into public.meta_outbox (business_id, page_id, channel, kind, recipient, text_body, conversation_id)
      values (biz, '123456789', 'messenger', 'message', 'LATESECRET-psid', 'LATESECRET late reply', conv);
    e := 'written';
  exception when others then e := sqlerrm;
  end;
  if e is distinct from 'CUSTOMER_ERASED' then raise exception 'TEST_FAIL a late Meta reply: %', e; end if;
  select count(*) into n from public.conversation_messages where conversation_id = conv and content like 'LATESECRET%';
  if n <> 0 then raise exception 'TEST_FAIL % message(s) of the erased customer hold the marker', n; end if;
  select count(*) into n from public.meta_outbox where conversation_id = conv;
  if n <> 0 then raise exception 'TEST_FAIL % Meta reply row(s) for the erased customer', n; end if;

  -- another customer's conversation in the same business is unaffected
  insert into public.conversation_messages (conversation_id, business_id, sender_type, content) values (conv2, biz, 'customer', 'still here');
  insert into public.meta_outbox (business_id, page_id, channel, kind, recipient, text_body, conversation_id)
    values (biz, '123456789', 'messenger', 'message', 'neighbour-psid', 'a reply', conv2);
  select count(*) into n from public.conversation_messages where conversation_id = conv2;
  if n <> 1 then raise exception 'TEST_FAIL the neighbour''s message was not written (%)', n; end if;
end $$;
rollback;
