-- Zella Voice: the reads of the business owner's Billing page (D-379; REQ-BIL-05, NN-6, TEN-9). It only adds three functions: no table, column, policy,
-- index or existing function is changed, and none of them writes anything.
-- Rules DB-2 (safe to run twice), DB-3 (version guards), NN-1 and TEN-5 (one business only), SEC-6 and SEC-7 (execute rights), NN-6 (the database decides).
--   1. zella_billing_usage_days(business): minutes, texts and emails used on each day of the current billing period, up to today, on the business's own
--      clock. From the usage ledger (usage_charges) of that period, each entry counted as what it took from the balances and above them, so the days add up
--      to the "used" figures of zella_billing_overview (zella_billing_balance); what was given back comes off the day it was charged for. What those
--      figures hold that no entry dated (what was left of a refunded pack is marked used) is given apart as not_dated, never spread over the days.
--   2. zella_billing_period_charges(business): what Zella Voice billed the business in the current billing period, by plan, add ons, packs, setup fee and
--      the rest, and one plain description for each invoice zella_owner_invoices lists. A line is the plan's, an add on's or a pack's only when its
--      Stripe Price is one this business's records made for that (billing_stripe_links); anything else is "other", never guessed.
--   3. zella_charges_summary(business): the business's own customer charges (sql/zella_money.sql): what is still to pay, what is overdue and since when,
--      open estimates, what was received by month and by method. No customer names or contact details (D-381 decides those by role).
-- Who: 1 and 2 are for exactly who reads zella_billing_overview (the business's owner, or a Zella Voice admin who may read billing); 2 also asks for the
-- second step when the person has one, as zella_owner_invoices does for the same invoices. 3 is for exactly who reads customer_charges: owner, Admin,
-- manager and staff of this business, with the second step when they have one. Everyone else: NOT_ALLOWED.
-- Verify: tests/billing_page/run.sh (isolated database only). Rollback: sql/rollback/zella_billing_page_rollback.sql. Needs the owner's approval (NN-4).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
set local client_min_messages = warning;

create or replace function pg_temp.news() returns text[] language sql as $$ select array['zella_billing_usage_days', 'zella_billing_period_charges', 'zella_charges_summary'] $$;
create or replace function pg_temp.newsum() returns text language sql as $$ select count(*) || ' ' || md5(coalesce(string_agg(md5(pg_get_functiondef(oid)), ',' order by oid::regprocedure::text collate "C"), ''))
  from pg_proc where pronamespace = 'public'::regnamespace and proname = any (pg_temp.news()) $$;
do $$
declare r record; v_new text := pg_temp.newsum();
begin
  -- what these reads are built on: who may read (the overview's and the invoice list's own checks, the charges' policies' helpers), the used figures and
  -- the balance of a charge they must agree with
  for r in select * from (values
/*deps*/
  ('public.zella_billing_overview_v1(uuid)', 'dc9219c92f0ca789f53315f0b3733035'),
  ('public.zella_owner_invoices(uuid)', 'effc5ab4a36f94ac7429909fd534849b'),
  ('public.zella_billing_balance(uuid,text,timestamp with time zone)', '4835317434f67e23be6e042bb3f5cb43'),
  ('public.zella_billing_period_bounds(uuid,timestamp with time zone)', '927632bd6a117e170f7948df363363c6'),
  ('public.zella_billing_plan_at(uuid,timestamp with time zone)', 'b690372ce8800a7f6f8cecd2c76bfbc6'),
  ('public.zella_has_role(uuid,text[])', '4a2a290e4a77fc32e648ced3eab8b20e'),
  ('public.zella_admin_can(text)', '4f83b60873253279ab837f925db615c9'),
  ('public.zella_can_edit(uuid)', '15313da361cafa0399f81d2c674a9b6d'),
  ('public.zella_mfa_satisfied()', '2a448f1e76356f4cf38478127cc83ce3'),
  ('public.zella_subject_time_zone(uuid,uuid)', '2807ee58552e0d33dd84c1eab7ed3663'),
  ('public.zella_business_currency(uuid)', '5d3592b5abf157fb6983059e39762b40'),
  ('public.zella_charge_balance(uuid)', '5f37bd15aaf1b53fce35098aae8a5494'),
  ('public.zella_extra_line_label(public.billing_extra_lines)', '313c38ef2bfcec8c10b630b93e9af88f')
/*end*/) x(sig, want) loop
    if to_regprocedure(r.sig) is null or md5(pg_get_functiondef(to_regprocedure(r.sig))) <> r.want then
      raise exception 'VERSION_MISMATCH: % is not the version this file relies on', r.sig;
    end if;
  end loop;
  if v_new not like '0 %' and v_new <> '3 1a604797850ba31d94ae8441a4fd4a74' then
    raise exception 'VERSION_MISMATCH: a function of this file is there in another version';
  end if;
end $$;

---------------------------------------------------------------------------------------------------------------------
-- 1. Usage by day. The period is the one the overview's figures are for (zella_billing_balance: no period, or no plan for it, and there are no figures)
create or replace function public.zella_billing_usage_days(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare bnd jsonb; v_period uuid; v_tz text; v_from date; v_to date; v_today date; v_days jsonb; v_sum jsonb; v_used jsonb;
begin
  -- exactly who reads zella_billing_overview (its own check, word for word)
  if auth.uid() is null or not (public.zella_has_role(p_business_id, array['owner']) or public.zella_admin_can('billing.view')) then
    raise exception 'NOT_ALLOWED';
  end if;
  bnd := public.zella_billing_period_bounds(p_business_id, now());
  if bnd is null then return jsonb_build_object('period', null, 'days', '[]'::jsonb); end if;
  select id into v_period from public.billing_periods where business_id = p_business_id and period_start = (bnd ->> 'from')::timestamptz;
  if v_period is null and (public.zella_billing_plan_at(p_business_id, (bnd ->> 'from')::timestamptz)).id is null then
    return jsonb_build_object('period', null, 'days', '[]'::jsonb);
  end if;
  v_tz := public.zella_subject_time_zone(p_business_id);
  v_from := ((bnd ->> 'from')::timestamptz at time zone v_tz)::date;
  v_to := (((bnd ->> 'to')::timestamptz - interval '1 microsecond') at time zone v_tz)::date;   -- the period's last day: it ends before "to"
  v_today := least(greatest((now() at time zone v_tz)::date, v_from), v_to);
  -- an entry counts what it took from the balances (given back: less than nothing) and what no balance covered: what it moved the used figures by.
  -- Its day is the business's own. What was given back comes off the day of the call or message it was charged for, not the day it was given back;
  -- an entry dated outside the days shown (a clock ahead) is counted on the nearest of them, so nothing is lost
  select coalesce(jsonb_agg(jsonb_build_object('day', d.day::date, 'minutes', trim_scale(coalesce(x.minutes, 0)), 'texts', trim_scale(coalesce(x.texts, 0)),
           'emails', trim_scale(coalesce(x.emails, 0))) order by d.day), '[]'::jsonb),
         jsonb_build_object('minutes', coalesce(sum(x.minutes), 0), 'texts', coalesce(sum(x.texts), 0), 'emails', coalesce(sum(x.emails), 0))
    into v_days, v_sum
    from generate_series(v_from::timestamp, v_today::timestamp, interval '1 day') d(day)
    left join (select least(greatest((c.occurred_at at time zone v_tz)::date, v_from), v_today) as day,
                      sum(c.counted) filter (where c.resource = 'minutes') as minutes, sum(c.counted) filter (where c.resource = 'texts') as texts,
                      sum(c.counted) filter (where c.resource = 'emails') as emails
                 from (select u.resource,
                              case when u.quantity < 0 then coalesce((select f.occurred_at from public.usage_charges f
                                       where f.source_kind = u.source_kind and f.source_id = u.source_id and f.resource = u.resource and f.period_id = u.period_id
                                         and f.quantity > 0 order by f.occurred_at, f.id limit 1), u.occurred_at) else u.occurred_at end as occurred_at,
                              u.over_quantity + coalesce((select sum((e ->> 'quantity')::numeric) from jsonb_array_elements(u.allocations) e), 0) as counted
                         from public.usage_charges u where u.business_id = p_business_id and u.period_id = v_period) c
                group by 1) x on x.day = d.day::date;
  select jsonb_object_agg(r, coalesce((public.zella_billing_balance(p_business_id, r) ->> 'used')::numeric, 0)) into v_used
    from unnest(array['minutes', 'texts', 'emails']) r;
  return jsonb_build_object('period', jsonb_build_object('from', v_from, 'to', v_to), 'time_zone', v_tz, 'days', v_days,
    'not_dated', jsonb_build_object('minutes', trim_scale((v_used ->> 'minutes')::numeric - (v_sum ->> 'minutes')::numeric),
                                    'texts', trim_scale((v_used ->> 'texts')::numeric - (v_sum ->> 'texts')::numeric),
                                    'emails', trim_scale((v_used ->> 'emails')::numeric - (v_sum ->> 'emails')::numeric)));
end $$;

---------------------------------------------------------------------------------------------------------------------
-- 2. What was billed in the current billing period, and a description of every invoice the owner's list shows.
-- A line belongs to the plan, an add on or a pack only through its Stripe Price, made by this business's own records; the setup fee also by the kind we
-- wrote on it. The rest of an invoice (a line of none of these, and what its lines don't add up to: a discount or tax, which the stored lines can't tell
-- apart) is "other". A pack the owner bought, or an automatic reload, is charged to the card with no invoice (sql/zella_stripe_packs.sql): it is counted
-- from pack_purchases, once paid; a pack on the first invoice is that invoice's line and is never counted twice; a pack Zella Voice granted cost nothing.
create or replace function public.zella_billing_period_charges(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare bnd jsonb; v_from timestamptz; v_to timestamptz; v_out jsonb; v_card bigint := 0; v_card_n bigint := 0;
begin
  if auth.uid() is null or not (public.zella_has_role(p_business_id, array['owner']) or public.zella_admin_can('billing.view')) then
    raise exception 'NOT_ALLOWED';
  end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;   -- as zella_owner_invoices, whose invoices these are
  bnd := public.zella_billing_period_bounds(p_business_id, now());
  v_from := (bnd ->> 'from')::timestamptz; v_to := (bnd ->> 'to')::timestamptz;
  if bnd is not null then
    select coalesce(sum(pp.price_cents), 0), count(*) into v_card, v_card_n from public.pack_purchases pp
     where pp.business_id = p_business_id and pp.status = 'granted' and pp.source in ('owner_purchase', 'auto_reload')
       and coalesce(pp.settled_at, pp.purchased_at) >= v_from and coalesce(pp.settled_at, pp.purchased_at) < v_to;
  end if;
  with inv as (   -- the invoices zella_owner_invoices lists
    select i.id, i.kind, i.status, i.total_minor, i.amount_paid_minor, i.amount_due_minor, i.stripe_invoice_id, coalesce(i.stripe_created_at, i.created_at) as at,
           case when jsonb_typeof(i.lines) = 'array' then i.lines else '[]'::jsonb end as lines
      from public.billing_invoices i where i.business_id = p_business_id and i.status not in ('draft', 'deleted')),
  ln as (
    select i.id, coalesce((l ->> 'amount')::bigint, 0) as minor, bp.tier, ca.quantity || ' ' || ca.resource || ' pack' as pack,
           case when l ->> 'kind' = 'setup_fee' or k.local_kind = 'setup_fee_price' then 'setup' when k.local_kind = 'plan_price' then 'plan'
                when k.local_kind = 'addon_price' then 'packs' when k.local_kind in ('plan_addon_price', 'extra_location_price', 'extra_phone_number_price') then 'addons'
                else 'other' end as part
      from inv i cross join lateral jsonb_array_elements(i.lines) l
      left join public.billing_stripe_links k on k.stripe_id = l ->> 'price' and k.kind = 'price' and k.business_id = p_business_id
      left join public.business_plans bp on k.local_kind = 'plan_price' and bp.id = k.local_id and bp.business_id = p_business_id
      left join public.billing_checkout_addons ca on k.local_kind = 'addon_price' and ca.id = k.local_id and ca.business_id = p_business_id),
  agg as (
    select i.*, coalesce(s.plan, 0) as plan, coalesce(s.setup, 0) as setup, coalesce(s.addons, 0) as addons, coalesce(s.packs, 0) as packs,
           i.total_minor - coalesce(s.plan, 0) - coalesce(s.setup, 0) - coalesce(s.addons, 0) - coalesce(s.packs, 0) as other,
           s.n_plan, s.n_setup, s.n_addons, s.n_packs, s.tiers, s.pack,
           bnd is not null and i.at >= v_from and i.at < v_to as in_period,
           (select public.zella_extra_line_label(x) from public.billing_extra_lines x
             where x.business_id = p_business_id and x.stripe_invoice_id = i.stripe_invoice_id order by x.created_at limit 1) as extra
      from inv i
      left join lateral (select sum(n.minor) filter (where n.part = 'plan') as plan, sum(n.minor) filter (where n.part = 'setup') as setup,
                                sum(n.minor) filter (where n.part = 'addons') as addons, sum(n.minor) filter (where n.part = 'packs') as packs,
                                count(*) filter (where n.part = 'plan') as n_plan, count(*) filter (where n.part = 'setup') as n_setup,
                                count(*) filter (where n.part = 'addons') as n_addons, count(*) filter (where n.part = 'packs') as n_packs,
                                array_agg(distinct n.tier) filter (where n.part = 'plan' and n.tier is not null) as tiers, min(n.pack) filter (where n.part = 'packs') as pack
                           from ln n where n.id = i.id) s on true),
  said as (   -- each part named only when a line of the invoice is that part; with none, what kind of invoice it is
    select a.id, a.at, a.in_period, array_remove(array[
             case when a.n_plan > 0 then case when a.kind = 'upgrade' or cardinality(a.tiers) > 1 then 'plan change'
                                              when cardinality(a.tiers) = 1 then initcap(a.tiers[1]) || ' plan' else 'plan' end end,
             case when a.n_setup > 0 then 'setup fee' end,
             case when a.n_addons > 0 then coalesce(a.extra, 'add ons') end,
             case when a.n_packs = 1 and a.pack is not null then a.pack when a.n_packs > 0 then 'packs' end], null) as parts,
           case a.kind when 'first' then 'First bill' when 'renewal' then 'Renewal' when 'upgrade' then 'Plan change' when 'final' then 'Final bill' else 'Invoice' end as fallback
      from agg a),
  cur as (select * from agg where in_period and status in ('open', 'paid', 'payment_failed')),   -- billed and standing: not void, not written off
  tot as (select coalesce(sum(plan), 0) as plan, coalesce(sum(setup), 0) as setup, coalesce(sum(addons), 0) as addons, coalesce(sum(packs), 0) as packs,
                 coalesce(sum(other), 0) as other, coalesce(sum(total_minor), 0) as total, coalesce(sum(amount_paid_minor), 0) as paid,
                 coalesce(sum(amount_due_minor) filter (where status in ('open', 'payment_failed')), 0) as due,
                 (select array_agg(distinct t) from cur c, unnest(c.tiers) t) as tiers
            from cur)
  select jsonb_build_object('currency', 'usd',
      'period', case when bnd is not null then jsonb_build_object('from', v_from, 'to', v_to) end,
      'total_minor', t.total + v_card, 'paid_minor', t.paid + v_card, 'due_minor', t.due,
      'items', jsonb_build_array(
          jsonb_build_object('kind', 'plan', 'label', case when cardinality(t.tiers) = 1 then initcap(t.tiers[1]) || ' plan' else 'Plan' end, 'minor', t.plan),
          jsonb_build_object('kind', 'addons', 'label', 'Add ons', 'minor', t.addons),
          jsonb_build_object('kind', 'packs', 'label', 'Packs', 'minor', t.packs + v_card))
        || case when t.setup <> 0 then jsonb_build_array(jsonb_build_object('kind', 'setup', 'label', 'Setup fee', 'minor', t.setup)) else '[]'::jsonb end
        || case when t.other <> 0 then jsonb_build_array(jsonb_build_object('kind', 'other', 'label', 'Other', 'minor', t.other)) else '[]'::jsonb end,
      'packs_on_card', jsonb_build_object('minor', v_card, 'count', v_card_n),
      'invoices', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'in_period', s.in_period, 'description',
            case cardinality(s.parts) when 0 then s.fallback
                 else upper(left(s.parts[1], 1)) || substr(case cardinality(s.parts) when 1 then s.parts[1]
                        else array_to_string(s.parts[1:cardinality(s.parts) - 1], ', ') || ' and ' || s.parts[cardinality(s.parts)] end, 2) end)
            order by s.at desc) from said s), '[]'::jsonb))
    into v_out from tot t;
  return v_out;
end $$;

---------------------------------------------------------------------------------------------------------------------
-- 3. The business's own customer charges, in its currency and on its own clock. What is still to pay is the balance zella_charge_balance gives (the
-- amount, less payments, plus refunds) of invoices, deposits and fees that are open or partly paid: never an estimate (a proposal) or a gift card (sold,
-- not owed), never one that is void, declined or refunded. Received is payments less refunds, in the month each was recorded. A gift card brings money in
-- once, when it is sold: using it up (a redemption), or paying another charge with it (method gift_card), is not money received again.
create or replace function public.zella_charges_summary(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_cur text; v_tz text; v_today date; v_month date; v_since timestamptz; v_open jsonb; v_est jsonb; v_rec jsonb; v_other bigint;
begin
  -- exactly who reads customer_charges (its two policies): owner, Admin, manager or staff of this business, with the second step when they have one
  if auth.uid() is null or not public.zella_can_edit(p_business_id) then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  v_cur := public.zella_business_currency(p_business_id);
  v_tz := public.zella_subject_time_zone(p_business_id);
  v_today := (now() at time zone v_tz)::date;
  v_month := date_trunc('month', v_today)::date;
  v_since := (v_month - interval '5 months') at time zone v_tz;   -- the first moment of the month five before this one, there

  with o as (
    select c.id, c.number, c.due_on,
           c.amount_minor - coalesce(sum(p.amount_minor) filter (where p.kind in ('payment', 'redemption')), 0) + coalesce(sum(p.amount_minor) filter (where p.kind = 'refund'), 0) as balance
      from public.customer_charges c left join public.customer_charge_payments p on p.charge_id = c.id and p.business_id = c.business_id
     where c.business_id = p_business_id and c.currency = v_cur and c.kind in ('invoice', 'deposit', 'no_show_fee') and c.status in ('open', 'partially_paid')
     group by c.id),
  u as (select o.*, case when o.due_on is null or o.due_on >= v_today then 'not_due' when v_today - o.due_on <= 7 then '1_7'
                         when v_today - o.due_on <= 30 then '8_30' else 'over_30' end as bucket from o where o.balance > 0)
  select jsonb_build_object(
      'unpaid', jsonb_build_object('minor', coalesce(sum(u.balance), 0), 'count', count(*)),
      'overdue', jsonb_build_object('minor', coalesce(sum(u.balance) filter (where u.bucket <> 'not_due'), 0), 'count', count(*) filter (where u.bucket <> 'not_due'),
        'oldest', (select jsonb_build_object('charge_id', x.id, 'number', x.number, 'days', v_today - x.due_on) from u x where x.bucket <> 'not_due'
                    order by x.due_on, x.number, x.id limit 1)),
      'aging', (select jsonb_agg(jsonb_build_object('bucket', b.bucket, 'minor', coalesce(a.minor, 0), 'count', coalesce(a.n, 0)) order by b.i)
                  from (values (1, 'not_due'), (2, '1_7'), (3, '8_30'), (4, 'over_30')) b(i, bucket)
                  left join (select x.bucket, sum(x.balance) as minor, count(*) as n from u x group by 1) a on a.bucket = b.bucket))
    into v_open from u;

  select jsonb_build_object('minor', coalesce(sum(c.amount_minor), 0), 'count', count(*)) into v_est
    from public.customer_charges c where c.business_id = p_business_id and c.currency = v_cur and c.kind = 'estimate' and c.status = 'proposed';
  select count(*) into v_other from public.customer_charges c where c.business_id = p_business_id and c.currency <> v_cur;

  with r as (
    select date_trunc('month', p.created_at at time zone v_tz)::date as month, p.method, sum(case p.kind when 'payment' then p.amount_minor else -p.amount_minor end) as minor
      from public.customer_charge_payments p join public.customer_charges c on c.id = p.charge_id and c.business_id = p.business_id
     where p.business_id = p_business_id and c.currency = v_cur and p.kind in ('payment', 'refund') and p.method <> 'gift_card' and p.created_at >= v_since
     group by 1, 2)
  select jsonb_build_object(
      'received', jsonb_build_object('this_month_minor', coalesce((select sum(r.minor) from r where r.month = v_month), 0),
                                     'last_month_minor', coalesce((select sum(r.minor) from r where r.month = (v_month - interval '1 month')::date), 0)),
      'received_months', (select jsonb_agg(jsonb_build_object('month', to_char(m.month, 'YYYY-MM'), 'minor', coalesce((select sum(r.minor) from r where r.month = m.month::date), 0)) order by m.month)
                            from generate_series((v_month - interval '5 months')::timestamp, v_month::timestamp, interval '1 month') m(month)),
      'methods', coalesce((select jsonb_agg(jsonb_build_object('method', x.method, 'minor', x.minor) order by x.minor desc, x.method)
                             from (select r.method, sum(r.minor) as minor from r where r.month = v_month group by 1 having sum(r.minor) <> 0) x), '[]'::jsonb))
    into v_rec;

  return jsonb_build_object('currency', v_cur, 'today', v_today, 'time_zone', v_tz, 'estimates_open', v_est, 'other_currency_count', v_other) || v_open || v_rec;
end $$;

revoke all on function public.zella_billing_usage_days(uuid), public.zella_billing_period_charges(uuid), public.zella_charges_summary(uuid) from public, anon, authenticated, service_role;
grant execute on function public.zella_billing_usage_days(uuid), public.zella_billing_period_charges(uuid), public.zella_charges_summary(uuid) to authenticated;
commit;
