-- Rollback of sql/zella_plan_step_guard.sql: puts zella_plan_evaluate_internal, zella_plan_evaluate,
-- zella_admin_plan_save, zella_admin_plan_get, zella_admin_custom_plan_decide, zella_admin_approvals_page,
-- zella_admin_discount_policy_save, zella_discount_approval_request and zella_admin_plan_discount_set back exactly as archived, drops zella_plan_step_options,
-- zella_business_actuals, zella_can_see_costs, zella_billing_checkout_in_flight and the four-argument
-- zella_admin_custom_plan_decide (the approver's written reason), and restores the discount
-- threshold (value and column default, or no default at all) that was in force before. Keeps every plan version, Custom request (with its
-- reason) and discount approval: nothing is deleted (DB-4); a discount entered meanwhile keeps waiting for its approver.
-- Refuses (ROLLBACK_DRIFT) if a function is neither that file's version nor the one it replaced, if an archived
-- original is missing (the discount threshold's too, while that file is applied), or if the threshold's value or column
-- default was changed since (both can only be 0 while that file is applied), or if the archive table is missing while
-- that file's helpers are still installed (the functions that call them would be left calling dropped helpers). Runs only at read committed
-- (ISOLATION_REQUIRED) and takes the billing chain lock first (docs/admin/DEPLOY_ORDER.md).
-- Roll back the web app that reads stripe_managed first: without that answer the plan step is read only. Run before
-- rolling back sql/zella_pricing_versions.sql and the rest of the Plans and offers chain (newest first). Safe to run twice.
begin;
-- read committed only, so the version check after the lock sees what an earlier apply or rollback committed
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));   -- the billing chain lock: one apply or rollback of the chain at a time (docs/admin/DEPLOY_ORDER.md)

do $$
declare s text; d text; a jsonb;
  -- [the version before that file, that file's version]
  known constant jsonb := '{
    "public.zella_plan_evaluate_internal(jsonb)": ["4471415fa820f2989957f50521a6d2f5", "8374ce32766ae16d1f6f23f7edf5b098"],
    "public.zella_plan_evaluate(jsonb)": ["5600b52b78fae899728f2b7ec97b22d8", "8e8aac29b2af7049ff42563941865d39"],
    "public.zella_admin_plan_save(uuid,jsonb,jsonb,text)": ["6447fcf1487134aa0b22cc1b07c6911d", "cd933153048125f9e3973829538ed054"],
    "public.zella_admin_plan_get(uuid)": ["667ee782ea52c23eee80b8efb94aaf3f", "f69e75dc15d056a321086ab9bdbbe42a"],
    "public.zella_admin_custom_plan_decide(uuid,text,text)": ["165fca3d1e636f76ff5651154a3cb00b", "2e447fd831f96b62a2c12cb6b79f2599"],
    "public.zella_admin_approvals_page(jsonb)": ["e1fc20f4c526a7c089919d8db004019b", "464d1b21630557eff78caeba16f14e64"],
    "public.zella_admin_discount_policy_save(jsonb)": ["1d0158d5e78d19293b4b42633c3d6d0a", "067da21422ab7713a12054700d815203"],
    "public.zella_discount_approval_request(uuid,text,uuid,uuid,integer,bigint,text,uuid)": ["33ce4cf01c5ea5cc29a4609d220eb6ab", "0d86e2ef3e0a25489c054d5d548b3f8d"],
    "public.zella_admin_plan_discount_set(uuid,integer,text)": ["607ffb394eb043ec388a537565c4d6f6", "a96e5766eb4cbc88e705ada6a2c105dc"]
  }';
begin
  -- no archive table: nothing of that file can be put back. Done only when none of its helpers is installed; otherwise
  -- refuse, since the drops below would leave its functions calling helpers that are gone (CodeRabbit on #227)
  if to_regclass('public.zella_function_archive') is null then
    if exists (select 1 from unnest(array['public.zella_plan_step_options()', 'public.zella_business_actuals(uuid)', 'public.zella_can_see_costs()',
                                          'public.zella_billing_checkout_in_flight(uuid)', 'public.zella_admin_custom_plan_decide(uuid,text,text,text)']) h
                where to_regprocedure(h) is not null) then
      raise exception 'ROLLBACK_DRIFT: the function archive is missing while zella_plan_step_guard.sql''s helpers are installed';
    end if;
    return;
  end if;
  -- every check first, then every change
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is null or md5(pg_get_functiondef(s::regprocedure)) not in (known -> s ->> 0, known -> s ->> 1) then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_plan_step_guard.sql made', s;
    end if;
    if md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 1 and not exists (select 1 from public.zella_function_archive
         where migration = 'zella_plan_step_guard' and signature = s and definition_md5 = known -> s ->> 0) then
      raise exception 'ROLLBACK_DRIFT: the archived % is missing', s;
    end if;
  end loop;
  if to_regprocedure('public.zella_plan_step_options()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_plan_step_options()'))) <> 'dc6e24b050abc34ffacd2d8e2a7552aa' then
    raise exception 'ROLLBACK_DRIFT: zella_plan_step_options changed after zella_plan_step_guard.sql made it';
  end if;
  if to_regprocedure('public.zella_business_actuals(uuid)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_business_actuals(uuid)'))) <> '404374e151560a3adb00d1fa2434a996' then
    raise exception 'ROLLBACK_DRIFT: zella_business_actuals changed after zella_plan_step_guard.sql made it';
  end if;
  if to_regprocedure('public.zella_can_see_costs()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_can_see_costs()'))) <> '1d6671eb7a8743ddddaf293b3eae9992' then
    raise exception 'ROLLBACK_DRIFT: zella_can_see_costs changed after zella_plan_step_guard.sql made it';
  end if;
  if to_regprocedure('public.zella_billing_checkout_in_flight(uuid)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_billing_checkout_in_flight(uuid)'))) <> 'c43f2a61202b650b095159402d088569' then
    raise exception 'ROLLBACK_DRIFT: zella_billing_checkout_in_flight changed after zella_plan_step_guard.sql made it';
  end if;
  if to_regprocedure('public.zella_admin_custom_plan_decide(uuid,text,text,text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_admin_custom_plan_decide(uuid,text,text,text)'))) <> '49bab5399c6f4bc2090751369626149a' then
    raise exception 'ROLLBACK_DRIFT: the four-argument zella_admin_custom_plan_decide changed after zella_plan_step_guard.sql made it';
  end if;
  select definition::jsonb into a from public.zella_function_archive
   where migration = 'zella_plan_step_guard' and signature = 'data:billing_discount_policy.approval_above_bp';
  -- while that file is applied (a function is its version) the threshold's archive entry must be there: without it the
  -- functions would go back and the threshold would stay at 0
  if a is null and exists (select 1 from jsonb_object_keys(known) k
                            where md5(pg_get_functiondef(k::regprocedure)) = known -> k ->> 1) then
    raise exception 'ROLLBACK_DRIFT: the archived discount threshold is missing';
  end if;
  if a is not null and (select approval_above_bp from public.billing_discount_policy where id) <> 0 then
    raise exception 'ROLLBACK_DRIFT: the discount threshold changed after zella_plan_step_guard.sql set it to 0';
  end if;
  if a is not null and (select column_default from information_schema.columns where table_schema = 'public'
                          and table_name = 'billing_discount_policy' and column_name = 'approval_above_bp') is distinct from '0' then
    raise exception 'ROLLBACK_DRIFT: the discount threshold''s default changed after zella_plan_step_guard.sql set it to 0';
  end if;

  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 0 then continue; end if;
    select definition into d from public.zella_function_archive
     where migration = 'zella_plan_step_guard' and signature = s and definition_md5 = known -> s ->> 0;
    execute d;
    if md5(pg_get_functiondef(s::regprocedure)) <> known -> s ->> 0 then raise exception 'ROLLBACK_FAILED: %', s; end if;
  end loop;
  if a is not null then
    update public.billing_discount_policy set approval_above_bp = (a ->> 'value')::int where id;
    -- the default exactly as it was: none at all, or its own expression text (CodeRabbit on #227)
    if a ->> 'default' is null then
      alter table public.billing_discount_policy alter column approval_above_bp drop default;
    else
      execute format('alter table public.billing_discount_policy alter column approval_above_bp set default %s', a ->> 'default');
    end if;
  end if;
  delete from public.zella_function_archive where migration = 'zella_plan_step_guard';
end $$;

drop function if exists public.zella_plan_step_options();
drop function if exists public.zella_business_actuals(uuid);
-- after the functions that call it are restored above
drop function if exists public.zella_can_see_costs();
drop function if exists public.zella_billing_checkout_in_flight(uuid);
-- after the three-argument zella_admin_custom_plan_decide is restored above (it no longer calls this one)
drop function if exists public.zella_admin_custom_plan_decide(uuid, text, text, text);

commit;
