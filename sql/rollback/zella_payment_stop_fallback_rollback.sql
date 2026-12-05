-- Zella Voice: undo sql/zella_payment_stop_fallback.sql exactly (G-37): zella_payment_stop_state and the notice job
-- zella_payment_stop_notify_due go back to sql/zella_payment_stop_renewal.sql's versions (from the archive). Notices
-- and notifications already made stay. Each function must be this file's version (or already the earlier one),
-- otherwise ROLLBACK_DRIFT and nothing changes. Safe to run twice. Read committed only, under the zella_schema_change
-- lock and then the zella_billing_chain lock. It goes before sql/rollback/zella_payment_stop_renewal_rollback.sql.
-- Verify: tests/payment_stop_fallback/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));
do $$
declare s text; d text;
  known constant jsonb := '{
    "public.zella_payment_stop_notify_due(integer)": ["b5b60ebef9ca75f380451c7299e61814", "25a0e7ec185928cdc6111045f5d3312e"],
    "public.zella_payment_stop_state(uuid)": ["5c18e5d16c84b5208e9823b8166c86a9", "03249354dd2563a3d79a6b7f3eec03c8"]
  }';
begin
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is null then continue; end if;
    d := md5(pg_get_functiondef(s::regprocedure));
    if d <> known -> s ->> 0 and d <> known -> s ->> 1 then
      raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_payment_stop_fallback.sql made', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 1 then
      execute (select definition from public.zella_function_archive where migration = 'zella_payment_stop_fallback' and signature = s);
      if md5(pg_get_functiondef(s::regprocedure)) <> known -> s ->> 0 then
        raise exception 'ROLLBACK_DRIFT: the archived % is not the earlier version', s;
      end if;
    end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_payment_stop_fallback';
end $$;
commit;
