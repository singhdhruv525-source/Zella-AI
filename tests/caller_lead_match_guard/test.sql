begin;
do $$
declare
  biz uuid;
  existing_a uuid;
  existing_b uuid;
  prior_a jsonb;
  prior_b jsonb;
  r jsonb;
  mode text;
  args jsonb;
begin
  insert into public.businesses (name, industry_id, is_active)
    select 'Caller match guard', id, true from public.industries limit 1 returning id into biz;
  insert into public.customers (business_id, first_name, phone, email, preferred_contact_method, preferred_channel, notes)
    values (biz, 'Dana', '+15550100101', 'dana@example.test', 'sms', 'sms', 'Original note') returning id into existing_a;
  insert into public.customers (business_id, first_name, phone, email, preferred_contact_method, preferred_channel)
    values (biz, 'Sam', '+15550100102', 'sam@example.test', 'sms', 'sms') returning id into existing_b;
  select to_jsonb(c) into prior_a from public.customers c where c.id = existing_a;
  select to_jsonb(c) into prior_b from public.customers c where c.id = existing_b;

  insert into public.calls (business_id, direction, status, from_number, external_call_id)
    values (biz, 'inbound', 'answered', '+15550100199', 'guard-email'),
           (biz, 'inbound', 'answered', '+15550100199', 'guard-phone'),
           (biz, 'inbound', 'answered', '+15550100199', 'guard-conflict'),
           (biz, 'inbound', 'answered', '+15550100199', 'guard-new'),
           (biz, 'inbound', 'answered', '+15550100101', 'guard-known');

  for mode, args in select * from (values
    ('email', '{"email":"dana@example.test"}'::jsonb),
    ('phone', '{"phone":"+15550100101"}'::jsonb),
    ('conflict', '{"phone":"+15550100101","email":"sam@example.test"}'::jsonb)
  ) v(mode, args) loop
    -- The service role is what reaches the gateway from the voice server.
    set local role service_role;
    r := public.zella_ai_tool('guard-' || mode, biz, 'update_caller',
                             args || '{"first_name":"Lee","preferred_contact_method":"email"}'::jsonb, null);
    reset role;
    assert (r ->> 'status') is not distinct from 'needs_follow_up', 'unexpected gateway response for ' || mode;
    assert not (r ? 'customer_id'), 'candidate ID returned for ' || mode;
    assert not exists (select 1 from public.calls where external_call_id = 'guard-' || mode and customer_id is not null),
      'existing customer linked for ' || mode;
    assert (select to_jsonb(c) from public.customers c where c.id = existing_a) = prior_a
       and (select to_jsonb(c) from public.customers c where c.id = existing_b) = prior_b,
      'existing customer data changed for ' || mode;
    assert (select count(*) from public.customers where business_id = biz) = 2, 'match created a lead';
  end loop;
  assert (select count(*) from public.duplicate_reviews where business_id = biz) = 1, 'ambiguous match was not queued';

  r := public.zella_ai_tool('guard-new', biz, 'update_caller',
                           '{"first_name":"Lee","email":"lee@example.test","preferred_contact_method":"email"}', null);
  assert (r ->> 'status') is not distinct from 'saved', 'new lead not saved';
  assert exists (select 1 from public.calls ca join public.customers c on c.id = ca.customer_id
                 where ca.external_call_id = 'guard-new' and c.business_id = biz
                   and c.email = 'lee@example.test' and c.phone = '+15550100199'
                   and c.preferred_contact_method = 'email' and c.preferred_channel = 'email'),
    'new lead was not linked or did not retain its preference';

  r := public.zella_ai_tool('guard-known', biz, 'update_caller', '{"email":"new@example.test"}', null);
  assert (r ->> 'status') is not distinct from 'saved_for_review', 'recognized caller review changed';
  assert exists (select 1 from public.customer_pending_changes
                 where customer_id = existing_a and field = 'email' and new_value = 'new@example.test' and status = 'pending'),
    'recognized caller contact change was not queued';
end $$;
rollback;
\echo PASS existing matches stay unlinked and unchanged, uncertain matches still queue, and other caller paths work
