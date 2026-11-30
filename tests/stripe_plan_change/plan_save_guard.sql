-- Run after the Stripe plan-change and plan-save guard migrations, on an isolated database only.
begin;

do $$
declare
  admin_id uuid := gen_random_uuid();
  biz uuid := gen_random_uuid();
  original uuid;
  proposal uuid;
  result jsonb;
  vals jsonb := '{"tier":"base","billing_interval":"monthly","price_cents":29900,"setup_fee_cents":0,"minutes":500,
    "texts":200,"emails":200,"team_seats":3,"phone_numbers":1,"locations":1,"languages":["en"],"trial_enabled":false}';
  acks jsonb;
begin
  insert into auth.users (id, email, email_confirmed_at) values (admin_id, 'plan-save-guard@example.test', now());
  insert into auth.identities (user_id, provider, email, identity_data) values
    (admin_id, 'email', 'plan-save-guard@example.test', '{"email":"plan-save-guard@example.test","email_verified":true}');
  insert into public.platform_admins (user_id, role) values (admin_id, 'zella_owner');
  insert into public.businesses (id, name) values (biz, 'Plan Save Guard Test');
  perform set_config('request.jwt.claims', json_build_object('sub', admin_id, 'role', 'authenticated', 'aal', 'aal2')::text, true);

  select coalesce(jsonb_object_agg(w ->> 'code', 'Synthetic test plan'), '{}') into acks
    from jsonb_array_elements(public.zella_plan_evaluate(vals) -> 'warnings') w;
  assert (public.zella_admin_plan_get(biz) -> 'stripe_change') = 'null'::jsonb;
  result := public.zella_admin_plan_save(biz, vals, acks, 'test-original');
  assert result ->> 'result' = 'saved';
  original := (result ->> 'plan_id')::uuid;
  result := public.zella_admin_plan_save(biz, vals || '{"price_cents":59900}'::jsonb, acks, 'test-proposal');
  assert result ->> 'result' = 'saved';
  proposal := (result ->> 'plan_id')::uuid;

  perform public.zella_stripe_link_add('price_test_guard', 'price', biz, false, 'plan_price', original, 29900);
  perform public.zella_stripe_link_add('prod_test_guard', 'product', biz, false);
  update public.platform_settings set value = 'true' where key = 'payments_live';
  insert into public.subscriptions (business_id, status, billing_interval, provider, external_subscription_id, metadata)
    values (biz, 'active', 'monthly', 'stripe', 'sub_test_guard', '{"stripe_item":"si_test_guard","stripe_price":"price_test_guard"}');

  begin
    perform public.zella_admin_plan_save(biz, vals, acks, 'test-unsynced');
    raise exception 'a local version was saved for a Stripe subscription';
  exception when raise_exception then
    if sqlerrm <> 'STRIPE_PLAN_CHANGE_REQUIRED' then raise; end if;
  end;

  result := public.zella_admin_plan_save(biz, vals, acks, 'test-original');
  assert result ->> 'result' = 'duplicate' and (result ->> 'plan_id')::uuid = original;
  assert (select count(*) from public.business_plans where business_id = biz) = 2;
  assert (select count(*) from public.audit_logs where business_id = biz and action = 'billing.plan_saved') = 2;

  result := public.zella_admin_plan_get(biz);
  assert (result #>> '{stripe_change,plan_id}')::uuid = proposal;
  result := public.zella_admin_plan_change_start(biz, proposal, 'Test a Stripe upgrade');
  assert result ->> 'direction' = 'up' and result ->> 'status' = 'preparing';
  assert exists (select 1 from public.billing_outbox where business_id = biz and kind = 'change_price');
  assert (select count(*) from public.business_plans where business_id = biz) = 2;
  raise notice 'PASS the guard blocks new Stripe saves, preserves retries and starts a Stripe change for a saved proposal';
end $$;

rollback;
