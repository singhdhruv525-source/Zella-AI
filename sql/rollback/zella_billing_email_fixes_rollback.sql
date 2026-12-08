-- Rollback of sql/zella_billing_email_fixes.sql: restores the seven replaced functions exactly (from the archive) and
-- drops the four new triggers and five new functions. Notices already queued stay (they are the record).
-- Refuses (ROLLBACK_DRIFT) if a function that file made or replaced has changed since. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));   -- the billing chain lock: one apply or rollback of the chain at a time (docs/admin/DEPLOY_ORDER.md)
-- businesses carries the voice and call path: wait at most 2 seconds for a lock on it, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare s text; d text;
  owned constant jsonb := '{
    "public.zella_billing_card(uuid)": "1ebed3586c6d3a65bdb8f558210bee02",
    "public.zella_billing_email_business_trg()": "f26af68a5a5ae3a7ed49414dada2910c",
    "public.zella_billing_email_discount_trg()": "4f162e34b35a2bd7641ab6a9f120af09",
    "public.zella_billing_email_plan_trg()": "6c92eba6ae004e758ea86144a35c99a2",
    "public.zella_decline_words(text)": "4f60c3f418b20c338771b07d71a14ba5",
    "public.zella_location_email_order_declined_trg()": "aeb339ec903961fd0584c06998f52abe"
  }';
  known constant jsonb := '{
    "public.zella_billing_email_common(uuid)": ["b6f8560d7cf2999a3379d966dceb7a02", "6ce5944587f224dfceefb5b3e9406e7c"],
    "public.zella_billing_email_invoice_trg()": ["cc75a8987f19e2ae96c066395b79af45", "99a227f5a5d3ccdb061917bc2e52e4d9"],
    "public.zella_billing_email_subscription_trg()": ["6129b20726a9fa4e7a24940582a5943b", "8130723234b64a042764106d636eb830"],
    "public.zella_billing_email_pack_trg()": ["160bccec10e7dd48cdd6997409cb7f38", "18ab24fcfc544512f4446e9fdf1cb0a4"],
    "public.zella_billing_email_sweep()": ["262f5799f88c3da0aa51004a712431ae", "d980316c154ef2eddb9351ce2d02b222"],
    "public.zella_billing_usage_email_trg()": ["d7655706d1a394d07f654b5f3c1f7333", "e7b79085e5a2c83f7079b4b31757cc0e"],
    "public.zella_stripe_payment_problem(billing_events,jsonb,text)": ["6efab25581c8aef537953a460a763f4d", "27fa5c9cc7756be6c83a823ddb5a1865"]
  }';
begin
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_billing_email_fixes.sql made', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    d := md5(pg_get_functiondef(s::regprocedure));
    if d <> known -> s ->> 0 and d <> known -> s ->> 1 then raise exception 'ROLLBACK_DRIFT: % is not a known version', s; end if;
  end loop;
  drop trigger if exists zella_billing_email_business on public.businesses;
  drop trigger if exists zella_billing_email_plan on public.business_plans;
  drop trigger if exists zella_billing_email_discount on public.business_plan_discounts;
  drop trigger if exists zella_location_email_declined on public.number_orders;
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 1 then
      execute (select definition from public.zella_function_archive where migration = 'zella_billing_email_fixes' and signature = s);
    end if;
  end loop;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null then execute format('drop function %s', s::regprocedure); end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_billing_email_fixes';
end $$;
commit;
