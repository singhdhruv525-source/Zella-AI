-- Zella Voice: subscription schedules keep every item (audit S1, 22 Dec 2026; docs/PAYMENTS_ARCHITECTURE.md §16.8).
-- Stripe replaces a schedule's phases with exactly what is sent: "Include all items and settings from the current phase
-- in the update ... Stripe unsets omitted parameters", and updating the active phase updates the subscription as well
-- (docs.stripe.com/billing/subscriptions/subscription-schedules/use-cases). Production's versions broke that three ways:
--   a. the scheduled downgrade built both phases from our own rows (no sign-up add-ons, no discounts, our dates, no
--      proration_behavior) and sent phases[iterations], which the pinned version 2026-02-25.clover refuses
--      (parameter_unknown, sandbox 22 Dec 2026), so every downgrade failed and stayed "preparing" for good;
--   b. the renewal's schedule kept only the first item of the period, so add-ons and extras fell off the subscription;
--   c. the invoices after a schedule were refused (BINDING) when they carried an add-on's line, and the renewal checkout
--      neither showed nor charged for the add-ons and extras Stripe bills with the plan.
-- This file (no applied file is edited; every replaced function is archived first):
--   1. billing_plan_changes.stripe_phase and renewal_checkouts.stripe_phase: the current phase exactly as Stripe gave it
--      when the schedule was made; billing_plan_changes.failure_reason; renewal_checkouts.other_items and other_minor and
--      renewal_upgrade_quotes.other_minor: what Stripe bills with the plan.
--   2. zella_schedule_phases: the ONE builder of a schedule's phases (downgrade, renewal, an extra released while either
--      waits). Phase 0 is Stripe's own; phase 1 is the same with only the plan's Price swapped, found by its Price and
--      never by its place, for one period by duration. Extras are what is sold and still active. It refuses
--      (SCHEDULE_REFUSED) when the plan's Price is missing, there twice or not once, an item is not one we know, one we
--      sold is missing, a setting can't be carried over, or the interval changes while anything else is billed with it.
--   3. A refusal, ours or Stripe's, at either step: the schedule already made is released, the change failed (a later one
--      can start), one urgent alert, and the owner told. A renewal is already PAID: its words say so, nothing is reset.
--      An unknown outcome (no answer, a 5xx, a reused key) is held for a person and never treated as failed.
--   4. A schedule whose next phase started is released (kind schedule_done): while one is attached Stripe refuses
--      cancelling and any new schedule (sandbox, 22 Dec 2026).
--   5. Nothing else changes the subscription's items while a renewal's schedule waits (the next phase would undo it), and a
--      renewal checkout is refused before payment while a plan change is under way.
--   6. The invoices: a sign-up add-on's line is ours at its Price and never more units than sold.
--   7. The renewal checkout shows, charges, credits, quotes and checks everything Stripe will bill, not the plan alone.
--      With anything billed beside the plan, another interval is refused (EXTRAS_KEEP_INTERVAL): their Prices are monthly
--      or yearly like the plan, and extras are sold monthly only (YEARLY_NOT_BUILT).
-- Needs zella_plan_change_on_effect, zella_extra_line_money_rules, zella_signup_hold and zella_renewal_change_invoice (all
-- applied). Read committed only, under the zella_schema_change and zella_billing_chain locks; waits 2 seconds at most for
-- a table lock. Safe to run twice. Rollback: sql/rollback/zella_stripe_schedule_phases_rollback.sql.
-- Tests: tests/stripe_schedule_phases/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));

-- production's version first (read 22 Dec 2026), this file's second; anything else is refused
do $$
declare s text; d text; a_txt text; a_md5 text; v_have boolean; m constant text := 'zella_stripe_schedule_phases';
  known constant jsonb := '{
    "public.zella_extra_schedule_phases(billing_plan_changes)": ["0a2f0c0b7bb2086fe045c29ed04cb60a", "9bc97db7f1f89eaa4c1608732bb59f96"],
    "public.zella_stripe_after_schedule(billing_outbox)": ["39cce7f21d0fed2ad34d8d7274434845", "93af379029a54dee7fe41b55873aa917"],
    "public.zella_extra_line_end(uuid,text)": ["29f33d6cc100414429503af11ba3072d", "e8216c55a1be6819f65e0ee5b2240368"],
    "public.zella_stripe_failed_extra_schedule(billing_outbox)": ["2e06eb4b28250b3eacbe60c34bb079ad", "f674ff53d312854f13e9c366712c425a"],
    "public.zella_stripe_after_schedule_release(billing_outbox)": ["f7e0e7aa59b1d788786f93d12808fe0d", "637c3441d7fa1f5bfb5ab2e7673915a6"],
    "public.zella_stripe_on_customer_subscription_updated(billing_events,jsonb)": ["f3cc69be3959cba672e57684a2108ff6", "862950b5848204451a4823a0bee162ce"],
    "public.zella_stripe_after_renewal_schedule(billing_outbox)": ["f302137f8ecd0f8c563bcc2d5258ccd5", "9272579e57b168ca24bbfc5248e1a739"],
    "public.zella_renewal_change_failed(billing_outbox)": ["852f743e6bbd7bf38098944ce02b317f", "44fa179242e531f82f13433c4b21f104"],
    "public.zella_renewal_change_invoice(jsonb,jsonb)": ["bc32f89b97d00cfbb92e5ec2aef1929e", "1d1236140575f84bff6671bceb210113"],
    "public.zella_stripe_bind_lines(jsonb,uuid)": ["aae29e690f5469f1118b9f83cbe47495", "35a7b46334f3b9c0cd6bbc20e030e8de"],
    "public.zella_extra_line_begin(uuid)": ["3fbf1b0438b2f4b34453d211c676b8b8", "671dd9551536b2cfa60a37e1776df723"],
    "public.zella_owner_extra_line_confirm(uuid,uuid,bigint)": ["9bd772d2e29d395e956b450bbfdfacd0", "247413b9ef1d34d9a8b261e0f2ec0644"],
    "public.zella_plan_change_begin(uuid,text,text,text,uuid)": ["21a11af44806c6f33327e7ed3cf9293a", "8af93a8b3195e5c4e5a018bd1e39d294"],
    "public.zella_owner_renewal_checkout(uuid)": ["7962d19e8a88d9dc568043b984cec771", "2fa09eb04e064ce603d39322674ef47b"],
    "public.zella_owner_renewal_checkout_start(uuid,text,text,jsonb,text,text)": ["b04f0fa1a4f03ef51e8fd1ecbfc233f7", "ec3be66657f9d7381fd353409ef283f9"],
    "public.zella_billing_renewal_paid(billing_events,jsonb,billing_stripe_links)": ["144c8f1a5e86d8ad2c50575ca62a527d", "6fc892e4238e92710977b16e5684b42e"],
    "public.zella_renewal_upgrade_need(uuid,text,text)": ["4e6cdade2481cf408449f443a9ff53ac", "7e159244f6343c805bc516cf88022468"],
    "public.zella_renewal_quote_record(uuid,text,text,bigint,boolean)": ["6c3bdaf2d5d8f7242c99e59cf3676cac", "28293a45ab0ea5e175a90bf3e04ca2ae"],
    "public.zella_stripe_after_renewal_switch(billing_outbox)": ["32548afa02bc4a805a8567a9359cd556", "36fbc4ad4cc883799662dabb6053bf92"],
    "public.zella_renewal_unused(uuid)": ["3d88aa9e2023823206c838dd54a13365", "fc682f2e620df683cf2dc85e7208d77e"],
    "public.zella_billing_outbox_result(uuid,boolean,text,jsonb,text,boolean,boolean,integer)": ["1adcdd5ce49c09f26854121a5561c71f", "e85fc90ac99b0466468f90908edf0015"]
  }';
  owned constant jsonb := '{
    "public.zella_renewal_stripe_items(uuid)": "c795c205e006fb53c7e627d8b9493e45",
    "public.zella_renewal_other_minor(uuid)": "c1f1f148edc71328faab301a473082c1",
    "public.zella_renewal_schedule_waiting(uuid)": "1ddad5ebcda133ac33a5eb83eb1cb1fc",
    "public.zella_stripe_refused(billing_outbox)": "c6b1be0804b00e2c2828a12ae553e11f",
    "public.zella_schedule_discounts(jsonb)": "0ec2fe9adc126963e0dac97a8c62800a",
    "public.zella_schedule_tax_rates(jsonb)": "3e35f33454691e4cdc6d4fcace4037f9",
    "public.zella_schedule_phases(uuid,jsonb,text,text,text,text,boolean)": "ef61a82f0a0a8512828e2bf8f951245d",
    "public.zella_renewal_schedule_phases(renewal_checkouts)": "15e535c75f0128a4637bb426df24c905",
    "public.zella_plan_change_failed_notice(uuid)": "bfe0046c0f2b95dfb0c024a9136173c3",
    "public.zella_plan_change_schedule_failed(uuid,text,uuid)": "2d27e564753261ec1dfdc721798a3721",
    "public.zella_stripe_failed_schedule(billing_outbox)": "edd928bf9e15d156bdd42b674dd909c5",
    "public.zella_extra_schedule_resend(billing_extra_lines)": "491320c2cac898951b4b416414e59e72",
    "public.zella_renewal_change_undo(uuid,text,text,uuid)": "2912d7f2a80eca1a58ccf0bc0d8c6501",
    "public.zella_renewal_choice_with(jsonb,jsonb,jsonb,text,text,bigint,bigint)": "f0b6ea93d50fbd5f3b54bbd1385884a8"
  }';
begin
  if to_regclass('public.zella_function_archive') is null or to_regclass('public.renewal_checkouts') is null or to_regclass('public.billing_checkout_plan_addons') is null then
    raise exception 'VERSION_MISMATCH: apply the billing chain, zella_signup_checkout and zella_renewal_checkout first';
  end if;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
    d := pg_get_functiondef(s::regprocedure);
    select md5(a.definition), a.definition_md5 into a_txt, a_md5 from public.zella_function_archive a where a.migration = m and a.signature = s;
    v_have := found;
    if md5(d) = known -> s ->> 0 then
      if v_have and (a_txt is distinct from md5(d) or a_md5 is distinct from md5(d)) then
        raise exception 'VERSION_MISMATCH: an archive row of % is already there and is not its live version (migration %)', s, m;
      end if;
      if not v_have then insert into public.zella_function_archive (migration, signature, definition, definition_md5) values (m, s, d, md5(d)); end if;
    elsif md5(d) = known -> s ->> 1 then
      if not v_have or a_txt is distinct from known -> s ->> 0 or a_md5 is distinct from known -> s ->> 0 then
        raise exception 'VERSION_MISMATCH: % is this file''s version, but its archived original is missing or changed', s;
      end if;
    else
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for (md5 %)', s, md5(d);
    end if;
  end loop;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: % is not the version this file makes', s;
    end if;
  end loop;
end $$;
set local lock_timeout = '2s';

-- ---------------------------------------------------------------------------------------------------------------
-- 1. what Stripe said, and what it bills with the plan
-- ---------------------------------------------------------------------------------------------------------------
alter table public.billing_plan_changes add column if not exists stripe_phase jsonb, add column if not exists failure_reason text;
alter table public.renewal_checkouts add column if not exists stripe_phase jsonb, add column if not exists other_items jsonb not null default '[]'::jsonb,
  add column if not exists other_minor bigint not null default 0;
alter table public.renewal_upgrade_quotes add column if not exists other_minor bigint not null default 0;
do $$ begin
  if not exists (select 1 from pg_constraint where conrelid = 'public.renewal_checkouts'::regclass and conname = 'renewal_checkouts_other_check') then
    alter table public.renewal_checkouts add constraint renewal_checkouts_other_check check (other_minor >= 0 and jsonb_typeof(other_items) = 'array');
  end if;
  -- a quote's total may now be above the plan's price, by at most what is billed beside it
  if not exists (select 1 from pg_constraint where conrelid = 'public.renewal_upgrade_quotes'::regclass and conname = 'renewal_upgrade_quotes_total_check') then
    alter table public.renewal_upgrade_quotes drop constraint renewal_upgrade_quotes_check;
    alter table public.renewal_upgrade_quotes add constraint renewal_upgrade_quotes_total_check check (total_minor > 0 and other_minor >= 0 and total_minor <= plan_minor + other_minor);
  end if;
end $$;

-- What Stripe bills on this business's subscription beside the plan, each at its Price's own amount (cents): the monthly
-- add-ons of the paid sign-up checkout, and the active extra locations and numbers. business_addons are not here: they are
-- ours and never on a Stripe subscription. source: 'signup' is the one purchase Stripe bills, so a record of ours with the
-- same code is the same add-on, never charged again; 'extra' is a location or number bought one by one, so a record of ours
-- beside it is another one. Server only.
create or replace function public.zella_renewal_stripe_items(p_business_id uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('price', t.price, 'code', t.code, 'source', t.source, 'name', t.name, 'quantity', t.q, 'amount_minor', t.unit * t.q) order by t.ord, t.price), '[]'::jsonb)
    from (
      select 0 as ord, 'signup' as source, k.stripe_id as price, a.addon_code as code, coalesce(ad.name, a.addon_code) as name, a.quantity::bigint as q, k.expected_amount_minor as unit
        from public.billing_checkout_plan_addons a
        join public.billing_stripe_links k on k.kind = 'price' and k.local_kind = 'plan_addon_price' and k.local_id = a.id and k.business_id = a.business_id
        left join public.pricing_addons ad on ad.catalog_version = a.catalog_version and ad.addon_code = a.addon_code
       where a.business_id = p_business_id
         and a.checkout_id = (select c.id from public.billing_checkouts c where c.business_id = p_business_id and c.status = 'paid' order by c.created_at desc limit 1)
      union all
      select 1, 'extra', x.stripe_price, x.kind, case x.kind when 'extra_location' then 'Extra location' else 'Extra phone number' end, count(*), max(k.expected_amount_minor)
        from public.billing_extra_lines x
        join public.billing_stripe_links k on k.stripe_id = x.stripe_price and k.kind = 'price' and k.business_id = x.business_id
       where x.business_id = p_business_id and x.status = 'active'
       group by x.stripe_price, x.kind) t;
$$;
create or replace function public.zella_renewal_other_minor(p_business_id uuid) returns bigint
language sql stable security definer set search_path = public as $$
  select coalesce(sum((i ->> 'amount_minor')::bigint), 0)::bigint from jsonb_array_elements(public.zella_renewal_stripe_items(p_business_id)) i;
$$;

-- A paid renewal whose plan change waits for the renewal date in a schedule: Stripe's next phase is already written, so
-- anything else changing the subscription's items meanwhile would be undone by it. Server only.
create or replace function public.zella_renewal_schedule_waiting(p_business_id uuid) returns public.renewal_checkouts
language sql stable security definer set search_path = public as $$
  select r.* from public.renewal_checkouts r
   where r.business_id = p_business_id and r.status = 'paid' and r.plan_change and r.change_when = 'renewal'
     and r.change_status in ('pending', 'done') and r.period_start > now()
   order by r.created_at desc limit 1;
$$;

-- Whether Stripe definitely refused a command (nothing was done): a 4xx it answered itself. No answer, a 5xx, a rate limit
-- or a reused key says nothing about the first send, so the command is held for a person and nothing is undone.
create or replace function public.zella_stripe_refused(r public.billing_outbox) returns boolean
language sql immutable set search_path = public as $$
  select coalesce((r.response ->> 'status') ~ '^4[0-9][0-9]$' and (r.response ->> 'status') not in ('408', '409', '429')
                  and coalesce(r.response ->> 'type', '') <> 'idempotency_error' and coalesce(r.response ->> 'code', '') <> 'idempotency_key_in_use', false);
$$;

-- ---------------------------------------------------------------------------------------------------------------
-- 2. the one builder of a schedule's phases
-- ---------------------------------------------------------------------------------------------------------------
-- a phase's or item's discounts and tax rates, in the shape Stripe takes back
create or replace function public.zella_schedule_discounts(p jsonb) returns jsonb
language sql immutable set search_path = public as $$
  select coalesce(jsonb_agg(case when d ->> 'discount' is not null then jsonb_build_object('discount', coalesce(d #>> '{discount,id}', d ->> 'discount'))
                                 when d ->> 'coupon' is not null then jsonb_build_object('coupon', coalesce(d #>> '{coupon,id}', d ->> 'coupon'))
                                 else jsonb_build_object('promotion_code', coalesce(d #>> '{promotion_code,id}', d ->> 'promotion_code')) end order by n), '[]'::jsonb)
    from jsonb_array_elements(case when jsonb_typeof(p) = 'array' then p else '[]'::jsonb end) with ordinality x(d, n);
$$;
create or replace function public.zella_schedule_tax_rates(p jsonb) returns jsonb
language sql immutable set search_path = public as $$
  select coalesce(jsonb_agg(case when jsonb_typeof(t) = 'object' then t -> 'id' else t end order by n), '[]'::jsonb)
    from jsonb_array_elements(case when jsonb_typeof(p) = 'array' then p else '[]'::jsonb end) with ordinality x(t, n);
$$;

-- The two phases to send: ph is the created schedule's own first phase. p_anchor: the next phase starts a new billing
-- cycle (a renewal checkout; a downgrade keeps the billing day). Server only.
create or replace function public.zella_schedule_phases(p_business_id uuid, ph jsonb, p_from text, p_to text, p_from_interval text, p_to_interval text, p_anchor boolean) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare i jsonb; v jsonb; k public.billing_stripe_links; v_price text; v_qty bigint; v_sold bigint; v_plan int := 0; v_other int := 0;
  v_now jsonb := '[]'; v_next jsonb := '[]'; v_set jsonb; v_seen jsonb := '{}'; o jsonb;
begin
  if jsonb_typeof(ph) is distinct from 'object' or jsonb_typeof(ph -> 'items') is distinct from 'array' or jsonb_array_length(ph -> 'items') = 0 then
    raise exception 'SCHEDULE_REFUSED: Stripe''s schedule has no current phase';
  end if;
  if jsonb_typeof(ph -> 'start_date') is distinct from 'number' or jsonb_typeof(ph -> 'end_date') is distinct from 'number'
     or (ph ->> 'end_date')::bigint <= (ph ->> 'start_date')::bigint then
    raise exception 'SCHEDULE_REFUSED: the current phase has no start or end';
  end if;
  if p_from is null or p_to is null or p_from = p_to then raise exception 'SCHEDULE_REFUSED: the plan''s old or new price is not known'; end if;
  if p_to_interval is null or p_to_interval not in ('monthly', 'yearly') or p_from_interval is null then raise exception 'SCHEDULE_REFUSED: the billing interval is not known'; end if;
  -- settings we never use and can't carry over safely: a person looks, never dropped in silence
  if (jsonb_typeof(ph -> 'add_invoice_items') = 'array' and ph -> 'add_invoice_items' <> '[]'::jsonb)
     or ph ->> 'application_fee_percent' is not null or ph ->> 'on_behalf_of' is not null or ph ->> 'transfer_data' is not null or ph ->> 'billing_thresholds' is not null then
    raise exception 'SCHEDULE_REFUSED: the current phase has a setting Zella Voice doesn''t use';
  end if;
  for i in select * from jsonb_array_elements(ph -> 'items') loop
    v_price := coalesce(i #>> '{price,id}', i ->> 'price');
    v_qty := coalesce((i ->> 'quantity')::bigint, 1);
    if i ->> 'billing_thresholds' is not null then raise exception 'SCHEDULE_REFUSED: an item has a billing threshold'; end if;
    v := jsonb_build_object('price', v_price, 'quantity', v_qty)
      || case when jsonb_array_length(public.zella_schedule_discounts(i -> 'discounts')) > 0 then jsonb_build_object('discounts', public.zella_schedule_discounts(i -> 'discounts')) else '{}'::jsonb end
      || case when jsonb_array_length(public.zella_schedule_tax_rates(i -> 'tax_rates')) > 0 then jsonb_build_object('tax_rates', public.zella_schedule_tax_rates(i -> 'tax_rates')) else '{}'::jsonb end
      || case when jsonb_typeof(i -> 'metadata') = 'object' and i -> 'metadata' <> '{}'::jsonb then jsonb_build_object('metadata', i -> 'metadata') else '{}'::jsonb end;
    if v_price = p_from then
      v_plan := v_plan + 1;
      if v_qty <> 1 then raise exception 'SCHEDULE_REFUSED: the plan is there % times', v_qty; end if;
      v_now := v_now || jsonb_build_array(v);
      v_next := v_next || jsonb_build_array(v || jsonb_build_object('price', p_to));
      continue;
    end if;
    select * into k from public.billing_stripe_links where stripe_id = v_price and kind = 'price' and business_id = p_business_id;
    if k.stripe_id is null or k.local_kind is null or k.local_kind not in ('plan_addon_price', 'extra_location_price', 'extra_phone_number_price') or v_seen ? v_price then
      raise exception 'SCHEDULE_REFUSED: an item Zella Voice doesn''t know (%)', coalesce(v_price, 'no price');
    end if;
    v_seen := v_seen || jsonb_build_object(v_price, v_qty);
    if k.local_kind in ('extra_location_price', 'extra_phone_number_price') then
      -- extras: what is sold and still active, in both phases, so one just released never comes back
      select count(*) into v_sold from public.billing_extra_lines where business_id = p_business_id and stripe_price = v_price and status = 'active';
      if v_sold > v_qty then raise exception 'SCHEDULE_REFUSED: Stripe has % of an extra but % are sold', v_qty, v_sold; end if;
      if v_sold = 0 then continue; end if;
      v := v || jsonb_build_object('quantity', v_sold);
    end if;
    v_other := v_other + 1;
    v_now := v_now || jsonb_build_array(v); v_next := v_next || jsonb_build_array(v);
  end loop;
  if v_plan <> 1 then raise exception 'SCHEDULE_REFUSED: the plan''s price is there % times', v_plan; end if;
  -- everything we sold is still at Stripe
  for o in select * from jsonb_array_elements(public.zella_renewal_stripe_items(p_business_id)) loop
    if coalesce((v_seen ->> (o ->> 'price'))::bigint, 0) < (o ->> 'quantity')::bigint then raise exception 'SCHEDULE_REFUSED: % is sold but not on the subscription', o ->> 'name'; end if;
  end loop;
  if v_other > 0 and p_from_interval <> p_to_interval then
    raise exception 'SCHEDULE_REFUSED: the billing interval changes while add-ons or extras are billed %', p_from_interval;
  end if;
  -- the rest of the phase: Stripe unsets what is left out
  v_set := jsonb_build_object('proration_behavior', 'none')
    || jsonb_strip_nulls(jsonb_build_object('collection_method', ph -> 'collection_method', 'description', ph -> 'description',
         'default_payment_method', coalesce(ph #> '{default_payment_method,id}', ph -> 'default_payment_method')))
    || case when jsonb_array_length(public.zella_schedule_discounts(ph -> 'discounts')) > 0 then jsonb_build_object('discounts', public.zella_schedule_discounts(ph -> 'discounts')) else '{}'::jsonb end
    || case when jsonb_array_length(public.zella_schedule_tax_rates(ph -> 'default_tax_rates')) > 0 then jsonb_build_object('default_tax_rates', public.zella_schedule_tax_rates(ph -> 'default_tax_rates')) else '{}'::jsonb end
    || case when jsonb_typeof(ph -> 'metadata') = 'object' and ph -> 'metadata' <> '{}'::jsonb then jsonb_build_object('metadata', ph -> 'metadata') else '{}'::jsonb end
    || case when ph #>> '{automatic_tax,enabled}' = 'true' then jsonb_build_object('automatic_tax', jsonb_strip_nulls(jsonb_build_object('enabled', true, 'liability', ph #> '{automatic_tax,liability}'))) else '{}'::jsonb end
    || case when jsonb_typeof(ph -> 'invoice_settings') = 'object' then jsonb_build_object('invoice_settings', jsonb_strip_nulls(jsonb_build_object(
         'account_tax_ids', ph #> '{invoice_settings,account_tax_ids}', 'days_until_due', ph #> '{invoice_settings,days_until_due}', 'issuer', ph #> '{invoice_settings,issuer}'))) else '{}'::jsonb end;
  return jsonb_build_array(
    v_set || jsonb_build_object('items', v_now, 'start_date', (ph ->> 'start_date')::bigint, 'end_date', (ph ->> 'end_date')::bigint)
      || jsonb_strip_nulls(jsonb_build_object('trial_end', ph -> 'trial_end', 'billing_cycle_anchor', ph -> 'billing_cycle_anchor')),
    v_set || jsonb_build_object('items', v_next, 'duration', jsonb_build_object('interval', case p_to_interval when 'yearly' then 'year' else 'month' end, 'interval_count', 1))
      || case when p_anchor then jsonb_build_object('billing_cycle_anchor', 'phase_start') else '{}'::jsonb end);
end $$;

-- a downgrade's phases, from the phase Stripe gave when its schedule was made
create or replace function public.zella_extra_schedule_phases(c public.billing_plan_changes) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.subscriptions; po public.business_plans; v_from text;
begin
  select * into s from public.subscriptions where id = c.subscription_id;
  select * into po from public.business_plans where id = c.from_plan_id;
  select k.stripe_id into v_from from public.billing_stripe_links k where k.local_id = c.from_plan_id and k.local_kind = 'plan_price' and k.kind = 'price' and k.business_id = c.business_id
   order by (k.stripe_id = s.metadata ->> 'stripe_price') desc nulls last limit 1;
  -- zella_plan_change_on_effect: the change's own Price (a change before that file: its version's Price)
  return public.zella_schedule_phases(c.business_id, c.stripe_phase, v_from,
    coalesce(c.to_stripe_price, (select stripe_id from public.billing_stripe_links where local_id = c.to_plan_id and local_kind = 'plan_price')),
    po.billing_interval, coalesce(c.to_interval, po.billing_interval), false);
end $$;

-- a paid renewal's phases, from the phase Stripe gave when its schedule was made
create or replace function public.zella_renewal_schedule_phases(c public.renewal_checkouts) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.subscriptions;
begin
  select * into s from public.subscriptions where id = c.subscription_id;
  return public.zella_schedule_phases(c.business_id, c.stripe_phase,
    coalesce(s.metadata ->> 'stripe_price', (select k.stripe_id from public.billing_stripe_links k where k.kind = 'price' and k.local_kind = 'plan_price'
                                                and k.business_id = c.business_id and k.local_id = (public.zella_billing_plan_current(c.business_id)).id limit 1)),
    c.stripe_price, s.billing_interval, c.billing_interval, true);
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 3. the downgrade: its schedule, a refusal at either step, and the end of the schedule
-- ---------------------------------------------------------------------------------------------------------------
-- The owner's words when a switch to a smaller plan didn't happen. True only for a downgrade: nothing is charged for one.
create or replace function public.zella_plan_change_failed_notice(p_change_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare c public.billing_plan_changes; po public.business_plans;
begin
  select * into c from public.billing_plan_changes where id = p_change_id;
  select * into po from public.business_plans where id = c.from_plan_id;
  perform public.zella_notify_owners(c.business_id, 'plan_change_failed', 'Your plan didn''t change',
    'We couldn''t set up your switch to ' || initcap(coalesce(c.to_tier, 'the smaller plan')) || '. You''re still on ' || initcap(po.tier)
      || ' and nothing was charged. Please try again, or message us and we''ll help.', 'warning', 'settings');
end $$;

-- A downgrade that can't be scheduled (server only): p_reason in words for the team, p_outbox the refused command (or
-- null: we refused before sending). Not scheduled yet: failed at once, the schedule Stripe already made released, the owner
-- told. Already scheduled (an extra's release was refused): the release is asked for, and it fails only once Stripe
-- confirms, with the plan in force put back (zella_stripe_after_schedule_release). One urgent alert either way.
create or replace function public.zella_plan_change_schedule_failed(p_change_id uuid, p_reason text, p_outbox uuid default null) returns void
language plpgsql security definer set search_path = public as $$
declare c public.billing_plan_changes;
begin
  select * into c from public.billing_plan_changes where id = p_change_id for update;
  if c.id is null or c.status not in ('preparing', 'scheduled') then return; end if;
  update public.billing_plan_changes set status = case when status = 'preparing' then 'failed' else status end, failure_reason = left(p_reason, 300), updated_at = now() where id = c.id;
  if c.stripe_schedule_id is not null and c.release_error is null then
    perform public.zella_billing_outbox_add(c.business_id, 'schedule_release', 'release:' || c.id, 'POST',
      '/v1/subscription_schedules/' || c.stripe_schedule_id || '/release', '{}'::jsonb, 'plan_change', c.id);
  end if;
  perform public.zella_platform_alert('plan_change_schedule_failed', 'A switch to a smaller plan could not be set up at Stripe',
    left(p_reason, 300) || '. ' || case when c.stripe_schedule_id is null then 'Nothing changed at Stripe.' else 'Its schedule ' || c.stripe_schedule_id || ' is being released.' end
      || ' The business stays on its plan and nothing was charged. Check the subscription''s items in Stripe before it is tried again.',
    'urgent', c.business_id, 'plan_change_schedule_failed:' || c.id, jsonb_strip_nulls(jsonb_build_object('change_id', c.id, 'outbox_id', p_outbox)));
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (c.business_id, null, 'billing.plan_change_failed', 'billing_plan_change', c.id, jsonb_build_object('reason', left(p_reason, 300), 'was', c.status,
    'schedule_released', c.stripe_schedule_id is not null));
  if c.status = 'preparing' then perform public.zella_plan_change_failed_notice(c.id); end if;
end $$;

create or replace function public.zella_stripe_after_schedule(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare c public.billing_plan_changes; s public.subscriptions; v_phases jsonb;
begin
  select * into c from public.billing_plan_changes where id = r.local_id for update;
  -- CodeAnt on #811: cancelled while Stripe was making the schedule or setting its phases: no phases, no plan version;
  -- the schedule Stripe made is released (key release:<change id>), so it never switches the plan
  if c.status = 'cancelled' then
    if r.path = '/v1/subscription_schedules' then
      perform public.zella_stripe_link_add(r.stripe_id, 'schedule', r.business_id, (r.response ->> 'livemode')::boolean, 'plan_change', c.id, null);
      update public.billing_plan_changes set stripe_schedule_id = r.stripe_id, updated_at = now() where id = c.id returning * into c;
    end if;
    if c.stripe_schedule_id is not null then
      perform public.zella_billing_outbox_add(c.business_id, 'schedule_release', 'release:' || c.id, 'POST',
        '/v1/subscription_schedules/' || c.stripe_schedule_id || '/release', '{}'::jsonb, 'plan_change', c.id);
    end if;
    return;
  end if;
  if r.path = '/v1/subscription_schedules' then
    perform public.zella_stripe_link_add(r.stripe_id, 'schedule', r.business_id, (r.response ->> 'livemode')::boolean, 'plan_change', c.id, null);
    -- the current phase exactly as Stripe has it: both phases are built from it (zella_stripe_schedule_phases)
    update public.billing_plan_changes set stripe_schedule_id = r.stripe_id, stripe_phase = r.response #> '{phases,0}', updated_at = now() where id = c.id returning * into c;
    begin
      v_phases := public.zella_extra_schedule_phases(c);
    exception when raise_exception then
      if sqlerrm not like 'SCHEDULE_REFUSED:%' then raise; end if;
      perform public.zella_plan_change_schedule_failed(c.id, 'Not sent: ' || substr(sqlerrm, 19));
      return;
    end;
    perform public.zella_billing_outbox_add(c.business_id, 'schedule', 'downgrade:' || c.id || ':phases', 'POST', '/v1/subscription_schedules/' || r.stripe_id,
      jsonb_build_object('end_behavior', 'release', 'proration_behavior', 'none', 'phases', v_phases), 'plan_change', c.id);
  else
    update public.billing_plan_changes set status = 'scheduled', updated_at = now() where id = c.id and status = 'preparing';
    if found then
      select * into s from public.subscriptions where id = c.subscription_id;
      perform public.zella_plan_change_write_version(c.id, s.current_period_end);
      perform public.zella_notify_owners(c.business_id, 'plan_downgrade', 'Your plan changes at your next renewal', 'Your current plan stays until the end of this period.', 'info', 'settings');
      perform public.zella_plan_change_tell_team(c.id, 'scheduled');
    end if;
  end if;
end $$;

-- Stripe refused the schedule or its phases: undone, never left waiting. An unknown outcome is only held (the worker's alert).
create or replace function public.zella_stripe_failed_schedule(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.zella_stripe_refused(r) then return; end if;
  perform public.zella_plan_change_schedule_failed(r.local_id, case when r.path = '/v1/subscription_schedules' then 'Stripe refused to make the schedule (' else 'Stripe refused the schedule''s phases (' end
    || coalesce(r.response ->> 'code', r.response ->> 'type', 'no code') || ')', r.id);
end $$;

-- Stripe released the schedule: the downgrade is cancelled (or failed, when it was released because a step was refused) and
-- the old plan restored (when its version was written). Released after the lower plan already started: nothing is restored
-- by guesswork, a person is alerted.
create or replace function public.zella_stripe_after_schedule_release(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare c public.billing_plan_changes; nv public.business_plans;
begin
  update public.billing_plan_changes set status = case when failure_reason is null then 'cancelled' else 'failed' end, updated_at = now()
   where id = r.local_id and status = 'scheduled' returning * into c;
  if c.id is null then return; end if;
  select * into nv from public.business_plans where id = c.to_plan_id;
  if nv.id is not null and c.to_values is not null and nv.effective_from <= now() then
    perform public.zella_platform_alert('plan_change_restore_late', 'A cancelled downgrade had already started',
      'Stripe released the schedule after the smaller plan started. Check the plan Stripe bills against the plan in force.', 'warning',
      c.business_id, 'plan_change_restore_late:' || c.id, jsonb_build_object('change_id', c.id));
  else
    perform public.zella_plan_change_restore(c.id);
    if c.status = 'failed' then perform public.zella_plan_change_failed_notice(c.id); end if;
  end if;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 4. an extra released while a schedule waits: the phases again without it
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_extra_schedule_resend(x public.billing_extra_lines) returns void
language plpgsql security definer set search_path = public as $$
declare c public.billing_plan_changes; w public.renewal_checkouts; v_phases jsonb; v_sched text; v_for uuid;
begin
  select * into c from public.billing_plan_changes where subscription_id = x.subscription_id and status in ('preparing', 'scheduled') and stripe_schedule_id is not null
   order by created_at desc limit 1;
  if c.id is null then w := public.zella_renewal_schedule_waiting(x.business_id); end if;
  v_sched := coalesce(c.stripe_schedule_id, w.stripe_schedule_id); v_for := coalesce(c.id, w.id);
  if v_sched is null then return; end if;
  begin
    if c.id is not null then v_phases := public.zella_extra_schedule_phases(c); else v_phases := public.zella_renewal_schedule_phases(w); end if;
  exception when raise_exception then
    if sqlerrm not like 'SCHEDULE_REFUSED:%' then raise; end if;
    perform public.zella_platform_alert('billing_extra_schedule_failed', 'A released extra is still in a scheduled plan change',
      'Remove it by hand from the next phase of subscription schedule ' || v_sched || ' in Stripe, so it isn''t billed again. Not sent: ' || substr(sqlerrm, 19),
      'urgent', x.business_id, 'extra_schedule_failed:' || x.id, jsonb_build_object('line_id', x.id));
    return;
  end;
  perform public.zella_billing_outbox_add(x.business_id, 'extra_schedule', 'extra_schedule:' || x.id || ':' || v_for, 'POST', '/v1/subscription_schedules/' || v_sched,
    jsonb_build_object('end_behavior', 'release', 'proration_behavior', 'none', 'phases', v_phases), 'extra_line', x.id);
end $$;

-- Stripe refused it. A downgrade: undone together at Stripe and here, since its next phase would bill the extra again. A
-- paid renewal keeps its schedule (the plan change is paid for): a person takes the extra out by hand.
create or replace function public.zella_stripe_failed_extra_schedule(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare v_sched text := substring(r.path from '^/v1/subscription_schedules/([^/]+)$'); v_change uuid;
begin
  if not public.zella_stripe_refused(r) then return; end if;
  select id into v_change from public.billing_plan_changes where stripe_schedule_id = v_sched and business_id = r.business_id and status in ('preparing', 'scheduled') limit 1;
  if v_change is not null then
    perform public.zella_plan_change_schedule_failed(v_change, 'Stripe refused taking a released extra out of the schedule (' || coalesce(r.response ->> 'code', r.response ->> 'type', 'no code') || ')', r.id);
    return;
  end if;
  perform public.zella_platform_alert('billing_extra_schedule_failed', 'A released extra is still in a scheduled plan change',
    'Remove it from the next phase of subscription schedule ' || v_sched || ' by hand in Stripe, so it isn''t billed again.',
    'urgent', r.business_id, 'extra_schedule_failed:' || r.id, jsonb_build_object('line_id', r.local_id, 'outbox_id', r.id));
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 5. the renewal's schedule
-- ---------------------------------------------------------------------------------------------------------------
-- A paid renewal's plan change that didn't reach Stripe (server only): the renewal stays paid and is never reset; a schedule
-- already made is released, one urgent alert asks a person to finish it, and the owner is told it is paid and being fixed.
create or replace function public.zella_renewal_change_undo(p_checkout_id uuid, p_step text, p_reason text, p_outbox uuid default null) returns void
language plpgsql security definer set search_path = public as $$
declare c public.renewal_checkouts; s public.subscriptions;
begin
  select * into c from public.renewal_checkouts where id = p_checkout_id for update;
  if c.id is null or c.change_status <> 'pending' then return; end if;
  update public.renewal_checkouts set change_status = 'failed' where id = c.id;
  select * into s from public.subscriptions where id = c.subscription_id;
  if c.stripe_schedule_id is not null then
    perform public.zella_billing_outbox_add(c.business_id, 'renewal_release', 'renewal-release:' || c.id, 'POST',
      '/v1/subscription_schedules/' || c.stripe_schedule_id || '/release', '{}'::jsonb, 'renewal', c.id);
  end if;
  perform public.zella_platform_alert('renewal_plan_change_failed', 'A renewal''s plan change didn''t reach Stripe',
    'The owner PAID for another plan in the renewal checkout, but the subscription was not moved to it (' || p_step || ': ' || left(p_reason, 200) || ').'
      || case when c.stripe_schedule_id is not null then ' Its schedule ' || c.stripe_schedule_id || ' is being released.' else '' end
      || ' Move the subscription in Stripe by hand before its next invoice.',
    'urgent', c.business_id, 'renewal_change:' || c.id, jsonb_strip_nulls(jsonb_build_object('checkout_id', c.id, 'step', p_step, 'outbox_id', p_outbox)));
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (c.business_id, null, 'billing.renewal_change_failed', 'renewal_checkout', c.id, jsonb_build_object('step', p_step, 'reason', left(p_reason, 300),
    'schedule_released', c.stripe_schedule_id is not null));
  perform public.zella_notify_owners(c.business_id, 'renewal_switch_failed', 'Your renewal is paid, your plan switch needs our help',
    'Your payment went through and your service is on. We couldn''t finish switching you to ' || initcap(c.tier)
      || case when s.billing_interval is distinct from c.billing_interval then ', billed ' || c.billing_interval else '' end
      || ', so our team is fixing it. You don''t need to do anything or pay again.', 'warning', 'settings');
end $$;

-- a refused step of the change (price, schedule, phases or switch); an unknown outcome is only held
create or replace function public.zella_renewal_change_failed(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.zella_stripe_refused(r) then return; end if;
  perform public.zella_renewal_change_undo(r.local_id, r.kind, 'Stripe refused it, ' || coalesce(r.response ->> 'code', r.response ->> 'type', 'no code'), r.id);
end $$;

-- the schedule is made: both phases from Stripe's own first phase (zella_schedule_phases), the next one with the new Price
-- for one period of its own interval, its billing cycle anchored at the phase's start so the renewal starts and is
-- invoiced a new period then; the schedule then lets the subscription go on by itself; no proration
create or replace function public.zella_stripe_after_renewal_schedule(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare c public.renewal_checkouts; v_phases jsonb;
begin
  select * into c from public.renewal_checkouts where id = r.local_id for update;
  if c.id is null or c.change_status <> 'pending' then return; end if;
  if coalesce(r.stripe_id, '') !~ '^sub_sched_[A-Za-z0-9_]{1,240}$' then raise exception 'BINDING: the subscription schedule answer is not what was asked'; end if;
  update public.renewal_checkouts set stripe_schedule_id = r.stripe_id, stripe_phase = r.response #> '{phases,0}' where id = c.id returning * into c;
  begin
    v_phases := public.zella_renewal_schedule_phases(c);
  exception when raise_exception then
    if sqlerrm not like 'SCHEDULE_REFUSED:%' then raise; end if;
    perform public.zella_renewal_change_undo(c.id, r.kind, 'not sent, ' || substr(sqlerrm, 19));
    return;
  end;
  perform public.zella_billing_outbox_add(r.business_id, 'renewal_phases', 'renewal-phases:' || c.id, 'POST', '/v1/subscription_schedules/' || r.stripe_id,
    jsonb_build_object('end_behavior', 'release', 'proration_behavior', 'none', 'phases', v_phases, 'metadata', jsonb_build_object('renewal_checkout_id', c.id)), 'renewal', c.id);
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 6. the renewal checkout's choices with everything Stripe bills: null for another interval while anything is billed
--    beside the plan (its Price can't be carried over)
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_renewal_choice_with(w jsonb, cur jsonb, u jsonb, p_tier text, p_interval text, p_price bigint, p_other bigint) returns jsonb
language sql stable security definer set search_path = public as $$
  select case when p_other > 0 and cur ->> 'interval' is distinct from p_interval then null
              else x || jsonb_build_object('total_minor', (x ->> 'total_minor')::bigint + p_other) end
    from (select public.zella_renewal_choice(w, cur, u, p_tier, p_interval, p_price) x) t;
$$;

-- ---------------------------------------------------------------------------------------------------------------
-- 7. exact edits of the longer functions: each text must be there exactly once
-- ---------------------------------------------------------------------------------------------------------------
create or replace function pg_temp.zella_patch(p_sig text, p_from text, variadic p_edits text[]) returns void
language plpgsql as $$
declare d text := pg_get_functiondef(p_sig::regprocedure); n int := 1;
begin
  if md5(d) <> p_from then return; end if;   -- this file's version already (the guard above accepted nothing else)
  while n < array_length(p_edits, 1) loop
    if (length(d) - length(replace(d, p_edits[n], ''))) / length(p_edits[n]) <> 1 then
      raise exception 'VERSION_MISMATCH: % does not have the expected text once (edit %)', p_sig, (n + 1) / 2;
    end if;
    d := replace(d, p_edits[n], p_edits[n + 1]); n := n + 2;
  end loop;
  execute d;
end $$;

-- one alert for one refused command: a handler that raised its own (naming the command) is enough
select pg_temp.zella_patch('public.zella_billing_outbox_result(uuid,boolean,text,jsonb,text,boolean,boolean,integer)', '1adcdd5ce49c09f26854121a5561c71f',
  $a$  perform public.zella_platform_alert('billing_outbox_held', case when p_conflict$a$,
  $b$  if exists (select 1 from public.platform_alerts a where a.business_id = r.business_id and a.status <> 'resolved' and a.meta ->> 'outbox_id' = r.id::text) then return 'held'; end if;
  perform public.zella_platform_alert('billing_outbox_held', case when p_conflict$b$);

select pg_temp.zella_patch('public.zella_extra_line_end(uuid,text)', '29f33d6cc100414429503af11ba3072d',
  $a$  if c.id is not null then
    perform public.zella_billing_outbox_add(x.business_id, 'extra_schedule', 'extra_schedule:' || x.id || ':' || c.id, 'POST', '/v1/subscription_schedules/' || c.stripe_schedule_id,
      jsonb_build_object('end_behavior', 'release', 'proration_behavior', 'none', 'phases', public.zella_extra_schedule_phases(c)), 'extra_line', x.id);
  end if;
$a$,
  $b$  -- (zella_stripe_schedule_phases: a renewal's waiting schedule too, from the phase Stripe gave)
  perform public.zella_extra_schedule_resend(x);
$b$);

-- nothing else changes the items while a renewal's schedule waits
select pg_temp.zella_patch('public.zella_extra_line_begin(uuid)', '3fbf1b0438b2f4b34453d211c676b8b8',
  $a$    raise exception 'PLAN_CHANGE_OPEN';
  end if;
$a$,
  $b$    raise exception 'PLAN_CHANGE_OPEN';
  end if;
  -- a paid renewal's plan change waits in a schedule whose next phase would drop this extra
  if (public.zella_renewal_schedule_waiting(x.business_id)).id is not null then raise exception 'PLAN_CHANGE_OPEN'; end if;
$b$);
select pg_temp.zella_patch('public.zella_owner_extra_line_confirm(uuid,uuid,bigint)', '9bd772d2e29d395e956b450bbfdfacd0',
  $a$then raise exception 'PLAN_CHANGE_OPEN'; end if;
$a$,
  $b$then raise exception 'PLAN_CHANGE_OPEN'; end if;
  if (public.zella_renewal_schedule_waiting(x.business_id)).id is not null then raise exception 'PLAN_CHANGE_OPEN'; end if;
$b$);
select pg_temp.zella_patch('public.zella_plan_change_begin(uuid,text,text,text,uuid)', '21a11af44806c6f33327e7ed3cf9293a',
  $a$status in ('preparing', 'previewed', 'confirmed')) then raise exception 'CHANGE_OPEN'; end if;
$a$,
  $b$status in ('preparing', 'previewed', 'confirmed')) then raise exception 'CHANGE_OPEN'; end if;
  -- a paid renewal's plan change waits in a schedule: Stripe refuses a second one, and its next phase would undo an upgrade
  if (public.zella_renewal_schedule_waiting(p_business_id)).id is not null then raise exception 'CHANGE_OPEN'; end if;
$b$);

-- the smaller plan has started: its schedule did its work and is released
select pg_temp.zella_patch('public.zella_stripe_on_customer_subscription_updated(billing_events,jsonb)', 'f3cc69be3959cba672e57684a2108ff6',
  $a$         = coalesce(v_plan #>> '{price,id}', v_plan ->> 'price');
$a$,
  $b$         = coalesce(v_plan #>> '{price,id}', v_plan ->> 'price');
  -- the schedule did its work: released (once, its own key), or Stripe would refuse cancelling and any other schedule
  -- until its last phase ends (zella_stripe_schedule_phases)
  perform public.zella_billing_outbox_add(c.business_id, 'schedule_done', 'schedule-done:' || c.id, 'POST',
      '/v1/subscription_schedules/' || c.stripe_schedule_id || '/release', '{}'::jsonb, 'plan_change', c.id)
     from public.billing_plan_changes c where c.subscription_id = s.id and c.status = 'applied' and c.direction = 'down' and c.stripe_schedule_id is not null and c.stripe_phase is not null;
$b$);

-- the monthly bill: a sign-up add-on's line is ours at its amount, never more units than sold
select pg_temp.zella_patch('public.zella_stripe_bind_lines(jsonb,uuid)', 'aae29e690f5469f1118b9f83cbe47495',
  $a$      else
        if l.stripe_id is null or l.business_id <> p_business_id or l.local_kind is distinct from 'plan_price'$a$,
  $b$      elsif l.local_kind = 'plan_addon_price' then
        v_units := v_units || jsonb_build_object(v_price, coalesce((v_units ->> v_price)::bigint, 0) + coalesce((x ->> 'quantity')::bigint, 1));
        if l.business_id <> p_business_id or (x ->> 'amount')::bigint is distinct from l.expected_amount_minor * coalesce((x ->> 'quantity')::bigint, 1)
           or (v_units ->> v_price)::bigint > coalesce((select a.quantity from public.billing_checkout_plan_addons a where a.id = l.local_id and a.business_id = p_business_id), 0) then
          raise exception 'BINDING: add-on price % is not ours at this amount and quantity', v_price;
        end if;
      else
        if l.stripe_id is null or l.business_id <> p_business_id or l.local_kind is distinct from 'plan_price'$b$);

-- a renewal plan change's invoice: the add-ons and extras Stripe bills with the plan are ours too
select pg_temp.zella_patch('public.zella_renewal_change_invoice(jsonb,jsonb)', 'bc32f89b97d00cfbb92e5ec2aef1929e',
  $a$v_new boolean;
$a$, $b$v_new boolean; k public.billing_stripe_links; v_other bigint := 0;
$b$,
  $a$    if v_price is null or (v_price <> c.stripe_price and not exists (select 1 from public.billing_stripe_links k
         where k.stripe_id = v_price and k.kind = 'price' and k.business_id = v_biz and k.local_kind = 'plan_price')) then
      raise exception 'BINDING: renewal plan change invoice % has a line that is not the new or the old plan Price', o ->> 'id';
    end if;$a$,
  $b$    select * into k from public.billing_stripe_links l where l.stripe_id = v_price and l.kind = 'price' and l.business_id = v_biz;
    if v_price is null or (v_price <> c.stripe_price and coalesce(k.local_kind, '') not in ('plan_price', 'plan_addon_price', 'extra_location_price', 'extra_phone_number_price')) then
      raise exception 'BINDING: renewal plan change invoice % has a line that is not the new or the old plan Price, an add-on or an extra', o ->> 'id';
    end if;
    -- at the renewal date an add-on or extra is billed whole, at its own Price (a switch at once has parts of periods)
    if v_price <> c.stripe_price and k.local_kind <> 'plan_price' and jsonb_typeof(x -> 'amount') = 'number' then
      if c.change_when = 'renewal' and (x ->> 'amount')::bigint is distinct from k.expected_amount_minor * coalesce((x ->> 'quantity')::bigint, 1) then
        raise exception 'BINDING: renewal plan change invoice % has an add-on or extra at another amount', o ->> 'id';
      end if;
      v_other := v_other + (x ->> 'amount')::bigint;
    end if;$b$,
  $a$    v_expect := c.plan_amount_minor - c.prorate_minor;$a$, $b$    v_expect := c.plan_amount_minor + c.other_minor - c.prorate_minor;$b$,
  $a$  elsif v_total <> c.plan_amount_minor then
    raise exception 'BINDING: renewal plan change invoice % is % but the plan paid for is %', o ->> 'id', v_total, c.plan_amount_minor;$a$,
  $b$  -- never more beside the plan than was paid for; less when one was released since (its credit stays on the balance)
  elsif v_total <> c.plan_amount_minor + v_other or v_other > c.other_minor or v_other < 0 then
    raise exception 'BINDING: renewal plan change invoice % is % but the plan paid for is % with % beside it', o ->> 'id', v_total, c.plan_amount_minor, c.other_minor;$b$,
  $a$ where id = c.id and change_status = 'pending';
$a$, $b$ where id = c.id and change_status = 'pending';
  -- the schedule did its work: released, or Stripe would refuse cancelling and any other schedule for the next month
  if c.change_when = 'renewal' and c.stripe_schedule_id is not null then
    perform public.zella_billing_outbox_add(v_biz, 'schedule_done', 'schedule-done:' || c.id, 'POST',
      '/v1/subscription_schedules/' || c.stripe_schedule_id || '/release', '{}'::jsonb, 'renewal', c.id);
  end if;
$b$);

-- the renewal checkout: what it shows
select pg_temp.zella_patch('public.zella_owner_renewal_checkout(uuid)', '7962d19e8a88d9dc568043b984cec771',
  $a$v_ref timestamptz;
begin
  perform public.zella_onboarding_authorize(p_business_id, false, false);   -- the business's active owner only (TEN-9, D-271)
$a$, $b$v_ref timestamptz; v_items jsonb; v_other bigint;
begin
  perform public.zella_onboarding_authorize(p_business_id, false, false);   -- the business's active owner only (TEN-9, D-271)
  -- the add-ons and extras Stripe bills with the plan: in every total, and never offered a second time
  v_items := public.zella_renewal_stripe_items(p_business_id); v_other := public.zella_renewal_other_minor(p_business_id);
$b$,
  $a$filter (where a.addon_code is not null)$a$, $b$filter (where a.addon_code is not null and not v_items @> jsonb_build_array(jsonb_build_object('code', a.addon_code)))$b$,
  $a$(select coalesce(jsonb_object_agg(i.iv, public.zella_renewal_choice(w, cur, u, p ->> 'tier', i.iv, (p ->> (i.iv || '_minor'))::bigint)), '{}'::jsonb)$a$,
  $b$(select coalesce(jsonb_strip_nulls(jsonb_object_agg(i.iv, public.zella_renewal_choice_with(w, cur, u, p ->> 'tier', i.iv, (p ->> (i.iv || '_minor'))::bigint, v_other))), '{}'::jsonb)$b$,
  $a$      join public.pricing_addons ad on ad.catalog_version = ba.catalog_version and ad.addon_code = ba.addon_code;$a$,
  $b$      join public.pricing_addons ad on ad.catalog_version = ba.catalog_version and ad.addon_code = ba.addon_code
     where not v_items @> jsonb_build_array(jsonb_build_object('code', ba.addon_code, 'source', 'signup'));   -- Stripe bills it: not a second row$b$,
  $a$'addons_for_sale', true$a$, $b$'other_items', (select coalesce(jsonb_agg(i - 'price'), '[]'::jsonb) from jsonb_array_elements(v_items) i), 'addons_for_sale', true$b$);

-- the unused days' value: the plan's and theirs (Stripe credits both when a new period starts at once)
select pg_temp.zella_patch('public.zella_renewal_unused(uuid)', '3d88aa9e2023823206c838dd54a13365',
  $a$v_days int;
$a$, $b$v_days int; v_all bigint;
$b$,
  $a$  v_days := ceil($a$, $b$  v_all := cv.price_cents + public.zella_renewal_other_minor(p_business_id);
  v_days := ceil($b$,
  $a$least(cv.price_cents, round(cv.price_cents * extract($a$, $b$least(v_all, round(v_all * extract($b$);

select pg_temp.zella_patch('public.zella_renewal_upgrade_need(uuid,text,text)', '4e6cdade2481cf408449f443a9ff53ac',
  $a$v_plan bigint;
begin$a$, $b$v_plan bigint; v_other bigint;
begin$b$,
  $a$  v_plan := public.zella_renewal_price(p_business_id, p_tier, p_interval);
$a$, $b$  v_other := public.zella_renewal_other_minor(p_business_id);
  if v_other > 0 and cur ->> 'interval' is distinct from p_interval then return null; end if;   -- not offered (EXTRAS_KEEP_INTERVAL)
  v_plan := public.zella_renewal_price(p_business_id, p_tier, p_interval);
$b$,
  $a$'plan_minor', v_plan,$a$, $b$'plan_minor', v_plan, 'other_minor', v_other,$b$);

select pg_temp.zella_patch('public.zella_renewal_quote_record(uuid,text,text,bigint,boolean)', '6c3bdaf2d5d8f7242c99e59cf3676cac',
  $a$q public.renewal_upgrade_quotes;
begin$a$, $b$q public.renewal_upgrade_quotes; v_other bigint;
begin$b$,
  $a$  v_est := (n ->> 'estimate_credit_minor')::bigint;
$a$, $b$  v_est := (n ->> 'estimate_credit_minor')::bigint;
  v_other := (n ->> 'other_minor')::bigint;   -- Stripe's total bills these again too
$b$,
  $a$p_total_minor > v_plan or$a$, $b$p_total_minor > v_plan + v_other or$b$,
  $a$  v_credit := v_plan - p_total_minor;$a$, $b$  v_credit := v_plan + v_other - p_total_minor;$b$,
  $a$estimate_credit_minor, livemode, quoted_at)
$a$, $b$estimate_credit_minor, livemode, quoted_at, other_minor)
$b$,
  $a$p_livemode, now())
$a$, $b$p_livemode, now(), v_other)
$b$,
  $a$livemode = excluded.livemode, quoted_at$a$, $b$livemode = excluded.livemode, other_minor = excluded.other_minor, quoted_at$b$);

-- the start: the same total, and nothing Stripe would refuse or undo is ever paid for
select pg_temp.zella_patch('public.zella_owner_renewal_checkout_start(uuid,text,text,jsonb,text,text)', 'b04f0fa1a4f03ef51e8fd1ecbfc233f7',
  $a$v_name text;
begin$a$, $b$v_name text; v_items jsonb; v_other bigint;
begin$b$,
  $a$  cur := public.zella_renewal_current(p_business_id);
$a$, $b$  -- a plan change under way at Stripe would collide with this renewal: refused before anything is charged
  if exists (select 1 from public.billing_plan_changes pc where pc.subscription_id = s.id and pc.status in ('preparing', 'confirmed', 'scheduled')) then raise exception 'PLAN_CHANGE_OPEN'; end if;
  v_items := public.zella_renewal_stripe_items(p_business_id); v_other := public.zella_renewal_other_minor(p_business_id);
  cur := public.zella_renewal_current(p_business_id);
$b$,
  $a$cur ->> 'tier' = 'custom') then raise exception 'NOT_OFFERED'; end if;
$a$, $b$cur ->> 'tier' = 'custom') then raise exception 'NOT_OFFERED'; end if;
  -- the add-ons and extras billed with the plan have its interval: they can't move to another one
  if v_other > 0 and cur ->> 'interval' is distinct from p_interval then raise exception 'EXTRAS_KEEP_INTERVAL'; end if;
$b$,
  $a$and q.plan_minor = v_plan
$a$, $b$and q.plan_minor = v_plan and q.other_minor = v_other
$b$,
  $a$or x.n > 1 then raise exception 'INVALID_INPUT'; end if;
$a$, $b$or x.n > 1 then raise exception 'INVALID_INPUT'; end if;
    -- Stripe bills it already: never sold again; a running record of ours beside extras bought one by one is another one
    if v_items @> jsonb_build_array(jsonb_build_object('code', x.code, 'source', 'signup'))
       or (v_items @> jsonb_build_array(jsonb_build_object('code', x.code))
           and not exists (select 1 from public.zella_renewal_running_addons(p_business_id, v_ref) z where z.addon_code = x.code)) then
      raise exception 'ADDON_ACTIVE';
    end if;
$b$,
  $a$a where a ->> 'code' = z.addon_code);
$a$, $b$a where a ->> 'code' = z.addon_code)
     -- not one Stripe bills since sign-up: it isn't on the page's list, so leaving it out never means stop it
     and not v_items @> jsonb_build_array(jsonb_build_object('code', z.addon_code, 'source', 'signup'));
$b$,
  $a$  v_amount := v_plan - v_unused + v_addons;$a$, $b$  v_amount := v_plan + v_other - v_unused + v_addons;$b$,
  $a$and r.prorate_minor = v_unused
$a$, $b$and r.prorate_minor = v_unused and r.other_items = v_items
$b$,
  $a$consent_sha256, created_by)
  values (p_business_id, s.id,$a$, $b$consent_sha256, created_by, other_items, other_minor)
  values (p_business_id, s.id,$b$,
  $a$p_idempotency_key, p_consent_hash, auth.uid())
  returning * into r;$a$, $b$p_idempotency_key, p_consent_hash, auth.uid(), v_items, v_other)
  returning * into r;$b$);

-- paid: the credit is Stripe's whole renewal invoice, and the switch's invoice is checked against the same
select pg_temp.zella_patch('public.zella_billing_renewal_paid(billing_events,jsonb,billing_stripe_links)', '144c8f1a5e86d8ad2c50575ca62a527d',
  $a$-- (the plan's part only: add-ons are ours, never on Stripe's renewal invoice)$a$,
  $b$-- (the plan and what Stripe bills beside it, other_minor; r.addons are ours, never on Stripe's renewal invoice)$b$,
  $a$-(r.plan_amount_minor - r.prorate_minor)$a$, $b$-(r.plan_amount_minor + r.other_minor - r.prorate_minor)$b$);
select pg_temp.zella_patch('public.zella_stripe_after_renewal_switch(billing_outbox)', '32548afa02bc4a805a8567a9359cd556',
  $a$(c.plan_amount_minor - c.prorate_minor)$a$, $b$(c.plan_amount_minor + c.other_minor - c.prorate_minor)$b$);
drop function pg_temp.zella_patch(text, text, text[]);

-- ---------------------------------------------------------------------------------------------------------------
-- 8. rights: every new part is server only; the replaced functions keep theirs
-- ---------------------------------------------------------------------------------------------------------------
do $$ declare f text; begin
  foreach f in array array['zella_renewal_stripe_items(uuid)', 'zella_renewal_other_minor(uuid)', 'zella_renewal_schedule_waiting(uuid)', 'zella_stripe_refused(billing_outbox)',
    'zella_schedule_discounts(jsonb)', 'zella_schedule_tax_rates(jsonb)', 'zella_schedule_phases(uuid,jsonb,text,text,text,text,boolean)', 'zella_renewal_schedule_phases(renewal_checkouts)',
    'zella_plan_change_failed_notice(uuid)', 'zella_plan_change_schedule_failed(uuid,text,uuid)', 'zella_stripe_failed_schedule(billing_outbox)', 'zella_extra_schedule_resend(billing_extra_lines)',
    'zella_renewal_change_undo(uuid,text,text,uuid)', 'zella_renewal_choice_with(jsonb,jsonb,jsonb,text,text,bigint,bigint)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
end $$;

-- this file's versions, checked after they are made (a partial apply never commits)
do $$
declare s text;
  mine constant jsonb := '{
    "public.zella_extra_schedule_phases(billing_plan_changes)": "9bc97db7f1f89eaa4c1608732bb59f96",
    "public.zella_stripe_after_schedule(billing_outbox)": "93af379029a54dee7fe41b55873aa917",
    "public.zella_extra_line_end(uuid,text)": "e8216c55a1be6819f65e0ee5b2240368",
    "public.zella_stripe_failed_extra_schedule(billing_outbox)": "f674ff53d312854f13e9c366712c425a",
    "public.zella_stripe_after_schedule_release(billing_outbox)": "637c3441d7fa1f5bfb5ab2e7673915a6",
    "public.zella_stripe_on_customer_subscription_updated(billing_events,jsonb)": "862950b5848204451a4823a0bee162ce",
    "public.zella_stripe_after_renewal_schedule(billing_outbox)": "9272579e57b168ca24bbfc5248e1a739",
    "public.zella_renewal_change_failed(billing_outbox)": "44fa179242e531f82f13433c4b21f104",
    "public.zella_renewal_change_invoice(jsonb,jsonb)": "1d1236140575f84bff6671bceb210113",
    "public.zella_stripe_bind_lines(jsonb,uuid)": "35a7b46334f3b9c0cd6bbc20e030e8de",
    "public.zella_extra_line_begin(uuid)": "671dd9551536b2cfa60a37e1776df723",
    "public.zella_owner_extra_line_confirm(uuid,uuid,bigint)": "247413b9ef1d34d9a8b261e0f2ec0644",
    "public.zella_plan_change_begin(uuid,text,text,text,uuid)": "8af93a8b3195e5c4e5a018bd1e39d294",
    "public.zella_owner_renewal_checkout(uuid)": "2fa09eb04e064ce603d39322674ef47b",
    "public.zella_owner_renewal_checkout_start(uuid,text,text,jsonb,text,text)": "ec3be66657f9d7381fd353409ef283f9",
    "public.zella_billing_renewal_paid(billing_events,jsonb,billing_stripe_links)": "6fc892e4238e92710977b16e5684b42e",
    "public.zella_renewal_upgrade_need(uuid,text,text)": "7e159244f6343c805bc516cf88022468",
    "public.zella_renewal_quote_record(uuid,text,text,bigint,boolean)": "28293a45ab0ea5e175a90bf3e04ca2ae",
    "public.zella_stripe_after_renewal_switch(billing_outbox)": "36fbc4ad4cc883799662dabb6053bf92",
    "public.zella_renewal_unused(uuid)": "fc682f2e620df683cf2dc85e7208d77e",
    "public.zella_billing_outbox_result(uuid,boolean,text,jsonb,text,boolean,boolean,integer)": "e85fc90ac99b0466468f90908edf0015",
    "public.zella_renewal_stripe_items(uuid)": "c795c205e006fb53c7e627d8b9493e45",
    "public.zella_renewal_other_minor(uuid)": "c1f1f148edc71328faab301a473082c1",
    "public.zella_renewal_schedule_waiting(uuid)": "1ddad5ebcda133ac33a5eb83eb1cb1fc",
    "public.zella_stripe_refused(billing_outbox)": "c6b1be0804b00e2c2828a12ae553e11f",
    "public.zella_schedule_discounts(jsonb)": "0ec2fe9adc126963e0dac97a8c62800a",
    "public.zella_schedule_tax_rates(jsonb)": "3e35f33454691e4cdc6d4fcace4037f9",
    "public.zella_schedule_phases(uuid,jsonb,text,text,text,text,boolean)": "ef61a82f0a0a8512828e2bf8f951245d",
    "public.zella_renewal_schedule_phases(renewal_checkouts)": "15e535c75f0128a4637bb426df24c905",
    "public.zella_plan_change_failed_notice(uuid)": "bfe0046c0f2b95dfb0c024a9136173c3",
    "public.zella_plan_change_schedule_failed(uuid,text,uuid)": "2d27e564753261ec1dfdc721798a3721",
    "public.zella_stripe_failed_schedule(billing_outbox)": "edd928bf9e15d156bdd42b674dd909c5",
    "public.zella_extra_schedule_resend(billing_extra_lines)": "491320c2cac898951b4b416414e59e72",
    "public.zella_renewal_change_undo(uuid,text,text,uuid)": "2912d7f2a80eca1a58ccf0bc0d8c6501",
    "public.zella_renewal_choice_with(jsonb,jsonb,jsonb,text,text,bigint,bigint)": "f0b6ea93d50fbd5f3b54bbd1385884a8"
  }';
begin
  for s in select jsonb_object_keys(mine) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> mine ->> s then raise exception 'PATCH_FAILED: % (md5 %)', s, md5(pg_get_functiondef(s::regprocedure)); end if;
  end loop;
end $$;
commit;
