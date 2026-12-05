-- Zella Voice: erasing a customer clears calls.metadata except the keys the call triggers read (D-139, PRV-5), and
-- causes no second charge, no missed-call flag and no new callback. Isolated test database only (QA-1); fake values.
begin;
do $$
declare
  owner_id constant uuid := gen_random_uuid(); staff_id constant uuid := gen_random_uuid();
  biz uuid; other_biz uuid; target uuid; neighbour uuid; elsewhere uuid;
  short_call uuid; spam_call uuid; billed_call uuid; n_call uuid; o_call uuid;
  before_charges bigint; before_records bigint; before_issues bigint; before_callbacks bigint; before_alerts bigint;
  n_before jsonb; o_before jsonb; r record;
begin
  set local session_replication_role = replica;   -- the fixture only; the erasure below runs with every trigger
  insert into public.businesses (name, industry_id, is_active) select 'Call metadata test', id, true from public.industries limit 1 returning id into biz;
  insert into public.businesses (name, industry_id, is_active) select 'Call metadata other', id, true from public.industries limit 1 returning id into other_biz;
  insert into auth.users (id, email, email_confirmed_at) values (owner_id, 'owner@example.com', now()), (staff_id, 'staff@example.com', now());
  insert into public.business_members (business_id, user_id, role, status) values (biz, owner_id, 'owner', 'active'), (biz, staff_id, 'staff', 'active');
  insert into public.customers (business_id, first_name, phone) values (biz, 'TARGETSECRET', '+15555550100') returning id into target;
  insert into public.customers (business_id, first_name, phone) values (biz, 'NEIGHBOURSECRET', '+15555550101') returning id into neighbour;
  insert into public.customers (business_id, first_name, phone) values (other_biz, 'OTHERSECRET', '+15555550102') returning id into elsewhere;
  -- a 5 second answered call with a summary: clearing its words must not turn it into a missed call
  insert into public.calls (business_id, customer_id, direction, status, from_number, started_at, answered_at, ended_at, duration_seconds, ai_handled,
                            transcript, summary, external_call_id, metadata)
    values (biz, target, 'inbound', 'completed', '+15555550100', now() - interval '1 hour', now() - interval '1 hour', now() - interval '1 hour' + interval '5 seconds', 5, true,
            'TARGETSECRET said hi', 'TARGETSECRET summary', 'ext-short', '{"ended_reason": "customer-ended-call", "caller_name": "TARGETSECRET"}')
    returning id into short_call;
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
  set local session_replication_role = origin;

  select to_jsonb(c) into n_before from public.calls c where id = n_call;
  select to_jsonb(c) into o_before from public.calls c where id = o_call;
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
  if public.zella_erase_customer(biz, target) is distinct from 'erased' then raise exception 'TEST_FAIL: erasure'; end if;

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

  -- only the keys the call triggers read are left
  for r in select id, metadata from public.calls where customer_id = target loop
    if r.metadata::text ~ '(TARGETSECRET|5555550100|target@example)' then raise exception 'TEST_FAIL: personal data left in calls.metadata: %', r.metadata; end if;
    if exists (select 1 from jsonb_object_keys(r.metadata) k where k not in ('ended_reason', 'awaiting_report', 'ai_failure_handled', 'spam', 'is_spam', 'ended_at_source')) then
      raise exception 'TEST_FAIL: an unexpected key was kept: %', r.metadata;
    end if;
  end loop;
  if (select metadata from public.calls where id = spam_call) <> '{"spam": "true", "ended_reason": "customer-ended-call"}'::jsonb
     or (select metadata from public.calls where id = billed_call) <> '{"ended_at_source": "report", "awaiting_report": "false", "ai_failure_handled": true}'::jsonb then
    raise exception 'TEST_FAIL: a key the call triggers read was lost';
  end if;
  if (select to_jsonb(c) from public.calls c where id = n_call) is distinct from n_before
     or (select to_jsonb(c) from public.calls c where id = o_call) is distinct from o_before then
    raise exception 'TEST_FAIL: another customer''s or another business''s call changed';
  end if;
end $$;
rollback;
