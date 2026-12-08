-- Zella Voice: paying for a paid extra location and an extra phone number (owner decision AA24 with LO1, LO2, LO5,
-- AA1, AA3, AA18; owner's notes of 2 Dec 2026 on payment), built switched off. Copies the plan upgrade pattern of
-- sql/zella_stripe_plan_change.sql (docs/PAYMENTS_ARCHITECTURE.md §6.6, §6.6a) and reuses its outbox, links, binding
-- check, invoice rows and billing emails (ARC-7).
-- Purpose:
--   1. billing_extra_lines: one row per paid extra (kind = the price list's add-on code, extra_location or
--      extra_phone_number), tenant owned (TEN-1, TEN-5 composite keys), its price in integer cents from the price list
--      (DB-11, BIL-7): a location's price is the one its approved request carries (zella_location_limits: $39, $20 on
--      Custom), a number's comes from pricing_addon_plans (extra_phone_number, $15; a location's own number is
--      included, LO2). Stripe holds one subscription item per Price with the quantity of active lines.
--   2. Asking and approving (AA1, AA3, AA11): a location through zella_location_add and zella_location_request_decide
--      (replaced here, archived first: approval no longer creates the location); a number through
--      zella_extra_number_request (the business owner, or a platform admin with businesses.manage and a reason) and
--      zella_extra_line_decide (the owner or the partner, zella_platform_is_approver, never the asker). Approval makes
--      the line "waiting for payment" (status approved), pay_by = 7 days later (the owner's default).
--   3. Waiting for payment: nothing is created, nothing counts against the allowance, no number is ordered, no line is
--      on the subscription. With payments on, the line's Stripe Price is created by key (price:<kind>:<business>:<cents>),
--      then Stripe's preview (POST /v1/invoices/create_preview, the item quantity + 1, always_invoice, one stored
--      proration_date, valid 15 minutes); the business owner (TEN-9, code verified session) sees the exact amount
--      (zella_owner_extra_lines) and confirms (zella_owner_extra_line_confirm): POST /v1/subscriptions/:id with the SAME
--      proration_date, always_invoice and pending_if_incomplete (key extra:<line>:<proration_date>), so Stripe adds the
--      line only if that invoice is paid. With payments off the approval is recorded as a dry run (ARC-8): no command.
--   4. invoice.paid (billing_reason subscription_update) goes to zella_stripe_grant_extra_line when its lines carry an
--      extra Price (zella_stripe_grant_subscription_update becomes a router; the plan change grant is the same function
--      renamed zella_stripe_grant_plan_change_paid). The paid total must equal the preview and every line must be this
--      line's Price, linked to this business; then the line is active, a location is created (setting up; its metered
--      days start at go-live, LO5) and the owners get "Added to your plan". A second event for the same invoice adds
--      nothing (BIL-3).
--   5. A failed card or an unfinished bank check changes nothing: status payment_failed with PAYMENT_FAILED or
--      PAYMENT_NEEDS_ACTION; the owner pays the same invoice again (zella_owner_extra_line_retry, one command per
--      attempt, key extra_pay:<line>:<n>; Stripe never pays an invoice twice) or cancels (zella_owner_extra_line_cancel,
--      the open invoice voided). Stripe dropping the pending update: PAYMENT_NOT_COMPLETED, a fresh preview may follow.
--   6. Never paid: zella_extra_line_expire_due (database job, hourly, ARC-5) cancels a waiting line at pay_by with
--      NOT_PAID, voids Stripe's incomplete invoice and emails the owners that nothing was added.
--   7. A payment that arrives for a withdrawn line (or a location that can't be created any more) is refunded
--      automatically through the refund flow (billing_refunds kind error, key refund:<id>), the item quantity is put
--      back, and an urgent platform alert is raised. Nothing is added.
--   8. Ending: closing an extra location (trigger on locations) or releasing an extra number
--      (zella_extra_number_release) ends the line at the period end: the item quantity drops now with
--      proration_behavior none (already paid for this period, never refunded mid-period; not on later bills) and the
--      owners get "Ends on <date>". Pausing changes nothing: a paused location still bills (AA18).
--   9. Monthly bills: zella_stripe_bind_lines (replaced, archived) accepts this business's extra Prices at their amount
--      and never more units than lines sold (BIL-4); failed bills follow the account's grace policy (BIL-6), nothing
--      separate. zella_stripe_on_customer_subscription_updated (replaced) records the PLAN item, not items[0], and the
--      extra items' ids and the saved card's brand and last 4 digits (NN-9: nothing more); zella_stripe_after_schedule
--      (replaced) keeps the extra items in a downgrade's phases.
--  10. Emails (docs/BILLING_EMAILS.md E10 to E13) through billing_email_intents (one key per notice), held while
--      email_live is off; every date and time is in the business's own time zone (AA21), never UTC; a business with no
--      known zone gets no date, so the strict renderer holds that email for a person.
-- Who can do what after it: the business owner reads, confirms, retries and cancels its own lines and releases its
-- numbers; business admins and everyone else can't; the owner and the partner approve; platform admins with
-- businesses.manage ask with a reason; the worker and the webhook (service role) run the rest.
-- Dependencies: zella_stripe_plan_change.sql, zella_stripe_renewals.sql, zella_stripe_refunds.sql,
-- zella_stripe_emails.sql (live); zella_pricing_v11.sql, zella_platform_approvers.sql, zella_location_lifecycle.sql
-- (built, not applied). Version guard (DB-3): every replaced function must be the version this file was written
-- against (archived first) or this file's; every new function absent or this file's. Safe to run twice (DB-2).
-- Verify: tests/location_number_billing/run.sh. Rollback: sql/rollback/zella_location_number_billing_rollback.sql
-- (exact; refuses while any line exists, DB-4). Needs the owner's approval before production (NN-4). Nothing here
-- calls Stripe, charges, orders a number or sends anything.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- businesses carries the voice and call path: wait at most 2 seconds for a lock on it, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare s text; d text;
  known constant jsonb := '{
    "public.zella_location_request_decide(uuid,boolean,text)": ["0adc52db4b28a5386b83f18d55e94f0b", "faa35ef93d86086ccf8f3f3918f2552c"],
    "public.zella_stripe_bind_lines(jsonb,uuid)": ["d20af37d876578dbdd72a9d8e5ed37cf", "aae29e690f5469f1118b9f83cbe47495"],
    "public.zella_stripe_on_customer_subscription_updated(billing_events,jsonb)": ["c9b70ddd6dfdf324e93d3f2aa79d7ab4", "2fb9b5068310359f6e63b2188a26b961"],
    "public.zella_stripe_after_schedule(billing_outbox)": ["cd6b54170113960f975f2a5a9b9a1006", "fb36544d84d2ebdba043712a3d506212"],
    "public.zella_stripe_on_invoice_payment_action_required(billing_events,jsonb)": ["8b29e15953f994f65f949e655af1c7b1", "a20c53a31d29fd9a6c5562e1936f0edf"]
  }';
  renamed constant jsonb := '{
    "zella_stripe_grant_subscription_update(jsonb,jsonb)": ["zella_stripe_grant_plan_change_paid", "84cc70fdbb9213ebb797c61042ebb9e2", "530d6d5e482dad424605ddd0c4eb1dab", "9c569e3284c13cd3c2df0f028e9d57c3"],
    "zella_stripe_on_customer_subscription_pending_update_expired(billing_events,jsonb)": ["zella_stripe_pending_expired_plan_change", "8827b643e7c370b4ca010a0615481cf2", "c2080c292a7512af913201576d601f82", "45c0268b93853667604b964a7cc7e66a"]
  }';
  owned constant jsonb := '{
    "public.zella_business_time_text(uuid,timestamp with time zone,boolean)": "f0f484ff5d3feca4811281b9ac7a1171",
    "public.zella_extra_line_audit(billing_extra_lines,text,text,jsonb)": "bd2c8183cc5c8491cceb920f365fd708",
    "public.zella_extra_line_begin(uuid)": "2f04981582edfc0397c520e6ef19fcb4",
    "public.zella_extra_line_decide(uuid,boolean,text)": "ffa6da0103f9fe1a2d182d48c471f1c3",
    "public.zella_extra_line_end(uuid,text)": "d539c9d572e4e5e1d2494cb4650f71cc",
    "public.zella_extra_line_expire_due()": "1f40db5171934fe4b4ccf2891ffcebdd",
    "public.zella_extra_line_invoice_trg()": "b59ca9cc3b0210275641764de0a9767f",
    "public.zella_extra_line_label(billing_extra_lines)": "313c38ef2bfcec8c10b630b93e9af88f",
    "public.zella_extra_line_location_trg()": "f6d62475c8e30f45fd6a57a128aedc05",
    "public.zella_extra_line_next(uuid)": "e8aa45506360856fb396132c4436a2b5",
    "public.zella_extra_line_refund_late(uuid,jsonb,jsonb,text)": "dea23097fe31b6d521ec5280b4f5a6f1",
    "public.zella_extra_line_withdraw(uuid,text)": "6475850693d122eaab602901ad7b01d8",
    "public.zella_extra_lines_requested(integer)": "ec0de25df83dea33897bf54856d6a082",
    "public.zella_extra_monthly_total(uuid)": "a1d639da6969213f607548555b099e83",
    "public.zella_extra_number_price(uuid)": "d66d7de5787d35982d07f12f3bf590a3",
    "public.zella_extra_number_release(uuid,text)": "24232e55f459eb895e75e22182513e7c",
    "public.zella_extra_number_request(uuid,uuid,text)": "871c7905b0ca9d15d0bd348c58e7b5f8",
    "public.zella_owner_extra_line_cancel(uuid,uuid)": "c3ce3a2ebdcc9e492a6f20af45e95a22",
    "public.zella_owner_extra_line_confirm(uuid,uuid)": "d4c09131013f6e60d687fec1aaf9629b",
    "public.zella_owner_extra_line_refresh(uuid,uuid)": "6954a03643c8493d506cf566add47f4e",
    "public.zella_owner_extra_line_retry(uuid,uuid)": "252e5c3d4f5196d348c44cc37ea25406",
    "public.zella_owner_extra_lines(uuid)": "5874e40d83783f223efe3c3e0c5ce619",
    "public.zella_stripe_after_extra_preview(billing_outbox)": "3587944c06c8b1ecc11980c344499870",
    "public.zella_stripe_after_extra_price(billing_outbox)": "ceb8ffa35473de7463686c6a6930d49e",
    "public.zella_stripe_after_extra_update(billing_outbox)": "8168dc9ccd1c45119e0a342e6418ee3b",
    "public.zella_stripe_after_extra_void(billing_outbox)": "21e2c7371b530b45f94c617ab5c13396",
    "public.zella_stripe_failed_extra_pay(billing_outbox)": "e809d402e93f4c09aede89d6e14719c3",
    "public.zella_stripe_failed_extra_preview(billing_outbox)": "b87220c8cce687a22f1a56288ce071f8",
    "public.zella_stripe_failed_extra_price(billing_outbox)": "5611e6d8ecd54f15e0e0e55b2b0b2151",
    "public.zella_stripe_failed_extra_update(billing_outbox)": "43ee8c40467d82bb8917c9d6abd2088a",
    "public.zella_stripe_grant_extra_line(jsonb,jsonb)": "294fb958ef93bb5177a4947f3a3af74a"
  }';
  v_args text; v_new text;
begin
  if to_regclass('public.billing_plan_changes') is null or to_regclass('public.billing_refunds') is null or to_regclass('public.billing_email_intents') is null
     or to_regclass('public.location_requests') is null or to_regclass('public.pricing_addon_plans') is null
     or to_regprocedure('public.zella_platform_is_approver(uuid)') is null or to_regprocedure('public.zella_location_create(uuid,text,text,jsonb,uuid,uuid,boolean)') is null then
    raise exception 'VERSION_MISMATCH: apply the Stripe files, sql/zella_pricing_v11.sql, sql/zella_platform_approvers.sql and sql/zella_location_lifecycle.sql first';
  end if;
  for s in select jsonb_object_keys(known) loop
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) = known -> s ->> 0 then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_location_number_billing', s, d, md5(d))
      on conflict (migration, signature) do nothing;
    elsif md5(d) <> known -> s ->> 1 then raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s;
    end if;
  end loop;
  -- renamed, not copied: the plan change's own grant and expiry handler keep their exact bodies under a new name
  for s in select jsonb_object_keys(renamed) loop
    v_args := substring(s from '\(.*\)$'); v_new := 'public.' || (renamed -> s ->> 0) || v_args;
    if to_regprocedure(v_new) is null then
      if md5(pg_get_functiondef(('public.' || s)::regprocedure)) <> renamed -> s ->> 1 then raise exception 'VERSION_MISMATCH: public.% is not a version this file was written for', s; end if;
      execute format('alter function public.%s rename to %I', s, renamed -> s ->> 0);
    elsif md5(pg_get_functiondef(v_new::regprocedure)) <> renamed -> s ->> 2 then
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

-- ---------------------------------------------------------------------------------------------------------------
-- 1. The lines (tenant owned, TEN-10)
-- ---------------------------------------------------------------------------------------------------------------
create table if not exists public.billing_extra_lines (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses (id) on delete restrict,
  kind text not null check (kind in ('extra_location', 'extra_phone_number')),   -- the price list's add-on code
  location_id uuid,                     -- the extra location once paid for; for a number, the location it is for
  request_id uuid,                      -- the location request the owner or the partner approved
  subscription_id uuid references public.subscriptions (id) on delete restrict,
  catalog_version text not null,
  price_cents bigint not null check (price_cents >= 0),
  currency text not null default 'USD' check (currency = 'USD'),
  status text not null check (status in ('requested', 'rejected', 'dry_run', 'approved', 'preparing', 'previewed', 'confirmed', 'payment_failed',
                                         'cancelling', 'cancelled', 'active', 'ending', 'ended')),
  failure_code text check (failure_code in ('PAYMENT_FAILED', 'PAYMENT_NEEDS_ACTION', 'PAYMENT_NOT_COMPLETED', 'STRIPE_REFUSED', 'NOT_PAID',
                                            'CANCELLED_BY_OWNER', 'LATE_PAYMENT_REFUNDED', 'LOCATION_NOT_CREATED')),
  reason text not null check (length(reason) between 3 and 300),
  requested_by uuid not null,
  requested_as text not null check (requested_as in ('business_owner', 'platform_admin')),
  decided_by uuid,
  decided_at timestamptz,
  pay_by timestamptz,                   -- approved + 7 days (owner's default): then NOT_PAID
  proration_date bigint,
  quantity_after integer check (quantity_after > 0),
  stripe_items jsonb,                   -- the exact items the preview used; the update sends the same
  preview_total_minor bigint check (preview_total_minor >= 0),
  preview_expires_at timestamptz,
  stripe_price text,
  stripe_item text,
  stripe_invoice_id text,
  pay_attempts integer not null default 0,
  confirmed_by uuid,
  confirmed_at timestamptz,
  activated_at timestamptz,
  ends_at timestamptz,
  ended_by uuid,
  end_reason text,
  closed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint billing_extra_lines_business_id_id_key unique (business_id, id),
  constraint billing_extra_lines_location_fkey foreign key (business_id, location_id) references public.locations (business_id, id),
  constraint billing_extra_lines_request_fkey foreign key (business_id, request_id) references public.location_requests (business_id, id),
  constraint billing_extra_lines_shape check ((kind = 'extra_location') = (request_id is not null) and (kind = 'extra_location' or location_id is not null)),
  constraint billing_extra_lines_live check (status not in ('active', 'ending', 'ended') or (stripe_price is not null and activated_at is not null and location_id is not null))
);
comment on table public.billing_extra_lines is 'Zella Voice paid extra locations and numbers on the Stripe subscription (sql/zella_location_number_billing.sql)';
-- one change at Stripe at a time per business: the preview's quantity is the one the update sends
create unique index if not exists billing_extra_lines_in_flight on public.billing_extra_lines (business_id)
  where status in ('preparing', 'previewed', 'confirmed', 'payment_failed', 'cancelling');
create unique index if not exists billing_extra_lines_one_per_request on public.billing_extra_lines (request_id)
  where status not in ('rejected', 'dry_run', 'cancelled', 'ended');
create index if not exists billing_extra_lines_business_idx on public.billing_extra_lines (business_id, status, created_at desc);
create index if not exists billing_extra_lines_location_idx on public.billing_extra_lines (location_id) where location_id is not null;
create index if not exists billing_extra_lines_due_idx on public.billing_extra_lines (pay_by) where status in ('approved', 'preparing', 'previewed', 'confirmed', 'payment_failed');
create index if not exists billing_extra_lines_price_idx on public.billing_extra_lines (business_id, stripe_price) where stripe_price is not null;
create index if not exists billing_extra_lines_invoice_idx on public.billing_extra_lines (stripe_invoice_id) where stripe_invoice_id is not null;
create index if not exists billing_extra_lines_subscription_idx on public.billing_extra_lines (subscription_id) where subscription_id is not null;
alter table public.billing_extra_lines enable row level security;
revoke all on public.billing_extra_lines from public, anon, authenticated;
grant select, insert, update on public.billing_extra_lines to service_role;

-- ---------------------------------------------------------------------------------------------------------------
-- 2. Helpers (server only)
-- ---------------------------------------------------------------------------------------------------------------
-- A time in the business's own zone (AA21), American style ("Feb 1, 2027", AA27); null when the zone is unknown, so the strict email renderer holds it.
create or replace function public.zella_business_time_text(p_business uuid, p_at timestamptz, p_with_time boolean)
returns text language sql stable security definer set search_path = public as $$
  select case when p_at is null or z.name is null then null
              when p_with_time then to_char(p_at at time zone z.name, 'Mon FMDD, YYYY "at" FMHH12:MI AM') || ', ' || replace(regexp_replace(z.name, '^.*/', ''), '_', ' ') || ' time'
              else to_char(p_at at time zone z.name, 'Mon FMDD, YYYY') end
    from public.businesses b left join pg_timezone_names z on z.name = b.timezone
   where b.id = p_business;
$$;

-- What a line is, in words: "Extra location: Uptown" or "Extra number for Uptown".
create or replace function public.zella_extra_line_label(x public.billing_extra_lines) returns text
language sql stable security definer set search_path = public as $$
  select case x.kind when 'extra_location' then 'Extra location: ' || coalesce((select name from public.locations where id = x.location_id),
                                                                            (select name from public.location_requests where id = x.request_id))
         else 'Extra number for ' || (select name from public.locations where id = x.location_id) end;
$$;

-- The price list's price for an extra number on the business's plan (pricing_addon_plans, current version).
create or replace function public.zella_extra_number_price(p_business uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('catalog_version', ap.catalog_version, 'availability', ap.availability, 'price_cents', ap.price_cents, 'max', ap.max_quantity)
    from public.pricing_addon_plans ap join public.pricing_catalog_versions v on v.version = ap.catalog_version and v.is_current
   where ap.addon_code = 'extra_phone_number' and ap.plan_code = 'plan_' || coalesce((public.zella_billing_plan_current(p_business)).tier, '-');
$$;

-- The plan's monthly price on Stripe plus the active extra lines (integer cents); null without a linked plan price.
create or replace function public.zella_extra_monthly_total(p_business uuid) returns bigint
language sql stable security definer set search_path = public as $$
  select k.expected_amount_minor + coalesce((select sum(x.price_cents) from public.billing_extra_lines x where x.business_id = p_business and x.status = 'active'), 0)
    from public.subscriptions s join public.billing_stripe_links k on k.stripe_id = s.metadata ->> 'stripe_price' and k.kind = 'price' and k.business_id = p_business
   where s.business_id = p_business and s.provider = 'stripe';
$$;

create or replace function public.zella_extra_line_audit(x public.billing_extra_lines, p_action text, p_old text, p_extra jsonb)
returns void language sql security definer set search_path = public as $$
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (x.business_id, auth.uid(), p_action, 'billing_extra_line', x.id, case when p_old is not null then jsonb_build_object('status', p_old) end,
          jsonb_build_object('status', x.status, 'kind', x.kind, 'price_cents', x.price_cents, 'currency', x.currency) || coalesce(p_extra, '{}'::jsonb));
$$;

-- ---------------------------------------------------------------------------------------------------------------
-- 3. Waiting for payment: the Price, the preview
-- ---------------------------------------------------------------------------------------------------------------
-- Starts (or restarts) the Stripe side of an approved line. Payments off: a dry run, no command (ARC-8). Another
-- line already in flight: this one stays approved (waiting) until the owner asks for its amount.
create or replace function public.zella_extra_line_begin(p_line uuid) returns public.billing_extra_lines
language plpgsql security definer set search_path = public as $$
declare x public.billing_extra_lines; s public.subscriptions; v_old text;
begin
  select * into x from public.billing_extra_lines where id = p_line for update;
  if x.id is null or x.status not in ('approved', 'previewed', 'payment_failed') then return x; end if;
  v_old := x.status;
  if not public.zella_payments_live() then
    if x.status <> 'approved' then raise exception 'PAYMENTS_NOT_LIVE'; end if;
    update public.billing_extra_lines set status = 'dry_run', updated_at = now() where id = x.id returning * into x;
    perform public.zella_extra_line_audit(x, 'billing.extra_line_dry_run', v_old, jsonb_build_object('note', 'payments are off: nothing sent to Stripe'));
    return x;
  end if;
  select * into s from public.subscriptions where business_id = x.business_id and provider = 'stripe' for update;
  if s.id is null or s.status <> 'active' or s.metadata ->> 'stripe_item' is null then raise exception 'NO_ACTIVE_SUBSCRIPTION'; end if;
  if s.billing_interval <> 'monthly' then raise exception 'YEARLY_NOT_BUILT'; end if;
  if exists (select 1 from public.billing_plan_changes c where c.subscription_id = s.id and c.status in ('preparing', 'previewed', 'confirmed', 'scheduled')
               and not (c.status = 'previewed' and c.preview_expires_at <= now())) then
    raise exception 'PLAN_CHANGE_OPEN';
  end if;
  if exists (select 1 from public.billing_extra_lines o where o.business_id = x.business_id and o.id <> x.id
               and o.status in ('preparing', 'previewed', 'confirmed', 'payment_failed', 'cancelling')) then
    if x.status = 'approved' then return x; end if;
    raise exception 'LINE_CHANGE_OPEN';
  end if;
  update public.billing_extra_lines set status = 'preparing', subscription_id = s.id, failure_code = null, proration_date = null, preview_total_minor = null,
         preview_expires_at = null, stripe_items = null, quantity_after = null, updated_at = now()
   where id = x.id returning * into x;
  perform public.zella_extra_line_next(x.id);
  select * into x from public.billing_extra_lines where id = x.id;
  return x;
end $$;

-- The line's next command: its Price (created once per business, kind and amount), then Stripe's preview.
create or replace function public.zella_extra_line_next(p_line uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare x public.billing_extra_lines; s public.subscriptions; v_price text; v_item text; v_q integer; v_items jsonb; v_t bigint;
begin
  select * into x from public.billing_extra_lines where id = p_line for update;
  if x.id is null or x.status <> 'preparing' then return null; end if;
  select * into s from public.subscriptions where id = x.subscription_id;
  v_price := (select stripe_id from public.billing_stripe_links where business_id = x.business_id and kind = 'price' and local_kind = x.kind || '_price'
                 and expected_amount_minor = x.price_cents order by created_at desc limit 1);
  if v_price is null then
    return (public.zella_billing_outbox_add(x.business_id, 'extra_price', 'price:' || x.kind || ':' || x.business_id || ':' || x.price_cents, 'POST', '/v1/prices',
      jsonb_build_object('currency', 'usd', 'unit_amount', x.price_cents, 'recurring', jsonb_build_object('interval', 'month'),
        'product_data', jsonb_build_object('name', case x.kind when 'extra_location' then 'Extra location' else 'Extra number' end),
        'metadata', jsonb_build_object('business_id', x.business_id, 'kind', x.kind)), 'extra_line', x.id)).id;
  end if;
  select count(*), max(stripe_item) into v_q, v_item from public.billing_extra_lines
   where business_id = x.business_id and stripe_price = v_price and status = 'active';
  if v_q > 0 and v_item is null then raise exception 'STRIPE_ITEM_UNKNOWN'; end if;
  v_items := case when v_q = 0 then jsonb_build_array(jsonb_build_object('price', v_price, 'quantity', 1))
                  else jsonb_build_array(jsonb_build_object('id', v_item, 'quantity', v_q + 1)) end;
  v_t := extract(epoch from now())::bigint;
  update public.billing_extra_lines set stripe_price = v_price, stripe_items = v_items, quantity_after = v_q + 1, proration_date = v_t, updated_at = now() where id = x.id;
  return (public.zella_billing_outbox_add(x.business_id, 'extra_preview', 'extra_preview:' || x.id || ':' || v_t, 'POST', '/v1/invoices/create_preview',
    jsonb_build_object('customer', public.zella_stripe_customer(x.business_id), 'subscription', s.external_subscription_id,
      'subscription_details', jsonb_build_object('items', v_items, 'proration_behavior', 'always_invoice', 'proration_date', v_t)), 'extra_line', x.id)).id;
end $$;

create or replace function public.zella_stripe_after_extra_price(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
begin
  if (r.response ->> 'unit_amount')::bigint is distinct from (r.body ->> 'unit_amount')::bigint then raise exception 'BINDING: Stripe price amount differs'; end if;
  perform public.zella_stripe_link_add(r.stripe_id, 'price', r.business_id, (r.response ->> 'livemode')::boolean, (r.body #>> '{metadata,kind}') || '_price', null, (r.body ->> 'unit_amount')::bigint);
  perform public.zella_extra_line_next(r.local_id);
end $$;

-- Stripe's preview: the exact prorated amount the business owner sees, valid 15 minutes with this proration time.
create or replace function public.zella_stripe_after_extra_preview(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare x public.billing_extra_lines;
begin
  update public.billing_extra_lines set status = 'previewed', preview_total_minor = greatest((r.response ->> 'total')::bigint, 0),
         preview_expires_at = to_timestamp((r.body #>> '{subscription_details,proration_date}')::double precision) + interval '15 minutes', updated_at = now()
   where id = r.local_id and status = 'preparing' and proration_date = (r.body #>> '{subscription_details,proration_date}')::bigint
  returning * into x;
  if x.id is null then return; end if;
  perform public.zella_notify_owners(x.business_id, 'extra_charge', 'Please confirm a charge',
    'Confirm it in Settings, Billing within 15 minutes to see the amount charged today. Nothing is charged until you confirm.', 'info', 'settings');
  perform public.zella_billing_email(x.business_id, 'E10', x.id::text, x.proration_date::text, jsonb_strip_nulls(jsonb_build_object(
    'what', public.zella_extra_line_label(x), 'amountToday', public.zella_usd_text(x.preview_total_minor), 'monthly', public.zella_usd_text(x.price_cents),
    'confirmBy', public.zella_business_time_text(x.business_id, x.preview_expires_at, true))));
end $$;

-- Stripe refused the Price, the preview or the update: nothing changed; a person sees the held command's alert.
create or replace function public.zella_stripe_failed_extra_price(r public.billing_outbox) returns void
language sql security definer set search_path = public as $$
  update public.billing_extra_lines set status = 'payment_failed', failure_code = 'STRIPE_REFUSED', updated_at = now() where id = r.local_id and status = 'preparing';
$$;
create or replace function public.zella_stripe_failed_extra_preview(r public.billing_outbox) returns void
language sql security definer set search_path = public as $$
  update public.billing_extra_lines set status = 'payment_failed', failure_code = 'STRIPE_REFUSED', updated_at = now() where id = r.local_id and status = 'preparing';
$$;
create or replace function public.zella_stripe_failed_extra_update(r public.billing_outbox) returns void
language sql security definer set search_path = public as $$
  update public.billing_extra_lines set status = 'payment_failed', updated_at = now(),
         failure_code = case when coalesce(r.response #>> '{error,type}', r.response ->> 'type') = 'card_error' then 'PAYMENT_FAILED' else 'STRIPE_REFUSED' end
   where id = r.local_id and status = 'confirmed';
$$;

-- The update was accepted: Stripe's invoice for it (paid, or open while the payment is pending).
create or replace function public.zella_stripe_after_extra_update(r public.billing_outbox) returns void
language sql security definer set search_path = public as $$
  update public.billing_extra_lines set stripe_invoice_id = coalesce(r.response #>> '{latest_invoice,id}', r.response ->> 'latest_invoice'), updated_at = now()
   where id = r.local_id and stripe_invoice_id is null and coalesce(r.response #>> '{latest_invoice,id}', r.response ->> 'latest_invoice') ~ '^in_';
$$;

create or replace function public.zella_stripe_failed_extra_pay(r public.billing_outbox) returns void
language sql security definer set search_path = public as $$
  update public.billing_extra_lines set status = 'payment_failed', failure_code = 'PAYMENT_FAILED', updated_at = now() where id = r.local_id and status = 'confirmed';
$$;

create or replace function public.zella_stripe_after_extra_void(r public.billing_outbox) returns void
language sql security definer set search_path = public as $$
  update public.billing_extra_lines set status = 'cancelled', closed_at = coalesce(closed_at, now()), updated_at = now() where id = r.local_id and status = 'cancelling';
$$;

-- ---------------------------------------------------------------------------------------------------------------
-- 4. Asking and approving
-- ---------------------------------------------------------------------------------------------------------------
-- An extra number for one of the business's open locations: the business owner (AA3, TEN-9) or a platform admin
-- with businesses.manage and a reason (AA11). Only where the plan sells it, up to the plan's most.
create or replace function public.zella_extra_number_request(p_business uuid, p_location uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare a jsonb; pr jsonb; v_n integer; x public.billing_extra_lines;
begin
  a := public.zella_location_actor(p_business, array['owner'], 'businesses.manage', p_reason);
  perform 1 from public.businesses where id = p_business for update;   -- one ask at a time per business
  if not exists (select 1 from public.locations where id = p_location and business_id = p_business and status <> 'closed') then raise exception 'LOCATION_NOT_IN_BUSINESS'; end if;
  pr := public.zella_extra_number_price(p_business);
  if pr ->> 'availability' is distinct from 'price' then raise exception 'EXTRA_NOT_AVAILABLE'; end if;
  select count(*) into v_n from public.billing_extra_lines
   where business_id = p_business and kind = 'extra_phone_number' and status not in ('rejected', 'dry_run', 'cancelled', 'ended');
  if pr ->> 'max' is not null and v_n >= (pr ->> 'max')::int then raise exception 'EXTRA_LIMIT_REACHED'; end if;
  insert into public.billing_extra_lines (business_id, kind, location_id, catalog_version, price_cents, status, reason, requested_by, requested_as)
  values (p_business, 'extra_phone_number', p_location, pr ->> 'catalog_version', (pr ->> 'price_cents')::bigint, 'requested',
          coalesce(a ->> 'reason', public.zella_admin_reason(p_reason)), auth.uid(), case when a ->> 'kind' = 'member' then 'business_owner' else 'platform_admin' end)
  returning * into x;
  perform public.zella_extra_line_audit(x, 'billing.extra_number_requested', null, jsonb_build_object('by', a ->> 'kind', 'location_id', p_location));
  return jsonb_build_object('line_id', x.id, 'status', x.status, 'price_cents', x.price_cents, 'currency', x.currency);
end $$;

-- The owner or the partner decides an extra number (AA1); never the person who asked. Approved: waiting for payment.
create or replace function public.zella_extra_line_decide(p_line uuid, p_approve boolean, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare x public.billing_extra_lines; v_reason text;
begin
  if auth.uid() is null or not public.zella_platform_is_approver(auth.uid()) or not public.zella_mfa_satisfied() then raise exception 'APPROVER_REQUIRED'; end if;
  if p_approve is null then raise exception 'DECISION_REQUIRED'; end if;
  v_reason := public.zella_admin_reason(p_reason);
  select * into x from public.billing_extra_lines where id = p_line for update;
  if x.id is null then raise exception 'NOT_FOUND'; end if;
  if x.status <> 'requested' then raise exception 'NOT_REQUESTED'; end if;
  if x.requested_by = auth.uid() then raise exception 'OWN_REQUEST'; end if;
  update public.billing_extra_lines set status = case when p_approve then 'approved' else 'rejected' end, decided_by = auth.uid(), decided_at = now(),
         pay_by = case when p_approve then now() + interval '7 days' end, closed_at = case when p_approve then null else now() end, updated_at = now()
   where id = x.id returning * into x;
  perform public.zella_extra_line_audit(x, case when p_approve then 'billing.extra_line_approved' else 'billing.extra_line_rejected' end, 'requested',
    jsonb_build_object('reason', v_reason, 'by', public.zella_platform_approver_kind(auth.uid())));
  if p_approve then x := public.zella_extra_line_begin(x.id); end if;
  return jsonb_build_object('line_id', x.id, 'status', x.status);
end $$;

-- The owner's and the partner's list of numbers waiting for a decision (paid locations: zella_location_requests).
create or replace function public.zella_extra_lines_requested(p_limit integer default 50) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null or not public.zella_platform_is_approver(auth.uid()) or not public.zella_mfa_satisfied() then raise exception 'NOT_ALLOWED'; end if;
  return jsonb_build_object('items', coalesce((select jsonb_agg(jsonb_build_object('line_id', x.id, 'business_id', x.business_id, 'business', b.name,
      'what', public.zella_extra_line_label(x), 'price_cents', x.price_cents, 'currency', x.currency, 'reason', x.reason, 'requested_as', x.requested_as,
      'requested_at', x.created_at, 'own_request', x.requested_by = auth.uid()) order by x.created_at)
    from (select * from public.billing_extra_lines where status = 'requested' order by created_at limit greatest(1, least(coalesce(p_limit, 50), 200))) x
    join public.businesses b on b.id = x.business_id), '[]'::jsonb));
end $$;

-- zella_location_request_decide, replaced (archived first): the same checks, but approving a paid extra location no
-- longer creates it. It makes its billing line, waiting for payment; the paid invoice creates the location.
create or replace function public.zella_location_request_decide(p_request uuid, p_approve boolean, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r public.location_requests; v_reason text; al jsonb; x public.billing_extra_lines;
begin
  if auth.uid() is null or not public.zella_platform_is_approver(auth.uid()) or not public.zella_mfa_satisfied() then raise exception 'APPROVER_REQUIRED'; end if;
  if p_approve is null then raise exception 'DECISION_REQUIRED'; end if;
  v_reason := public.zella_admin_reason(p_reason);
  -- the lock order an add uses (business, then its requests), so an add retiring this request never deadlocks with it
  select * into r from public.location_requests where id = p_request;
  if r.id is null then raise exception 'NOT_FOUND'; end if;
  perform 1 from public.businesses where id = r.business_id for update;
  select * into r from public.location_requests where id = p_request for update;   -- read again under both locks
  if r.status <> 'requested' then raise exception 'NOT_REQUESTED'; end if;
  if r.requested_by = auth.uid() then raise exception 'OWN_REQUEST'; end if;
  if r.expires_at <= clock_timestamp() then   -- the moment of the decision, after the locks (not the call's start)
    update public.location_requests set status = 'expired' where id = r.id;
    raise exception 'REQUEST_EXPIRED';
  end if;
  if p_approve then
    if not public.zella_location_pilot_on(r.business_id) then raise exception 'LOCATIONS_NOT_ENABLED'; end if;
    al := public.zella_location_limits(r.business_id, (public.zella_billing_plan_current(r.business_id)).tier, (public.zella_billing_plan_current(r.business_id)).locations);
    -- locations not closed plus paid locations still waiting for payment (never more approved than the plan allows)
    if not (al ->> 'extras_allowed')::boolean
       or (al ->> 'most' is not null and (select count(*) from public.locations where business_id = r.business_id and status <> 'closed')
             + (select count(*) from public.billing_extra_lines where business_id = r.business_id and kind = 'extra_location'
                  and status in ('approved', 'preparing', 'previewed', 'confirmed', 'payment_failed')) >= (al ->> 'most')::int) then
      raise exception 'LOCATION_LIMIT_REACHED';
    end if;
  end if;
  update public.location_requests set status = case when p_approve then 'approved' else 'rejected' end, decided_by = auth.uid(), decided_at = now(),
         decision_reason = v_reason where id = r.id;
  if p_approve then
    insert into public.billing_extra_lines (business_id, kind, request_id, catalog_version, price_cents, status, reason, requested_by, requested_as,
                                            decided_by, decided_at, pay_by)
    values (r.business_id, 'extra_location', r.id, (select version from public.pricing_catalog_versions where is_current), r.price_cents, 'approved', r.reason,
            r.requested_by, r.requested_as, auth.uid(), now(), now() + interval '7 days')
    returning * into x;
    x := public.zella_extra_line_begin(x.id);
  end if;
  perform public.zella_actor_audit(auth.uid(), case when p_approve then 'location.extra_approved' else 'location.extra_rejected' end,
    'location_request', r.id, r.business_id, jsonb_build_object('status', 'requested'),
    jsonb_build_object('status', case when p_approve then 'approved' else 'rejected' end, 'line_id', x.id, 'line_status', x.status, 'reason', v_reason,
                       'by', public.zella_platform_approver_kind(auth.uid()), 'price_cents', r.price_cents));
  return jsonb_build_object('result', case when p_approve then 'approved' else 'rejected' end, 'request_id', r.id, 'location_id', null,
                            'line_id', x.id, 'line_status', x.status);
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 5. The business owner: see, confirm, retry, cancel (the CRM screen; TEN-9, code verified session)
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_owner_extra_lines(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_tz text; v_plan bigint;
begin
  perform public.zella_onboarding_authorize(p_business_id, false, false);
  select b.timezone into v_tz from public.businesses b where b.id = p_business_id;
  select k.expected_amount_minor into v_plan from public.subscriptions s join public.billing_stripe_links k on k.stripe_id = s.metadata ->> 'stripe_price' and k.kind = 'price'
   where s.business_id = p_business_id and s.provider = 'stripe' and k.business_id = p_business_id;
  return jsonb_build_object('business_id', p_business_id, 'currency', 'USD', 'time_zone', v_tz, 'payments_live', public.zella_payments_live(),
    'plan_monthly_minor', v_plan, 'extras_monthly_minor', coalesce((select sum(price_cents) from public.billing_extra_lines where business_id = p_business_id and status = 'active'), 0),
    'items', coalesce((select jsonb_agg(jsonb_build_object(
        'line_id', x.id, 'kind', x.kind, 'what', public.zella_extra_line_label(x), 'location_id', x.location_id,
        'stage', case when x.status in ('approved', 'preparing', 'previewed', 'confirmed', 'payment_failed') then 'waiting_for_payment'
                      when x.status = 'requested' then 'waiting_for_approval' when x.status = 'cancelling' then 'cancelling'
                      when x.status = 'ending' and x.ends_at <= now() then 'ended' else x.status end,
        'status', case when x.status = 'previewed' and x.preview_expires_at <= now() then 'preview_expired' else x.status end,
        'reason_code', x.failure_code, 'monthly_price_minor', x.price_cents,
        'amount_today_minor', case when x.status in ('previewed', 'confirmed', 'payment_failed') then x.preview_total_minor end,
        'confirm_by', case when x.status = 'previewed' then x.preview_expires_at end, 'pay_by', x.pay_by, 'ends_at', x.ends_at,
        'pay_url', case when x.status = 'payment_failed' and x.failure_code = 'PAYMENT_NEEDS_ACTION' then
                          (select i.hosted_invoice_url from public.billing_invoices i where i.stripe_invoice_id = x.stripe_invoice_id and i.business_id = p_business_id) end,
        'can_confirm', x.status = 'previewed' and x.preview_expires_at > now(),
        'can_refresh', x.status = 'approved' or (x.status = 'previewed' and x.preview_expires_at <= now())
                       or (x.status = 'payment_failed' and (x.failure_code in ('PAYMENT_NOT_COMPLETED', 'STRIPE_REFUSED')
                                                            or (x.failure_code = 'PAYMENT_FAILED' and x.stripe_invoice_id is null))),
        'can_retry', x.status = 'payment_failed' and x.failure_code in ('PAYMENT_FAILED', 'PAYMENT_NEEDS_ACTION') and x.stripe_invoice_id is not null,
        'can_cancel', x.status in ('approved', 'preparing', 'previewed', 'confirmed', 'payment_failed'),
        'created_at', x.created_at) order by x.created_at desc)
      from (select * from public.billing_extra_lines where business_id = p_business_id
               and status in ('requested', 'approved', 'preparing', 'previewed', 'confirmed', 'payment_failed', 'cancelling', 'active', 'ending')
            union all
            (select * from public.billing_extra_lines where business_id = p_business_id and status in ('dry_run', 'cancelled', 'ended')
              order by created_at desc limit 50)) x), '[]'::jsonb));
end $$;

create or replace function public.zella_owner_extra_line_confirm(p_business_id uuid, p_line_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare x public.billing_extra_lines; s public.subscriptions; v_q integer;
begin
  perform public.zella_onboarding_authorize(p_business_id, true, true);
  if not public.zella_payments_live() then raise exception 'PAYMENTS_NOT_LIVE'; end if;
  select * into x from public.billing_extra_lines where id = p_line_id and business_id = p_business_id for update;
  if x.id is null then raise exception 'NOT_FOUND'; end if;
  if x.status = 'confirmed' then return jsonb_build_object('line_id', x.id, 'status', x.status, 'changed', false); end if;
  if x.status <> 'previewed' then raise exception 'INVALID_INPUT'; end if;
  -- read on the wall clock, after the line's lock: a confirm that waited past a deadline is refused
  if x.preview_expires_at <= clock_timestamp() or x.pay_by <= clock_timestamp() then raise exception 'PREVIEW_EXPIRED'; end if;
  if exists (select 1 from public.billing_plan_changes c where c.subscription_id = x.subscription_id and c.status in ('preparing', 'previewed', 'confirmed', 'scheduled')
               and not (c.status = 'previewed' and c.preview_expires_at <= now())) then raise exception 'PLAN_CHANGE_OPEN'; end if;
  -- the subscription must still be what the preview priced
  select count(*) into v_q from public.billing_extra_lines where business_id = x.business_id and stripe_price = x.stripe_price and status = 'active';
  if v_q + 1 <> x.quantity_after then raise exception 'PREVIEW_EXPIRED'; end if;
  select * into s from public.subscriptions where id = x.subscription_id;
  update public.billing_extra_lines set status = 'confirmed', confirmed_by = auth.uid(), confirmed_at = now(), updated_at = now() where id = x.id returning * into x;
  perform public.zella_billing_outbox_add(x.business_id, 'extra_update', 'extra:' || x.id || ':' || x.proration_date, 'POST', '/v1/subscriptions/' || s.external_subscription_id,
    jsonb_build_object('items', x.stripe_items, 'proration_behavior', 'always_invoice', 'proration_date', x.proration_date, 'payment_behavior', 'pending_if_incomplete'),
    'extra_line', x.id);
  perform public.zella_extra_line_audit(x, 'billing.extra_line_confirmed', 'previewed', jsonb_build_object('amount_today_minor', x.preview_total_minor));
  return jsonb_build_object('line_id', x.id, 'status', 'confirmed', 'changed', true);
end $$;

-- A fresh amount: a new preview after the old one expired, Stripe dropped the pending update or refused a command
-- (a card refused on the update itself, with no invoice to pay again, included).
create or replace function public.zella_owner_extra_line_refresh(p_business_id uuid, p_line_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare x public.billing_extra_lines;
begin
  perform public.zella_onboarding_authorize(p_business_id, true, true);
  if not public.zella_payments_live() then raise exception 'PAYMENTS_NOT_LIVE'; end if;
  select * into x from public.billing_extra_lines where id = p_line_id and business_id = p_business_id for update;
  if x.id is null then raise exception 'NOT_FOUND'; end if;
  if x.pay_by <= now() then raise exception 'REQUEST_EXPIRED'; end if;
  if not (x.status = 'approved' or (x.status = 'previewed' and x.preview_expires_at <= now())
          or (x.status = 'payment_failed' and (x.failure_code in ('PAYMENT_NOT_COMPLETED', 'STRIPE_REFUSED')
                                               or (x.failure_code = 'PAYMENT_FAILED' and x.stripe_invoice_id is null)))) then
    raise exception 'INVALID_INPUT';
  end if;
  x := public.zella_extra_line_begin(x.id);
  if x.status = 'approved' then raise exception 'LINE_CHANGE_OPEN'; end if;
  perform public.zella_extra_line_audit(x, 'billing.extra_line_refreshed', null, null);
  return jsonb_build_object('line_id', x.id, 'status', x.status);
end $$;

-- Pay the same invoice again after a failed card or an unfinished bank check. One command per attempt; asking again
-- while one is on its way changes nothing; Stripe never pays a paid invoice twice.
create or replace function public.zella_owner_extra_line_retry(p_business_id uuid, p_line_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare x public.billing_extra_lines;
begin
  perform public.zella_onboarding_authorize(p_business_id, true, true);
  if not public.zella_payments_live() then raise exception 'PAYMENTS_NOT_LIVE'; end if;
  select * into x from public.billing_extra_lines where id = p_line_id and business_id = p_business_id for update;
  if x.id is null then raise exception 'NOT_FOUND'; end if;
  if exists (select 1 from public.billing_outbox b where b.kind = 'extra_pay' and b.local_id = x.id and b.status in ('pending', 'sending', 'retry_wait')) then
    return jsonb_build_object('line_id', x.id, 'status', x.status, 'changed', false);
  end if;
  if x.status <> 'payment_failed' or x.failure_code not in ('PAYMENT_FAILED', 'PAYMENT_NEEDS_ACTION') or x.stripe_invoice_id is null then raise exception 'INVALID_INPUT'; end if;
  if x.pay_by <= now() then raise exception 'REQUEST_EXPIRED'; end if;
  update public.billing_extra_lines set status = 'confirmed', failure_code = null, pay_attempts = pay_attempts + 1, updated_at = now() where id = x.id returning * into x;
  perform public.zella_billing_outbox_add(x.business_id, 'extra_pay', 'extra_pay:' || x.id || ':' || x.pay_attempts, 'POST', '/v1/invoices/' || x.stripe_invoice_id || '/pay',
    '{}'::jsonb, 'extra_line', x.id);
  perform public.zella_extra_line_audit(x, 'billing.extra_line_retried', 'payment_failed', jsonb_build_object('attempt', x.pay_attempts));
  return jsonb_build_object('line_id', x.id, 'status', x.status, 'changed', true);
end $$;

-- Withdraws a line waiting for payment (the owner cancels, or 7 days pass): queued commands are cancelled and an open
-- invoice is voided at Stripe; nothing was added. Server only.
create or replace function public.zella_extra_line_withdraw(p_line uuid, p_code text) returns public.billing_extra_lines
language plpgsql security definer set search_path = public as $$
declare x public.billing_extra_lines; v_old text; v_inv text;
begin
  select * into x from public.billing_extra_lines where id = p_line for update;
  if x.id is null or x.status not in ('approved', 'preparing', 'previewed', 'confirmed', 'payment_failed') then return x; end if;
  v_old := x.status;
  update public.billing_outbox set status = 'cancelled', updated_at = now() where local_kind = 'extra_line' and local_id = x.id and status in ('pending', 'retry_wait');
  select i.status into v_inv from public.billing_invoices i where i.stripe_invoice_id = x.stripe_invoice_id;
  if x.stripe_invoice_id is not null and x.status in ('confirmed', 'payment_failed') and coalesce(v_inv, 'open') in ('draft', 'open', 'payment_failed') then
    perform public.zella_billing_outbox_add(x.business_id, 'extra_void', 'extra_void:' || x.id, 'POST', '/v1/invoices/' || x.stripe_invoice_id || '/void', '{}'::jsonb, 'extra_line', x.id);
    update public.billing_extra_lines set status = 'cancelling', failure_code = p_code, updated_at = now() where id = x.id returning * into x;
  else
    update public.billing_extra_lines set status = 'cancelled', failure_code = p_code, closed_at = now(), updated_at = now() where id = x.id returning * into x;
  end if;
  update public.location_requests set status = case when p_code = 'NOT_PAID' then 'expired' else 'cancelled' end where id = x.request_id and status = 'approved';
  perform public.zella_extra_line_audit(x, 'billing.extra_line_withdrawn', v_old, jsonb_build_object('reason_code', p_code));
  return x;
end $$;

create or replace function public.zella_owner_extra_line_cancel(p_business_id uuid, p_line_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare x public.billing_extra_lines;
begin
  perform public.zella_onboarding_authorize(p_business_id, true, true);
  select * into x from public.billing_extra_lines where id = p_line_id and business_id = p_business_id for update;
  if x.id is null then raise exception 'NOT_FOUND'; end if;
  if x.status in ('cancelled', 'cancelling') then return jsonb_build_object('line_id', x.id, 'status', x.status, 'changed', false); end if;
  if x.status not in ('approved', 'preparing', 'previewed', 'confirmed', 'payment_failed') then raise exception 'INVALID_INPUT'; end if;
  x := public.zella_extra_line_withdraw(x.id, 'CANCELLED_BY_OWNER');
  return jsonb_build_object('line_id', x.id, 'status', x.status, 'changed', true);
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 6. Stripe's answers: paid, failed, needs the bank, dropped, late
-- ---------------------------------------------------------------------------------------------------------------
-- A payment for something that will not be added: refunded through the refund flow, the item put back, alerted.
create or replace function public.zella_extra_line_refund_late(p_line uuid, o jsonb, b jsonb, p_code text) returns void
language plpgsql security definer set search_path = public as $$
declare x public.billing_extra_lines; s public.subscriptions; p public.payments; v_ref uuid; v_q integer; v_item text; v_amount bigint := coalesce((o ->> 'amount_paid')::bigint, 0);
begin
  select * into x from public.billing_extra_lines where id = p_line for update;
  select * into s from public.subscriptions where business_id = x.business_id;
  select * into p from public.payments where provider = 'stripe' and business_id = x.business_id and external_payment_id = coalesce(b ->> 'payment_intent', o ->> 'id');
  if v_amount > 0 and p.id is not null and p.external_payment_id like 'pi_%' then
    insert into public.billing_refunds (business_id, payment_id, kind, amount_minor, status, reason, decided_at)
    values (x.business_id, p.id, 'error', v_amount, 'sending', 'Paid after the extra line was withdrawn: refunded automatically (' || p_code || ')', now())
    returning id into v_ref;
    perform public.zella_billing_outbox_add(x.business_id, 'refund', 'refund:' || v_ref, 'POST', '/v1/refunds',
      jsonb_build_object('payment_intent', p.external_payment_id, 'amount', v_amount, 'metadata', jsonb_build_object('refund_id', v_ref, 'business_id', x.business_id)), 'refund', v_ref);
  end if;
  -- Stripe applied the pending update when it was paid: the item goes back to the lines that are really active
  v_item := (select l #>> '{parent,subscription_item_details,subscription_item}' from jsonb_array_elements(o #> '{lines,data}') l
              where l #>> '{parent,subscription_item_details,subscription_item}' is not null limit 1);
  select count(*) into v_q from public.billing_extra_lines where business_id = x.business_id and stripe_price = x.stripe_price and status = 'active';
  if v_item is not null then
    perform public.zella_billing_outbox_add(x.business_id, 'extra_revert', 'extra_revert:' || x.id, 'POST', '/v1/subscriptions/' || s.external_subscription_id,
      jsonb_build_object('items', jsonb_build_array(case when v_q > 0 then jsonb_build_object('id', v_item, 'quantity', v_q) else jsonb_build_object('id', v_item, 'deleted', true) end),
        'proration_behavior', 'none'), 'extra_line', x.id);
  end if;
  update public.billing_extra_lines set status = 'cancelled', failure_code = p_code, stripe_invoice_id = o ->> 'id', closed_at = coalesce(closed_at, now()), updated_at = now()
   where id = x.id returning * into x;
  perform public.zella_platform_alert('billing_extra_late_payment', 'A payment arrived for an extra that was not added',
    'It is refunded automatically and the subscription item is put back. Check the refund and the item at Stripe.', 'urgent', x.business_id,
    'extra_late:' || x.id, jsonb_build_object('line_id', x.id, 'invoice', o ->> 'id', 'amount_minor', v_amount, 'refund_id', v_ref, 'reason_code', p_code));
  perform public.zella_extra_line_audit(x, 'billing.extra_line_late_payment_refunded', null, jsonb_build_object('amount_minor', v_amount, 'refund_id', v_ref, 'invoice', o ->> 'id'));
end $$;

-- invoice.paid, billing_reason subscription_update, with an extra line's Price: the confirmed line, paid at the
-- previewed amount, with only this line's Price of this business.
create or replace function public.zella_stripe_grant_extra_line(o jsonb, b jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare v_biz uuid := (b ->> 'business_id')::uuid; x public.billing_extra_lines; r public.location_requests; l jsonb; v_price text; v_prices text[] := '{}'; v_item text; v_loc uuid;
  al jsonb;
begin
  for l in select * from jsonb_array_elements(o #> '{lines,data}') loop
    v_price := coalesce(l #>> '{pricing,price_details,price}', l #>> '{price,id}');
    if not exists (select 1 from public.billing_stripe_links k where k.stripe_id = v_price and k.kind = 'price' and k.business_id = v_biz
                     and k.local_kind in ('extra_location_price', 'extra_phone_number_price')) then
      raise exception 'BINDING: a line that is not an extra line price of this business';
    end if;
    v_prices := v_prices || v_price;
    v_item := coalesce(v_item, l #>> '{parent,subscription_item_details,subscription_item}');
  end loop;
  -- a second event for this invoice: already added, nothing again (BIL-3)
  if exists (select 1 from public.billing_extra_lines where business_id = v_biz and stripe_invoice_id = o ->> 'id' and status in ('active', 'ending', 'ended', 'cancelled')
               and (status <> 'cancelled' or failure_code in ('LATE_PAYMENT_REFUNDED', 'LOCATION_NOT_CREATED'))) then
    return;
  end if;
  select * into x from public.billing_extra_lines where business_id = v_biz and status in ('confirmed', 'payment_failed') and stripe_price = any (v_prices)
     and (stripe_invoice_id is null or stripe_invoice_id = o ->> 'id') order by confirmed_at desc nulls last limit 1 for update;
  if x.id is null then
    -- paid after the line was withdrawn (never paid in 7 days, or cancelled): refunded, never added
    select * into x from public.billing_extra_lines where business_id = v_biz and status in ('cancelling', 'cancelled') and stripe_price = any (v_prices)
       and (stripe_invoice_id = o ->> 'id' or (stripe_invoice_id is null and confirmed_at is not null)) order by updated_at desc limit 1 for update;
    if x.id is null then raise exception 'BINDING: an extra line invoice with no line waiting for it'; end if;
    perform public.zella_extra_line_refund_late(x.id, o, b, 'LATE_PAYMENT_REFUNDED');
    return;
  end if;
  if (o ->> 'total')::bigint is distinct from x.preview_total_minor then raise exception 'BINDING: invoice total % but the preview said %', o ->> 'total', x.preview_total_minor; end if;
  if exists (select 1 from unnest(v_prices) p where p <> x.stripe_price) then raise exception 'BINDING: a line that is not this extra line''s price'; end if;
  v_loc := x.location_id;
  if x.kind = 'extra_location' then
    select * into r from public.location_requests where id = x.request_id for update;
    perform 1 from public.businesses where id = v_biz for update;
    al := public.zella_location_limits(v_biz, (public.zella_billing_plan_current(v_biz)).tier, (public.zella_billing_plan_current(v_biz)).locations);
    begin
      if al ->> 'most' is not null and (select count(*) from public.locations where business_id = v_biz and status <> 'closed') >= (al ->> 'most')::int then
        raise exception 'LOCATION_LIMIT_REACHED';
      end if;
      v_loc := public.zella_location_create(v_biz, r.name, r.time_zone, r.address, r.copy_from, r.requested_by, true);
    exception when raise_exception or unique_violation then
      perform public.zella_extra_line_refund_late(x.id, o, b, 'LOCATION_NOT_CREATED');
      return;
    end;
    update public.location_requests set location_id = v_loc where id = r.id;
    perform public.zella_actor_audit(null, 'location.extra_added', 'location', v_loc, v_biz, null,
      jsonb_build_object('status', 'setting_up', 'request_id', r.id, 'line_id', x.id, 'by', 'paid_invoice'));
  end if;
  update public.billing_extra_lines set status = 'active', location_id = v_loc, stripe_invoice_id = o ->> 'id', stripe_item = coalesce(v_item, stripe_item),
         failure_code = null, activated_at = now(), updated_at = now()
   where id = x.id returning * into x;
  perform public.zella_extra_line_audit(x, 'billing.extra_line_added', 'confirmed', jsonb_build_object('paid_minor', (o ->> 'amount_paid')::bigint, 'invoice', o ->> 'id'));
  perform public.zella_notify_owners(v_biz, 'extra_added', 'Added to your plan', public.zella_extra_line_label(x) || ' is on your plan now and on every monthly bill.', 'info', 'settings');
  perform public.zella_billing_email(v_biz, 'E11', x.id::text, '1', jsonb_strip_nulls(jsonb_build_object('what', public.zella_extra_line_label(x),
    'monthly', public.zella_usd_text(x.price_cents), 'newTotal', public.zella_usd_text(public.zella_extra_monthly_total(v_biz)),
    'date', public.zella_business_time_text(v_biz, x.activated_at, false))));
end $$;

-- zella_stripe_grant_subscription_update: routes a paid subscription update to the extra line grant when its lines carry
-- an extra Price of this business, else to the plan change grant (the earlier function, renamed, body unchanged).
create or replace function public.zella_stripe_grant_subscription_update(o jsonb, b jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from jsonb_array_elements(coalesce(o #> '{lines,data}', '[]'::jsonb)) l
               join public.billing_stripe_links k on k.stripe_id = coalesce(l #>> '{pricing,price_details,price}', l #>> '{price,id}')
              where k.kind = 'price' and k.business_id = (b ->> 'business_id')::uuid and k.local_kind in ('extra_location_price', 'extra_phone_number_price')) then
    perform public.zella_stripe_grant_extra_line(o, b);
  else
    perform public.zella_stripe_grant_plan_change_paid(o, b);
  end if;
end $$;

-- An invoice for an extra line whose payment failed: nothing changes; the line says why (PAYMENT_FAILED).
create or replace function public.zella_extra_line_invoice_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'payment_failed' and new.billing_reason = 'subscription_update' then
    update public.billing_extra_lines x set status = 'payment_failed', failure_code = 'PAYMENT_FAILED', stripe_invoice_id = coalesce(x.stripe_invoice_id, new.stripe_invoice_id), updated_at = now()
     where x.business_id = new.business_id and x.status = 'confirmed' and (x.stripe_invoice_id is null or x.stripe_invoice_id = new.stripe_invoice_id)
       and x.stripe_price in (select l ->> 'price' from jsonb_array_elements(new.lines) l);
  end if;
  return null;
end $$;
drop trigger if exists zella_extra_line_invoice on public.billing_invoices;
create trigger zella_extra_line_invoice after insert or update of status on public.billing_invoices for each row execute function public.zella_extra_line_invoice_trg();

-- invoice.payment_action_required, replaced (archived first): the same handling, then the line says the bank is
-- waiting for the owner (PAYMENT_NEEDS_ACTION).
create or replace function public.zella_stripe_on_invoice_payment_action_required(e public.billing_events, o jsonb) returns text
language plpgsql security definer set search_path = public as $$
declare v text;
begin
  v := public.zella_stripe_payment_problem(e, o, 'action');
  update public.billing_extra_lines set failure_code = 'PAYMENT_NEEDS_ACTION', updated_at = now() where stripe_invoice_id = o ->> 'id' and status = 'payment_failed';
  return v;
end $$;

-- customer.subscription.pending_update_expired: the plan change's handling (renamed, body unchanged), then a line whose
-- update Stripe dropped unpaid says so (PAYMENT_NOT_COMPLETED); nothing was added; a fresh amount may follow.
create or replace function public.zella_stripe_on_customer_subscription_pending_update_expired(e public.billing_events, o jsonb) returns text
language plpgsql security definer set search_path = public as $$
declare v text; l public.billing_stripe_links := public.zella_stripe_link(o ->> 'id', 'subscription'); x public.billing_extra_lines;
begin
  v := public.zella_stripe_pending_expired_plan_change(e, o);
  if v in ('older') or l.stripe_id is null then return v; end if;
  select * into x from public.billing_extra_lines y where y.business_id = l.business_id and y.status in ('confirmed', 'payment_failed')
     and exists (select 1 from public.billing_outbox b where b.kind = 'extra_update' and b.local_id = y.id and b.status = 'sent' and b.updated_at <= e.event_created_at)
     and exists (select 1 from public.subscriptions s where s.id = y.subscription_id and s.external_subscription_id = o ->> 'id')
   order by y.created_at desc limit 1 for update;
  if x.id is null then return v; end if;
  update public.billing_extra_lines set status = 'payment_failed', failure_code = 'PAYMENT_NOT_COMPLETED', updated_at = now() where id = x.id;
  perform public.zella_notify_owners(x.business_id, 'extra_charge', 'Nothing was added',
    'The payment for ' || public.zella_extra_line_label(x) || ' was not completed, so nothing was added and nothing extra was charged.', 'warning', 'settings');
  update public.billing_events set business_id = l.business_id where id = e.id;
  return 'applied';
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 7. Ending at the period end, and the 7 day limit (database job)
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_extra_line_end(p_line uuid, p_reason text) returns public.billing_extra_lines
language plpgsql security definer set search_path = public as $$
declare x public.billing_extra_lines; s public.subscriptions; v_q integer;
begin
  select * into x from public.billing_extra_lines where id = p_line for update;
  if x.id is null or x.status <> 'active' then return x; end if;
  -- a change of this Price is waiting at Stripe: its quantity would undo this one; end it once that is settled
  if exists (select 1 from public.billing_extra_lines o where o.business_id = x.business_id and o.stripe_price = x.stripe_price and o.status in ('confirmed', 'payment_failed', 'cancelling')) then
    raise exception 'EXTRA_CHARGE_PENDING';
  end if;
  -- one release at a time per business (the same order as the paid grant: the line, then the business), so this count
  -- sees an end another release just committed and two releases never both send the same quantity
  perform 1 from public.businesses where id = x.business_id for update;
  select * into s from public.subscriptions where id = x.subscription_id;
  update public.billing_extra_lines set status = 'ending', ended_by = auth.uid(), end_reason = left(btrim(p_reason), 300), updated_at = now(),
         ends_at = coalesce(s.current_period_end, (public.zella_billing_period_bounds(x.business_id, now()) ->> 'to')::timestamptz)
   where id = x.id returning * into x;
  select count(*) into v_q from public.billing_extra_lines where business_id = x.business_id and stripe_price = x.stripe_price and status = 'active';
  if x.stripe_item is not null then
    -- paid to the period end already: the quantity drops now without proration (no refund, not on later bills)
    perform public.zella_billing_outbox_add(x.business_id, 'extra_end', 'extra_end:' || x.id, 'POST', '/v1/subscriptions/' || s.external_subscription_id,
      jsonb_build_object('items', jsonb_build_array(case when v_q > 0 then jsonb_build_object('id', x.stripe_item, 'quantity', v_q) else jsonb_build_object('id', x.stripe_item, 'deleted', true) end),
        'proration_behavior', 'none'), 'extra_line', x.id);
  else
    perform public.zella_platform_alert('billing_extra_end_manual', 'An extra line ended but its Stripe item is not known',
      'Lower the item at Stripe by hand so the next bill does not include it.', 'urgent', x.business_id, 'extra_end:' || x.id, jsonb_build_object('line_id', x.id));
  end if;
  perform public.zella_extra_line_audit(x, 'billing.extra_line_ending', 'active', jsonb_build_object('ends_at', x.ends_at, 'reason', x.end_reason));
  perform public.zella_billing_email(x.business_id, 'E12', x.id::text, '1', jsonb_strip_nulls(jsonb_build_object('what', public.zella_extra_line_label(x),
    'endDate', public.zella_business_time_text(x.business_id, x.ends_at, false))));
  return x;
end $$;

-- Closing a paid extra location ends its line at the period end (LO5); pausing changes nothing (AA18).
create or replace function public.zella_extra_line_location_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare v uuid;
begin
  if new.status = 'closed' and old.status <> 'closed' and new.is_extra then
    select id into v from public.billing_extra_lines where location_id = new.id and kind = 'extra_location' and status = 'active';
    if v is not null then perform public.zella_extra_line_end(v, coalesce(new.close_reason, 'Location closed')); end if;
  end if;
  return null;
end $$;
drop trigger if exists zella_extra_line_location on public.locations;
create trigger zella_extra_line_location after update of status on public.locations for each row execute function public.zella_extra_line_location_trg();

-- The business owner (or a platform admin with businesses.manage and a reason) releases an extra number: active ends
-- at the period end; one still waiting for payment is withdrawn.
create or replace function public.zella_extra_number_release(p_line_id uuid, p_reason text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare x public.billing_extra_lines; a jsonb;
begin
  select * into x from public.billing_extra_lines where id = p_line_id;
  if x.id is null or x.kind <> 'extra_phone_number' then raise exception 'NOT_ALLOWED'; end if;
  a := public.zella_location_actor(x.business_id, array['owner'], 'businesses.manage', p_reason);
  if x.status = 'active' then
    x := public.zella_extra_line_end(x.id, coalesce(a ->> 'reason', 'Number released'));
  elsif x.status in ('approved', 'preparing', 'previewed', 'confirmed', 'payment_failed') then
    x := public.zella_extra_line_withdraw(x.id, 'CANCELLED_BY_OWNER');
  else
    raise exception 'NOT_ACTIVE';
  end if;
  return jsonb_build_object('line_id', x.id, 'status', x.status, 'ends_at', x.ends_at);
end $$;

-- Hourly (ARC-5): a line still waiting for payment at pay_by is cancelled NOT_PAID, its open invoice voided, and the
-- owners told nothing was added; lines past their end are ended. Returns how many lines it changed.
create or replace function public.zella_extra_line_expire_due() returns integer
language plpgsql security definer set search_path = public as $$
declare v uuid; x public.billing_extra_lines; n integer := 0; v_ended integer;
begin
  for v in select id from public.billing_extra_lines where status in ('approved', 'preparing', 'previewed', 'confirmed', 'payment_failed') and pay_by <= now()
             order by pay_by limit 200 for update skip locked loop
    x := public.zella_extra_line_withdraw(v, 'NOT_PAID');
    perform public.zella_billing_email(x.business_id, 'E13', x.id::text, '1', jsonb_strip_nulls(jsonb_build_object('what', public.zella_extra_line_label(x),
      'date', public.zella_business_time_text(x.business_id, x.pay_by, false))));
    n := n + 1;
  end loop;
  update public.billing_extra_lines set status = 'ended', closed_at = now(), updated_at = now() where status = 'ending' and ends_at <= now();
  get diagnostics v_ended = row_count;
  return n + v_ended;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 8. Monthly bills and the subscription record (replaced, archived first)
-- ---------------------------------------------------------------------------------------------------------------
-- zella_stripe_bind_lines: as before, and a line with this business's extra Price is ours at its amount, never more
-- units than lines sold and not yet ended (BIL-4).
create or replace function public.zella_stripe_bind_lines(o jsonb, p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare x jsonb; l public.billing_stripe_links; v_item text; v_price text; v_sum bigint := 0; v_out jsonb := '{}'::jsonb; v_units jsonb := '{}'::jsonb;
begin
  for x in select * from jsonb_array_elements(coalesce(o #> '{lines,data}', '[]'::jsonb)) loop
    v_item := coalesce(x #>> '{parent,invoice_item_details,invoice_item}', x ->> 'invoice_item');
    v_price := coalesce(x #>> '{pricing,price_details,price}', x #>> '{price,id}');
    if v_item is not null then
      select * into l from public.billing_stripe_links where stripe_id = v_item and kind = 'invoice_item';
      -- signed: an item we created for +N never matches a credit of -N
      if l.stripe_id is null or l.business_id <> p_business_id or l.expected_amount_minor is distinct from (x ->> 'amount')::bigint then
        raise exception 'BINDING: invoice item % is not ours at this amount', v_item;
      end if;
    elsif v_price is not null then
      select * into l from public.billing_stripe_links where stripe_id = v_price and kind = 'price';
      if l.local_kind in ('extra_location_price', 'extra_phone_number_price') then
        if l.business_id <> p_business_id or (x ->> 'amount')::bigint <> l.expected_amount_minor * coalesce((x ->> 'quantity')::bigint, 1)
           or coalesce((x ->> 'quantity')::bigint, 1) > (select count(*) from public.billing_extra_lines e where e.business_id = p_business_id and e.stripe_price = v_price
                                                            and e.status in ('active', 'ending')) then
          raise exception 'BINDING: extra line price % is not ours at this amount and quantity', v_price;
        end if;
        -- every line of this Price on the invoice together: never more units than sold
        v_units := v_units || jsonb_build_object(v_price, coalesce((v_units ->> v_price)::bigint, 0) + coalesce((x ->> 'quantity')::bigint, 1));
        if (v_units ->> v_price)::bigint > (select count(*) from public.billing_extra_lines e where e.business_id = p_business_id and e.stripe_price = v_price
                                             and e.status in ('active', 'ending')) then
          raise exception 'BINDING: extra line price % billed for more units than sold', v_price;
        end if;
      else
        if l.stripe_id is null or l.business_id <> p_business_id or l.local_kind is distinct from 'plan_price'
           or (x ->> 'amount')::bigint <> l.expected_amount_minor * coalesce((x ->> 'quantity')::bigint, 1) then
          raise exception 'BINDING: line price % is not our plan price at this amount', v_price;
        end if;
        v_out := jsonb_build_object('plan_version_id', l.local_id, 'start', x #>> '{period,start}', 'end', x #>> '{period,end}');
      end if;
    else
      raise exception 'BINDING: an invoice line we did not create';
    end if;
    v_sum := v_sum + (x ->> 'amount')::bigint;
  end loop;
  if coalesce((o #>> '{lines,has_more}')::boolean, false) then raise exception 'BINDING: invoice lines not complete'; end if;
  if v_sum <> (o ->> 'total')::bigint then raise exception 'BINDING: lines add up to % but the total is %', v_sum, o ->> 'total'; end if;
  return v_out;
end $$;

-- zella_stripe_on_customer_subscription_updated: as before, but the item recorded is the PLAN's (its Price linked as
-- plan_price), not whichever comes first, the extra items' ids are kept on their lines, and the saved card's brand and
-- last 4 digits are kept for the billing emails (the worker fetches the subscription with its payment method).
create or replace function public.zella_stripe_on_customer_subscription_updated(e public.billing_events, o jsonb) returns text
language plpgsql security definer set search_path = public as $$
declare l public.billing_stripe_links := public.zella_stripe_link(o ->> 'id', 'subscription'); s public.subscriptions; v_to text; v_plan jsonb; i jsonb;
begin
  if l.stripe_id is null then raise exception 'WAITING: subscription % is not linked yet', o ->> 'id'; end if;
  select * into s from public.subscriptions where business_id = l.business_id for update;
  if s.id is null then raise exception 'WAITING: no local subscription'; end if;
  if s.external_subscription_id is distinct from o ->> 'id' then return 'ignored'; end if;   -- an earlier, replaced Stripe subscription
  if s.billing_event_at is not null and e.event_created_at < s.billing_event_at then return 'older'; end if;
  select it into v_plan from jsonb_array_elements(coalesce(o #> '{items,data}', '[]'::jsonb)) it
   where exists (select 1 from public.billing_stripe_links k where k.stripe_id = coalesce(it #>> '{price,id}', it ->> 'price') and k.kind = 'price'
                   and k.business_id = l.business_id and k.local_kind = 'plan_price') limit 1;
  if v_plan is null and jsonb_array_length(coalesce(o #> '{items,data}', '[]'::jsonb)) = 1 then v_plan := o #> '{items,data,0}'; end if;
  -- the saved card's brand and last 4 digits only, when Stripe sent the payment method (never more, NN-9)
  update public.subscriptions set metadata = (case when jsonb_typeof(o -> 'default_payment_method') = 'object' then metadata - 'card_brand' - 'card_last4' else metadata end)
           || jsonb_strip_nulls(jsonb_build_object('card_brand', left(o #>> '{default_payment_method,card,brand}', 20),
                                                   'card_last4', substring(o #>> '{default_payment_method,card,last4}' from '^[0-9]{4}$')))
   where id = s.id;
  update public.subscriptions set metadata = metadata || jsonb_strip_nulls(jsonb_build_object('stripe_status', o ->> 'status',
           'cancel_at_period_end', (o ->> 'cancel_at_period_end')::boolean, 'stripe_trial_end', o ->> 'trial_end',
           'default_payment_method', coalesce(o #>> '{default_payment_method,id}', o ->> 'default_payment_method'),
           'stripe_item', v_plan ->> 'id', 'stripe_price', coalesce(v_plan #>> '{price,id}', v_plan ->> 'price'))),
         billing_event_at = greatest(coalesce(billing_event_at, e.event_created_at), e.event_created_at), updated_at = now()
   where id = s.id;
  for i in select * from jsonb_array_elements(coalesce(o #> '{items,data}', '[]'::jsonb)) loop
    update public.billing_extra_lines set stripe_item = i ->> 'id', updated_at = now()
     where business_id = l.business_id and stripe_price = coalesce(i #>> '{price,id}', i ->> 'price') and stripe_item is null and status in ('active', 'ending');
  end loop;
  v_to := case o ->> 'status' when 'past_due' then 'past_due' when 'unpaid' then 'past_due' else null end;   -- active comes only from a paid invoice
  if v_to is not null and s.status <> v_to and public.zella_subscription_transition_ok(s.status, v_to) then
    update public.subscriptions set status = v_to, past_due_since = coalesce(past_due_since, now()) where id = s.id;
  end if;
  perform public.zella_stripe_cancel_check(e, o);   -- the owner's latest cancel choice against Stripe's
  -- a scheduled downgrade has taken effect once Stripe bills its lower Price: it is finished, and no longer blocks a change
  update public.billing_plan_changes c set status = 'applied', updated_at = now()
   where c.subscription_id = s.id and c.status = 'scheduled'
     and exists (select 1 from public.billing_stripe_links k where k.local_id = c.to_plan_id and k.local_kind = 'plan_price'
                  and k.stripe_id = coalesce(v_plan #>> '{price,id}', v_plan ->> 'price'));
  update public.billing_events set business_id = l.business_id, subscription_id = s.id where id = e.id;
  return 'applied';
end $$;

-- zella_stripe_after_schedule: as before, and both phases keep the business's active extra items (a schedule's
-- phase lists every item; without them a downgrade would drop paid lines).
create or replace function public.zella_stripe_after_schedule(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare c public.billing_plan_changes; s public.subscriptions; v_old text; v_new text; v_extra jsonb;
begin
  select * into c from public.billing_plan_changes where id = r.local_id for update;
  if r.path = '/v1/subscription_schedules' then
    perform public.zella_stripe_link_add(r.stripe_id, 'schedule', r.business_id, (r.response ->> 'livemode')::boolean, 'plan_change', c.id, null);
    select * into s from public.subscriptions where id = c.subscription_id;
    v_old := (select stripe_id from public.billing_stripe_links where local_id = c.from_plan_id and local_kind = 'plan_price');
    v_new := (select stripe_id from public.billing_stripe_links where local_id = c.to_plan_id and local_kind = 'plan_price');
    v_extra := coalesce((select jsonb_agg(jsonb_build_object('price', p, 'quantity', q) order by p)
                           from (select stripe_price p, count(*) q from public.billing_extra_lines where business_id = c.business_id and status = 'active' group by stripe_price) t), '[]'::jsonb);
    update public.billing_plan_changes set stripe_schedule_id = r.stripe_id, updated_at = now() where id = c.id;
    perform public.zella_billing_outbox_add(c.business_id, 'schedule', 'downgrade:' || c.id || ':phases', 'POST', '/v1/subscription_schedules/' || r.stripe_id,
      jsonb_build_object('end_behavior', 'release', 'phases', jsonb_build_array(
        jsonb_build_object('items', jsonb_build_array(jsonb_build_object('price', v_old, 'quantity', 1)) || v_extra, 'start_date', extract(epoch from s.current_period_start)::bigint, 'end_date', extract(epoch from s.current_period_end)::bigint),
        jsonb_build_object('items', jsonb_build_array(jsonb_build_object('price', v_new, 'quantity', 1)) || v_extra, 'iterations', 1))), 'plan_change', c.id);
  else
    update public.billing_plan_changes set status = 'scheduled', updated_at = now() where id = c.id and status = 'preparing';
    perform public.zella_notify_owners(c.business_id, 'plan_downgrade', 'Your plan changes at your next renewal', 'Your current plan stays until the end of this period.', 'info', 'settings');
  end if;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 9. Who may run what (SEC-6, SEC-7)
-- ---------------------------------------------------------------------------------------------------------------
do $$ declare f text; begin
  foreach f in array array['zella_business_time_text(uuid,timestamptz,boolean)', 'zella_extra_line_label(billing_extra_lines)', 'zella_extra_number_price(uuid)',
    'zella_extra_monthly_total(uuid)', 'zella_extra_line_audit(billing_extra_lines,text,text,jsonb)', 'zella_extra_line_begin(uuid)', 'zella_extra_line_next(uuid)',
    'zella_stripe_after_extra_price(billing_outbox)', 'zella_stripe_after_extra_preview(billing_outbox)', 'zella_stripe_failed_extra_price(billing_outbox)',
    'zella_stripe_failed_extra_preview(billing_outbox)', 'zella_stripe_failed_extra_update(billing_outbox)', 'zella_stripe_after_extra_update(billing_outbox)',
    'zella_stripe_failed_extra_pay(billing_outbox)', 'zella_stripe_after_extra_void(billing_outbox)', 'zella_extra_line_withdraw(uuid,text)',
    'zella_extra_line_refund_late(uuid,jsonb,jsonb,text)', 'zella_stripe_grant_extra_line(jsonb,jsonb)', 'zella_stripe_grant_subscription_update(jsonb,jsonb)',
    'zella_extra_line_invoice_trg()', 'zella_stripe_on_invoice_payment_action_required(billing_events,jsonb)',
    'zella_stripe_on_customer_subscription_pending_update_expired(billing_events,jsonb)', 'zella_extra_line_end(uuid,text)', 'zella_extra_line_location_trg()',
    'zella_extra_line_expire_due()', 'zella_stripe_bind_lines(jsonb,uuid)', 'zella_stripe_on_customer_subscription_updated(billing_events,jsonb)',
    'zella_stripe_after_schedule(billing_outbox)'] loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
  foreach f in array array['zella_extra_number_request(uuid,uuid,text)', 'zella_extra_line_decide(uuid,boolean,text)', 'zella_extra_lines_requested(integer)',
    'zella_owner_extra_lines(uuid)', 'zella_owner_extra_line_confirm(uuid,uuid)', 'zella_owner_extra_line_refresh(uuid,uuid)', 'zella_owner_extra_line_retry(uuid,uuid)',
    'zella_owner_extra_line_cancel(uuid,uuid)', 'zella_extra_number_release(uuid,text)', 'zella_location_request_decide(uuid,boolean,text)'] loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated, service_role', f);
  end loop;
end $$;
revoke all on function public.zella_location_request_decide(uuid, boolean, text) from service_role;   -- as the file it replaces had it

do $$ begin
  if to_regclass('cron.job') is not null then   -- read cron.job only once it is known to exist
    if not exists (select 1 from cron.job where jobname = 'zella_extra_line_expire_due') then
      perform cron.schedule('zella_extra_line_expire_due', '41 * * * *', 'select public.zella_extra_line_expire_due()');
    end if;
  end if;
end $$;

commit;
