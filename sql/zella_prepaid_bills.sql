-- Zella Voice: the plan bill 7 days before the renewal date with automatic payment off (owner decision D-138 of
-- 5 Dec 2026, "It's a prepaid service"; docs/PAYMENTS_ARCHITECTURE.md A7.2 option A, A17 G-03; rules NN-6, NN-11,
-- ARC-4, ARC-5, AUT-3, BIL-3, DB-8, SEC-7, SEC-9, TEN-1, TEN-3).
-- Purpose: Stripe makes a subscription's renewal invoice only on the renewal date, so with automatic payment off every
-- business would be stopped at each renewal (D-137) until it paid. This file issues the next period's bill 7 days early
-- and keeps the renewal itself at $0 for what was prepaid:
--   1. prepaid_bills: one row per business and period (unique business_id + period_start, the renewal moment), with a
--      version (G-23 adds reissues), the amount and its line breakdown, the Stripe ids and the state of each step.
--   2. zella_prepaid_bill_sweep (the billing worker calls it each run; ARC-5, the database decides): a Stripe
--      subscription that is active or renewal_due, with automatic payment off as Stripe reported it (send_invoice),
--      not cancelling, whose renewal moment is less than 7 days ahead and has no bill yet, gets one. The amount is the
--      WHOLE recurring renewal (lead review, 5 Dec 2026): the plan Price plus every active extra line Price times its
--      units, from our own links, the same set zella_stripe_bind_lines accepts. Pay as you go is usage and stays on the
--      renewal invoice (§6.9); our credit never nets it. A line without a link, or a downgrade scheduled for that
--      renewal, raises an alert and no bill is made (SEC-9: refuse, never guess). It also sends the reminders while the
--      bill is unpaid: an in-app notice 3 days before, and the C5 email plus a notice 1 day before.
--   3. The outbox chain, one command at a time, each with its own key (§8.1), each queued by the after-send step of the
--      one before (zella_prepaid_bill_advance): the invoice (POST /v1/invoices, send_invoice, due on the renewal date,
--      auto_advance false, pending_invoice_items_behavior exclude, so it can never sweep any other pending item) ->
--      the item attached to that draft -> the credit (a negative pending invoice item on our subscription, for the same
--      total) -> finalize. Keys prepay:<subscription>:<period epoch>:v<n>:invoice | :item | :credit | :finalize. The
--      credit is placed BEFORE the bill is finalized: the bill can only be paid once its credit exists, so a paid bill
--      never meets a full-price renewal. Every Stripe id is linked (billing_stripe_links) with its signed amount. The
--      customer is the one in the subscription's Stripe mode (CodeAnt G). If Stripe refuses the finalize, or the reply
--      of any issuing step is lost past Stripe's idempotency window (held by the outbox; the sweep finds it), the bill
--      is failed with an urgent alert. The cleanup is one command at a time (CodeAnt F): the credit deleted
--      (prepay_credit_delete:<item>); only once Stripe settles it (deleted, not found, or already invoiced = used; any
--      other refusal stops the cleanup with an urgent alert, CodeAnt D) the draft deleted (or voided when Stripe did
--      finalize it), then the draft's item (prepay_item_delete:<item>: Stripe may put it back to pending), and Stripe's
--      normal owner-paid renewal invoice is the bill. A credit whose reply was lost is 'unknown' (urgent alert; a
--      renewal carrying it is held by the line binding), a lost cleanup step raises an urgent alert naming it, and a
--      failed bill paid while its credit delete is held raises the refund-or-void alert (CodeAnt B, C); reading
--      Stripe's pending items to settle these is G-40. An item whose reply was lost (or is still on its way) may be on
--      the draft: the draft is not deleted (Stripe may return the item to pending, where the renewal charges it), and
--      an urgent alert (prepaid_item_unknown) names the item key and the draft for a person (CodeAnt on #703). A bill
--      withdrawn while an issuing step is on its way keeps cleaning up when that step ends: refused (never created at
--      Stripe), the next cleanup step; a lost invoice or finalize reply, an urgent alert (prepaid_step_held) and the next
--      step; a draft delete refused because Stripe finalized it, the void (CodeAnt round 5 on #703). A renewal that
--      used the credit of an unpaid bill that bills nothing (failed, being withdrawn, withdrawn or held) raises the
--      urgent alert "A renewal was covered by a credit with no bill". A failed bill paid before its void keeps the payment and is paid again: a credit delete not sent yet
--      is cancelled, otherwise the credit is re-created (key ...:v<n>:credit_r1) while the renewal is ahead; after the
--      renewal moment an urgent alert asks a person to refund or void the full renewal invoice (no automatic refunds:
--      a Zella Voice owner refunds from the admin dashboard, G-08).
--   4. The grants. zella_stripe_grant_subscription_cycle (one exact text change, archived first): a renewal that
--      carries our prepaid credit opens the new period ONLY when that period's bill is paid; otherwise its period is
--      kept on the bill and nothing opens, so the stop holds (D-137). New zella_stripe_grant_manual: our early bill
--      paid (bound to its row, the amount equal) is recorded as paid; when the renewal already happened and is held on
--      the row, the period opens at once (a late payment); a subscription disputed meanwhile keeps the period as its
--      saved state, service suspended (CodeAnt on #703, 6 Dec). Any other manual invoice is still not handled (BINDING).
--      zella_stripe_on_invoice_finalized (one exact text change, archived first; CodeAnt P1 on #689): the renewal
--      carrying our credit runs the same cycle grant on invoice.finalized, because pay-as-you-go usage can make it more
--      than $0 and leave it open (no invoice.paid until the usage is paid); the period never waits on the rest of the
--      invoice, and a later invoice.paid or a replayed event changes nothing. Usage alone never stops the service.
--      Only extra line prices the renewal binder accepts (local_kind) are prepaid (CodeAnt round 8).
--   5. zella_payment_stop (#691's version, one exact text change): not stopped in the gap between the renewal moment and
--      Stripe's $0 renewal invoice when the bill for the period starting at current_period_end is paid.
--   6. The credit never lands anywhere else. A trigger on subscriptions: when Stripe reports automatic payment turned on,
--      cancel at period end, or the subscription cancelled, an unpaid bill is withdrawn (draft deleted, then its item, or invoice
--      voided, key prepay_void:<invoice> / prepay_draft_delete:<invoice> / prepay_item_delete:<item>) and its credit
--      deleted (key prepay_credit_delete:<item>). Paid while its credit delete waits after auto pay was turned on: the
--      delete is cancelled and the credit stays. A paid bill keeps its credit when automatic payment is turned on; when the
--      business cancels, the credit is deleted and an urgent alert says the paid bill needs a refund (a Zella Voice owner
--      refunds it from the admin dashboard after a retention call; nothing here refunds, G-08). An upgrade or extra line while a credit waits is allowed and prorated (owner
--      decision D-144); keeping the credit out of that change's invoice and correcting the bill is G-23, which must
--      land before payments are switched on.
--   7. Emails (zella_billing_email_invoice_trg, two exact lines): no C1 or C3 for a $0 renewal that carries our credit;
--      the early bill's C1 always says automatic payment is off and gives the due date; no C1 for a bill being
--      withdrawn. New words (3-day reminder, "Paid in advance", "service paused until paid") are a follow-up that must
--      land before payments are switched on.
-- Who can do what after it: everything here is server only (SEC-7); no grants to anon or authenticated.
-- Dependencies: sql/zella_payment_stop_renewal.sql (R12f), the billing chain to sql/zella_extra_line_money_rules.sql
-- (docs/admin/DEPLOY_ORDER.md), built, not applied. Version guard (DB-3): each changed function is exactly the version
-- those files make (archived first) or this file's; the new functions absent or this file's. Read committed only, under
-- the zella_schema_change lock and then the zella_billing_chain lock. Safe to run twice (DB-2).
-- Verify: tests/prepaid_bills/run.sh (SQL) and tests/prepaid_bills/fake_flow_test.ts (the fake Stripe).
-- Rollback: sql/rollback/zella_prepaid_bills_rollback.sql (exact; refuses while any bill exists, DB-4).
-- Needs the owner's approval before it is applied to production (NN-4); payments_live stays off.
begin;
do $$ begin   -- read committed only: a statement after the locks below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));

do $$
declare s text; d text;
  -- the functions this file changes by exact text: [the version it was written for, this file's]
  known constant jsonb := '{
    "public.zella_payment_stop(uuid)": ["699b943a413a4783e8f48f276e889137", "3e8e65c9a4c7f8ede32f5a6b3b0d273a"],
    "public.zella_stripe_grant_subscription_cycle(jsonb,jsonb)": ["96ca750a5334b9d42954f18ce6e90762", "50773555952d10fdf6b47b01628caf81"],
    "public.zella_billing_email_invoice_trg()": ["9ed45258cca4a2d0e85fb4b82d0d6d64", "64f265923d6654d0cedbfba345ac9ba8"],
    "public.zella_stripe_on_invoice_finalized(billing_events,jsonb)": ["a29576fea4f7918890ccaf38d3acdbf8", "803a18ba9ce2947e6a5f4a957f8b9ba9"]
  }';
  -- every function this file creates: each must be absent or exactly this file's version (CodeAnt E, H); the rollback
  -- checks the same map before it drops any of them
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
  if to_regclass('public.zella_function_archive') is null or to_regclass('public.billing_extra_lines') is null
     or to_regclass('public.payment_stop_events') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_payment_stop_renewal.sql and the billing chain to sql/zella_extra_line_money_rules.sql first';
  end if;
  for s in select jsonb_object_keys(mine) loop   -- a function whose argument type is missing reads as absent
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> mine ->> s then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) = known -> s ->> 0 then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_prepaid_bills', s, d, md5(d))
      on conflict (migration, signature) do nothing;
    elsif md5(d) <> known -> s ->> 1 then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s;
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 1. The bills
-- ---------------------------------------------------------------------------------------------------------------
-- Our links hold amounts of zero or more; the prepaid credit is the one link with a negative amount (the renewal's
-- binding check compares it signed). The rollback puts the old check back only when no such link exists.
alter table public.billing_stripe_links drop constraint if exists billing_stripe_links_expected_amount_minor_check;
alter table public.billing_stripe_links add constraint billing_stripe_links_expected_amount_minor_check
  check (expected_amount_minor >= 0 or (kind = 'invoice_item' and local_kind = 'prepaid_credit'));

create table if not exists public.prepaid_bills (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete restrict,
  subscription_id uuid not null,
  stripe_subscription_id text not null check (stripe_subscription_id ~ '^[A-Za-z0-9_]{3,255}$'),
  stripe_customer_id text not null check (stripe_customer_id ~ '^[A-Za-z0-9_]{3,255}$'),
  period_start timestamptz not null,              -- the renewal moment: the subscription's current_period_end at issue
  version integer not null default 1 check (version >= 1),
  amount_minor bigint not null check (amount_minor > 0),
  currency text not null default 'usd' check (currency = 'usd'),
  lines jsonb not null check (jsonb_typeof(lines) = 'array'),   -- [{price, kind, unit_minor, quantity}], every recurring line
  status text not null default 'issuing' check (status in ('issuing', 'open', 'paid', 'voiding', 'void', 'held', 'failed')),
  invoice_state text not null default 'none' check (invoice_state in ('none', 'draft', 'open', 'void', 'deleted')),
  -- unknown: the credit's reply was lost past Stripe's idempotency window, so a credit may exist that we did not record
  -- (an urgent alert; a renewal carrying it is held by the line binding, never granted on a guess)
  credit_status text not null default 'none' check (credit_status in ('none', 'placed', 'deleting', 'deleted', 'applied', 'unknown')),
  stripe_invoice_id text unique,
  stripe_item_id text unique,
  stripe_credit_item_id text unique,
  item_deleted_at timestamptz,                    -- the item of a deleted draft, deleted too (Stripe may put it back to pending)
  void_reason text check (void_reason in ('autopay_on', 'cancel', 'subscription_ended')),
  renewal_invoice_id text,                        -- Stripe's $0 renewal, held here while the bill is unpaid
  renewal_period_end timestamptz,
  renewal_plan_version_id uuid,
  reminded_3d_at timestamptz,
  reminded_1d_at timestamptz,
  paid_at timestamptz,
  granted_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (business_id, period_start),
  -- TEN-5: the subscription is this business's own
  constraint prepaid_bills_subscription_fk foreign key (subscription_id) references public.subscriptions(id) on delete restrict
);
create index if not exists prepaid_bills_subscription_idx on public.prepaid_bills (subscription_id);
create index if not exists prepaid_bills_open_idx on public.prepaid_bills (period_start) where status in ('issuing', 'open') and paid_at is null;
create index if not exists prepaid_bills_credit_idx on public.prepaid_bills (business_id) where credit_status in ('placed', 'deleting');
alter table public.prepaid_bills enable row level security;
revoke all on public.prepaid_bills from public, anon, authenticated;
grant select, insert, update on public.prepaid_bills to service_role;
-- the subscription row and the bill belong to the same business (TEN-5; subscriptions has one row per business)
create or replace function public.zella_prepaid_bills_same_business() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from public.subscriptions s where s.id = new.subscription_id and s.business_id = new.business_id) then
    raise exception 'BUSINESS_MISMATCH';
  end if;
  return new;
end $$;
drop trigger if exists zella_prepaid_bills_same_business on public.prepaid_bills;
create trigger zella_prepaid_bills_same_business before insert or update of business_id, subscription_id on public.prepaid_bills
  for each row execute function public.zella_prepaid_bills_same_business();

-- ---------------------------------------------------------------------------------------------------------------
-- 2. What the next period costs, the issue, and the chain
-- ---------------------------------------------------------------------------------------------------------------
-- Every recurring line of the next period from our own links: the plan Price and each active extra line (a line
-- 'ending' ends at the period end and is not renewed). Returns {total, lines} or {error}.
create or replace function public.zella_prepaid_recurring(p_business uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.subscriptions; k public.billing_stripe_links; v_lines jsonb; v_total bigint; v_missing int;
begin
  select * into s from public.subscriptions where business_id = p_business;
  select * into k from public.billing_stripe_links where stripe_id = s.metadata ->> 'stripe_price' and kind = 'price'
     and business_id = p_business and local_kind = 'plan_price';
  if k.stripe_id is null or k.expected_amount_minor is null then return jsonb_build_object('error', 'plan_price_unknown'); end if;
  if exists (select 1 from public.billing_plan_changes c where c.subscription_id = s.id and c.status in ('scheduled', 'confirmed', 'preparing', 'previewed')
               and not (c.status = 'previewed' and c.preview_expires_at <= now())) then   -- an expired preview changes nothing
    return jsonb_build_object('error', 'plan_change_open');
  end if;
  -- only a link the renewal binder accepts for an extra line (zella_stripe_bind_lines: its local_kind); any other is
  -- unknown, so no bill is made (SEC-9; CodeAnt round 8 on #703). Units: active lines only, never more than sold.
  select count(*) filter (where l.stripe_id is null or l.expected_amount_minor is null
                             or coalesce(l.local_kind, '') not in ('extra_location_price', 'extra_phone_number_price')) into v_missing
    from public.billing_extra_lines e left join public.billing_stripe_links l on l.stripe_id = e.stripe_price and l.kind = 'price' and l.business_id = p_business
   where e.business_id = p_business and e.status = 'active';
  if v_missing > 0 then return jsonb_build_object('error', 'extra_price_unknown'); end if;
  select jsonb_build_array(jsonb_build_object('price', k.stripe_id, 'kind', 'plan', 'unit_minor', k.expected_amount_minor, 'quantity', 1))
         || coalesce((select jsonb_agg(jsonb_build_object('price', x.stripe_price, 'kind', x.local_kind, 'unit_minor', x.unit, 'quantity', x.n) order by x.stripe_price)
                        from (select e.stripe_price, l.local_kind, l.expected_amount_minor as unit, count(*) as n
                                from public.billing_extra_lines e join public.billing_stripe_links l on l.stripe_id = e.stripe_price and l.kind = 'price' and l.business_id = p_business
                               where e.business_id = p_business and e.status = 'active' group by 1, 2, 3) x), '[]'::jsonb)
    into v_lines;
  select sum((x ->> 'unit_minor')::bigint * (x ->> 'quantity')::bigint) into v_total from jsonb_array_elements(v_lines) x;
  return jsonb_build_object('total', v_total, 'lines', v_lines);
end $$;

create or replace function public.zella_prepaid_key(b public.prepaid_bills, p_step text) returns text
language sql immutable set search_path = '' as $$
  select 'prepay:' || b.stripe_subscription_id || ':' || extract(epoch from b.period_start)::bigint || ':v' || b.version || ':' || p_step;
$$;

-- The next command of a bill, from its state (the bill row is locked by the caller). Queuing is idempotent: the same
-- key gives the same row (zella_billing_outbox_add), so a step that runs twice never makes a second command.
create or replace function public.zella_prepaid_bill_advance(p_bill uuid) returns text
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
    elsif b.invoice_state = 'draft' and b.credit_status = 'placed' then
      perform public.zella_billing_outbox_add(b.business_id, 'prepay_finalize', public.zella_prepaid_key(b, 'finalize'), 'POST',
        '/v1/invoices/' || b.stripe_invoice_id || '/finalize', '{}'::jsonb, 'prepaid_bill', b.id);
      return 'finalize';
    end if;
    return 'waiting';
  elsif b.status in ('voiding', 'failed') then
    -- withdrawing (voiding) or cleaning up a bill whose finalize failed, one command at a time (ARC-4): first the credit
    -- deleted; only once Stripe's answer settles it (deleted, used by a renewal, or never placed) the draft deleted or
    -- the invoice voided, then the deleted draft's item. Overlapping workers can never remove the draft while the credit
    -- may still be pending (CodeAnt F). A failed bill stays failed (Stripe's normal renewal invoice is the bill).
    if b.credit_status = 'placed' then
      perform public.zella_billing_outbox_add(b.business_id, 'prepay_credit_delete', 'prepay_credit_delete:' || b.stripe_credit_item_id, 'DELETE',
        '/v1/invoiceitems/' || b.stripe_credit_item_id, '{}'::jsonb, 'prepaid_bill', b.id);
      update public.prepaid_bills set credit_status = 'deleting', updated_at = now() where id = b.id;
      return case when b.status = 'failed' then 'failed' else 'withdrawing' end;
    end if;
    -- a credit command still on its way, or held because its reply was lost, may yet exist at Stripe; one Stripe refused
    -- (held with its own error) was never created and never blocks the cleanup (CodeAnt round 8 on #703)
    if b.credit_status not in ('none', 'deleted', 'applied')   -- deleting (its answer next), unknown (a person checks)
       or exists (select 1 from public.billing_outbox o where o.local_kind = 'prepaid_bill' and o.local_id = b.id
                     and o.kind in ('prepay_credit', 'prepay_credit_r')
                     and (o.status in ('pending', 'retry_wait', 'sending')
                          or (o.status = 'held' and o.error = 'reply lost after Stripe''s idempotency window'))) then
      return case when b.status = 'failed' then 'failed' else 'withdrawing' end;
    end if;
    -- an item we never recorded may be on the draft (its command still on its way, or its reply lost past Stripe's
    -- idempotency window): deleting the draft would return it to pending, where the renewal would charge it, so the
    -- draft stays for a person (the sweep's alert prepaid_item_unknown; CodeAnt on #703). A refused item never existed.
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
      -- Stripe may put a deleted draft's item back to pending, where a later invoice (the renewal) would charge it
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
    -- a failed bill paid after its credit was deleted (lead review): the credit is re-created for the paid amount while
    -- the renewal is still ahead; once the renewal moment has passed, Stripe's renewal invoice bills the full price,
    -- so a Zella Voice owner refunds or voids it from the admin dashboard (no automatic refunds, G-08)
    if now() < b.period_start then
      perform public.zella_billing_outbox_add(b.business_id, 'prepay_credit_r', public.zella_prepaid_key(b, 'credit_r1'), 'POST', '/v1/invoiceitems',
        jsonb_build_object('customer', b.stripe_customer_id, 'subscription', b.stripe_subscription_id, 'amount', -b.amount_minor, 'currency', 'usd',
          'description', 'Paid in advance', 'metadata', v_meta || jsonb_build_object('kind', 'prepaid_credit')), 'prepaid_bill', b.id);
      return 'credit_r';
    end if;
    perform public.zella_platform_alert('prepaid_paid_full_renewal', 'Paid early bill, full renewal invoice: refund or void the renewal invoice',
      'the early bill was paid after its credit was removed', 'urgent', b.business_id, 'prepaid_paid_full_renewal:' || b.id);
    return 'too_late';
  end if;
  return 'none';
end $$;

-- Issues the bill for the business's next renewal (server only). Returns the bill id, or null when none is due or the
-- recurring lines can't be priced from our own links (an alert, never a guess).
create or replace function public.zella_prepaid_bill_issue(p_business uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare s public.subscriptions; v jsonb; v_customer text; b public.prepaid_bills;
begin
  select * into s from public.subscriptions where business_id = p_business for update;
  if s.id is null or s.provider is distinct from 'stripe' or s.external_subscription_id is null or s.status not in ('active', 'renewal_due')
     or s.metadata ->> 'collection_method' is distinct from 'send_invoice' or coalesce((s.metadata ->> 'cancel_at_period_end')::boolean, false)
     or s.current_period_end is null or s.current_period_end <= now() or s.current_period_end > now() + interval '7 days' then
    return null;
  end if;
  select * into b from public.prepaid_bills where business_id = p_business and period_start = s.current_period_end;
  if b.id is not null then return b.id; end if;
  v := public.zella_prepaid_recurring(p_business);
  -- the customer in the subscription's own Stripe mode (one per business and mode): a test-mode and a live-mode
  -- customer never mix (CodeAnt G); none in that mode blocks the bill ('customer_unknown')
  select c.stripe_id into v_customer from public.billing_stripe_links c
    join public.billing_stripe_links sl on sl.kind = 'subscription' and sl.stripe_id = s.external_subscription_id and sl.business_id = p_business
   where c.business_id = p_business and c.kind = 'customer' and c.livemode = sl.livemode;
  if v ? 'error' or v_customer is null then
    perform public.zella_platform_alert('prepaid_bill_blocked', 'An early plan bill could not be issued: a person checks the prices',
      coalesce(v ->> 'error', 'customer_unknown'), 'urgent', p_business, 'prepaid_blocked:' || p_business || ':' || extract(epoch from s.current_period_end)::bigint);
    return null;
  end if;
  insert into public.prepaid_bills (business_id, subscription_id, stripe_subscription_id, stripe_customer_id, period_start, amount_minor, lines)
  values (p_business, s.id, s.external_subscription_id, v_customer, s.current_period_end, (v ->> 'total')::bigint, v -> 'lines')
  on conflict (business_id, period_start) do nothing returning * into b;
  if b.id is null then return (select id from public.prepaid_bills where business_id = p_business and period_start = s.current_period_end); end if;
  insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data)
  values (p_business, 'billing.prepaid_bill_issued', 'prepaid_bill', b.id, jsonb_build_object('period_start', b.period_start, 'amount_minor', b.amount_minor, 'lines', b.lines));
  perform public.zella_prepaid_bill_advance(b.id);
  return b.id;
end $$;

-- The scheduler (the billing worker calls it each run): issues the bills that are due and sends the reminders.
create or replace function public.zella_prepaid_bill_sweep(p_limit integer default 50) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r record; n_issued int := 0; n_reminded int := 0; n_failed int := 0; i public.billing_invoices; v_due text;
begin
  if not public.zella_payments_live() then return jsonb_build_object('off', true); end if;
  -- a command whose reply was lost past Stripe's idempotency window is held by the outbox claim with its own error text
  -- (no failure step runs there; the outbox raises its own alert). A command Stripe refused is held too, but its failure
  -- step already ran (zella_prepaid_failed), so only the claim's text marks a lost reply. Each is handled once (CodeAnt B, C):
  --   a credit or re-created credit: credit_status 'unknown' and an urgent alert (a credit may exist that we did not
  --   record; the renewal's line binding holds a renewal carrying it); reading Stripe's pending items to settle it is G-40;
  --   an issuing step (invoice, item, credit, finalize): the bill fails the same way as a refused finalize; on a bill
  --   withdrawn while it was on its way, a lost invoice or finalize raises an urgent alert and the cleanup goes on;
  --   a cleanup step (credit delete, draft delete, item delete, void): the bill stays where it is, an urgent alert names it
  for r in select o.id as oid, o.kind, o.idempotency_key, p.id, p.business_id, p.status, p.stripe_invoice_id, p.stripe_item_id from public.billing_outbox o
             join public.prepaid_bills p on p.id = o.local_id and p.business_id = o.business_id
            where o.local_kind = 'prepaid_bill' and o.status = 'held' and o.error = 'reply lost after Stripe''s idempotency window'
              and ((o.kind in ('prepay_invoice', 'prepay_item', 'prepay_credit', 'prepay_finalize') and p.status = 'issuing')
                   or (o.kind = 'prepay_item' and p.stripe_item_id is null
                       and not exists (select 1 from public.platform_alerts a where a.kind = 'prepaid_item_unknown' and a.business_id = p.business_id
                                          and a.dedupe_key = 'prepaid_item_unknown:' || p.id))
                   or (o.kind = 'prepay_credit' and p.credit_status = 'none') or (o.kind = 'prepay_credit_r' and p.credit_status = 'deleted')
                   or ((o.kind in ('prepay_credit_delete', 'prepay_draft_delete', 'prepay_item_delete', 'prepay_void')
                        or (o.kind in ('prepay_invoice', 'prepay_finalize') and p.status = 'voiding'))
                       and not exists (select 1 from public.platform_alerts a where a.kind = 'prepaid_step_held' and a.business_id = p.business_id
                                          and a.dedupe_key = 'prepaid_step_held:' || o.id)))
            order by p.period_start, o.created_at limit 200 loop
    if r.kind in ('prepay_credit', 'prepay_credit_r') then
      update public.prepaid_bills set credit_status = 'unknown', updated_at = now()
       where id = r.id and credit_status = case when r.kind = 'prepay_credit' then 'none' else 'deleted' end;
      if found then
        perform public.zella_platform_alert('prepaid_credit_unknown', 'A Stripe credit may exist that we did not record: a person checks the subscription''s pending items',
          r.kind, 'urgent', r.business_id, 'prepaid_credit_unknown:' || r.id);
      end if;
    end if;
    if r.kind = 'prepay_item' and r.stripe_item_id is null then   -- the item may be on the draft: the draft is kept (advance)
      perform public.zella_platform_alert('prepaid_item_unknown', 'An early bill item may exist that we did not record: a person deletes the draft and its item',
        'item key ' || r.idempotency_key || '; draft ' || coalesce(r.stripe_invoice_id, 'unknown')
          || '. Stripe may return a deleted draft''s item to pending, where the renewal would charge it: delete the draft and then the item (void the invoice if it was finalized)',
        'urgent', r.business_id, 'prepaid_item_unknown:' || r.id);
    end if;
    if r.kind in ('prepay_invoice', 'prepay_item', 'prepay_credit', 'prepay_finalize') and r.status = 'issuing' then
      if public.zella_prepaid_fail(r.id, replace(r.kind, 'prepay_', '') || '_lost') <> 'none' then n_failed := n_failed + 1; end if;
    elsif r.kind in ('prepay_invoice', 'prepay_finalize') then
      -- withdrawn while it was on its way (CodeAnt round 5 on #703; a failed bill was failed by this very step and is
      -- never withdrawn): a lost invoice may have left an empty draft at Stripe (a person checks); a lost finalize is
      -- settled by the draft delete (refused when finalized: then the void). The cleanup goes on, as no answer will.
      perform public.zella_platform_alert('prepaid_step_held', 'An early bill step needs a person: Stripe''s answer was lost',
        r.kind, 'urgent', r.business_id, 'prepaid_step_held:' || r.oid);
      perform public.zella_prepaid_bill_advance(r.id);
    elsif r.kind in ('prepay_credit_delete', 'prepay_draft_delete', 'prepay_item_delete', 'prepay_void') then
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
  -- reminders, while unpaid and before the renewal moment: a notice 3 days before; the C5 email and a notice 1 day before
  for r in select p.* from public.prepaid_bills p
            where p.status = 'open' and p.paid_at is null and p.invoice_state = 'open' and p.period_start > now()
              and ((p.reminded_3d_at is null and p.period_start <= now() + interval '3 days') or (p.reminded_1d_at is null and p.period_start <= now() + interval '1 day'))
            order by p.period_start limit 200 for update skip locked loop
    select * into i from public.billing_invoices where stripe_invoice_id = r.stripe_invoice_id;
    continue when i.id is null;   -- Stripe's invoice event has not arrived yet: the next run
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
  return jsonb_build_object('issued', n_issued, 'reminded', n_reminded, 'failed', n_failed);
end $$;

-- After-send steps (zella_billing_outbox_result runs zella_stripe_after_<kind>). Each checks Stripe's answer against the
-- bill, records it once, then asks for the next command. A repeat changes nothing.
create or replace function public.zella_prepaid_bill_for(r public.billing_outbox) returns public.prepaid_bills
language plpgsql security definer set search_path = public as $$
declare b public.prepaid_bills;
begin
  select * into b from public.prepaid_bills where id = r.local_id and business_id = r.business_id for update;
  if b.id is null or r.local_kind is distinct from 'prepaid_bill' then raise exception 'BINDING: no prepaid bill for this command'; end if;
  return b;
end $$;

create or replace function public.zella_stripe_after_prepay_invoice(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare b public.prepaid_bills := public.zella_prepaid_bill_for(r);
begin
  if r.response ->> 'customer' is distinct from b.stripe_customer_id or r.response ->> 'status' is distinct from 'draft' then
    raise exception 'BINDING: Stripe''s early bill is not the draft we asked for';
  end if;
  if b.stripe_invoice_id is not null and b.stripe_invoice_id <> r.stripe_id then raise exception 'BINDING: a second early bill invoice'; end if;
  perform public.zella_stripe_link_add(r.stripe_id, 'invoice', b.business_id, (r.response ->> 'livemode')::boolean, 'prepaid_bill', b.id, b.amount_minor);
  update public.prepaid_bills set stripe_invoice_id = r.stripe_id, invoice_state = case when invoice_state = 'none' then 'draft' else invoice_state end, updated_at = now()
   where id = b.id;
  perform public.zella_prepaid_bill_advance(b.id);
end $$;

create or replace function public.zella_stripe_after_prepay_item(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare b public.prepaid_bills := public.zella_prepaid_bill_for(r);
begin
  if (r.response ->> 'amount')::bigint is distinct from b.amount_minor or r.response ->> 'invoice' is distinct from b.stripe_invoice_id then
    raise exception 'BINDING: Stripe''s early bill item differs';
  end if;
  if b.stripe_item_id is not null and b.stripe_item_id <> r.stripe_id then raise exception 'BINDING: a second early bill item'; end if;
  perform public.zella_stripe_link_add(r.stripe_id, 'invoice_item', b.business_id, (r.response ->> 'livemode')::boolean, 'prepaid_bill', b.id, b.amount_minor);
  update public.prepaid_bills set stripe_item_id = r.stripe_id, updated_at = now() where id = b.id;
  perform public.zella_prepaid_bill_advance(b.id);
end $$;

create or replace function public.zella_stripe_after_prepay_credit(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare b public.prepaid_bills := public.zella_prepaid_bill_for(r);
begin
  if (r.response ->> 'amount')::bigint is distinct from -b.amount_minor or r.response ->> 'subscription' is distinct from b.stripe_subscription_id
     or r.response ->> 'invoice' is not null then
    raise exception 'BINDING: Stripe''s prepaid credit differs';
  end if;
  if b.stripe_credit_item_id is not null and b.stripe_credit_item_id <> r.stripe_id then raise exception 'BINDING: a second prepaid credit'; end if;
  -- signed: the renewal's binding check accepts this line only at minus the bill's amount
  perform public.zella_stripe_link_add(r.stripe_id, 'invoice_item', b.business_id, (r.response ->> 'livemode')::boolean, 'prepaid_credit', b.id, -b.amount_minor);
  update public.prepaid_bills set stripe_credit_item_id = r.stripe_id, credit_status = case when credit_status = 'none' then 'placed' else credit_status end, updated_at = now()
   where id = b.id;
  perform public.zella_prepaid_bill_advance(b.id);
end $$;

-- The credit re-created for a paid bill (key ...:credit_r1): it replaces the deleted one; a repeat changes nothing.
create or replace function public.zella_stripe_after_prepay_credit_r(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare b public.prepaid_bills := public.zella_prepaid_bill_for(r);
begin
  if (r.response ->> 'amount')::bigint is distinct from -b.amount_minor or r.response ->> 'subscription' is distinct from b.stripe_subscription_id
     or r.response ->> 'invoice' is not null then
    raise exception 'BINDING: Stripe''s re-created prepaid credit differs';
  end if;
  perform public.zella_stripe_link_add(r.stripe_id, 'invoice_item', b.business_id, (r.response ->> 'livemode')::boolean, 'prepaid_credit', b.id, -b.amount_minor);
  update public.prepaid_bills set stripe_credit_item_id = r.stripe_id, credit_status = 'placed', updated_at = now() where id = b.id and credit_status = 'deleted';
end $$;

create or replace function public.zella_stripe_after_prepay_finalize(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare b public.prepaid_bills := public.zella_prepaid_bill_for(r);
begin
  if r.stripe_id is distinct from b.stripe_invoice_id or (r.response ->> 'total')::bigint is distinct from b.amount_minor
     or (r.response ->> 'amount_due')::bigint is distinct from b.amount_minor or r.response ->> 'status' not in ('open', 'paid') then
    raise exception 'BINDING: Stripe''s finalized early bill differs';
  end if;
  update public.prepaid_bills set invoice_state = 'open', status = case when status = 'issuing' then 'open' else status end, updated_at = now() where id = b.id;
  perform public.zella_prepaid_bill_advance(b.id);
end $$;

create or replace function public.zella_stripe_after_prepay_void(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare b public.prepaid_bills := public.zella_prepaid_bill_for(r);
begin
  if r.response ->> 'status' is distinct from 'void' then raise exception 'BINDING: Stripe did not void the early bill'; end if;
  update public.prepaid_bills set invoice_state = 'void', updated_at = now() where id = b.id;
  perform public.zella_prepaid_bill_advance(b.id);
end $$;

create or replace function public.zella_stripe_after_prepay_draft_delete(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare b public.prepaid_bills := public.zella_prepaid_bill_for(r);
begin
  if coalesce((r.response ->> 'deleted')::boolean, false) is not true then raise exception 'BINDING: Stripe did not delete the draft'; end if;
  update public.prepaid_bills set invoice_state = 'deleted', updated_at = now() where id = b.id;
  perform public.zella_prepaid_bill_advance(b.id);
end $$;

create or replace function public.zella_stripe_after_prepay_credit_delete(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare b public.prepaid_bills := public.zella_prepaid_bill_for(r);
begin
  if coalesce((r.response ->> 'deleted')::boolean, false) is not true then raise exception 'BINDING: Stripe did not delete the credit'; end if;
  update public.prepaid_bills set credit_status = 'deleted', updated_at = now() where id = b.id;
  perform public.zella_prepaid_bill_advance(b.id);
end $$;

create or replace function public.zella_stripe_after_prepay_item_delete(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare b public.prepaid_bills := public.zella_prepaid_bill_for(r);
begin
  if coalesce((r.response ->> 'deleted')::boolean, false) is not true then raise exception 'BINDING: Stripe did not delete the early bill item'; end if;
  update public.prepaid_bills set item_deleted_at = coalesce(item_deleted_at, now()), updated_at = now() where id = b.id;
  perform public.zella_prepaid_bill_advance(b.id);
end $$;

-- The finalize was refused, or its reply lost past Stripe's idempotency window (the outbox holds it; the sweep finds
-- it). The lead's condition on placing the credit before finalize: the bill is failed with an urgent alert, its
-- credit deleted (key prepay_credit_delete:<item>) and its draft deleted (prepay_draft_delete:<invoice>; a draft can't
-- be voided). Nothing else is issued for that period: Stripe's normal owner-paid renewal invoice becomes the bill
-- (D-137 stops the service from the renewal moment until it is paid). Returns the next step, or 'none'.
create or replace function public.zella_prepaid_fail(p_bill uuid, p_why text) returns text
language plpgsql security definer set search_path = public as $$
declare b public.prepaid_bills;
begin
  select * into b from public.prepaid_bills where id = p_bill for update;
  if b.id is null or b.status <> 'issuing' then return 'none'; end if;   -- once only
  update public.prepaid_bills set status = 'failed', updated_at = now() where id = b.id;
  update public.billing_outbox set status = 'cancelled', updated_at = now()
   where local_kind = 'prepaid_bill' and local_id = b.id and status in ('pending', 'retry_wait') and kind in ('prepay_invoice', 'prepay_item', 'prepay_credit', 'prepay_finalize');
  insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data)
  values (b.business_id, 'billing.prepaid_bill_failed', 'prepaid_bill', b.id, jsonb_build_object('reason', p_why));
  perform public.zella_platform_alert('prepaid_bill_failed', 'An early plan bill failed: the renewal invoice is the bill', p_why, 'urgent', b.business_id, 'prepaid_failed:' || b.id);
  return public.zella_prepaid_bill_advance(b.id);
end $$;

-- The renewal used the credit of a bill that bills nothing (failed, being withdrawn, withdrawn or held, and unpaid): the
-- period is covered with nothing billed (urgent, a person checks).
create or replace function public.zella_prepaid_credit_no_bill(b public.prepaid_bills) returns void
language sql security definer set search_path = public as $$
  select public.zella_platform_alert('prepaid_credit_no_bill', 'A renewal was covered by a credit with no bill', 'the early bill was ' || b.status || ' and unpaid when the renewal used its credit',
                                     'urgent', b.business_id, 'prepaid_credit_no_bill:' || b.id);
$$;
create or replace function public.zella_prepaid_bills_nothing(b public.prepaid_bills) returns boolean
language sql immutable set search_path = '' as $$ select b.paid_at is null and b.status in ('failed', 'voiding', 'void', 'held'); $$;

-- A refused step (the outbox already holds it and raises an urgent alert): a refused finalize fails the bill (above);
-- another issuing step holds the bill for a person. A refused credit delete is read by its class (CodeAnt D): already
-- on an invoice (invoice_not_editable: the renewal used it) is recorded as applied (the change waits for the next
-- period, A7.2; for a bill that bills nothing, the alert above); not found (resource_missing) is recorded as deleted;
-- anything else keeps the credit deleting with an urgent alert and stops the cleanup there (a person checks the credit
-- at Stripe). Only a settled credit lets the cleanup go on (zella_prepaid_bill_advance). A draft delete of a failed
-- bill, or of one being withdrawn, refused because Stripe did finalize it (the reply was lost) is followed by a void.
-- An issuing step (invoice, item, credit, finalize) refused after its bill was withdrawn or failed was never created at
-- Stripe: the cleanup goes on from where it waited (CodeAnt round 5 on #703).
create or replace function public.zella_prepaid_failed(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare b public.prepaid_bills := public.zella_prepaid_bill_for(r);
begin
  if r.kind = 'prepay_credit_delete' then
    if r.error ~ '\minvoice_not_editable\M' then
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
  elsif r.kind = 'prepay_item_delete' then
    if r.error like '%resource_missing%' then   -- Stripe deleted it with its draft: gone
      update public.prepaid_bills set item_deleted_at = coalesce(item_deleted_at, now()), updated_at = now() where id = b.id;
      perform public.zella_prepaid_bill_advance(b.id);
    else
      perform public.zella_platform_alert('prepaid_item_pending', 'An early bill item may still be pending at Stripe: a person deletes it',
        'the item of a deleted early bill draft could not be deleted', 'urgent', b.business_id, 'prepaid_item_pending:' || b.id);
    end if;
  elsif r.kind = 'prepay_draft_delete' then
    if b.status in ('failed', 'voiding') and b.invoice_state = 'draft' then
      update public.prepaid_bills set invoice_state = 'open', updated_at = now() where id = b.id;
      perform public.zella_prepaid_bill_advance(b.id);
    end if;
  elsif b.status = 'issuing' then
    update public.prepaid_bills set status = 'held', updated_at = now() where id = b.id;
  elsif b.status in ('voiding', 'failed') then   -- withdrawn while this issuing step was on its way: it was never created
    perform public.zella_prepaid_bill_advance(b.id);   -- at Stripe, so the cleanup goes on (CodeAnt round 5 on #703)
  end if;
end $$;
create or replace function public.zella_stripe_failed_prepay_invoice(r public.billing_outbox) returns void language sql security definer set search_path = public as $$ select public.zella_prepaid_failed(r); $$;
create or replace function public.zella_stripe_failed_prepay_item(r public.billing_outbox) returns void language sql security definer set search_path = public as $$ select public.zella_prepaid_failed(r); $$;
create or replace function public.zella_stripe_failed_prepay_credit(r public.billing_outbox) returns void language sql security definer set search_path = public as $$ select public.zella_prepaid_failed(r); $$;
create or replace function public.zella_stripe_failed_prepay_finalize(r public.billing_outbox) returns void language sql security definer set search_path = public as $$ select public.zella_prepaid_failed(r); $$;
create or replace function public.zella_stripe_failed_prepay_credit_delete(r public.billing_outbox) returns void language sql security definer set search_path = public as $$ select public.zella_prepaid_failed(r); $$;
create or replace function public.zella_stripe_failed_prepay_credit_r(r public.billing_outbox) returns void language sql security definer set search_path = public as $$ select public.zella_prepaid_failed(r); $$;
create or replace function public.zella_stripe_failed_prepay_draft_delete(r public.billing_outbox) returns void language sql security definer set search_path = public as $$ select public.zella_prepaid_failed(r); $$;
create or replace function public.zella_stripe_failed_prepay_item_delete(r public.billing_outbox) returns void language sql security definer set search_path = public as $$ select public.zella_prepaid_failed(r); $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 6. Withdrawing a bill (automatic payment on, cancel at period end, the subscription ended)
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_prepaid_bill_withdraw(p_bill uuid, p_reason text) returns text
language plpgsql security definer set search_path = public as $$
declare b public.prepaid_bills;
begin
  if p_reason not in ('autopay_on', 'cancel', 'subscription_ended') then raise exception 'INVALID_INPUT'; end if;
  select * into b from public.prepaid_bills where id = p_bill for update;
  if b.id is null or b.status in ('voiding', 'void', 'failed') or b.credit_status = 'applied' then return 'none'; end if;   -- failed: already cleaned up
  if b.paid_at is not null then
    if p_reason = 'autopay_on' then return 'kept'; end if;   -- paid: the credit stays and the renewal is $0 (A7.2)
    -- paid, and the business is leaving: the credit must not land anywhere; the payment needs a refund (a Zella Voice owner refunds it, G-08)
    if b.credit_status = 'placed' then
      perform public.zella_billing_outbox_add(b.business_id, 'prepay_credit_delete', 'prepay_credit_delete:' || b.stripe_credit_item_id, 'DELETE',
        '/v1/invoiceitems/' || b.stripe_credit_item_id, '{}'::jsonb, 'prepaid_bill', b.id);
      update public.prepaid_bills set credit_status = 'deleting', void_reason = p_reason, updated_at = now() where id = b.id;
    end if;
    perform public.zella_platform_alert('prepaid_refund_needed', 'A paid early plan bill needs a refund', p_reason, 'urgent', b.business_id, 'prepaid_refund:' || b.id);
    return 'refund_needed';
  end if;
  update public.prepaid_bills set status = 'voiding', void_reason = p_reason, updated_at = now() where id = b.id;
  -- commands of the issuing chain not yet on their way are never sent; one on its way finishes and is cleaned up
  update public.billing_outbox set status = 'cancelled', updated_at = now()
   where local_kind = 'prepaid_bill' and local_id = b.id and status in ('pending', 'retry_wait') and kind in ('prepay_invoice', 'prepay_item', 'prepay_credit', 'prepay_finalize');
  insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data)
  values (b.business_id, 'billing.prepaid_bill_withdrawn', 'prepaid_bill', b.id, jsonb_build_object('reason', p_reason));
  return public.zella_prepaid_bill_advance(b.id);
end $$;

create or replace function public.zella_prepaid_subscription_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_reason text; b record;
begin
  v_reason := case
    when new.status in ('cancelled', 'expired') and old.status is distinct from new.status then 'subscription_ended'
    when coalesce((new.metadata ->> 'cancel_at_period_end')::boolean, false) and not coalesce((old.metadata ->> 'cancel_at_period_end')::boolean, false) then 'cancel'
    when new.metadata ->> 'collection_method' = 'charge_automatically' and old.metadata ->> 'collection_method' is distinct from 'charge_automatically' then 'autopay_on'
  end;
  if v_reason is null then return null; end if;
  for b in select id from public.prepaid_bills where business_id = new.business_id and status not in ('voiding', 'void', 'failed') and credit_status <> 'applied' loop
    perform public.zella_prepaid_bill_withdraw(b.id, v_reason);
  end loop;
  return null;
end $$;
drop trigger if exists zella_prepaid_subscription on public.subscriptions;
create trigger zella_prepaid_subscription after update of status, metadata on public.subscriptions
  for each row execute function public.zella_prepaid_subscription_trg();

-- ---------------------------------------------------------------------------------------------------------------
-- 4. The grants
-- ---------------------------------------------------------------------------------------------------------------
-- Opens the period a paid bill's held renewal carries (the bill row is locked by the caller). True when opened.
create or replace function public.zella_prepaid_open_held(p_bill uuid) returns boolean
language plpgsql security definer set search_path = public as $$
declare b public.prepaid_bills; s public.subscriptions; v_was text; per public.billing_periods;
begin
  select * into b from public.prepaid_bills where id = p_bill for update;
  if b.renewal_period_end is null or b.granted_at is not null or b.paid_at is null or b.status <> 'paid' then return false; end if;
  select * into s from public.subscriptions where id = b.subscription_id for update;
  if s.external_subscription_id is distinct from b.stripe_subscription_id then raise exception 'BINDING: not this business''s current subscription'; end if;
  if s.current_period_start is not null and s.current_period_start >= b.period_start then   -- already opened
    update public.prepaid_bills set granted_at = now(), updated_at = now() where id = b.id; return false;
  end if;
  v_was := s.status;
  if s.status <> 'active' and not public.zella_subscription_transition_ok(s.status, 'active') then
    if s.status = 'suspended_dispute' then
      -- disputed after its renewal was held (CodeAnt on #703, 6 Dec): the payment stands and the period becomes the saved
      -- state, as the renewal grant's dispute path does; service stays suspended and no period opens (§7)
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
-- renewal (true). With it, the renewal must be the bill's period and recurring total; it opens only when the bill is
-- paid, and is otherwise kept on the bill for the late payment.
create or replace function public.zella_prepaid_renewal_ok(o jsonb, p_business uuid, p_start timestamptz, p_end timestamptz, v jsonb) returns boolean
language plpgsql security definer set search_path = public as $$
declare v_bill uuid; v_n int; b public.prepaid_bills; v_recurring bigint;
begin
  select count(*), min(l.local_id::text)::uuid into v_n, v_bill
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
  if v_recurring <> b.amount_minor then raise exception 'BINDING: the renewal''s recurring lines (%) differ from the prepaid bill (%)', v_recurring, b.amount_minor; end if;
  update public.prepaid_bills set credit_status = 'applied', renewal_invoice_id = o ->> 'id', renewal_period_end = p_end,
         renewal_plan_version_id = (v ->> 'plan_version_id')::uuid, updated_at = now() where id = b.id;
  if public.zella_prepaid_bills_nothing(b) then perform public.zella_prepaid_credit_no_bill(b); return false; end if;   -- nothing billed: a person checks
  if b.paid_at is not null and b.status = 'paid' then
    update public.prepaid_bills set granted_at = now(), updated_at = now() where id = b.id;
    return true;
  end if;
  return false;   -- unpaid: no new period; the stop holds from the renewal moment (D-137) until the bill is paid
end $$;

-- invoice.finalized of a renewal carrying our prepaid credit (CodeAnt P1 on #689, A7.2): with the early bill paid the
-- renewal can still carry pay-as-you-go usage, so it is more than $0, stays open, and sends no invoice.paid until the
-- usage is paid. The plan period opens here, through the same cycle grant (zella_prepaid_renewal_ok binds it to the
-- bill and opens it only when that bill is paid), never waiting on the rest of the invoice. A later invoice.paid (or a
-- replayed event) finds the period open and changes nothing. Usage alone never stops the service (Q-8 is open). Any
-- other invoice: only recorded, as before.
create or replace function public.zella_prepaid_cycle_finalized(o jsonb, p_result text) returns text
language plpgsql security definer set search_path = public as $$
begin
  if o ->> 'billing_reason' is distinct from 'subscription_cycle' or o ->> 'status' not in ('open', 'paid')
     or not exists (select 1 from jsonb_array_elements(coalesce(o #> '{lines,data}', '[]'::jsonb)) x
                      join public.billing_stripe_links l on l.kind = 'invoice_item' and l.local_kind = 'prepaid_credit'
                       and l.stripe_id = coalesce(x #>> '{parent,invoice_item_details,invoice_item}', x ->> 'invoice_item')) then
    return p_result;
  end if;
  perform public.zella_stripe_grant_subscription_cycle(o, public.zella_stripe_bind_invoice(o, false));
  return p_result;
end $$;

-- invoice.paid, billing reason manual: only our early bill is handled here; anything else is held for a person.
create or replace function public.zella_stripe_grant_manual(o jsonb, b jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare v_biz uuid := (b ->> 'business_id')::uuid; p public.prepaid_bills;
begin
  if b ->> 'link_kind' is distinct from 'invoice' or b ->> 'local_kind' is distinct from 'prepaid_bill' then
    raise exception 'BINDING: billing reason manual is not handled';
  end if;
  -- the subscription first, then the bill: the same order as the renewal grant and the withdrawal (no deadlock)
  perform 1 from public.subscriptions where business_id = v_biz for update;
  select * into p from public.prepaid_bills where id = (b ->> 'local_id')::uuid and business_id = v_biz for update;
  if p.id is null or p.stripe_invoice_id is distinct from o ->> 'id' then raise exception 'BINDING: not our early bill'; end if;
  if (o ->> 'amount_paid')::bigint is distinct from p.amount_minor then raise exception 'BINDING: early bill paid at another amount'; end if;
  if p.paid_at is not null then return; end if;   -- already recorded (a second event for the same payment)
  if p.status = 'failed' then
    -- a failed bill Stripe finalized after all, paid before our void (lead review): the payment is kept and the bill is
    -- paid again; the void is not sent; a credit delete not sent yet is cancelled (the credit stays), otherwise the
    -- credit is re-created (zella_prepaid_bill_advance), so the renewal is $0 and never a second charge
    update public.billing_outbox set status = 'cancelled', updated_at = now()
     where local_kind = 'prepaid_bill' and local_id = p.id and status in ('pending', 'retry_wait') and kind in ('prepay_void', 'prepay_draft_delete');
    update public.billing_outbox set status = 'cancelled', updated_at = now()
     where local_kind = 'prepaid_bill' and local_id = p.id and status in ('pending', 'retry_wait') and kind = 'prepay_credit_delete';
    if found then update public.prepaid_bills set credit_status = 'placed' where id = p.id and credit_status = 'deleting';
    elsif p.credit_status = 'deleting' and exists (select 1 from public.billing_outbox where local_kind = 'prepaid_bill' and local_id = p.id
                                                     and kind = 'prepay_credit_delete' and status = 'held') then
      -- its reply was lost: the credit may be gone, so it is never assumed to stay (CodeAnt B)
      perform public.zella_platform_alert('prepaid_paid_full_renewal', 'Paid early bill, full renewal invoice: refund or void the renewal invoice',
        'the early bill was paid while its credit delete is unresolved', 'urgent', v_biz, 'prepaid_paid_full_renewal:' || p.id);
    end if;
    update public.prepaid_bills set paid_at = now(), status = 'paid', invoice_state = 'open', updated_at = now() where id = p.id;
    insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data)
    values (v_biz, 'billing.prepaid_bill_paid', 'prepaid_bill', p.id, jsonb_build_object('invoice', o ->> 'id', 'amount_minor', p.amount_minor, 'status_before', 'failed'));
    perform public.zella_prepaid_bill_advance(p.id);
    perform public.zella_prepaid_open_held(p.id);   -- the renewal already used the old credit: the period opens now
    return;
  end if;
  if p.status = 'voiding' and p.void_reason = 'autopay_on' and p.credit_status = 'deleting' then
    -- paid while the credit delete waits (auto pay turned on): the paid bill keeps its credit (as a withdrawal of a paid
    -- bill would); a delete already on its way is left to the alert below
    update public.billing_outbox set status = 'cancelled', updated_at = now()
     where local_kind = 'prepaid_bill' and local_id = p.id and status in ('pending', 'retry_wait') and kind = 'prepay_credit_delete';
    if found then
      update public.prepaid_bills set credit_status = 'placed', updated_at = now() where id = p.id and credit_status = 'deleting';
      p.credit_status := 'placed';
    end if;
  end if;
  update public.prepaid_bills set paid_at = now(), status = case when status = 'void' then status else 'paid' end, updated_at = now() where id = p.id;
  insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data)
  values (v_biz, 'billing.prepaid_bill_paid', 'prepaid_bill', p.id, jsonb_build_object('invoice', o ->> 'id', 'amount_minor', p.amount_minor, 'status_before', p.status));
  if p.status = 'void' or (p.status = 'voiding' and p.credit_status in ('deleting', 'deleted')) then
    -- paid while being withdrawn and its credit already going: the money is kept, nothing is guessed; a person refunds
    -- or puts the credit back (a Zella Voice owner refunds it from the admin dashboard, G-08)
    perform public.zella_platform_alert('prepaid_paid_while_withdrawn', 'An early plan bill was paid while it was being withdrawn',
      coalesce(p.void_reason, 'void'), 'urgent', v_biz, 'prepaid_paid_withdrawn:' || p.id);
    return;
  end if;
  if p.status = 'voiding' then
    -- paid before Stripe voided it: the payment wins (Stripe refuses to void a paid invoice), the void is not sent
    update public.billing_outbox set status = 'cancelled', updated_at = now()
     where local_kind = 'prepaid_bill' and local_id = p.id and status in ('pending', 'retry_wait') and kind in ('prepay_void', 'prepay_draft_delete');
    if p.void_reason is distinct from 'autopay_on' then   -- the business is leaving: credit deleted, refund alert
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
end $$;

-- 5. The stop: a paid bill for the period starting at current_period_end means no stop in the gap before Stripe's $0
-- renewal invoice opens the period.
create or replace function public.zella_prepaid_bill_paid(p_business uuid, p_period_start timestamptz) returns boolean
language sql stable security definer set search_path = public as $$
  select p_period_start is not null and exists (select 1 from public.prepaid_bills where business_id = p_business and period_start = p_period_start
                                                  and status = 'paid' and paid_at is not null);
$$;

-- 7. Email facts for the invoice email trigger
create or replace function public.zella_prepaid_email_skip(i public.billing_invoices) returns boolean
language sql stable security definer set search_path = public as $$
  -- Stripe's $0 renewal that carries our credit: no invoice or paid email (A7.2)
  -- (the credit line carries our item's metadata kind; or the subscription has a credit placed or just used)
  select (i.kind = 'renewal' and i.total_minor = 0
          and (exists (select 1 from jsonb_array_elements(i.lines) l where l ->> 'kind' = 'prepaid_credit')
               or exists (select 1 from public.prepaid_bills p where p.business_id = i.business_id and p.stripe_subscription_id = i.stripe_subscription_id
                            and p.credit_status in ('placed', 'applied') and p.period_start > now() - interval '2 days')))
      -- a bill being withdrawn: never a "your invoice" email for it
      or (i.status = 'open' and exists (select 1 from public.prepaid_bills p where p.stripe_invoice_id = i.stripe_invoice_id and p.status in ('voiding', 'void', 'failed')));
$$;

create or replace function public.zella_prepaid_email_facts(i public.billing_invoices) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce((select jsonb_strip_nulls(jsonb_build_object('autoPayOn', false, 'prepaid', true,
                     'dueDate', public.zella_business_time_text(p.business_id, p.period_start, false)))
                     from public.prepaid_bills p where p.stripe_invoice_id = i.stripe_invoice_id), '{}'::jsonb);
$$;

-- ---------------------------------------------------------------------------------------------------------------
-- Exact text changes to three existing functions (archived above)
-- ---------------------------------------------------------------------------------------------------------------
do $x$
declare d text; c jsonb; v_new text;
  changes constant jsonb := jsonb_build_array(
    jsonb_build_object('sig', 'public.zella_payment_stop(uuid)', 'to', '3e8e65c9a4c7f8ede32f5a6b3b0d273a',
      'old', $o$and s.current_period_end is not null and now() >= s.current_period_end, false);$o$,
      'new', $n$and s.current_period_end is not null and now() >= s.current_period_end
        and not public.zella_prepaid_bill_paid(s.business_id, s.current_period_end), false);   -- zella_prepaid_bills: the early bill is paid (D-138)$n$),
    jsonb_build_object('sig', 'public.zella_stripe_grant_subscription_cycle(jsonb,jsonb)', 'to', '50773555952d10fdf6b47b01628caf81',
      'old', $o$  if s.current_period_start is not null and v_start <= s.current_period_start then return; end if;
$o$,
      'new', $n$  if s.current_period_start is not null and v_start <= s.current_period_start then return; end if;
  -- zella_prepaid_bills (D-138): a renewal carrying our prepaid credit opens the period only when that bill is paid
  if not public.zella_prepaid_renewal_ok(o, v_biz, v_start, v_end, v) then return; end if;
$n$),
    jsonb_build_object('sig', 'public.zella_billing_email_invoice_trg()', 'to', '64f265923d6654d0cedbfba345ac9ba8',
      'old', $o$  if new.status = 'open' and (tg_op = 'INSERT' or old.status = 'draft') then
$o$,
      'new', $n$  if public.zella_prepaid_email_skip(new) then return null; end if;   -- zella_prepaid_bills: the $0 renewal, a withdrawn bill
  d := d || public.zella_prepaid_email_facts(new);   -- zella_prepaid_bills: the early bill is owner-paid, with its due date
  if new.status = 'open' and (tg_op = 'INSERT' or old.status = 'draft') then
$n$),
    jsonb_build_object('sig', 'public.zella_stripe_on_invoice_finalized(billing_events,jsonb)', 'to', '803a18ba9ce2947e6a5f4a957f8b9ba9',
      'old', $o$select public.zella_stripe_invoice_record(e, o);$o$,
      'new', $n$select public.zella_prepaid_cycle_finalized(o, public.zella_stripe_invoice_record(e, o));   -- zella_prepaid_bills: the renewal with our credit opens on finalized$n$));
begin
  for c in select * from jsonb_array_elements(changes) loop
    d := pg_get_functiondef((c ->> 'sig')::regprocedure);
    continue when md5(d) = c ->> 'to';
    if (length(d) - length(replace(d, c ->> 'old', ''))) / length(c ->> 'old') <> 1 then
      raise exception 'VERSION_MISMATCH: the text to change in % is not there exactly once', c ->> 'sig';
    end if;
    v_new := replace(d, c ->> 'old', c ->> 'new');
    execute v_new;
    if md5(pg_get_functiondef((c ->> 'sig')::regprocedure)) <> c ->> 'to' then
      raise exception 'VERSION_MISMATCH: the changed % is not the expected version (%)', c ->> 'sig', md5(pg_get_functiondef((c ->> 'sig')::regprocedure));
    end if;
  end loop;
end $x$;

-- server only (SEC-7)
do $$ declare f text; begin
  foreach f in array array['zella_prepaid_bills_same_business()', 'zella_prepaid_recurring(uuid)', 'zella_prepaid_key(prepaid_bills,text)',
    'zella_prepaid_bill_advance(uuid)', 'zella_prepaid_bill_issue(uuid)', 'zella_prepaid_bill_sweep(integer)', 'zella_prepaid_bill_for(billing_outbox)',
    'zella_stripe_after_prepay_invoice(billing_outbox)', 'zella_stripe_after_prepay_item(billing_outbox)', 'zella_stripe_after_prepay_credit(billing_outbox)',
    'zella_stripe_after_prepay_finalize(billing_outbox)', 'zella_stripe_after_prepay_void(billing_outbox)', 'zella_stripe_after_prepay_draft_delete(billing_outbox)',
    'zella_stripe_after_prepay_credit_delete(billing_outbox)', 'zella_prepaid_failed(billing_outbox)', 'zella_stripe_failed_prepay_invoice(billing_outbox)',
    'zella_stripe_failed_prepay_item(billing_outbox)', 'zella_stripe_failed_prepay_credit(billing_outbox)', 'zella_stripe_failed_prepay_finalize(billing_outbox)',
    'zella_stripe_failed_prepay_credit_delete(billing_outbox)', 'zella_stripe_failed_prepay_draft_delete(billing_outbox)', 'zella_prepaid_fail(uuid,text)',
    'zella_stripe_after_prepay_credit_r(billing_outbox)', 'zella_stripe_failed_prepay_credit_r(billing_outbox)',
    'zella_stripe_after_prepay_item_delete(billing_outbox)', 'zella_stripe_failed_prepay_item_delete(billing_outbox)', 'zella_prepaid_bills_nothing(prepaid_bills)',
    'zella_prepaid_credit_no_bill(prepaid_bills)', 'zella_prepaid_bill_withdraw(uuid,text)', 'zella_prepaid_subscription_trg()',
    'zella_prepaid_open_held(uuid)', 'zella_prepaid_renewal_ok(jsonb,uuid,timestamp with time zone,timestamp with time zone,jsonb)',
    'zella_stripe_grant_manual(jsonb,jsonb)', 'zella_prepaid_bill_paid(uuid,timestamp with time zone)', 'zella_prepaid_email_skip(billing_invoices)',
    'zella_prepaid_email_facts(billing_invoices)', 'zella_prepaid_cycle_finalized(jsonb,text)'] loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
end $$;
commit;
