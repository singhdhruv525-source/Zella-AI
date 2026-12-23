-- Zella Voice: a renewal plan change's Stripe invoice, paid (go-live blocker found by the Stripe sandbox re-run, 21 Dec
-- 2026, PAYMENTS_ARCHITECTURE §16.8). The renewal checkout (sql/zella_renewal_checkout.sql) moves the subscription to
-- the new plan in two ways: an upgrade renewing early switches at once (billing_cycle_anchor now, D-330 as changed by
-- D-350), and anything else waits for the renewal moment through a subscription schedule whose new phase is anchored at
-- its start. Stripe gives both invoices billing_reason subscription_update, settled from the customer credit the renewal
-- payment queued (amount paid 0). invoice.paid routes that reason to zella_stripe_grant_subscription_update, which ends
-- in zella_stripe_grant_plan_change_paid: it expects a confirmed billing_plan_changes row and raised BINDING for a
-- renewal, so the event was quarantined and the new period's allowances never granted. The renewal file left this to
-- "part 2" (its zella_billing_renewal_paid note), and part 2 never had it. This file:
--   1. renewal_change_invoices: one row per Stripe invoice granted this way (its id the key), so a replayed or doubled
--      invoice.paid grants nothing twice. Server only.
--   2. zella_renewal_change_invoice(invoice, binding) (server only): true when the paid invoice is a recorded renewal
--      plan change, after granting it once; false when no renewal checkout of this business set any of its Prices (the
--      old path then decides, unchanged). It binds:
--        - the invoice's subscription is this business's current one, and the checkout is paid, with a plan change, for it;
--        - every line is the checkout's new Price (stripe_price) or the plan Price it replaced (a plan_price link of this
--          business), and the lines add up to the total, never more than one page;
--        - the total: a switch at once (change_when now) is what the owner paid for the plan (plan_amount_minor less the
--          quoted credit) within the drift the switch absorbs (zella_stripe_after_renewal_switch: up to $1 or 1% of the
--          plan); a change at the renewal moment is the new plan's price exactly;
--      anything else raises BINDING (quarantined, an urgent alert, nothing granted, never guessed). Granting is opening
--      the billing period the renewal paid for (zella_billing_open_period, which grants each period's allowances once,
--      on the plan version written at payment, to_plan_id; another version raises BINDING, as the cycle grant does).
--   3. zella_stripe_grant_subscription_update (production's 9c569e32..., archived first; one exact insertion at the top
--      of its body): a renewal plan change goes to 2; everything else (extra lines, a billing_plan_changes upgrade)
--      takes the same path as before.
-- Needs sql/zella_renewal_checkout.sql (pending, before this). Read committed only, under the zella_schema_change and
-- zella_billing_chain locks; waits 2 seconds at most for a table lock. Rollback:
-- sql/rollback/zella_renewal_change_invoice_rollback.sql. Tests: tests/renewal_change_invoice/run.sh.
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
  s constant text := 'public.zella_stripe_grant_subscription_update(jsonb,jsonb)';
  v_from constant text := '9c569e3284c13cd3c2df0f028e9d57c3';   -- production's version (sql/zella_location_number_billing.sql), read 21 Dec 2026
  v_to constant text := '884a143da2028b0d938fd90c8945fcbb';
begin
  if to_regclass('public.renewal_checkouts') is null or to_regprocedure('public.zella_billing_open_period(uuid,timestamptz)') is null
     or to_regprocedure('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)') is null or to_regclass('public.zella_function_archive') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_renewal_checkout.sql and the billing chain first';
  end if;
  if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
  d := pg_get_functiondef(s::regprocedure);
  select md5(a.definition), a.definition_md5 into a_txt, a_md5 from public.zella_function_archive a where a.migration = 'zella_renewal_change_invoice' and a.signature = s;
  v_have := found;
  if md5(d) = v_from then
    if v_have and (a_txt is distinct from v_from or a_md5 is distinct from v_from) then
      raise exception 'VERSION_MISMATCH: an archive row of % is already there and is not its live version. Ask the owner before clearing it (migration zella_renewal_change_invoice)', s;
    end if;
    if not v_have then insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_renewal_change_invoice', s, d, md5(d)); end if;
  elsif md5(d) = v_to then
    if not v_have or a_txt is distinct from v_from or a_md5 is distinct from v_from then
      raise exception 'VERSION_MISMATCH: % is this file''s version, but its archived original is missing or changed, so the rollback could not put it back', s;
    end if;
  else
    raise exception 'VERSION_MISMATCH: % is not a version this file was written for (md5 %)', s, md5(d);
  end if;
end $$;
set local lock_timeout = '2s';

-- 1. each renewal plan change invoice granted once
create table if not exists public.renewal_change_invoices (
  stripe_invoice_id text primary key check (stripe_invoice_id ~ '^in_[A-Za-z0-9_]{1,250}$'),
  business_id uuid not null references public.businesses(id) on delete restrict,
  checkout_id uuid not null references public.renewal_checkouts(id) on delete restrict,
  total_minor bigint not null,
  period_id uuid,
  created_at timestamptz not null default now()
);
create index if not exists renewal_change_invoices_checkout_idx on public.renewal_change_invoices (checkout_id);
alter table public.renewal_change_invoices enable row level security;
revoke all on public.renewal_change_invoices from anon, authenticated;

-- 2. the paid invoice of a renewal plan change: bound, then granted once (server only)
create or replace function public.zella_renewal_change_invoice(o jsonb, b jsonb) returns boolean
language plpgsql security definer set search_path = public as $$
declare v_biz uuid := (b ->> 'business_id')::uuid; s public.subscriptions; c public.renewal_checkouts; x jsonb; v_price text; v_sum bigint := 0;
  v_total bigint := (o ->> 'total')::bigint; v_expect bigint; v_drift bigint; per public.billing_periods; v_new boolean;
begin
  if v_biz is null then return false; end if;
  -- the checkout whose new Price is on this invoice: none, and it is not a renewal plan change (the old path decides)
  select rc.* into c from public.renewal_checkouts rc
   where rc.business_id = v_biz and rc.plan_change and rc.stripe_price is not null
     and exists (select 1 from jsonb_array_elements(coalesce(o #> '{lines,data}', '[]'::jsonb)) l
                  where coalesce(l #>> '{pricing,price_details,price}', l #>> '{price,id}') = rc.stripe_price)
   order by rc.created_at desc limit 1 for update;
  if c.id is null then return false; end if;
  -- a replay of an invoice already granted: nothing again
  if exists (select 1 from public.renewal_change_invoices where stripe_invoice_id = o ->> 'id') then return true; end if;
  if c.status <> 'paid' or c.change_when not in ('now', 'renewal') then
    raise exception 'BINDING: renewal plan change invoice % for checkout % that is %', o ->> 'id', c.id, c.status;
  end if;
  select * into s from public.subscriptions where business_id = v_biz for update;
  if s.id is null or s.id <> c.subscription_id or s.external_subscription_id is distinct from b ->> 'subscription' then
    raise exception 'BINDING: renewal plan change invoice % is not for this business''s current subscription', o ->> 'id';
  end if;
  -- every line is the new Price or the plan Price it replaced; the lines add up to the total
  for x in select * from jsonb_array_elements(coalesce(o #> '{lines,data}', '[]'::jsonb)) loop
    v_price := coalesce(x #>> '{pricing,price_details,price}', x #>> '{price,id}');
    if v_price is null or (v_price <> c.stripe_price and not exists (select 1 from public.billing_stripe_links k
         where k.stripe_id = v_price and k.kind = 'price' and k.business_id = v_biz and k.local_kind = 'plan_price')) then
      raise exception 'BINDING: renewal plan change invoice % has a line that is not the new or the old plan Price', o ->> 'id';
    end if;
    -- a line with no amount is refused: a null would make the sum null and the check below never raise (CodeAnt on #934)
    if jsonb_typeof(x -> 'amount') is distinct from 'number' then
      raise exception 'BINDING: renewal plan change invoice % has a line with no amount', o ->> 'id';
    end if;
    v_sum := v_sum + (x ->> 'amount')::bigint;
  end loop;
  if coalesce((o #>> '{lines,has_more}')::boolean, false) then raise exception 'BINDING: invoice lines not complete'; end if;
  if v_total is null or v_sum is distinct from v_total then raise exception 'BINDING: lines add up to % but the total is %', v_sum, o ->> 'total'; end if;
  -- the total: what the owner paid for the plan, within the drift the switch absorbs; at the renewal moment, exactly
  if c.change_when = 'now' then
    v_expect := c.plan_amount_minor - c.prorate_minor;
    v_drift := greatest(100, c.plan_amount_minor / 100);
    if v_total < v_expect - v_drift or v_total > v_expect + v_drift then
      raise exception 'BINDING: renewal plan change invoice % is % but the owner paid % for it', o ->> 'id', v_total, v_expect;
    end if;
  elsif v_total <> c.plan_amount_minor then
    raise exception 'BINDING: renewal plan change invoice % is % but the plan paid for is %', o ->> 'id', v_total, c.plan_amount_minor;
  end if;
  insert into public.renewal_change_invoices (stripe_invoice_id, business_id, checkout_id, total_minor)
  values (o ->> 'id', v_biz, c.id, v_total) on conflict (stripe_invoice_id) do nothing;
  v_new := found;
  if not v_new then return true; end if;
  -- the period the renewal paid for, with its allowances, on the plan version written at payment
  per := public.zella_billing_open_period(v_biz, greatest(c.period_start, least(now(), c.period_end - interval '1 second')));
  if per.id is null then raise exception 'BINDING: no billing period for renewal checkout %', c.id; end if;
  if c.to_plan_id is not null and per.business_plan_id is distinct from c.to_plan_id then
    raise exception 'BINDING: Stripe billed plan version % but the period uses %', c.to_plan_id, per.business_plan_id;
  end if;
  update public.renewal_change_invoices set period_id = per.id where stripe_invoice_id = o ->> 'id';
  update public.renewal_checkouts set change_status = 'done' where id = c.id and change_status = 'pending';
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (v_biz, null, 'billing.renewal_change_invoice_paid', 'renewal_checkout', c.id,
    jsonb_build_object('invoice', o ->> 'id', 'total_minor', v_total, 'period_id', per.id, 'when', c.change_when));
  return true;
end $$;
revoke all on function public.zella_renewal_change_invoice(jsonb,jsonb) from public, anon, authenticated;

-- 3. the subscription_update router: a renewal plan change first (one exact insertion into production's version)
do $$
declare d text := pg_get_functiondef('public.zella_stripe_grant_subscription_update(jsonb,jsonb)'::regprocedure); n text;
  a_old constant text := E'begin\n  if exists (select 1 from jsonb_array_elements(coalesce(o #> ''{lines,data}'', ''[]''::jsonb)) l\n';
  a_new constant text := E'begin\n  -- zella_renewal_change_invoice: a renewal checkout''s plan change, settled from its credit, is granted there once\n'
    || E'  if public.zella_renewal_change_invoice(o, b) then return; end if;\n';
begin
  if md5(d) = '9c569e3284c13cd3c2df0f028e9d57c3' then
    if (length(d) - length(replace(d, a_old, ''))) / length(a_old) <> 1 then
      raise exception 'VERSION_MISMATCH: zella_stripe_grant_subscription_update does not have the expected text once';
    end if;
    n := replace(d, a_old, a_new || substr(a_old, length(E'begin\n') + 1));
    execute n;
  end if;
  if md5(pg_get_functiondef('public.zella_stripe_grant_subscription_update(jsonb,jsonb)'::regprocedure)) <> '884a143da2028b0d938fd90c8945fcbb' then
    raise exception 'VERSION_MISMATCH: zella_stripe_grant_subscription_update did not change to the expected version (md5 %)',
      md5(pg_get_functiondef('public.zella_stripe_grant_subscription_update(jsonb,jsonb)'::regprocedure));
  end if;
end $$;
commit;
