-- Zella Voice: the prepaid renewal checkout, server side, part 2 (D-217, D-218; owner, 20 Dec 2026). What billing-api
-- needs to run the checkout started by part 1 (sql/zella_renewal_checkout.sql), and the renewal link's schedule:
--   1. zella_billing_renewal_next_command(checkout) (server only): the checkout's waiting PaymentIntent command, for
--      billing-api to send at once (the same outbox and keys as every Stripe command).
--   2. zella_billing_renewal_checkout_row(business, checkout) (server only): the checkout as billing-api checks it before
--      the browser gets anything: its business, status, amount, PaymentIntent and the business's Stripe customer.
--   3. zella_owner_renewal_checkout_status(business, checkout) (the business's active owner only): pending, paid or
--      failed, the period paid for and the amount, for the page to poll; paid only once Stripe's payment was applied.
--   4. The pg_cron job zella_renewal_link (every hour at 17 minutes past), running zella_renewal_link_due(50), always left
--      SWITCHED OFF: switching it on is its own owner approval, together with the renewal stop. An existing job of that
--      name is never changed.
-- Needs sql/zella_renewal_checkout.sql (pending, before this). Read committed only, under the zella_schema_change and
-- zella_billing_chain locks. Rollback: sql/rollback/zella_renewal_checkout_part2_rollback.sql. Tests:
-- tests/renewal_checkout_part2/run.sh and web/supabase/functions/billing-api/renewal_test.ts.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));
set local lock_timeout = '2s';
-- checked under the lock, so the version read can't change before this file finishes
do $$ begin
  if to_regclass('public.renewal_checkouts') is null or to_regprocedure('public.zella_renewal_link_due(integer)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_renewal_checkout.sql first';
  end if;
end $$;

create or replace function public.zella_billing_renewal_next_command(p_checkout_id uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select b.id from public.billing_outbox b
   where b.kind = 'renewal_payment' and b.local_kind = 'renewal' and b.local_id = p_checkout_id and b.status in ('pending', 'retry_wait')
   order by b.created_at desc limit 1;
$$;

create or replace function public.zella_billing_renewal_checkout_row(p_business_id uuid, p_checkout_id uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('checkout_id', r.id, 'business_id', r.business_id, 'status', r.status, 'amount_minor', r.amount_minor, 'currency', r.currency,
           'payment_intent', r.payment_intent, 'customer', public.zella_stripe_customer(r.business_id))
    from public.renewal_checkouts r where r.id = p_checkout_id and r.business_id = p_business_id;
$$;

create or replace function public.zella_owner_renewal_checkout_status(p_business_id uuid, p_checkout_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r public.renewal_checkouts;
begin
  perform public.zella_onboarding_authorize(p_business_id, false, false);   -- the business's active owner only
  select * into r from public.renewal_checkouts where id = p_checkout_id and business_id = p_business_id;
  if r.id is null then raise exception 'NOT_FOUND'; end if;
  return jsonb_build_object('checkout_id', r.id, 'status', r.status, 'kind', r.kind, 'tier', r.tier, 'interval', r.billing_interval,
    'amount_minor', r.amount_minor, 'period_start', r.period_start, 'period_end', r.period_end, 'paid_at', r.paid_at,
    'failure_reason', case when r.status = 'failed' then coalesce(r.failure_reason, 'refused') end);
end $$;

revoke all on function public.zella_billing_renewal_next_command(uuid), public.zella_billing_renewal_checkout_row(uuid,uuid),
  public.zella_owner_renewal_checkout_status(uuid,uuid) from public, anon, authenticated;
grant execute on function public.zella_billing_renewal_next_command(uuid), public.zella_billing_renewal_checkout_row(uuid,uuid) to service_role;
grant execute on function public.zella_owner_renewal_checkout_status(uuid,uuid) to authenticated;
grant execute on function public.zella_renewal_link_due(integer) to service_role;

-- 4. the renewal link's job, always left switched off by this file (CodeAnt on #896; switching it on is its own owner
-- approval, the live switch rule): created off, or set off again when this file runs over its own job. A job of that
-- name running something else is not this file's: the file refuses (JOB_NAME_TAKEN) and changes nothing, so the
-- rollback stays exact
do $$
declare v_id bigint; v_cmd text;
begin
  if to_regnamespace('cron') is not null then
    execute $q$select jobid, command from cron.job where jobname = 'zella_renewal_link'$q$ into v_id, v_cmd;
    if v_id is not null and v_cmd is distinct from 'select public.zella_renewal_link_due(50)' then
      raise exception 'JOB_NAME_TAKEN: a cron job named zella_renewal_link runs something else; nothing was applied';
    end if;
    if v_id is null then
      v_id := cron.schedule('zella_renewal_link', '17 * * * *', 'select public.zella_renewal_link_due(50)');
    end if;
    if to_regprocedure('cron.alter_job(bigint,text,text,text,text,boolean)') is not null then
      perform cron.alter_job(job_id := v_id, active := false);
    else
      execute 'update cron.job set active = false where jobid = $1' using v_id;
    end if;
  end if;
end $$;
commit;
