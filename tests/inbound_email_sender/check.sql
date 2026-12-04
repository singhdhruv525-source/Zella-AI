-- Disposable fixtures on the isolated server. No provider requests or outbound sends.
begin;
select vault.create_secret('sender-test-key', 'zella_resend_webhook_key');

do $$
declare
  v_biz uuid;
  v_customer uuid;
  v_result jsonb;
  v_message jsonb;
  v_from text;
  v_other_biz uuid;
  v_other_customer uuid;
begin
  insert into public.businesses (name, inbound_email_token)
    values ('Sender parser fixture', 'abcdef0123456789abcdef0123456789') returning id into v_biz;
  insert into public.customers (business_id, first_name, email)
    values (v_biz, 'Ana', 'ana.lane+orders@example.test') returning id into v_customer;
  insert into public.businesses (name, inbound_email_token)
    values ('Other business', 'fedcba9876543210fedcba9876543210') returning id into v_other_biz;
  insert into public.customers (business_id, first_name, email)
    values (v_other_biz, 'Ana elsewhere', 'ana.lane+orders@example.test') returning id into v_other_customer;
  v_message := jsonb_build_object('to', jsonb_build_array('abcdef0123456789abcdef0123456789@inbound.example.test'),
    'message_id', 'fixture-ignored', 'text', 'Unsubscribe');
  foreach v_from in array array[
    'ana.lane+orders@example.test, other@example.test', 'Ana <ana.lane+orders@example.test',
    'Ana <ana.lane+orders@example.test> trailing', 'ana..lane@example.test',
    E'Ana\n<ana.lane+orders@example.test>', rpad('ana.lane+orders@example.test', 301, ' ')
  ] loop
    v_result := public.zella_receive_inbound_email('sender-test-key', v_message || jsonb_build_object('from', v_from));
    assert v_result ->> 'result' = 'ignored', 'invalid sender accepted';
  end loop;
  v_result := public.zella_receive_inbound_email('sender-test-key', v_message || '{"from":["ana.lane+orders@example.test"]}');
  assert v_result ->> 'result' = 'ignored', 'nonstring sender accepted';
  assert not exists (select 1 from public.conversations where business_id = v_biz), 'invalid sender opened a conversation';
  assert not exists (select 1 from public.email_messages where business_id = v_biz), 'invalid sender saved a message';
  assert not exists (select 1 from public.contact_consents where business_id = v_biz), 'invalid sender changed consent';
  assert not (select coalesce(do_not_email, false) from public.customers where id = v_customer), 'invalid sender suppressed email';

  -- the finding itself: a customer's address in the display name never makes the email theirs
  v_result := public.zella_receive_inbound_email('sender-test-key', v_message ||
    '{"from":"\"ana.lane+orders@example.test\" <someone@example.com>", "message_id":"fixture-spoof"}');
  assert coalesce(v_result ->> 'known_customer', 'false') = 'false', 'display name address was attributed to the customer';
  assert not exists (select 1 from public.contact_consents where business_id = v_biz and status = 'opted_out'
                     and (customer_id = v_customer or email_lower = 'ana.lane+orders@example.test')), 'display name address unsubscribed the customer';
  delete from public.contact_consents where business_id = v_biz;
  assert not (select coalesce(do_not_email, false) from public.customers where id = v_customer), 'display name address suppressed the customer';
  delete from public.email_messages where business_id = v_biz;
  delete from public.conversations where business_id = v_biz;

  v_result := public.zella_receive_inbound_email('sender-test-key', v_message ||
    '{"from":"  ANA.Lane+orders@example.test  ", "message_id":"fixture-bare", "text":"Hello"}');
  assert v_result ->> 'known_customer' = 'true', 'bare mailbox did not match';
  v_result := public.zella_receive_inbound_email('sender-test-key', v_message ||
    '{"from":"Ana Lane <ana.lane+orders@example.test>", "message_id":"fixture-name", "text":"Hello"}');
  assert v_result ->> 'known_customer' = 'true', 'unquoted display name did not match';
  v_result := public.zella_receive_inbound_email('sender-test-key', v_message ||
    jsonb_build_object('from', $sender$"Ana, \"Orders <West>\"" <Ana.Lane+orders@example.test>$sender$, 'message_id', 'fixture-quoted'));
  assert v_result ->> 'unsubscribed' = 'true', 'quoted display name prevented a valid opt-out';
  assert (select count(*) = 3 from public.email_messages where business_id = v_biz and customer_id = v_customer
    and from_email = 'ana.lane+orders@example.test'), 'saved messages did not use the mailbox';
  assert (select count(*) = 1 from public.contact_consents where business_id = v_biz and customer_id = v_customer
    and email_lower = 'ana.lane+orders@example.test' and status = 'opted_out'), 'opt-out did not use the mailbox';
  assert (select do_not_email from public.customers where id = v_customer), 'mailbox customer was not suppressed';
  assert not (select coalesce(do_not_email, false) from public.customers where id = v_other_customer), 'another business''s customer was suppressed';
  assert not exists (select 1 from public.email_messages where business_id = v_other_biz), 'the email reached another business';
  assert not exists (select 1 from public.contact_consents where business_id = v_other_biz), 'another business''s consent changed';
end $$;
rollback;
