-- Zella Voice: a plan change or an extra line while the early plan bill's credit waits (owner decisions D-143 and D-144
-- of 5 Dec 2026; docs/PAYMENTS_ARCHITECTURE.md A7.3, A17 G-23; rules NN-6, NN-11, ARC-4, AUT-3, BIL-3, BIL-4, DB-8,
-- SEC-7, SEC-9, TEN-3). Built on sql/zella_prepaid_bills.sql (G-03).
-- Purpose: the early bill's credit is a pending invoice item on the subscription. Any other invoice Stripe makes for
-- that subscription (an upgrade or an extra line, prorated and invoiced at once) would sweep it up. This file keeps the
-- credit out of every invoice but the renewal, and corrects the bill once the change is paid:
--   1. prepaid_bills gains: status 'replacing' (with replace_stage change | reissue | swap), the change that started it
--      (change_kind, change_id), the changes held for it (waiting_changes: each one's exact outbox command), the total the
--      credit must cover (total_minor; null = amount_minor), the credit_r counter k (key ...:v<n>:credit_r<k>),
--      correct_due, replaces_invoice_id, and the top-up columns (amount, invoice, item, state, paid_at). One row per
--      business and period stays the rule: a reissue moves the same row from v<n> to v<n+1>, and every key carries :v<n>.
--   2. The gate (zella_prepaid_change_gate), in exact text in the two queueing steps (zella_owner_plan_change_confirm,
--      key upgrade:<change>; zella_owner_extra_line_confirm, key extra:<line>:<proration time>). It takes the same
--      arguments as zella_billing_outbox_add and, with the subscription and then the bill row locked:
--        - our credit may be at Stripe and more than 1 hour remains before the renewal: the bill goes to replacing, the
--          credit is deleted (prepay_credit_delete:<item>) and the change is held, unchanged, so its proration is the one
--          the owner saw;
--        - less than 1 hour remains (bill paid or unpaid): the confirm is refused CHANGE_AFTER_RENEWAL, its detail
--          {"renews_at": <the renewal on the business's clock>, "renews_at_utc": <timestamptz>}; nothing is queued or held
--          and the change stays previewed (its quote is valid 15 minutes and would be stale after the renewal; lead
--          review of b19171a9, replacing the earlier "wait for the renewal" rule);
--        - an early bill's credit is 'unknown' (its reply lost) and that bill covers the coming renewal: the confirm is
--          refused CHANGE_BLOCKED_BILLING, detail {"reason": "credit_unknown"}; nothing is queued or held and the change
--          stays previewed. The refusal rolls the confirm back, so no alert is written there; the bill's urgent
--          prepaid_credit_unknown alert says plan changes are refused until it is settled (CodeAnt round 5 on #708);
--        - the business is cancelling or its subscription ended, with our credit at Stripe or on its way: the confirm is
--          refused CHANGE_BLOCKED_BILLING, detail {"reason": "cancelling"} (a held change would be dropped; NN-11);
--        - anything else: queued at once, as before.
--   3. Once Stripe deleted the credit, the held changes are queued under their original keys one at a time, oldest
--      first, each only after the one before it was answered or refused (CodeAnt I). A bill withdrawn with changes held:
--      automatic payment turned on releases them this way; the business cancelling or its subscription ending drops
--      each unsent one (its row 'cancelled', audit billing.prepaid_change_dropped, urgent alert prepaid_change_dropped),
--      never sent (CodeAnt round 5 on #708). A change already released but never at Stripe (pending, or waiting after a
--      429) is cancelled the same way; one whose last result is unknown is resent with its key, never cancelled blind,
--      and an urgent alert (prepaid_change_uncertain) asks a person to check it (CodeAnt P1 on #708, ARC-4). If Stripe refuses the delete
--      because the renewal already used the credit, the credit is recorded as applied and the change is queued at once.
--   4. Once Stripe answered the change (its invoice exists: zella_stripe_after_upgrade, new; zella_stripe_after_extra_update,
--      one exact line), the credit is re-created for the bill's current total (key ...:v<n>:credit_r<k>). No other
--      subscription invoice can be made while it is deleted: every other change waits on the same row.
--   5. The sweep moves on a bill whose next step waits on Stripe's events (a correction whose change is not settled yet,
--      a change Stripe refused, so the credit comes back).
--   6. The correction, once the change is paid (zella_stripe_grant_subscription_update, one exact line):
--        - bill unpaid: v<n> is voided first and its credit deleted only after Stripe confirmed the void (a payment that
--          lands in between makes Stripe refuse the void: the paid bill keeps its credit and swaps it for the new total,
--          as below; #689 A7.3); only after both is v<n+1> issued for the
--          new total, with its own credit (the email says which bill it replaces);
--        - bill paid, higher total: the credit is swapped for the new total and a top-up bill for the difference is
--          issued (keys ...:v<n>:topup_invoice | topup_item | topup_finalize); the period opens only when both are paid;
--        - bill paid, lower total: the credit is swapped for the new total and an urgent alert asks for the refund of the
--          difference (no automatic refunds: a Zella Voice owner refunds it from the admin dashboard, G-08);
--        - the change's payment fails: nothing more (the credit was re-created for the unchanged total);
--        - a later change lowers the total to what the bill paid: an unpaid top-up is withdrawn (voided, or its draft and
--          then its item deleted), never left payable (CodeAnt on #708);
--        - an owed top-up (below) that a later change makes unneeded (the total back to what the bill paid) is cleared:
--          'void', its amount, audit row and alert kept as history, the alert resolved (CodeAnt on #708);
--        - Stripe refuses a top-up step for good (owner, 5 Dec 2026: the difference is always paid, never given away,
--          and the service stays on when the failure is ours, BIL-4): the top-up is withdrawn and recorded 'owed' with
--          its exact amount, the credit stays at the new total, and an urgent alert says "Bill this difference". G-38
--          (its own PR, a go-live blocker) bills it again and keeps the new plan's allowances until it is paid; until
--          then each renewal with an owed top-up raises "Owed top-up at renewal: G-38 not built". If a later change
--          already brought the total back to what the bill paid while that step was on its way, nothing is owed: the
--          top-up is withdrawn as not needed instead (audit billing.prepaid_topup_withdrawn), and the bill moves on
--          (CodeAnt round 8 on #708). The top-up of a paid bill withdrawn (cancel, subscription ended) is removed by
--          the answer of its step on its way, never on a stale state: a draft deleted, a finalized one voided, a
--          refused draft delete (Stripe finalized it) followed by the void; refused for good, it is withdrawn, not owed.
--          A top-up paid before our void answered is recorded paid; the paid amount no longer needed raises the urgent
--          refund alert (no automatic refund, G-08) (CodeAnt on #708, rounds 11 and 12).
--      R1: never two credits at once: a swap deletes first, then places. A swap or reissue starts only while more than
--      1 hour remains. Inside the last hour nothing is swapped: the renewal uses the credit there is, and the renewal
--      invoice carries the difference (an upgrade's difference is Stripe's owner-paid renewal invoice; a lower total
--      raises the refund alert). A renewal invoice with a prepaid credit that comes back below 0 raises the urgent alert
--      "renewal over-credited".
--      R2: a downgrade (its schedule's after-send, key downgrade:<change>) or an extra line ending (zella_stripe_after_extra_end,
--      new) runs the same correction when a bill covers the next period.
--      R3: Pay now on a bill that was replaced (or is being replaced) refuses BILL_REPLACED; the error's detail carries
--      {"replaced_by": <our invoice id of the new bill, or null while it is being issued>}.
--   7. The owner's invoice list adds prepaid, covers_from and replaces; a replaced bill is not payable.
-- Who can do what after it: the owner reads and confirms as before (nothing new is callable by a person); every new
-- function is server only (SEC-7).
-- Dependencies: sql/zella_prepaid_bills.sql (G-03) and the billing chain it needs (docs/admin/DEPLOY_ORDER.md 5c), built,
-- not applied. Version guard (DB-3): each changed function is exactly the version that chain makes (archived first) or
-- this file's; each of the 26 new functions is absent or this file's (the rollback checks the same before it drops any). Read committed only, under the zella_schema_change lock and then the zella_billing_chain lock. Safe to
-- run twice (DB-2).
-- Verify: tests/prepaid_changes/run.sh (SQL and the fake Stripe).
-- Rollback: sql/rollback/zella_prepaid_changes_rollback.sql (exact; refuses while any bill holds data only this file
-- knows, DB-4).
-- Not verified (Stripe test mode, A18): whether Stripe sweeps a pending subscription invoice item into an
-- always_invoice proration invoice (the fake does, so the tests assume it); what Stripe answers when we delete a credit
-- that is already on the renewal invoice; whether a change's proration time from the earlier period is accepted after
-- the renewal (moot: a confirm inside the last hour is refused).
-- Needs the owner's approval before it is applied to production (NN-4); payments_live stays off.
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
  -- every function this file changes: [the version it was written for, this file's]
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
  -- every function this file creates new: each must be absent or exactly this file's version (as CodeAnt E and H on
  -- #703); the rollback checks the same map before it restores or drops anything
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
  if to_regclass('public.prepaid_bills') is null or not exists (select 1 from public.zella_function_archive where migration = 'zella_prepaid_bills') then
    raise exception 'VERSION_MISMATCH: apply sql/zella_prepaid_bills.sql first';
  end if;
  for s in select jsonb_object_keys(created) loop   -- a function whose argument type is missing reads as absent
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> created ->> s then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) = known -> s ->> 0 then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_prepaid_changes', s, d, md5(d))
      on conflict (migration, signature) do nothing;
    elsif md5(d) <> known -> s ->> 1 then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for (%)', s, md5(d);
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 1. The bill's new columns
-- ---------------------------------------------------------------------------------------------------------------
alter table public.prepaid_bills drop constraint if exists prepaid_bills_status_check;
alter table public.prepaid_bills add constraint prepaid_bills_status_check
  check (status in ('issuing', 'open', 'paid', 'voiding', 'void', 'held', 'failed', 'replacing'));
alter table public.prepaid_bills
  add column if not exists replace_stage text check (replace_stage in ('change', 'reissue', 'swap')),
  add column if not exists change_kind text check (change_kind in ('upgrade', 'extra_update', 'downgrade', 'extra_end')),
  add column if not exists change_id uuid,
  add column if not exists waiting_changes jsonb not null default '[]'::jsonb check (jsonb_typeof(waiting_changes) = 'array'),
  add column if not exists total_minor bigint check (total_minor > 0),
  add column if not exists credit_r integer not null default 0 check (credit_r >= 0),
  add column if not exists correct_due boolean not null default false,
  add column if not exists replaces_invoice_id text,
  add column if not exists topup_amount_minor bigint check (topup_amount_minor > 0),
  add column if not exists topup_invoice_id text unique,
  add column if not exists topup_item_id text unique,
  add column if not exists topup_state text not null default 'none' check (topup_state in ('none', 'issuing', 'draft', 'open', 'paid', 'void')),
  add column if not exists topup_paid_at timestamptz;
-- 'owed': Stripe refused the top-up bill for good; the difference is owed and billed again by G-38 (owner, 5 Dec 2026)
alter table public.prepaid_bills drop constraint if exists prepaid_bills_topup_state_check;
alter table public.prepaid_bills add constraint prepaid_bills_topup_state_check
  check (topup_state in ('none', 'issuing', 'draft', 'open', 'paid', 'void', 'owed'));
alter table public.prepaid_bills drop constraint if exists prepaid_bills_replacing_stage;
alter table public.prepaid_bills add constraint prepaid_bills_replacing_stage check ((status = 'replacing') = (replace_stage is not null));
create index if not exists prepaid_bills_work_idx on public.prepaid_bills (period_start)
  where status = 'replacing' or correct_due or waiting_changes <> '[]'::jsonb;

-- ---------------------------------------------------------------------------------------------------------------
-- 2. Helpers
-- ---------------------------------------------------------------------------------------------------------------
-- What the credit must cover (the recurring total of the period).
create or replace function public.zella_prepaid_total(b public.prepaid_bills) returns bigint
language sql immutable set search_path = '' as $$ select coalesce(b.total_minor, b.amount_minor); $$;

-- Paid in full: the bill, and its top-up when there is one.
create or replace function public.zella_prepaid_fully_paid(b public.prepaid_bills) returns boolean
language sql immutable set search_path = '' as $$
  -- an owed top-up (Stripe refused it, our failure) never stops the service (BIL-4); the renewal grant alerts until G-38
  select b.paid_at is not null and b.status in ('paid', 'replacing') and (b.topup_state in ('none', 'void', 'owed') or b.topup_paid_at is not null);
$$;

-- An unpaid top-up the period no longer needs: a later change lowered the total to what the bill already paid.
create or replace function public.zella_prepaid_topup_unneeded(b public.prepaid_bills) returns boolean
language sql immutable set search_path = '' as $$
  select b.paid_at is not null and b.topup_state in ('issuing', 'draft', 'open') and b.topup_paid_at is null
     and coalesce(b.total_minor, b.amount_minor) <= b.amount_minor;
$$;

-- The bill row whose credit may be at Stripe (or still on its way), locked; the caller holds the subscription first.
create or replace function public.zella_prepaid_live_bill(p_business uuid) returns public.prepaid_bills
language sql security definer set search_path = public as $$
  select * from public.prepaid_bills p where p.business_id = p_business
     and (p.credit_status in ('placed', 'deleting') or p.status in ('issuing', 'replacing')
          or exists (select 1 from jsonb_array_elements(p.waiting_changes) e where not (e ->> 'sent')::boolean))
   order by p.period_start desc limit 1 for update;
$$;

-- The next period's recurring total after a change: the plan Price (a scheduled downgrade's lower Price when one waits
-- for the renewal) plus every active extra line. {total} or {error} (an open upgrade not settled yet: wait).
create or replace function public.zella_prepaid_next_total(p_business uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.subscriptions; c public.billing_plan_changes; v_plan bigint; v_extra bigint; v_missing int;
begin
  select * into s from public.subscriptions where business_id = p_business;
  if exists (select 1 from public.billing_plan_changes x where x.subscription_id = s.id and x.status in ('preparing', 'confirmed', 'previewed')
               and not (x.status = 'previewed' and x.preview_expires_at <= now())) then
    return jsonb_build_object('error', 'plan_change_open');
  end if;
  select * into c from public.billing_plan_changes where subscription_id = s.id and status = 'scheduled' order by created_at desc limit 1;
  if c.id is not null then
    select expected_amount_minor into v_plan from public.billing_stripe_links where local_id = c.to_plan_id and local_kind = 'plan_price' and kind = 'price' and business_id = p_business;
  else
    select expected_amount_minor into v_plan from public.billing_stripe_links where stripe_id = s.metadata ->> 'stripe_price' and kind = 'price'
       and business_id = p_business and local_kind = 'plan_price';
  end if;
  if v_plan is null then return jsonb_build_object('error', 'plan_price_unknown'); end if;
  -- only a link the renewal binder accepts for an extra line (as zella_prepaid_recurring, CodeAnt round 8 on #703)
  select count(*) filter (where l.expected_amount_minor is null or coalesce(l.local_kind, '') not in ('extra_location_price', 'extra_phone_number_price')),
         coalesce(sum(l.expected_amount_minor), 0) into v_missing, v_extra
    from public.billing_extra_lines e left join public.billing_stripe_links l on l.stripe_id = e.stripe_price and l.kind = 'price' and l.business_id = p_business
   where e.business_id = p_business and e.status = 'active';
  if v_missing > 0 then return jsonb_build_object('error', 'extra_price_unknown'); end if;
  return jsonb_build_object('total', v_plan + v_extra);
end $$;

-- A new credit for the bill's total (key ...:v<n>:credit_r<k>), never while one is on its way or after a refused one
-- (the outbox already alerted); once the renewal moment has passed it is too late: an urgent alert instead.
create or replace function public.zella_prepaid_credit_again(p_bill uuid) returns text
language plpgsql security definer set search_path = public as $$
declare b public.prepaid_bills;
begin
  select * into b from public.prepaid_bills where id = p_bill for update;
  if b.credit_status <> 'deleted' then return 'none'; end if;
  if exists (select 1 from public.billing_outbox o where o.local_kind = 'prepaid_bill' and o.local_id = b.id and o.kind = 'prepay_credit_r'
               and o.status in ('pending', 'sending', 'retry_wait')) then
    return 'waiting';
  end if;
  if b.credit_r > 0 and exists (select 1 from public.billing_outbox o where o.idempotency_key = public.zella_prepaid_key(b, 'credit_r' || b.credit_r) and o.status = 'held') then
    return 'held';
  end if;
  if now() >= b.period_start then
    if b.paid_at is not null then
      perform public.zella_platform_alert('prepaid_paid_full_renewal', 'Paid early bill, full renewal invoice: refund or void the renewal invoice',
        'the early bill was paid after its credit was removed', 'urgent', b.business_id, 'prepaid_paid_full_renewal:' || b.id);
    else
      perform public.zella_platform_alert('prepaid_correction_manual', 'An early plan bill needs a person: its credit was removed at the renewal',
        'the renewal invoice bills the full price while the early bill is open', 'urgent', b.business_id, 'prepaid_correction_manual:' || b.id);
    end if;
    return 'too_late';
  end if;
  update public.prepaid_bills set credit_r = credit_r + 1, updated_at = now() where id = b.id returning * into b;
  perform public.zella_billing_outbox_add(b.business_id, 'prepay_credit_r', public.zella_prepaid_key(b, 'credit_r' || b.credit_r), 'POST', '/v1/invoiceitems',
    jsonb_build_object('customer', b.stripe_customer_id, 'subscription', b.stripe_subscription_id, 'amount', -public.zella_prepaid_total(b), 'currency', 'usd',
      'description', 'Paid in advance', 'metadata', jsonb_build_object('business_id', b.business_id, 'prepaid_bill_id', b.id, 'version', b.version, 'kind', 'prepaid_credit')),
    'prepaid_bill', b.id);
  return 'credit_r';
end $$;

-- Deletes the bill's placed credit (key prepay_credit_delete:<item>).
create or replace function public.zella_prepaid_credit_delete(p_bill uuid) returns void
language plpgsql security definer set search_path = public as $$
declare b public.prepaid_bills;
begin
  select * into b from public.prepaid_bills where id = p_bill for update;
  if b.credit_status <> 'placed' then return; end if;
  perform public.zella_billing_outbox_add(b.business_id, 'prepay_credit_delete', 'prepay_credit_delete:' || b.stripe_credit_item_id, 'DELETE',
    '/v1/invoiceitems/' || b.stripe_credit_item_id, '{}'::jsonb, 'prepaid_bill', b.id);
  update public.prepaid_bills set credit_status = 'deleting', updated_at = now() where id = b.id;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 3. The gate (called in place of zella_billing_outbox_add by the two confirms)
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_prepaid_change_gate(p_business uuid, p_kind text, p_key text, p_method text, p_path text, p_body jsonb,
  p_local_kind text, p_local_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare b public.prepaid_bills; v_cmd jsonb;
begin
  if p_kind not in ('upgrade', 'extra_update') then raise exception 'INVALID_INPUT'; end if;
  perform 1 from public.subscriptions where business_id = p_business for update;   -- the subscription, then the bill (as the grants)
  -- an early bill's credit whose reply was lost ('unknown') may still be pending at Stripe, where this change's invoice
  -- would sweep it: refused while that bill covers the coming renewal (after it, Stripe's renewal invoice took every
  -- pending item). Nothing is queued or held; the change stays previewed. No alert is written here: the refusal rolls
  -- the confirm back; the bill's urgent prepaid_credit_unknown alert says changes are refused (CodeAnt round 5 on #708).
  if exists (select 1 from public.prepaid_bills p join public.subscriptions s on s.business_id = p.business_id
              where p.business_id = p_business and p.credit_status = 'unknown' and p.period_start >= s.current_period_end) then
    raise exception 'CHANGE_BLOCKED_BILLING' using detail = jsonb_build_object('reason', 'credit_unknown')::text;
  end if;
  b := public.zella_prepaid_live_bill(p_business);
  if b.id is null then
    perform public.zella_billing_outbox_add(p_business, p_kind, p_key, p_method, p_path, p_body, p_local_kind, p_local_id);
    return jsonb_build_object('queued', true);
  end if;
  if exists (select 1 from jsonb_array_elements(b.waiting_changes) e where e ->> 'key' = p_key) then   -- a repeat
    return jsonb_build_object('held', true);
  end if;
  -- the business is cancelling or its subscription ended: a held change would be dropped, never sent (the tick), so the
  -- confirm is refused rather than answered "confirmed" (lead's pick (b), NN-11); nothing is queued or held and the change
  -- stays previewed. A business with no live bill is not affected (queued above, as before).
  if exists (select 1 from public.subscriptions s where s.business_id = p_business
              and (s.status in ('cancelled', 'expired') or coalesce((s.metadata ->> 'cancel_at_period_end')::boolean, false))) then
    raise exception 'CHANGE_BLOCKED_BILLING' using detail = jsonb_build_object('reason', 'cancelling')::text;
  end if;
  -- the last hour: no swap is safe and the quote would be stale after the renewal; the whole confirm is refused
  if clock_timestamp() >= b.period_start - interval '1 hour' then
    raise exception 'CHANGE_AFTER_RENEWAL' using detail = jsonb_build_object('renews_at', public.zella_business_time_text(p_business, b.period_start, true),
      'renews_at_utc', b.period_start)::text;
  end if;
  v_cmd := jsonb_build_object('kind', p_kind, 'key', p_key, 'method', p_method, 'path', p_path, 'body', coalesce(p_body, '{}'::jsonb),
    'local_kind', p_local_kind, 'local_id', p_local_id, 'sent', false, 'held_at', now());
  update public.prepaid_bills set waiting_changes = waiting_changes || jsonb_build_array(v_cmd), change_kind = p_kind, change_id = p_local_id, updated_at = now()
   where id = b.id returning * into b;
  insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data)
  values (p_business, 'billing.prepaid_change_held', 'prepaid_bill', b.id, jsonb_build_object('kind', p_kind, 'key', p_key));
  perform public.zella_prepaid_bill_advance(b.id);   -- the credit delete, or nothing yet (a bill still issuing)
  return jsonb_build_object('held', true);
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 4. The bill's steps: the G-03 chain (zella_prepaid_bill_step), then the changes (zella_prepaid_changes_tick)
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_prepaid_bill_step(p_bill uuid) returns text
language plpgsql security definer set search_path = public as $$
declare b public.prepaid_bills; v_meta jsonb;
begin
  select * into b from public.prepaid_bills where id = p_bill for update;
  if b.id is null then return 'missing'; end if;
  v_meta := jsonb_build_object('business_id', b.business_id, 'prepaid_bill_id', b.id, 'version', b.version);
  if b.status = 'issuing' then
    if b.invoice_state = 'none' then
      perform public.zella_billing_outbox_add(b.business_id, 'prepay_invoice', public.zella_prepaid_key(b, 'invoice'), 'POST', '/v1/invoices',
        jsonb_build_object('customer', b.stripe_customer_id, 'collection_method', 'send_invoice', 'due_date', extract(epoch from b.period_start)::bigint,
          'auto_advance', false, 'pending_invoice_items_behavior', 'exclude', 'description', 'Your Zella Voice plan, paid in advance',
          'metadata', v_meta || jsonb_build_object('kind', 'prepaid_bill')), 'prepaid_bill', b.id);
      return 'invoice';
    elsif b.invoice_state = 'draft' and b.stripe_item_id is null then
      perform public.zella_billing_outbox_add(b.business_id, 'prepay_item', public.zella_prepaid_key(b, 'item'), 'POST', '/v1/invoiceitems',
        jsonb_build_object('customer', b.stripe_customer_id, 'invoice', b.stripe_invoice_id, 'amount', b.amount_minor, 'currency', 'usd',
          'description', 'Plan for the next period, paid in advance', 'metadata', v_meta || jsonb_build_object('kind', 'prepaid_bill')), 'prepaid_bill', b.id);
      return 'item';
    elsif b.invoice_state = 'draft' and b.credit_status = 'none' then
      perform public.zella_billing_outbox_add(b.business_id, 'prepay_credit', public.zella_prepaid_key(b, 'credit'), 'POST', '/v1/invoiceitems',
        jsonb_build_object('customer', b.stripe_customer_id, 'subscription', b.stripe_subscription_id, 'amount', -b.amount_minor, 'currency', 'usd',
          'description', 'Paid in advance', 'metadata', v_meta || jsonb_build_object('kind', 'prepaid_credit')), 'prepaid_bill', b.id);
      return 'credit';
    elsif b.invoice_state = 'draft' and b.credit_status in ('placed', 'applied') then   -- applied: a reissue after the renewal used the credit
      perform public.zella_billing_outbox_add(b.business_id, 'prepay_finalize', public.zella_prepaid_key(b, 'finalize'), 'POST',
        '/v1/invoices/' || b.stripe_invoice_id || '/finalize', '{}'::jsonb, 'prepaid_bill', b.id);
      return 'finalize';
    end if;
    return 'waiting';
  elsif b.status in ('voiding', 'failed') then
    -- one command at a time (G-03, CodeAnt F on #703): the credit delete first; the draft or the invoice only once Stripe
    -- settled the credit (deleted, used, or never placed) and no credit command is on its way
    if b.credit_status = 'placed' then
      perform public.zella_prepaid_credit_delete(b.id);
      return case when b.status = 'failed' then 'failed' else 'withdrawing' end;
    end if;
    -- a credit command Stripe refused (held with its own error) was never created and never blocks the cleanup; one on
    -- its way or held because its reply was lost still does (G-03, CodeAnt round 8 on #703)
    if b.credit_status not in ('none', 'deleted', 'applied')
       or exists (select 1 from public.billing_outbox o where o.local_kind = 'prepaid_bill' and o.local_id = b.id
                     and o.kind in ('prepay_credit', 'prepay_credit_r')
                     and (o.status in ('pending', 'retry_wait', 'sending')
                          or (o.status = 'held' and o.error = 'reply lost after Stripe''s idempotency window'))) then
      return case when b.status = 'failed' then 'failed' else 'withdrawing' end;
    end if;
    -- an item we never recorded may be on the draft (its command on its way, or its reply lost): the draft stays for a
    -- person, as G-03 (CodeAnt on #703; the sweep's alert prepaid_item_unknown)
    if b.invoice_state = 'draft' and b.stripe_item_id is null
       and exists (select 1 from public.billing_outbox o where o.local_kind = 'prepaid_bill' and o.local_id = b.id and o.kind = 'prepay_item'
                     and (o.status = 'sending' or (o.status = 'held' and o.error = 'reply lost after Stripe''s idempotency window'))) then
      return case when b.status = 'failed' then 'failed' else 'withdrawing' end;
    end if;
    if b.invoice_state = 'draft' then
      perform public.zella_billing_outbox_add(b.business_id, 'prepay_draft_delete', 'prepay_draft_delete:' || b.stripe_invoice_id, 'DELETE',
        '/v1/invoices/' || b.stripe_invoice_id, '{}'::jsonb, 'prepaid_bill', b.id);
    elsif b.invoice_state = 'open' then
      perform public.zella_billing_outbox_add(b.business_id, 'prepay_void', 'prepay_void:' || b.stripe_invoice_id, 'POST',
        '/v1/invoices/' || b.stripe_invoice_id || '/void', '{}'::jsonb, 'prepaid_bill', b.id);
    elsif b.invoice_state = 'deleted' and b.stripe_item_id is not null and b.item_deleted_at is null then
      -- Stripe may put a deleted draft's item back to pending, where a later invoice (the renewal) would charge it (G-03)
      perform public.zella_billing_outbox_add(b.business_id, 'prepay_item_delete', 'prepay_item_delete:' || b.stripe_item_id, 'DELETE',
        '/v1/invoiceitems/' || b.stripe_item_id, '{}'::jsonb, 'prepaid_bill', b.id);
    end if;
    select * into b from public.prepaid_bills where id = b.id;
    if b.status = 'failed' then return 'failed'; end if;
    if b.credit_status in ('none', 'deleted') and b.invoice_state in ('none', 'void', 'deleted')
       and (b.invoice_state <> 'deleted' or b.stripe_item_id is null or b.item_deleted_at is not null)
       and not exists (select 1 from public.billing_outbox o where o.local_kind = 'prepaid_bill' and o.local_id = b.id and o.status = 'sending') then
      update public.prepaid_bills set status = 'void', updated_at = now() where id = b.id;
      return 'void';
    end if;
    return 'withdrawing';
  elsif b.status = 'paid' and b.paid_at is not null and b.void_reason is null and b.credit_status = 'deleted' then
    -- a failed bill paid after its credit was deleted (G-03): the credit is re-created while the renewal is ahead
    return public.zella_prepaid_credit_again(b.id);
  end if;
  return 'none';
end $$;

-- Held changes, replacing stages and the correction. Returns what it did.
create or replace function public.zella_prepaid_changes_tick(p_bill uuid) returns text
language plpgsql security definer set search_path = public as $$
declare b public.prepaid_bills; e jsonb; v_list jsonb := '[]'::jsonb; v_free boolean; v_busy boolean; v_amt bigint; v_out text := 'none'; v text;
  v_drop text;
begin
  select * into b from public.prepaid_bills where id = p_bill for update;
  if b.id is null then return 'missing'; end if;
  -- 0. the business is cancelling or its subscription ended (CodeAnt round 5 on #708; lead's pick): a held change that
  -- never reached Stripe is dropped, never released. Its row becomes 'cancelled' (the plan change's existing value, the
  -- extra line's with no failure code), an audit row billing.prepaid_change_dropped keeps the reason, and an urgent alert
  -- names it. Automatic payment turned on is not a reason: the change is released by the normal path below.
  select case when s.status in ('cancelled', 'expired') then 'subscription_ended'
              when coalesce((s.metadata ->> 'cancel_at_period_end')::boolean, false) then 'cancel' end
    into v_drop from public.subscriptions s where s.business_id = b.business_id;
  if v_drop is not null and exists (select 1 from jsonb_array_elements(b.waiting_changes) x where not (x ->> 'sent')::boolean) then
    for e in select * from jsonb_array_elements(b.waiting_changes) x where not (x ->> 'sent')::boolean loop
      if e ->> 'local_kind' = 'plan_change' then
        update public.billing_plan_changes set status = 'cancelled', updated_at = now()
         where id = (e ->> 'local_id')::uuid and business_id = b.business_id and status = 'confirmed';
      elsif e ->> 'local_kind' = 'extra_line' then
        update public.billing_extra_lines set status = 'cancelled', closed_at = coalesce(closed_at, now()), updated_at = now()
         where id = (e ->> 'local_id')::uuid and business_id = b.business_id and status = 'confirmed';
      end if;
      insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data)
      values (b.business_id, 'billing.prepaid_change_dropped', 'prepaid_bill', b.id,
              jsonb_build_object('kind', e ->> 'kind', 'key', e ->> 'key', 'local_kind', e ->> 'local_kind', 'local_id', e ->> 'local_id', 'reason', v_drop));
      perform public.zella_platform_alert('prepaid_change_dropped', 'A held plan change was dropped: the business is leaving',
        (e ->> 'kind') || ' ' || (e ->> 'key') || ' was never sent to Stripe (' || v_drop || ')', 'urgent', b.business_id, 'prepaid_change_dropped:' || (e ->> 'key'));
    end loop;
    update public.prepaid_bills set waiting_changes = (select coalesce(jsonb_agg(x), '[]'::jsonb) from jsonb_array_elements(waiting_changes) x where (x ->> 'sent')::boolean),
           updated_at = now() where id = b.id returning * into b;
    v_out := 'dropped';
  end if;
  -- a change already released to the outbox but not answered (CodeAnt P1 on #708, lead-approved, ARC-4): one that never
  -- reached Stripe (pending with no attempt, or waiting after a definite 429 refusal) is cancelled and dropped the same
  -- way; one whose last result is unknown (5xx, timeout) is never cancelled blind: its resend with the same key
  -- reconciles with Stripe, and one urgent alert asks a person to check it; one on its way finishes
  if v_drop is not null then
    for e in select x.value || jsonb_build_object('oid', o.id, 'ostatus', o.status, 'attempts', o.attempts, 'oerror', coalesce(o.error, ''))
               from jsonb_array_elements(b.waiting_changes) x join public.billing_outbox o on o.idempotency_key = x.value ->> 'key' and o.business_id = b.business_id
              where (x.value ->> 'sent')::boolean and o.status in ('pending', 'retry_wait') loop
      if (e ->> 'ostatus' = 'pending' and (e ->> 'attempts')::int = 0) or (e ->> 'ostatus' = 'retry_wait' and e ->> 'oerror' ~ '\mrate_limit\M') then
        update public.billing_outbox set status = 'cancelled', updated_at = now() where id = (e ->> 'oid')::uuid and status in ('pending', 'retry_wait');
        if e ->> 'local_kind' = 'plan_change' then
          update public.billing_plan_changes set status = 'cancelled', updated_at = now()
           where id = (e ->> 'local_id')::uuid and business_id = b.business_id and status = 'confirmed';
        elsif e ->> 'local_kind' = 'extra_line' then
          update public.billing_extra_lines set status = 'cancelled', closed_at = coalesce(closed_at, now()), updated_at = now()
           where id = (e ->> 'local_id')::uuid and business_id = b.business_id and status = 'confirmed';
        end if;
        insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data)
        values (b.business_id, 'billing.prepaid_change_dropped', 'prepaid_bill', b.id,
                jsonb_build_object('kind', e ->> 'kind', 'key', e ->> 'key', 'local_kind', e ->> 'local_kind', 'local_id', e ->> 'local_id', 'reason', v_drop));
        perform public.zella_platform_alert('prepaid_change_dropped', 'A held plan change was dropped: the business is leaving',
          (e ->> 'kind') || ' ' || (e ->> 'key') || ' was never sent to Stripe (' || v_drop || ')', 'urgent', b.business_id, 'prepaid_change_dropped:' || (e ->> 'key'));
        v_out := 'dropped';
      elsif not exists (select 1 from public.platform_alerts a where a.kind = 'prepaid_change_uncertain' and a.business_id = b.business_id
                          and a.dedupe_key = 'prepaid_change_uncertain:' || (e ->> 'key')) then
        insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data)
        values (b.business_id, 'billing.prepaid_change_uncertain', 'prepaid_bill', b.id, jsonb_build_object('kind', e ->> 'kind', 'key', e ->> 'key', 'reason', v_drop));
        perform public.zella_platform_alert('prepaid_change_uncertain', 'A plan change may still reach Stripe while the business is leaving: a person checks it',
          (e ->> 'kind') || ' ' || (e ->> 'key') || ': its last attempt has no known result, so it is resent with the same key, never cancelled blind (' || v_drop || ')',
          'urgent', b.business_id, 'prepaid_change_uncertain:' || (e ->> 'key'));
      end if;
    end loop;
  end if;
  -- no credit of ours is at Stripe or on its way, and no reissue or swap is between its delete and its new credit
  v_free := b.status <> 'issuing' and (b.status <> 'replacing' or b.replace_stage = 'change') and b.credit_status in ('none', 'deleted', 'applied')
            and not exists (select 1 from public.billing_outbox o where o.local_kind = 'prepaid_bill' and o.local_id = b.id
                              and o.kind in ('prepay_credit', 'prepay_credit_r') and o.status in ('pending', 'sending', 'retry_wait'));
  -- 1. held changes go, under their original keys, once the credit is gone: one at a time (CodeAnt I), the oldest unsent
  -- one, and only while no released change's command is still on its way (pending, sending or retry_wait), so two
  -- updates of the same Stripe subscription are never in flight together. The next is released by the tick its
  -- after-send runs (zella_prepaid_after_change); a refused one frees it through the sweep.
  -- a released change whose reply was lost past Stripe's idempotency window may have taken effect: it stays unresolved
  -- until a person reconciles it (one urgent alert), never taken as answered; a definite refusal frees the queue
  -- (CodeAnt on #708, 6 Dec)
  for e in select x from jsonb_array_elements(b.waiting_changes) x join public.billing_outbox o on o.idempotency_key = x ->> 'key'
            where (x ->> 'sent')::boolean and o.status = 'held' and o.error = 'reply lost after Stripe''s idempotency window'
              and not exists (select 1 from public.platform_alerts a where a.kind = 'prepaid_change_unknown' and a.business_id = b.business_id
                                and a.dedupe_key = 'prepaid_change_unknown:' || (x ->> 'key')) loop
    perform public.zella_platform_alert('prepaid_change_unknown', 'A plan change may have reached Stripe: a person checks it before the credit comes back',
      (e ->> 'kind') || ' ' || (e ->> 'key') || ': its reply was lost; the next change and the credit wait', 'urgent', b.business_id, 'prepaid_change_unknown:' || (e ->> 'key'));
  end loop;
  v_free := v_free and not exists (select 1 from jsonb_array_elements(b.waiting_changes) x join public.billing_outbox o on o.idempotency_key = x ->> 'key'
                                     where (x ->> 'sent')::boolean and (o.status in ('pending', 'sending', 'retry_wait') or (o.status = 'held' and o.error = 'reply lost after Stripe''s idempotency window')));
  for e in select * from jsonb_array_elements(b.waiting_changes) loop
    if not (e ->> 'sent')::boolean and v_free and v_out <> 'released' then
      perform public.zella_billing_outbox_add(b.business_id, e ->> 'kind', e ->> 'key', e ->> 'method', e ->> 'path', e -> 'body', e ->> 'local_kind', (e ->> 'local_id')::uuid);
      e := e || jsonb_build_object('sent', true, 'sent_at', now());
      v_out := 'released';
    end if;
    v_list := v_list || jsonb_build_array(e);
  end loop;
  if v_out = 'released' then
    update public.prepaid_bills set waiting_changes = v_list, updated_at = now() where id = b.id returning * into b;
    insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data)
    values (b.business_id, 'billing.prepaid_change_released', 'prepaid_bill', b.id, jsonb_build_object('credit_status', b.credit_status));
  end if;
  -- 2. a replacement in progress
  if b.status = 'replacing' then
    v_busy := b.credit_status = 'deleting' or exists (select 1 from public.billing_outbox o where o.local_kind = 'prepaid_bill' and o.local_id = b.id
                                                        and o.status in ('pending', 'sending', 'retry_wait'));
    if v_busy then return 'replacing'; end if;
    if b.replace_stage = 'change' then
      -- every change sent and answered by Stripe (its invoice exists, or it was refused) before the credit comes back
      if exists (select 1 from jsonb_array_elements(b.waiting_changes) x
                   where (not (x ->> 'sent')::boolean or exists (select 1 from public.billing_outbox o where o.idempotency_key = x ->> 'key'
                                                                 and (o.status in ('pending', 'sending', 'retry_wait') or (o.status = 'held' and o.error = 'reply lost after Stripe''s idempotency window'))))) then
        return 'replacing';
      end if;
      if b.credit_status = 'deleted' then
        v := public.zella_prepaid_credit_again(b.id);
        if v in ('credit_r', 'waiting') then return v; end if;
      end if;
      update public.prepaid_bills set status = case when paid_at is not null then 'paid' else 'open' end, replace_stage = null,
             waiting_changes = (select coalesce(jsonb_agg(x), '[]'::jsonb) from jsonb_array_elements(waiting_changes) x where not (x ->> 'sent')::boolean), updated_at = now()
       where id = b.id returning * into b;
      v_out := 'changed';
    elsif b.replace_stage = 'reissue' then
      if b.invoice_state not in ('void', 'deleted') then return 'replacing'; end if;
      -- void first (#689 A7.3): v<n>'s credit is deleted only once Stripe confirmed the void, so a payment that lands
      -- before the void keeps its credit; v<n+1> only after the delete is answered
      if b.credit_status = 'placed' then
        perform public.zella_prepaid_credit_delete(b.id);
        return 'replacing';
      end if;
      -- the renewal already used the old credit: v<n+1> bills what that credit netted, the renewal invoice the rest
      v_amt := case when b.credit_status = 'applied'
                    then (select -l.expected_amount_minor from public.billing_stripe_links l where l.stripe_id = b.stripe_credit_item_id)
                    else public.zella_prepaid_total(b) end;
      update public.prepaid_bills set version = version + 1, replaces_invoice_id = stripe_invoice_id, stripe_invoice_id = null, stripe_item_id = null,
             invoice_state = 'none', stripe_credit_item_id = case when credit_status = 'applied' then stripe_credit_item_id end,
             credit_status = case when credit_status = 'applied' then 'applied' else 'none' end, amount_minor = v_amt,
             total_minor = case when credit_status = 'applied' then total_minor else v_amt end,
             status = 'issuing', replace_stage = null, reminded_3d_at = null, reminded_1d_at = null, updated_at = now()
       where id = b.id returning * into b;
      insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data)
      values (b.business_id, 'billing.prepaid_bill_reissued', 'prepaid_bill', b.id, jsonb_build_object('version', b.version, 'amount_minor', b.amount_minor, 'replaces', b.replaces_invoice_id));
      perform public.zella_prepaid_bill_step(b.id);
      return 'reissued';
    elsif b.replace_stage = 'swap' then
      -- a reissue turned into a swap by a payment before the void (void first): the credit is still v<n>'s, for the old
      -- total; it is deleted now (one command at a time, after the void's answer) and re-created for the new total
      if b.credit_status = 'placed' and (select l.expected_amount_minor from public.billing_stripe_links l where l.stripe_id = b.stripe_credit_item_id
                                            and l.business_id = b.business_id) is distinct from -public.zella_prepaid_total(b) then
        perform public.zella_prepaid_credit_delete(b.id);
        return 'replacing';
      end if;
      if b.credit_status = 'deleted' then
        v := public.zella_prepaid_credit_again(b.id);
        if v in ('credit_r', 'waiting') then return v; end if;
      end if;
      update public.prepaid_bills set status = case when paid_at is not null then 'paid' else 'open' end, replace_stage = null, updated_at = now()
       where id = b.id returning * into b;
      v_out := 'swapped';
    end if;
  end if;
  -- 3b. an owed top-up (Stripe refused it) the period no longer needs: a later change brought the total back to what the
  -- bill paid, so nothing is owed (CodeAnt on #708). The credit is already at the new total (the swap); the amount, the
  -- refusal's audit row and its alert stay as history; the alert is resolved with a note; G-38 never bills it.
  if b.status = 'paid' and b.paid_at is not null and b.topup_state = 'owed' and public.zella_prepaid_total(b) <= b.amount_minor then
    update public.prepaid_bills set topup_state = 'void', updated_at = now() where id = b.id returning * into b;
    insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data)
    values (b.business_id, 'billing.prepaid_topup_owed_cleared', 'prepaid_bill', b.id,
            jsonb_build_object('amount_minor', b.topup_amount_minor, 'total_minor', public.zella_prepaid_total(b), 'paid_minor', b.amount_minor));
    perform public.zella_resolve_platform_alerts('prepaid_topup_owed', b.business_id, 'prepaid_topup_owed:' || b.id,
      'A later plan change brought the total back to what was paid: nothing is owed');
    v_out := 'topup_cleared';
  end if;
  -- 3a. an unpaid top-up the period no longer needs is withdrawn, never left payable (CodeAnt on #708): its waiting
  -- commands are cancelled; not made yet -> void; a draft -> deleted (then its item); open -> voided
  if b.status = 'paid' and public.zella_prepaid_topup_unneeded(b) then
    -- a step never sent is cancelled; one waiting to be resent or held as lost may have reached Stripe: it finishes first
    update public.billing_outbox set status = 'cancelled', updated_at = now()
     where local_kind = 'prepaid_bill' and local_id = b.id and status = 'pending' and kind in ('prepay_topup_invoice', 'prepay_topup_item', 'prepay_topup_finalize');
    if not exists (select 1 from public.billing_outbox o where o.local_kind = 'prepaid_bill' and o.local_id = b.id
                     and (o.status in ('sending', 'retry_wait') or (o.status = 'held' and o.error = 'reply lost after Stripe''s idempotency window'
                                                   and o.kind in ('prepay_topup_invoice', 'prepay_topup_item')))
                     and o.kind in ('prepay_topup_invoice', 'prepay_topup_item', 'prepay_topup_finalize')) then
      -- one audit record per real change (DB-13): written only when the void, or the delete or void command, is new; a
      -- later tick while that command is still pending changes nothing and writes nothing
      v := case when b.topup_invoice_id is null then null
                when b.topup_state = 'draft' then 'prepay_draft_delete:' || b.topup_invoice_id else 'prepay_void:' || b.topup_invoice_id end;
      if v is null or not exists (select 1 from public.billing_outbox o where o.idempotency_key = v) then
        if b.topup_invoice_id is null then
          update public.prepaid_bills set topup_state = 'void', updated_at = now() where id = b.id returning * into b;
        elsif b.topup_state = 'draft' then
          perform public.zella_billing_outbox_add(b.business_id, 'prepay_draft_delete', v, 'DELETE',
            '/v1/invoices/' || b.topup_invoice_id, '{}'::jsonb, 'prepaid_bill', b.id);
        else
          perform public.zella_billing_outbox_add(b.business_id, 'prepay_void', v, 'POST',
            '/v1/invoices/' || b.topup_invoice_id || '/void', '{}'::jsonb, 'prepaid_bill', b.id);
        end if;
        insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data)
        values (b.business_id, 'billing.prepaid_topup_withdrawn', 'prepaid_bill', b.id, jsonb_build_object('amount_minor', b.topup_amount_minor, 'reason', 'not_needed'));
        v_out := 'topup_withdrawn';
      end if;
    end if;
  end if;
  -- 3. the top-up bill, once the new credit is placed (it can only be paid with the credit there)
  if b.status = 'paid' and b.topup_state = 'issuing' and b.topup_invoice_id is null and b.credit_status = 'placed' then
    perform public.zella_billing_outbox_add(b.business_id, 'prepay_topup_invoice', public.zella_prepaid_key(b, 'topup_invoice'), 'POST', '/v1/invoices',
      jsonb_build_object('customer', b.stripe_customer_id, 'collection_method', 'send_invoice', 'due_date', extract(epoch from b.period_start)::bigint,
        'auto_advance', false, 'pending_invoice_items_behavior', 'exclude', 'description', 'Your Zella Voice plan change, paid in advance',
        'metadata', jsonb_build_object('business_id', b.business_id, 'prepaid_bill_id', b.id, 'version', b.version, 'kind', 'prepaid_topup')), 'prepaid_bill', b.id);
    v_out := 'topup';
  end if;
  -- 4. the correction once a change is paid
  if b.correct_due and b.status in ('open', 'paid') then
    return public.zella_prepaid_correct(b.id);
  end if;
  -- 5. a held change while our credit is placed and more than 1 hour remains: delete the credit first
  if b.status in ('open', 'paid') and b.credit_status = 'placed' and clock_timestamp() < b.period_start - interval '1 hour'
     and exists (select 1 from jsonb_array_elements(b.waiting_changes) x where not (x ->> 'sent')::boolean) then
    update public.prepaid_bills set status = 'replacing', replace_stage = 'change', updated_at = now() where id = b.id;
    perform public.zella_prepaid_credit_delete(b.id);
    return 'replacing';
  end if;
  return v_out;
end $$;

-- The next command of a bill (the bill row is locked by the caller): the G-03 chain, then the changes.
create or replace function public.zella_prepaid_bill_advance(p_bill uuid) returns text
language plpgsql security definer set search_path = public as $$
declare v text; w text;
begin
  v := public.zella_prepaid_bill_step(p_bill);
  w := public.zella_prepaid_changes_tick(p_bill);
  return case when w in ('none', 'missing') then v else w end;
end $$;

-- The correction (the bill locked; correct_due set by the caller). Waits while the bill or its credit is moving.
create or replace function public.zella_prepaid_correct(p_bill uuid) returns text
language plpgsql security definer set search_path = public as $$
declare b public.prepaid_bills; v jsonb; v_new bigint; v_old bigint; v_paid bigint;
begin
  select * into b from public.prepaid_bills where id = p_bill for update;
  if b.id is null or not b.correct_due then return 'none'; end if;
  if b.credit_status = 'applied' then   -- the renewal already used the credit: its invoice carried the difference (R1)
    update public.prepaid_bills set correct_due = false, updated_at = now() where id = b.id;
    return 'after_renewal';
  end if;
  if b.status not in ('open', 'paid') or b.credit_status <> 'placed' then return 'waiting'; end if;
  v := public.zella_prepaid_next_total(b.business_id);
  if v ? 'error' then return 'waiting'; end if;   -- Stripe's events not all here yet: the sweep comes back
  v_new := (v ->> 'total')::bigint; v_old := public.zella_prepaid_total(b);
  if v_new = v_old then
    update public.prepaid_bills set correct_due = false, updated_at = now() where id = b.id;
    return 'same';
  end if;
  -- R1: no swap or reissue inside the last hour; the renewal invoice carries the difference (correct_due stays, so the
  -- renewal grant accepts it and raises the alerts)
  if clock_timestamp() >= b.period_start - interval '1 hour' then return 'in_hour'; end if;
  insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data)
  values (b.business_id, 'billing.prepaid_bill_corrected', 'prepaid_bill', b.id,
          jsonb_build_object('from_minor', v_old, 'to_minor', v_new, 'paid', b.paid_at is not null, 'change_kind', b.change_kind, 'change_id', b.change_id));
  if b.paid_at is null then
    -- unpaid: void v<n> first; its credit is deleted only after Stripe confirmed the void (a payment that lands in
    -- between makes Stripe refuse the void and the paid bill keeps its credit; #689 A7.3), then v<n+1>
    -- (zella_prepaid_changes_tick)
    update public.prepaid_bills set status = 'replacing', replace_stage = 'reissue', total_minor = v_new, correct_due = false, updated_at = now() where id = b.id;
    if b.invoice_state = 'open' then
      perform public.zella_billing_outbox_add(b.business_id, 'prepay_void', 'prepay_void:' || b.stripe_invoice_id, 'POST',
        '/v1/invoices/' || b.stripe_invoice_id || '/void', '{}'::jsonb, 'prepaid_bill', b.id);
    else
      perform public.zella_prepaid_credit_delete(b.id);
    end if;
    return 'reissue';
  end if;
  v_paid := b.amount_minor + case when b.topup_paid_at is not null then b.topup_amount_minor else 0 end;
  if v_new > v_paid and b.topup_state <> 'none' then
    -- a second higher change after a top-up: one top-up per bill; a person decides (never a guessed bill)
    perform public.zella_platform_alert('prepaid_correction_manual', 'An early plan bill needs a person: a second change after its top-up',
      v_old || ' to ' || v_new, 'urgent', b.business_id, 'prepaid_correction_manual:' || b.id || ':' || v_new);
    update public.prepaid_bills set correct_due = false, updated_at = now() where id = b.id;
    return 'manual';
  end if;
  update public.prepaid_bills set status = 'replacing', replace_stage = 'swap', total_minor = v_new, correct_due = false,
         topup_amount_minor = case when v_new > v_paid then v_new - v_paid else topup_amount_minor end,
         topup_state = case when v_new > v_paid then 'issuing' else topup_state end, updated_at = now()
   where id = b.id;
  if v_new < v_paid then
    perform public.zella_platform_alert('prepaid_refund_needed', 'A paid early plan bill needs a refund', 'the period now costs '
      || public.zella_usd_text(v_new) || '; paid ' || public.zella_usd_text(v_paid) || ' (refund ' || public.zella_usd_text(v_paid - v_new) || ')',
      'urgent', b.business_id, 'prepaid_refund:' || b.id || ':' || v_new);
  end if;
  perform public.zella_prepaid_credit_delete(b.id);
  return 'swap';
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 5. Stripe's answers
-- ---------------------------------------------------------------------------------------------------------------
-- The change's own answer (its invoice exists): the bill whose held change it was moves on (the credit comes back).
create or replace function public.zella_prepaid_after_change(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare v_bill uuid;
begin
  select p.id into v_bill from public.prepaid_bills p where p.business_id = r.business_id
     and exists (select 1 from jsonb_array_elements(p.waiting_changes) e where e ->> 'key' = r.idempotency_key);
  if v_bill is not null then perform public.zella_prepaid_bill_advance(v_bill); end if;
end $$;

create or replace function public.zella_stripe_after_upgrade(r public.billing_outbox) returns void
language sql security definer set search_path = public as $$ select public.zella_prepaid_after_change(r); $$;

-- The change was paid (zella_stripe_grant_subscription_update) or lowered the next period (R2): the bill covering the
-- next period is corrected.
create or replace function public.zella_prepaid_change_paid(p_business uuid, p_kind text default null, p_id uuid default null) returns text
language plpgsql security definer set search_path = public as $$
declare s public.subscriptions; b public.prepaid_bills;
begin
  select * into s from public.subscriptions where business_id = p_business for update;
  select * into b from public.prepaid_bills where business_id = p_business and period_start = s.current_period_end
     and status not in ('voiding', 'void', 'failed', 'held') for update;
  if b.id is null then return 'none'; end if;
  update public.prepaid_bills set correct_due = true, change_kind = coalesce(p_kind, change_kind), change_id = coalesce(p_id, change_id), updated_at = now() where id = b.id;
  return public.zella_prepaid_bill_advance(b.id);
end $$;

-- R2: an extra line ending at the period end (its quantity lowered at Stripe without proration)
create or replace function public.zella_stripe_after_extra_end(r public.billing_outbox) returns void
language sql security definer set search_path = public as $$ select public.zella_prepaid_change_paid(r.business_id, 'extra_end', r.local_id); $$;

-- The re-created credit (key ...:credit_r<k>), for the bill's total; a repeat changes nothing.
create or replace function public.zella_stripe_after_prepay_credit_r(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare b public.prepaid_bills := public.zella_prepaid_bill_for(r);
begin
  if (r.response ->> 'amount')::bigint is distinct from (r.body ->> 'amount')::bigint or (r.body ->> 'amount')::bigint is distinct from -public.zella_prepaid_total(b)
     or r.response ->> 'subscription' is distinct from b.stripe_subscription_id or r.response ->> 'invoice' is not null then
    raise exception 'BINDING: Stripe''s re-created prepaid credit differs';
  end if;
  perform public.zella_stripe_link_add(r.stripe_id, 'invoice_item', b.business_id, (r.response ->> 'livemode')::boolean, 'prepaid_credit', b.id, -public.zella_prepaid_total(b));
  update public.prepaid_bills set stripe_credit_item_id = r.stripe_id, credit_status = 'placed', updated_at = now() where id = b.id and credit_status = 'deleted';
  perform public.zella_prepaid_bill_advance(b.id);
end $$;

-- A void Stripe accepted: the bill's own invoice, or its top-up.
create or replace function public.zella_stripe_after_prepay_void(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare b public.prepaid_bills := public.zella_prepaid_bill_for(r);
begin
  if r.response ->> 'status' is distinct from 'void' then raise exception 'BINDING: Stripe did not void the early bill'; end if;
  if b.topup_invoice_id is not null and r.path = '/v1/invoices/' || b.topup_invoice_id || '/void' then
    update public.prepaid_bills set topup_state = case when topup_state = 'owed' then 'owed' else 'void' end, updated_at = now() where id = b.id;
    return;
  end if;
  update public.prepaid_bills set invoice_state = 'void', updated_at = now() where id = b.id;
  perform public.zella_prepaid_bill_advance(b.id);
end $$;

-- A deleted draft: the top-up's (it becomes void, or stays owed, then its item is deleted) or the bill's own (G-03).
create or replace function public.zella_stripe_after_prepay_draft_delete(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare b public.prepaid_bills := public.zella_prepaid_bill_for(r);
begin
  if coalesce((r.response ->> 'deleted')::boolean, false) is not true then raise exception 'BINDING: Stripe did not delete the draft'; end if;
  if b.topup_invoice_id is not null and r.path = '/v1/invoices/' || b.topup_invoice_id then
    update public.prepaid_bills set topup_state = case when topup_state = 'owed' then 'owed' else 'void' end, updated_at = now() where id = b.id;
    if b.topup_item_id is not null then   -- Stripe may put it back to pending, where the renewal would charge it
      perform public.zella_billing_outbox_add(b.business_id, 'prepay_item_delete', 'prepay_item_delete:' || b.topup_item_id, 'DELETE',
        '/v1/invoiceitems/' || b.topup_item_id, '{}'::jsonb, 'prepaid_bill', b.id);
    end if;
    return;
  end if;
  update public.prepaid_bills set invoice_state = 'deleted', updated_at = now() where id = b.id;
  perform public.zella_prepaid_bill_advance(b.id);
end $$;

create or replace function public.zella_stripe_after_prepay_item_delete(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare b public.prepaid_bills := public.zella_prepaid_bill_for(r);
begin
  if coalesce((r.response ->> 'deleted')::boolean, false) is not true then raise exception 'BINDING: Stripe did not delete the early bill item'; end if;
  if r.path is distinct from '/v1/invoiceitems/' || b.stripe_item_id then return; end if;   -- the top-up's item: nothing more to record
  update public.prepaid_bills set item_deleted_at = coalesce(item_deleted_at, now()), updated_at = now() where id = b.id;
  perform public.zella_prepaid_bill_advance(b.id);
end $$;

-- A top-up Stripe refused for good (invoice, item or finalize). Owner, 5 Dec 2026: the difference is always paid, never
-- given away, and the service stays on when the failure is ours (BIL-4). The top-up is withdrawn (draft deleted, then
-- its item; an open one voided) and recorded as owed with its exact amount; the credit stays at the new total, so the
-- renewal is $0; an urgent alert names the amount to bill. Billing it again and the plan's allowances while it is owed
-- are G-38 (a go-live blocker): until then the renewal grant raises a second urgent alert.
create or replace function public.zella_prepaid_topup_owed(p_bill uuid) returns text
language plpgsql security definer set search_path = public as $$
declare b public.prepaid_bills;
begin
  select * into b from public.prepaid_bills where id = p_bill for update;
  if b.id is null or b.topup_state not in ('issuing', 'draft', 'open') or b.topup_paid_at is not null then return 'none'; end if;
  update public.billing_outbox set status = 'cancelled', updated_at = now()
   where local_kind = 'prepaid_bill' and local_id = b.id and status in ('pending', 'retry_wait') and kind in ('prepay_topup_invoice', 'prepay_topup_item', 'prepay_topup_finalize');
  -- a later change brought the total back to what the bill paid while this step was on its way: nothing is owed, so the
  -- top-up is withdrawn as not needed (as zella_prepaid_changes_tick 3a), never recorded as owed (CodeAnt round 8 on #708)
  if public.zella_prepaid_topup_unneeded(b) or (b.paid_at is not null and b.void_reason in ('cancel', 'subscription_ended')) then
    if b.topup_invoice_id is null then
      update public.prepaid_bills set topup_state = 'void', updated_at = now() where id = b.id;
    elsif b.topup_state = 'draft' then
      perform public.zella_billing_outbox_add(b.business_id, 'prepay_draft_delete', 'prepay_draft_delete:' || b.topup_invoice_id, 'DELETE',
        '/v1/invoices/' || b.topup_invoice_id, '{}'::jsonb, 'prepaid_bill', b.id);
    else
      perform public.zella_billing_outbox_add(b.business_id, 'prepay_void', 'prepay_void:' || b.topup_invoice_id, 'POST',
        '/v1/invoices/' || b.topup_invoice_id || '/void', '{}'::jsonb, 'prepaid_bill', b.id);
    end if;
    insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data)
    values (b.business_id, 'billing.prepaid_topup_withdrawn', 'prepaid_bill', b.id, jsonb_build_object('amount_minor', b.topup_amount_minor,
            'reason', case when public.zella_prepaid_topup_unneeded(b) then 'not_needed' else b.void_reason end));
    return 'not_needed';
  end if;
  if b.topup_invoice_id is not null and b.topup_state = 'draft' then
    perform public.zella_billing_outbox_add(b.business_id, 'prepay_draft_delete', 'prepay_draft_delete:' || b.topup_invoice_id, 'DELETE',
      '/v1/invoices/' || b.topup_invoice_id, '{}'::jsonb, 'prepaid_bill', b.id);
  elsif b.topup_invoice_id is not null and b.topup_state = 'open' then
    perform public.zella_billing_outbox_add(b.business_id, 'prepay_void', 'prepay_void:' || b.topup_invoice_id, 'POST',
      '/v1/invoices/' || b.topup_invoice_id || '/void', '{}'::jsonb, 'prepaid_bill', b.id);
  end if;
  update public.prepaid_bills set topup_state = 'owed', updated_at = now() where id = b.id;
  insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data)
  values (b.business_id, 'billing.prepaid_topup_owed', 'prepaid_bill', b.id, jsonb_build_object('amount_minor', b.topup_amount_minor, 'invoice', b.topup_invoice_id));
  perform public.zella_platform_alert('prepaid_topup_owed', 'Bill this difference: ' || public.zella_usd_text(b.topup_amount_minor) || ' owed for a plan change',
    'Stripe refused the plan change top-up bill; the service stays on and the difference is owed', 'urgent', b.business_id, 'prepaid_topup_owed:' || b.id);
  return 'owed';
end $$;

-- The top-up bill: invoice -> item -> finalize, each with its own key.
create or replace function public.zella_stripe_after_prepay_topup_invoice(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare b public.prepaid_bills := public.zella_prepaid_bill_for(r);
begin
  if r.response ->> 'customer' is distinct from b.stripe_customer_id or r.response ->> 'status' is distinct from 'draft' then
    raise exception 'BINDING: Stripe''s top-up bill is not the draft we asked for';
  end if;
  if b.topup_invoice_id is not null and b.topup_invoice_id <> r.stripe_id then raise exception 'BINDING: a second top-up invoice'; end if;
  perform public.zella_stripe_link_add(r.stripe_id, 'invoice', b.business_id, (r.response ->> 'livemode')::boolean, 'prepaid_bill', b.id, b.topup_amount_minor);
  update public.prepaid_bills set topup_invoice_id = r.stripe_id, topup_state = case when topup_state = 'issuing' then 'draft' else topup_state end, updated_at = now()
   where id = b.id returning * into b;
  if b.paid_at is not null and b.void_reason in ('cancel', 'subscription_ended') and b.topup_paid_at is null then   -- withdrawn while this step was on its way (CodeAnt round 12)
    update public.prepaid_bills set topup_state = 'draft', updated_at = now() where id = b.id and topup_state in ('none', 'issuing');
    perform public.zella_billing_outbox_add(b.business_id, 'prepay_draft_delete', 'prepay_draft_delete:' || r.stripe_id, 'DELETE',
      '/v1/invoices/' || r.stripe_id, '{}'::jsonb, 'prepaid_bill', b.id);
    return;
  end if;
  if b.topup_state not in ('draft', 'open') or public.zella_prepaid_topup_unneeded(b) then perform public.zella_prepaid_bill_advance(b.id); return; end if;
  perform public.zella_billing_outbox_add(b.business_id, 'prepay_topup_item', public.zella_prepaid_key(b, 'topup_item'), 'POST', '/v1/invoiceitems',
    jsonb_build_object('customer', b.stripe_customer_id, 'invoice', b.topup_invoice_id, 'amount', b.topup_amount_minor, 'currency', 'usd',
      'description', 'Plan change for the next period, paid in advance',
      'metadata', jsonb_build_object('business_id', b.business_id, 'prepaid_bill_id', b.id, 'version', b.version, 'kind', 'prepaid_topup')), 'prepaid_bill', b.id);
end $$;

create or replace function public.zella_stripe_after_prepay_topup_item(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare b public.prepaid_bills := public.zella_prepaid_bill_for(r);
begin
  if (r.response ->> 'amount')::bigint is distinct from b.topup_amount_minor or r.response ->> 'invoice' is distinct from b.topup_invoice_id then
    raise exception 'BINDING: Stripe''s top-up item differs';
  end if;
  if b.topup_item_id is not null and b.topup_item_id <> r.stripe_id then raise exception 'BINDING: a second top-up item'; end if;
  perform public.zella_stripe_link_add(r.stripe_id, 'invoice_item', b.business_id, (r.response ->> 'livemode')::boolean, 'prepaid_bill', b.id, b.topup_amount_minor);
  update public.prepaid_bills set topup_item_id = r.stripe_id, updated_at = now() where id = b.id returning * into b;
  if b.paid_at is not null and b.void_reason in ('cancel', 'subscription_ended') and b.topup_paid_at is null and b.topup_state = 'draft' then   -- withdrawn while this step was on its way (CodeAnt round 12)
    perform public.zella_billing_outbox_add(b.business_id, 'prepay_draft_delete', 'prepay_draft_delete:' || b.topup_invoice_id, 'DELETE',
      '/v1/invoices/' || b.topup_invoice_id, '{}'::jsonb, 'prepaid_bill', b.id);
    return;
  end if;
  if b.topup_state <> 'draft' or public.zella_prepaid_topup_unneeded(b) then perform public.zella_prepaid_bill_advance(b.id); return; end if;
  perform public.zella_billing_outbox_add(b.business_id, 'prepay_topup_finalize', public.zella_prepaid_key(b, 'topup_finalize'), 'POST',
    '/v1/invoices/' || b.topup_invoice_id || '/finalize', '{}'::jsonb, 'prepaid_bill', b.id);
end $$;

create or replace function public.zella_stripe_after_prepay_topup_finalize(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare b public.prepaid_bills := public.zella_prepaid_bill_for(r);
begin
  if r.stripe_id is distinct from b.topup_invoice_id or (r.response ->> 'total')::bigint is distinct from b.topup_amount_minor
     or (r.response ->> 'amount_due')::bigint is distinct from b.topup_amount_minor or r.response ->> 'status' not in ('open', 'paid') then
    raise exception 'BINDING: Stripe''s finalized top-up bill differs';
  end if;
  update public.prepaid_bills set topup_state = 'open', updated_at = now() where id = b.id and topup_state = 'draft' returning * into b;
  if b.paid_at is not null and b.void_reason in ('cancel', 'subscription_ended') and b.topup_paid_at is null then   -- withdrawn while this step was on its way: void it, never left payable (CodeAnt round 12)
    perform public.zella_billing_outbox_add(b.business_id, 'prepay_void', 'prepay_void:' || b.topup_invoice_id, 'POST',
      '/v1/invoices/' || b.topup_invoice_id || '/void', '{}'::jsonb, 'prepaid_bill', b.id);
    return;
  end if;
  perform public.zella_prepaid_bill_advance(b.id);   -- withdrawn at once if a later change made it unneeded
end $$;

-- A refused step (the outbox already holds it and raises an urgent alert): as G-03 (a refused credit delete is read by its
-- class: already invoiced = used, not found = deleted, anything else stays deleting with an urgent alert and stops
-- there, CodeAnt D on #703), and a settled credit on a bill being replaced moves the replacement on. A refused issuing
-- step of a bill withdrawn while it was on its way, and a draft delete refused because Stripe finalized it, continue the
-- cleanup as in G-03 (CodeAnt round 5 on #703).
create or replace function public.zella_prepaid_failed(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare b public.prepaid_bills := public.zella_prepaid_bill_for(r);
begin
  if r.kind = 'prepay_credit_delete' then
    if r.error ~ '\minvoice_not_editable\M' then   -- the renewal used it: a held change goes at once (G-23)
      update public.prepaid_bills set credit_status = 'applied', updated_at = now() where id = b.id and credit_status = 'deleting';
      if public.zella_prepaid_bills_nothing(b) then perform public.zella_prepaid_credit_no_bill(b); end if;
      perform public.zella_prepaid_bill_advance(b.id);
    elsif r.error ~ '\mresource_missing\M' then
      update public.prepaid_bills set credit_status = 'deleted', updated_at = now() where id = b.id and credit_status = 'deleting';
      perform public.zella_prepaid_bill_advance(b.id);
    else
      perform public.zella_platform_alert('prepaid_credit_unresolved', 'An early bill credit may still be pending at Stripe: a person checks it',
        'the credit delete was refused: ' || left(coalesce(r.error, 'no reason given'), 200), 'urgent', b.business_id, 'prepaid_credit_unresolved:' || b.id);
    end if;
  elsif r.kind = 'prepay_finalize' and b.status = 'issuing' then
    perform public.zella_prepaid_fail(b.id, 'finalize_refused');
  elsif r.kind = 'prepay_credit_r' then   -- the paid bill has no credit: the renewal would bill the full price
    perform public.zella_platform_alert('prepaid_paid_full_renewal', 'Paid early bill, full renewal invoice: refund or void the renewal invoice',
      'the credit could not be re-created', 'urgent', b.business_id, 'prepaid_paid_full_renewal:' || b.id);
  elsif r.kind in ('prepay_topup_invoice', 'prepay_topup_item', 'prepay_topup_finalize') then
    perform public.zella_prepaid_topup_owed(b.id);
    perform public.zella_prepaid_bill_advance(b.id);   -- a swap or correction waiting on this step moves on (CodeAnt round 8)
  elsif r.kind = 'prepay_item_delete' then
    if r.error like '%resource_missing%' then   -- Stripe deleted it with its draft: gone
      update public.prepaid_bills set item_deleted_at = coalesce(item_deleted_at, now()), updated_at = now()
       where id = b.id and r.path = '/v1/invoiceitems/' || b.stripe_item_id;
      perform public.zella_prepaid_bill_advance(b.id);
    else
      perform public.zella_platform_alert('prepaid_item_pending', 'An early bill item may still be pending at Stripe: a person deletes it',
        'the item of a deleted early bill draft could not be deleted', 'urgent', b.business_id, 'prepaid_item_pending:' || b.id);
    end if;
  elsif r.kind = 'prepay_draft_delete' and b.topup_invoice_id is not null and r.path = '/v1/invoices/' || b.topup_invoice_id then
    -- the top-up's draft delete refused because Stripe did finalize it (its reply was lost): a top-up the bill no longer
    -- bills (withdrawn, or a later change made it unneeded) is voided, never left open and payable (CodeAnt round 12)
    if b.topup_state = 'draft' and b.topup_paid_at is null
       and ((b.paid_at is not null and b.void_reason in ('cancel', 'subscription_ended')) or public.zella_prepaid_topup_unneeded(b)) then
      update public.prepaid_bills set topup_state = 'open', updated_at = now() where id = b.id;
      perform public.zella_billing_outbox_add(b.business_id, 'prepay_void', 'prepay_void:' || b.topup_invoice_id, 'POST',
        '/v1/invoices/' || b.topup_invoice_id || '/void', '{}'::jsonb, 'prepaid_bill', b.id);
    end if;
  elsif r.kind = 'prepay_draft_delete' then
    if b.status in ('failed', 'voiding') and b.invoice_state = 'draft' then
      update public.prepaid_bills set invoice_state = 'open', updated_at = now() where id = b.id;
      perform public.zella_prepaid_bill_advance(b.id);
    end if;
  elsif b.status = 'issuing' then
    update public.prepaid_bills set status = 'held', updated_at = now() where id = b.id;
  elsif b.status in ('voiding', 'failed') then   -- withdrawn while this issuing step was on its way: it was never created
    perform public.zella_prepaid_bill_advance(b.id);   -- at Stripe, so the cleanup goes on (G-03, CodeAnt round 5 on #703)
  end if;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 6. The grants and the stop
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_stripe_failed_prepay_topup_invoice(r public.billing_outbox) returns void language sql security definer set search_path = public as $$ select public.zella_prepaid_failed(r); $$;
create or replace function public.zella_stripe_failed_prepay_topup_item(r public.billing_outbox) returns void language sql security definer set search_path = public as $$ select public.zella_prepaid_failed(r); $$;
create or replace function public.zella_stripe_failed_prepay_topup_finalize(r public.billing_outbox) returns void language sql security definer set search_path = public as $$ select public.zella_prepaid_failed(r); $$;

create or replace function public.zella_prepaid_bill_paid(p_business uuid, p_period_start timestamptz) returns boolean
language sql stable security definer set search_path = public as $$
  select p_period_start is not null and exists (select 1 from public.prepaid_bills p where p.business_id = p_business and p.period_start = p_period_start
                                                  and public.zella_prepaid_fully_paid(p));
$$;

create or replace function public.zella_prepaid_open_held(p_bill uuid) returns boolean
language plpgsql security definer set search_path = public as $$
declare b public.prepaid_bills; s public.subscriptions; v_was text; per public.billing_periods;
begin
  select * into b from public.prepaid_bills where id = p_bill for update;
  if b.renewal_period_end is null or b.granted_at is not null or not public.zella_prepaid_fully_paid(b) then return false; end if;
  select * into s from public.subscriptions where id = b.subscription_id for update;
  if s.external_subscription_id is distinct from b.stripe_subscription_id then raise exception 'BINDING: not this business''s current subscription'; end if;
  if s.current_period_start is not null and s.current_period_start >= b.period_start then   -- already opened
    update public.prepaid_bills set granted_at = now(), updated_at = now() where id = b.id; return false;
  end if;
  v_was := s.status;
  if s.status <> 'active' and not public.zella_subscription_transition_ok(s.status, 'active') then
    if s.status = 'suspended_dispute' then
      -- disputed after its renewal was held (G-03, CodeAnt on #703, 6 Dec): the payment stands and the period becomes the
      -- saved state, as the renewal grant's dispute path does; service stays suspended and no period opens (§7)
      update public.subscriptions set metadata = metadata || jsonb_build_object('saved_status', 'active'), current_period_start = b.period_start,
             current_period_end = b.renewal_period_end where id = s.id;
      update public.prepaid_bills set granted_at = now(), updated_at = now() where id = b.id;
      return false;
    end if;
    raise exception 'BINDING: subscription is % and cannot renew', s.status;
  end if;
  update public.subscriptions set status = 'active', current_period_start = b.period_start, current_period_end = b.renewal_period_end, past_due_since = null, updated_at = now()
   where id = s.id;
  per := public.zella_billing_open_period(b.business_id, greatest(b.period_start, least(now(), b.renewal_period_end - interval '1 second')));
  if per.id is not null and per.business_plan_id is distinct from b.renewal_plan_version_id then
    raise exception 'BINDING: Stripe billed plan version % but the period uses %', b.renewal_plan_version_id, per.business_plan_id;
  end if;
  update public.prepaid_bills set granted_at = now(), updated_at = now() where id = b.id;
  perform public.zella_notify_owners(b.business_id, 'payment_received', 'Payment received', 'Thank you. Your plan bill is paid and your service is fully back on.', 'info', 'settings');
  return true;
end $$;

-- Called by the renewal grant: true when the renewal may open the period. A renewal without our credit is an ordinary
-- renewal (true). With it, the renewal must be the bill's period; its recurring lines must equal the credit, unless a
-- change was made after the last swap (R1: the renewal invoice carries the difference; below 0 is "renewal
-- over-credited"). It opens only when the bill (and its top-up) is paid.
create or replace function public.zella_prepaid_renewal_ok(o jsonb, p_business uuid, p_start timestamptz, p_end timestamptz, v jsonb) returns boolean
language plpgsql security definer set search_path = public as $$
declare v_bill uuid; v_n int; b public.prepaid_bills; v_recurring bigint; v_credit bigint;
begin
  select count(*), min(l.local_id::text)::uuid, -min(l.expected_amount_minor) into v_n, v_bill, v_credit
    from jsonb_array_elements(coalesce(o #> '{lines,data}', '[]'::jsonb)) x
    join public.billing_stripe_links l on l.kind = 'invoice_item' and l.local_kind = 'prepaid_credit'
     and l.stripe_id = coalesce(x #>> '{parent,invoice_item_details,invoice_item}', x ->> 'invoice_item');
  if v_n = 0 then return true; end if;
  if v_n > 1 then raise exception 'BINDING: more than one prepaid credit on a renewal'; end if;
  select * into b from public.prepaid_bills where id = v_bill and business_id = p_business for update;
  if b.id is null then raise exception 'BINDING: prepaid credit of another business'; end if;
  if abs(extract(epoch from (p_start - b.period_start))) > 60 then raise exception 'BINDING: the renewal is not the prepaid period'; end if;
  select coalesce(sum((x ->> 'amount')::bigint), 0) into v_recurring from jsonb_array_elements(coalesce(o #> '{lines,data}', '[]'::jsonb)) x
   where coalesce(x #>> '{parent,invoice_item_details,invoice_item}', x ->> 'invoice_item') is null;
  if v_recurring <> v_credit then
    if not b.correct_due then
      raise exception 'BINDING: the renewal''s recurring lines (%) differ from the prepaid bill (%)', v_recurring, v_credit;
    end if;
    if (o ->> 'total')::bigint < 0 or v_recurring < v_credit then
      perform public.zella_platform_alert('prepaid_renewal_over_credited', 'Renewal over-credited: a person checks the customer balance',
        'recurring ' || v_recurring || ', credit ' || v_credit, 'urgent', p_business, 'prepaid_over_credited:' || b.id);
    end if;
    if v_recurring < v_credit and b.paid_at is not null then
      perform public.zella_platform_alert('prepaid_refund_needed', 'A paid early plan bill needs a refund', 'the period now costs '
        || public.zella_usd_text(v_recurring) || '; the credit was ' || public.zella_usd_text(v_credit), 'urgent', p_business, 'prepaid_refund:' || b.id || ':' || v_recurring);
    end if;
  end if;
  update public.prepaid_bills set credit_status = 'applied', renewal_invoice_id = o ->> 'id', renewal_period_end = p_end, correct_due = false,
         renewal_plan_version_id = (v ->> 'plan_version_id')::uuid, updated_at = now() where id = b.id returning * into b;
  if public.zella_prepaid_bills_nothing(b) then perform public.zella_prepaid_credit_no_bill(b); return false; end if;   -- nothing billed: a person checks
  if b.topup_state = 'owed' then   -- G-38 (go-live blocker) bills it and keeps the new plan's allowances until it is paid
    perform public.zella_platform_alert('prepaid_topup_owed_renewal', 'Owed top-up at renewal: G-38 not built',
      public.zella_usd_text(b.topup_amount_minor) || ' owed for a plan change is unbilled at this renewal', 'urgent', p_business, 'prepaid_topup_owed_renewal:' || (o ->> 'id'));
  end if;
  if public.zella_prepaid_fully_paid(b) then
    update public.prepaid_bills set granted_at = now(), updated_at = now() where id = b.id;
    return true;
  end if;
  return false;   -- unpaid: no new period; the stop holds from the renewal moment (D-137) until the bill is paid
end $$;

-- invoice.paid, billing reason manual: our early bill (any version) or its top-up; anything else is held for a person.
create or replace function public.zella_stripe_grant_manual(o jsonb, b jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare v_biz uuid := (b ->> 'business_id')::uuid; p public.prepaid_bills; v_need bigint;
begin
  if b ->> 'link_kind' is distinct from 'invoice' or b ->> 'local_kind' is distinct from 'prepaid_bill' then
    raise exception 'BINDING: billing reason manual is not handled';
  end if;
  -- the subscription first, then the bill: the same order as the renewal grant and the withdrawal (no deadlock)
  perform 1 from public.subscriptions where business_id = v_biz for update;
  select * into p from public.prepaid_bills where id = (b ->> 'local_id')::uuid and business_id = v_biz for update;
  if p.id is null then raise exception 'BINDING: not our early bill'; end if;
  if p.topup_invoice_id is not null and p.topup_invoice_id = o ->> 'id' then   -- the top-up (G-23)
    if (o ->> 'amount_paid')::bigint is distinct from p.topup_amount_minor then raise exception 'BINDING: top-up paid at another amount'; end if;
    if p.topup_paid_at is not null then return; end if;
    update public.prepaid_bills set topup_paid_at = now(), topup_state = 'paid', updated_at = now() where id = p.id;
    insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data)
    values (v_biz, 'billing.prepaid_topup_paid', 'prepaid_bill', p.id, jsonb_build_object('invoice', o ->> 'id', 'amount_minor', p.topup_amount_minor));
    -- the needed top-up, recomputed under this lock: a later change may have made it smaller or unneeded while our void
    -- was on its way (CodeAnt P2 on #708). The payment stands; the void can't happen now; the paid amount no longer
    -- needed raises the urgent refund alert (no automatic refund: a Zella Voice owner decides, D-190, G-08)
    v_need := greatest(public.zella_prepaid_total(p) - p.amount_minor, 0);
    if p.topup_amount_minor > v_need then
      update public.billing_outbox set status = 'cancelled', updated_at = now()
       where local_kind = 'prepaid_bill' and local_id = p.id and status in ('pending', 'retry_wait') and kind in ('prepay_void', 'prepay_draft_delete')
         and path in ('/v1/invoices/' || p.topup_invoice_id || '/void', '/v1/invoices/' || p.topup_invoice_id);
      perform public.zella_platform_alert('prepaid_refund_needed', 'A paid early plan bill needs a refund', 'the plan change top-up was paid ('
        || public.zella_usd_text(p.topup_amount_minor) || ') but the period now needs ' || public.zella_usd_text(v_need) || ' more (refund '
        || public.zella_usd_text(p.topup_amount_minor - v_need) || ')', 'urgent', v_biz, 'prepaid_refund:' || p.id || ':topup');
    end if;
    if not public.zella_prepaid_open_held(p.id) then
      perform public.zella_notify_owners(v_biz, 'prepaid_bill_paid', 'Plan bill paid',
        'Thank you. The bill for your plan change is paid, so your service continues without a break.', 'info', 'settings/billing/invoices');
    end if;
    return;
  end if;
  if p.stripe_invoice_id is distinct from o ->> 'id' then
    -- an earlier version, replaced: Stripe can't take a payment on a void invoice, so this is a payment we did not
    -- expect; the money is recorded and a Zella Voice owner refunds it from the admin dashboard (no automatic refunds, G-08)
    if exists (select 1 from public.billing_stripe_links l where l.stripe_id = o ->> 'id' and l.kind = 'invoice' and l.local_kind = 'prepaid_bill' and l.local_id = p.id)
       and p.replaces_invoice_id is not null then
      perform public.zella_platform_alert('prepaid_paid_replaced', 'A replaced early plan bill was paid: refund it', o ->> 'id', 'urgent', v_biz, 'prepaid_paid_replaced:' || (o ->> 'id'));
      return;
    end if;
    raise exception 'BINDING: not our early bill';
  end if;
  if (o ->> 'amount_paid')::bigint is distinct from p.amount_minor then raise exception 'BINDING: early bill paid at another amount'; end if;
  if p.paid_at is not null then return; end if;   -- already recorded (a second event for the same payment)
  if p.status = 'failed' then
    -- a failed bill Stripe finalized after all, paid before our void (G-03): the payment is kept and the bill is paid
    update public.billing_outbox set status = 'cancelled', updated_at = now()
     where local_kind = 'prepaid_bill' and local_id = p.id and status in ('pending', 'retry_wait') and kind in ('prepay_void', 'prepay_draft_delete');
    update public.billing_outbox set status = 'cancelled', updated_at = now()
     where local_kind = 'prepaid_bill' and local_id = p.id and status in ('pending', 'retry_wait') and kind = 'prepay_credit_delete';
    if found then update public.prepaid_bills set credit_status = 'placed' where id = p.id and credit_status = 'deleting';
    elsif p.credit_status = 'deleting' and exists (select 1 from public.billing_outbox where local_kind = 'prepaid_bill' and local_id = p.id
                                                     and kind = 'prepay_credit_delete' and status = 'held') then
      -- its reply was lost: the credit may be gone, so it is never assumed to stay (CodeAnt B on #703)
      perform public.zella_platform_alert('prepaid_paid_full_renewal', 'Paid early bill, full renewal invoice: refund or void the renewal invoice',
        'the early bill was paid while its credit delete is unresolved', 'urgent', v_biz, 'prepaid_paid_full_renewal:' || p.id);
    end if;
    update public.prepaid_bills set paid_at = now(), status = 'paid', invoice_state = 'open', updated_at = now() where id = p.id;
    insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data)
    values (v_biz, 'billing.prepaid_bill_paid', 'prepaid_bill', p.id, jsonb_build_object('invoice', o ->> 'id', 'amount_minor', p.amount_minor, 'status_before', 'failed'));
    perform public.zella_prepaid_bill_advance(p.id);
    perform public.zella_prepaid_open_held(p.id);
    return;
  end if;
  if p.status = 'voiding' and p.void_reason = 'autopay_on' and p.credit_status = 'deleting' then
    -- paid while the credit delete waits (auto pay turned on, G-03): the paid bill keeps its credit; a delete already on
    -- its way is left to the alert below
    update public.billing_outbox set status = 'cancelled', updated_at = now()
     where local_kind = 'prepaid_bill' and local_id = p.id and status in ('pending', 'retry_wait') and kind = 'prepay_credit_delete';
    if found then
      update public.prepaid_bills set credit_status = 'placed', updated_at = now() where id = p.id and credit_status = 'deleting';
      p.credit_status := 'placed';
    end if;
  end if;
  update public.prepaid_bills set paid_at = now(), status = case when status in ('void', 'replacing') then status else 'paid' end, updated_at = now() where id = p.id;
  insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data)
  values (v_biz, 'billing.prepaid_bill_paid', 'prepaid_bill', p.id, jsonb_build_object('invoice', o ->> 'id', 'amount_minor', p.amount_minor, 'status_before', p.status));
  if p.status = 'replacing' and p.replace_stage = 'reissue' then
    -- paid a moment before our void (D-143, A7.3): the payment wins and the void is not sent; the bill is now a paid
    -- bill for the new total: the credit comes back for the new total and the difference is a top-up or a refund
    update public.billing_outbox set status = 'cancelled', updated_at = now()
     where local_kind = 'prepaid_bill' and local_id = p.id and status in ('pending', 'retry_wait') and kind = 'prepay_void';
    update public.prepaid_bills set replace_stage = 'swap', invoice_state = 'open',
           topup_amount_minor = case when public.zella_prepaid_total(p) > p.amount_minor then public.zella_prepaid_total(p) - p.amount_minor end,
           topup_state = case when public.zella_prepaid_total(p) > p.amount_minor then 'issuing' else 'none' end, updated_at = now()
     where id = p.id;
    if public.zella_prepaid_total(p) < p.amount_minor then
      perform public.zella_platform_alert('prepaid_refund_needed', 'A paid early plan bill needs a refund', 'paid ' || public.zella_usd_text(p.amount_minor)
        || '; the period now costs ' || public.zella_usd_text(public.zella_prepaid_total(p)), 'urgent', v_biz, 'prepaid_refund:' || p.id || ':' || public.zella_prepaid_total(p));
    end if;
    perform public.zella_prepaid_bill_advance(p.id);
    return;
  end if;
  if p.status = 'void' or (p.status = 'voiding' and p.credit_status in ('deleting', 'deleted')) then
    perform public.zella_platform_alert('prepaid_paid_while_withdrawn', 'An early plan bill was paid while it was being withdrawn',
      coalesce(p.void_reason, 'void'), 'urgent', v_biz, 'prepaid_paid_withdrawn:' || p.id);
    return;
  end if;
  if p.status = 'voiding' then
    update public.billing_outbox set status = 'cancelled', updated_at = now()
     where local_kind = 'prepaid_bill' and local_id = p.id and status in ('pending', 'retry_wait') and kind in ('prepay_void', 'prepay_draft_delete');
    if p.void_reason is distinct from 'autopay_on' then
      perform public.zella_prepaid_bill_withdraw(p.id, p.void_reason);
      return;
    end if;
    update public.prepaid_bills set void_reason = null, updated_at = now() where id = p.id;
  end if;
  if not public.zella_prepaid_open_held(p.id) then
    perform public.zella_notify_owners(v_biz, 'prepaid_bill_paid', 'Plan bill paid',
      'Thank you. Your plan bill for the period starting ' || coalesce(public.zella_business_time_text(v_biz, p.period_start, false), 'on your renewal date')
      || ' is paid, so your service continues without a break.', 'info', 'settings/billing/invoices');
  end if;
  perform public.zella_prepaid_bill_advance(p.id);   -- a correction or a held change may wait for this
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 7. Withdrawing (as G-03; a bill being replaced is withdrawn too, its waiting commands are never sent) and the sweep
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_prepaid_bill_withdraw(p_bill uuid, p_reason text) returns text
language plpgsql security definer set search_path = public as $$
declare b public.prepaid_bills;
begin
  if p_reason not in ('autopay_on', 'cancel', 'subscription_ended') then raise exception 'INVALID_INPUT'; end if;
  select * into b from public.prepaid_bills where id = p_bill for update;
  if b.id is null or b.status in ('voiding', 'void', 'failed') or b.credit_status = 'applied' then return 'none'; end if;
  -- a top-up step waiting to be resent (its last attempt a 5xx or timeout) may have reached Stripe: it is never cancelled
  -- blind; its resend with the same key reconciles it and its answer removes the top-up. A lost invoice or item reply
  -- leaves something we can't name, so the cleanup waits for a person (the sweep's alert); a lost finalize is settled by
  -- the draft delete (refused when finalized: then the void) (CodeAnt on #708)
  update public.billing_outbox set status = 'cancelled', updated_at = now()
   where local_kind = 'prepaid_bill' and local_id = b.id
     and ((status in ('pending', 'retry_wait') and kind = 'prepay_credit_r')
          or (status = 'pending' and kind in ('prepay_topup_invoice', 'prepay_topup_item', 'prepay_topup_finalize')));
  if b.paid_at is not null then
    if p_reason = 'autopay_on' then return 'kept'; end if;
    if b.credit_status = 'placed' then perform public.zella_prepaid_credit_delete(b.id); end if;
    -- an unpaid top-up is never left payable; while one of its steps is on its way its state may still change, so that
    -- step's answer removes it (the after-sends below; CodeAnt round 12 on #708), never a delete on a stale state
    if b.topup_state in ('draft', 'open') and b.topup_paid_at is null
       and not exists (select 1 from public.billing_outbox o where o.local_kind = 'prepaid_bill' and o.local_id = b.id and (o.status in ('sending', 'retry_wait') or (o.status = 'held' and o.error = 'reply lost after Stripe''s idempotency window'
                                                   and o.kind in ('prepay_topup_invoice', 'prepay_topup_item')))
                         and o.kind in ('prepay_topup_invoice', 'prepay_topup_item', 'prepay_topup_finalize')) then
      perform public.zella_billing_outbox_add(b.business_id, case when b.topup_state = 'draft' then 'prepay_draft_delete' else 'prepay_void' end,
        case when b.topup_state = 'draft' then 'prepay_draft_delete:' else 'prepay_void:' end || b.topup_invoice_id,
        case when b.topup_state = 'draft' then 'DELETE' else 'POST' end,
        '/v1/invoices/' || b.topup_invoice_id || case when b.topup_state = 'draft' then '' else '/void' end, '{}'::jsonb, 'prepaid_bill', b.id);
    end if;
    update public.prepaid_bills set void_reason = p_reason, status = case when status = 'replacing' then 'paid' else status end, replace_stage = null,
           topup_state = case when topup_state = 'issuing' then 'none' else topup_state end, updated_at = now() where id = b.id;
    perform public.zella_platform_alert('prepaid_refund_needed', 'A paid early plan bill needs a refund', p_reason, 'urgent', b.business_id, 'prepaid_refund:' || b.id);
    return 'refund_needed';
  end if;
  update public.prepaid_bills set status = 'voiding', replace_stage = null, void_reason = p_reason, updated_at = now() where id = b.id;
  update public.billing_outbox set status = 'cancelled', updated_at = now()
   where local_kind = 'prepaid_bill' and local_id = b.id and status in ('pending', 'retry_wait') and kind in ('prepay_invoice', 'prepay_item', 'prepay_credit', 'prepay_finalize');
  insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data)
  values (b.business_id, 'billing.prepaid_bill_withdrawn', 'prepaid_bill', b.id, jsonb_build_object('reason', p_reason));
  return public.zella_prepaid_bill_advance(b.id);
end $$;

create or replace function public.zella_prepaid_bill_sweep(p_limit integer default 50) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r record; n_issued int := 0; n_reminded int := 0; n_failed int := 0; n_moved int := 0; i public.billing_invoices; v_due text;
begin
  if not public.zella_payments_live() then return jsonb_build_object('off', true); end if;
  -- a command whose reply was lost past Stripe's idempotency window (held by the outbox claim, with exactly its text; a
  -- refused one is held too but its failure step already ran), once each (G-03, CodeAnt B and C on #703): a credit or
  -- re-created credit = credit_status 'unknown' and an urgent alert; an issuing step fails the bill; a cleanup step or a
  -- top-up step = the bill stays, an urgent alert names it; a lost invoice or finalize of a bill being withdrawn = an
  -- urgent alert and the cleanup goes on (CodeAnt round 5 on #703). Reading Stripe's pending items is G-40.
  for r in select o.id as oid, o.kind, o.idempotency_key, p.id, p.business_id, p.status, p.stripe_invoice_id, p.stripe_item_id from public.billing_outbox o
             join public.prepaid_bills p on p.id = o.local_id and p.business_id = o.business_id
            where o.local_kind = 'prepaid_bill' and o.status = 'held' and o.error = 'reply lost after Stripe''s idempotency window'
              and ((o.kind in ('prepay_invoice', 'prepay_item', 'prepay_credit', 'prepay_finalize') and p.status = 'issuing')
                   or (o.kind in ('prepay_invoice', 'prepay_finalize') and p.status = 'voiding'
                       and not exists (select 1 from public.platform_alerts a where a.kind = 'prepaid_step_held' and a.business_id = p.business_id
                                          and a.dedupe_key = 'prepaid_step_held:' || o.id))
                   or (o.kind = 'prepay_item' and p.stripe_item_id is null
                       and not exists (select 1 from public.platform_alerts a where a.kind = 'prepaid_item_unknown' and a.business_id = p.business_id
                                          and a.dedupe_key = 'prepaid_item_unknown:' || p.id))
                   or (o.kind = 'prepay_credit' and p.credit_status = 'none') or (o.kind = 'prepay_credit_r' and p.credit_status = 'deleted')
                   or (o.kind in ('prepay_credit_delete', 'prepay_draft_delete', 'prepay_item_delete', 'prepay_void',
                                  'prepay_topup_invoice', 'prepay_topup_item', 'prepay_topup_finalize')
                       and not exists (select 1 from public.platform_alerts a where a.kind = 'prepaid_step_held' and a.business_id = p.business_id
                                          and a.dedupe_key = 'prepaid_step_held:' || o.id)))
            order by p.period_start, o.created_at limit 200 loop
    if r.kind in ('prepay_credit', 'prepay_credit_r') then
      update public.prepaid_bills set credit_status = 'unknown', updated_at = now()
       where id = r.id and credit_status = case when r.kind = 'prepay_credit' then 'none' else 'deleted' end;
      if found then
        perform public.zella_platform_alert('prepaid_credit_unknown', 'A Stripe credit may exist that we did not record: a person checks the subscription''s pending items',
          r.kind || ': plan changes are refused until this is settled', 'urgent', r.business_id, 'prepaid_credit_unknown:' || r.id);
      end if;
    end if;
    if r.kind = 'prepay_item' and r.stripe_item_id is null then   -- the item may be on the draft: the draft is kept (step)
      perform public.zella_platform_alert('prepaid_item_unknown', 'An early bill item may exist that we did not record: a person deletes the draft and its item',
        'item key ' || r.idempotency_key || '; draft ' || coalesce(r.stripe_invoice_id, 'unknown')
          || '. Stripe may return a deleted draft''s item to pending, where the renewal would charge it: delete the draft and then the item (void the invoice if it was finalized)',
        'urgent', r.business_id, 'prepaid_item_unknown:' || r.id);
    end if;
    if r.kind in ('prepay_invoice', 'prepay_item', 'prepay_credit', 'prepay_finalize') and r.status = 'issuing' then
      if public.zella_prepaid_fail(r.id, replace(r.kind, 'prepay_', '') || '_lost') <> 'none' then n_failed := n_failed + 1; end if;
    elsif r.kind in ('prepay_invoice', 'prepay_finalize') then
      -- withdrawn while it was on its way (G-03, CodeAnt round 5 on #703): an urgent alert (a lost invoice may have left
      -- an empty draft at Stripe; a person checks), and the cleanup goes on, as no answer will
      perform public.zella_platform_alert('prepaid_step_held', 'An early bill step needs a person: Stripe''s answer was lost',
        r.kind, 'urgent', r.business_id, 'prepaid_step_held:' || r.oid);
      perform public.zella_prepaid_bill_advance(r.id);
    elsif r.kind in ('prepay_credit_delete', 'prepay_draft_delete', 'prepay_item_delete', 'prepay_void',
                     'prepay_topup_invoice', 'prepay_topup_item', 'prepay_topup_finalize') then
      perform public.zella_platform_alert('prepaid_step_held', 'An early bill step needs a person: Stripe''s answer was lost',
        r.kind, 'urgent', r.business_id, 'prepaid_step_held:' || r.oid);
    end if;
  end loop;
  for r in select s.business_id from public.subscriptions s
            where s.provider = 'stripe' and s.status in ('active', 'renewal_due') and s.external_subscription_id is not null
              and (s.metadata ->> 'collection_method') = 'send_invoice' and not coalesce((s.metadata ->> 'cancel_at_period_end')::boolean, false)
              and s.current_period_end > now() and s.current_period_end <= now() + interval '7 days'
              and not exists (select 1 from public.prepaid_bills p where p.business_id = s.business_id and p.period_start = s.current_period_end)
            order by s.current_period_end limit greatest(1, least(coalesce(p_limit, 50), 200)) loop
    if public.zella_prepaid_bill_issue(r.business_id) is not null then n_issued := n_issued + 1; end if;
  end loop;
  for r in select p.* from public.prepaid_bills p
            where p.status = 'open' and p.paid_at is null and p.invoice_state = 'open' and p.period_start > now()
              and ((p.reminded_3d_at is null and p.period_start <= now() + interval '3 days') or (p.reminded_1d_at is null and p.period_start <= now() + interval '1 day'))
            order by p.period_start limit 200 for update skip locked loop
    select * into i from public.billing_invoices where stripe_invoice_id = r.stripe_invoice_id;
    continue when i.id is null;
    v_due := public.zella_business_time_text(r.business_id, r.period_start, false);
    if r.period_start <= now() + interval '1 day' and r.reminded_1d_at is null then
      perform public.zella_billing_email(r.business_id, 'C5', r.stripe_invoice_id, 'prepay_1d', jsonb_strip_nulls(jsonb_build_object('invoiceId', i.id,
        'invoice', i.number, 'total', public.zella_usd_text(r.amount_minor), 'dueDate', v_due, 'autoPayOn', false)));
      perform public.zella_notify_owners(r.business_id, 'prepaid_bill_due', 'Your plan bill is due tomorrow',
        'Pay ' || public.zella_usd_text(r.amount_minor) || ' by ' || coalesce(v_due, 'your renewal date') || ' to keep your service on.', 'warning', 'settings/billing/invoices');
      update public.prepaid_bills set reminded_1d_at = now(), reminded_3d_at = coalesce(reminded_3d_at, now()), updated_at = now() where id = r.id;
    else
      perform public.zella_notify_owners(r.business_id, 'prepaid_bill_due', 'Your plan bill is due soon',
        'Pay ' || public.zella_usd_text(r.amount_minor) || ' by ' || coalesce(v_due, 'your renewal date') || ' to keep your service on.', 'info', 'settings/billing/invoices');
      update public.prepaid_bills set reminded_3d_at = now(), updated_at = now() where id = r.id;
    end if;
    n_reminded := n_reminded + 1;
  end loop;
  -- G-23: replacements and corrections that wait on Stripe's events (a change not settled yet, a change Stripe
  -- refused); the after-sends move them first
  for r in select p.id from public.prepaid_bills p
            where p.status = 'replacing' or p.correct_due or exists (select 1 from jsonb_array_elements(p.waiting_changes) e where not (e ->> 'sent')::boolean)
            order by p.period_start limit 200 for update skip locked loop
    if public.zella_prepaid_bill_advance(r.id) not in ('none', 'replacing', 'waiting') then n_moved := n_moved + 1; end if;
  end loop;
  return jsonb_build_object('issued', n_issued, 'reminded', n_reminded, 'failed', n_failed, 'changes', n_moved);
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 8. Reads: email facts, the invoice list, Pay now (R3)
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_prepaid_email_facts(i public.billing_invoices) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce((select jsonb_strip_nulls(jsonb_build_object('autoPayOn', false, 'prepaid', true,
                     'dueDate', public.zella_business_time_text(p.business_id, p.period_start, false),
                     -- the new bill says which bill it replaces (D-143); a top-up says it is the difference for a plan change
                     'replaces', case when p.stripe_invoice_id = i.stripe_invoice_id and p.replaces_invoice_id is not null
                                      then (select x.number from public.billing_invoices x where x.business_id = p.business_id and x.stripe_invoice_id = p.replaces_invoice_id) end,
                     'topup', case when p.topup_invoice_id = i.stripe_invoice_id then true end))
                     from public.prepaid_bills p where p.stripe_invoice_id = i.stripe_invoice_id or p.topup_invoice_id = i.stripe_invoice_id), '{}'::jsonb);
$$;

-- The bill an invoice of ours belongs to (any version or its top-up), by our own link.
create or replace function public.zella_prepaid_bill_of_invoice(p_business uuid, p_stripe_invoice text) returns public.prepaid_bills
language sql stable security definer set search_path = public as $$
  select p.* from public.billing_stripe_links l join public.prepaid_bills p on p.id = l.local_id and p.business_id = l.business_id
   where l.stripe_id = p_stripe_invoice and l.kind = 'invoice' and l.local_kind = 'prepaid_bill' and l.business_id = p_business;
$$;

-- Replaced: an earlier version, or the current one while its void is on its way.
create or replace function public.zella_prepaid_is_replaced(p_business uuid, p_stripe_invoice text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select (p_stripe_invoice is distinct from p.stripe_invoice_id and p_stripe_invoice is distinct from p.topup_invoice_id)
                          or (p.status = 'replacing' and p.replace_stage = 'reissue' and p_stripe_invoice = p.stripe_invoice_id)
                     from public.zella_prepaid_bill_of_invoice(p_business, p_stripe_invoice) p where p.id is not null), false);
$$;

create or replace function public.zella_prepaid_invoice_facts(p_business uuid, p_stripe_invoice text) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('prepaid', p.id is not null, 'covers_from', p.period_start,
           'replaces', case when p.stripe_invoice_id = p_stripe_invoice and p.replaces_invoice_id is not null
                            then (select x.number from public.billing_invoices x where x.business_id = p_business and x.stripe_invoice_id = p.replaces_invoice_id) end)
    from (select 1) one left join public.zella_prepaid_bill_of_invoice(p_business, p_stripe_invoice) p on p.id is not null;
$$;

-- R3: Pay now on a replaced bill refuses BILL_REPLACED; the detail names the new bill (our invoice id, or null while it
-- is being issued).
create or replace function public.zella_prepaid_replaced_check(i public.billing_invoices) returns void
language plpgsql stable security definer set search_path = public as $$
declare p public.prepaid_bills;
begin
  if not public.zella_prepaid_is_replaced(i.business_id, i.stripe_invoice_id) then return; end if;
  p := public.zella_prepaid_bill_of_invoice(i.business_id, i.stripe_invoice_id);
  raise exception 'BILL_REPLACED' using detail = jsonb_build_object('replaced_by',
    (select x.id from public.billing_invoices x where x.business_id = i.business_id and x.stripe_invoice_id = p.stripe_invoice_id
        and p.stripe_invoice_id is distinct from i.stripe_invoice_id))::text;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 9. Exact text changes (archived above)
-- ---------------------------------------------------------------------------------------------------------------
do $x$
declare d text; c jsonb; x jsonb; v_new text;
  changes constant jsonb := jsonb_build_array(
    jsonb_build_object('sig', 'public.zella_owner_plan_change_confirm(uuid,uuid)', 'to', 'fb532234b5207b6dbca373fff63265c4', 'edits', jsonb_build_array(
      jsonb_build_array($o$  perform public.zella_billing_outbox_add(c.business_id, 'upgrade', 'upgrade:' || c.id,$o$,
                        $n$  -- zella_prepaid_changes (G-23): through the gate, so the early bill's credit is deleted first
  perform public.zella_prepaid_change_gate(c.business_id, 'upgrade', 'upgrade:' || c.id,$n$))),
    jsonb_build_object('sig', 'public.zella_owner_extra_line_confirm(uuid,uuid,bigint)', 'to', '18b014f9adee0f6602122c02e5084d2c', 'edits', jsonb_build_array(
      jsonb_build_array($o$  perform public.zella_billing_outbox_add(x.business_id, 'extra_update', 'extra:' || x.id || ':' || x.proration_date,$o$,
                        $n$  -- zella_prepaid_changes (G-23): through the gate, so the early bill's credit is deleted first
  perform public.zella_prepaid_change_gate(x.business_id, 'extra_update', 'extra:' || x.id || ':' || x.proration_date,$n$))),
    jsonb_build_object('sig', 'public.zella_stripe_after_extra_update(billing_outbox)', 'to', '96c78e629ae9c7717690a76eb661d150', 'edits', jsonb_build_array(
      jsonb_build_array($o$begin
  if v_inv is null or v_inv !~ '^in_' then return; end if;$o$,
                        $n$begin
  perform public.zella_prepaid_after_change(r);   -- zella_prepaid_changes: the early bill's credit comes back (G-23)
  if v_inv is null or v_inv !~ '^in_' then return; end if;$n$))),
    jsonb_build_object('sig', 'public.zella_stripe_after_schedule(billing_outbox)', 'to', '675e06b67e26065c14c59f84b143b310', 'edits', jsonb_build_array(
      jsonb_build_array($o$    update public.billing_plan_changes set status = 'scheduled', updated_at = now() where id = c.id and status = 'preparing';$o$,
                        $n$    update public.billing_plan_changes set status = 'scheduled', updated_at = now() where id = c.id and status = 'preparing';
    perform public.zella_prepaid_change_paid(c.business_id, 'downgrade', c.id);   -- zella_prepaid_changes R2: the early bill is corrected$n$))),
    jsonb_build_object('sig', 'public.zella_stripe_grant_subscription_update(jsonb,jsonb)', 'to', 'be6de238f4b1e77a2ee487b05685ef6e', 'edits', jsonb_build_array(
      jsonb_build_array($o$    perform public.zella_stripe_grant_plan_change_paid(o, b);
  end if;$o$,
                        $n$    perform public.zella_stripe_grant_plan_change_paid(o, b);
  end if;
  perform public.zella_prepaid_change_paid((b ->> 'business_id')::uuid);   -- zella_prepaid_changes: the early bill is corrected (G-23)$n$))),
    jsonb_build_object('sig', 'public.zella_owner_invoice_pay_status(uuid)', 'to', '9a66003cc47536b27576b997fe35a408', 'edits', jsonb_build_array(
      jsonb_build_array($o$  perform public.zella_onboarding_authorize(i.business_id, false, false);
$o$,
                        $n$  perform public.zella_onboarding_authorize(i.business_id, false, false);
  perform public.zella_prepaid_replaced_check(i);   -- zella_prepaid_changes R3: BILL_REPLACED, with replaced_by
$n$))),
    jsonb_build_object('sig', 'public.zella_owner_invoices(uuid)', 'to', 'b6d9c93f7d0eaee7598c8dbf0aa8fd6b', 'edits', jsonb_build_array(
      jsonb_build_array($o$'payable', status in ('open', 'payment_failed') and amount_due_minor > 0 and public.zella_payments_live()) order by$o$,
                        $n$'payable', status in ('open', 'payment_failed') and amount_due_minor > 0 and public.zella_payments_live()
           and not public.zella_prepaid_is_replaced(business_id, stripe_invoice_id))   -- zella_prepaid_changes: prepaid, covers_from, replaces
           || public.zella_prepaid_invoice_facts(business_id, stripe_invoice_id) order by$n$))));
begin
  for c in select * from jsonb_array_elements(changes) loop
    d := pg_get_functiondef((c ->> 'sig')::regprocedure);
    continue when md5(d) = c ->> 'to';
    for x in select * from jsonb_array_elements(c -> 'edits') loop
      if (length(d) - length(replace(d, x ->> 0, ''))) / length(x ->> 0) <> 1 then
        raise exception 'VERSION_MISMATCH: the text to change in % is not there exactly once', c ->> 'sig';
      end if;
      d := replace(d, x ->> 0, x ->> 1);
    end loop;
    execute d;
  end loop;
end $x$;

-- every changed function is now exactly this file's version
do $$
declare s text; m text; v_bad text := '';
  mine constant jsonb := '{
    "public.zella_owner_plan_change_confirm(uuid,uuid)": "fb532234b5207b6dbca373fff63265c4", "public.zella_owner_extra_line_confirm(uuid,uuid,bigint)": "18b014f9adee0f6602122c02e5084d2c",
    "public.zella_stripe_after_extra_update(billing_outbox)": "96c78e629ae9c7717690a76eb661d150", "public.zella_stripe_after_schedule(billing_outbox)": "675e06b67e26065c14c59f84b143b310",
    "public.zella_stripe_grant_subscription_update(jsonb,jsonb)": "be6de238f4b1e77a2ee487b05685ef6e", "public.zella_owner_invoice_pay_status(uuid)": "9a66003cc47536b27576b997fe35a408",
    "public.zella_owner_invoices(uuid)": "b6d9c93f7d0eaee7598c8dbf0aa8fd6b", "public.zella_prepaid_bill_advance(uuid)": "aa4673078ae6eb399c5002341a5d7b73",
    "public.zella_prepaid_renewal_ok(jsonb,uuid,timestamp with time zone,timestamp with time zone,jsonb)": "7597487056525bd3df05840f33e26953",
    "public.zella_stripe_grant_manual(jsonb,jsonb)": "121a62413ba129955c59dd8d1f93929f", "public.zella_prepaid_bill_paid(uuid,timestamp with time zone)": "8c299e76eab4ff73a33e56ffdb2a5a26",
    "public.zella_prepaid_open_held(uuid)": "454579d271a54158fa3ff497656b76d0", "public.zella_prepaid_failed(billing_outbox)": "7d35f79c53faec62faf0e1ce41db995f",
    "public.zella_stripe_after_prepay_credit_r(billing_outbox)": "fa2ead962b944018938fdf7130a5984e", "public.zella_stripe_after_prepay_void(billing_outbox)": "3da7067218cd419e529469e959bf5ed5",
    "public.zella_prepaid_email_facts(billing_invoices)": "73eb6c87cdf9138d8652da30ebce9767", "public.zella_prepaid_bill_sweep(integer)": "342765c43209e1c76de15a43f5a7c62a",
    "public.zella_prepaid_bill_withdraw(uuid,text)": "32b30c3e55ff07b749f9016569050032",
    "public.zella_stripe_after_prepay_draft_delete(billing_outbox)": "eea60832e4802dd81e5c08603fc12c10", "public.zella_stripe_after_prepay_item_delete(billing_outbox)": "653918dc7d82451f9c150f3a52b69169"
  }';
begin
  for s in select jsonb_object_keys(mine) loop
    m := md5(pg_get_functiondef(s::regprocedure));
    if m <> mine ->> s then v_bad := v_bad || ' ' || s || '=' || m; end if;
  end loop;
  if v_bad <> '' then raise exception 'VERSION_MISMATCH: not the expected version:%', v_bad; end if;
end $$;

-- server only (SEC-7)
do $$ declare f text; begin
  foreach f in array array['zella_prepaid_total(prepaid_bills)', 'zella_prepaid_fully_paid(prepaid_bills)', 'zella_prepaid_topup_unneeded(prepaid_bills)',
    'zella_prepaid_topup_owed(uuid)', 'zella_stripe_failed_prepay_topup_invoice(billing_outbox)', 'zella_stripe_failed_prepay_topup_item(billing_outbox)',
    'zella_stripe_failed_prepay_topup_finalize(billing_outbox)', 'zella_stripe_after_prepay_draft_delete(billing_outbox)', 'zella_stripe_after_prepay_item_delete(billing_outbox)', 'zella_prepaid_live_bill(uuid)',
    'zella_prepaid_next_total(uuid)', 'zella_prepaid_credit_again(uuid)', 'zella_prepaid_credit_delete(uuid)',
    'zella_prepaid_change_gate(uuid,text,text,text,text,jsonb,text,uuid)', 'zella_prepaid_bill_step(uuid)',
    'zella_prepaid_changes_tick(uuid)', 'zella_prepaid_bill_advance(uuid)', 'zella_prepaid_correct(uuid)', 'zella_prepaid_after_change(billing_outbox)',
    'zella_stripe_after_upgrade(billing_outbox)', 'zella_prepaid_change_paid(uuid,text,uuid)', 'zella_stripe_after_extra_end(billing_outbox)',
    'zella_stripe_after_prepay_credit_r(billing_outbox)', 'zella_stripe_after_prepay_void(billing_outbox)', 'zella_stripe_after_prepay_topup_invoice(billing_outbox)',
    'zella_stripe_after_prepay_topup_item(billing_outbox)', 'zella_stripe_after_prepay_topup_finalize(billing_outbox)', 'zella_prepaid_failed(billing_outbox)',
    'zella_prepaid_bill_paid(uuid,timestamp with time zone)', 'zella_prepaid_open_held(uuid)',
    'zella_prepaid_renewal_ok(jsonb,uuid,timestamp with time zone,timestamp with time zone,jsonb)', 'zella_stripe_grant_manual(jsonb,jsonb)',
    'zella_prepaid_bill_withdraw(uuid,text)', 'zella_prepaid_bill_sweep(integer)', 'zella_prepaid_email_facts(billing_invoices)',
    'zella_prepaid_bill_of_invoice(uuid,text)', 'zella_prepaid_is_replaced(uuid,text)', 'zella_prepaid_invoice_facts(uuid,text)',
    'zella_prepaid_replaced_check(billing_invoices)'] loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
end $$;
commit;
