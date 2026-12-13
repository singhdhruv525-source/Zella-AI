-- Rollback of sql/zella_plan_change_on_effect.sql (DB-4, NN-10). Restores the twelve functions it replaced exactly (from
-- zella_function_archive), drops the six it made, and puts billing_plan_changes back as it was (to_plan_id required,
-- the added columns, constraints and indexes removed). Exact: refuses (ROLLBACK_DRIFT) if any function that file made
-- differs from its version. Never deletes customer data: refuses (ROLLBACK_HAS_DATA) while a change started by tier, or
-- a plan version written or restored by this flow, exists; a person decides what to keep. Safe to run twice.
-- Roll back sql/zella_owner_plan_change.sql first (it uses this file's functions): ROLLBACK_ORDER otherwise.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text; v_has boolean;
  mine constant jsonb := '{
    "public.zella_billing_plan_current(uuid)": "f43971ed6a43fadfef9c775609be3137",
    "public.zella_admin_plan_change_start(uuid,uuid,text)": "d0dd9a5b2aeaeb83933ddecfdb060447",
    "public.zella_plan_change_next(uuid)": "b49324e68a9692d596db2af4e91515a6",
    "public.zella_stripe_after_change_price(billing_outbox)": "f4c3963e3f3bfcd631d2ac8ee5137a4d",
    "public.zella_owner_plan_change(uuid)": "0f2e6adb87e272b6b08d692d0a5a9230",
    "public.zella_owner_plan_change_confirm(uuid,uuid)": "d42877cb47dc7d92d678690128501918",
    "public.zella_stripe_grant_plan_change_paid(jsonb,jsonb)": "cf56504c05ab69677dc3d174228e8880",
    "public.zella_stripe_after_schedule(billing_outbox)": "8c10d80e467b22447c9eb3bbd9d72ac2",
    "public.zella_extra_schedule_phases(billing_plan_changes)": "0a2f0c0b7bb2086fe045c29ed04cb60a",
    "public.zella_stripe_on_customer_subscription_updated(billing_events,jsonb)": "f3cc69be3959cba672e57684a2108ff6",
    "public.zella_admin_plan_change_cancel(uuid,text)": "d6c7c8c0ee8d818ee6efa6fa88446a7b",
    "public.zella_stripe_after_schedule_release(billing_outbox)": "f7e0e7aa59b1d788786f93d12808fe0d",
    "public.zella_plan_change_target(uuid,text,business_plans)": "f0fb2dd46f1f07c64b74c274adce9e79",
    "public.zella_plan_change_begin(uuid,text,text,text,uuid)": "21a11af44806c6f33327e7ed3cf9293a",
    "public.zella_plan_change_write_version(uuid,timestamp with time zone)": "01785dc7ab1dfd5361ff7bdd5088961c",
    "public.zella_plan_change_restore(uuid)": "9c5bdc3a89c305ca8d6504aa913befac",
    "public.zella_plan_change_tell_team(uuid,text)": "70e16d34d7bbe26afe655d37a6b5fc48",
    "public.zella_plan_change_release(uuid,text,uuid)": "8241a58ea2b8519e49b97d9636581bce",
    "public.zella_plan_change_subscription_ok(uuid)": "4156fcbd6f742f2d16f8519dd457b18b"
  }';
begin
  if to_regclass('public.plan_change_verifications') is not null then raise exception 'ROLLBACK_ORDER: roll back sql/zella_owner_plan_change.sql first'; end if;
  if not exists (select 1 from public.zella_function_archive where migration = 'zella_plan_change_on_effect') then
    -- already rolled back (or never applied): nothing of this file is left
    if to_regprocedure('public.zella_plan_change_begin(uuid,text,text,text,uuid)') is null then return; end if;
    raise exception 'ROLLBACK_DRIFT: this file''s functions exist but the archived versions are missing';
  end if;
  for s in select jsonb_object_keys(mine) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> mine ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_plan_change_on_effect.sql made', s;
    end if;
  end loop;
  lock table public.billing_plan_changes in access exclusive mode;
  lock table public.business_plans in share row exclusive mode;
  select exists (select 1 from public.billing_plan_changes where to_values is not null or to_plan_id is null or origin <> 'admin')
      or exists (select 1 from public.business_plans where idempotency_key like 'plan-change:%' or idempotency_key like 'plan-change-restore:%')
      or exists (select 1 from public.billing_stripe_links where local_kind = 'plan_change_price')
    into v_has;
  if v_has then raise exception 'ROLLBACK_HAS_DATA: plan changes made by tier exist; a person decides what to keep'; end if;
  -- the replaced functions, exactly as they were
  for s in select signature from public.zella_function_archive where migration = 'zella_plan_change_on_effect' loop
    execute (select definition from public.zella_function_archive where migration = 'zella_plan_change_on_effect' and signature = s);
  end loop;
  -- the functions this file made (not in the archive)
  for s in select jsonb_object_keys(mine) loop
    if not exists (select 1 from public.zella_function_archive where migration = 'zella_plan_change_on_effect' and signature = s)
       and to_regprocedure(s) is not null then
      execute format('drop function %s', s::regprocedure);
    end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_plan_change_on_effect';
end $$;

alter table public.billing_plan_changes drop constraint if exists billing_plan_changes_target_check;
alter table public.billing_plan_changes drop constraint if exists billing_plan_changes_origin_check;
alter table public.billing_plan_changes drop constraint if exists billing_plan_changes_id_business_key;
drop index if exists public.billing_plan_changes_business_idx;
drop index if exists public.billing_plan_changes_restore_idx;
alter table public.billing_plan_changes drop column if exists to_tier, drop column if exists to_interval, drop column if exists to_values,
  drop column if exists catalog_version, drop column if exists to_price_cents, drop column if exists to_stripe_price,
  drop column if exists origin, drop column if exists restore_plan_id;
alter table public.billing_plan_changes alter column to_plan_id set not null;
commit;
