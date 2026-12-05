-- Zella Voice: undo sql/zella_prepaid_bills.sql exactly (D-138, G-03). The three changed functions go back to the
-- versions archived by the apply (zella_payment_stop, zella_stripe_grant_subscription_cycle and
-- zella_billing_email_invoice_trg); the new functions,
-- the two triggers and the prepaid_bills table are dropped, and our links' amount check is again zero or more. It refuses while any prepaid bill exists (ROLLBACK_BLOCKED:
-- a bill is money owed or paid, and its credit may be on a Stripe subscription; roll forward instead, DB-4), and when a
-- changed function is not this file's version (ROLLBACK_DRIFT). Nothing changes when it refuses. Safe to run twice.
-- Read committed only, under the zella_schema_change lock and then the zella_billing_chain lock.
-- Verify: tests/prepaid_bills/run.sh.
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
    "public.zella_payment_stop(uuid)": ["669c501322c63aa7c7a9a495f0ec4693", "39bb5bcef10265526d4026de95bd5951"],
    "public.zella_stripe_grant_subscription_cycle(jsonb,jsonb)": ["96ca750a5334b9d42954f18ce6e90762", "50773555952d10fdf6b47b01628caf81"],
    "public.zella_billing_email_invoice_trg()": ["9ed45258cca4a2d0e85fb4b82d0d6d64", "64f265923d6654d0cedbfba345ac9ba8"]
  }';
begin
  if to_regclass('public.prepaid_bills') is not null then   -- a second run finds no table (checked apart: the query needs it)
    if exists (select 1 from public.prepaid_bills) then
      raise exception 'ROLLBACK_BLOCKED: prepaid bills exist; roll forward instead (a person decides about each bill)';
    end if;
  end if;
  if exists (select 1 from public.billing_stripe_links where expected_amount_minor < 0) then
    raise exception 'ROLLBACK_BLOCKED: a prepaid credit link exists; roll forward instead';
  end if;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is null then raise exception 'ROLLBACK_DRIFT: % is missing', s; end if;
    d := md5(pg_get_functiondef(s::regprocedure));
    if d <> known -> s ->> 0 and d <> known -> s ->> 1 then
      raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_prepaid_bills.sql made', s;
    end if;
    if d = known -> s ->> 1 and not exists (select 1 from public.zella_function_archive where migration = 'zella_prepaid_bills' and signature = s
                                             and definition_md5 = known -> s ->> 0) then
      raise exception 'ROLLBACK_DRIFT: the archived % is missing', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 1 then
      execute (select definition from public.zella_function_archive where migration = 'zella_prepaid_bills' and signature = s);
      if md5(pg_get_functiondef(s::regprocedure)) <> known -> s ->> 0 then raise exception 'ROLLBACK_DRIFT: the archived % is not the earlier version', s; end if;
    end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_prepaid_bills';
  alter table public.billing_stripe_links drop constraint if exists billing_stripe_links_expected_amount_minor_check;
  alter table public.billing_stripe_links add constraint billing_stripe_links_expected_amount_minor_check check (expected_amount_minor >= 0);
end $$;
drop trigger if exists zella_prepaid_subscription on public.subscriptions;
drop function if exists public.zella_prepaid_subscription_trg();
drop function if exists public.zella_stripe_grant_manual(jsonb, jsonb);
drop function if exists public.zella_prepaid_renewal_ok(jsonb, uuid, timestamptz, timestamptz, jsonb);
drop function if exists public.zella_prepaid_open_held(uuid);
drop function if exists public.zella_prepaid_bill_paid(uuid, timestamptz);
drop function if exists public.zella_prepaid_email_skip(public.billing_invoices);
drop function if exists public.zella_prepaid_email_facts(public.billing_invoices);
drop function if exists public.zella_prepaid_bill_withdraw(uuid, text);
drop function if exists public.zella_stripe_failed_prepay_invoice(public.billing_outbox);
drop function if exists public.zella_stripe_failed_prepay_item(public.billing_outbox);
drop function if exists public.zella_stripe_failed_prepay_credit(public.billing_outbox);
drop function if exists public.zella_stripe_failed_prepay_finalize(public.billing_outbox);
drop function if exists public.zella_stripe_failed_prepay_credit_delete(public.billing_outbox);
drop function if exists public.zella_stripe_failed_prepay_draft_delete(public.billing_outbox);
drop function if exists public.zella_stripe_failed_prepay_credit_r(public.billing_outbox);
drop function if exists public.zella_stripe_failed_prepay_item_delete(public.billing_outbox);
drop function if exists public.zella_stripe_after_prepay_item_delete(public.billing_outbox);
drop function if exists public.zella_stripe_after_prepay_credit_r(public.billing_outbox);
drop function if exists public.zella_prepaid_failed(public.billing_outbox);
drop function if exists public.zella_prepaid_fail(uuid, text);
drop function if exists public.zella_stripe_after_prepay_invoice(public.billing_outbox);
drop function if exists public.zella_stripe_after_prepay_item(public.billing_outbox);
drop function if exists public.zella_stripe_after_prepay_credit(public.billing_outbox);
drop function if exists public.zella_stripe_after_prepay_finalize(public.billing_outbox);
drop function if exists public.zella_stripe_after_prepay_void(public.billing_outbox);
drop function if exists public.zella_stripe_after_prepay_draft_delete(public.billing_outbox);
drop function if exists public.zella_stripe_after_prepay_credit_delete(public.billing_outbox);
drop function if exists public.zella_prepaid_bill_for(public.billing_outbox);
drop function if exists public.zella_prepaid_bill_sweep(integer);
drop function if exists public.zella_prepaid_bill_issue(uuid);
drop function if exists public.zella_prepaid_bill_advance(uuid);
do $$ begin   -- its argument type goes with the table: only while the table is there (a second run finds neither)
  if to_regclass('public.prepaid_bills') is not null then
    drop function if exists public.zella_prepaid_key(public.prepaid_bills, text);
    drop function if exists public.zella_prepaid_credit_no_bill(public.prepaid_bills);
    drop function if exists public.zella_prepaid_bills_nothing(public.prepaid_bills);
  end if;
end $$;
drop function if exists public.zella_prepaid_recurring(uuid);
drop table if exists public.prepaid_bills;   -- empty (checked above)
drop function if exists public.zella_prepaid_bills_same_business();
commit;
