-- Zella Voice: nothing new is attached to an erased customer's conversation (owner decision D-232: late details for an
-- erased customer are thrown away; D-139, PRV-5). Isolated build of production's schema only (QA-1); fake values
-- (SEC-4); rolled back at the end. After the erasure, a message added to the customer's existing conversation (a staff
-- reply through zella_meta_staff_reply, a plain insert as the app or a workflow makes, an inbound one) and a Meta reply
-- queued for it are refused with CUSTOMER_ERASED, and nothing is written. Another customer's conversation in the same
-- business still takes messages and replies (TEN-7). Raises TEST_FAIL on the first problem.
-- The mark is the erasure's 'customer_erased' audit record (found by review: a mark in customers.metadata could be
-- cleared or set by any active non-viewer member): a staff member clears the erased customer's metadata and marks the
-- neighbour's metadata {"erased": true}, and every check below runs after that. Also: a row that links the erased
-- customer (an appointment, a text, a call, a callback, a task, a request, a follow-up, a conversation, an email) is
-- refused with CUSTOMER_ERASED, and moving another customer's row to them is too (zella_erased_customer_link_guard);
-- a Meta reply found 'sending' on the erased customer's conversation gets no token and is cancelled
-- (zella_meta_send_token's own conversation check, which backs up the erasure's cancelling of claimed replies); and an
-- inbound email that replies to the erased customer's conversation is saved in a new conversation, not refused.
begin;
do $$
declare biz uuid; owner uuid; staff uuid; target uuid; other uuid; conv uuid; conv2 uuid; e text; n integer; ob uuid; tok text; r jsonb;
  econv uuid; t text;
begin
  insert into public.businesses (name, industry_id, is_active) select 'Late writes test', id, true from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1 returning id into biz;
  insert into auth.users (id, email, email_confirmed_at) values (gen_random_uuid(), 'late-owner-' || gen_random_uuid() || '@example.com', now()) returning id into owner;
  insert into public.business_members (business_id, user_id, role, status) values (biz, owner, 'owner', 'active');
  insert into auth.users (id, email, email_confirmed_at) values (gen_random_uuid(), 'late-staff-' || gen_random_uuid() || '@example.com', now()) returning id into staff;
  insert into public.business_members (business_id, user_id, role, status) values (biz, staff, 'staff', 'active');
  -- the email address the thread below was sent to (an outgoing email names its customer's own address since the
  -- dispatch destination guard, 9 Dec 2026)
  insert into public.customers (business_id, first_name, phone, email) values (biz, 'LATESECRET', '+15555550170', 'latesecret@example.com') returning id into target;
  insert into public.customers (business_id, first_name, phone) values (biz, 'Neighbour', '+15555550171') returning id into other;
  insert into public.conversations (business_id, customer_id, channel, last_inbound_at) values (biz, target, 'messenger', now()) returning id into conv;
  insert into public.conversations (business_id, customer_id, channel, last_inbound_at) values (biz, other, 'messenger', now()) returning id into conv2;
  insert into public.conversation_messages (conversation_id, business_id, sender_type, content) values (conv, biz, 'customer', 'LATESECRET before');
  -- a Meta reply queued before the erasure (the erasure cancels it); an email thread with the customer
  insert into public.meta_outbox (business_id, page_id, channel, kind, recipient, text_body, conversation_id)
    values (biz, '123456789', 'messenger', 'message', 'LATESECRET-psid', 'LATESECRET early reply', conv) returning id into ob;
  insert into public.conversations (business_id, customer_id, channel, status) values (biz, target, 'email', 'open') returning id into econv;
  insert into public.email_messages (business_id, customer_id, conversation_id, direction, status, from_email, to_email, subject, body_text, external_message_id)
    values (biz, target, econv, 'outbound', 'sent', 'shop@example.com', 'latesecret@example.com', 'LATESECRET subject', 'LATESECRET body', 'late-mid-' || biz);

  perform set_config('request.jwt.claims', json_build_object('sub', owner, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  perform public.zella_erase_customer(biz, target);
  perform set_config('request.jwt.claims', '', true);

  -- a staff member clears the erased customer's metadata and marks the neighbour's (both allowed to members); nothing
  -- below may depend on the metadata
  perform set_config('request.jwt.claims', json_build_object('sub', staff, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  execute 'set local role authenticated';
  update public.customers set metadata = '{}'::jsonb where id = target;
  get diagnostics n = row_count;
  update public.customers set metadata = '{"erased": true}'::jsonb where id = other;
  get diagnostics t = row_count;
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
  if n <> 1 or t <> '1' then raise exception 'TEST_FAIL the staff member could not change the metadata (% and %): the case proves nothing', n, t; end if;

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
  select count(*) into n from public.meta_outbox where conversation_id = conv and id <> ob;
  if n <> 0 then raise exception 'TEST_FAIL % late Meta reply row(s) for the erased customer', n; end if;
  if (select status || '|' || recipient || '|' || text_body from public.meta_outbox where id = ob) <> 'cancelled|[removed]|[removed]' then
    raise exception 'TEST_FAIL the reply queued before the erasure was not cancelled and cleared';
  end if;

  -- another customer's conversation in the same business is unaffected
  insert into public.conversation_messages (conversation_id, business_id, sender_type, content) values (conv2, biz, 'customer', 'still here');
  insert into public.meta_outbox (business_id, page_id, channel, kind, recipient, text_body, conversation_id)
    values (biz, '123456789', 'messenger', 'message', 'neighbour-psid', 'a reply', conv2);
  select count(*) into n from public.conversation_messages where conversation_id = conv2;
  if n <> 1 then raise exception 'TEST_FAIL the neighbour''s message was not written (%)', n; end if;

  -- no row links the erased customer, whoever writes it (zella_erased_customer_link_guard); the neighbour's still do
  insert into public.crm_tasks (business_id, customer_id, title) values (biz, other, 'neighbour task');
  foreach t in array array[
    format('insert into public.appointments (business_id, customer_id, title, start_time, end_time) values (%L, %L, ''LATESECRET'', now() + interval ''1 day'', now() + interval ''1 day 1 hour'')', biz, target),
    format('insert into public.sms_messages (business_id, customer_id, direction, status, from_number, to_number, message_body) values (%L, %L, ''inbound'', ''received'', ''+15555550170'', ''+15555550100'', ''LATESECRET'')', biz, target),
    format('insert into public.calls (business_id, customer_id, direction, status, from_number, summary) values (%L, %L, ''inbound'', ''answered'', ''+15555550170'', ''LATESECRET'')', biz, target),
    format('insert into public.callbacks (business_id, customer_id, contact_number, summary) values (%L, %L, ''+15555550170'', ''LATESECRET'')', biz, target),
    format('insert into public.crm_tasks (business_id, customer_id, title) values (%L, %L, ''LATESECRET'')', biz, target),
    format('insert into public.followup_tasks (business_id, customer_id, kind, due_at, vars) values (%L, %L, ''check_in'', now(), ''{"note": "LATESECRET"}'')', biz, target),
    format('insert into public.conversations (business_id, customer_id, channel, subject) values (%L, %L, ''sms'', ''LATESECRET'')', biz, target),
    format('insert into public.email_messages (business_id, customer_id, direction, status, subject, body_text) values (%L, %L, ''inbound'', ''received'', ''LATESECRET'', ''LATESECRET'')', biz, target),
    format('update public.crm_tasks set customer_id = %L where business_id = %L and customer_id = %L', target, biz, other)]
  loop
    begin
      execute t;
      e := 'written';
    exception when others then e := sqlerrm;
    end;
    if e is distinct from 'CUSTOMER_ERASED' then raise exception 'TEST_FAIL a row linking the erased customer (%): %', left(t, 60), e; end if;
  end loop;
  insert into public.appointments (business_id, customer_id, title, start_time, end_time) values (biz, other, 'neighbour visit', now() + interval '1 day', now() + interval '1 day 1 hour');
  select count(*) into n from public.crm_tasks where business_id = biz and customer_id = other;
  if n <> 1 then raise exception 'TEST_FAIL the neighbour''s task was moved or not written (%)', n; end if;

  -- another business linking this business's customer gets the tenant check's answer, the same for the erased customer
  -- as for a live one: whether another business's customer was erased is never told (TEN-1)
  declare b2 uuid; e_live text; e_erased text;
  begin
    insert into public.businesses (name, industry_id, is_active) select 'Late writes other business', id, true from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1 returning id into b2;
    begin
      insert into public.appointments (business_id, customer_id, title, start_time, end_time) values (b2, other, 'x', now() + interval '1 day', now() + interval '1 day 1 hour');
      e_live := 'written';
    exception when others then e_live := sqlerrm;
    end;
    begin
      insert into public.appointments (business_id, customer_id, title, start_time, end_time) values (b2, target, 'x', now() + interval '1 day', now() + interval '1 day 1 hour');
      e_erased := 'written';
    exception when others then e_erased := sqlerrm;
    end;
    if e_live = 'written' or e_erased is distinct from e_live then
      raise exception 'TEST_FAIL another business linking a customer: live %, erased %', e_live, e_erased;
    end if;
  end;

  -- zella_meta_send_token checks the conversation itself (defence in depth: the erasure already cancels a claimed
  -- reply, so this one is put back to 'sending' directly): no token, and the reply is cancelled and marked
  update public.meta_outbox set status = 'sending' where id = ob;
  tok := public.zella_meta_send_token(ob);
  select status || '|' || coalesce(last_error, '') into t from public.meta_outbox where id = ob;
  if tok is not null or t <> 'cancelled|erased' then raise exception 'TEST_FAIL a reply found sending on the erased customer''s conversation: token %, row %', tok is not null, t; end if;

  -- an inbound email that replies to the erased customer's email thread starts a new conversation (no customer), and
  -- nothing is added to the erased one; before, the whole email was refused (CUSTOMER_ERASED), so the webhook failed
  perform vault.create_secret('late-test-inbound-key-not-real', 'zella_resend_webhook_key', 'late.sql');
  update public.businesses set inbound_email_token = substr(md5(biz::text), 1, 12) where id = biz;
  begin
    r := public.zella_receive_inbound_email('late-test-inbound-key-not-real', jsonb_build_object(
      'message_id', 'late-reply-' || biz, 'from', 'Someone <someone-late@example.com>', 'to', jsonb_build_array(substr(md5(biz::text), 1, 12) || '@in.example.com'),
      'in_reply_to', 'late-mid-' || biz, 'subject', 'Re: LATESECRET', 'text', 'LATESECRET reply body'));
  exception when others then r := jsonb_build_object('error', sqlerrm);
  end;
  if r ->> 'result' is distinct from 'saved' then raise exception 'TEST_FAIL an email replying to the erased customer''s thread: %', r; end if;
  if (r ->> 'conversation_id')::uuid = econv
     or exists (select 1 from public.conversation_messages where conversation_id = econv)
     or exists (select 1 from public.email_messages where conversation_id = econv and direction = 'inbound') then
    raise exception 'TEST_FAIL the reply was attached to the erased customer''s conversation';
  end if;
  if (select customer_id from public.conversations where id = (r ->> 'conversation_id')::uuid) is not null then
    raise exception 'TEST_FAIL the reply''s new conversation is linked to a customer';
  end if;
end $$;
rollback;
