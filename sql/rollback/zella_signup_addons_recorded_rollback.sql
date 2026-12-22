-- Zella Voice: undo sql/zella_signup_addons_recorded.sql exactly. Its 10 replaced functions come back from zella_function_archive
-- (the versions it was applied over); its new functions, two triggers, index and five columns are dropped. Refuses, changing nothing:
--   ROLLBACK_DRIFT            a function is neither that file's version nor the one before it
--   ROLLBACK_ARCHIVE_MISSING  that file's version is installed but its archived original is gone or changed
--   ROLLBACK_IN_USE           an add-on paid at sign-up is recorded
-- Run it before sql/rollback/zella_stripe_retry_hold_rollback.sql. Read committed only, under the zella_schema_change and
-- zella_billing_chain locks. Safe to run twice. Verify: tests/signup_addons_recorded/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));
set local lock_timeout = '2s';
do $$
declare s text; v_live text; v_used boolean; a record; m constant text := 'zella_signup_addons_recorded';
  known constant jsonb := '{
    "public.zella_stripe_grant_signup_capture(billing_events,jsonb,billing_stripe_links)": ["ff1def611d212df1c840b121bef6428b", "3823d2644aa112e3236efc6cd9bb6ddd"],
    "public.zella_stripe_after_signup_subscription(billing_outbox)": ["9d1fb05420fdc2de62bd370fb73af514", "7971b90062311d3838c43107206931a3"],
    "public.zella_stripe_on_customer_subscription_updated(billing_events,jsonb)": ["862950b5848204451a4823a0bee162ce", "ed3c1a776bb98a4cf765e0978f75f70a"],
    "public.zella_billing_outbox_result(uuid,boolean,text,jsonb,text,boolean,boolean,integer)": ["4c48ef1b713513ce1af656df17f78822", "76e5841543dfbfa9e91a4a853986e15f"],
    "public.zella_renewal_stripe_items(uuid)": ["c795c205e006fb53c7e627d8b9493e45", "0875117eda0632a562d8ee6fae912d3c"],
    "public.zella_schedule_phases(uuid,jsonb,text,text,text,text,boolean)": ["ef61a82f0a0a8512828e2bf8f951245d", "3cf976699a62a8886b52598de0402522"],
    "public.zella_admin_business_addons_set(uuid,jsonb,text,text)": ["0cdd4ee32d8493802cf3e155e8686fff", "c0788e2e97fed043a9eec80d38065a5c"],
    "public.zella_admin_setup_save_addons(uuid,jsonb,text)": ["7f16f8e4b06e980372abc48aa863ff61", "5eea378fee469f0b71dbc00c120317e0"],
    "public.zella_business_addons_plan_trg()": ["51a593c361f170a895aede4a1e3a7209", "c52ac7f49e4d1d2c5fe64c0f646b37af"],
    "public.zella_plan_change_restore(uuid)": ["9c5bdc3a89c305ca8d6504aa913befac", "bc2746a225c81356948da6b799daa726"]
  }';
  owned constant jsonb := '{
    "public.zella_addon_stripe_price(uuid)": "e30bf3178efaa132f55a2a01f7979459",
    "public.zella_addon_paid_until(uuid)": "3411fccc9334ddee316f26b22b5c6bfd",
    "public.zella_addon_paid_ahead(uuid,text)": "dfd626a4cad879c6ffcc1e0ce6846517",
    "public.zella_addon_leaving(uuid)": "b7826a8444b5d596fc7d16ff9fa12c58",
    "public.zella_addon_stripe_audit(business_addons,text,jsonb)": "e26ddff3ac80c8ad291085e92183b825",
    "public.zella_signup_addons_record(uuid)": "89c62712a0c2e49ac53357f6fad8ee6e",
    "public.zella_addon_stripe_next(uuid)": "0960db3d80d5fc6a9168f6214fd9c4ee",
    "public.zella_addon_stripe_want(uuid,boolean,text)": "807115fb52657a26139ca23ab632d2b0",
    "public.zella_addon_billed_change(business_addons,integer)": "efa9f7e1c38fe1c68de95aa882ddc457",
    "public.zella_addon_stripe_off(uuid,jsonb)": "e60e2ac21288f252c79344c12070a550",
    "public.zella_addon_stripe_back(uuid,text)": "3c908f1914c4a75847de4f2a5ea78bc9",
    "public.zella_stripe_after_addon_end(billing_outbox)": "8b4233808740a21fd4bfac1072b7687c",
    "public.zella_stripe_after_addon_schedule(billing_outbox)": "9e1e45b67adeb2258152c50d540601f7",
    "public.zella_stripe_after_addon_resume(billing_outbox)": "1b3ea15a3c8ff0fb78cb2744896dd1b2",
    "public.zella_addon_gone_already(billing_outbox)": "145a09c0bd9c5a72ad565d49a44f813e",
    "public.zella_stripe_failed_addon_end(billing_outbox)": "87a1903963e08e9de3d1d02b5d9461b1",
    "public.zella_stripe_failed_addon_schedule(billing_outbox)": "8ffcecfef2fd149ce1efb9e1d82604b4",
    "public.zella_stripe_failed_addon_resume(billing_outbox)": "ea54d07ef92b9d5057549766dd3e55c5",
    "public.zella_addon_items_seen(uuid,jsonb)": "b671f366bd0a2be4bb45733de636cad0",
    "public.zella_signup_addons_refund_trg()": "b4b53709d35666ec38a92f668b17d448",
    "public.zella_signup_addons_ended_trg()": "928abc8753199f4b4a7395ebc3cdd1ae"
  }';
begin
  -- everything is checked first, so a refusal changes nothing
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is null then raise exception 'ROLLBACK_DRIFT: % is missing', s; end if;
    v_live := md5(pg_get_functiondef(s::regprocedure));
    if v_live = known -> s ->> 1 then
      select definition, definition_md5 into a from public.zella_function_archive where migration = m and signature = s;
      if not found or a.definition_md5 is distinct from known -> s ->> 0 or md5(a.definition) is distinct from known -> s ->> 0 then
        raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived original of % is missing or changed', s;
      end if;
    elsif v_live <> known -> s ->> 0 then
      raise exception 'ROLLBACK_DRIFT: % changed since (md5 %)', s, v_live;
    end if;
  end loop;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then raise exception 'ROLLBACK_DRIFT: % changed since', s; end if;
  end loop;
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'business_addons' and column_name = 'checkout_addon_id') then
    execute 'select exists (select 1 from public.business_addons where checkout_addon_id is not null)' into v_used;
    if v_used then raise exception 'ROLLBACK_IN_USE: an add-on paid at sign-up is recorded; without this file nothing would tell it from the others, so a person decides first'; end if;
  end if;
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 1 then
      select definition, definition_md5 into a from public.zella_function_archive where migration = m and signature = s;
      execute a.definition;
      if md5(pg_get_functiondef(s::regprocedure)) <> known -> s ->> 0 then raise exception 'ROLLBACK_DRIFT: % did not go back exactly', s; end if;
    end if;
  end loop;
  drop trigger if exists zella_signup_addons_refunded on public.payments;
  drop trigger if exists zella_signup_addons_ended on public.subscriptions;
  for s in select jsonb_object_keys(owned) loop execute format('drop function if exists %s', s); end loop;
  drop index if exists public.business_addons_checkout_addon_idx;
  alter table public.business_addons drop constraint if exists business_addons_stripe_check, drop column if exists checkout_addon_id, drop column if exists stripe_on,
    drop column if exists stripe_want, drop column if exists stripe_item, drop column if exists stripe_version;
  delete from public.zella_function_archive where migration = m;
end $$;
commit;
