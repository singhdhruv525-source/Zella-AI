-- Stripe target terms, staged on the change until a bound paid invoice publishes the plan.
-- Apply after zella_stripe_plan_change.sql and zella_stripe_plan_guard.sql.
begin;
do $$
declare k text; f regprocedure; existing text; expected jsonb;
  hashes constant jsonb := '{
  "public.zella_plan_change_next(uuid)": [
    "29222b09e0689648acd1b2d4576f47b0",
    "0dd556db89bbc81ea31075fbcbb6b189"
  ],
  "public.zella_owner_plan_change(uuid)": [
    "84630d091325d01414782de4f84fcbe7",
    "6f36cc6a6a05b0fda501a94fa4324840"
  ],
  "public.zella_owner_plan_change_confirm(uuid,uuid)": [
    "241af0ac569a689cc262f2a48ccfbd8b",
    "e438547a15c6675e4c3f9c6b3ae13e56"
  ],
  "public.zella_stripe_after_schedule(billing_outbox)": [
    "a4f331f4cd6f6f8637f624b674c9955d",
    "3f8e88723fa5bb0d10638e3b8a7a4dc8"
  ],
  "public.zella_stripe_on_customer_subscription_updated(billing_events,jsonb)": [
    "829dc44e480a83e93fb99754dcc00db0",
    "3ef6b25f0f3ac7949f29a58241f94fb0"
  ],
  "public.zella_stripe_grant_subscription_update(jsonb,jsonb)": [
    "5cc6d258e11134f28f8780c175693bcd",
    "d7f081ff4a31bbef51e3301ce7b6d4d1"
  ],
  "public.zella_stripe_grant_subscription_cycle(jsonb,jsonb)": [
    "a1cdb3adec4a4cc07485ee4c76dcfba0",
    "3fa5cc32916700a88ce0dc0444191f89"
  ],
  "public.zella_admin_plan_change_start(uuid,jsonb,jsonb,text)": [
    null,
    "ab5bf8b45d292845f9beb5f5620aad94"
  ],
  "public.zella_stripe_publish_plan_target(billing_plan_changes,timestamptz)": [
    null,
    "e38b8272e63b32a576bda07e44df96ce"
  ]
}';
begin
  if (select md5(prosrc) from pg_proc where oid = to_regprocedure('public.zella_admin_plan_save(uuid,jsonb,jsonb,text)'))
      is distinct from '86a847c385e0efce5035e38c25313715' then
    raise exception 'VERSION_MISMATCH: needs zella_stripe_plan_guard.sql';
  end if;
  for k, expected in select * from jsonb_each(hashes) loop
    f := to_regprocedure(k);
    select md5(prosrc) into existing from pg_proc where oid = f;
    if existing is not distinct from expected ->> 1 then continue; end if;
    if existing is distinct from expected ->> 0 then raise exception 'VERSION_MISMATCH: %', k; end if;
    if f is not null then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_stripe_plan_targets', k, pg_get_functiondef(f), md5(pg_get_functiondef(f)))
      on conflict (migration, signature) do nothing;
    end if;
  end loop;
end $$;

alter table public.billing_plan_changes add column if not exists target_terms jsonb;
alter table public.billing_plan_changes alter column to_plan_id drop not null;
do $$ begin
  if not exists (select 1 from pg_constraint where conrelid = 'public.billing_plan_changes'::regclass
      and conname = 'billing_plan_changes_has_target') then
    alter table public.billing_plan_changes add constraint billing_plan_changes_has_target
      check (to_plan_id is not null or (target_terms is not null and status <> 'applied'));
  end if;
end $$;

-- A draft uses its change ID as the future plan and Stripe Price link ID.
create or replace function public.zella_admin_plan_change_start(p_business_id uuid, p_values jsonb, p_acknowledgements jsonb, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare s public.subscriptions; o public.business_plans; c public.billing_plan_changes;
  r jsonb; v jsonb; x jsonb; acks jsonb := '[]'; price bigint;
begin
  if auth.uid() is null or not public.zella_admin_can('billing.manage') then raise exception 'NOT_ALLOWED'; end if;
  if p_reason is null or length(trim(p_reason)) < 5 then raise exception 'REASON_REQUIRED'; end if;
  if not public.zella_payments_live() then raise exception 'PAYMENTS_NOT_LIVE'; end if;
  perform 1 from public.businesses where id = p_business_id for no key update;
  select * into s from public.subscriptions where business_id = p_business_id and provider = 'stripe' for no key update;
  if s.id is null or s.status <> 'active' or s.external_subscription_id is null or s.metadata ->> 'stripe_item' is null then
    raise exception 'NO_ACTIVE_SUBSCRIPTION';
  end if;
  if exists (select 1 from public.billing_plan_changes where subscription_id = s.id and status = 'scheduled') then
    raise exception 'DOWNGRADE_SCHEDULED';
  end if;
  select p.* into o from public.business_plans p join public.billing_stripe_links k on k.local_id = p.id
   where p.business_id = p_business_id and k.business_id = p_business_id and k.kind = 'price'
     and k.local_kind = 'plan_price' and k.stripe_id = s.metadata ->> 'stripe_price';
  if o.id is null then raise exception 'INVALID_INPUT'; end if;
  r := public.zella_plan_evaluate(p_values);
  if not (r ->> 'ok')::boolean then raise exception 'INVALID_PLAN' using detail = (r -> 'errors')::text; end if;
  v := r -> 'values';
  price := (v ->> 'price_cents')::bigint;
  if v ->> 'billing_interval' <> o.billing_interval then raise exception 'INTERVAL_CHANGE_NOT_BUILT'; end if;
  if price = o.price_cents then raise exception 'SAME_PRICE'; end if;
  for x in select * from jsonb_array_elements(r -> 'warnings') loop
    if coalesce(jsonb_typeof(p_acknowledgements -> (x ->> 'code')), '') <> 'string' or coalesce(length(trim(p_acknowledgements ->> (x ->> 'code'))), 0) < 5 then
      raise exception 'WARNING_NOT_ACKNOWLEDGED' using detail = x ->> 'code';
    end if;
    acks := acks || (x || jsonb_build_object('reason', left(trim(p_acknowledgements ->> (x ->> 'code')), 500)));
  end loop;
  update public.billing_plan_changes set status = 'expired', updated_at = now()
   where subscription_id = s.id and status = 'previewed' and preview_expires_at <= now();
  insert into public.billing_plan_changes (business_id, subscription_id, from_plan_id, target_terms, direction, reason, created_by)
  values (p_business_id, s.id, o.id, v || jsonb_build_object('estimate', r -> 'estimate', 'acknowledged_warnings', acks),
          case when price > o.price_cents then 'up' else 'down' end, left(trim(p_reason), 500), auth.uid()) returning * into c;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (p_business_id, auth.uid(), 'billing.plan_change_started', 'billing_plan_change', c.id,
          jsonb_build_object('direction', c.direction, 'from', o.version, 'target_terms', c.target_terms, 'reason', c.reason));
  perform public.zella_plan_change_next(c.id);
  return jsonb_build_object('change_id', c.id, 'direction', c.direction, 'status', c.status);
end $$;

-- Called only by the paid-invoice handlers under the business and subscription locks.
create or replace function public.zella_stripe_publish_plan_target(c public.billing_plan_changes, p_effective_from timestamptz)
returns public.business_plans language plpgsql set search_path = public as $$
declare p public.business_plans := jsonb_populate_record(null::public.business_plans, c.target_terms);
begin
  insert into public.business_plans (id, business_id, version, tier, billing_interval, price_cents, setup_fee_cents, minutes,
      texts, emails, team_seats, phone_numbers, locations, languages, trial_enabled, overage_cents_per_minute,
      contact_limits, estimate, acknowledged_warnings, effective_from, idempotency_key, values_hash, created_by)
  values (c.id, c.business_id, (select coalesce(max(version), 0) + 1 from public.business_plans where business_id = c.business_id),
      p.tier, p.billing_interval, p.price_cents, p.setup_fee_cents, p.minutes, p.texts, p.emails, p.team_seats,
      p.phone_numbers, p.locations, p.languages, p.trial_enabled, p.overage_cents_per_minute, p.contact_limits,
      p.estimate, p.acknowledged_warnings, p_effective_from, 'stripe-change:' || c.id,
      md5((c.target_terms - 'estimate' - 'acknowledged_warnings')::text), c.created_by)
  returning * into p;
  return p;
end $$;

do $$
declare f regprocedure; d text;
begin
  f := 'public.zella_plan_change_next(uuid)'::regprocedure;
  if (select md5(prosrc) from pg_proc where oid = f) = '29222b09e0689648acd1b2d4576f47b0' then
    d := pg_get_functiondef(f);
    d := replace(d, $old$  select * into s from public.subscriptions where id = c.subscription_id;
  select * into p from public.business_plans where id = c.to_plan_id;
  v_price := (select stripe_id from public.billing_stripe_links where local_id = p.id and local_kind = 'plan_price');
$old$, $new$  select * into s from public.subscriptions where id = c.subscription_id;
  if c.to_plan_id is null then
    p := jsonb_populate_record(null::public.business_plans, c.target_terms);
    p.id := c.id;
  else
    select * into p from public.business_plans where id = c.to_plan_id;
  end if;
  v_price := (select stripe_id from public.billing_stripe_links where local_id = p.id and local_kind = 'plan_price');
$new$);
    execute d;
    if (select md5(prosrc) from pg_proc where oid = f) <> '0dd556db89bbc81ea31075fbcbb6b189' then raise exception 'VERSION_MISMATCH: %', f; end if;
  end if;

  f := 'public.zella_owner_plan_change(uuid)'::regprocedure;
  if (select md5(prosrc) from pg_proc where oid = f) = '84630d091325d01414782de4f84fcbe7' then
    d := pg_get_functiondef(f);
    d := replace(d, $old$  if c.id is null then return null; end if;
  select * into p from public.business_plans where id = c.to_plan_id;
  return jsonb_build_object('change_id', c.id, 'direction', c.direction, 'status', case when c.status = 'previewed' and c.preview_expires_at <= now() then 'expired' else c.status end,
$old$, $new$  if c.id is null then return null; end if;
  if c.to_plan_id is null then
    p := jsonb_populate_record(null::public.business_plans, c.target_terms);
    p.id := c.id;
  else
    select * into p from public.business_plans where id = c.to_plan_id;
  end if;
  return jsonb_build_object('change_id', c.id, 'direction', c.direction, 'status', case when c.status = 'previewed' and c.preview_expires_at <= now() then 'expired' else c.status end,
$new$);
    execute d;
    if (select md5(prosrc) from pg_proc where oid = f) <> '6f36cc6a6a05b0fda501a94fa4324840' then raise exception 'VERSION_MISMATCH: %', f; end if;
  end if;

  f := 'public.zella_owner_plan_change_confirm(uuid,uuid)'::regprocedure;
  if (select md5(prosrc) from pg_proc where oid = f) = '241af0ac569a689cc262f2a48ccfbd8b' then
    d := pg_get_functiondef(f);
    d := replace(d, $old$  select * into s from public.subscriptions where id = c.subscription_id;
  v_price := (select stripe_id from public.billing_stripe_links where local_id = c.to_plan_id and local_kind = 'plan_price');
  update public.billing_plan_changes set status = 'confirmed', confirmed_by = auth.uid(), updated_at = now() where id = c.id;
$old$, $new$  select * into s from public.subscriptions where id = c.subscription_id;
  v_price := (select stripe_id from public.billing_stripe_links where local_id = coalesce(c.to_plan_id, c.id) and local_kind = 'plan_price');
  update public.billing_plan_changes set status = 'confirmed', confirmed_by = auth.uid(), updated_at = now() where id = c.id;
$new$);
    execute d;
    if (select md5(prosrc) from pg_proc where oid = f) <> 'e438547a15c6675e4c3f9c6b3ae13e56' then raise exception 'VERSION_MISMATCH: %', f; end if;
  end if;

  f := 'public.zella_stripe_after_schedule(billing_outbox)'::regprocedure;
  if (select md5(prosrc) from pg_proc where oid = f) = 'a4f331f4cd6f6f8637f624b674c9955d' then
    d := pg_get_functiondef(f);
    d := replace(d, $old$    v_old := (select stripe_id from public.billing_stripe_links where local_id = c.from_plan_id and local_kind = 'plan_price');
    v_new := (select stripe_id from public.billing_stripe_links where local_id = c.to_plan_id and local_kind = 'plan_price');
    update public.billing_plan_changes set stripe_schedule_id = r.stripe_id, updated_at = now() where id = c.id;
$old$, $new$    v_old := (select stripe_id from public.billing_stripe_links where local_id = c.from_plan_id and local_kind = 'plan_price');
    v_new := (select stripe_id from public.billing_stripe_links where local_id = coalesce(c.to_plan_id, c.id) and local_kind = 'plan_price');
    update public.billing_plan_changes set stripe_schedule_id = r.stripe_id, updated_at = now() where id = c.id;
$new$);
    execute d;
    if (select md5(prosrc) from pg_proc where oid = f) <> '3f8e88723fa5bb0d10638e3b8a7a4dc8' then raise exception 'VERSION_MISMATCH: %', f; end if;
  end if;

  f := 'public.zella_stripe_on_customer_subscription_updated(billing_events,jsonb)'::regprocedure;
  if (select md5(prosrc) from pg_proc where oid = f) = '829dc44e480a83e93fb99754dcc00db0' then
    d := pg_get_functiondef(f);
    d := replace(d, $old$  update public.billing_plan_changes c set status = 'applied', updated_at = now()
   where c.subscription_id = s.id and c.status = 'scheduled'
     and exists (select 1 from public.billing_stripe_links k where k.local_id = c.to_plan_id and k.local_kind = 'plan_price'
$old$, $new$  update public.billing_plan_changes c set status = 'applied', updated_at = now()
   where c.subscription_id = s.id and c.status = 'scheduled' and c.target_terms is null
     and exists (select 1 from public.billing_stripe_links k where k.local_id = c.to_plan_id and k.local_kind = 'plan_price'
$new$);
    execute d;
    if (select md5(prosrc) from pg_proc where oid = f) <> '3ef6b25f0f3ac7949f29a58241f94fb0' then raise exception 'VERSION_MISMATCH: %', f; end if;
  end if;

  f := 'public.zella_stripe_grant_subscription_update(jsonb,jsonb)'::regprocedure;
  if (select md5(prosrc) from pg_proc where oid = f) = '5cc6d258e11134f28f8780c175693bcd' then
    d := pg_get_functiondef(f);
    d := replace(d, $old$declare v_biz uuid := (b ->> 'business_id')::uuid; c public.billing_plan_changes; s public.subscriptions; x jsonb; v_price text; po public.business_plans; pn public.business_plans;
  v_left numeric; per public.billing_periods; r text; v_extra bigint; v_at timestamptz;
begin
  select * into c from public.billing_plan_changes where business_id = v_biz and status = 'confirmed' order by created_at desc limit 1 for update;
  if c.id is null then raise exception 'BINDING: a plan change invoice with no confirmed change'; end if;
  -- the invoice total must be the previewed total (Stripe's credit balance can lower what the card paid; that it was
$old$, $new$declare v_biz uuid := (b ->> 'business_id')::uuid; c public.billing_plan_changes; s public.subscriptions; x jsonb; v_price text; po public.business_plans; pn public.business_plans;
  v_left numeric; per public.billing_periods; r text; v_extra bigint; v_at timestamptz; v_has_target boolean := false;
begin
  perform 1 from public.businesses where id = v_biz for no key update;
  select * into s from public.subscriptions where business_id = v_biz for no key update;
  select * into c from public.billing_plan_changes where subscription_id = s.id and business_id = v_biz and status = 'confirmed' order by created_at desc limit 1 for update;
  if c.id is null then raise exception 'BINDING: a plan change invoice with no confirmed change'; end if;
  if c.target_terms is not null and s.external_subscription_id is distinct from b ->> 'subscription' then
    raise exception 'BINDING: not this business''s current subscription';
  end if;
  -- the invoice total must be the previewed total (Stripe's credit balance can lower what the card paid; that it was
$new$);
    d := replace(d, $old$    v_price := coalesce(x #>> '{pricing,price_details,price}', x #>> '{price,id}');
    if not exists (select 1 from public.billing_stripe_links where stripe_id = v_price and kind = 'price' and business_id = v_biz and local_id in (c.from_plan_id, c.to_plan_id)) then
      raise exception 'BINDING: a line that is not the old or new plan price';
    end if;
  end loop;
  select * into s from public.subscriptions where id = c.subscription_id for update;
  select * into po from public.business_plans where id = c.from_plan_id; select * into pn from public.business_plans where id = c.to_plan_id;
  update public.billing_plan_changes set status = 'applied', stripe_invoice_id = o ->> 'id', updated_at = now() where id = c.id;
  update public.subscriptions set metadata = metadata || jsonb_build_object('stripe_price', (select stripe_id from public.billing_stripe_links where local_id = c.to_plan_id and local_kind = 'plan_price')) where id = s.id;
  -- REQ-BIL-30: the extra allowance for the rest of the period, prorated, rounded down: from the proration time the
$old$, $new$    v_price := coalesce(x #>> '{pricing,price_details,price}', x #>> '{price,id}');
    if not exists (select 1 from public.billing_stripe_links where stripe_id = v_price and kind = 'price' and business_id = v_biz and local_id in (c.from_plan_id, coalesce(c.to_plan_id, c.id))) then
      raise exception 'BINDING: a line that is not the old or new plan price';
    end if;
    v_has_target := v_has_target or exists (select 1 from public.billing_stripe_links
      where stripe_id = v_price and kind = 'price' and local_kind = 'plan_price' and local_id = c.id);
  end loop;
  if c.target_terms is not null and not v_has_target then raise exception 'BINDING: no target plan price'; end if;
  select * into po from public.business_plans where id = c.from_plan_id; select * into pn from public.business_plans where id = c.to_plan_id;
  -- REQ-BIL-30: the extra allowance for the rest of the period, prorated, rounded down: from the proration time the
$new$);
    d := replace(d, $old$  if per.id is null then raise exception 'BINDING: no billing period for the upgrade''s proration time'; end if;
  if per.id is not null then
$old$, $new$  if per.id is null then raise exception 'BINDING: no billing period for the upgrade''s proration time'; end if;
  if c.to_plan_id is null then
    -- Preserve the period's original snapshot; the existing proration below adds the upgrade allowance.
    pn := public.zella_stripe_publish_plan_target(c, greatest(v_at, per.period_start + interval '1 microsecond'));
  end if;
  update public.billing_plan_changes set to_plan_id = pn.id, status = 'applied', stripe_invoice_id = o ->> 'id', updated_at = now() where id = c.id;
  update public.subscriptions set metadata = metadata || jsonb_build_object('stripe_price',
    (select stripe_id from public.billing_stripe_links where local_id = pn.id and local_kind = 'plan_price')) where id = s.id;
  if per.id is not null then
$new$);
    execute d;
    if (select md5(prosrc) from pg_proc where oid = f) <> 'd7f081ff4a31bbef51e3301ce7b6d4d1' then raise exception 'VERSION_MISMATCH: %', f; end if;
  end if;

  f := 'public.zella_stripe_grant_subscription_cycle(jsonb,jsonb)'::regprocedure;
  if (select md5(prosrc) from pg_proc where oid = f) = 'a1cdb3adec4a4cc07485ee4c76dcfba0' then
    d := pg_get_functiondef(f);
    d := replace(d, $old$
declare v_biz uuid := (b ->> 'business_id')::uuid; s public.subscriptions; v jsonb; v_start timestamptz; v_end timestamptz; v_was text; per public.billing_periods;
begin
$old$, $new$
declare v_biz uuid := (b ->> 'business_id')::uuid; s public.subscriptions; v jsonb; v_start timestamptz; v_end timestamptz; v_was text; per public.billing_periods; c public.billing_plan_changes; p public.business_plans;
begin
$new$);
    d := replace(d, $old$  v_start := to_timestamp((v ->> 'start')::double precision); v_end := to_timestamp((v ->> 'end')::double precision);
  select * into s from public.subscriptions where business_id = v_biz for update;
  if s.id is null or s.external_subscription_id is distinct from b ->> 'subscription' then raise exception 'BINDING: not this business''s current subscription'; end if;
$old$, $new$  v_start := to_timestamp((v ->> 'start')::double precision); v_end := to_timestamp((v ->> 'end')::double precision);
  perform 1 from public.businesses where id = v_biz for no key update;
  select * into s from public.subscriptions where business_id = v_biz for no key update;
  if s.id is null or s.external_subscription_id is distinct from b ->> 'subscription' then raise exception 'BINDING: not this business''s current subscription'; end if;
$new$);
    d := replace(d, $old$         trial_end_at = case when v_was = 'trial' then coalesce(trial_end_at, v_start) else trial_end_at end, updated_at = now() where id = s.id;
  per := public.zella_billing_open_period(v_biz, greatest(v_start, least(now(), v_end - interval '1 second')));
$old$, $new$         trial_end_at = case when v_was = 'trial' then coalesce(trial_end_at, v_start) else trial_end_at end, updated_at = now() where id = s.id;
  -- Publish a draft downgrade only on a bound paid renewal at its new Price.
  select * into c from public.billing_plan_changes
   where id = (v ->> 'plan_version_id')::uuid and subscription_id = s.id and direction = 'down'
     and status = 'scheduled' and to_plan_id is null and v_start >= date_trunc('second', s.current_period_end)
   for update;
  if c.id is not null then
    p := public.zella_stripe_publish_plan_target(c, v_start);
    update public.billing_plan_changes set to_plan_id = p.id, status = 'applied', stripe_invoice_id = o ->> 'id', updated_at = now()
     where id = c.id;
    update public.subscriptions set metadata = metadata || jsonb_build_object('stripe_price',
      (select stripe_id from public.billing_stripe_links where local_id = p.id and local_kind = 'plan_price')) where id = s.id;
  end if;
  per := public.zella_billing_open_period(v_biz, greatest(v_start, least(now(), v_end - interval '1 second')));
$new$);
    execute d;
    if (select md5(prosrc) from pg_proc where oid = f) <> '3fa5cc32916700a88ce0dc0444191f89' then raise exception 'VERSION_MISMATCH: %', f; end if;
  end if;

end $$;

revoke execute on function public.zella_admin_plan_change_start(uuid,jsonb,jsonb,text) from public, anon;
grant execute on function public.zella_admin_plan_change_start(uuid,jsonb,jsonb,text) to authenticated, service_role;
revoke execute on function public.zella_stripe_publish_plan_target(billing_plan_changes,timestamptz) from public, anon, authenticated;

commit;
