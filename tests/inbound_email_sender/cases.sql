-- Run by tests/inbound_email_sender/run.sh on an ISOLATED copy of production's database. Synthetic fixtures only,
-- rolled back at the end. No provider requests, no sends.
-- The finding (CodeRabbit PR #209): the receiver took the first address-like text anywhere in From, so a display name
-- holding a customer's address put the email on that customer and could unsubscribe them (TEN-11, SEC-21).
begin;
select vault.create_secret('test-secret', 'zella_resend_webhook_key');

do $$
declare
  v_biz uuid; v_cust uuid; v_other_biz uuid; v_other_cust uuid;
  v_msg jsonb; v_res jsonb; v_from text; v_exp text; n int := 0;
begin
  insert into public.businesses (name, inbound_email_token)
    values ('Sender test A', 'abcdef0123456789abcdef0123456789') returning id into v_biz;
  insert into public.customers (business_id, first_name, email)
    values (v_biz, 'Ana', 'ana.lane+orders@example.com') returning id into v_cust;
  insert into public.businesses (name, inbound_email_token)
    values ('Sender test B', 'fedcba9876543210fedcba9876543210') returning id into v_other_biz;
  insert into public.customers (business_id, first_name, email)
    values (v_other_biz, 'Ana elsewhere', 'ana.lane+orders@example.com') returning id into v_other_cust;
  v_msg := jsonb_build_object('to', jsonb_build_array('abcdef0123456789abcdef0123456789@inbound.example.com'),
                              'text', 'Please unsubscribe me');

  -- 1. the finding: a customer's address only in the display name never makes the email theirs
  -- a quoted display name is allowed, so that email is saved under its real sender; an unquoted @ or a comment in
  -- parentheses is not a display name we read, so those are ignored
  for v_from, v_exp in select * from (values
    ('"ana.lane+orders@example.com" <someone@example.net>', 'saved'),
    ('ana.lane+orders@example.com <someone@example.net>', 'ignored'),
    ('Ana (ana.lane+orders@example.com) <someone@example.net>', 'ignored')) t loop
    n := n + 1;
    v_res := public.zella_receive_inbound_email('test-secret',
      v_msg || jsonb_build_object('from', v_from, 'message_id', 'spoof-' || n));
    assert v_res ->> 'result' = v_exp, format('spoof %s (%s): expected %s, got %s', n, v_from, v_exp, v_res);
    assert not exists (select 1 from public.email_messages where business_id = v_biz and customer_id = v_cust),
      format('spoof %s (%s): the email was put on the customer named only in the display name', n, v_from);
    assert not exists (select 1 from public.contact_consents where business_id = v_biz and status = 'opted_out'
                         and (customer_id = v_cust or email_lower = 'ana.lane+orders@example.com')),
      format('spoof %s (%s): the display name address was unsubscribed', n, v_from);
    assert not (select coalesce(do_not_email, false) from public.customers where id = v_cust),
      format('spoof %s (%s): the customer was suppressed', n, v_from);
    assert not exists (select 1 from public.email_messages where business_id = v_biz
                         and from_email = 'ana.lane+orders@example.com'),
      format('spoof %s (%s): the saved sender is the display name address', n, v_from);
  end loop;
  -- the spoofer's own address (someone@example.net) may opt itself out; that is its real sender. Clear for part 2.
  assert (select count(*) = 1 from public.email_messages where business_id = v_biz and customer_id is null
            and from_email = 'someone@example.net'), 'the quoted-name email was not saved under its real sender';
  delete from public.contact_consents where business_id = v_biz;

  -- 2. senders that are not exactly one readable mailbox are ignored (nothing saved, no consent change)
  foreach v_from in array array[
    'ana.lane+orders@example.com, other@example.net',
    'Other <other@example.net>, ana.lane+orders@example.com',
    'Ana <ana.lane+orders@example.com',
    'Ana <ana.lane+orders@example.com> trailing',
    'ana..lane@example.com',
    E'Ana\n<ana.lane+orders@example.com>',
    'not an address'
  ] loop
    n := n + 1;
    v_res := public.zella_receive_inbound_email('test-secret',
      v_msg || jsonb_build_object('from', v_from, 'message_id', 'bad-' || n));
    assert v_res ->> 'result' = 'ignored', format('bad sender %s (%s) was not ignored: %s', n, v_from, v_res);
  end loop;
  v_res := public.zella_receive_inbound_email('test-secret',
    v_msg || '{"from":["ana.lane+orders@example.com"], "message_id":"bad-array"}');
  assert v_res ->> 'result' = 'ignored', 'a From that is not text was not ignored';
  assert not exists (select 1 from public.contact_consents where business_id = v_biz), 'a bad sender changed consent';
  assert not (select coalesce(do_not_email, false) from public.customers where id = v_cust), 'a bad sender suppressed email';
  delete from public.conversation_messages where conversation_id in (select id from public.conversations where business_id = v_biz);
  delete from public.email_messages where business_id = v_biz;
  delete from public.conversations where business_id = v_biz;

  -- 3. real senders still work: bare, display name (plain, accented, quoted with an address and brackets in it)
  v_res := public.zella_receive_inbound_email('test-secret', v_msg ||
    '{"from":"  ANA.Lane+orders@example.com  ", "message_id":"ok-bare", "text":"Hello"}');
  assert v_res ->> 'known_customer' = 'true', format('bare mailbox did not match: %s', v_res);
  v_res := public.zella_receive_inbound_email('test-secret', v_msg ||
    '{"from":"Ana Lane <ana.lane+orders@example.com>", "message_id":"ok-name", "text":"Hello"}');
  assert v_res ->> 'known_customer' = 'true', format('display name did not match: %s', v_res);
  v_res := public.zella_receive_inbound_email('test-secret', v_msg ||
    '{"from":"José Núñez-O''Brien Jr. <ana.lane+orders@example.com>", "message_id":"ok-accent", "text":"Hello"}');
  assert v_res ->> 'known_customer' = 'true', format('accented display name did not match: %s', v_res);
  v_res := public.zella_receive_inbound_email('test-secret', v_msg || jsonb_build_object('from',
    $s$"Ana, \"Orders <West>\" other@example.net" <Ana.Lane+orders@example.com>$s$, 'message_id', 'ok-quoted'));
  assert v_res ->> 'unsubscribed' = 'true', format('quoted display name blocked a real opt-out: %s', v_res);
  assert (select count(*) = 4 from public.email_messages where business_id = v_biz and customer_id = v_cust
            and from_email = 'ana.lane+orders@example.com'), 'saved messages did not use the real mailbox';
  assert (select count(*) = 1 from public.contact_consents where business_id = v_biz and customer_id = v_cust
            and status = 'opted_out'), 'the real opt-out was not recorded (NN-8)';
  assert (select do_not_email from public.customers where id = v_cust), 'the real sender was not suppressed';

  -- 4. the other business's customer with the same address is untouched (TEN-7)
  assert not (select coalesce(do_not_email, false) from public.customers where id = v_other_cust), 'another business''s customer was suppressed';
  assert not exists (select 1 from public.email_messages where business_id = v_other_biz), 'the email reached another business';
  assert not exists (select 1 from public.contact_consents where business_id = v_other_biz), 'another business''s consent changed';
end $$;
rollback;
