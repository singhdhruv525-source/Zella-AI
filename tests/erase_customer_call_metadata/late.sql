-- Zella Voice: late details for an erased customer are thrown away (owner decision D-232, PRV-5). After the erasure,
-- the provider's late end-of-call report, a later status event and a reconciliation for the customer's call write
-- nothing: no transcript, summary, recording or number back on the call, no callback, no lead, no new customer. A
-- neighbour's call still gets its report (the check is only for erased calls). Isolated test database only (QA-1); fake values.
begin;
do $$
declare
  owner_id constant uuid := gen_random_uuid();
  biz uuid; target uuid; neighbour uuid; await_call uuid; n_call uuid; res text;
  after_erasure jsonb; n_callbacks bigint; n_customers bigint; n_leads bigint; n_calls bigint;
begin
  set local session_replication_role = replica;   -- the fixture only; everything below runs with every trigger
  insert into public.businesses (name, industry_id, is_active) select 'Late report test', id, true from public.industries limit 1 returning id into biz;
  insert into auth.users (id, email, email_confirmed_at) values (owner_id, 'late-owner-' || owner_id || '@example.com', now());
  insert into public.business_members (business_id, user_id, role, status) values (biz, owner_id, 'owner', 'active');
  insert into public.customers (business_id, first_name, phone) values (biz, 'TARGETSECRET', '+15555550110') returning id into target;
  insert into public.customers (business_id, first_name, phone) values (biz, 'NEIGHBOURSECRET', '+15555550111') returning id into neighbour;
  -- each customer has a call still waiting for its report (status rank 3: in progress)
  insert into public.calls (business_id, customer_id, direction, status, from_number, started_at, answered_at, ai_handled, external_call_id, metadata)
    values (biz, target, 'inbound', 'answered', '+15555550110', now() - interval '10 minutes', now() - interval '10 minutes', true, 'late-target',
            jsonb_build_object('awaiting_report', 'true', 'provider_status_rank', 3))
    returning id into await_call;
  insert into public.calls (business_id, customer_id, direction, status, from_number, started_at, answered_at, ai_handled, external_call_id, metadata)
    values (biz, neighbour, 'inbound', 'answered', '+15555550111', now() - interval '10 minutes', now() - interval '10 minutes', true, 'late-neighbour',
            jsonb_build_object('awaiting_report', 'true', 'provider_status_rank', 3))
    returning id into n_call;
  set local session_replication_role = origin;

  perform set_config('request.jwt.claims', json_build_object('sub', owner_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  if public.zella_erase_customer(biz, target) is distinct from 'erased' then raise exception 'TEST_FAIL: erasure'; end if;
  perform set_config('request.jwt.claims', '', true);
  select to_jsonb(c) into after_erasure from public.calls c where id = await_call;
  select count(*) into n_callbacks from public.callbacks;
  select count(*) into n_customers from public.customers;
  select count(*) into n_leads from public.lead_submissions;
  select count(*) into n_calls from public.calls;

  -- a later status event (ended, rank 5) with the caller's number
  res := public.zella_record_call_status('late-target', 'ended', '+15555550199', null, '+15555550110', 'inbound', now(), 'customer-ended-call');
  if (select to_jsonb(c) from public.calls c where id = await_call) is distinct from after_erasure then
    raise exception 'TEST_FAIL: a late status event changed the erased call (%): %', res, (select to_jsonb(c) from public.calls c where id = await_call);
  end if;
  -- the end-of-call report, asking for a call back
  res := public.zella_record_inbound_call('late-target', '+15555550199', null, '+15555550110', now() - interval '10 minutes', now(), 600,
                                          'customer-ended-call', 'TARGETSECRET late summary', 'https://example.com/TARGETSECRET.mp3',
                                          'TARGETSECRET late transcript', true);
  if (select to_jsonb(c) from public.calls c where id = await_call) is distinct from after_erasure then
    raise exception 'TEST_FAIL: a late report wrote back onto the erased call (%): %', res, (select to_jsonb(c) from public.calls c where id = await_call);
  end if;
  -- reconciliation with the provider's copy
  res := public.zella_reconcile_call('late-target', 200, jsonb_build_object('id', 'late-target', 'status', 'ended',
           'startedAt', now() - interval '10 minutes', 'endedAt', now(), 'customer', jsonb_build_object('number', '+15555550110'),
           'phoneNumber', jsonb_build_object('number', '+15555550199'), 'summary', 'TARGETSECRET reconciled',
           'transcript', 'TARGETSECRET reconciled transcript', 'recordingUrl', 'https://example.com/TARGETSECRET2.mp3'));
  if (select to_jsonb(c) from public.calls c where id = await_call) is distinct from after_erasure then
    raise exception 'TEST_FAIL: reconciliation wrote back onto the erased call (%): %', res, (select to_jsonb(c) from public.calls c where id = await_call);
  end if;
  if (select count(*) from public.callbacks) <> n_callbacks or (select count(*) from public.customers) <> n_customers
     or (select count(*) from public.lead_submissions) <> n_leads or (select count(*) from public.calls) <> n_calls then
    raise exception 'TEST_FAIL: a late report made a callback, customer, lead or call for the erased customer';
  end if;
  if exists (select 1 from public.calls c where c.business_id = biz and c.customer_id = target and to_jsonb(c)::text ~ '(TARGETSECRET|5555550110)')
     or exists (select 1 from public.callbacks b where b.business_id = biz and to_jsonb(b)::text ~ '(TARGETSECRET|5555550110)') then
    raise exception 'TEST_FAIL: the erased customer''s details came back';
  end if;

  -- the neighbour's call still gets its status and report
  perform public.zella_record_call_status('late-neighbour', 'ended', '+15555550199', null, '+15555550111', 'inbound', now(), 'customer-ended-call');
  perform public.zella_record_inbound_call('late-neighbour', '+15555550199', null, '+15555550111', now() - interval '10 minutes', now(), 600,
                                           'customer-ended-call', 'NEIGHBOURSECRET summary', null, 'NEIGHBOURSECRET transcript', false);
  if (select transcript from public.calls where id = n_call) is distinct from 'NEIGHBOURSECRET transcript'
     or (select (metadata ->> 'provider_status_rank')::integer from public.calls where id = n_call) is distinct from 5 then
    raise exception 'TEST_FAIL: a call of a customer who was not erased lost its report or status: %', (select to_jsonb(c) from public.calls c where id = n_call);
  end if;
end $$;
rollback;
