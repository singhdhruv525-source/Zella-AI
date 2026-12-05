-- Rollback of sql/zella_stripe_plan_guard.sql: restores zella_admin_plan_save and zella_admin_plan_get exactly (back to
-- the versions it was applied to: production's of 30 Nov 2026, or sql/zella_plan_catalog_lock.sql's), refusing any
-- other version, and checks each restore.
begin;
do $$
declare sig regprocedure; body_hash text; v_want text;
  -- body md5 after that file's edit -> the body md5 it was applied to
  save_mine constant jsonb := '{"86a847c385e0efce5035e38c25313715": "3d8ad0a8b049dc1d03fb8399ee076ccc",
                                "acb07242a7ac9bbe057479e3b91a0fe2": "a29651904dab66ada3b4aa757db60955"}';
  get_mine constant jsonb := '{"f44114661c9f159b53b7d2ef44335212": "0211787ba6c74cef30979ea8d440d452",
                               "d5afbad0c2fabbafc8a0e133b5b1d27d": "4999f3e4fc3b69ac3a7a0d07917057c0"}';
begin
  sig := 'public.zella_admin_plan_save(uuid,jsonb,jsonb,text)'::regprocedure;
  select md5(prosrc) into body_hash from pg_proc where oid = sig;
  if save_mine ? body_hash then
    v_want := save_mine ->> body_hash;
    execute replace(pg_get_functiondef(sig), $old$  -- Serialize new versions with subscription creation (foreign key) and provider/status updates.
  perform 1 from public.businesses where id = p_business_id for update;
  perform 1 from public.subscriptions where business_id = p_business_id for update;
  if exists (select 1 from public.subscriptions where business_id = p_business_id and provider = 'stripe' and status not in ('cancelled', 'expired')) then
    raise exception 'STRIPE_PLAN_MANAGED';
  end if;
  for x in select * from jsonb_array_elements(w) loop$old$, $new$  for x in select * from jsonb_array_elements(w) loop$new$);
    select md5(prosrc) into body_hash from pg_proc where oid = sig;
    if body_hash <> v_want then raise exception 'ROLLBACK_FAILED: %', sig; end if;
  elsif not exists (select 1 from jsonb_each_text(save_mine) b where b.value = body_hash) then
    raise exception 'VERSION_MISMATCH: %', sig;
  end if;
  sig := 'public.zella_admin_plan_get(uuid)'::regprocedure;
  select md5(prosrc) into body_hash from pg_proc where oid = sig;
  if get_mine ? body_hash then
    v_want := get_mine ->> body_hash;
    execute replace(pg_get_functiondef(sig), $old$  return jsonb_build_object('can_edit', public.zella_admin_can('billing.manage'),
    'stripe_managed', exists (select 1 from public.subscriptions where business_id = p_business_id and provider = 'stripe' and status not in ('cancelled', 'expired')),$old$, $new$  return jsonb_build_object('can_edit', public.zella_admin_can('billing.manage'),$new$);
    select md5(prosrc) into body_hash from pg_proc where oid = sig;
    if body_hash <> v_want then raise exception 'ROLLBACK_FAILED: %', sig; end if;
  elsif not exists (select 1 from jsonb_each_text(get_mine) b where b.value = body_hash) then
    raise exception 'VERSION_MISMATCH: %', sig;
  end if;
end $$;
commit;
