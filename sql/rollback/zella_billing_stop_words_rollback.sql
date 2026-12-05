-- Rollback of sql/zella_billing_stop_words.sql: zella_billing_nonpayment_sweep (with its 5-day pause),
-- zella_billing_email_subscription_trg (with D5) and zella_stripe_payment_problem (with the old notice) go back exactly
-- to the versions before it, from the archive. No subscription or notice row is touched. The D5 intents the file held
-- (error RETIRED:D5) go back to pending: a pending one exactly as before; a stale claim (claimed more than 10 minutes
-- earlier) comes back as pending with no claim, which the worker treats the same way; the outbox copies it held go
-- back to queued or sending, as they were (DB-4). Each function
-- must be that file's version (or already the earlier one), otherwise ROLLBACK_DRIFT and nothing changes. Safe to run
-- twice. Read committed only, under the billing chain lock. Verify: tests/billing_stop_words/run.sh.
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));   -- the billing chain lock (docs/admin/DEPLOY_ORDER.md)
do $$
declare s text; d text;
  known constant jsonb := '{
    "public.zella_billing_nonpayment_sweep()": ["3c0ff3871fd640b0a5751034a1cc7473", "07c64fb3e43fe988346276e5890cc8e8"],
    "public.zella_billing_email_subscription_trg()": ["8130723234b64a042764106d636eb830", "f0b564280b22650010200165e000446c"],
    "public.zella_stripe_payment_problem(billing_events,jsonb,text)": ["27fa5c9cc7756be6c83a823ddb5a1865", "0dec71e2841f3e4fd2c57271fd9cfc05"]
  }';
begin
  for s in select jsonb_object_keys(known) loop
    d := md5(pg_get_functiondef(s::regprocedure));
    if d <> known -> s ->> 0 and d <> known -> s ->> 1 then raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_billing_stop_words.sql made', s; end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 1 then
      execute (select definition from public.zella_function_archive where migration = 'zella_billing_stop_words' and signature = s);
      if md5(pg_get_functiondef(s::regprocedure)) <> known -> s ->> 0 then raise exception 'ROLLBACK_DRIFT: the archived % is not the earlier version', s; end if;
    end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_billing_stop_words';
end $$;
-- the D5s the file held as retired go back to pending (only those: a D5 held for any other reason stays held)
update public.billing_email_intents set status = 'pending', error = null where code = 'D5' and status = 'held' and error = 'RETIRED:D5';
-- and the outbox copies it held go back to the status they had (queued or sending), exactly
update public.platform_emails set status = substr(last_error, length('RETIRED:D5 was ') + 1), last_error = null
 where code = 'D5' and status = 'held' and last_error in ('RETIRED:D5 was queued', 'RETIRED:D5 was sending');
commit;
