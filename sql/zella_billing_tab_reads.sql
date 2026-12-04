-- Zella Voice: the server reads and the one action the business Billing tab needs (mock-up MA5, approved 2 Dec 2026,
-- "Server reads the build needs"). Reads for billing admins with a two step sign in (and the owner and the partner);
-- every total comes from here, in integer cents (NN-6, DB-11); nothing here moves money.
-- Purpose:
--   1. zella_admin_business_billing(business, limit, offset) replaces the one argument read of
--      sql/zella_billing_admin_reads.sql (archived first): the standing word per BIL-6 (paid_up, payment_failed, paused,
--      read_only when sql/zella_billing_read_only.sql (claude/business-manage-backend) is applied and its stage has
--      begun, canceled, suspended (by Zella Voice: payment_dispute, payment_overdue or policy, with the date); the payment stage only (MA5): an open dispute never changes it, it has its own fields), days unpaid
--      and stage dates (unpaid since, pauses on, paused since), the owed total, the plan and its discount, every line
--      with its end date, the card (brand and last 4 only, NN-9), whether Stripe's price matches the plan, and the extras
--      split into open and closed, each paged.
--   2. Stripe's next bill preview, cached with its time: billing_next_bill_previews (one row per business, server only),
--      zella_admin_billing_next_bill(business) (the read, with lines_truncated when Stripe said more lines exist: "none" with a reason while payments are off, with no Stripe
--      subscription or before the first fetch), zella_admin_billing_next_bill_target(business) (what the billing-api
--      action next_bill_preview may ask Stripe, behind payments_live, ARC-8) and zella_billing_next_bill_store (server
--      only, binding checked: our customer, our subscription). No money moves; it is a provider read.
--   3. zella_admin_billing_payments: the same list, plus the owed and in dispute totals and each invoice's documents
--      (Stripe's PDF and page, and our own documents for it); the earlier read is renamed
--      zella_admin_billing_payments_v1 (body unchanged) and called. zella_admin_document_link(document, reason): a
--      fresh signed 7 day link for an admin, audited (billing.document_link_made).
--   4. zella_admin_disputes(business, limit): the dispute list for one business or all, with the respond-by date on the
--      business's clock and the days left (a new overload; the existing one stays).
--   5. zella_admin_billing_timeline(business, limit, offset): billing events and billing audit rows, newest first, each
--      with the ROLE that acted (B4), never a name (the role recorded at the time when the row kept one, else the
--      person's role now); newest first with a stable tie-break (source, row id), paged.
--   6. zella_billing_overview: the same read (renamed zella_billing_overview_v1, body unchanged, either known version;
--      each starting version has its own renamed md5, so reapply and rollback accept both),
--      plus each pack's purchase and expiry, the rollover carried in with its cap, and the spend above the plan this
--      period against the spend cap.
--   7. zella_admin_card_reminder(business, reason): queues the existing "update your card" email (B2 with a card, B3
--      without) as a billing email intent, at most once a day per business on its own clock (an intent the outbox
--      held does not count, so a further one may be queued), audited (billing.card_reminder_queued); returns whether
--      one was queued now and when the last one was queued. It never says "sent": delivery happens later in the
--      platform outbox (NN-11, UX-2). Billing admins (billing.manage) and the owner or the partner.
--   8. zella_owner_billing_costs(business, periods): cost and margin per billing period, from the usage ledger
--      (usage_charges) at the unit costs the owner set, against what was paid in that period after the discount; the
--      owner and the partner only (O3). A unit cost not set is named, never guessed.
--   The card stays brand and last 4 only (NN-9): no expiry is kept or returned; zella_billing_card is not changed.
-- Dependencies: sql/zella_billing_admin_reads.sql, sql/zella_email_documents.sql (built, not applied).
-- Version guard (DB-3): replaced and renamed functions must be the versions written against or this file's; new ones
-- absent or this file's. Safe to run twice (DB-2). Verify: tests/billing_tab_reads/run.sh, _shared/billingPreview_test.ts.
-- Rollback: sql/rollback/zella_billing_tab_reads_rollback.sql (exact; refuses while a cached preview exists). Needs
-- the owner's approval before production (NN-4).
begin;

do $$
declare s text; d text; v_args text; v_new text;
  known constant jsonb := '{
    "public.zella_admin_business_billing(uuid)": ["194614ee9eacc2f3c4a429e4054efc33", "gone"]
  }';
  -- name: [renamed to, [starting md5s], [renamed md5s, paired with the starting ones], md5 of this file's wrapper]
  renamed constant jsonb := '{
    "zella_admin_billing_payments(uuid,text,integer,integer)": ["zella_admin_billing_payments_v1", ["0f41e0aa81016474f21a4930fce99b35"], ["e2b799be38e665709132b6b24294050f"], "2469323b4367c5e1881befebf75e9e4e"],
    "zella_billing_overview(uuid)": ["zella_billing_overview_v1", ["60ff47ecb6c23b6bd7b82f0009096b34", "60ace1d47f5cf0701d64447deef81b87"], ["0e78b95288b7580650f14fc542509f9f", "dc9219c92f0ca789f53315f0b3733035"], "a6c2afce919ccd54ecd678ba663e287e"]
  }';
  owned constant jsonb := '{
    "public.zella_admin_billing_next_bill(uuid)": "720b1d8462fe7a345ae84404c15e6d01",
    "public.zella_admin_billing_next_bill_target(uuid)": "7aa1654f035323435ff4f2b9f4dd6a1d",
    "public.zella_admin_billing_timeline(uuid,integer,integer)": "54f7e0605f9da24f8261ffe75fd0b08b",
    "public.zella_admin_business_billing(uuid,integer,integer)": "b1fc38b8eff42497e5aecc79610b43e1",
    "public.zella_admin_card_reminder(uuid,text)": "898476befca3ae72920e9f8efeb1a63c",
    "public.zella_admin_disputes(uuid,integer)": "af34aa041bbd95e8fcf0cc3a2179f7c6",
    "public.zella_admin_document_link(uuid,text)": "2d3d11549d998fe662a1a1523b8e2ef9",
    "public.zella_admin_extras_page(uuid,boolean,integer,integer,uuid,boolean)": "1ef0868a1ef8b213722e7ab2722ba8bd",
    "public.zella_billing_actor_role(uuid,uuid)": "36204062b31908aa0d102b6c41ecdb18",
    "public.zella_billing_next_bill_store(uuid,jsonb)": "3da4256e1af14c6edd7cb628790233c8",
    "public.zella_owner_billing_costs(uuid,integer)": "5493923893ccc9faea6165e4f9093870"
  }';
begin
  if to_regprocedure('public.zella_admin_billing_reader()') is null or to_regclass('public.business_documents') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_billing_admin_reads.sql and sql/zella_email_documents.sql first';
  end if;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is null then
      if known -> s ->> 1 <> 'gone' then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
      continue;
    end if;
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) = known -> s ->> 0 then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_billing_tab_reads', s, d, md5(d))
      on conflict (migration, signature) do nothing;
    elsif known -> s ->> 1 = 'gone' or md5(d) <> known -> s ->> 1 then raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(renamed) loop
    v_args := substring(s from '\(.*\)$'); v_new := 'public.' || (renamed -> s ->> 0) || v_args;
    if to_regprocedure(v_new) is null then
      if not (renamed -> s -> 1) ? md5(pg_get_functiondef(('public.' || s)::regprocedure)) then raise exception 'VERSION_MISMATCH: public.% is not a version this file was written for', s; end if;
      execute format('alter function public.%s rename to %I', s, renamed -> s ->> 0);
    elsif not (renamed -> s -> 2) ? md5(pg_get_functiondef(v_new::regprocedure)) then
      raise exception 'VERSION_MISMATCH: % is not the version this file makes', v_new;
    elsif to_regprocedure('public.' || s) is not null and md5(pg_get_functiondef(('public.' || s)::regprocedure)) <> renamed -> s ->> 3 then
      raise exception 'VERSION_MISMATCH: public.% is not the version this file makes', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: % is not the version this file makes', s;
    end if;
  end loop;
end $$;
drop function if exists public.zella_admin_business_billing(uuid);

-- ---------------------------------------------------------------------------------------------------------------
-- 1. One business's billing
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_admin_business_billing(p_business_id uuid, p_limit integer default 20, p_offset integer default 0) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare pl public.business_plans; s public.subscriptions; v_stripe bigint; v_extras bigint; v_me uuid := auth.uid(); v_approver boolean;
  v_disc integer; v_after bigint; v_days int := coalesce((public.zella_setting('billing_rules', '{}'::jsonb) ->> 'pause_after_days')::int, 5);
  v_limit integer := greatest(1, least(coalesce(p_limit, 20), 100)); v_offset integer := greatest(0, coalesce(p_offset, 0)); v_word text; v_open_dispute boolean; v_ro timestamptz; bz public.businesses; v_susp text; v_susp_at timestamptz;
begin
  if not public.zella_admin_billing_reader() then raise exception 'NOT_ALLOWED'; end if;
  if not exists (select 1 from public.businesses where id = p_business_id) then raise exception 'NOT_FOUND'; end if;
  v_approver := public.zella_platform_is_approver(v_me);
  pl := public.zella_billing_plan_current(p_business_id);
  select * into s from public.subscriptions where business_id = p_business_id and provider = 'stripe';
  select k.expected_amount_minor into v_stripe from public.billing_stripe_links k
   where k.stripe_id = s.metadata ->> 'stripe_price' and k.kind = 'price' and k.business_id = p_business_id;
  select coalesce(sum(price_cents), 0) into v_extras from public.billing_extra_lines where business_id = p_business_id and status = 'active';
  select percent_bp into v_disc from public.business_plan_discounts where business_id = p_business_id order by seq desc limit 1;
  v_after := case when pl.id is null then null when v_disc is null then pl.price_cents else public.zella_plan_fee_after_discount(pl.price_cents, v_disc) end;
  v_open_dispute := exists (select 1 from public.billing_disputes d where d.business_id = p_business_id and d.outcome = 'open');
  -- suspended by Zella Voice (a payment dispute, an overdue payment outside Stripe, or policy): never "paused" (UX-1, M4)
  select * into bz from public.businesses where id = p_business_id;
  if s.status = 'suspended_dispute' then
    v_susp := 'payment_dispute'; v_susp_at := coalesce(bz.suspended_at, (select max(d.created_at) from public.billing_disputes d where d.business_id = p_business_id));
  elsif bz.suspended_at is not null then
    v_susp := case when bz.suspension_reason = 'Payment overdue' then 'payment_overdue' else 'policy' end; v_susp_at := bz.suspended_at;
  end if;
  -- the read only stage (sql/zella_billing_read_only.sql, claude/business-manage-backend), when that file is applied
  if to_regprocedure('public.zella_billing_read_only_at(uuid)') is not null then
    execute 'select public.zella_billing_read_only_at($1)' into v_ro using p_business_id;
  end if;
  v_word := case when v_susp is not null then 'suspended'
                 when s.id is null then 'no_subscription'
                 when s.status in ('active', 'trial', 'renewal_due') then 'paid_up'
                 when s.status in ('past_due', 'grace_period') and v_ro <= now() then 'read_only'
                 when s.status in ('past_due', 'grace_period') then 'payment_failed'
                 when s.status = 'paused_nonpayment' then 'paused'
                 when s.status in ('cancelled', 'expired') then 'canceled'
                 else 'waiting_for_first_payment' end;
  return jsonb_build_object('business_id', p_business_id, 'currency', 'USD', 'payments_live', public.zella_payments_live(),
    'standing', jsonb_build_object('word', v_word, 'status', s.status,
       'days_unpaid', case when s.past_due_since is not null then floor(extract(epoch from now() - s.past_due_since) / 86400)::int end,
       'unpaid_since', s.past_due_since,
       'pauses_on', case when s.status in ('past_due', 'grace_period') and s.past_due_since is not null then s.past_due_since + make_interval(days => v_days) end,
       'paused_since', case when s.status = 'paused_nonpayment' then s.past_due_since + make_interval(days => v_days) end,
       'read_only_on', v_ro, 'suspended_reason', v_susp, 'suspended_on', v_susp_at, 'dispute_open', v_open_dispute,
       'in_dispute_minor', coalesce((select sum(d.amount_minor) from public.billing_disputes d where d.business_id = p_business_id and d.outcome = 'open'), 0), 'period_end', s.current_period_end,
       'read_only_built', to_regprocedure('public.zella_billing_read_only_at(uuid)') is not null),
    'owed_minor', coalesce((select sum(greatest(i.amount_due_minor - i.amount_paid_minor, 0)) from public.billing_invoices i
                             where i.business_id = p_business_id and i.status in ('open', 'payment_failed')), 0),
    'plan', case when pl.id is not null then jsonb_build_object('tier', pl.tier, 'version', pl.version, 'interval', pl.billing_interval,
       'price_minor', pl.price_cents, 'discount_percent_bp', v_disc, 'discount_minor', pl.price_cents - v_after, 'price_after_discount_minor', v_after,
       'minutes', pl.minutes, 'texts', pl.texts, 'emails', pl.emails) end,
    'stripe_price', jsonb_build_object('stripe_minor', v_stripe, 'expected_minor', v_after,
       'match', case when v_stripe is null or v_after is null then null else v_stripe = v_after end),
    'lines', coalesce((select jsonb_agg(jsonb_build_object('line_id', x.id, 'kind', x.kind, 'what', public.zella_extra_line_label(x), 'price_minor', x.price_cents,
       'since', x.activated_at, 'ends_at', x.ends_at) order by x.kind, x.activated_at)
       from public.billing_extra_lines x where x.business_id = p_business_id and x.status in ('active', 'ending')), '[]'::jsonb),
    'monthly_total_minor', coalesce(v_stripe, v_after) + v_extras,
    'card', public.zella_billing_card(p_business_id),
    'extras_open', public.zella_admin_extras_page(p_business_id, true, v_limit, v_offset, v_me, v_approver),
    'extras_closed', public.zella_admin_extras_page(p_business_id, false, v_limit, v_offset, v_me, v_approver));
end $$;

-- the paid extra requests of one business, open (still deciding or paying) or closed, one page with the total
create or replace function public.zella_admin_extras_page(p_business_id uuid, p_open boolean, p_limit integer, p_offset integer, p_me uuid, p_approver boolean)
returns jsonb language sql stable security definer set search_path = public as $$
  with r as (
    select jsonb_build_object('kind', 'extra_location', 'request_id', q.id, 'line_id', null, 'what', 'Extra location: ' || q.name,
             'state', case q.status when 'requested' then case when q.expires_at > now() then 'requested' else 'expired' end
                                    when 'rejected' then 'declined' when 'expired' then 'expired' when 'cancelled' then 'cancelled' else 'added' end,
             'reason_code', null, 'price_minor', q.price_cents, 'requested_as', q.requested_as, 'requested_at', q.created_at,
             'can_decide', p_approver and q.status = 'requested' and q.expires_at > now() and q.requested_by <> p_me) j, q.created_at at, 1 src, q.id::text rid
      from public.location_requests q
     where q.business_id = p_business_id and not exists (select 1 from public.billing_extra_lines x where x.request_id = q.id)
    union all
    select jsonb_build_object('kind', x.kind, 'request_id', x.request_id, 'line_id', x.id, 'what', public.zella_extra_line_label(x),
             'state', public.zella_extra_line_state(x), 'reason_code', x.failure_code, 'price_minor', x.price_cents,
             'amount_today_minor', x.preview_total_minor, 'pay_by', x.pay_by, 'ends_at', x.ends_at, 'requested_as', x.requested_as, 'requested_at', x.created_at,
             'can_decide', p_approver and x.status = 'requested' and x.requested_by <> p_me), x.created_at, 2, x.id::text
      from public.billing_extra_lines x where x.business_id = p_business_id),
  f as (select * from r where (j ->> 'state' in ('requested', 'waiting_for_confirm', 'waiting_for_payment', 'failed')) = p_open)
  select jsonb_build_object('total', (select count(*) from f), 'limit', p_limit, 'offset', p_offset,
    'items', coalesce((select jsonb_agg(p.j order by p.at desc, p.src, p.rid) from (select * from f order by at desc, src, rid limit p_limit offset p_offset) p), '[]'::jsonb));
$$;

-- ---------------------------------------------------------------------------------------------------------------
-- 2. Stripe's next bill preview, cached
-- ---------------------------------------------------------------------------------------------------------------
create table if not exists public.billing_next_bill_previews (
  business_id uuid primary key references public.businesses (id) on delete cascade,
  fetched_at timestamptz not null,
  total_minor bigint not null,
  amount_due_minor bigint not null,
  currency text not null default 'usd' check (currency = 'usd'),
  period_start timestamptz,
  period_end timestamptz,
  lines jsonb not null default '[]'::jsonb check (jsonb_typeof(lines) = 'array'),
  lines_truncated boolean not null default false   -- Stripe said lines.has_more: the list is only its first page
);
comment on table public.billing_next_bill_previews is 'Zella Voice: Stripe''s preview of each business''s next bill, cached with its time (sql/zella_billing_tab_reads.sql)';
alter table public.billing_next_bill_previews enable row level security;
revoke all on public.billing_next_bill_previews from public, anon, authenticated;
grant select, insert, update on public.billing_next_bill_previews to service_role;

create or replace function public.zella_admin_billing_next_bill(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare p public.billing_next_bill_previews;
begin
  if not public.zella_admin_billing_reader() then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_payments_live() then return jsonb_build_object('preview', 'none', 'reason', 'payments_off'); end if;
  if not exists (select 1 from public.subscriptions where business_id = p_business_id and provider = 'stripe' and external_subscription_id is not null
                   and status not in ('cancelled', 'expired')) then
    return jsonb_build_object('preview', 'none', 'reason', 'no_subscription');
  end if;
  select * into p from public.billing_next_bill_previews where business_id = p_business_id;
  if p.business_id is null then return jsonb_build_object('preview', 'none', 'reason', 'not_fetched'); end if;
  return jsonb_build_object('preview', 'ready', 'fetched_at', p.fetched_at, 'stale', p.fetched_at < now() - interval '15 minutes',
    'total_minor', p.total_minor, 'amount_due_minor', p.amount_due_minor, 'currency', p.currency, 'period_start', p.period_start, 'period_end', p.period_end, 'lines', p.lines,
    'lines_truncated', p.lines_truncated);
end $$;

-- what the billing-api action may ask Stripe for (the reader's own check first, behind payments_live, ARC-8)
create or replace function public.zella_admin_billing_next_bill_target(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb := public.zella_admin_billing_next_bill(p_business_id); s public.subscriptions;
begin
  if r ->> 'preview' = 'none' and r ->> 'reason' in ('payments_off', 'no_subscription') then return r; end if;
  if r ->> 'preview' = 'ready' and not (r ->> 'stale')::boolean then return r; end if;
  select * into s from public.subscriptions where business_id = p_business_id and provider = 'stripe';
  return jsonb_build_object('fetch', true, 'customer', public.zella_stripe_customer(p_business_id), 'subscription', s.external_subscription_id,
                            'key_minute', floor(extract(epoch from now()) / 60)::bigint);
end $$;

-- the worker's answer, stored only when it is Stripe's preview for OUR customer and subscription (binding, §6.0a)
create or replace function public.zella_billing_next_bill_store(p_business_id uuid, p_preview jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_preview ->> 'customer' is distinct from public.zella_stripe_customer(p_business_id)
     or coalesce(p_preview #>> '{parent,subscription_details,subscription}', p_preview ->> 'subscription') is distinct from
        (select external_subscription_id from public.subscriptions where business_id = p_business_id and provider = 'stripe')
     or lower(coalesce(p_preview ->> 'currency', '')) <> 'usd' then
    raise exception 'BINDING: the preview is not for this business';
  end if;
  insert into public.billing_next_bill_previews (business_id, fetched_at, total_minor, amount_due_minor, period_start, period_end, lines, lines_truncated)
  values (p_business_id, now(), (p_preview ->> 'total')::bigint, coalesce((p_preview ->> 'amount_due')::bigint, (p_preview ->> 'total')::bigint),
          to_timestamp(nullif(p_preview ->> 'period_start', '')::double precision), to_timestamp(nullif(p_preview ->> 'period_end', '')::double precision),
          coalesce((select jsonb_agg(jsonb_build_object('description', left(l ->> 'description', 200), 'amount_minor', (l ->> 'amount')::bigint))
                      from jsonb_array_elements(coalesce(p_preview #> '{lines,data}', '[]'::jsonb)) l), '[]'::jsonb),
          coalesce(p_preview #>> '{lines,has_more}' = 'true', false))
  on conflict (business_id) do update set fetched_at = excluded.fetched_at, total_minor = excluded.total_minor, amount_due_minor = excluded.amount_due_minor,
    period_start = excluded.period_start, period_end = excluded.period_end, lines = excluded.lines, lines_truncated = excluded.lines_truncated;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 3. Payments: owed and in dispute totals, documents per invoice; an admin's fresh document link
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_admin_billing_payments(p_business_id uuid default null, p_state text default null, p_limit integer default 50,
                                                               p_offset integer default 0) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb;
begin
  r := public.zella_admin_billing_payments_v1(p_business_id, p_state, p_limit, p_offset);   -- its own reader check
  return r || jsonb_build_object(
    'owed_minor', coalesce((select sum(greatest(i.amount_due_minor - i.amount_paid_minor, 0)) from public.billing_invoices i
                             where i.status in ('open', 'payment_failed') and (p_business_id is null or i.business_id = p_business_id)), 0),
    'in_dispute_minor', coalesce((select sum(d.amount_minor) from public.billing_disputes d where d.outcome = 'open'
                                   and (p_business_id is null or d.business_id = p_business_id)), 0),
    'items', coalesce((select jsonb_agg(it || case when it ->> 'kind' = 'invoice' then jsonb_build_object('documents',
        (select coalesce(jsonb_agg(dd), '[]'::jsonb) from (
           select jsonb_build_object('kind', 'stripe_pdf', 'url', i.invoice_pdf) dd from public.billing_invoices i where i.id = (it ->> 'id')::uuid and i.invoice_pdf ~ '^https://'
           union all select jsonb_build_object('kind', 'stripe_page', 'url', i.hosted_invoice_url) from public.billing_invoices i where i.id = (it ->> 'id')::uuid and i.hosted_invoice_url ~ '^https://'
           union all select jsonb_build_object('kind', bd.kind, 'document_id', bd.id, 'ref', bd.ref)
             from public.billing_invoices i join public.billing_extra_lines x on x.stripe_invoice_id = i.stripe_invoice_id and x.business_id = i.business_id
             join public.business_documents bd on bd.business_id = i.business_id and bd.source = 'extra_line:' || x.id
            where i.id = (it ->> 'id')::uuid) z))
      else '{}'::jsonb end order by ordinality) from jsonb_array_elements(r -> 'items') with ordinality t(it, ordinality)), '[]'::jsonb));
end $$;

create or replace function public.zella_admin_document_link(p_document uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare d public.business_documents; v_url text; v_reason text;
begin
  if not public.zella_admin_billing_reader() then raise exception 'NOT_ALLOWED'; end if;
  v_reason := public.zella_admin_reason(p_reason);
  select * into d from public.business_documents where id = p_document;
  if d.id is null then raise exception 'NOT_FOUND'; end if;
  v_url := public.zella_document_link_url(d.id, auth.uid());
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (d.business_id, auth.uid(), 'billing.document_link_made', 'business_document', d.id, jsonb_build_object('ref', d.ref, 'reason', v_reason));
  return jsonb_build_object('document_id', d.id, 'ref', d.ref, 'url', v_url, 'expires_in_days', 7, 'link_ready', v_url is not null);
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 4. Disputes for one business, with the respond-by date on its clock
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_admin_disputes(p_business_id uuid, p_limit integer default 100) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.zella_admin_billing_reader() then raise exception 'NOT_ALLOWED'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'business_id', d.business_id, 'business_name', b.name, 'amount_minor', d.amount_minor,
           'reason', d.reason, 'outcome', d.outcome, 'stripe_status', d.stripe_status, 'respond_by', d.respond_by,
           'respond_by_text', public.zella_business_time_text(d.business_id, d.respond_by, true),
           'days_left', case when d.outcome = 'open' and d.respond_by is not null then greatest(0, ceil(extract(epoch from d.respond_by - now()) / 86400))::int end,
           'created_at', d.created_at, 'closed_at', d.closed_at) order by (d.outcome = 'open') desc, d.respond_by nulls last, d.created_at desc)
    from (select * from public.billing_disputes where p_business_id is null or business_id = p_business_id
           order by (outcome = 'open') desc, created_at desc limit greatest(1, least(coalesce(p_limit, 100), 500))) d
    join public.businesses b on b.id = d.business_id), '[]'::jsonb);
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 5. The billing timeline: who acted is a role, never a name (B4)
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_billing_actor_role(p_user uuid, p_business uuid) returns text
language sql stable security definer set search_path = public as $$
  select case when p_user is null then 'Zella Voice, automatic'
    when public.zella_platform_approver_kind(p_user) = 'partner' then 'Partner'
    when public.zella_platform_approver_kind(p_user) = 'owner' then 'Owner of Zella Voice'
    when exists (select 1 from public.platform_admins a where a.user_id = p_user and a.is_active) then
      (select initcap(replace(a.role, '_', ' ')) from public.platform_admins a where a.user_id = p_user and a.is_active limit 1)
    else coalesce((select 'Business ' || m.role from public.business_members m where m.user_id = p_user and m.business_id = p_business limit 1), 'Someone else') end;
$$;

create or replace function public.zella_admin_billing_timeline(p_business_id uuid, p_limit integer default 30, p_offset integer default 0) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_limit integer := greatest(1, least(coalesce(p_limit, 30), 100)); v_offset integer := greatest(0, coalesce(p_offset, 0));
begin
  if not public.zella_admin_billing_reader() then raise exception 'NOT_ALLOWED'; end if;
  return (with ev as (
      select e.event_created_at as at, 1 src, e.id::text rid, jsonb_build_object('source', 'stripe', 'what', e.type, 'outcome', e.status, 'by', 'Stripe', 'at', e.event_created_at) j
        from public.billing_events e where e.business_id = p_business_id and e.pipeline = 'stripe_v2'
      union all
      -- the role recorded when the action happened (the card reminder keeps it in new_data.by); older rows and actions
      -- that record none fall back to the person's role now
      select a.created_at, 2, a.id::text, jsonb_build_object('source', 'audit', 'what', a.action, 'entity', a.entity_type,
               'by', case when a.action = 'billing.card_reminder_queued' and nullif(a.new_data ->> 'by', '') is not null then a.new_data ->> 'by'
                          else public.zella_billing_actor_role(a.user_id, p_business_id) end, 'at', a.created_at)
        from public.audit_logs a
       where a.business_id = p_business_id and (a.action like 'billing.%' or a.action like 'location.extra%'))
    select jsonb_build_object('total', (select count(*) from ev), 'limit', v_limit, 'offset', v_offset,
      'items', coalesce((select jsonb_agg(p.j order by p.at desc, p.src, p.rid) from (select * from ev order by at desc, src, rid limit v_limit offset v_offset) p), '[]'::jsonb)));
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 6. The overview, plus packs (bought, expires), rollover carried in with its cap, and spend above the plan
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_billing_overview(p_business_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r jsonb; b public.business_plans; p public.billing_periods; v_over numeric; v_cap bigint;
begin
  r := public.zella_billing_overview_v1(p_business_id);   -- its own reader check
  b := public.zella_billing_plan_current(p_business_id);
  select * into p from public.billing_periods where business_id = p_business_id and period_start <= now() and now() < period_end order by period_start desc limit 1;
  select coalesce(sum(over_quantity), 0) into v_over from public.usage_charges where business_id = p_business_id and period_id = p.id and resource = 'minutes';
  select spend_limit_cents into v_cap from public.business_usage_preferences where business_id = p_business_id;
  return r || jsonb_build_object(
    'packs_bought', coalesce((select jsonb_agg(jsonb_build_object('pack', pp.pack_code, 'resource', pp.resource, 'quantity', pp.quantity, 'price_minor', pp.price_cents,
        'source', pp.source, 'bought_at', pp.purchased_at, 'expires_at', k.expires_at, 'used', floor(coalesce(k.used, 0))::bigint, 'left', floor(coalesce(k.granted - k.used, 0))::bigint,
        'live', coalesce(k.expires_at > now(), false)) order by pp.purchased_at desc)
      from (select * from public.pack_purchases where business_id = p_business_id and status = 'granted' order by purchased_at desc limit 20) pp
      left join lateral (select * from public.allowance_buckets x where x.pack_purchase_id = pp.id order by x.expires_at desc limit 1) k on true), '[]'::jsonb),
    'rollover', case when p.id is not null then jsonb_build_object(
        'carried_in', floor(coalesce((select sum(granted) from public.allowance_buckets where period_id = p.id and resource = 'minutes' and kind = 'rollover'), 0))::bigint,
        'used', floor(coalesce((select sum(used) from public.allowance_buckets where period_id = p.id and resource = 'minutes' and kind = 'rollover'), 0))::bigint,
        'cap', floor(coalesce(b.minutes, 0) * coalesce((public.zella_billing_settings() ->> 'rollover_percent')::numeric, 0) / 100)::bigint) end,
    'spend', jsonb_build_object('minutes_over', floor(v_over)::bigint, 'rate_minor', b.overage_cents_per_minute,
        'spent_above_plan_minor', round(v_over * coalesce(b.overage_cents_per_minute, 0))::bigint, 'spend_cap_minor', v_cap,
        'cap_left_minor', case when v_cap is not null then greatest(v_cap - round(v_over * coalesce(b.overage_cents_per_minute, 0))::bigint, 0) end));
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 7. The card reminder: the existing "update your card" email, queued at most once a day per business (never "sent":
--    the platform outbox delivers it later, NN-11)
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_admin_card_reminder(p_business_id uuid, p_reason text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare s public.subscriptions; c jsonb; v_code text; v_day text; v_id uuid; v_last timestamptz; v_tz text; v_n integer;
begin
  if auth.uid() is null or not public.zella_mfa_satisfied()
     or not (public.zella_admin_can('billing.manage') or public.zella_platform_is_approver(auth.uid())) then raise exception 'NOT_ALLOWED'; end if;
  select * into s from public.subscriptions where business_id = p_business_id and provider = 'stripe';
  if s.id is null then raise exception 'NO_SUBSCRIPTION'; end if;
  select coalesce(z.name, 'UTC') into v_tz from public.businesses b left join pg_timezone_names z on z.name = b.timezone where b.id = p_business_id;
  perform 1 from public.businesses where id = p_business_id for update;   -- one reminder at a time per business
  c := public.zella_billing_card(p_business_id);
  v_code := case when (c ->> 'has_card')::boolean then 'B2' else 'B3' end;
  v_day := to_char(now() at time zone v_tz, 'YYYYMMDD');
  -- today's intents (the first is keyed by the day, a further one after a held intent by the day and a count); one the
  -- outbox held (it failed) does not count, so a further reminder may be queued that day
  select count(*) into v_n from public.billing_email_intents
   where business_id = p_business_id and dedupe_key ~ ('^email:B[23]:card_reminder:' || p_business_id || ':' || v_day || '(-[0-9]+)?$');
  if not exists (select 1 from public.billing_email_intents where business_id = p_business_id and status <> 'held'
                    and dedupe_key ~ ('^email:B[23]:card_reminder:' || p_business_id || ':' || v_day || '(-[0-9]+)?$')) then
    v_id := public.zella_billing_email(p_business_id, v_code, 'card_reminder:' || p_business_id, v_day || case when v_n > 0 then '-' || (v_n + 1) else '' end,
      jsonb_strip_nulls(jsonb_build_object('renewDate', public.zella_business_time_text(p_business_id, s.current_period_end, false))));
  end if;
  if v_id is not null then
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
    values (p_business_id, auth.uid(), 'billing.card_reminder_queued', 'subscription', s.id,
            jsonb_build_object('email', v_code, 'intent_id', v_id, 'reason', nullif(left(btrim(coalesce(p_reason, '')), 300), ''), 'by', public.zella_billing_actor_role(auth.uid(), p_business_id)));
  end if;
  select max(created_at) into v_last from public.billing_email_intents
   where business_id = p_business_id and status <> 'held' and dedupe_key like 'email:B_:card_reminder:%';
  return jsonb_build_object('queued', v_id is not null, 'email', v_code, 'last_queued_at', v_last,
    'last_queued_text', public.zella_business_time_text(p_business_id, v_last, true),
    'next_allowed_on', to_char((now() at time zone v_tz)::date + 1, 'YYYY-MM-DD'));
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 8. Cost and margin per period: the owner and the partner only (O3)
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_owner_billing_costs(p_business_id uuid, p_periods integer default 6) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare u jsonb := coalesce(public.zella_billing_settings() -> 'unit_costs', '{}'::jsonb); v_voice numeric; v_missing text[] := '{}';
begin
  if auth.uid() is null or not public.zella_platform_is_approver(auth.uid()) or not public.zella_mfa_satisfied() then raise exception 'NOT_ALLOWED'; end if;
  if not exists (select 1 from public.businesses where id = p_business_id) then raise exception 'NOT_FOUND'; end if;
  -- today's voice cost per minute in cents (every provider on the call path); a cost not set is named, never guessed
  select sum(x.unit_cost) * 100 into v_voice from (select distinct on (provider) unit_cost from public.voice_pricing
     where component = 'per_minute' and currency = 'USD' and effective_from <= now() order by provider, effective_from desc) x;
  if v_voice is null then v_missing := v_missing || 'voice_minute'::text; end if;
  if u ->> 'sms_part' is null then v_missing := v_missing || 'sms_part'::text; end if;
  if u ->> 'email' is null then v_missing := v_missing || 'email'::text; end if;
  return jsonb_build_object('business_id', p_business_id, 'currency', 'USD', 'costs_complete', cardinality(v_missing) = 0, 'missing_costs', to_jsonb(v_missing),
    'periods', coalesce((select jsonb_agg(jsonb_build_object('from', t.period_start, 'to', t.period_end, 'minutes', t.mins, 'texts', t.texts, 'emails', t.emails,
        'paid_minor', t.paid, 'cost_minor', t.cost, 'margin_minor', t.paid - t.cost,
        'margin_percent', case when t.paid > 0 then round((t.paid - t.cost) * 100.0 / t.paid, 1) end) order by t.period_start desc)
      from (select per.period_start, per.period_end, c.mins, c.texts, c.emails,
                   coalesce((select sum(i.amount_paid_minor) from public.billing_invoices i where i.business_id = p_business_id and i.status = 'paid'
                              and i.paid_at >= per.period_start and i.paid_at < per.period_end), 0) as paid,
                   -- a period that used something whose cost isn't set has no cost (and so no margin): never a total of part of the costs
                   case when (c.mins > 0 and v_voice is null) or (c.texts > 0 and u ->> 'sms_part' is null) or (c.emails > 0 and u ->> 'email' is null) then null
                        else round(coalesce(c.mins * v_voice, 0) + coalesce(c.texts * (u ->> 'sms_part')::numeric, 0) + coalesce(c.emails * (u ->> 'email')::numeric, 0))::bigint end as cost
              from (select * from public.billing_periods where business_id = p_business_id order by period_start desc limit greatest(1, least(coalesce(p_periods, 6), 24))) per
              cross join lateral (select coalesce(sum(quantity) filter (where resource = 'minutes'), 0) mins, coalesce(sum(quantity) filter (where resource = 'texts'), 0) texts,
                                         coalesce(sum(quantity) filter (where resource = 'emails'), 0) emails
                                    from public.usage_charges where business_id = p_business_id and period_id = per.id) c) t), '[]'::jsonb));
end $$;

do $$ declare f text; begin
  foreach f in array array['zella_admin_extras_page(uuid,boolean,integer,integer,uuid,boolean)', 'zella_billing_actor_role(uuid,uuid)',
    'zella_billing_next_bill_store(uuid,jsonb)'] loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
  foreach f in array array['zella_billing_overview(uuid)', 'zella_admin_business_billing(uuid,integer,integer)', 'zella_admin_billing_next_bill(uuid)', 'zella_admin_billing_next_bill_target(uuid)',
    'zella_admin_billing_payments(uuid,text,integer,integer)', 'zella_admin_document_link(uuid,text)', 'zella_admin_disputes(uuid,integer)',
    'zella_admin_billing_timeline(uuid,integer,integer)', 'zella_admin_card_reminder(uuid,text)', 'zella_owner_billing_costs(uuid,integer)'] loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated, service_role', f);
  end loop;
end $$;

commit;
