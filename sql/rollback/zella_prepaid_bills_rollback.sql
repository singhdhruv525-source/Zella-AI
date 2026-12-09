-- Zella Voice: undo sql/zella_prepaid_bills.sql exactly (D-138, G-03). The four changed functions go back to the
-- versions archived by the apply (zella_payment_stop, zella_stripe_grant_subscription_cycle,
-- zella_billing_email_invoice_trg and zella_stripe_on_invoice_finalized); the new functions,
-- the two triggers and the prepaid_bills table are dropped, and our links' amount check is again zero or more. It refuses while any prepaid bill exists (ROLLBACK_BLOCKED:
-- a bill is money owed or paid, and its credit may be on a Stripe subscription; roll forward instead, DB-4), and when a
-- changed function, or any function the apply created, is not the version sql/zella_prepaid_bills.sql made
-- (ROLLBACK_DRIFT: never drop a function someone changed). Nothing changes when it refuses. Safe to run twice.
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
    "public.zella_payment_stop(uuid)": ["699b943a413a4783e8f48f276e889137", "3e8e65c9a4c7f8ede32f5a6b3b0d273a"],
    "public.zella_stripe_grant_subscription_cycle(jsonb,jsonb)": ["96ca750a5334b9d42954f18ce6e90762", "50773555952d10fdf6b47b01628caf81"],
    "public.zella_stripe_on_invoice_finalized(billing_events,jsonb)": ["a29576fea4f7918890ccaf38d3acdbf8", "803a18ba9ce2947e6a5f4a957f8b9ba9"],
    "public.zella_billing_email_invoice_trg()": ["9ed45258cca4a2d0e85fb4b82d0d6d64", "64f265923d6654d0cedbfba345ac9ba8"]
  }';
  -- every function the apply created, at the version it made (the same map as sql/zella_prepaid_bills.sql)
  mine constant jsonb := '{
    "public.zella_prepaid_bill_advance(uuid)": "651cc31fcc6b004b2d067511f90d687b",
    "public.zella_prepaid_bill_for(public.billing_outbox)": "53b5e72adaaa1c7e00b0b935a2bd495c",
    "public.zella_prepaid_bill_issue(uuid)": "6d237af8a9989d7e691ee219c6e56456",
    "public.zella_prepaid_bill_paid(uuid,timestamp with time zone)": "0f5af7b41dc0031c20bcca47fd409301",
    "public.zella_prepaid_bill_sweep(integer)": "479f30f2a95bae70e266516e2b8569bb",
    "public.zella_prepaid_bill_withdraw(uuid,text)": "70acb6259c08c947543405cd02ed150d",
    "public.zella_prepaid_bills_nothing(public.prepaid_bills)": "7a6542d6a27c8d1fa99348c5757d26fc",
    "public.zella_prepaid_bills_same_business()": "41a7ac025c479da90ac5a9a26cd0cf52",
    "public.zella_prepaid_credit_no_bill(public.prepaid_bills)": "7bd33c2a131afd708b1f5b451e12d712",
    "public.zella_prepaid_cycle_finalized(jsonb,text)": "b5274a81bc576a3dd0bf9609c048c977",
    "public.zella_prepaid_email_facts(public.billing_invoices)": "fed7cf8ef8a95e2b079c295d800d6319",
    "public.zella_prepaid_email_skip(public.billing_invoices)": "e5272214722443d58784db8d546705d1",
    "public.zella_prepaid_fail(uuid,text)": "a461f092c63f4cce48efafbbb20abf19",
    "public.zella_prepaid_failed(public.billing_outbox)": "5a6b7c73c0036b404204413e4815a730",
    "public.zella_prepaid_key(public.prepaid_bills,text)": "30a19d18d2e6e829c3bac98f35e86a51",
    "public.zella_prepaid_open_held(uuid)": "7e7a56e667cf8d5ea9e44fbb026df3a7",
    "public.zella_prepaid_recurring(uuid)": "18afcde2d791aab6619b362035601959",
    "public.zella_prepaid_renewal_ok(jsonb,uuid,timestamp with time zone,timestamp with time zone,jsonb)": "dc14f5ecb9456530fe78534c80984c98",
    "public.zella_prepaid_subscription_trg()": "229b8e8297ca8bf208cd4ac0ab5e3598",
    "public.zella_stripe_after_prepay_credit(public.billing_outbox)": "a155b8d16b5608cb395abf839e89e923",
    "public.zella_stripe_after_prepay_credit_delete(public.billing_outbox)": "7589f0c3fb238d8d973b17f69de6ad40",
    "public.zella_stripe_after_prepay_credit_r(public.billing_outbox)": "a2c6fd7fc62f7589f3aabd42108a6a79",
    "public.zella_stripe_after_prepay_draft_delete(public.billing_outbox)": "db475224df1d75eb26e5c4f5538a88bd",
    "public.zella_stripe_after_prepay_finalize(public.billing_outbox)": "0a41e64981371f601ef77c29b3d10b68",
    "public.zella_stripe_after_prepay_invoice(public.billing_outbox)": "c6aa97d6a89c468f68eca2bec3b82ae5",
    "public.zella_stripe_after_prepay_item(public.billing_outbox)": "3e5d1e877f244acdc54665b08411bb95",
    "public.zella_stripe_after_prepay_item_delete(public.billing_outbox)": "706dda3ebe8085d680681fbf19134109",
    "public.zella_stripe_after_prepay_void(public.billing_outbox)": "f201bda9b3c1e7fca274436ed9ef303f",
    "public.zella_stripe_failed_prepay_credit(public.billing_outbox)": "024784ed526cb09d6bccba20d689fba5",
    "public.zella_stripe_failed_prepay_credit_delete(public.billing_outbox)": "51c8eb0f54b32a3b351f24444bb7f0c5",
    "public.zella_stripe_failed_prepay_credit_r(public.billing_outbox)": "d98616059554dc6280a9320db78542c8",
    "public.zella_stripe_failed_prepay_draft_delete(public.billing_outbox)": "054a22ec2ecebd2628bfe8744caba404",
    "public.zella_stripe_failed_prepay_finalize(public.billing_outbox)": "9f6122a3bb20ff4cdaf855c892df9d89",
    "public.zella_stripe_failed_prepay_invoice(public.billing_outbox)": "c29a22a5522080bc8a67909253f3aa87",
    "public.zella_stripe_failed_prepay_item(public.billing_outbox)": "2d3127af54652225dff5a1a4c19c5956",
    "public.zella_stripe_failed_prepay_item_delete(public.billing_outbox)": "edfe1b445fd20ff6adbc47e4e9d9521a",
    "public.zella_stripe_grant_manual(jsonb,jsonb)": "8064e550f9dadc0d6b14efbbf7e7f652"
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
  for s in select jsonb_object_keys(mine) loop   -- checked before anything is restored or dropped (CodeAnt E, H)
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> mine ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_prepaid_bills.sql made', s;
    end if;
  end loop;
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
drop function if exists public.zella_prepaid_cycle_finalized(jsonb, text);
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
