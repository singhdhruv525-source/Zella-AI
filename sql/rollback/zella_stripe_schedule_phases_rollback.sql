-- Zella Voice: undo sql/zella_stripe_schedule_phases.sql exactly. Its twenty-one replaced functions come back from
-- zella_function_archive (production's versions, read 22 Dec 2026), its fourteen new ones, its columns and its two checks
-- are dropped, and the quote table's own check is back. Refuses, changing nothing:
--   ROLLBACK_DRIFT            a function is neither that file's version nor the original
--   ROLLBACK_ARCHIVE_MISSING  that file's version is installed but its archived original is gone or changed
--   ROLLBACK_IN_USE           a schedule was made, a change failed, or a total was charged with it: billing records a
--                             person decides about (the versions before it can't finish them)
-- After it, a scheduled downgrade fails again (phases[iterations]) and a renewal's schedule drops the add-ons: only for
-- the minutes a fault is being looked at. Read committed only, under the zella_schema_change and zella_billing_chain locks;
-- waits 2 seconds at most for a table lock. Safe to run twice. Verify: tests/stripe_schedule_phases/run.sh.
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
declare s text; v_live text; a record; v_busy boolean; m constant text := 'zella_stripe_schedule_phases';
  known constant jsonb := '{
    "public.zella_extra_schedule_phases(billing_plan_changes)": ["0a2f0c0b7bb2086fe045c29ed04cb60a", "9bc97db7f1f89eaa4c1608732bb59f96"],
    "public.zella_stripe_after_schedule(billing_outbox)": ["39cce7f21d0fed2ad34d8d7274434845", "93af379029a54dee7fe41b55873aa917"],
    "public.zella_extra_line_end(uuid,text)": ["29f33d6cc100414429503af11ba3072d", "e8216c55a1be6819f65e0ee5b2240368"],
    "public.zella_stripe_failed_extra_schedule(billing_outbox)": ["2e06eb4b28250b3eacbe60c34bb079ad", "f674ff53d312854f13e9c366712c425a"],
    "public.zella_stripe_after_schedule_release(billing_outbox)": ["f7e0e7aa59b1d788786f93d12808fe0d", "637c3441d7fa1f5bfb5ab2e7673915a6"],
    "public.zella_stripe_on_customer_subscription_updated(billing_events,jsonb)": ["f3cc69be3959cba672e57684a2108ff6", "862950b5848204451a4823a0bee162ce"],
    "public.zella_stripe_after_renewal_schedule(billing_outbox)": ["f302137f8ecd0f8c563bcc2d5258ccd5", "9272579e57b168ca24bbfc5248e1a739"],
    "public.zella_renewal_change_failed(billing_outbox)": ["852f743e6bbd7bf38098944ce02b317f", "44fa179242e531f82f13433c4b21f104"],
    "public.zella_renewal_change_invoice(jsonb,jsonb)": ["bc32f89b97d00cfbb92e5ec2aef1929e", "1d1236140575f84bff6671bceb210113"],
    "public.zella_stripe_bind_lines(jsonb,uuid)": ["aae29e690f5469f1118b9f83cbe47495", "35a7b46334f3b9c0cd6bbc20e030e8de"],
    "public.zella_extra_line_begin(uuid)": ["3fbf1b0438b2f4b34453d211c676b8b8", "671dd9551536b2cfa60a37e1776df723"],
    "public.zella_owner_extra_line_confirm(uuid,uuid,bigint)": ["9bd772d2e29d395e956b450bbfdfacd0", "247413b9ef1d34d9a8b261e0f2ec0644"],
    "public.zella_plan_change_begin(uuid,text,text,text,uuid)": ["21a11af44806c6f33327e7ed3cf9293a", "8af93a8b3195e5c4e5a018bd1e39d294"],
    "public.zella_owner_renewal_checkout(uuid)": ["7962d19e8a88d9dc568043b984cec771", "2fa09eb04e064ce603d39322674ef47b"],
    "public.zella_owner_renewal_checkout_start(uuid,text,text,jsonb,text,text)": ["b04f0fa1a4f03ef51e8fd1ecbfc233f7", "ec3be66657f9d7381fd353409ef283f9"],
    "public.zella_billing_renewal_paid(billing_events,jsonb,billing_stripe_links)": ["144c8f1a5e86d8ad2c50575ca62a527d", "6fc892e4238e92710977b16e5684b42e"],
    "public.zella_renewal_upgrade_need(uuid,text,text)": ["4e6cdade2481cf408449f443a9ff53ac", "7e159244f6343c805bc516cf88022468"],
    "public.zella_renewal_quote_record(uuid,text,text,bigint,boolean)": ["6c3bdaf2d5d8f7242c99e59cf3676cac", "28293a45ab0ea5e175a90bf3e04ca2ae"],
    "public.zella_stripe_after_renewal_switch(billing_outbox)": ["32548afa02bc4a805a8567a9359cd556", "36fbc4ad4cc883799662dabb6053bf92"],
    "public.zella_renewal_unused(uuid)": ["3d88aa9e2023823206c838dd54a13365", "fc682f2e620df683cf2dc85e7208d77e"],
    "public.zella_billing_outbox_result(uuid,boolean,text,jsonb,text,boolean,boolean,integer)": ["1adcdd5ce49c09f26854121a5561c71f", "e85fc90ac99b0466468f90908edf0015"]
  }';
  owned constant jsonb := '{
    "public.zella_renewal_stripe_items(uuid)": "c795c205e006fb53c7e627d8b9493e45",
    "public.zella_renewal_other_minor(uuid)": "c1f1f148edc71328faab301a473082c1",
    "public.zella_renewal_schedule_waiting(uuid)": "1ddad5ebcda133ac33a5eb83eb1cb1fc",
    "public.zella_stripe_refused(billing_outbox)": "c6b1be0804b00e2c2828a12ae553e11f",
    "public.zella_schedule_discounts(jsonb)": "0ec2fe9adc126963e0dac97a8c62800a",
    "public.zella_schedule_tax_rates(jsonb)": "3e35f33454691e4cdc6d4fcace4037f9",
    "public.zella_schedule_phases(uuid,jsonb,text,text,text,text,boolean)": "ef61a82f0a0a8512828e2bf8f951245d",
    "public.zella_renewal_schedule_phases(renewal_checkouts)": "15e535c75f0128a4637bb426df24c905",
    "public.zella_plan_change_failed_notice(uuid)": "bfe0046c0f2b95dfb0c024a9136173c3",
    "public.zella_plan_change_schedule_failed(uuid,text,uuid)": "2d27e564753261ec1dfdc721798a3721",
    "public.zella_stripe_failed_schedule(billing_outbox)": "edd928bf9e15d156bdd42b674dd909c5",
    "public.zella_extra_schedule_resend(billing_extra_lines)": "491320c2cac898951b4b416414e59e72",
    "public.zella_renewal_change_undo(uuid,text,text,uuid)": "2912d7f2a80eca1a58ccf0bc0d8c6501",
    "public.zella_renewal_choice_with(jsonb,jsonb,jsonb,text,text,bigint,bigint)": "f0b6ea93d50fbd5f3b54bbd1385884a8"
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
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'billing_plan_changes' and column_name = 'stripe_phase') then
    execute 'select exists (select 1 from public.billing_plan_changes where stripe_phase is not null or failure_reason is not null)
                 or exists (select 1 from public.renewal_checkouts where stripe_phase is not null or other_minor <> 0)
                 or exists (select 1 from public.renewal_upgrade_quotes where other_minor <> 0)' into v_busy;
    if v_busy then raise exception 'ROLLBACK_IN_USE: a schedule or a renewal total was made with this file; a person decides first'; end if;
  end if;
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 1 then
      select definition, definition_md5 into a from public.zella_function_archive where migration = m and signature = s;
      execute a.definition;
      if md5(pg_get_functiondef(s::regprocedure)) <> known -> s ->> 0 then raise exception 'ROLLBACK_DRIFT: % did not go back exactly', s; end if;
    end if;
  end loop;
  for s in select jsonb_object_keys(owned) loop execute format('drop function if exists %s', s); end loop;
  delete from public.zella_function_archive where migration = m;
end $$;
alter table public.renewal_checkouts drop constraint if exists renewal_checkouts_other_check;
alter table public.renewal_checkouts drop column if exists stripe_phase, drop column if exists other_items, drop column if exists other_minor;
alter table public.billing_plan_changes drop column if exists stripe_phase, drop column if exists failure_reason;
do $$ begin
  if exists (select 1 from pg_constraint where conrelid = 'public.renewal_upgrade_quotes'::regclass and conname = 'renewal_upgrade_quotes_total_check') then
    alter table public.renewal_upgrade_quotes drop constraint renewal_upgrade_quotes_total_check;
    alter table public.renewal_upgrade_quotes add constraint renewal_upgrade_quotes_check check (total_minor > 0 and total_minor <= plan_minor);
  end if;
end $$;
alter table public.renewal_upgrade_quotes drop column if exists other_minor;
commit;
