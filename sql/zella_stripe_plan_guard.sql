-- Zella Voice: a business paying through Stripe gets plan changes only through Stripe (CodeRabbit on PRs #155 and #157,
-- 30 Nov 2026). zella_admin_plan_save refused nothing for a business with a live Stripe subscription, so the setup
-- wizard's Plan & pricing step (and the business page's Change plan, which opens it) could save a local plan version
-- that Stripe never bills. Default chosen pending the owner's decision (the most conservative: refuse rather than
-- guess): the save is refused with STRIPE_PLAN_MANAGED; such a change goes through zella_admin_plan_change_start.
-- zella_admin_plan_get also says stripe_managed, so the page can say why. Both functions are changed in place only
-- from production's known versions (checked read only 30 Nov 2026) or sql/zella_plan_catalog_lock.sql's (right before
-- this file in docs/admin/deploy-order.txt; added 5 Dec 2026: the same two edits, the refusal still comes before
-- anything is saved, a Custom price request included), and each change is checked after it is made.
-- Rollback: sql/rollback/zella_stripe_plan_guard_rollback.sql
begin;
do $$
declare sig regprocedure; body_hash text; v_want text;
  -- body md5 found -> body md5 after the edit: production's, and sql/zella_plan_catalog_lock.sql's
  save_bases constant jsonb := '{"3d8ad0a8b049dc1d03fb8399ee076ccc": "86a847c385e0efce5035e38c25313715",
                                 "a29651904dab66ada3b4aa757db60955": "acb07242a7ac9bbe057479e3b91a0fe2"}';
  get_bases constant jsonb := '{"0211787ba6c74cef30979ea8d440d452": "f44114661c9f159b53b7d2ef44335212",
                                "4999f3e4fc3b69ac3a7a0d07917057c0": "d5afbad0c2fabbafc8a0e133b5b1d27d"}';
begin
  sig := 'public.zella_admin_plan_save(uuid,jsonb,jsonb,text)'::regprocedure;
  select md5(prosrc) into body_hash from pg_proc where oid = sig;
  if save_bases ? body_hash then
    v_want := save_bases ->> body_hash;
    execute replace(pg_get_functiondef(sig), $old$  for x in select * from jsonb_array_elements(w) loop$old$, $new$  -- Serialize new versions with subscription creation (foreign key) and provider/status updates.
  perform 1 from public.businesses where id = p_business_id for update;
  perform 1 from public.subscriptions where business_id = p_business_id for update;
  if exists (select 1 from public.subscriptions where business_id = p_business_id and provider = 'stripe' and status not in ('cancelled', 'expired')) then
    raise exception 'STRIPE_PLAN_MANAGED';
  end if;
  for x in select * from jsonb_array_elements(w) loop$new$);
    select md5(prosrc) into body_hash from pg_proc where oid = sig;
    if body_hash <> v_want then raise exception 'PATCH_FAILED: %', sig; end if;
  elsif not exists (select 1 from jsonb_each_text(save_bases) b where b.value = body_hash) then
    raise exception 'VERSION_MISMATCH: %', sig;
  end if;
  sig := 'public.zella_admin_plan_get(uuid)'::regprocedure;
  select md5(prosrc) into body_hash from pg_proc where oid = sig;
  if get_bases ? body_hash then
    v_want := get_bases ->> body_hash;
    execute replace(pg_get_functiondef(sig), $old$  return jsonb_build_object('can_edit', public.zella_admin_can('billing.manage'),$old$, $new$  return jsonb_build_object('can_edit', public.zella_admin_can('billing.manage'),
    'stripe_managed', exists (select 1 from public.subscriptions where business_id = p_business_id and provider = 'stripe' and status not in ('cancelled', 'expired')),$new$);
    select md5(prosrc) into body_hash from pg_proc where oid = sig;
    if body_hash <> v_want then raise exception 'PATCH_FAILED: %', sig; end if;
  elsif not exists (select 1 from jsonb_each_text(get_bases) b where b.value = body_hash) then
    raise exception 'VERSION_MISMATCH: %', sig;
  end if;
end $$;
commit;
