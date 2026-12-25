-- Zella Voice: erasing a customer clears calls.metadata except the keys the call triggers read (D-139, PRV-5), and
-- causes no second charge, no missed-call flag and no new callback. Isolated test database only (QA-1); fake values.
begin;
do $$
declare
  owner_id constant uuid := gen_random_uuid(); staff_id constant uuid := gen_random_uuid();
  biz uuid; other_biz uuid; target uuid; neighbour uuid; elsewhere uuid;
  short_call uuid; spam_call uuid; billed_call uuid; await_call uuid; n_call uuid; o_call uuid; o_cb uuid;
  marked_call uuid; cb_missed uuid; task_missed uuid; open_missed uuid; before_missed jsonb; after_missed jsonb;
  before_charges bigint; before_records bigint; before_issues bigint; before_callbacks bigint; before_alerts bigint;
  n_before jsonb; o_before jsonb; o_cb_before jsonb; r record;
begin
  set local session_replication_role = replica;   -- the fixture only; the erasure below runs with every trigger
  insert into public.businesses (name, industry_id, is_active) select 'Call metadata test', id, true from public.industries where launch_state = 'launched' order by slug limit 1 returning id into biz;
  insert into public.businesses (name, industry_id, is_active) select 'Call metadata other', id, true from public.industries where launch_state = 'launched' order by slug limit 1 returning id into other_biz;
  insert into public.business_modules (business_id, module_id) select biz, im.id from public.industry_modules im join public.businesses b on b.industry_id = im.industry_id where b.id = biz and im.slug = 'calls';   -- the calls page reads it
  insert into auth.users (id, email, email_confirmed_at) values (owner_id, 'owner@example.com', now()), (staff_id, 'staff@example.com', now());
  insert into public.business_members (business_id, user_id, role, status) values (biz, owner_id, 'owner', 'active'), (biz, staff_id, 'staff', 'active');
  insert into public.customers (business_id, first_name, phone) values (biz, 'TARGETSECRET', '+15555550100') returning id into target;
  insert into public.customers (business_id, first_name, phone) values (biz, 'NEIGHBOURSECRET', '+15555550101') returning id into neighbour;
  insert into public.customers (business_id, first_name, phone) values (other_biz, 'OTHERSECRET', '+15555550102') returning id into elsewhere;
  -- a 5 second answered call with a summary: clearing its words must not turn it into a missed call
  insert into public.calls (business_id, customer_id, direction, status, from_number, started_at, answered_at, ended_at, duration_seconds, ai_handled,
                            transcript, summary, external_call_id, metadata)
    values (biz, target, 'inbound', 'completed', '+15555550100', now() - interval '1 hour', now() - interval '1 hour', now() - interval '1 hour' + interval '5 seconds', 5, true,
            'TARGETSECRET said hi', 'TARGETSECRET summary', 'ext-short', '{"ended_reason": "customer-ended-call", "caller_name": "TARGETSECRET", "followed_up_at": "TARGETSECRET rang back"}')
    returning id into short_call;
  -- four missed calls: marked followed up, with a callback, with a follow-up, and one nobody has followed up. Only the
  -- last is an open missed call (zella_calls_page), before the erasure and after it (CodeAnt on #690)
  insert into public.calls (business_id, customer_id, direction, status, from_number, started_at, ended_at, external_call_id, metadata)
    values (biz, target, 'inbound', 'missed', '+15555550100', now() - interval '6 hours', now() - interval '6 hours', 'ext-marked',
            jsonb_build_object('followed_up_at', now(), 'followed_up_by', staff_id, 'caller_name', 'TARGETSECRET')) returning id into marked_call;
  insert into public.calls (business_id, customer_id, direction, status, from_number, started_at, ended_at, external_call_id, metadata)
    values (biz, target, 'inbound', 'missed', '+15555550100', now() - interval '7 hours', now() - interval '7 hours', 'ext-cb-missed', '{}') returning id into cb_missed;
  insert into public.callbacks (business_id, customer_id, call_id, reason, status, contact_number, due_at)
    values (biz, target, cb_missed, 'missed_call', 'scheduled', '+15555550100', now() + interval '1 hour');
  insert into public.calls (business_id, customer_id, direction, status, from_number, started_at, ended_at, external_call_id, metadata)
    values (biz, target, 'inbound', 'missed', '+15555550100', now() - interval '8 hours', now() - interval '8 hours', 'ext-task-missed', '{}') returning id into task_missed;
  insert into public.followup_tasks (business_id, customer_id, call_id, kind, due_at) values (biz, target, task_missed, 'missed_call', now() + interval '1 hour');
  insert into public.calls (business_id, customer_id, direction, status, from_number, started_at, ended_at, external_call_id, metadata)
    values (biz, target, 'inbound', 'missed', '+15555550100', now() - interval '9 hours', now() - interval '9 hours', 'ext-open-missed', '{}') returning id into open_missed;
  -- a spam call: not billed while metadata says spam
  insert into public.calls (business_id, customer_id, direction, status, from_number, started_at, answered_at, ended_at, duration_seconds, ai_handled,
                            transcript, external_call_id, metadata)
    values (biz, target, 'inbound', 'completed', '+15555550100', now() - interval '2 hours', now() - interval '2 hours', now() - interval '2 hours' + interval '2 minutes', 120, true,
            'TARGETSECRET spam', 'ext-spam', '{"spam": "true", "ended_reason": "customer-ended-call", "analysis": {"caller": "TARGETSECRET", "phone": "+15555550100"}}')
    returning id into spam_call;
  -- a billed call: two minutes charged already
  insert into public.calls (business_id, customer_id, direction, status, from_number, started_at, answered_at, ended_at, duration_seconds, ai_handled,
                            transcript, external_call_id, metadata)
    values (biz, target, 'inbound', 'completed', '+15555550100', now() - interval '3 hours', now() - interval '3 hours', now() - interval '3 hours' + interval '2 minutes', 120, true,
            'TARGETSECRET booked', 'ext-billed', '{"ended_at_source": "report", "awaiting_report": "false", "ai_failure_handled": true, "customer": {"name": "TARGETSECRET", "email": "target@example.com"}}')
    returning id into billed_call;
  -- a call still waiting for its report, already tried twice by reconciliation: after the erasure it must never be
  -- fetched from the provider again (that would write the transcript, summary, recording and number back)
  insert into public.calls (business_id, customer_id, direction, status, from_number, started_at, answered_at, ended_at, ai_handled,
                            transcript, external_call_id, metadata)
    values (biz, target, 'inbound', 'completed', '+15555550100', now() - interval '5 hours', now() - interval '5 hours', now() - interval '5 hours', true,
            'TARGETSECRET waiting', 'ext-await', jsonb_build_object('awaiting_report', 'true', 'reconcile_attempts', 2, 'provider_status_rank', 3,
            'reconcile_claimed_at', now() - interval '4 hours', 'caller_name', 'TARGETSECRET'))
    returning id into await_call;
  insert into public.usage_records (business_id, usage_type, quantity, unit, period_start, period_end, call_id, provider_call_id, duration_seconds, billable_seconds,
                                    policy, entry_kind, status, occurred_at)
    select biz, 'ai_call', 2, 'minutes', date_trunc('month', now()), date_trunc('month', now()) + interval '1 month', c, e, 120, 120, '{"rounding": "minute"}'::jsonb, 'usage', 'recorded', now()
      from (values (spam_call, 'ext-spam'), (billed_call, 'ext-billed')) v(c, e);
  insert into public.usage_charges (business_id, period_id, resource, idempotency_key, quantity, source_kind, source_id, occurred_at)
    values (biz, gen_random_uuid(), 'minutes', 'call:' || billed_call || ':1:0>2', 2, 'call', billed_call, now());
  -- the neighbour's and the other business's calls keep everything
  insert into public.calls (business_id, customer_id, direction, status, from_number, ended_at, duration_seconds, external_call_id, metadata)
    values (biz, neighbour, 'inbound', 'completed', '+15555550101', now(), 60, 'ext-n', '{"caller_name": "NEIGHBOURSECRET"}') returning id into n_call;
  insert into public.calls (business_id, customer_id, direction, status, from_number, ended_at, duration_seconds, external_call_id, metadata)
    values (other_biz, elsewhere, 'inbound', 'completed', '+15555550102', now(), 60, 'ext-o', '{"caller_name": "OTHERSECRET"}') returning id into o_call;
  -- another business's callback to the erased customer's number, with no customer key and no call of theirs: the
  -- erasure never matches by phone number, so it keeps its number and words (tenant review, P3)
  insert into public.callbacks (business_id, customer_id, reason, status, contact_number, summary, note, auto_call, due_at)
    values (other_biz, null, 'missed_call', 'scheduled', '+15555550100', 'OTHERBUSINESS summary', 'OTHERBUSINESS note', true, now() + interval '1 hour')
    returning id into o_cb;
  set local session_replication_role = origin;

  select to_jsonb(c) into n_before from public.calls c where id = n_call;
  select to_jsonb(c) into o_before from public.calls c where id = o_call;
  select to_jsonb(b) into o_cb_before from public.callbacks b where id = o_cb;
  select count(*) into before_charges from public.usage_charges;
  select count(*) into before_records from public.usage_records;
  select count(*) into before_issues from public.usage_processing_issues;
  select count(*) into before_callbacks from public.callbacks;
  select count(*) into before_alerts from public.platform_alerts;

  -- staff can't erase
  perform set_config('request.jwt.claims', json_build_object('sub', staff_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  begin
    perform public.zella_erase_customer(biz, target);
    raise exception 'TEST_FAIL: staff erased a customer';
  exception when others then if sqlerrm <> 'NOT_ALLOWED' then raise; end if;
  end;
  perform set_config('request.jwt.claims', json_build_object('sub', owner_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  begin
    perform public.zella_erase_customer(biz, elsewhere);
    raise exception 'TEST_FAIL: an owner erased another business''s customer';
  exception when others then if sqlerrm <> 'NOT_FOUND' then raise; end if;
  end;
  before_missed := public.zella_calls_page(biz, 'missed') -> 'missed_open';
  if before_missed <> '1'::jsonb then raise exception 'TEST_FAIL: fixture: % open missed calls, not 1', before_missed; end if;
  if public.zella_erase_customer(biz, target) is distinct from 'erased' then raise exception 'TEST_FAIL: erasure'; end if;

  -- the open missed calls are the same: a call somebody followed up is not open again
  after_missed := public.zella_calls_page(biz, 'missed') -> 'missed_open';
  if after_missed is distinct from before_missed then
    raise exception 'TEST_FAIL: the erasure changed the open missed calls from % to %: %', before_missed, after_missed, (select metadata from public.calls where id = marked_call);
  end if;
  if (select metadata ? 'followed_up_by' from public.calls where id = marked_call) then raise exception 'TEST_FAIL: who followed up was kept'; end if;

  -- no missed-call flag, no new callback, no second charge, no usage problem, no alert
  if (select status from public.calls where id = short_call) <> 'completed' then raise exception 'TEST_FAIL: the erasure turned an answered call into a missed call'; end if;
  if (select count(*) from public.callbacks) <> before_callbacks then raise exception 'TEST_FAIL: the erasure created a callback'; end if;
  if (select count(*) from public.usage_charges) <> before_charges or (select count(*) from public.usage_records) <> before_records then
    raise exception 'TEST_FAIL: the erasure charged or recorded usage again';
  end if;
  if (select count(*) from public.usage_processing_issues) <> before_issues or (select count(*) from public.platform_alerts) <> before_alerts then
    raise exception 'TEST_FAIL: the erasure opened a usage problem or an alert';
  end if;
  -- billing still sees the same calls: the spam call stays free, the billed call stays at two minutes
  if public.zella_billing_charge_call(spam_call) ->> 'result' <> 'unchanged' or public.zella_billing_charge_call(billed_call) ->> 'result' <> 'unchanged' then
    raise exception 'TEST_FAIL: billing would charge a call differently after the erasure';
  end if;

  -- reconciliation never claims the erased call again (call_reconcile_live on for this check only)
  insert into public.platform_settings (key, value) values ('call_reconcile_live', 'true'::jsonb)
    on conflict (key) do update set value = excluded.value;
  if public.zella_calls_to_reconcile(50) @> '[{"provider_call_id": "ext-await"}]'::jsonb then
    raise exception 'TEST_FAIL: reconciliation would fetch the erased call from the provider again';
  end if;
  if (select (metadata ->> 'reconcile_attempts')::integer from public.calls where id = await_call) < 6
     or (select metadata ->> 'reconcile_status' from public.calls where id = await_call) is distinct from 'erased' then
    raise exception 'TEST_FAIL: the erased call waiting for its report is not closed for reconciliation: %', (select metadata from public.calls where id = await_call);
  end if;

  -- the status rank stays, so zella_record_call_status keeps refusing a status event older than the last one
  if (select metadata ->> 'provider_status_rank' from public.calls where id = await_call) is distinct from '3' then
    raise exception 'TEST_FAIL: the provider status rank was removed, so an out of order status event would be accepted';
  end if;

  -- only the keys the call triggers and reconciliation read are left
  for r in select id, metadata from public.calls where customer_id = target loop
    if r.metadata::text ~ '(TARGETSECRET|5555550100|target@example)' then raise exception 'TEST_FAIL: personal data left in calls.metadata: %', r.metadata; end if;
    if exists (select 1 from jsonb_object_keys(r.metadata) k where k not in ('ended_reason', 'awaiting_report', 'ai_failure_handled', 'spam', 'is_spam', 'ended_at_source',
                                                                             'reconcile_attempts', 'reconcile_claimed_at', 'reconcile_status',
                                                                             'provider_status_rank', 'erased', 'followed_up_at')) then
      raise exception 'TEST_FAIL: an unexpected key was kept: %', r.metadata;
    end if;
  end loop;
  -- every erased call is marked, so a late report or status event for it is thrown away (D-232; tests/.../late.sql)
  if exists (select 1 from public.calls where customer_id = target and metadata ->> 'erased' is distinct from 'true') then
    raise exception 'TEST_FAIL: an erased call is not marked erased';
  end if;
  if (select metadata from public.calls where id = spam_call) <> '{"spam": "true", "ended_reason": "customer-ended-call", "erased": true}'::jsonb
     or (select metadata from public.calls where id = billed_call) <> '{"ended_at_source": "report", "awaiting_report": "false", "ai_failure_handled": true, "erased": true}'::jsonb then
    raise exception 'TEST_FAIL: a key the call triggers read was lost';
  end if;
  if (select to_jsonb(c) from public.calls c where id = n_call) is distinct from n_before
     or (select to_jsonb(c) from public.calls c where id = o_call) is distinct from o_before then
    raise exception 'TEST_FAIL: another customer''s or another business''s call changed';
  end if;
  if (select to_jsonb(b) from public.callbacks b where id = o_cb) is distinct from o_cb_before then
    raise exception 'TEST_FAIL: another business''s callback to the same number, with no customer key, changed: %', (select to_jsonb(b) from public.callbacks b where id = o_cb);
  end if;
end $$;
rollback;
