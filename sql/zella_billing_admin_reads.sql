-- Zella Voice: the billing screens' server reads (claude/billing-screens showed them as "Not built yet").
-- Purpose:
--   1. zella_admin_business_billing(business): one business's billing for Zella Voice admins: the plan (tier, version,
--      monthly price, the price Stripe bills), the extra lines grouped by kind and price (quantity, unit price, line
--      total, how many end at the period end), the monthly total (plan + active extras, integer cents), the saved card
--      (brand and last 4 only, NN-9) and every paid extra request with its state: requested (waiting for the owner or
--      the partner), waiting_for_confirm (the business owner), waiting_for_payment, failed (with its reason code),
--      added, expired (not paid in 7 days, nothing added), declined, cancelled, dry_run; can_decide says whether the
--      person reading may approve it (the owner or the partner, AA1, never their own request).
--   2. zella_admin_billing_payments(business or null, state or null, limit, offset): the Payments list: invoices with
--      their lines, plus paid extras waiting for payment and those expired with nothing added; filterable by state,
--      newest first (ties broken by kind and id, so pages never repeat or skip a row), paginated (SCL-1, at most 200 a
--      page), with the total.
--   3. zella_owner_billing_card(business): the business owner's own card for the confirm card ("Visa ending 4242", or
--      "No card on file"); the business owner only (TEN-9).
-- Who: admins with billing.view and a two step sign in, and the owner and the partner (they decide extras); nobody
-- else. Reads only: nothing is written, sent or charged.
-- Dependencies: sql/zella_location_number_billing.sql and sql/zella_billing_email_fixes.sql (built, not applied).
-- Version guard (DB-3): the new functions absent or this file's. Safe to run twice. Verify: tests/billing_admin_reads/run.sh.
-- Rollback: sql/rollback/zella_billing_admin_reads_rollback.sql (exact). Needs the owner's approval (NN-4).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text;
  owned constant jsonb := '{
    "public.zella_admin_billing_payments(uuid,text,integer,integer)": "0f41e0aa81016474f21a4930fce99b35",
    "public.zella_admin_billing_reader()": "d28481a22e9f2b9ce3660b6b001c01a9",
    "public.zella_admin_business_billing(uuid)": "194614ee9eacc2f3c4a429e4054efc33",
    "public.zella_extra_line_state(billing_extra_lines)": "90e9e5b7feddb8a33679677a839e032d",
    "public.zella_owner_billing_card(uuid)": "76e9051bab11e04393e2060c7c20eec2"
  }';
begin
  if to_regprocedure('public.zella_billing_card(uuid)') is null or to_regclass('public.billing_extra_lines') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_location_number_billing.sql and sql/zella_billing_email_fixes.sql first';
  end if;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: % is not the version this file makes', s;
    end if;
  end loop;
end $$;

-- who may read billing across businesses: billing.view with a two step sign in, or the owner or the partner
create or replace function public.zella_admin_billing_reader() returns boolean
language sql stable security definer set search_path = public as $$
  select auth.uid() is not null and public.zella_mfa_satisfied()
     and (public.zella_admin_can('billing.view') or public.zella_platform_is_approver(auth.uid()));
$$;

-- one line's state in words-ready codes (one place for the admin view and the Payments list)
create or replace function public.zella_extra_line_state(x public.billing_extra_lines) returns text
language sql stable security definer set search_path = public as $$
  select case x.status
    when 'requested' then 'requested'
    when 'previewed' then case when x.preview_expires_at > now() then 'waiting_for_confirm' else 'waiting_for_payment' end
    when 'approved' then 'waiting_for_payment' when 'preparing' then 'waiting_for_payment' when 'confirmed' then 'waiting_for_payment'
    when 'cancelling' then 'cancelled'
    when 'payment_failed' then 'failed'
    when 'active' then 'added' when 'ending' then 'added' when 'ended' then 'added'
    when 'rejected' then 'declined'
    when 'cancelled' then case when x.failure_code in ('NOT_PAID', 'LATE_PAYMENT_REFUNDED') then 'expired' else 'cancelled' end
    else x.status end;
$$;

create or replace function public.zella_admin_business_billing(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare pl public.business_plans; v_stripe bigint; v_extras bigint; v_me uuid := auth.uid(); v_approver boolean;
begin
  if not public.zella_admin_billing_reader() then raise exception 'NOT_ALLOWED'; end if;
  if not exists (select 1 from public.businesses where id = p_business_id) then raise exception 'NOT_FOUND'; end if;
  v_approver := public.zella_platform_is_approver(v_me);
  pl := public.zella_billing_plan_current(p_business_id);
  select k.expected_amount_minor into v_stripe from public.subscriptions s
    join public.billing_stripe_links k on k.stripe_id = s.metadata ->> 'stripe_price' and k.kind = 'price' and k.business_id = p_business_id
   where s.business_id = p_business_id and s.provider = 'stripe';
  select coalesce(sum(price_cents), 0) into v_extras from public.billing_extra_lines where business_id = p_business_id and status = 'active';
  return jsonb_build_object('business_id', p_business_id, 'currency', 'USD',
    'plan', case when pl.id is not null then jsonb_build_object('tier', pl.tier, 'version', pl.version, 'interval', pl.billing_interval,
                                                                'price_minor', pl.price_cents, 'stripe_price_minor', v_stripe) end,
    'lines', coalesce((select jsonb_agg(jsonb_build_object('kind', kind, 'label', case kind when 'extra_location' then 'Extra location' else 'Extra number' end,
        'unit_price_minor', price_cents, 'quantity', n, 'ending', e, 'line_total_minor', price_cents * (n - e)) order by kind, price_cents)
      from (select kind, price_cents, count(*) n, count(*) filter (where status = 'ending') e from public.billing_extra_lines
             where business_id = p_business_id and status in ('active', 'ending') group by kind, price_cents) g), '[]'::jsonb),
    'monthly_total_minor', coalesce(v_stripe, pl.price_cents) + v_extras,
    'card', public.zella_billing_card(p_business_id),
    'requests', coalesce((select jsonb_agg(r order by r ->> 'requested_at' desc) from (
        -- paid locations still asked for (no line yet), or decided before a line existed
        select jsonb_build_object('kind', 'extra_location', 'request_id', q.id, 'line_id', null, 'what', 'Extra location: ' || q.name,
          'state', case q.status when 'requested' then case when q.expires_at > now() then 'requested' else 'expired' end
                                 when 'rejected' then 'declined' when 'expired' then 'expired' when 'cancelled' then 'cancelled' else 'added' end,
          'reason_code', null, 'price_minor', q.price_cents, 'requested_as', q.requested_as, 'requested_at', q.created_at,
          'can_decide', v_approver and q.status = 'requested' and q.expires_at > now() and q.requested_by <> v_me) r
          from public.location_requests q
         where q.business_id = p_business_id and not exists (select 1 from public.billing_extra_lines x where x.request_id = q.id)
        union all
        select jsonb_build_object('kind', x.kind, 'request_id', x.request_id, 'line_id', x.id, 'what', public.zella_extra_line_label(x),
          'state', public.zella_extra_line_state(x), 'reason_code', x.failure_code, 'price_minor', x.price_cents,
          'amount_today_minor', x.preview_total_minor, 'pay_by', x.pay_by, 'ends_at', x.ends_at, 'requested_as', x.requested_as, 'requested_at', x.created_at,
          'can_decide', v_approver and x.status = 'requested' and x.requested_by <> v_me)
          from public.billing_extra_lines x where x.business_id = p_business_id) s), '[]'::jsonb));
end $$;

create or replace function public.zella_admin_billing_payments(p_business_id uuid default null, p_state text default null, p_limit integer default 50,
                                                               p_offset integer default 0) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_limit integer := greatest(1, least(coalesce(p_limit, 50), 200)); v_offset integer := greatest(0, coalesce(p_offset, 0));
begin
  if not public.zella_admin_billing_reader() then raise exception 'NOT_ALLOWED'; end if;
  if p_state is not null and p_state not in ('draft', 'open', 'paid', 'payment_failed', 'void', 'uncollectible', 'waiting_for_payment', 'expired_nothing_added') then
    raise exception 'INVALID_INPUT';
  end if;
  return (with items as (
      select i.business_id, coalesce(i.stripe_created_at, i.created_at) as at, jsonb_build_object('kind', 'invoice', 'id', i.id, 'business_id', i.business_id,
               'number', i.number, 'state', i.status, 'billing_reason', i.billing_reason, 'total_minor', i.total_minor, 'amount_paid_minor', i.amount_paid_minor,
               'currency', i.currency, 'lines', i.lines, 'period_start', i.period_start, 'period_end', i.period_end, 'hosted_invoice_url', i.hosted_invoice_url,
               'paid_at', i.paid_at, 'at', coalesce(i.stripe_created_at, i.created_at)) as item, i.status as state
        from public.billing_invoices i where i.status <> 'deleted' and (p_business_id is null or i.business_id = p_business_id)
      union all
      select (x.ln).business_id, (x.ln).updated_at, jsonb_build_object('kind', 'extra_line', 'id', (x.ln).id, 'business_id', (x.ln).business_id,
               'what', public.zella_extra_line_label(x.ln), 'state', x.st, 'reason_code', (x.ln).failure_code,
               'total_minor', coalesce((x.ln).preview_total_minor, (x.ln).price_cents), 'monthly_minor', (x.ln).price_cents,
               'currency', 'usd', 'pay_by', (x.ln).pay_by, 'at', (x.ln).updated_at), x.st
        -- a waiting line whose invoice (this business's) is in the list already is that invoice, never also a row of its own
        from (select y as ln, case when y.status in ('approved', 'preparing', 'previewed', 'confirmed', 'payment_failed')
                                    and not exists (select 1 from public.billing_invoices bi where bi.stripe_invoice_id = y.stripe_invoice_id
                                                      and bi.business_id = y.business_id and bi.status <> 'deleted') then 'waiting_for_payment'
                               when y.status = 'cancelled' and y.failure_code in ('NOT_PAID', 'LATE_PAYMENT_REFUNDED') then 'expired_nothing_added' end st
                from public.billing_extra_lines y where p_business_id is null or y.business_id = p_business_id) x
       where x.st is not null),
    f as (select t.*, b.name from items t join public.businesses b on b.id = t.business_id where p_state is null or t.state = p_state)
    select jsonb_build_object('total', (select count(*) from f), 'limit', v_limit, 'offset', v_offset,
      'items', coalesce((select jsonb_agg(p.item || jsonb_build_object('business_name', p.name) order by p.at desc, p.item ->> 'kind', p.item ->> 'id')
                           from (select * from f order by at desc, item ->> 'kind', item ->> 'id' limit v_limit offset v_offset) p), '[]'::jsonb)));
end $$;

create or replace function public.zella_owner_billing_card(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.zella_onboarding_authorize(p_business_id, false, false);   -- the business's active owner only
  return public.zella_billing_card(p_business_id);
end $$;

do $$ declare f text; begin
  foreach f in array array['zella_admin_billing_reader()', 'zella_extra_line_state(billing_extra_lines)'] loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
  foreach f in array array['zella_admin_business_billing(uuid)', 'zella_admin_billing_payments(uuid,text,integer,integer)', 'zella_owner_billing_card(uuid)'] loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated, service_role', f);
  end loop;
end $$;

commit;
