-- Zella Voice: a business paying through Stripe gets plan changes only through Stripe (CodeRabbit on PRs #155 and #157,
-- 30 Nov 2026). zella_admin_plan_save refused nothing for a business with a live Stripe subscription, so the setup
-- wizard's Plan & pricing step (and the business page's Change plan, which opens it) could save a local plan version
-- that Stripe never bills. Default chosen pending the owner's decision (the most conservative: refuse rather than
-- guess): the save is refused with STRIPE_PLAN_MANAGED; such a change goes through zella_admin_plan_change_start.
-- zella_admin_plan_get also says stripe_managed, so the page can say why. Both functions are changed in place only
-- from production's known versions (checked read only 30 Nov 2026), and each change is checked after it is made.
-- Rollback: sql/rollback/zella_stripe_plan_guard_rollback.sql
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $zlock$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $zlock$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare sig regprocedure; body_hash text;
begin
  sig := 'public.zella_admin_plan_save(uuid,jsonb,jsonb,text)'::regprocedure;
  select md5(prosrc) into body_hash from pg_proc where oid = sig;
  if body_hash = '3d8ad0a8b049dc1d03fb8399ee076ccc' then
    execute replace(pg_get_functiondef(sig), $old$  for x in select * from jsonb_array_elements(w) loop$old$, $new$  -- Serialize new versions with subscription creation (foreign key) and provider/status updates.
  perform 1 from public.businesses where id = p_business_id for update;
  perform 1 from public.subscriptions where business_id = p_business_id for update;
  if exists (select 1 from public.subscriptions where business_id = p_business_id and provider = 'stripe' and status not in ('cancelled', 'expired')) then
    raise exception 'STRIPE_PLAN_MANAGED';
  end if;
  for x in select * from jsonb_array_elements(w) loop$new$);
    select md5(prosrc) into body_hash from pg_proc where oid = sig;
    if body_hash <> '86a847c385e0efce5035e38c25313715' then raise exception 'PATCH_FAILED: %', sig; end if;
  elsif body_hash <> '86a847c385e0efce5035e38c25313715' then
    raise exception 'VERSION_MISMATCH: %', sig;
  end if;
  sig := 'public.zella_admin_plan_get(uuid)'::regprocedure;
  select md5(prosrc) into body_hash from pg_proc where oid = sig;
  if body_hash = '0211787ba6c74cef30979ea8d440d452' then
    execute replace(pg_get_functiondef(sig), $old$  return jsonb_build_object('can_edit', public.zella_admin_can('billing.manage'),$old$, $new$  return jsonb_build_object('can_edit', public.zella_admin_can('billing.manage'),
    'stripe_managed', exists (select 1 from public.subscriptions where business_id = p_business_id and provider = 'stripe' and status not in ('cancelled', 'expired')),$new$);
    select md5(prosrc) into body_hash from pg_proc where oid = sig;
    if body_hash <> 'f44114661c9f159b53b7d2ef44335212' then raise exception 'PATCH_FAILED: %', sig; end if;
  elsif body_hash <> 'f44114661c9f159b53b7d2ef44335212' then
    raise exception 'VERSION_MISMATCH: %', sig;
  end if;
end $$;
commit;
