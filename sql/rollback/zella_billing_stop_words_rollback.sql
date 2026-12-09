-- Rollback of sql/zella_billing_stop_words.sql: zella_billing_nonpayment_sweep (with its 5-day pause),
-- zella_billing_email_subscription_trg (with D5), zella_stripe_payment_problem (with the old notice) and
-- zella_admin_platform_email_release (releasing any held email again) go back exactly
-- to the versions before it, from the archive. No subscription or notice row is touched. The D5 intents the file held
-- (error RETIRED:D5) go back to pending with their earlier error: a pending one exactly as before; a claimed one comes
-- back as pending with no claim, which the worker claims again the same way; the
-- outbox copies it held go back to queued or sending with their earlier last_error, as they were (DB-4). A copy put
-- back to "sending" is what it was before: it may have reached the provider (ARC-4). Each function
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
    "public.zella_stripe_payment_problem(billing_events,jsonb,text)": ["27fa5c9cc7756be6c83a823ddb5a1865", "ed60db8b41acccbc93bc7f29e5590b89"],
    "public.zella_admin_platform_email_release(uuid,text)": ["c0fe74e7fde7d1f56e97991dc7022b74", "14adb301abe8139b655aecccd26ef63f"]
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
-- with the earlier error kept after the "|" (none when there is no "|")
update public.billing_email_intents set status = 'pending', error = substring(error from '^RETIRED:D5\|(.*)$')
 where code = 'D5' and status = 'held' and (error = 'RETIRED:D5' or error like 'RETIRED:D5|%');
-- and the outbox copies it held go back to the status (queued or sending) and last_error they had, exactly
update public.platform_emails
   set status = substring(last_error from '^RETIRED:D5 was (queued|sending)(?:\||$)'),
       last_error = substring(last_error from '^RETIRED:D5 was (?:queued|sending)\|(.*)$')
 where code = 'D5' and status = 'held' and last_error ~ '^RETIRED:D5 was (queued|sending)(\||$)';
commit;
