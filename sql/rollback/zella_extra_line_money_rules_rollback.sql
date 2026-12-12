-- Rollback of sql/zella_extra_line_money_rules.sql: puts the fourteen replaced functions back exactly (from the archive),
-- gives the business owner's two argument confirm back (with its grants), drops the new functions, the attempt key
-- columns and their index, and puts the reason codes back without VOID_FAILED.
-- Exact: refuses (ROLLBACK_DRIFT) if a function that file made or replaced is neither its version nor the one it
-- replaced, and (ROLLBACK_HAS_DATA) once any line has used an attempt key or carries VOID_FAILED (billing data: a person
-- decides, DB-4). Changes nothing when it refuses. Safe to run twice. zella_stripe_on_customer_subscription_updated
-- goes back to sql/zella_stripe_owner_pay.sql's version, which the file was applied on (4 Dec 2026); run it before
-- owner-pay's rollback (which, when this file keeps paid-extra history, takes only owner-pay's changes out of the shared
-- handler; this rollback then restores location_number_billing's version). Takes the billing chain lock first.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));   -- the billing chain lock: one apply or rollback of the chain at a time (docs/admin/DEPLOY_ORDER.md)

do $$
declare s text; d text; v_has boolean;
  known jsonb := '{
    "public.zella_extra_line_begin(uuid)": ["2f04981582edfc0397c520e6ef19fcb4", "3fbf1b0438b2f4b34453d211c676b8b8"],
    "public.zella_owner_extra_lines(uuid)": ["5874e40d83783f223efe3c3e0c5ce619", "cf5d80069bbab6fc7920d5c3963f141e"],
    "public.zella_owner_extra_line_refresh(uuid,uuid)": ["6954a03643c8493d506cf566add47f4e", "1170573cf178d920a5a28c024d48cdd6"],
    "public.zella_stripe_after_extra_update(billing_outbox)": ["8168dc9ccd1c45119e0a342e6418ee3b", "68cc835f35c305ef2bce824e20a83bc3"],
    "public.zella_stripe_after_extra_void(billing_outbox)": ["21e2c7371b530b45f94c617ab5c13396", "f148ea9afca1930880d9af9dee14f6c9"],
    "public.zella_extra_line_refund_late(uuid,jsonb,jsonb,text)": ["dea23097fe31b6d521ec5280b4f5a6f1", "9fe76b8ab6ed22322960858a9b951e94"],
    "public.zella_stripe_grant_extra_line(jsonb,jsonb)": ["294fb958ef93bb5177a4947f3a3af74a", "f21244ecaff60ef4cd4283fac8fd4966"],
    "public.zella_extra_line_invoice_trg()": ["b59ca9cc3b0210275641764de0a9767f", "b00b2095e3726cf67b92321084389364"],
    "public.zella_stripe_on_invoice_payment_action_required(billing_events,jsonb)": ["a20c53a31d29fd9a6c5562e1936f0edf", "79fba1e1a20dfa10a25a6243421722f8"],
    "public.zella_stripe_on_invoice_payment_failed(billing_events,jsonb)": ["ea433b09813c3176bb3b408dba00794f", "34d69f1abca531e6b669a6ef86e656ab"],
    "public.zella_stripe_on_customer_subscription_updated(billing_events,jsonb)": ["9042c946437586ef1d83865854cb3221", "e64306267ea6a37c57961973e2575d95"],
    "public.zella_extra_line_end(uuid,text)": ["d539c9d572e4e5e1d2494cb4650f71cc", "29f33d6cc100414429503af11ba3072d"],
    "public.zella_stripe_after_schedule(billing_outbox)": ["fb36544d84d2ebdba043712a3d506212", "7d2aa47f22bcdcac52cb4f524782d9fd"],
    "public.zella_extra_line_expire_due()": ["1f40db5171934fe4b4ccf2891ffcebdd", "67edec3cd15d5c80a55bc5b03b62bd94"]
  }';
  owned constant jsonb := '{
    "public.zella_extra_auto_debit_on(uuid)": "a278b9bfd02cf1e80cef37cb0159db4c",
    "public.zella_extra_attempt_key(jsonb)": "a2fe8926c1ddc1084c27323826a3c3ea",
    "public.zella_extra_line_void_stray(billing_extra_lines,text)": "800d72303151c553603841cb58d66720",
    "public.zella_extra_line_invoice_problem(jsonb,text)": "9d1e5cb376370a14ddbf18d9eb7bd94e",
    "public.zella_extra_line_refund_payment(uuid,jsonb,jsonb,text,text)": "d2f3fdb42944e7403e6f986efb865798",
    "public.zella_extra_schedule_phases(billing_plan_changes)": "bc72e3c0db99da7539faef3717897249",
    "public.zella_owner_extra_line_confirm(uuid,uuid,bigint)": "9bd772d2e29d395e956b450bbfdfacd0",
    "public.zella_stripe_failed_extra_void(billing_outbox)": "6ee5653e2567d45b68af05efd3f3d669",
    "public.zella_stripe_failed_extra_schedule(billing_outbox)": "2e06eb4b28250b3eacbe60c34bb079ad"
  }';
  v_confirm constant text := 'public.zella_owner_extra_line_confirm(uuid,uuid)';
begin
  -- owner-pay rolled back under this file (its recovery path, sql/rollback/zella_stripe_owner_pay_rollback.sql): the handler
  -- is this file's own version on location_number_billing's (3e960066…), and the archive holds that starting version
  if md5(pg_get_functiondef('public.zella_stripe_on_customer_subscription_updated(billing_events,jsonb)'::regprocedure)) = '3e960066d55e1f48c43fab6edc3e5a98' then
    known := jsonb_set(known, '{"public.zella_stripe_on_customer_subscription_updated(billing_events,jsonb)"}', '["2fb9b5068310359f6e63b2188a26b961", "3e960066d55e1f48c43fab6edc3e5a98"]');
  -- a retry after that path already ran (owner-pay rolled back, this rollback done, its archive gone): the handler is
  -- location_number_billing's again, which is where this rollback leaves it, so nothing changes (safe to run twice)
  elsif md5(pg_get_functiondef('public.zella_stripe_on_customer_subscription_updated(billing_events,jsonb)'::regprocedure)) = '2fb9b5068310359f6e63b2188a26b961'
        and not exists (select 1 from public.zella_function_archive where migration = 'zella_extra_line_money_rules') then
    known := jsonb_set(known, '{"public.zella_stripe_on_customer_subscription_updated(billing_events,jsonb)"}', '["2fb9b5068310359f6e63b2188a26b961", "restored"]');
  end if;
  -- check everything first, so a refusal changes nothing
  for s in select jsonb_object_keys(known) loop
    d := md5(pg_get_functiondef(s::regprocedure));
    if d <> known -> s ->> 0 and d <> known -> s ->> 1 then raise exception 'ROLLBACK_DRIFT: % is not a version zella_extra_line_money_rules.sql knows', s; end if;
    if d = known -> s ->> 1 and not exists (select 1 from public.zella_function_archive where migration = 'zella_extra_line_money_rules' and signature = s and definition_md5 = known -> s ->> 0) then
      raise exception 'ROLLBACK_DRIFT: the archived % is missing', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_extra_line_money_rules.sql made', s;
    end if;
  end loop;
  if to_regprocedure(v_confirm) is null and not exists (select 1 from public.zella_function_archive where migration = 'zella_extra_line_money_rules' and signature = v_confirm) then
    raise exception 'ROLLBACK_DRIFT: the archived % is missing', v_confirm;
  end if;
  lock table public.billing_extra_lines in access exclusive mode;   -- held until commit
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'billing_extra_lines' and column_name = 'attempt_key') then
    execute 'select exists (select 1 from public.billing_extra_lines where attempt_no > 0 or attempt_key is not null or failure_code = ''VOID_FAILED'')' into v_has;
    if v_has then raise exception 'ROLLBACK_HAS_DATA: extra lines have attempt keys or VOID_FAILED; a person decides what to keep'; end if;
  end if;

  -- functions back
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 0 then continue; end if;
    select definition into d from public.zella_function_archive where migration = 'zella_extra_line_money_rules' and signature = s and definition_md5 = known -> s ->> 0;
    execute d;
  end loop;
  drop function if exists public.zella_owner_extra_line_confirm(uuid, uuid, bigint);
  if to_regprocedure(v_confirm) is null then
    select definition into d from public.zella_function_archive where migration = 'zella_extra_line_money_rules' and signature = v_confirm;
    execute d;
    revoke execute on function public.zella_owner_extra_line_confirm(uuid, uuid) from public, anon;
    grant execute on function public.zella_owner_extra_line_confirm(uuid, uuid) to authenticated, service_role;
  end if;
  drop function if exists public.zella_extra_line_invoice_problem(jsonb, text);
  drop function if exists public.zella_extra_line_void_stray(public.billing_extra_lines, text);
  drop function if exists public.zella_extra_line_refund_payment(uuid, jsonb, jsonb, text, text);
  drop function if exists public.zella_extra_schedule_phases(public.billing_plan_changes);
  drop function if exists public.zella_stripe_failed_extra_void(public.billing_outbox);
  drop function if exists public.zella_stripe_failed_extra_schedule(public.billing_outbox);
  drop function if exists public.zella_extra_attempt_key(jsonb);
  drop function if exists public.zella_extra_auto_debit_on(uuid);

  -- the table as it was
  alter table public.billing_extra_lines drop constraint if exists billing_extra_lines_failure_code_check;
  alter table public.billing_extra_lines add constraint billing_extra_lines_failure_code_check
    check (failure_code in ('PAYMENT_FAILED', 'PAYMENT_NEEDS_ACTION', 'PAYMENT_NOT_COMPLETED', 'STRIPE_REFUSED', 'NOT_PAID',
                            'CANCELLED_BY_OWNER', 'LATE_PAYMENT_REFUNDED', 'LOCATION_NOT_CREATED'));
  drop index if exists public.billing_extra_lines_attempt_key;
  alter table public.billing_extra_lines drop column if exists attempt_key;
  alter table public.billing_extra_lines drop column if exists attempt_no;
  delete from public.zella_function_archive where migration = 'zella_extra_line_money_rules';
end $$;

commit;
