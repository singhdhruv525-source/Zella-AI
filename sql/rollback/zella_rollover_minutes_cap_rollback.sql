-- Rollback of sql/zella_rollover_minutes_cap.sql: puts zella_billing_open_period and zella_billing_rollover_reconcile
-- back exactly as archived (the minutes rollover cap is again the earlier month's plan). Refuses (ROLLBACK_DRIFT) if a
-- function is neither that file's version nor the original, and changes nothing then. No balance, bucket or period is
-- touched (DB-4). Safe to run twice.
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
    "public.zella_billing_open_period(uuid,timestamp with time zone)": ["9d1e7d3721ee9a89e4b9bb3f04453a6b", "dce27cbd2cfe259a70a90efa90409cac"],
    "public.zella_billing_rollover_reconcile(uuid)": ["45e2d856bab08dd32c81371a33c0d824", "8e20984cd47f0c0cbeefe3f5ad701bc3"]
  }';
begin
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) not in (known -> s ->> 0, known -> s ->> 1) then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_rollover_minutes_cap.sql made', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 0 then continue; end if;
    select definition into d from public.zella_function_archive where migration = 'zella_rollover_minutes_cap' and signature = s and definition_md5 = known -> s ->> 0;
    if d is null then raise exception 'ROLLBACK_DRIFT: the archived % is missing', s; end if;
    execute d;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_rollover_minutes_cap';
end $$;

commit;
