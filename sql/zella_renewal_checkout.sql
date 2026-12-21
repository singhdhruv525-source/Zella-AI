-- Zella Voice: the prepaid renewal checkout, server side, part 1 (owner decisions D-217, D-218, D-219, D-138, D-153;
-- owner, 20 Dec 2026: "if customer would like to pay 7 days before they can ... once the autopay is off and they didnt
-- made the payment service will be off"; Custom has no public price and a business already on Custom renews at its
-- agreed amount, D-318 draft). The checkout screen comes with the CRM rebuild (owner, 20 Dec 2026); this file is what
-- that screen will call, through billing-api.
--   1. renewal_checkouts: one row per checkout the owner starts (RLS on, the business's owner reads, no client writes).
--   2. zella_owner_renewal_checkout(business): the business's active owner only. Whether the checkout is open now and
--      what it offers:
--        - open for an early renewal from 7 days before the end of the period while automatic payment is off and the
--          business is not stopped (D-218); open to resume while the business is stopped (zella_payment_stop, D-217);
--        - stopped with an open plan invoice: the way back is that invoice's own Pay now (pay_invoice: our invoice id),
--          so it is paid once on its own PaymentIntent and there is no earlier failed charge left to cancel (D-219);
--        - the plans of the current catalogue with monthly and yearly prices, Custom never with a price; a business
--          whose own plan is Custom (business_plans, its latest version) gets that plan as its own option at its agreed
--          amount and interval (D-318 draft);
--        - the add-ons each plan allows (shown; not sold here yet, see 4).
--   3. zella_owner_renewal_checkout_start(business, plan, interval, addons, key, consent sha256): the owner's choice,
--      checked again by the server: the window is open, the plan and interval are offered, prices come from the
--      catalogue or the agreed Custom plan (never from the browser), the agreement words are rebuilt here
--      (zella_billing_consent_text 'plan', automatic payment off: no renewal promise) and must match the sha256. Records
--      the checkout (the same key answers the same checkout, also when two calls race; a checkout left waiting for the
--      same plan, interval, add-ons and amount is answered again, its period brought up to now, so the owner is never
--      locked out; CodeAnt on #894) and queues ONE Stripe PaymentIntent through the billing outbox (kind renewal_payment, key
--      renewal:<checkout>), the existing server path: never from the browser.
--   4. Another plan or interval (D-326, owner, 20 Dec 2026): priced on the server, it starts at the renewal date when
--      renewing early, through a subscription schedule (the current phase, then the new Price for one period, no
--      proration, then released); while stopped it starts at once (a downgrade included, D-217), the subscription's Price
--      switched with a new cycle from now, its first invoice settled from the customer credit. The plan's version is
--      written at payment, in effect from the period paid for. A checkout left waiting is answered again
--      only for the same plan, interval, add-ons and amount; any other choice refuses with CHECKOUT_WAITING. A Custom
--      plan renews only as agreed. Add-ons (monthly ones the chosen plan prices, each once, not one already active) are charged for the period paid for and granted for it.
--      D-331 (owner, 21 Dec 2026): with automatic payment off, an add-on that keeps running is paid IN the renewal, with
--      the plan (one payment, one bill): the offer lists it for each plan (renewing at its price, included, or ending
--      when the plan doesn't sell it), the start charges it unless the owner switched it off, and a switched off one
--      stops at the end of the period already paid for, once the renewal is paid (an unpaid checkout changes nothing).
--   5. zella_stripe_after_renewal_payment / zella_stripe_failed_renewal_payment: the outbox's after steps (the pipeline
--      calls zella_stripe_after_<kind>): the PaymentIntent is linked with its expected amount (billing_stripe_links, as
--      packs); a card decline marks the checkout failed and tells the owner, nothing charged.
--   6. zella_stripe_on_payment_intent_succeeded (production's version f48448d7..., archived first, two exact text
--      insertions): a renewal payment goes to zella_billing_renewal_paid; an unlinked one waits (its command in flight) or
--      is a BINDING error, never dropped (money may have been taken). Packs are unchanged.
--   7. zella_billing_renewal_paid (server only), in the event's transaction, idempotent per checkout: binding checks
--      (succeeded, USD, the checkout's amount and the link's, this business's customer), the checkout paid, the
--      subscription's current_period_start and current_period_end set to the period paid for, from the later of its
--      planned start and the payment, so a resume paid late still gets its whole period (CodeAnt on #894); this ends a
--      renewal stop at once; a stopped business back to active, the payment and the ledger recorded once (keyed on the
--      PaymentIntent), and the same amount queued as a credit on the Stripe customer's balance (kind renewal_credit), so
--      the renewal invoice Stripe issues for that period is settled from the credit, never charged again, and can't go
--      past due and restart a stop.
--   8. zella_renewal_link_due(limit) (server only): from 7 days before renewal with automatic payment off, each owner
--      is told once per period that the renewal is open (zella_notify_owners: in the app, and by email through the
--      usual path, which is a dry run while email_live is off). Not scheduled by this file (deploy steps).
-- Needs (applied, sql/MANIFEST): zella_stripe_pipeline, zella_stripe_owner_pay, zella_payment_stop, zella_pricing_v11,
-- zella_money_dates. Before sql/zella_payment_stop_renewal.sql (its CHECKOUT_MISSING gate names this file's entry
-- point). Read committed only, under the zella_schema_change and zella_billing_chain locks; waits 2 seconds at most for
-- a table lock. Rollback: sql/rollback/zella_renewal_checkout_rollback.sql. Tests: tests/renewal_checkout/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));

do $$
declare d text; a_txt text; a_md5 text; v_have boolean;
  s constant text := 'public.zella_stripe_on_payment_intent_succeeded(billing_events,jsonb)';
  v_from constant text := 'f48448d764a011c9724e5cfc388415bc';   -- production's version, read 20 Dec 2026
  v_to constant text := 'e23581f356b3bf09c0f116b2cee6b1f3';
begin
  foreach d in array array['public.zella_payment_stop(uuid)', 'public.zella_billing_outbox_add(uuid,text,text,text,text,jsonb,text,uuid)',
      'public.zella_stripe_link_add(text,text,uuid,boolean,text,uuid,bigint)', 'public.zella_stripe_customer(uuid)',
      'public.zella_onboarding_authorize(uuid,boolean,boolean)', 'public.zella_billing_consent_text(text,bigint,boolean,bigint,bigint)',
      'public.zella_billing_consent_check(text,text)', 'public.zella_billing_consent_record(uuid,text,uuid,text,text,bigint,boolean,bigint,jsonb)',
      'public.zella_ledger_post(uuid,text,jsonb)', 'public.zella_minor_to_amount(bigint,text)', 'public.zella_notify_owners(uuid,text,text,text,text,text)',
      'public.zella_payments_live()'] loop
    if to_regprocedure(d) is null then raise exception 'VERSION_MISMATCH: % is missing (apply the billing chain and the payment stop first)', d; end if;
  end loop;
  if to_regclass('public.pricing_plans') is null or to_regclass('public.business_plans') is null or to_regclass('public.zella_function_archive') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_pricing_v11.sql and the billing chain first';
  end if;
  if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
  d := pg_get_functiondef(s::regprocedure);
  select md5(a.definition), a.definition_md5 into a_txt, a_md5 from public.zella_function_archive a where a.migration = 'zella_renewal_checkout' and a.signature = s;
  v_have := found;
  if md5(d) = v_from then
    if v_have and (a_txt is distinct from v_from or a_md5 is distinct from v_from) then
      raise exception 'VERSION_MISMATCH: an archive row of % is already there and is not its live version. Ask the owner before clearing it (migration zella_renewal_checkout)', s;
    end if;
    if not v_have then insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_renewal_checkout', s, d, md5(d)); end if;
  elsif md5(d) = v_to then
    if not v_have or a_txt is distinct from v_from or a_md5 is distinct from v_from then
      raise exception 'VERSION_MISMATCH: % is this file''s version, but its archived original is missing or changed, so the rollback could not put it back', s;
    end if;
  else
    raise exception 'VERSION_MISMATCH: % is not a version this file was written for (md5 %)', s, md5(d);
  end if;
end $$;
set local lock_timeout = '2s';

-- 1. the checkouts
create table if not exists public.renewal_checkouts (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete restrict,
  subscription_id uuid not null references public.subscriptions(id) on delete restrict,
  kind text not null check (kind in ('renew_early', 'resume')),
  tier text not null check (tier in ('core', 'nova', 'apex', 'custom')),
  billing_interval text not null check (billing_interval in ('monthly', 'yearly')),
  catalog_version text,
  business_plan_id uuid references public.business_plans(id) on delete restrict,   -- the agreed Custom plan it renews
  amount_minor bigint not null check (amount_minor > 0),   -- the total charged: the plan and the add-ons
  plan_amount_minor bigint not null check (plan_amount_minor > 0),   -- the plan's part (the customer credit that settles Stripe's renewal invoice)
  addons jsonb not null default '[]' check (jsonb_typeof(addons) = 'array'),   -- [{code, name, monthly_minor, months, amount_minor}], priced by the server
  -- D-331: the running add-ons the owner switched off ([{code}]): each stops at the end of the period already paid for,
  -- once this checkout is paid
  addon_stops jsonb not null default '[]' check (jsonb_typeof(addon_stops) = 'array'),
  plan_change boolean not null default false,   -- another plan or interval than the current one (D-326)
  to_plan_id uuid references public.business_plans(id) on delete restrict,   -- the version written for a change, in effect from period_start
  stripe_price text,   -- the Stripe Price of that version
  stripe_schedule_id text,   -- renew early with a change: the subscription schedule that moves to it at the renewal moment
  change_status text not null default 'none' check (change_status in ('none', 'pending', 'done', 'failed')),
  -- D-330 (owner, 20 Dec 2026): an upgrade while renewing early starts at once with a new period from the payment; the
  -- unused whole days of the current plan are credited: prorate_minor, as of prorate_at (the moment Stripe is told)
  change_when text not null default 'none' check (change_when in ('none', 'now', 'renewal')),
  prorate_minor bigint not null default 0 check (prorate_minor >= 0),
  prorate_at timestamptz,
  -- D-350 (owner, 21 Dec 2026, "Stripe's exact total"): what Stripe's switch invoice came to less what the owner paid for
  -- the plan (plan_amount_minor - prorate_minor), seen in the switch's answer; a few cents from the seconds between the
  -- quote and the switch are absorbed by Zella Voice, anything more is an urgent alert
  stripe_gap_minor bigint,
  currency text not null default 'usd' check (currency = 'usd'),
  period_start timestamptz not null,
  period_end timestamptz not null check (period_end > period_start),
  status text not null default 'pending' check (status in ('pending', 'cancelling', 'paid', 'failed', 'expired')),   -- cancelling: its PaymentIntent's cancel is with Stripe
  payment_intent text check (payment_intent is null or payment_intent ~ '^pi_[A-Za-z0-9_]{1,250}$'),
  idempotency_key text not null check (idempotency_key ~ '^[A-Za-z0-9_-]{8,100}$'),
  consent_sha256 text not null check (consent_sha256 ~ '^[0-9a-f]{64}$'),
  failure_reason text check (failure_reason is null or length(failure_reason) <= 80),
  created_by uuid,
  created_at timestamptz not null default now(),
  paid_at timestamptz,
  unique (business_id, idempotency_key)
);
-- at most one checkout waiting per subscription: a second start while one waits answers that one (by key, or the same
-- plan, interval and amount) or is refused
create unique index if not exists renewal_checkouts_one_pending on public.renewal_checkouts (subscription_id) where status in ('pending', 'cancelling');
create index if not exists renewal_checkouts_business_idx on public.renewal_checkouts (business_id, created_at desc);
alter table public.renewal_checkouts enable row level security;
revoke all on public.renewal_checkouts from anon, authenticated;
grant select on public.renewal_checkouts to authenticated;
drop policy if exists renewal_checkouts_owner_read on public.renewal_checkouts;
create policy renewal_checkouts_owner_read on public.renewal_checkouts for select to authenticated using (
  exists (select 1 from public.business_members m where m.business_id = renewal_checkouts.business_id and m.user_id = auth.uid()
           and m.role = 'owner' and m.status = 'active'));

-- the renewal link told once per period (8)
create table if not exists public.renewal_link_notices (
  business_id uuid not null references public.businesses(id) on delete cascade,
  period_end timestamptz not null,
  mode text not null check (mode in ('sent', 'dry_run')),
  created_at timestamptz not null default now(),
  primary key (business_id, period_end)
);
alter table public.renewal_link_notices enable row level security;
revoke all on public.renewal_link_notices from anon, authenticated;

-- D-350 (owner, 21 Dec 2026, "Stripe's exact total"): an upgrade renewing early is priced by Stripe, not by our whole
-- days: billing-api asks Stripe's invoice preview (the same items, billing_cycle_anchor now, proration always_invoice)
-- and records its total here; the start takes the credit from a quote at most 10 minutes old, never from the browser.
-- One row per business and choice (the latest quote). Server only.
create table if not exists public.renewal_upgrade_quotes (
  business_id uuid not null references public.businesses(id) on delete cascade,
  tier text not null check (tier in ('core', 'nova', 'apex')),
  billing_interval text not null check (billing_interval in ('monthly', 'yearly')),
  plan_minor bigint not null check (plan_minor > 0),   -- the new plan's price for the period
  total_minor bigint not null check (total_minor > 0 and total_minor <= plan_minor),   -- Stripe's total for the switch invoice
  credit_minor bigint not null check (credit_minor >= 0),   -- plan_minor - total_minor: Stripe's credit for the unused time
  estimate_credit_minor bigint not null check (estimate_credit_minor >= 0),   -- our whole days figure, a sanity bound only
  livemode boolean not null,
  quoted_at timestamptz not null default now(),
  primary key (business_id, tier, billing_interval)
);
alter table public.renewal_upgrade_quotes enable row level security;
revoke all on public.renewal_upgrade_quotes from anon, authenticated;

-- the current catalogue: the price list in force
create or replace function public.zella_renewal_catalog() returns text
language sql stable security definer set search_path = public as $$
  select version from public.pricing_catalog_versions where is_current;   -- the price list in force (as the plan change path reads it)
$$;

-- the business's agreed Custom plan: the version in effect now, or nothing
create or replace function public.zella_renewal_custom_plan(p_business_id uuid) returns public.business_plans
language sql stable security definer set search_path = public as $$
  select bp.* from public.zella_billing_plan_current(p_business_id) bp where bp.id is not null and bp.tier = 'custom' and bp.price_cents > 0;
$$;

-- the subscription's plan now: the version in effect (zella_billing_plan_current) and the subscription's interval
create or replace function public.zella_renewal_current(p_business_id uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('tier', bp.tier, 'interval', coalesce(s.billing_interval, bp.billing_interval))
    from public.subscriptions s
    left join lateral (select x.tier, x.billing_interval from public.zella_billing_plan_current(s.business_id) x) bp on true
   where s.business_id = p_business_id;
$$;

-- whether the checkout is open now, and for what (server only; the owner reads it through 2)
create or replace function public.zella_renewal_window(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.subscriptions; v_stop jsonb; v_inv public.billing_invoices; v_off boolean;
begin
  select * into s from public.subscriptions where business_id = p_business_id;
  if s.id is null or s.provider is distinct from 'stripe' or s.external_subscription_id is null or s.status in ('cancelled', 'expired', 'trial', 'suspended_dispute') then
    return jsonb_build_object('open', false, 'why', 'no_plan');
  end if;
  v_stop := public.zella_payment_stop(p_business_id);
  if coalesce((v_stop ->> 'stopped')::boolean, false) then
    -- a plan invoice still open: paying THAT invoice is the way back (one PaymentIntent, nothing to cancel, D-219)
    select * into v_inv from public.billing_invoices i
     where i.business_id = p_business_id and i.stripe_subscription_id = s.external_subscription_id
       and i.status in ('open', 'payment_failed') and i.amount_due_minor > 0
     order by coalesce(i.stripe_created_at, i.created_at) desc limit 1;
    if v_inv.id is not null then
      return jsonb_build_object('open', true, 'kind', 'resume', 'pay_invoice', v_inv.id, 'reason', v_stop ->> 'reason', 'since', v_stop ->> 'since');
    end if;
    return jsonb_build_object('open', true, 'kind', 'resume', 'reason', v_stop ->> 'reason', 'since', v_stop ->> 'since',
      'period_start', now());
  end if;
  v_off := s.metadata ->> 'collection_method' = 'send_invoice';
  if v_off and not coalesce((s.metadata ->> 'cancel_at_period_end')::boolean, false) and s.current_period_end is not null
     and now() >= s.current_period_end - interval '7 days' and now() < s.current_period_end then
    return jsonb_build_object('open', true, 'kind', 'renew_early', 'renews_at', s.current_period_end, 'period_start', s.current_period_end);
  end if;
  return jsonb_build_object('open', false, 'why', case when not v_off then 'autopay_on' else 'not_yet' end,
    'opens_at', case when v_off and s.current_period_end is not null then s.current_period_end - interval '7 days' end, 'renews_at', s.current_period_end);
end $$;

-- A plan's limits for the renewal screen (server only): AI minutes, texts, emails, users, phone numbers and calls at the
-- same time, from the price list in force; a number, "unlimited", or null when the plan states none
create or replace function public.zella_renewal_plan_limits(p_catalog text, p_tier text) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('minutes', null, 'texts', null, 'emails', null, 'users', null, 'phone_numbers', null, 'concurrent_calls', null)
    || coalesce(jsonb_object_agg(case l.limit_key when 'phone_numbers_included' then 'phone_numbers' else l.limit_key end,
                                 case when l.unlimited then to_jsonb('unlimited'::text) else to_jsonb(l.value) end)
                filter (where l.limit_key in ('minutes', 'texts', 'emails', 'users', 'phone_numbers_included', 'concurrent_calls')), '{}'::jsonb)
    from public.pricing_plan_limits l join public.pricing_plans p on p.catalog_version = l.catalog_version and p.plan_code = l.plan_code
   where l.catalog_version = p_catalog and p.tier = p_tier;
$$;

-- D-331 (owner, 21 Dec 2026): the add-ons that keep running into the next period, as of p_ref (the renewal moment):
-- active, no stop asked for by anyone (stop_reason null), and either open ended (stop_at null) or paid to the period's
-- end (a renewal's or going live's row, or a decrease that keeps some). Server only
create or replace function public.zella_renewal_running_addons(p_business_id uuid, p_ref timestamptz) returns setof public.business_addons
language sql stable security definer set search_path = public as $$
  select ba.* from public.business_addons ba
   where ba.business_id = p_business_id and ba.status = 'active' and ba.stop_reason is null
     and (ba.stop_at is null or ba.stop_at <= p_ref)
   order by ba.addon_code;
$$;

-- A running add-on on a plan (D-331, server only): 'renewing' at its price a month and quantity (the price list it was
-- chosen on keeps its price, O5; the price list in force when that one doesn't price it on this plan), 'included' when
-- the plan includes it, or 'ending' (reason not_offered) when the plan doesn't sell it
create or replace function public.zella_renewal_addon_on_plan(a public.business_addons, p_tier text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_cat text := public.zella_renewal_catalog(); v_av text; v_price bigint; v_ver text; cr record;
begin
  select ap.availability into v_av
    from public.pricing_addon_plans ap join public.pricing_addons ad on ad.catalog_version = ap.catalog_version and ad.addon_code = ap.addon_code and ad.billing = 'monthly'
   where ap.catalog_version = v_cat and ap.addon_code = a.addon_code
     and ap.plan_code = case when p_tier = 'custom' then 'plan_custom' else (select plan_code from public.pricing_plans where catalog_version = v_cat and tier = p_tier) end;
  if v_av = 'included' then return jsonb_build_object('status', 'included'); end if;
  if v_av is distinct from 'price' then return jsonb_build_object('status', 'ending', 'reason', 'not_offered'); end if;
  for cr in select x.v from (values (1, a.catalog_version), (2, v_cat)) x(n, v) order by x.n loop
    select coalesce(ap.price_cents, ad.price_cents), ad.catalog_version into v_price, v_ver
      from public.pricing_addons ad join public.pricing_addon_plans ap on ap.catalog_version = ad.catalog_version and ap.addon_code = ad.addon_code
     where ad.catalog_version = cr.v and ad.addon_code = a.addon_code and ad.billing = 'monthly' and ap.availability = 'price'
       and ap.plan_code = case when p_tier = 'custom' then 'plan_custom' else (select plan_code from public.pricing_plans where catalog_version = cr.v and tier = p_tier) end;
    exit when v_price is not null and v_price > 0;
  end loop;
  if v_price is null or v_price <= 0 then return jsonb_build_object('status', 'ending', 'reason', 'not_offered'); end if;
  return jsonb_build_object('status', 'renewing', 'monthly_minor', v_price, 'catalog_version', v_ver,
    'quantity', case when a.stop_at is not null and a.quantity_after_stop > 0 then a.quantity_after_stop else a.quantity end);
end $$;

-- What one choice means (server only), the same rules the start applies (D-326, D-330, D-160): the same plan and
-- interval renews from the renewal date; while stopped, any choice starts at the payment; renewing early, an upgrade
-- (a higher price a month) starts at the payment less the unused days' credit and the due date moves; anything else
-- starts at the renewal date. due_at: the next due date after that period; total_minor: the plan's part of the total
create or replace function public.zella_renewal_choice(w jsonb, cur jsonb, u jsonb, p_tier text, p_interval text, p_price bigint) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_now boolean := false; v_credit bigint := 0; v_start timestamptz; v_len interval := case p_interval when 'yearly' then interval '1 year' else interval '1 month' end;
begin
  if p_price is null or p_price <= 0 then return null; end if;
  if w ->> 'kind' = 'resume' then v_now := true;
  elsif (cur ->> 'tier' is distinct from p_tier or cur ->> 'interval' is distinct from p_interval) and (u ->> 'monthly_minor') is not null
        and p_price::numeric / (case p_interval when 'yearly' then 12 else 1 end) > (u ->> 'monthly_minor')::numeric then
    v_now := true; v_credit := coalesce((u ->> 'amount_minor')::bigint, 0);
  end if;
  v_start := case when v_now then now() else (w ->> 'period_start')::timestamptz end;
  return jsonb_build_object('starts', case when v_now then 'now' else 'renewal_date' end, 'starts_at', v_start,
    'unused_credit_minor', v_credit, 'unused_days', case when v_credit > 0 then (u ->> 'days')::int else 0 end,
    'due_at', v_start + v_len, 'total_minor', p_price - v_credit,
    -- D-350: an upgrade renewing early shows our whole days figure only as an estimate; Stripe's exact total comes from
    -- billing-api's renewal_quote for the chosen plan before the owner agrees
    'exact', v_credit = 0);
end $$;

-- 2. what the owner may buy now (owner only)
create or replace function public.zella_owner_renewal_checkout(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare w jsonb; v_cat text := public.zella_renewal_catalog(); c public.business_plans; v_plans jsonb; v_addons jsonb; v_out jsonb := '[]';
  cur jsonb; u jsonb; p jsonb; v_owned jsonb; v_running jsonb := '[]'; v_ref timestamptz;
begin
  perform public.zella_onboarding_authorize(p_business_id, false, false);   -- the business's active owner only (TEN-9, D-271)
  w := public.zella_renewal_window(p_business_id);
  c := public.zella_renewal_custom_plan(p_business_id);
  -- Core, Nova and Apex at catalogue prices; Custom never with a price (D-318 draft): only a business's own agreed
  -- Custom plan, at its agreed amount and interval
  select coalesce(jsonb_agg(jsonb_build_object('tier', p.tier, 'name', p.name, 'monthly_minor', p.monthly_price_cents, 'yearly_minor', p.yearly_price_cents)
           order by p.sort_order), '[]'::jsonb) into v_plans
    from public.pricing_plans p where p.catalog_version = v_cat and p.tier <> 'custom' and not p.priced_per_business;
  if c.id is not null then
    v_plans := jsonb_build_array(jsonb_build_object('tier', 'custom', 'name', 'Custom', 'agreed', true,
      'monthly_minor', case when c.billing_interval = 'monthly' then c.price_cents end,
      'yearly_minor', case when c.billing_interval = 'yearly' then c.price_cents end)) || v_plans;
  end if;
  -- the monthly add-ons each plan allows: priced or included (contract and not available are left out)
  select coalesce(jsonb_object_agg(t.tier, t.addons), '{}'::jsonb) into v_addons from (
    select p.tier, coalesce(jsonb_agg(jsonb_build_object('code', a.addon_code, 'name', a.name, 'kind', a.kind,
             'included', ap.availability = 'included', 'monthly_minor', case when ap.availability = 'price' then coalesce(ap.price_cents, a.price_cents) end)
             order by a.sort_order) filter (where a.addon_code is not null), '[]'::jsonb) addons
      from public.pricing_plans p
      left join public.pricing_addon_plans ap on ap.catalog_version = p.catalog_version and ap.plan_code = p.plan_code and ap.availability in ('price', 'included')
      left join public.pricing_addons a on a.catalog_version = ap.catalog_version and a.addon_code = ap.addon_code and a.billing = 'monthly'
     where p.catalog_version = v_cat
     group by p.tier) t;
  -- each plan with its limits (what the screen lists under it) and, for each interval it is sold in, what that choice
  -- means: when it starts, the unused days credited, the next due date and the total the "I agree" words name (the add-ons
  -- are added by the screen at their listed prices; the start prices it all again, NN-6)
  if coalesce((w ->> 'open')::boolean, false) and not (w ? 'pay_invoice') then
    cur := public.zella_renewal_current(p_business_id);
    u := case when w ->> 'kind' = 'renew_early' then public.zella_renewal_unused(p_business_id) end;
    for p in select * from jsonb_array_elements(v_plans) loop
      v_out := v_out || (p || jsonb_build_object(
        'limits', case when p ->> 'tier' = 'custom'
          then jsonb_build_object('minutes', c.minutes, 'texts', c.texts, 'emails', c.emails, 'users', c.team_seats, 'phone_numbers', c.phone_numbers, 'concurrent_calls', null)
          else public.zella_renewal_plan_limits(v_cat, p ->> 'tier') end,
        'choices', (select coalesce(jsonb_object_agg(i.iv, public.zella_renewal_choice(w, cur, u, p ->> 'tier', i.iv, (p ->> (i.iv || '_minor'))::bigint)), '{}'::jsonb)
                      from (values ('monthly'), ('yearly')) i(iv) where (p ->> (i.iv || '_minor')) is not null)));
    end loop;
    v_plans := v_out;
    -- D-331: the add-ons that keep running, for each plan: renewing (at its price, charged with the plan unless the
    -- owner switches it off; then it stops at stops_at, the end of the period already paid for), included, or ending
    v_ref := coalesce((w ->> 'period_start')::timestamptz, now());
    select coalesce(jsonb_agg(jsonb_build_object('code', ba.addon_code, 'name', ad.name, 'quantity', ba.quantity, 'active_until', ba.stop_at,
             'stops_at', v_ref,
             'plans', (select coalesce(jsonb_object_agg(pl ->> 'tier', public.zella_renewal_addon_on_plan(ba, pl ->> 'tier')), '{}'::jsonb) from jsonb_array_elements(v_plans) pl))
             order by ba.addon_code), '[]'::jsonb) into v_running
      from public.zella_renewal_running_addons(p_business_id, v_ref) ba
      join public.pricing_addons ad on ad.catalog_version = ba.catalog_version and ad.addon_code = ba.addon_code;
  end if;
  -- the add-ons this business already has (their switches start on; one ending by the new period's start runs on if
  -- chosen again, CodeAnt on #897)
  select coalesce(jsonb_agg(jsonb_build_object('code', ba.addon_code, 'quantity', ba.quantity, 'active_until', ba.stop_at) order by ba.addon_code), '[]'::jsonb) into v_owned
    from public.business_addons ba where ba.business_id = p_business_id and ba.status = 'active';
  -- D-330: renewing early, a plan with a higher price a month starts at once, less this credit for the unused days
  return w || jsonb_build_object('current', public.zella_renewal_current(p_business_id), 'plans', v_plans, 'addons', v_addons,
    'owned_addons', v_owned, 'running_addons', v_running,
    'unused_credit', case when w ->> 'kind' = 'renew_early' then public.zella_renewal_unused(p_business_id) - 'prorate_at' end,
    'addons_for_sale', true, 'payments_live', public.zella_payments_live());
end $$;

-- D-330 (owner, 20 Dec 2026): the unused whole days of the current period and their value at the plan in force's
-- price (the owner's words: "the 4 unused Nova days are credited"; a part day counts as a day). Whole days keep the
-- figure the owner agrees to the same all day (the screen's total and the start's total match); prorate_at = the
-- period's end less those days is the moment Stripe is told (proration_date), so Stripe's credit for the old Price is
-- the same unused time. Server only
create or replace function public.zella_renewal_unused(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.subscriptions; cv public.business_plans; v_len double precision; v_days int;
begin
  select * into s from public.subscriptions where business_id = p_business_id and provider = 'stripe' order by created_at desc limit 1;
  cv := public.zella_billing_plan_current(p_business_id);
  v_len := extract(epoch from (s.current_period_end - s.current_period_start));
  if s.id is null or cv.id is null or coalesce(cv.price_cents, 0) <= 0 or v_len is null or v_len <= 0 or s.current_period_end <= now() then
    return jsonb_build_object('days', 0, 'amount_minor', 0, 'prorate_at', null, 'monthly_minor', null);
  end if;
  v_days := ceil(extract(epoch from (s.current_period_end - now())) / 86400)::int;   -- a part day counts as a day (Dec 23 to Dec 27: 4)
  return jsonb_build_object('days', v_days,
    'amount_minor', least(cv.price_cents, round(cv.price_cents * extract(epoch from (s.current_period_end - greatest(s.current_period_start, s.current_period_end - make_interval(days => v_days)))) / v_len)::bigint),
    'prorate_at', greatest(s.current_period_start, s.current_period_end - make_interval(days => v_days)),
    -- the plan in force a month, to tell an upgrade (a higher price a month) from a downgrade
    'monthly_minor', round(cv.price_cents::numeric / (case cv.billing_interval when 'yearly' then 12 else 1 end), 4));
end $$;

-- the server's price for a choice: catalogue or the agreed Custom plan; null when not offered
create or replace function public.zella_renewal_price(p_business_id uuid, p_tier text, p_interval text) returns bigint
language sql stable security definer set search_path = public as $$
  select case
    when p_tier = 'custom' then (select c.price_cents from public.zella_renewal_custom_plan(p_business_id) c where c.id is not null and c.billing_interval = p_interval)
    else (select case p_interval when 'monthly' then p.monthly_price_cents when 'yearly' then p.yearly_price_cents end
            from public.pricing_plans p where p.catalog_version = public.zella_renewal_catalog() and p.tier = p_tier and p.tier <> 'custom' and not p.priced_per_business)
  end;
$$;

-- a ready plan's values in one price list version (the same mapping as zella_plan_evaluate_internal, pinned to that
-- version rather than the one in force); null when the version has no such plan or interval (CodeAnt on #897)
create or replace function public.zella_renewal_plan_values(p_catalog_version text, p_tier text, p_interval text) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
      'tier', p.tier, 'billing_interval', p_interval,
      'price_cents', case p_interval when 'yearly' then p.yearly_price_cents when 'monthly' then p.monthly_price_cents end,
      'setup_fee_cents', p.setup_fee_cents,
      'minutes', l -> 'minutes', 'texts', l -> 'texts', 'emails', l -> 'emails',
      'team_seats', coalesce(nullif(l -> 'users', 'null'::jsonb), '1000'::jsonb),
      'phone_numbers', l -> 'phone_numbers_included', 'locations', l -> 'locations_included',
      'overage_cents_per_minute', (select case when o.unit_price_millicents % 1000 = 0 then o.unit_price_millicents / 1000 end
                                     from public.pricing_overage o where o.catalog_version = p.catalog_version and o.plan_code = p.plan_code and o.resource = 'minutes'))
    from public.pricing_plans p
    cross join lateral (select jsonb_object_agg(x.limit_key, case when x.unlimited then null else to_jsonb(x.value) end) l
                          from public.pricing_plan_limits x where x.catalog_version = p.catalog_version and x.plan_code = p.plan_code) lim(l)
   where p_catalog_version is not null and p.catalog_version = p_catalog_version and p.tier = p_tier and p.tier <> 'custom' and not p.priced_per_business
     and case p_interval when 'yearly' then p.yearly_price_cents when 'monthly' then p.monthly_price_cents end is not null;
$$;
revoke all on function public.zella_renewal_plan_values(text, text, text) from public, anon, authenticated;

-- D-350 (owner, 21 Dec 2026, "Stripe's exact total"): whether a choice is an upgrade renewing early (it starts at once
-- and Stripe credits the unused time), and what billing-api needs to ask Stripe's invoice preview for it: the
-- subscription, its item, the Price's interval and the new plan's price. Null for anything else (it has no credit).
-- Server only; the caller checked the owner (billing-api calls zella_owner_renewal_checkout as the owner first).
create or replace function public.zella_renewal_upgrade_need(p_business_id uuid, p_tier text, p_interval text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.subscriptions; w jsonb; cur jsonb; u jsonb; v_plan bigint;
begin
  if p_tier is null or p_tier not in ('core', 'nova', 'apex') or p_interval is null or p_interval not in ('monthly', 'yearly') then return null; end if;
  w := public.zella_renewal_window(p_business_id);
  if not coalesce((w ->> 'open')::boolean, false) or w ->> 'kind' is distinct from 'renew_early' or w ? 'pay_invoice' then return null; end if;
  cur := public.zella_renewal_current(p_business_id);
  if cur ->> 'tier' = 'custom' or (cur ->> 'tier' is not distinct from p_tier and cur ->> 'interval' is not distinct from p_interval) then return null; end if;
  v_plan := public.zella_renewal_price(p_business_id, p_tier, p_interval);
  if v_plan is null or v_plan <= 0 then return null; end if;
  u := public.zella_renewal_unused(p_business_id);
  if (u ->> 'monthly_minor') is null
     or (v_plan::numeric / (case p_interval when 'yearly' then 12 else 1 end)) <= (u ->> 'monthly_minor')::numeric then
    return null;
  end if;
  select * into s from public.subscriptions where business_id = p_business_id;
  if s.external_subscription_id is null or (s.metadata ->> 'stripe_item') is null then return null; end if;
  return jsonb_build_object('subscription', s.external_subscription_id, 'item', s.metadata ->> 'stripe_item',
    'customer', public.zella_stripe_customer(p_business_id), 'plan_minor', v_plan,
    'interval', case p_interval when 'yearly' then 'year' else 'month' end,
    'estimate_credit_minor', coalesce((u ->> 'amount_minor')::bigint, 0));
end $$;

-- D-350: Stripe's preview total for an upgrade renewing early, recorded for the start (server only, billing-api after
-- the preview). The total must be more than nothing and at most the new plan's price; our whole days figure is only a
-- sanity bound: a credit more than $1 or 5% of the price away from it is refused (status unexpected) with an urgent alert,
-- since one of the two is wrong and the owner must not be charged on a guess (NN-11).
create or replace function public.zella_renewal_quote_record(p_business_id uuid, p_tier text, p_interval text, p_total_minor bigint, p_livemode boolean)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare n jsonb := public.zella_renewal_upgrade_need(p_business_id, p_tier, p_interval); v_plan bigint; v_credit bigint; v_est bigint; q public.renewal_upgrade_quotes;
begin
  if n is null then raise exception 'NOT_OFFERED'; end if;
  v_plan := (n ->> 'plan_minor')::bigint;
  v_est := (n ->> 'estimate_credit_minor')::bigint;
  if p_total_minor is null or p_total_minor <= 0 or p_total_minor > v_plan or p_livemode is null then raise exception 'QUOTE_UNEXPECTED'; end if;
  v_credit := v_plan - p_total_minor;
  if abs(v_credit - v_est) > greatest(100, v_plan / 20) then
    perform public.zella_platform_alert('renewal_quote_gap', 'An upgrade''s price from Stripe is far from ours',
      'Stripe''s preview for an upgrade renewing early credits ' || public.zella_minor_to_amount(v_credit, 'usd') || ' for the unused time; our whole days figure is '
      || public.zella_minor_to_amount(v_est, 'usd') || '. The upgrade was not offered. Check the subscription''s period in Stripe.',
      'urgent', p_business_id, 'renewal_quote_gap:' || p_business_id, jsonb_build_object('tier', p_tier, 'interval', p_interval, 'stripe_credit_minor', v_credit, 'estimate_credit_minor', v_est));
    -- answered, not raised, so the alert is kept; nothing is recorded and the start keeps refusing (QUOTE_REQUIRED)
    delete from public.renewal_upgrade_quotes where business_id = p_business_id and tier = p_tier and billing_interval = p_interval;
    return jsonb_build_object('status', 'unexpected');
  end if;
  insert into public.renewal_upgrade_quotes (business_id, tier, billing_interval, plan_minor, total_minor, credit_minor, estimate_credit_minor, livemode, quoted_at)
  values (p_business_id, p_tier, p_interval, v_plan, p_total_minor, v_credit, v_est, p_livemode, now())
  on conflict (business_id, tier, billing_interval) do update set plan_minor = excluded.plan_minor, total_minor = excluded.total_minor,
    credit_minor = excluded.credit_minor, estimate_credit_minor = excluded.estimate_credit_minor, livemode = excluded.livemode, quoted_at = excluded.quoted_at
  returning * into q;
  return jsonb_build_object('status', 'quoted', 'tier', q.tier, 'interval', q.billing_interval, 'plan_minor', q.plan_minor, 'total_minor', q.total_minor,
    'unused_credit_minor', q.credit_minor, 'quoted_at', q.quoted_at, 'valid_until', q.quoted_at + interval '10 minutes');
end $$;

-- 3. the owner starts a checkout (owner only, a code verified session)
create or replace function public.zella_owner_renewal_checkout_start(p_business_id uuid, p_tier text, p_interval text, p_addons jsonb,
  p_idempotency_key text, p_consent_hash text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare s public.subscriptions; w jsonb; cur jsonb; r public.renewal_checkouts; v_plan bigint; v_amount bigint; v_text text; v_start timestamptz; v_end timestamptz;
  v_cus text; o public.billing_outbox; c public.business_plans; v_change boolean; v_months int; v_code text; v_lines jsonb := '[]'; v_addons bigint := 0;
  v_pcode text; x record; y record; v_cat text := public.zella_renewal_catalog(); v_when text := 'none'; u jsonb;
  v_unused bigint := 0; v_pat timestamptz; v_ref timestamptz; v_ba public.business_addons; j jsonb; v_stops jsonb := '[]'; v_name text;
begin
  perform public.zella_onboarding_authorize(p_business_id, true, true);
  if p_idempotency_key is null or p_idempotency_key !~ '^[A-Za-z0-9_-]{8,100}$' then raise exception 'INVALID_INPUT'; end if;
  if p_interval is null or p_interval not in ('monthly', 'yearly') or p_tier is null or p_tier not in ('core', 'nova', 'apex', 'custom') then raise exception 'INVALID_INPUT'; end if;
  if p_addons is not null and jsonb_typeof(p_addons) <> 'array' then raise exception 'INVALID_INPUT'; end if;
  -- one start at a time per business, taken before the key is looked up: a second call with the same key waits for the
  -- first and then finds its checkout, never CHECKOUT_WAITING (CodeAnt on #894; read committed, so the lookup after the
  -- lock sees what the first committed)
  select * into s from public.subscriptions where business_id = p_business_id for update;
  -- the same key: the same checkout, or a conflict when anything differs (a retry never starts a second payment)
  select * into r from public.renewal_checkouts where business_id = p_business_id and idempotency_key = p_idempotency_key;
  if r.id is not null then
    if r.tier <> p_tier or r.billing_interval <> p_interval or r.consent_sha256 is distinct from p_consent_hash
       or (select coalesce(jsonb_agg(a ->> 'code' order by a ->> 'code'), '[]') from jsonb_array_elements(r.addons) a)
          is distinct from (select coalesce(jsonb_agg(a ->> 'code' order by a ->> 'code'), '[]') from jsonb_array_elements(coalesce(p_addons, '[]')) a) then
      raise exception 'IDEMPOTENCY_CONFLICT';
    end if;
    return jsonb_build_object('checkout_id', r.id, 'status', r.status, 'amount_minor', r.amount_minor, 'period_start', r.period_start, 'period_end', r.period_end);
  end if;
  if not public.zella_payments_live() then raise exception 'PAYMENTS_NOT_LIVE'; end if;
  w := public.zella_renewal_window(p_business_id);
  if not coalesce((w ->> 'open')::boolean, false) then raise exception 'CHECKOUT_CLOSED'; end if;
  if w ? 'pay_invoice' then raise exception 'PAY_INVOICE'; end if;   -- the open invoice's own Pay now is the way back
  cur := public.zella_renewal_current(p_business_id);
  -- D-326 (owner, 20 Dec 2026): another plan or interval is allowed, priced on the server; it starts at the renewal date
  -- (renewing early) or at once (while stopped, a downgrade included, D-217). A Custom plan is renewed only as agreed.
  v_change := cur ->> 'tier' is distinct from p_tier or cur ->> 'interval' is distinct from p_interval;
  if v_change and (p_tier = 'custom' or cur ->> 'tier' = 'custom') then raise exception 'NOT_OFFERED'; end if;
  v_plan := public.zella_renewal_price(p_business_id, p_tier, p_interval);
  if v_plan is null or v_plan <= 0 then raise exception 'NOT_OFFERED'; end if;
  -- when a change starts (D-326 as updated by D-330): while stopped, at once; renewing early, an upgrade (a higher price a
  -- month than the plan in force) at once with a new period from the payment and the unused days credited; anything
  -- else (a downgrade, or a monthly or yearly switch that lowers the price) at the renewal date (D-160)
  if v_change then
    if w ->> 'kind' = 'resume' then v_when := 'now';
    else
      u := public.zella_renewal_unused(p_business_id);
      if (u ->> 'monthly_minor') is not null
         and (v_plan::numeric / (case p_interval when 'yearly' then 12 else 1 end)) > (u ->> 'monthly_minor')::numeric then
        v_when := 'now';
        -- D-350: Stripe's own figure, from a quote at most 10 minutes old for this plan and price (never our whole days):
        -- none, or an old one, and billing-api asks Stripe again and shows the owner the new total before anyone pays
        select q.credit_minor, q.quoted_at into v_unused, v_pat from public.renewal_upgrade_quotes q
         where q.business_id = p_business_id and q.tier = p_tier and q.billing_interval = p_interval and q.plan_minor = v_plan
           and q.quoted_at > now() - interval '10 minutes';
      else
        v_when := 'renewal';
      end if;
    end if;
  end if;
  -- add-ons for the period paid for, each once, at the price list's price for the chosen plan (never the browser's)
  v_months := case p_interval when 'yearly' then 12 else 1 end;
  v_pcode := case when p_tier = 'custom' then 'plan_custom' else (select plan_code from public.pricing_plans where catalog_version = v_cat and tier = p_tier) end;
  -- D-331: an add-on that keeps running is renewed with the plan (charged for the period, its quantity, the price it was
  -- chosen at), unless the owner left it out: then it stops at the end of the period already paid for (addon_stops,
  -- applied at payment)
  v_ref := coalesce((w ->> 'period_start')::timestamptz, now());
  for x in select a ->> 'code' code, count(*) over (partition by a ->> 'code') n from jsonb_array_elements(coalesce(p_addons, '[]')) a loop
    if x.code is null or x.code !~ '^[a-z0-9_]{3,60}$' or x.n > 1 then raise exception 'INVALID_INPUT'; end if;
    select * into v_ba from public.zella_renewal_running_addons(p_business_id, v_ref) z where z.addon_code = x.code;
    if v_ba.id is not null then
      j := public.zella_renewal_addon_on_plan(v_ba, p_tier);
      if j ->> 'status' = 'included' then raise exception 'ADDON_INCLUDED'; end if;
      if j ->> 'status' <> 'renewing' then raise exception 'ADDON_NOT_OFFERED'; end if;
      select ad.name into v_name from public.pricing_addons ad where ad.catalog_version = j ->> 'catalog_version' and ad.addon_code = v_ba.addon_code;
      v_lines := v_lines || jsonb_build_object('code', v_ba.addon_code, 'name', v_name, 'monthly_minor', (j ->> 'monthly_minor')::bigint,
        'quantity', (j ->> 'quantity')::int, 'months', v_months,
        'amount_minor', (j ->> 'monthly_minor')::bigint * (j ->> 'quantity')::int * v_months, 'catalog_version', j ->> 'catalog_version', 'renewing', true);
      v_addons := v_addons + (j ->> 'monthly_minor')::bigint * (j ->> 'quantity')::int * v_months;
      continue;
    end if;
    select ad.addon_code, ad.name, ap.availability, coalesce(ap.price_cents, ad.price_cents) price into y
      from public.pricing_addons ad join public.pricing_addon_plans ap on ap.catalog_version = ad.catalog_version and ap.addon_code = ad.addon_code and ap.plan_code = v_pcode
     where ad.catalog_version = v_cat and ad.addon_code = x.code and ad.billing = 'monthly';
    if y.addon_code is null or y.availability not in ('price', 'included') then raise exception 'ADDON_NOT_OFFERED'; end if;
    if y.availability = 'included' then raise exception 'ADDON_INCLUDED'; end if;
    if y.price is null or y.price <= 0 then raise exception 'ADDON_NOT_OFFERED'; end if;
    -- (one that ends by the new period's start is a hand over: bought again, its row runs on; any other current row,
    -- chosen or active, refuses; payment checks again, CodeAnt on #897)
    if exists (select 1 from public.business_addons ba where ba.business_id = p_business_id and ba.addon_code = y.addon_code and ba.status <> 'stopped'
                 and (ba.status <> 'active' or ba.stop_at is null or ba.stop_at > coalesce((w ->> 'period_start')::timestamptz, now()))) then
      raise exception 'ADDON_ACTIVE';
    end if;
    -- (each line keeps its price list version: a Custom checkout has none of its own, CodeAnt on #897)
    v_lines := v_lines || jsonb_build_object('code', y.addon_code, 'name', y.name, 'monthly_minor', y.price, 'months', v_months, 'amount_minor', y.price * v_months,
      'catalog_version', v_cat);
    v_addons := v_addons + y.price * v_months;
  end loop;
  select coalesce(jsonb_agg(jsonb_build_object('code', z.addon_code) order by z.addon_code), '[]'::jsonb) into v_stops
    from public.zella_renewal_running_addons(p_business_id, v_ref) z
   where public.zella_renewal_addon_on_plan(z, p_tier) ->> 'status' = 'renewing'
     and not exists (select 1 from jsonb_array_elements(coalesce(p_addons, '[]')) a where a ->> 'code' = z.addon_code);
  -- D-350: an upgrade renewing early needs Stripe's quote (checked after the choice itself, so a wrong add-on is still
  -- named first)
  if v_when = 'now' and w ->> 'kind' = 'renew_early' and v_pat is null then raise exception 'QUOTE_REQUIRED'; end if;
  v_amount := v_plan - v_unused + v_addons;
  if v_amount <= 0 then raise exception 'NOT_OFFERED'; end if;
  -- the words, rebuilt from the server's own figures (the total today); automatic payment is off, so nothing recurs
  v_text := public.zella_billing_consent_text('plan', v_amount, false, null, 0);
  perform public.zella_billing_consent_check(v_text, p_consent_hash);
  v_cus := public.zella_stripe_customer(p_business_id);
  if v_cus is null then raise exception 'NOT_PAYABLE'; end if;
  if v_change and (s.metadata ->> 'stripe_item') is null then raise exception 'NOT_PAYABLE'; end if;   -- a change needs the subscription's item
  -- an upgrade renewing early starts a new period now (the period is set again from the payment's moment)
  v_start := case when v_when = 'now' then now() else coalesce((w ->> 'period_start')::timestamptz, now()) end;
  v_end := v_start + case p_interval when 'yearly' then interval '1 year' else interval '1 month' end;
  -- a checkout already waiting (its PaymentIntent not paid yet, e.g. the owner left the page): the same plan, interval,
  -- add-on set and amount, started within a day (the quote's validity), answer it, so it can still be paid and never a
  -- second payment (CodeAnt on #894). Its kind and period are brought up to now; its PaymentIntent and amount stay.
  -- Anything else (another choice, or a stale quote: older than a day or another amount at today's prices) replaces it,
  -- but only safely: zella_renewal_checkout_retire expires it at once when its PaymentIntent was never sent, otherwise
  -- asks Stripe to cancel that PaymentIntent and answers 'replacing' (billing-api sends the cancel and starts again);
  -- only Stripe's confirmed cancel expires it, and a payment that already went through makes it paid, never expired
  select * into r from public.renewal_checkouts rc where rc.subscription_id = s.id and rc.status in ('pending', 'cancelling') for update;
  if r.id is not null then
    -- the same kind and the same "when" too (CodeAnt on #904): a renew-early downgrade (at the renewal date) is never
    -- answered again as a resume (at once) or an upgrade, whose settings differ though plan and amount may match
    if r.status = 'pending' and r.tier = p_tier and r.billing_interval = p_interval and r.amount_minor = v_amount and r.created_at > now() - interval '1 day'
       and r.kind = w ->> 'kind' and r.change_when = v_when and r.plan_change = v_change and r.prorate_minor = v_unused
       and (select coalesce(jsonb_agg(a ->> 'code' order by a ->> 'code'), '[]') from jsonb_array_elements(r.addons) a)
           is not distinct from (select coalesce(jsonb_agg(a ->> 'code' order by a ->> 'code'), '[]') from jsonb_array_elements(v_lines) a)
       and r.addon_stops = v_stops then
      -- everything the offer derives is brought up to now with the period: when it starts and the credit's moment, so
      -- Stripe's proration date matches the period it sets (CodeAnt on #904)
      update public.renewal_checkouts set kind = w ->> 'kind', change_when = v_when, prorate_minor = v_unused, prorate_at = v_pat,
             period_start = v_start, period_end = v_end where id = r.id returning * into r;
      return jsonb_build_object('checkout_id', r.id, 'status', r.status, 'amount_minor', r.amount_minor, 'plan_amount_minor', r.plan_amount_minor,
        'addons', r.addons, 'addon_stops', r.addon_stops, 'plan_change', r.plan_change, 'change_when', r.change_when, 'unused_credit_minor', r.prorate_minor,
        'period_start', r.period_start, 'period_end', r.period_end);
    end if;
    u := public.zella_renewal_checkout_retire(r.id);
    if u ->> 'result' = 'busy' then raise exception 'CHECKOUT_WAITING'; end if;
    if u ->> 'result' <> 'expired' then
      return jsonb_build_object('status', 'replacing', 'replacing_checkout_id', r.id, 'command_id', u -> 'command_id');
    end if;
  end if;
  c := public.zella_renewal_custom_plan(p_business_id);
  insert into public.renewal_checkouts (business_id, subscription_id, kind, tier, billing_interval, catalog_version, business_plan_id, amount_minor,
      plan_amount_minor, addons, addon_stops, plan_change, change_status, change_when, prorate_minor, prorate_at, period_start, period_end, idempotency_key, consent_sha256, created_by)
  values (p_business_id, s.id, w ->> 'kind', p_tier, p_interval, case when p_tier <> 'custom' then v_cat end,
      case when p_tier = 'custom' then c.id end, v_amount, v_plan, v_lines, v_stops, v_change, case when v_change then 'pending' else 'none' end,
      v_when, v_unused, v_pat, v_start, v_end, p_idempotency_key, p_consent_hash, auth.uid())
  returning * into r;
  perform public.zella_billing_consent_record(p_business_id, 'checkout', r.id, v_text, p_consent_hash, v_amount, false, null,
    (select coalesce(jsonb_agg(jsonb_build_object('code', a ->> 'code', 'price_cents', (a ->> 'amount_minor')::bigint)), '[]') from jsonb_array_elements(v_lines) a));
  -- ONE PaymentIntent, through the outbox with its own key (the existing server path; the browser never creates one)
  o := public.zella_billing_outbox_add(p_business_id, 'renewal_payment', 'renewal:' || r.id, 'POST', '/v1/payment_intents',
    jsonb_build_object('amount', v_amount, 'currency', 'usd', 'customer', v_cus, 'automatic_payment_methods', jsonb_build_object('enabled', true),
      'description', 'Zella Voice plan renewal', 'metadata', jsonb_build_object('renewal_checkout_id', r.id, 'business_id', p_business_id)),
    'renewal', r.id);
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (p_business_id, auth.uid(), 'billing.renewal_checkout_started', 'renewal_checkout', r.id,
    jsonb_build_object('kind', r.kind, 'tier', r.tier, 'interval', r.billing_interval, 'amount_minor', r.amount_minor, 'plan_change', r.plan_change,
      'addons', (select coalesce(jsonb_agg(a ->> 'code'), '[]') from jsonb_array_elements(v_lines) a), 'addon_stops', v_stops));
  return jsonb_build_object('checkout_id', r.id, 'status', r.status, 'amount_minor', r.amount_minor, 'plan_amount_minor', r.plan_amount_minor,
    'addons', r.addons, 'addon_stops', r.addon_stops, 'plan_change', r.plan_change, 'change_when', r.change_when, 'unused_credit_minor', r.prorate_minor, 'period_start', r.period_start, 'period_end', r.period_end, 'command_id', o.id);
end $$;

-- A waiting checkout replaced or stale, retired safely (server only, the business's subscription lock held by the caller):
-- its PaymentIntent never sent (the command still pending, never tried): the command is cancelled and the checkout
-- expired at once ('expired'); sent, with Stripe's PaymentIntent known: the checkout is 'cancelling' and ONE cancel goes
-- through the outbox (kind renewal_cancel, its own key) ('cancelling', with its command); anything uncertain (being sent,
-- tried before, held, the PaymentIntent not linked yet) is left as it is ('busy')
create or replace function public.zella_renewal_checkout_retire(p_checkout_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r public.renewal_checkouts; b public.billing_outbox; o public.billing_outbox;
begin
  select * into r from public.renewal_checkouts where id = p_checkout_id for update;
  if r.id is null or r.status not in ('pending', 'cancelling') then return jsonb_build_object('result', 'gone'); end if;
  select * into o from public.billing_outbox x where x.kind = 'renewal_cancel' and x.local_kind = 'renewal' and x.local_id = r.id order by x.created_at desc limit 1;
  if r.status = 'cancelling' then return jsonb_build_object('result', 'cancelling', 'command_id', o.id); end if;
  select * into b from public.billing_outbox x where x.kind = 'renewal_payment' and x.local_kind = 'renewal' and x.local_id = r.id for update;
  if b.id is not null and b.status in ('pending', 'retry_wait') and b.attempts = 0 and b.stripe_id is null then
    update public.billing_outbox set status = 'cancelled', updated_at = now() where id = b.id;
    update public.renewal_checkouts set status = 'expired', failure_reason = 'replaced' where id = r.id;
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
    values (r.business_id, auth.uid(), 'billing.renewal_checkout_expired', 'renewal_checkout', r.id, jsonb_build_object('how', 'never_sent'));
    return jsonb_build_object('result', 'expired');
  end if;
  if b.id is null or b.status <> 'sent' or coalesce(r.payment_intent, '') = '' then return jsonb_build_object('result', 'busy'); end if;
  update public.renewal_checkouts set status = 'cancelling' where id = r.id;
  o := public.zella_billing_outbox_add(r.business_id, 'renewal_cancel', 'renewal-cancel:' || r.id, 'POST', '/v1/payment_intents/' || r.payment_intent || '/cancel',
    jsonb_build_object('cancellation_reason', 'abandoned'), 'renewal', r.id);
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (r.business_id, auth.uid(), 'billing.renewal_checkout_cancelling', 'renewal_checkout', r.id, jsonb_build_object('payment_intent', r.payment_intent));
  return jsonb_build_object('result', 'cancelling', 'command_id', o.id);
end $$;

-- Stripe confirmed the cancel: the checkout is expired (only now; nothing was charged). Its answer must say canceled
create or replace function public.zella_stripe_after_renewal_cancel(b public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
begin
  if b.response ->> 'status' is distinct from 'canceled' or b.response ->> 'id' is distinct from (select payment_intent from public.renewal_checkouts where id = b.local_id) then
    -- not a confirmed cancel of this PaymentIntent: the checkout goes back to waiting (a payment, if any, still applies)
    update public.renewal_checkouts set status = 'pending' where id = b.local_id and status = 'cancelling';
    return;
  end if;
  update public.renewal_checkouts set status = 'expired', failure_reason = 'replaced' where id = b.local_id and status = 'cancelling';
  insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data)
  values (b.business_id, 'billing.renewal_checkout_expired', 'renewal_checkout', b.local_id, jsonb_build_object('how', 'cancelled_at_stripe'));
end $$;

-- Stripe refused the cancel (most often: the payment already went through, payment_intent_unexpected_state): the
-- checkout is never expired; it waits again and Stripe's payment_intent.succeeded makes it paid
create or replace function public.zella_stripe_failed_renewal_cancel(b public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.renewal_checkouts set status = 'pending' where id = b.local_id and status = 'cancelling';
  insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data)
  values (b.business_id, 'billing.renewal_checkout_cancel_refused', 'renewal_checkout', b.local_id,
          jsonb_build_object('code', left(coalesce(b.response ->> 'code', 'refused'), 80)));
  update public.billing_outbox set status = 'cancelled', updated_at = now() where id = b.id;
end $$;

-- 5. the outbox's after steps
create or replace function public.zella_stripe_after_renewal_payment(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.zella_stripe_link_add(r.stripe_id, 'payment_intent', r.business_id, (r.response ->> 'livemode')::boolean, 'renewal', r.local_id, (r.body ->> 'amount')::bigint);
  update public.renewal_checkouts set payment_intent = r.stripe_id where id = r.local_id and payment_intent is null;
end $$;

create or replace function public.zella_stripe_failed_renewal_payment(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
begin
  if r.response ->> 'type' is distinct from 'card_error' then return; end if;   -- an unknown outcome stays pending; the held command alerts a person
  update public.renewal_checkouts set status = 'failed', failure_reason = left(coalesce(r.response ->> 'code', 'refused'), 80) where id = r.local_id and status = 'pending';
  perform public.zella_notify_owners(r.business_id, 'renewal_failed', 'Your plan renewal wasn''t paid',
    'Your card was declined, so nothing was charged. Try again with another card in Settings, Billing.', 'warning', 'settings');
  update public.billing_outbox set status = 'cancelled', updated_at = now() where id = r.id;
end $$;

-- D-326: the plan change's after steps (each its own outbox command and key; the pipeline calls
-- zella_stripe_after_<kind> after a send and zella_stripe_failed_<kind> after a refusal)
-- the Price is made: linked to the version, then the subscription moves to it
create or replace function public.zella_stripe_after_renewal_price(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare c public.renewal_checkouts; s public.subscriptions;
begin
  select * into c from public.renewal_checkouts where id = r.local_id for update;
  if c.id is null or c.change_status <> 'pending' then return; end if;
  perform public.zella_stripe_link_add(r.stripe_id, 'price', r.business_id, (r.response ->> 'livemode')::boolean, 'plan_price', c.to_plan_id, c.plan_amount_minor);
  update public.renewal_checkouts set stripe_price = r.stripe_id where id = c.id;
  select * into s from public.subscriptions where id = c.subscription_id;
  if c.kind = 'resume' then
    -- stopped: the chosen plan at once, a downgrade included (D-217); the new cycle starts now, its invoice settled from the
    -- customer credit queued before this command, no proration
    perform public.zella_billing_outbox_add(r.business_id, 'renewal_switch', 'renewal-switch:' || c.id, 'POST', '/v1/subscriptions/' || s.external_subscription_id,
      jsonb_build_object('items', jsonb_build_array(jsonb_build_object('id', s.metadata ->> 'stripe_item', 'price', r.stripe_id)),
        'proration_behavior', 'none', 'billing_cycle_anchor', 'now', 'expand', jsonb_build_array('latest_invoice'),
        'metadata', jsonb_build_object('renewal_checkout_id', c.id)), 'renewal', c.id);
  elsif c.change_when = 'now' then
    -- D-330 as changed by D-350 (owner, 21 Dec 2026, "Stripe's exact total"): an upgrade renewing early: the new Price at
    -- once with a new cycle from now; Stripe credits the unused time of the old Price as of now (Stripe refuses
    -- proration_date together with billing_cycle_anchor now: sandbox, 21 Dec 2026), so its one invoice is the new price
    -- less Stripe's credit, the figure the owner was quoted (renewal_upgrade_quotes) and paid, settled from the customer
    -- credit queued before this command. The seconds between the quote and now leave at most a few cents, which the
    -- switch's answer shows (its latest invoice, expanded) and zella_stripe_after_renewal_switch absorbs
    perform public.zella_billing_outbox_add(r.business_id, 'renewal_switch', 'renewal-switch:' || c.id, 'POST', '/v1/subscriptions/' || s.external_subscription_id,
      jsonb_build_object('items', jsonb_build_array(jsonb_build_object('id', s.metadata ->> 'stripe_item', 'price', r.stripe_id)),
        'billing_cycle_anchor', 'now', 'expand', jsonb_build_array('latest_invoice'), 'metadata', jsonb_build_object('renewal_checkout_id', c.id),
        'proration_behavior', case when c.prorate_minor > 0 then 'always_invoice' else 'none' end), 'renewal', c.id);
  else
    -- renewing early with a downgrade (or a switch that lowers the price): it starts at the renewal date (D-160), through a
    -- subscription schedule made from the subscription
    perform public.zella_billing_outbox_add(r.business_id, 'renewal_schedule', 'renewal-schedule:' || c.id, 'POST', '/v1/subscription_schedules',
      jsonb_build_object('from_subscription', s.external_subscription_id), 'renewal', c.id);
  end if;
end $$;

-- the schedule is made: its first phase is the period now (its own start, end and price, as Stripe gave them); the next
-- phase is the new Price for one period of its own interval (duration: Stripe refuses phases[iterations] on the pinned
-- version, sandbox 21 Dec 2026), its billing cycle anchored at the phase's start so a monthly to yearly change starts a
-- yearly period, and is invoiced, at the renewal moment (without the anchor Stripe stretched the old period and billed
-- nothing); then the schedule lets the subscription go on by itself; no proration
create or replace function public.zella_stripe_after_renewal_schedule(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare c public.renewal_checkouts; ph jsonb := r.response #> '{phases,0}';
begin
  select * into c from public.renewal_checkouts where id = r.local_id for update;
  if c.id is null or c.change_status <> 'pending' then return; end if;
  if r.stripe_id !~ '^sub_sched_[A-Za-z0-9_]{1,240}$' or ph is null or (ph ->> 'end_date') is null or (ph #>> '{items,0,price}') is null then
    raise exception 'BINDING: the subscription schedule answer is not what was asked';
  end if;
  update public.renewal_checkouts set stripe_schedule_id = r.stripe_id where id = c.id;
  perform public.zella_billing_outbox_add(r.business_id, 'renewal_phases', 'renewal-phases:' || c.id, 'POST', '/v1/subscription_schedules/' || r.stripe_id,
    jsonb_build_object('end_behavior', 'release', 'proration_behavior', 'none', 'phases', jsonb_build_array(
      jsonb_build_object('items', jsonb_build_array(jsonb_build_object('price', ph #>> '{items,0,price}', 'quantity', 1)),
        'start_date', (ph ->> 'start_date')::bigint, 'end_date', (ph ->> 'end_date')::bigint, 'proration_behavior', 'none'),
      jsonb_build_object('items', jsonb_build_array(jsonb_build_object('price', c.stripe_price, 'quantity', 1)),
        'duration', jsonb_build_object('interval', case c.billing_interval when 'yearly' then 'year' else 'month' end, 'interval_count', 1),
        'billing_cycle_anchor', 'phase_start', 'proration_behavior', 'none')),
      'metadata', jsonb_build_object('renewal_checkout_id', c.id)), 'renewal', c.id);
end $$;

create or replace function public.zella_stripe_after_renewal_phases(r public.billing_outbox) returns void
language sql security definer set search_path = public as $$
  update public.renewal_checkouts set change_status = 'done' where id = r.local_id and change_status = 'pending';
$$;
-- the switch is made (D-350): Stripe's invoice for it (expanded in the answer) against what the owner paid for the plan
-- (plan_amount_minor - prorate_minor, the quote). The seconds between the quote and the switch leave a few cents: up to
-- $1 or 1% of the plan, whichever is more, Zella Voice absorbs them so the owner pays exactly what was shown (an open
-- remainder is marked paid outside Stripe, a balance left owing is credited back, each one command with its own key);
-- more than that is an urgent alert and nothing is done blindly. Credit left over (Stripe's total lower) stays on the
-- customer's balance and lowers the next invoice. No invoice in the answer: an alert, a person checks
create or replace function public.zella_stripe_after_renewal_switch(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare c public.renewal_checkouts; inv jsonb := r.response -> 'latest_invoice'; v_gap bigint; v_cap bigint; v_cus text;
begin
  select * into c from public.renewal_checkouts where id = r.local_id for update;
  if c.id is null or c.change_status <> 'pending' then return; end if;
  update public.renewal_checkouts set change_status = 'done' where id = c.id;
  if inv is null or jsonb_typeof(inv) <> 'object' or (inv ->> 'total') is null then
    perform public.zella_platform_alert('renewal_switch_unchecked', 'A renewal''s plan change could not be checked against the payment',
      'Stripe moved the subscription to the new plan, but its answer had no invoice to compare with what the owner paid. Check the subscription''s latest invoice in Stripe.',
      'warning', r.business_id, 'renewal_switch:' || c.id, jsonb_build_object('checkout_id', c.id));
    return;
  end if;
  v_gap := (inv ->> 'total')::bigint - (c.plan_amount_minor - c.prorate_minor);
  update public.renewal_checkouts set stripe_gap_minor = v_gap where id = c.id;
  if v_gap <= 0 then return; end if;
  v_cap := greatest(100, c.plan_amount_minor / 100);
  if v_gap > v_cap then
    perform public.zella_platform_alert('renewal_switch_gap', 'A renewal''s plan change cost more than the owner paid',
      'Stripe''s invoice for the plan change is ' || public.zella_minor_to_amount(v_gap, 'usd') || ' more than the owner paid for it. Nothing was done automatically: check the invoice in Stripe before it is sent or charged.',
      'urgent', r.business_id, 'renewal_switch_gap:' || c.id, jsonb_build_object('checkout_id', c.id, 'gap_minor', v_gap, 'invoice', inv ->> 'id'));
    return;
  end if;
  if inv ->> 'status' = 'open' and coalesce((inv ->> 'amount_remaining')::bigint, 0) = v_gap and coalesce(inv ->> 'id', '') ~ '^in_[A-Za-z0-9_]{1,250}$' then
    -- the invoice waits for the few cents: marked paid outside Stripe (no card, no email asking for it)
    perform public.zella_billing_outbox_add(r.business_id, 'renewal_rounding', 'renewal-rounding:' || c.id, 'POST', '/v1/invoices/' || (inv ->> 'id') || '/pay',
      jsonb_build_object('paid_out_of_band', true), 'renewal', c.id);
  elsif inv ->> 'status' = 'draft'
     or (inv ->> 'status' = 'paid' and coalesce((inv ->> 'amount_remaining')::bigint, -1) = 0
         and (inv ->> 'ending_balance') is not null and (inv ->> 'ending_balance')::bigint = v_gap) then
    -- proven balance cases only (CodeAnt on #934): a draft (Stripe applies the customer's balance when it finalizes it,
    -- sandbox 21 Dec 2026), or a paid invoice whose few cents were moved to the customer's balance as owing
    -- (ending_balance = the gap): credited back. Anything else (an invoice still owing more, paid by the card, void, a
    -- balance that isn't the gap) is never credited: a credit there would count the cents twice, so a person checks it
    v_cus := public.zella_stripe_customer(r.business_id);
    if v_cus is null then return; end if;
    perform public.zella_billing_outbox_add(r.business_id, 'renewal_rounding', 'renewal-rounding:' || c.id, 'POST', '/v1/customers/' || v_cus || '/balance_transactions',
      jsonb_build_object('amount', -v_gap, 'currency', 'usd', 'description', 'Zella Voice rounding on your plan change',
        'metadata', jsonb_build_object('renewal_checkout_id', c.id, 'business_id', r.business_id)), 'renewal', c.id);
  else
    perform public.zella_platform_alert('renewal_switch_rounding_unproven', 'A renewal''s plan change left a few cents to check',
      'Stripe''s invoice for the plan change is ' || public.zella_minor_to_amount(v_gap, 'usd') || ' more than the owner paid, but the invoice doesn''t show where those cents are (status ' || coalesce(inv ->> 'status', 'unknown') || '). Nothing was credited or marked paid automatically: check the invoice in Stripe.',
      'urgent', r.business_id, 'renewal_switch_rounding:' || c.id, jsonb_build_object('checkout_id', c.id, 'gap_minor', v_gap, 'invoice', inv ->> 'id',
        'status', inv ->> 'status', 'amount_remaining', inv ->> 'amount_remaining', 'ending_balance', inv ->> 'ending_balance'));
    return;
  end if;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (r.business_id, null, 'billing.renewal_rounding_absorbed', 'renewal_checkout', c.id,
    jsonb_build_object('gap_minor', v_gap, 'invoice', inv ->> 'id'));
end $$;

-- a refused change step: the money is taken and the period paid for, but Stripe wasn't moved to the new plan, so a person
-- sees it at once (one urgent alert per checkout) and the checkout says so; nothing is retried blindly
create or replace function public.zella_renewal_change_failed(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.renewal_checkouts set change_status = 'failed' where id = r.local_id and change_status = 'pending';
  perform public.zella_platform_alert('renewal_plan_change_failed', 'A renewal''s plan change didn''t reach Stripe',
    'The owner paid for another plan in the renewal checkout, but Stripe refused moving the subscription to it (' || r.kind || '). Check the subscription in Stripe before its next invoice.',
    'urgent', r.business_id, 'renewal_change:' || r.local_id, jsonb_build_object('checkout_id', r.local_id, 'step', r.kind));
end $$;
create or replace function public.zella_stripe_failed_renewal_price(r public.billing_outbox) returns void
language sql security definer set search_path = public as $$ select public.zella_renewal_change_failed(r); $$;
create or replace function public.zella_stripe_failed_renewal_schedule(r public.billing_outbox) returns void
language sql security definer set search_path = public as $$ select public.zella_renewal_change_failed(r); $$;
create or replace function public.zella_stripe_failed_renewal_phases(r public.billing_outbox) returns void
language sql security definer set search_path = public as $$ select public.zella_renewal_change_failed(r); $$;
create or replace function public.zella_stripe_failed_renewal_switch(r public.billing_outbox) returns void
language sql security definer set search_path = public as $$ select public.zella_renewal_change_failed(r); $$;

-- 7. Stripe confirmed the renewal payment (from payment_intent.succeeded, in the event's transaction)
create or replace function public.zella_billing_renewal_paid(e public.billing_events, o jsonb, l public.billing_stripe_links) returns text
language plpgsql security definer set search_path = public as $$
declare r public.renewal_checkouts; s public.subscriptions; v_amount bigint := (o ->> 'amount')::bigint; v_cus text; cur public.business_plans;
  v_vals jsonb; v public.business_plans; v_prod text; a jsonb; ba public.business_addons;
  v_paid timestamptz := least(coalesce(e.event_created_at, now()), now()); v_start timestamptz; v_end timestamptz; v_stop timestamptz;
begin
  -- one lock order with zella_owner_renewal_checkout_start: the subscription first, then the checkout, so a start and a
  -- payment at once never deadlock (CodeAnt on #894). A checkout's subscription never changes, so it is read unlocked
  select * into s from public.subscriptions where id = (select x.subscription_id from public.renewal_checkouts x where x.id = l.local_id) for update;
  select * into r from public.renewal_checkouts where id = l.local_id for update;
  if r.id is null or r.business_id <> l.business_id then raise exception 'BINDING: no renewal checkout for this payment'; end if;
  -- "is distinct from": a missing field fails closed, never NULL past the check (CodeAnt on #894)
  if o ->> 'status' is distinct from 'succeeded' then raise exception 'BINDING: payment is not succeeded'; end if;
  v_cus := public.zella_stripe_customer(r.business_id);
  if lower(o ->> 'currency') is distinct from 'usd' or v_amount is distinct from r.amount_minor or v_amount is distinct from l.expected_amount_minor then
    raise exception 'BINDING: paid % but the renewal costs %', v_amount, r.amount_minor;
  end if;
  if o ->> 'customer' is distinct from v_cus then raise exception 'BINDING: customer is not this business''s'; end if;
  if o #>> '{metadata,renewal_checkout_id}' is distinct from r.id::text then raise exception 'BINDING: the payment names another checkout'; end if;
  if r.status = 'paid' then return 'applied'; end if;   -- the same event again, or another event for the same payment
  if r.status not in ('pending', 'cancelling') then raise exception 'BINDING: renewal checkout is %', r.status; end if;   -- a cancel that lost the race: paid
  -- the period paid for, from the later of its planned start and the payment: an early renewal paid in time starts at
  -- the renewal moment; a resume (or a renewal paid after the renewal moment) runs its whole period from the payment,
  -- however long after the start it was paid (CodeAnt on #894); an upgrade renewing early (D-330) planned its start at the
  -- start itself, so its new period runs from the payment and the due date moves with it. The checkout records the period
  -- it gave
  v_start := greatest(r.period_start, v_paid);
  v_end := v_start + case r.billing_interval when 'yearly' then interval '1 year' else interval '1 month' end;
  update public.renewal_checkouts set status = 'paid', paid_at = v_paid, payment_intent = coalesce(payment_intent, o ->> 'id'),
         period_start = v_start, period_end = v_end where id = r.id returning * into r;
  -- a renewal stop ends at once (now < the new end), and a stopped business is active again
  update public.subscriptions set current_period_start = r.period_start, current_period_end = r.period_end,
         billing_interval = case when r.change_when = 'now' then r.billing_interval else billing_interval end,
         status = case when status in ('past_due', 'paused_nonpayment', 'grace_period', 'renewal_due') then 'active' else status end,
         past_due_since = case when status in ('past_due', 'paused_nonpayment', 'grace_period') then null else past_due_since end,
         status_changed_at = case when status in ('past_due', 'paused_nonpayment', 'grace_period', 'renewal_due') then now() else status_changed_at end,
         updated_at = now()
   where id = s.id;
  insert into public.payments (business_id, subscription_id, amount, amount_minor, currency, status, provider, external_payment_id, paid_at, metadata)
  values (r.business_id, s.id, public.zella_minor_to_amount(v_amount, 'usd'), v_amount, 'usd', 'succeeded', 'stripe', o ->> 'id', now(),
          jsonb_build_object('kind', 'renewal', 'checkout_id', r.id, 'bound', true))
  on conflict (provider, external_payment_id) where external_payment_id is not null do nothing;
  -- prepaid: cash in, held for the period paid for. The renewal invoice Stripe settles from the credit below must post no
  -- cash again: the invoice.paid handler's check for a credit settled invoice is part 2 (not in this file; CodeAnt on #894)
  perform public.zella_ledger_post(r.business_id, 'payment:' || (o ->> 'id'), jsonb_build_array(jsonb_build_object('account', 'cash', 'amount', v_amount),
    jsonb_build_object('account', 'revenue', 'amount', -v_amount)));
  -- the same amount as a credit on the Stripe customer's balance: the invoice Stripe issues for this period is settled
  -- from it, so nothing is charged twice and it can't go past due (one command, its own key)
  -- (the plan's part only: add-ons are ours, never on Stripe's renewal invoice)
  perform public.zella_billing_outbox_add(r.business_id, 'renewal_credit', 'renewal-credit:' || r.id, 'POST', '/v1/customers/' || v_cus || '/balance_transactions',
    -- (an upgrade: the new plan's price less the unused days credited, which is what Stripe's switch invoice comes to)
    jsonb_build_object('amount', -(r.plan_amount_minor - r.prorate_minor), 'currency', 'usd', 'description', 'Zella Voice renewal paid in advance',
      'metadata', jsonb_build_object('renewal_checkout_id', r.id, 'business_id', r.business_id)), 'renewal', r.id);
  -- the add-ons, granted for the period paid for (from its start: renewing early, at the renewal date)
  -- each from its own price list version (a Custom checkout has no catalogue version of its own). A business has one
  -- current row per add-on (business_addons_current_idx), so: one ending by the period's start (the hand over) runs on to
  -- the period's end; one made current since the start (an admin adding it, say) keeps its row, never a second, and the
  -- paid line is recorded for review so it can be refunded (CodeAnt on #897)
  for a in select * from jsonb_array_elements(r.addons) loop
    select * into ba from public.business_addons x where x.business_id = r.business_id and x.addon_code = a ->> 'code' and x.status <> 'stopped' for update;
    -- D-331: a running add-on renewed with the plan keeps its one row: paid to the period's end, it runs on to the new
    -- end; open ended, or a decrease that keeps some, it runs on as it is. One stopped or removed since the start is
    -- recorded for review with its amount, so it can be refunded (never a second row)
    if coalesce((a ->> 'renewing')::boolean, false) then
      if ba.id is null or ba.status <> 'active' or ba.stop_reason is not null then
        insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
        values (r.business_id, r.created_by, 'billing.renewal_addon_not_renewed', 'renewal_checkout', r.id,
                jsonb_build_object('addon', a ->> 'code', 'amount_minor', (a ->> 'amount_minor')::bigint, 'needs_review', true));
      elsif ba.stop_at is not null and coalesce(ba.quantity_after_stop, 0) = 0 then
        update public.business_addons set stop_at = greatest(ba.stop_at, r.period_end), updated_by = r.created_by, updated_at = now() where id = ba.id;
      end if;
      continue;
    end if;
    if ba.id is not null then
      if ba.status = 'active' and ba.stop_at is not null and ba.stop_at <= r.period_start then
        update public.business_addons set stop_at = r.period_end, quantity_after_stop = 0, updated_by = r.created_by, updated_at = now() where id = ba.id;
      else
        insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
        values (r.business_id, r.created_by, 'billing.renewal_addon_already_active', 'renewal_checkout', r.id,
                jsonb_build_object('addon', a ->> 'code', 'amount_minor', (a ->> 'amount_minor')::bigint, 'needs_review', true));
      end if;
      continue;
    end if;
    insert into public.business_addons (business_id, catalog_version, addon_code, quantity, status, starts_at, stop_at, quantity_after_stop, created_by)
    values (r.business_id, coalesce(a ->> 'catalog_version', r.catalog_version), a ->> 'code', 1, 'active', r.period_start, r.period_end, 0, r.created_by);
  end loop;
  -- D-331: the running add-ons the owner switched off stop at the end of the period already paid for (the subscription's
  -- period end before this payment; now, when that has passed), never earlier than a stop already set
  v_stop := greatest(s.current_period_end, v_paid);
  for a in select * from jsonb_array_elements(r.addon_stops) loop
    select * into ba from public.business_addons x where x.business_id = r.business_id and x.addon_code = a ->> 'code' and x.status = 'active' for update;
    if ba.id is not null and ba.stop_reason is null then
      update public.business_addons set stop_at = least(coalesce(ba.stop_at, v_stop), v_stop), quantity_after_stop = 0, stop_reason = 'removed',
             updated_by = r.created_by, updated_at = now() where id = ba.id;
      insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
      values (r.business_id, r.created_by, 'billing.renewal_addon_stopped', 'renewal_checkout', r.id,
              jsonb_build_object('addon', ba.addon_code, 'stop_at', ba.stop_at, 'quantity', ba.quantity),
              jsonb_build_object('addon', ba.addon_code, 'stop_at', least(coalesce(ba.stop_at, v_stop), v_stop)));
    end if;
  end loop;
  -- D-326: another plan or interval. Its version is written now, in effect from the period paid for (the plan, limits and
  -- entitlements change on the period change, not before: zella_billing_plan_current reads a future version as not yet in
  -- effect); its Stripe Price is made through the outbox, and the after steps move the subscription to it: at the
  -- renewal moment through a subscription schedule (renewing early), or at once while stopped (D-217)
  if r.plan_change then
    cur := public.zella_billing_plan_current(r.business_id);
    -- the values of the price list version the checkout was priced on (r.catalog_version), never the one in force now:
    -- the version row records that version, so its price and allowances come from it too, and a price list published
    -- between the start and the payment changes nothing that was paid for (CodeAnt on #897)
    v_vals := public.zella_renewal_plan_values(r.catalog_version, r.tier, r.billing_interval);
    if v_vals is null or (v_vals ->> 'price_cents')::bigint is distinct from r.plan_amount_minor then
      raise exception 'BINDING: the price list % does not give % % at %', r.catalog_version, r.tier, r.billing_interval, r.plan_amount_minor;
    end if;
    v_vals := v_vals || jsonb_build_object('languages', to_jsonb(coalesce(cur.languages, array['en'])),
      'contact_limits', coalesce(cur.contact_limits, '{}'::jsonb), 'catalog_version', r.catalog_version);
    select * into v from public.business_plans where business_id = r.business_id and idempotency_key = 'renewal:' || r.id;
    if v.id is null then
      perform 1 from public.businesses where id = r.business_id for update;   -- versions are numbered one at a time
      insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, setup_fee_cents, currency, minutes, texts, emails,
          team_seats, phone_numbers, locations, languages, trial_enabled, overage_cents_per_minute, contact_limits, estimate, acknowledged_warnings,
          effective_from, idempotency_key, values_hash, created_by, catalog_version)
      values (r.business_id, coalesce((select max(version) from public.business_plans where business_id = r.business_id), 0) + 1,
          r.tier, r.billing_interval, r.plan_amount_minor, 0, 'USD', (v_vals ->> 'minutes')::int, (v_vals ->> 'texts')::int, (v_vals ->> 'emails')::int,
          (v_vals ->> 'team_seats')::int, (v_vals ->> 'phone_numbers')::int, (v_vals ->> 'locations')::int,
          array(select jsonb_array_elements_text(v_vals -> 'languages')), false, (v_vals ->> 'overage_cents_per_minute')::int,
          coalesce(v_vals -> 'contact_limits', '{}'::jsonb), '{}'::jsonb, '[]'::jsonb, r.period_start, 'renewal:' || r.id, md5(v_vals::text), r.created_by, r.catalog_version)
      returning * into v;
    end if;
    update public.renewal_checkouts set to_plan_id = v.id where id = r.id;
    v_prod := (select stripe_id from public.billing_stripe_links where business_id = r.business_id and kind = 'product' order by created_at limit 1);
    if v_prod is null then raise exception 'BINDING: the business has no Stripe product for its plan price'; end if;
    perform public.zella_billing_outbox_add(r.business_id, 'renewal_price', 'price:renewal:' || r.id, 'POST', '/v1/prices',
      jsonb_build_object('product', v_prod, 'currency', 'usd', 'unit_amount', r.plan_amount_minor,
        'recurring', jsonb_build_object('interval', case r.billing_interval when 'yearly' then 'year' else 'month' end),
        'metadata', jsonb_build_object('business_id', r.business_id, 'plan_version_id', v.id, 'renewal_checkout_id', r.id, 'kind', 'plan_price')), 'renewal', r.id);
  end if;
  insert into public.audit_logs (business_id, action, entity_type, entity_id, old_data, new_data)
  values (r.business_id, 'billing.renewal_paid', 'renewal_checkout', r.id,
    jsonb_build_object('current_period_end', s.current_period_end, 'status', s.status),
    jsonb_build_object('current_period_end', r.period_end, 'amount_minor', r.amount_minor, 'kind', r.kind, 'plan_change', r.plan_change,
      'tier', r.tier, 'interval', r.billing_interval, 'addons', (select coalesce(jsonb_agg(a2 ->> 'code'), '[]') from jsonb_array_elements(r.addons) a2)));
  perform public.zella_notify_owners(r.business_id, 'renewal_paid', 'Your plan is renewed',
    'Paid. Your plan runs until ' || public.zella_when_words(r.period_end, public.zella_subject_time_zone(r.business_id, null)) || '.', 'info', 'settings');
  update public.billing_events set business_id = r.business_id where id = e.id;
  return 'applied';
end $$;

-- 8. the renewal link, once per period, from 7 days before renewal with automatic payment off
create or replace function public.zella_renewal_link_due(p_limit integer default 50) returns integer
language plpgsql security definer set search_path = public as $$
declare x record; n integer := 0; v_mode text := case when coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'email_live'), false) then 'sent' else 'dry_run' end;
begin
  for x in select s.business_id, s.current_period_end from public.subscriptions s
            where s.provider = 'stripe' and s.status in ('active', 'renewal_due') and s.metadata ->> 'collection_method' = 'send_invoice'
              and not coalesce((s.metadata ->> 'cancel_at_period_end')::boolean, false)
              and now() >= s.current_period_end - interval '7 days' and now() < s.current_period_end
              and not exists (select 1 from public.renewal_link_notices k where k.business_id = s.business_id and k.period_end = s.current_period_end)
            order by s.current_period_end limit greatest(1, least(coalesce(p_limit, 50), 500)) for update of s skip locked loop
    insert into public.renewal_link_notices (business_id, period_end, mode) values (x.business_id, x.current_period_end, v_mode) on conflict do nothing;
    if found then
      perform public.zella_notify_owners(x.business_id, 'renewal_open', 'Renew your plan',
        'Automatic payment is off, so your plan renews when you pay. Pay by ' || public.zella_when_words(x.current_period_end, public.zella_subject_time_zone(x.business_id, null))
        || ' to keep your AI receptionist answering.', 'info', 'settings/billing/renew');
      n := n + 1;
    end if;
  end loop;
  return n;
end $$;

-- 6. payment_intent.succeeded: a renewal payment goes to 7 (two exact insertions into production's version)
do $$
declare d text := pg_get_functiondef('public.zella_stripe_on_payment_intent_succeeded(billing_events,jsonb)'::regprocedure); n text;
  a_old constant text := E'    -- one of our packs'' payments with no link: never dropped (money may have been taken); a person checks it\n';
  a_new constant text := E'    -- zella_renewal_checkout: our renewal payment whose answer isn''t recorded yet waits; one with no link is never dropped\n'
    || E'    if coalesce(o #>> ''{metadata,renewal_checkout_id}'', '''') ~ ''^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$''\n'
    || E'       and exists (select 1 from public.billing_outbox b where b.kind = ''renewal_payment'' and b.local_kind = ''renewal''\n'
    || E'                    and b.local_id = (o #>> ''{metadata,renewal_checkout_id}'')::uuid and b.status in (''pending'', ''sending'', ''retry_wait'', ''held'')) then\n'
    || E'      raise exception ''WAITING: renewal payment % is not linked yet'', o ->> ''id'';\n'
    || E'    end if;\n'
    || E'    if coalesce(o #>> ''{metadata,renewal_checkout_id}'', '''') <> '''' then raise exception ''BINDING: renewal payment % has no link to its checkout'', o ->> ''id''; end if;\n';
  b_old constant text := E'  if l.local_kind is distinct from ''pack'' then return ''ignored''; end if;\n';
  b_new constant text := E'  if l.local_kind = ''renewal'' then return public.zella_billing_renewal_paid(e, o, l); end if;   -- zella_renewal_checkout\n';
begin
  if md5(d) = 'f48448d764a011c9724e5cfc388415bc' then
    if (length(d) - length(replace(d, a_old, ''))) / length(a_old) <> 1 or (length(d) - length(replace(d, b_old, ''))) / length(b_old) <> 1 then
      raise exception 'VERSION_MISMATCH: zella_stripe_on_payment_intent_succeeded does not have the expected text once each';
    end if;
    n := replace(replace(d, a_old, a_new || a_old), b_old, b_new || b_old);
    execute n;
  end if;
  if md5(pg_get_functiondef('public.zella_stripe_on_payment_intent_succeeded(billing_events,jsonb)'::regprocedure)) <> 'e23581f356b3bf09c0f116b2cee6b1f3' then
    raise exception 'VERSION_MISMATCH: zella_stripe_on_payment_intent_succeeded did not change to the expected version (md5 %)',
      md5(pg_get_functiondef('public.zella_stripe_on_payment_intent_succeeded(billing_events,jsonb)'::regprocedure));
  end if;
end $$;

-- grants: the owner functions to signed in people (each checks the owner itself); everything else server only
revoke all on function public.zella_renewal_catalog(), public.zella_renewal_custom_plan(uuid), public.zella_renewal_current(uuid), public.zella_renewal_window(uuid),
  public.zella_renewal_price(uuid,text,text), public.zella_renewal_unused(uuid), public.zella_renewal_checkout_retire(uuid), public.zella_renewal_plan_limits(text,text),
  public.zella_renewal_choice(jsonb,jsonb,jsonb,text,text,bigint), public.zella_stripe_after_renewal_cancel(public.billing_outbox),
  public.zella_renewal_running_addons(uuid,timestamptz), public.zella_renewal_addon_on_plan(public.business_addons,text),
  public.zella_stripe_failed_renewal_cancel(public.billing_outbox), public.zella_stripe_after_renewal_payment(public.billing_outbox), public.zella_stripe_failed_renewal_payment(public.billing_outbox),
  public.zella_billing_renewal_paid(public.billing_events,jsonb,public.billing_stripe_links), public.zella_renewal_link_due(integer),
  public.zella_owner_renewal_checkout(uuid), public.zella_owner_renewal_checkout_start(uuid,text,text,jsonb,text,text),
  public.zella_stripe_after_renewal_price(public.billing_outbox), public.zella_stripe_after_renewal_schedule(public.billing_outbox),
  public.zella_stripe_after_renewal_phases(public.billing_outbox), public.zella_stripe_after_renewal_switch(public.billing_outbox),
  public.zella_renewal_change_failed(public.billing_outbox), public.zella_stripe_failed_renewal_price(public.billing_outbox),
  public.zella_stripe_failed_renewal_schedule(public.billing_outbox), public.zella_stripe_failed_renewal_phases(public.billing_outbox),
  public.zella_stripe_failed_renewal_switch(public.billing_outbox), public.zella_renewal_upgrade_need(uuid,text,text),
  public.zella_renewal_quote_record(uuid,text,text,bigint,boolean) from public, anon, authenticated;
grant execute on function public.zella_owner_renewal_checkout(uuid), public.zella_owner_renewal_checkout_start(uuid,text,text,jsonb,text,text) to authenticated;
commit;
