-- Zella Voice: one rule stops service for a Stripe-billed plan (owner decisions D-63, D-123 and D-137 of 4 and 5 Dec
-- 2026; docs/PAYMENTS_ARCHITECTURE.md A17 G-02 and G-24; rules ARC-7, NN-6).
-- Purpose: the old daily job zella_check_renewals (zella_business_clock's version, 08:00 on each business's clock) acted
-- on Stripe subscriptions apart from Stripe and from the one payment stop check (zella_payment_stop, #671 and #691):
--   - its second loop marked a Stripe subscription past due 2 days after its period ended (zella_record_payment_result),
--     a second rule that could disagree with Stripe's own invoice events (G-02);
--   - its first loop moved a Stripe subscription to renewal_due 3 days ahead, while the renewal notice (B1, the billing
--     email sweep) reads only active subscriptions, so B1 could be skipped (G-24).
-- Both loops now skip provider 'stripe'. From then on a Stripe subscription's status changes only through Stripe's
-- verified events. A Stripe row the old job already moved to renewal_due is not rewritten here (DB-5): it stays
-- renewal_due until Stripe's next event for it (the paid renewal sets it active), so B1 can be skipped once for it;
-- the deploy step counts such rows first (docs/admin/DEPLOY_ORDER.md). The status itself comes from Stripe's verified events
-- (sql/zella_stripe_renewals.sql), and service stops only through the one check. Any other subscription keeps both
-- loops exactly as before (same windows, same 08:00 local hour, same notice).
-- Who can do what after it: unchanged; server only (create or replace keeps the grants, SEC-7).
-- Dependencies: sql/zella_business_clock.sql (built, not applied; it replaces this function first). Version guard
-- (DB-3): zella_check_renewals must be zella_business_clock's version (archived first) or this file's, otherwise
-- VERSION_MISMATCH and nothing changes. Read committed only, under the zella_schema_change lock and then the
-- zella_billing_chain lock. Safe to run twice.
-- Verify: tests/check_renewals_stripe/run.sh. Rollback: sql/rollback/zella_check_renewals_stripe_rollback.sql (exact;
-- it goes before zella_business_clock's rollback, which refuses while this file is applied).
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
do $$ begin   -- read committed only: a statement after the locks below sees what the session before it committed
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
  mine constant text := '7aa2d213cc6247eafba38ccda6c7423a';   -- this file's version
begin
  if to_regclass('public.zella_function_archive') is null then
    raise exception 'VERSION_MISMATCH: zella_function_archive is missing (apply sql/zella_live_switches.sql first)';
  end if;
  d := pg_get_functiondef(sig::regprocedure);
  if md5(d) = was then
    insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_check_renewals_stripe', sig, d, md5(d))
    on conflict (migration, signature) do nothing;
  elsif md5(d) <> mine then
    raise exception 'VERSION_MISMATCH: % is not a version this file was written for (apply sql/zella_business_clock.sql first)', sig;
  end if;
end $$;

CREATE OR REPLACE FUNCTION public.zella_check_renewals()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s record; n integer := 0;
begin
  /* zella_check_renewals_stripe (G-02, G-24): a Stripe subscription is left to Stripe's events and the one payment stop
     check (zella_payment_stop); only other subscriptions are handled here */
  for s in select * from public.subscriptions where status = 'active' and current_period_end is not null
            and current_period_end < now() + interval '3 days' and current_period_end > now()
            and provider is distinct from 'stripe'
            and extract(hour from public.zella_business_local_now(business_id)) = 8 for update skip locked loop   /* zella_business_clock */
    update public.subscriptions set status = 'renewal_due' where id = s.id;
    perform public.zella_notify_owners(s.business_id, 'renewal_upcoming', 'Your plan renews soon', 'Your plan renews in the next few days. Make sure your billing details are up to date.', 'info', 'settings');
    n := n + 1;
  end loop;
  for s in select * from public.subscriptions where status in ('active', 'renewal_due') and current_period_end is not null
            and current_period_end < now() - interval '2 days' and provider is not null and provider <> 'stripe'
            and extract(hour from public.zella_business_local_now(business_id)) = 8 for update skip locked loop
    perform public.zella_record_payment_result(s.business_id, false, null, 'No payment received for the new period');
    n := n + 1;
  end loop;
  return n;
end $function$;
commit;
