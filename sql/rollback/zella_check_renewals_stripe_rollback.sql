-- Zella Voice: undo sql/zella_check_renewals_stripe.sql exactly (G-02, G-24): zella_check_renewals goes back to
-- zella_business_clock's version (from the archive), grants kept. No subscription row is touched (DB-4). The function
-- must be that file's version (or already zella_business_clock's), otherwise ROLLBACK_DRIFT and nothing changes. Safe
-- to run twice. Read committed only, under the zella_schema_change lock and then the zella_billing_chain lock.
-- Verify: tests/check_renewals_stripe/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));
do $$
declare d text;
  sig constant text := 'public.zella_check_renewals()';
  was constant text := '358640b779e2694e3c4fbe5921dab85c';    -- sql/zella_business_clock.sql
  mine constant text := '7aa2d213cc6247eafba38ccda6c7423a';   -- sql/zella_check_renewals_stripe.sql
begin
  d := md5(pg_get_functiondef(sig::regprocedure));
  if d = was then
    delete from public.zella_function_archive where migration = 'zella_check_renewals_stripe';   -- already rolled back
    return;
  end if;
  if d <> mine then raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_check_renewals_stripe.sql made', sig; end if;
  execute (select definition from public.zella_function_archive where migration = 'zella_check_renewals_stripe' and signature = sig);
  if md5(pg_get_functiondef(sig::regprocedure)) <> was then raise exception 'ROLLBACK_DRIFT: the archived % is not zella_business_clock''s version', sig; end if;
  delete from public.zella_function_archive where migration = 'zella_check_renewals_stripe';
end $$;
commit;
