-- REQ-BIL-30: Stripe businesses use the existing plan change flow for a saved proposal.
-- A local save cannot create a new version for a Stripe subscription. A replay of an earlier save still works.
-- Checkout completion takes the same business lock and refuses stale first completions.
-- This patch changes only function bodies. Compare these checked-in fingerprints to production before applying.
-- Rollback: sql/rollback/zella_stripe_plan_save_guard_rollback.sql.
begin;

do $$ begin
  if to_regprocedure('public.zella_admin_plan_change_start(uuid,uuid,text)') is null then
    raise exception 'VERSION_MISMATCH: needs zella_stripe_plan_change.sql';
  end if;
end $$;

create function pg_temp.zella_guarded_swap(p_fn regprocedure, p_from_md5 text, p_to_md5 text, p_attrs text, p_from text, p_to text) returns text
language plpgsql as $f$
declare s text; v_attrs text;
begin
  if p_fn is null then raise exception 'VERSION_MISMATCH: a function this file changes is missing'; end if;
  select md5(concat_ws('|', p.prokind, l.lanname, p.prosecdef, p.proleakproof, p.proisstrict, p.proretset, p.provolatile,
           p.proparallel, p.procost, p.prorows, pg_get_function_arguments(p.oid), pg_get_function_result(p.oid),
           coalesce(array_to_string(p.proconfig, ','), ''), p.prosupport::regproc::text, pg_get_userbyid(p.proowner),
           coalesce((select string_agg(a::text, ',' order by a::text) from unnest(p.proacl) a), '')))
    into v_attrs from pg_proc p join pg_language l on l.oid = p.prolang where p.oid = p_fn;
  select prosrc into s from pg_proc where oid = p_fn;
  if v_attrs <> p_attrs then
    raise exception 'VERSION_MISMATCH: % has other settings than the tested version (md5 %); nothing changed', p_fn, v_attrs;
  end if;
  if md5(s) = p_to_md5 then return 'already'; end if;
  if md5(s) <> p_from_md5 then
    raise exception 'VERSION_MISMATCH: % is not the tested version (md5 %); nothing changed', p_fn, md5(s);
  end if;
  if (length(s) - length(replace(s, p_from, ''))) / length(p_from) <> 1 then
    raise exception 'VERSION_MISMATCH: the change point is not exactly once in %', p_fn;
  end if;
  if md5(replace(s, p_from, p_to)) <> p_to_md5 then
    raise exception 'VERSION_MISMATCH: the changed % is not the tested one (md5 %)', p_fn, md5(replace(s, p_from, p_to));
  end if;
  execute replace(pg_get_functiondef(p_fn), p_from, p_to);
  if (select md5(prosrc) from pg_proc where oid = p_fn) <> p_to_md5 then
    raise exception 'VERSION_MISMATCH: % in place is not the expected one after the change', p_fn;
  end if;
  return 'changed';
end $f$;

do $$ begin
  perform pg_temp.zella_guarded_swap('public.zella_admin_plan_save(uuid,jsonb,jsonb,text)',
    '3d8ad0a8b049dc1d03fb8399ee076ccc', '3120ea071e71d83a203af73e4d5a130a', 'f1c0ecef16f4cfad7cdba6652d8aedc9',
$t$  for x in select * from jsonb_array_elements(w) loop$t$,
$t$  -- Serialize against updates to the subscription before creating a new local version.
  perform 1 from public.subscriptions where business_id = p_business_id for update;
  if exists (select 1 from public.subscriptions where business_id = p_business_id and provider = 'stripe') then
    raise exception 'STRIPE_PLAN_CHANGE_REQUIRED';
  end if;
  for x in select * from jsonb_array_elements(w) loop$t$);
  perform pg_temp.zella_guarded_swap('public.zella_stripe_on_checkout_session_completed(public.billing_events,jsonb)',
    '80c817fa0477fa1bfcb7715c26895427', '49a7d509a3a809770ae4b964ba0919db', '9be08cda88dca3d061dc4563057234a5',
$t$  select * into c from public.billing_checkouts where id = l.local_id for update;$t$,
$t$  -- Share the plan save lock before creating or updating the subscription.
  perform pg_advisory_xact_lock(hashtextextended('zella_business_plan:' || l.business_id::text, 0));
  select * into c from public.billing_checkouts where id = l.local_id for update;
  -- A first completion must still match the current plan. An already bound completion may replay.
  if c.id is null or c.business_id is distinct from l.business_id then
    raise exception 'BINDING: checkout is not this business''s';
  end if;
  if (c.stripe_subscription_id is null or c.stripe_subscription_id is distinct from o ->> 'subscription')
     and c.business_plan_id is distinct from (public.zella_billing_plan_current(l.business_id)).id then
    raise exception 'BINDING: checkout plan is no longer current';
  end if;$t$);
  perform pg_temp.zella_guarded_swap('public.zella_admin_plan_get(uuid)',
    '0211787ba6c74cef30979ea8d440d452', '55c25f560694d9cf2b06a5e1ee241b6a', '95c240215cf62a331e08961a7599da92',
$t$  return jsonb_build_object('can_edit', public.zella_admin_can('billing.manage'),
    'settings', public.zella_billing_settings() - 'unit_costs',$t$,
$t$  return jsonb_build_object('can_edit', public.zella_admin_can('billing.manage'),
    'stripe_change', (
      select jsonb_build_object('plan_id', case
        when s.status = 'active' and s.metadata ->> 'stripe_item' is not null
          and b.billing_interval = current_plan.billing_interval and b.price_cents <> current_plan.price_cents
        then b.id end)
      from public.subscriptions s
      left join public.billing_stripe_links k on k.business_id = s.business_id and k.kind = 'price'
        and k.local_kind = 'plan_price' and k.stripe_id = s.metadata ->> 'stripe_price'
      left join public.business_plans current_plan on current_plan.id = k.local_id and current_plan.business_id = s.business_id
      where s.business_id = p_business_id and s.provider = 'stripe'
    ),
    'settings', public.zella_billing_settings() - 'unit_costs',$t$);
end $$;
drop function pg_temp.zella_guarded_swap(regprocedure, text, text, text, text, text);
commit;
