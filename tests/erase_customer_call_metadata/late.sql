-- Zella Voice: late details for an erased customer are thrown away (owner decision D-232, PRV-5). After the erasure,
-- the provider's late end-of-call report, a later status event and a reconciliation for the customer's call write
-- nothing: no transcript, summary, recording or number back on the call, no callback, no lead, no new customer. The
-- erasure closes the customer's open callbacks (cancelled, do_not_contact), so none is dialed again, and a late result
-- for one (zella_record_call_result) writes nothing. A neighbour's call and callback still get theirs (the checks are
-- only for erased customers). The erased customer's row takes no new personal detail (zella_erased_customer_row_guard),
-- while opt-out flags still change (NN-8). Isolated test database only (QA-1); fake values.
begin;
-- recording counts as on for this transaction, so a report's transcript is kept (zella_recording_calls_trg, D-294): with it off,
-- a late transcript would be dropped for that reason and prove nothing here
create or replace function public.zella_recording_effective(p_business uuid) returns boolean language sql stable as $f$ select true $f$;
do $$
declare
  owner_id constant uuid := gen_random_uuid();
  biz uuid; target uuid; neighbour uuid; await_call uuid; n_call uuid; res text;
  cb_call uuid; cb_staff uuid; cb_sched uuid; cb_new uuid; cb_nocust uuid; n_cb uuid;
  after_erasure jsonb; n_callbacks bigint; n_customers bigint; n_leads bigint; n_calls bigint;
begin
  set local session_replication_role = replica;   -- the fixture only; everything below runs with every trigger
  insert into public.businesses (name, industry_id, is_active) select 'Late report test', id, true from public.industries where launch_state = 'launched' order by slug limit 1 returning id into biz;
  insert into auth.users (id, email, email_confirmed_at) values (owner_id, 'late-owner-' || owner_id || '@example.com', now());
  insert into public.business_members (business_id, user_id, role, status) values (biz, owner_id, 'owner', 'active');
  -- the target is already do not contact (an opt-out recorded earlier), so production's do-not-contact trigger does not
  -- fire again during the erasure: the erasure's own close is what closes their callbacks
  insert into public.customers (business_id, first_name, phone, do_not_contact) values (biz, 'TARGETSECRET', '+15555550110', true) returning id into target;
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
  -- the target's callbacks: one being dialed from their call, one a member started by hand (no call), one due for the
  -- dialer, one new; the neighbour's callback is being dialed too
  insert into public.callbacks (business_id, customer_id, call_id, reason, status, contact_number, summary, auto_call, due_at)
    values (biz, target, await_call, 'requested', 'in_progress', '+15555550110', 'TARGETSECRET call me', true, now() - interval '1 minute') returning id into cb_call;
  insert into public.callbacks (business_id, customer_id, reason, status, contact_number, summary, auto_call, due_at)
    values (biz, target, 'needs_human', 'in_progress', '+15555550110', 'TARGETSECRET by hand', true, now() - interval '1 minute') returning id into cb_staff;
  insert into public.callbacks (business_id, customer_id, reason, status, contact_number, summary, auto_call, due_at)
    values (biz, target, 'missed_call', 'scheduled', '+15555550110', 'TARGETSECRET later', true, now() - interval '1 minute') returning id into cb_sched;
  insert into public.callbacks (business_id, customer_id, reason, status, contact_number, summary)
    values (biz, target, 'other', 'new', '+15555550110', 'TARGETSECRET new') returning id into cb_new;
  -- made from the target's call before the caller was linked to the customer: no customer key, only the call
  insert into public.callbacks (business_id, call_id, reason, status, contact_number, summary, auto_call, due_at)
    values (biz, await_call, 'after_hours', 'in_progress', '+15555550110', 'TARGETSECRET from the call', true, now() - interval '1 minute') returning id into cb_nocust;
  insert into public.callbacks (business_id, customer_id, call_id, reason, status, contact_number, summary, auto_call, due_at)
    values (biz, neighbour, n_call, 'requested', 'in_progress', '+15555550111', 'NEIGHBOURSECRET call me', true, now() - interval '1 minute') returning id into n_cb;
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

  -- the erased customer's open callbacks are closed, so none is dialed or worked again
  if exists (select 1 from public.callbacks where id in (cb_call, cb_staff, cb_sched, cb_new, cb_nocust)
              and (status, outcome) is distinct from ('cancelled', 'do_not_contact')) then
    raise exception 'TEST_FAIL: an erased customer''s callback was left open: %',
      (select jsonb_agg(jsonb_build_object('status', status, 'outcome', outcome)) from public.callbacks where id in (cb_call, cb_staff, cb_sched, cb_new, cb_nocust));
  end if;
  if exists (select 1 from jsonb_array_elements(public.zella_claim_callbacks(50)) x where (x ->> 'callback_id')::uuid in (cb_call, cb_staff, cb_sched, cb_new, cb_nocust)) then
    raise exception 'TEST_FAIL: the dialer claimed an erased customer''s callback';
  end if;
  -- the result of the calls that were being placed: nothing written
  foreach res in array array[public.zella_record_call_result('callback', cb_call, 'connected', 'late-out-1', 'TARGETSECRET talked'),
                             public.zella_record_call_result('callback', cb_staff, 'connected', 'late-out-2', 'TARGETSECRET talked'),
                             public.zella_record_call_result('callback', cb_nocust, 'connected', 'late-out-3', 'TARGETSECRET talked')] loop
    if res is distinct from 'ignored' then raise exception 'TEST_FAIL: a late callback result for an erased customer answered %', res; end if;
  end loop;
  if exists (select 1 from public.callback_attempts where callback_id in (cb_call, cb_staff, cb_sched, cb_new, cb_nocust))
     or exists (select 1 from public.callbacks b where b.id in (cb_call, cb_staff, cb_sched, cb_new, cb_nocust) and to_jsonb(b)::text ~ '(TARGETSECRET|5555550110|late-out)') then
    raise exception 'TEST_FAIL: a late callback result wrote onto an erased customer''s callback';
  end if;

  -- the neighbour's callback result is still recorded
  res := public.zella_record_call_result('callback', n_cb, 'connected', 'late-out-n', 'NEIGHBOURSECRET talked');
  if res is distinct from 'recorded' or not exists (select 1 from public.callback_attempts where callback_id = n_cb) then
    raise exception 'TEST_FAIL: a callback of a customer who was not erased lost its result';
  end if;
  -- the neighbour's call still gets its status and report
  perform public.zella_record_call_status('late-neighbour', 'ended', '+15555550199', null, '+15555550111', 'inbound', now(), 'customer-ended-call');
  perform public.zella_record_inbound_call('late-neighbour', '+15555550199', null, '+15555550111', now() - interval '10 minutes', now(), 600,
                                           'customer-ended-call', 'NEIGHBOURSECRET summary', null, 'NEIGHBOURSECRET transcript', false);
  if (select transcript from public.calls where id = n_call) is distinct from 'NEIGHBOURSECRET transcript'
     or (select (metadata ->> 'provider_status_rank')::integer from public.calls where id = n_call) is distinct from 5 then
    raise exception 'TEST_FAIL: a call of a customer who was not erased lost its report or status: %', (select to_jsonb(c) from public.calls c where id = n_call);
  end if;

  -- the erased customer's row takes no new personal detail (zella_erased_customer_row_guard; the lead path: a lead form
  -- that matched them appends a note), whoever writes it; an opt-out flag still changes (NN-8); the neighbour's row does
  foreach res in array array[
    'notes = ''TARGETSECRET late note''', 'first_name = ''TARGETSECRET''', 'phone = ''+15555550110''', 'email = ''targetsecret@example.com''',
    'qualification = ''{"budget": "TARGETSECRET"}''', 'metadata = ''{"erased": false}''', 'last_contacted_at = now()', 'tags = ''{TARGETSECRET}''']
  loop
    begin
      execute format('update public.customers set %s where id = %L', res, target);
      res := 'written: ' || res;
    exception when others then res := sqlerrm;
    end;
    if res is distinct from 'CUSTOMER_ERASED' then raise exception 'TEST_FAIL: a late detail on the erased customer''s row: %', res; end if;
  end loop;
  update public.customers set do_not_call = true, do_not_sms = true where id = target;
  update public.customers set notes = 'NEIGHBOURSECRET note', last_contacted_at = now() where id = neighbour;
  if (select notes from public.customers where id = neighbour) is distinct from 'NEIGHBOURSECRET note'
     or (select notes from public.customers where id = target) is not null then
    raise exception 'TEST_FAIL: the row guard took the wrong row';
  end if;
end $$;
rollback;
