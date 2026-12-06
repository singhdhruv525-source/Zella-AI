-- Zella Voice: undo sql/zella_prepaid_changes.sql exactly (D-143, D-144, G-23). The 18 changed functions go back to the
-- versions archived by the apply (sql/zella_prepaid_bills.sql's and the billing chain's); the new functions are dropped;
-- prepaid_bills loses the G-23 columns and the status 'replacing'. It refuses while any bill holds data only G-23 knows
-- (a reissued version, a replacement or correction in progress, a held change, a top-up, a credit re-created more than
-- once, or a total other than its amount): ROLLBACK_BLOCKED, roll forward instead (DB-4, never deletes money data). It
-- refuses when a changed function, or any function the apply created, is not this file's version (ROLLBACK_DRIFT: never
-- drop a function someone changed). Nothing changes when it refuses. Safe to
-- run twice. Read committed only, under the zella_schema_change lock and then the zella_billing_chain lock.
-- Verify: tests/prepaid_changes/run.sh.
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
    "public.zella_owner_plan_change_confirm(uuid,uuid)": ["c48b353eb0ceff16706d2a0560eb2bc0", "fb532234b5207b6dbca373fff63265c4"],
    "public.zella_owner_extra_line_confirm(uuid,uuid,bigint)": ["9bd772d2e29d395e956b450bbfdfacd0", "18b014f9adee0f6602122c02e5084d2c"],
    "public.zella_stripe_after_extra_update(billing_outbox)": ["68cc835f35c305ef2bce824e20a83bc3", "96c78e629ae9c7717690a76eb661d150"],
    "public.zella_stripe_after_schedule(billing_outbox)": ["7d2aa47f22bcdcac52cb4f524782d9fd", "675e06b67e26065c14c59f84b143b310"],
    "public.zella_stripe_grant_subscription_update(jsonb,jsonb)": ["9c569e3284c13cd3c2df0f028e9d57c3", "be6de238f4b1e77a2ee487b05685ef6e"],
    "public.zella_owner_invoice_pay_status(uuid)": ["2526a6d23b5e3e7a4958fd8f4e2a4600", "9a66003cc47536b27576b997fe35a408"],
    "public.zella_owner_invoices(uuid)": ["effc5ab4a36f94ac7429909fd534849b", "b6d9c93f7d0eaee7598c8dbf0aa8fd6b"],
    "public.zella_prepaid_bill_advance(uuid)": ["651cc31fcc6b004b2d067511f90d687b", "aa4673078ae6eb399c5002341a5d7b73"],
    "public.zella_prepaid_renewal_ok(jsonb,uuid,timestamp with time zone,timestamp with time zone,jsonb)": ["dc14f5ecb9456530fe78534c80984c98", "7597487056525bd3df05840f33e26953"],
    "public.zella_stripe_grant_manual(jsonb,jsonb)": ["8064e550f9dadc0d6b14efbbf7e7f652", "121a62413ba129955c59dd8d1f93929f"],
    "public.zella_prepaid_bill_paid(uuid,timestamp with time zone)": ["0f5af7b41dc0031c20bcca47fd409301", "8c299e76eab4ff73a33e56ffdb2a5a26"],
    "public.zella_prepaid_open_held(uuid)": ["7e7a56e667cf8d5ea9e44fbb026df3a7", "454579d271a54158fa3ff497656b76d0"],
    "public.zella_prepaid_failed(billing_outbox)": ["5a6b7c73c0036b404204413e4815a730", "7d35f79c53faec62faf0e1ce41db995f"],
    "public.zella_stripe_after_prepay_credit_r(billing_outbox)": ["a2c6fd7fc62f7589f3aabd42108a6a79", "fa2ead962b944018938fdf7130a5984e"],
    "public.zella_stripe_after_prepay_void(billing_outbox)": ["f201bda9b3c1e7fca274436ed9ef303f", "3da7067218cd419e529469e959bf5ed5"],
    "public.zella_prepaid_email_facts(billing_invoices)": ["fed7cf8ef8a95e2b079c295d800d6319", "73eb6c87cdf9138d8652da30ebce9767"],
    "public.zella_prepaid_bill_sweep(integer)": ["479f30f2a95bae70e266516e2b8569bb", "342765c43209e1c76de15a43f5a7c62a"],
    "public.zella_prepaid_bill_withdraw(uuid,text)": ["70acb6259c08c947543405cd02ed150d", "32b30c3e55ff07b749f9016569050032"],
    "public.zella_stripe_after_prepay_draft_delete(billing_outbox)": ["db475224df1d75eb26e5c4f5538a88bd", "eea60832e4802dd81e5c08603fc12c10"],
    "public.zella_stripe_after_prepay_item_delete(billing_outbox)": ["706dda3ebe8085d680681fbf19134109", "653918dc7d82451f9c150f3a52b69169"]
  }';
  -- every function the apply created new, at the version it made (the same map as sql/zella_prepaid_changes.sql)
  created constant jsonb := '{
    "public.zella_prepaid_after_change(public.billing_outbox)": "aca9578611ab1d9cae873103c9c5a045",
    "public.zella_prepaid_bill_of_invoice(uuid,text)": "123027bd8d121cb139d32bca225848fc",
    "public.zella_prepaid_bill_step(uuid)": "569583ae824152ce31dbd59e16088849",
    "public.zella_prepaid_change_gate(uuid,text,text,text,text,jsonb,text,uuid)": "59df5568bf62022bfa5bb4d91621408c",
    "public.zella_prepaid_change_paid(uuid,text,uuid)": "e2ce8e64626d5fe4f873fa2537730128",
    "public.zella_prepaid_changes_tick(uuid)": "1d3ef5c08cc25213e6456c960f889ed5",
    "public.zella_prepaid_correct(uuid)": "790a42e0072c91cd12a03ff4cd9f6b9b",
    "public.zella_prepaid_credit_again(uuid)": "ec63b73ab07b8b7d3057f6acd217c94a",
    "public.zella_prepaid_credit_delete(uuid)": "6c86fa1847657ec959d883fc4c9950b5",
    "public.zella_prepaid_fully_paid(public.prepaid_bills)": "d2deb80cabfc8a8311cc1ca3773b3544",
    "public.zella_prepaid_invoice_facts(uuid,text)": "d347b82ab6c8facfe8fd7ce2f9b23730",
    "public.zella_prepaid_is_replaced(uuid,text)": "dfe6c0e3c19ce5d50696da633e0450f3",
    "public.zella_prepaid_live_bill(uuid)": "343e4e08904af7f3e1094edec712f693",
    "public.zella_prepaid_next_total(uuid)": "9aa78875b3167546cfb628fd4692e77f",
    "public.zella_prepaid_replaced_check(public.billing_invoices)": "9b978a53d87ee853f7934051315fec0d",
    "public.zella_prepaid_topup_owed(uuid)": "764fe71574f20df41216c121cb01fc5b",
    "public.zella_prepaid_topup_unneeded(public.prepaid_bills)": "1178c06cb4d393c8078298799a43dc94",
    "public.zella_prepaid_total(public.prepaid_bills)": "5e0bd8d66f2fd7f985a47594c2305129",
    "public.zella_stripe_after_extra_end(public.billing_outbox)": "fda4c83f8ad1aa4e54cc7609c26aa84c",
    "public.zella_stripe_after_prepay_topup_finalize(public.billing_outbox)": "e5519dbe9e806b075ad82a5d74f0f530",
    "public.zella_stripe_after_prepay_topup_invoice(public.billing_outbox)": "645086de413be575fb25dd860ec8e68f",
    "public.zella_stripe_after_prepay_topup_item(public.billing_outbox)": "962676c71ec1cbd0887b527ca8b28875",
    "public.zella_stripe_after_upgrade(public.billing_outbox)": "91d97431a5a5b233068c0673e3922800",
    "public.zella_stripe_failed_prepay_topup_finalize(public.billing_outbox)": "9d74debadf55f3abe2d9bfc7c89e1c84",
    "public.zella_stripe_failed_prepay_topup_invoice(public.billing_outbox)": "1ebab73021f44d3ccdb3f9914f32ce7d",
    "public.zella_stripe_failed_prepay_topup_item(public.billing_outbox)": "9a5c9f83a8e7dbfb592b8f3e0d12e368"
  }';
begin
  if to_regclass('public.prepaid_bills') is not null and exists (select 1 from information_schema.columns where table_schema = 'public'
       and table_name = 'prepaid_bills' and column_name = 'replace_stage') then
    if exists (select 1 from public.prepaid_bills where version > 1 or status = 'replacing' or correct_due or waiting_changes <> '[]'::jsonb
                 or topup_state <> 'none' or credit_r > 1 or total_minor is distinct from null and total_minor <> amount_minor
                 or change_kind is not null or replaces_invoice_id is not null) then
      raise exception 'ROLLBACK_BLOCKED: a prepaid bill holds plan change data; roll forward instead (a person decides about each bill)';
    end if;
  end if;
  for s in select jsonb_object_keys(created) loop   -- checked before anything is restored or dropped
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> created ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_prepaid_changes.sql made', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is null then raise exception 'ROLLBACK_DRIFT: % is missing', s; end if;
    d := md5(pg_get_functiondef(s::regprocedure));
    if d <> known -> s ->> 0 and d <> known -> s ->> 1 then
      raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_prepaid_changes.sql made', s;
    end if;
    if d = known -> s ->> 1 and not exists (select 1 from public.zella_function_archive where migration = 'zella_prepaid_changes' and signature = s
                                             and definition_md5 = known -> s ->> 0) then
      raise exception 'ROLLBACK_DRIFT: the archived % is missing', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 1 then
      execute (select definition from public.zella_function_archive where migration = 'zella_prepaid_changes' and signature = s);
      if md5(pg_get_functiondef(s::regprocedure)) <> known -> s ->> 0 then raise exception 'ROLLBACK_DRIFT: the archived % is not the earlier version', s; end if;
    end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_prepaid_changes';
end $$;
drop function if exists public.zella_prepaid_replaced_check(public.billing_invoices);
drop function if exists public.zella_prepaid_invoice_facts(uuid, text);
drop function if exists public.zella_prepaid_is_replaced(uuid, text);
drop function if exists public.zella_prepaid_bill_of_invoice(uuid, text);
drop function if exists public.zella_stripe_after_prepay_topup_finalize(public.billing_outbox);
drop function if exists public.zella_stripe_failed_prepay_topup_finalize(public.billing_outbox);
drop function if exists public.zella_stripe_failed_prepay_topup_item(public.billing_outbox);
drop function if exists public.zella_stripe_failed_prepay_topup_invoice(public.billing_outbox);
drop function if exists public.zella_prepaid_topup_owed(uuid);
drop function if exists public.zella_stripe_after_prepay_topup_item(public.billing_outbox);
drop function if exists public.zella_stripe_after_prepay_topup_invoice(public.billing_outbox);
drop function if exists public.zella_stripe_after_extra_end(public.billing_outbox);
drop function if exists public.zella_prepaid_change_paid(uuid, text, uuid);
drop function if exists public.zella_stripe_after_upgrade(public.billing_outbox);
drop function if exists public.zella_prepaid_after_change(public.billing_outbox);
drop function if exists public.zella_prepaid_correct(uuid);
drop function if exists public.zella_prepaid_changes_tick(uuid);
drop function if exists public.zella_prepaid_bill_step(uuid);
drop function if exists public.zella_prepaid_change_gate(uuid, text, text, text, text, jsonb, text, uuid);
drop function if exists public.zella_prepaid_credit_delete(uuid);
drop function if exists public.zella_prepaid_credit_again(uuid);
drop function if exists public.zella_prepaid_next_total(uuid);
drop function if exists public.zella_prepaid_live_bill(uuid);
do $$ begin   -- argument type prepaid_bills: only while the table is there
  if to_regclass('public.prepaid_bills') is not null then
    drop function if exists public.zella_prepaid_fully_paid(public.prepaid_bills);
    drop function if exists public.zella_prepaid_topup_unneeded(public.prepaid_bills);
    drop function if exists public.zella_prepaid_total(public.prepaid_bills);
  end if;
end $$;
drop index if exists public.prepaid_bills_work_idx;
alter table public.prepaid_bills drop constraint if exists prepaid_bills_replacing_stage;
alter table public.prepaid_bills
  drop column if exists replace_stage, drop column if exists change_kind, drop column if exists change_id, drop column if exists waiting_changes,
  drop column if exists total_minor, drop column if exists credit_r, drop column if exists correct_due, drop column if exists replaces_invoice_id,
  drop column if exists topup_amount_minor, drop column if exists topup_invoice_id, drop column if exists topup_item_id, drop column if exists topup_state,
  drop column if exists topup_paid_at;
alter table public.prepaid_bills drop constraint if exists prepaid_bills_status_check;
alter table public.prepaid_bills add constraint prepaid_bills_status_check check (status in ('issuing', 'open', 'paid', 'voiding', 'void', 'held', 'failed'));
commit;
