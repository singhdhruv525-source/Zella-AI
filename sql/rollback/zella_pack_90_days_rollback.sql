-- Rollback of sql/zella_pack_90_days.sql: puts the seven functions back exactly as archived (packs end with their
-- month and up to 20% of an unused minutes pack rolls over again); zella_stripe_on_payment_intent_succeeded goes back to
-- sql/zella_stripe_owner_pay.sql's version (md5 aa9d3e91554cb0a8286017c849a982c1), which the file was applied on top of
-- (owner decision, 4 Dec 2026). Run it before owner-pay's rollback, which refuses while this file is applied. Refuses (ROLLBACK_DRIFT) if a function is neither
-- that file's version nor the original, and changes nothing then. No balance, bucket or pack is touched (DB-4): a pack
-- granted while the file was applied keeps the 90-day end recorded on its own row. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));   -- the billing chain lock: one apply or rollback of the chain at a time (docs/admin/DEPLOY_ORDER.md)

do $$
declare s text; d text;
  known constant jsonb := '{
    "public.zella_billing_open_period(uuid,timestamp with time zone)": ["dce27cbd2cfe259a70a90efa90409cac", "e51672cac7a4010b975cd18a2dc9883b"],
    "public.zella_billing_rollover_reconcile(uuid)": ["8e20984cd47f0c0cbeefe3f5ad701bc3", "d804012329674f80e20933faabe5bfef"],
    "public.zella_usage_consume(uuid,text,numeric,text,text,uuid,text,timestamp with time zone)": ["9a331214b097b85959f52ce2101331b8", "522bc45f2434295ccbac3a5349ddfd63"],
    "public.zella_billing_balance(uuid,text,timestamp with time zone)": ["fdacda5d24f57e37a469b2914cc3d3cd", "4835317434f67e23be6e042bb3f5cb43"],
    "public.zella_admin_pack_grant(uuid,text,text,text)": ["2fda8ccffab3bf61fd3846e9a0087636", "a514d4797c0cf1d582ffb3ad71ed071b"],
    "public.zella_stripe_on_payment_intent_succeeded(billing_events,jsonb)": ["aa9d3e91554cb0a8286017c849a982c1", "ae20513290c73158f4bf1f822edcc29f"],
    "public.zella_billing_overview(uuid)": ["60ff47ecb6c23b6bd7b82f0009096b34", "60ace1d47f5cf0701d64447deef81b87"]
  }';
begin
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) not in (known -> s ->> 0, known -> s ->> 1) then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_pack_90_days.sql made', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 0 then continue; end if;
    select definition into d from public.zella_function_archive where migration = 'zella_pack_90_days' and signature = s and definition_md5 = known -> s ->> 0;
    if d is null then raise exception 'ROLLBACK_DRIFT: the archived % is missing', s; end if;
    execute d;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_pack_90_days';
end $$;

commit;
