-- Zella Voice: a call not linked to anyone yet, from the number of a customer who is erased (D-139, D-232, PRV-5;
-- CodeAnt on #690). A call stays unlinked until its report comes. The erasure takes such a call too, while its late
-- events can still write to it (no outcome or no end yet) and its number is this customer's alone: the number, words and
-- callbacks go, and the call is marked, so a later status event, report, reconciliation or the open call clean up brings
-- nothing back, raises no missed call or callback, and is charged as a linked call of theirs is. Untouched: a finished
-- call, a number two customers share, a neighbour's call, another business's call from the same number. A new call from
-- the number after the erasure is a new caller's: a new customer, their callback, one charge.
-- Isolated test database only (QA-1); fake values; everything is rolled back.
begin;
-- recording counts as on, so a transcript is not dropped for that reason (late.sql)
create or replace function public.zella_recording_effective(p_business uuid) returns boolean language sql stable as $f$ select true $f$;
do $$
declare
  owner_id constant uuid := gen_random_uuid();
  tphone constant text := '+15555550120'; line constant text := '+15555550198';
  biz uuid; other uuid; ind uuid; target uuid; share1 uuid; k uuid; x text; res text; r record;
  after_erasure jsonb; others_before jsonb; n_cb bigint; n_cust bigint; n_lead bigint; n_calls bigint; n_note bigint; n_use bigint; new_call uuid; new_cust uuid;
  started constant timestamptz := now() - interval '10 minutes';
begin
  set local session_replication_role = replica;   -- the fixture only; everything below runs with every trigger
  select id into ind from public.industries where launch_state = 'launched' order by slug limit 1;
  insert into public.businesses (name, industry_id, is_active) values ('Unlinked call test', ind, true) returning id into biz;
  insert into public.businesses (name, industry_id, is_active) values ('Unlinked call neighbour', ind, true) returning id into other;
  insert into public.business_phone_numbers (business_id, e164) values (biz, line);
  insert into auth.users (id, email, email_confirmed_at) values (owner_id, 'unlinked-owner-' || owner_id || '@example.com', now());
  insert into public.business_members (business_id, user_id, role, status) values (biz, owner_id, 'owner', 'active');
  insert into public.customers (business_id, first_name, phone) values (biz, 'TARGETSECRET', tphone) returning id into target;
  insert into public.customers (business_id, first_name, phone) values (biz, 'SHAREDONE', '+15555550122') returning id into share1;
  insert into public.customers (business_id, first_name, phone) values (biz, 'SHAREDTWO', '+15555550122');
  -- the customer's calls, unlinked: u-* ; u-linked is the same call linked to them, to compare the charge with
  for r in select * from (values
      ('u-status', 'answered', tphone, false, false), ('u-report', 'answered', tphone, false, false), ('u-recon', 'answered', tphone, true, false),
      ('u-ring', 'ringing', '(555) 555-0120', false, false), ('u-linked', 'answered', tphone, false, false),
      ('o-shared', 'answered', '+15555550122', false, false), ('o-neighbour', 'answered', '+15555550121', false, false),
      ('o-business', 'answered', tphone, false, false), ('o-finished', 'completed', tphone, true, true)) v(ext, st, num, ended, final) loop
    insert into public.calls (business_id, customer_id, direction, status, from_number, to_number, started_at, answered_at, ended_at, ai_handled, external_call_id,
                              summary, transcript, outcome, outcome_at, duration_seconds, metadata)
    values (case when r.ext = 'o-business' then other else biz end, case when r.ext = 'u-linked' then target end, 'inbound', r.st, r.num, line, started,
            case when r.st <> 'ringing' then started end, case when r.ended then now() - interval '1 minute' end, true, r.ext,
            case when r.final then 'finished' end, null, case when r.final then 'resolved' end, case when r.final then now() end, case when r.final then 60 end,
            jsonb_build_object('created_from', 'status_update', 'provider_status_rank', case when r.ended then 5 else 3 end, 'awaiting_report', r.ended and not r.final,
                               'caller_name', 'TARGETSECRET'));
  end loop;
  -- what the live call left before anyone was linked: a message, an open callback, a question
  select id into k from public.calls where external_call_id = 'u-report';
  insert into public.call_messages (business_id, call_id, caller_name, caller_phone, message) values (biz, k, 'TARGETSECRET', tphone, 'TARGETSECRET message');
  insert into public.callbacks (business_id, call_id, reason, status, contact_number, summary, auto_call, due_at)
    values (biz, k, 'requested', 'scheduled', tphone, 'TARGETSECRET call me', true, now() - interval '1 minute');
  insert into public.knowledge_gaps (business_id, call_id, question, question_key) values (biz, k, 'TARGETSECRET question', 'targetsecret question');
  set local session_replication_role = origin;
  select jsonb_object_agg(c.external_call_id, to_jsonb(c)) into others_before from public.calls c where c.external_call_id like 'o-%';

  perform set_config('request.jwt.claims', json_build_object('sub', owner_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  if public.zella_erase_customer(biz, target) is distinct from 'erased' then raise exception 'TEST_FAIL: erasure'; end if;
  perform set_config('request.jwt.claims', '', true);
  select jsonb_object_agg(c.external_call_id, to_jsonb(c)) into after_erasure from public.calls c where c.external_call_id like 'u-%';
  select count(*) into n_cb from public.callbacks; select count(*) into n_cust from public.customers; select count(*) into n_lead from public.lead_submissions;
  select count(*) into n_calls from public.calls; select count(*) into n_note from public.notifications; select count(*) into n_use from public.usage_records;

  -- late events for each unlinked call: ended with an error (makes a callback), a forwarded one, the report, reconciliation
  perform public.zella_record_call_status('u-status', 'forwarding', line, null, tphone, 'inbound', now(), null);
  perform public.zella_record_call_status('u-status', 'ended', line, null, tphone, 'inbound', now(), 'pipeline-error-provider-failed');
  if (select count(*) from public.callbacks) <> n_cb then raise exception 'TEST_FAIL: a late status event made a callback to the erased customer''s number'; end if;
  perform public.zella_record_inbound_call('u-status', line, null, tphone, started, now(), 600, 'customer-ended-call', 'TARGETSECRET summary',
            'https://example.com/TARGETSECRET.mp3', 'TARGETSECRET transcript', true);
  perform public.zella_record_inbound_call('u-report', line, null, tphone, started, now(), 600, 'customer-ended-call', 'TARGETSECRET summary',
            'https://example.com/TARGETSECRET.mp3', 'TARGETSECRET transcript', true, true);
  perform public.zella_record_inbound_call('u-linked', line, null, tphone, started, now(), 600, 'customer-ended-call', 'TARGETSECRET summary', null, 'TARGETSECRET transcript', true);
  perform public.zella_reconcile_call('u-recon', 200, jsonb_build_object('id', 'u-recon', 'status', 'ended', 'startedAt', started, 'endedAt', now(),
           'customer', jsonb_build_object('number', tphone), 'phoneNumber', jsonb_build_object('number', line), 'summary', 'TARGETSECRET reconciled',
           'transcript', 'TARGETSECRET transcript', 'recordingUrl', 'https://example.com/TARGETSECRET2.mp3'));
  select string_agg(c.external_call_id, ', ' order by c.external_call_id) into x from public.calls c
   where c.external_call_id like 'u-%' and to_jsonb(c) is distinct from after_erasure -> c.external_call_id;
  if x is not null then raise exception 'TEST_FAIL: a late event changed what the erasure left on %', x; end if;
  -- the clean up of calls left open: no missed call told to the business, no callback
  update public.calls set created_at = now() - interval '3 hours', started_at = now() - interval '3 hours', answered_at = case when answered_at is not null then now() - interval '3 hours' end where external_call_id like 'u-%';
  perform public.zella_sweep_open_calls();
  if (select count(*) from public.notifications) <> n_note then raise exception 'TEST_FAIL: the open call clean up told the business of a missed call for an erased caller: %',
    (select jsonb_agg(jsonb_build_object('t', type, 'title', title)) from public.notifications where business_id = biz); end if;
  if (select count(*) from public.callbacks) <> n_cb or (select count(*) from public.customers) <> n_cust or (select count(*) from public.lead_submissions) <> n_lead
     or (select count(*) from public.calls) <> n_calls then raise exception 'TEST_FAIL: a late event made a callback, customer, lead or call'; end if;
  select string_agg(t.what, ', ') into x from (
    select 'call ' || external_call_id as what from public.calls c where c.external_call_id like 'u-%' and to_jsonb(c)::text ~ '(TARGETSECRET|5555550120|555-0120)'
    union all select 'callback' from public.callbacks b where b.business_id = biz and to_jsonb(b)::text ~ '(TARGETSECRET|5555550120)'
    union all select 'message' from public.call_messages m where m.business_id = biz and to_jsonb(m)::text ~ '(TARGETSECRET|5555550120)'
    union all select 'question' from public.knowledge_gaps g where g.business_id = biz and to_jsonb(g)::text ~* 'TARGETSECRET') t;
  if x is not null then raise exception 'TEST_FAIL: the erased customer''s details are kept on an unlinked call: %', x; end if;
  if exists (select 1 from public.callbacks where business_id = biz and status not in ('completed', 'cancelled')) then raise exception 'TEST_FAIL: a callback of theirs is still open'; end if;
  -- the provider's own copy of each is queued for deletion, once
  if (select count(*) from public.provider_deletions where external_id like 'u-%') <> 5 then raise exception 'TEST_FAIL: the provider''s copies were not all queued for deletion'; end if;
  -- charged as a linked call of theirs is: the same, nothing for a call whose report was thrown away
  if (select count(*) from public.usage_records) <> n_use then raise exception 'TEST_FAIL: an erased call was charged after the erasure'; end if;

  -- untouched (only 10 minutes old, so the clean up leaves them too): the shared number, the neighbour, the other business, a finished call
  select string_agg(c.external_call_id, ', ') into x from public.calls c where c.external_call_id like 'o-%' and to_jsonb(c) is distinct from others_before -> c.external_call_id;
  if x is not null then raise exception 'TEST_FAIL: a call that is not theirs alone was changed: %', x; end if;

  -- a new call from the number after the erasure: a new caller, with their callback and one charge
  perform public.zella_record_call_status('n-new', 'in-progress', line, null, tphone, 'inbound', now() - interval '5 minutes', null);
  perform public.zella_record_call_status('n-new', 'ended', line, null, tphone, 'inbound', now(), 'customer-ended-call');
  res := public.zella_record_inbound_call('n-new', line, null, tphone, now() - interval '5 minutes', now(), 300, 'customer-ended-call', 'A new caller asks for a call',
           null, 'Hello, I would like someone to call me back about a new booking please.', true, true);
  select id, customer_id into new_call, new_cust from public.calls where external_call_id = 'n-new' and from_number = tphone and status = 'completed';
  if res is distinct from 'recorded' or new_cust is null or new_cust = target then raise exception 'TEST_FAIL: a new call from the number is not a new caller''s (%, %)', res, new_cust; end if;
  if (select count(*) from public.callbacks where call_id = new_call and status = 'scheduled') <> 1 then raise exception 'TEST_FAIL: the new caller got no callback'; end if;
  if (select count(*) from public.usage_records where call_id = new_call) <> 1 then raise exception 'TEST_FAIL: the new call was charged % times', (select count(*) from public.usage_records where call_id = new_call); end if;
  -- and a call that failed for the new caller still raises its callback
  perform public.zella_record_call_status('n-fail', 'in-progress', line, null, '+15555550129', 'inbound', now() - interval '1 minute', null);
  perform public.zella_record_call_status('n-fail', 'ended', line, null, '+15555550129', 'inbound', now(), 'pipeline-error-provider-failed');
  if not exists (select 1 from public.callbacks b join public.calls c on c.id = b.call_id where c.external_call_id = 'n-fail') then raise exception 'TEST_FAIL: a failed call of someone else lost its callback'; end if;
end $$;
rollback;
