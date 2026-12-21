-- Zella Voice: self sign-up on the web, part 3 (payment): ARCHITECTURE §10.21 step 8 and §10.21.13 build step 3
-- (D-320, D-321, D-323, D-329, D-333). Rules NN-3 (live switches: payments_live and self_signup_live), NN-9 (card data
-- never reaches Zella Voice), PRV-6 (consent recorded), TEN-2.
-- Purpose: an applicant whose sign-up is reviewed pays the plan, the setup fee and the monthly add-ons they chose, in our
-- page, with Stripe's Payment Element and Express Checkout (Apple Pay, Google Pay). Never a trial (D-79), no identity
-- lock first (D-321: the ID check comes after payment), automatic payment on (D-329, the approved words), and the full
-- refund promise if Zella Voice declines (D-323), kept with the consent.
-- The Stripe path (decided from Stripe's own documentation, 21 Dec 2026): a Checkout Session in subscription mode with
-- the setup fee as a one time line, shown in our page (ui_mode custom, the name our pinned API version 2025-09-30.clover
-- uses for what newer versions call elements). It is what the onboarding Pay step already uses, and Stripe documents
-- the Payment Element and the Express Checkout Element on the same Checkout Session. So this file reuses the whole
-- applied billing chain: billing_checkouts, the outbox, the after-send hooks, the checkout.session.completed handler and
-- the first invoice's binding. It adds only:
--   1. signup_checkouts: links a checkout to the application it pays for, with the priced choice (the quote), the
--      agreement's sha256 and the refund promise's words. Server only (no app user reads it).
--   2. billing_checkout_plan_addons: the monthly add-ons the applicant chose (a recurring line each, at the price list
--      version the plan was chosen on). Server only.
--   3. zella_signup_checkout_quote(application): the price, from the server only (the plan at the application's pinned
--      price list version, the setup fee, each add-on at its price for that plan, times 12 for yearly).
--   4. zella_signup_checkout_start(key, expected_total), for the signed in applicant when the page opens: their own
--      reviewed application only (zella_signup_gate: the switch, a signed in user, the per user limits and lock),
--      payments live, the review not stale, the total the page showed still the server's (else PRICE_CHANGED). Makes
--      the plan's business_plans row for the draft business (from the price list, never typed), one billing_checkouts
--      row per priced choice (mode pay, never trial; the same choice reloaded gets the same checkout), the add-on lines
--      and the link. No agreement yet: Stripe's form shows on arrival, and nothing can be paid on it until 4b. A
--      different choice while an earlier session is open expires that one at Stripe first.
--   4b. zella_signup_checkout_agree(consent_hash, expected_total), when the applicant presses Pay (or a wallet's
--      button), before Stripe's confirm: the approved automatic payment words exactly (D-329), the price again (the
--      open checkout's own quote, the server's now and the total shown must all agree, else PRICE_CHANGED), then the
--      consent record for this checkout (the words, the amount today, the renewal, the add-ons, the refund promise).
--   5. zella_signup_checkout_continue(checkout, livemode), server only: the next Stripe command (customer, product, the
--      plan price, the setup fee price, each add-on's recurring price, then the session), each from the outbox with its
--      stored body and key (local_kind signup_checkout, so the applied onboarding continue never touches it).
--   6. zella_signup_checkout_status(), for the signed in applicant: their checkout's state and the amounts.
--   7. A trigger on billing_checkouts: when the first invoice's binding marks the checkout paid (only from Stripe's
--      verified invoice.paid, zella_stripe_grant_subscription_create), the application becomes paid, only when the
--      agreement was recorded for that checkout (4b). Paid without it: the application is held (payment needs review,
--      never on to the checklist) and Zella Voice's owners get an urgent alert. Nothing else makes it paid.
--   8. zella_stripe_grant_subscription_create (production's 29290a15...): its binding also accepts the add-on lines this
--      checkout recorded (plan_addon_price), so a sign-up with add-ons can be confirmed. One clause added, nothing else
--      changes; the original is archived for the exact rollback.
-- Who can do what: preview, start, agree and status for signed in users (each checks the caller's own application); everything else
-- server only. Version guard (DB-3): the replaced function is production's version or exactly this file's; every new
-- function absent or this file's; otherwise VERSION_MISMATCH and nothing changes. Read committed only, under the
-- zella_schema_change and zella_billing_chain locks. Safe to run twice.
-- Needs, applied first: sql/zella_self_signup.sql, sql/zella_renewal_checkout.sql (zella_renewal_plan_values) and
-- sql/zella_autopay_consent.sql (zella_billing_autopay_consent_text).
-- Verify: tests/signup_checkout/run.sh (isolated database only). Rollback: sql/rollback/zella_signup_checkout_rollback.sql.
-- Needs the owner's approval before it is applied to production (NN-4); nothing here turns a switch on.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;

do $$
declare d text; s constant text := 'public.zella_stripe_grant_subscription_create(jsonb,jsonb)';
  v_from constant text := '29290a1596d10b6e9bd9a83acc886ef9'; v_to constant text := '9f700502f42e37fcdfd92e5b4995d83a';
  a_txt text; a_md5 text; v_have boolean; f record;
  owned constant jsonb := '{
    "public.zella_signup_refund_promise()": "b81436b240e24876743ac851f4d0e3c3",
    "public.zella_signup_checkout_quote(public.signup_applications)": "1dcfcc334b9bbf2890d171198506e9d9",
    "public.zella_signup_checkout_start(text,bigint)": "8f8ee346c15ecafcd6b0fd4069b06ecd",
    "public.zella_signup_checkout_continue(uuid,boolean)": "a5a01add7c11336234e4cf7d49009107",
    "public.zella_signup_checkout_status()": "cdf204d1ebb7e3df325a9e1ebc3c45a6",
    "public.zella_signup_checkout_preview()": "93ba6d2311c1833494296a05c2b87b3d",
    "public.zella_signup_checkout_agree(text,bigint)": "cfebc7cf8c0fd46d5ce2ce481e1c56bc",
    "public.zella_signup_on_checkout_paid()": "34273e2a218ede1e3af7695864a67686"
  }';
begin
  foreach d in array array['public.zella_signup_gate(text,integer)', 'public.zella_signup_audit(public.signup_applications,text,jsonb)',
      'public.zella_renewal_plan_values(text,text,text)', 'public.zella_billing_autopay_consent_text(boolean)',
      'public.zella_billing_consent_check(text,text)', 'public.zella_billing_consent_record(uuid,text,uuid,text,text,bigint,boolean,bigint,jsonb)',
      'public.zella_billing_outbox_add(uuid,text,text,text,text,jsonb,text,uuid)', 'public.zella_payments_live()', 'public.zella_setting(text,jsonb)',
      'public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)'] loop
    if to_regprocedure(d) is null then
      raise exception 'VERSION_MISMATCH: % is missing (apply sql/zella_self_signup.sql, sql/zella_renewal_checkout.sql and sql/zella_autopay_consent.sql first)', d;
    end if;
  end loop;
  if md5(pg_get_functiondef('public.zella_billing_consent_record(uuid,text,uuid,text,text,bigint,boolean,bigint,jsonb)'::regprocedure)) <> '6567947a4f7b20d20743f42281308f1e' then
    raise exception 'VERSION_MISMATCH: zella_billing_consent_record is not the version this file was written for';
  end if;
  if to_regclass('public.signup_applications') is null or to_regclass('public.billing_checkouts') is null or to_regclass('public.zella_function_archive') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_self_signup.sql and the billing chain first';
  end if;
  -- every function this file owns: absent, or exactly this file's version
  for f in select key, value from jsonb_each_text(owned) loop
    if to_regprocedure(f.key) is not null and md5(pg_get_functiondef(f.key::regprocedure)) <> f.value then
      raise exception 'VERSION_MISMATCH: % is not this file''s version (md5 %)', f.key, md5(pg_get_functiondef(f.key::regprocedure));
    end if;
  end loop;
  -- the one replaced function: production's version (archived now) or this file's (its archive must be there)
  if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
  d := pg_get_functiondef(s::regprocedure);
  select md5(a.definition), a.definition_md5 into a_txt, a_md5 from public.zella_function_archive a where a.migration = 'zella_signup_checkout' and a.signature = s;
  v_have := found;
  if md5(d) = v_from then
    if v_have and (a_txt is distinct from v_from or a_md5 is distinct from v_from) then
      raise exception 'VERSION_MISMATCH: an archive row of % is already there and is not its live version. Ask the owner before clearing it (migration zella_signup_checkout)', s;
    end if;
    if not v_have then insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_signup_checkout', s, d, md5(d)); end if;
  elsif md5(d) = v_to then
    if not v_have or a_txt is distinct from v_from or a_md5 is distinct from v_from then
      raise exception 'VERSION_MISMATCH: % is this file''s version, but its archived original is missing or changed, so the rollback could not put it back', s;
    end if;
  else
    raise exception 'VERSION_MISMATCH: % is not a version this file was written for (md5 %)', s, md5(d);
  end if;
end $$;

-- 1. the link between a checkout and the application it pays for (server only)
create table if not exists public.signup_checkouts (
  checkout_id uuid primary key references public.billing_checkouts (id) on delete cascade,
  application_id uuid not null references public.signup_applications (id) on delete cascade,
  business_id uuid not null references public.businesses (id) on delete cascade,
  quote jsonb not null,
  consent_sha256 text check (consent_sha256 ~ '^[0-9a-f]{64}$'),   -- null until the applicant presses Pay (agree)
  agreed_at timestamptz,
  refund_promise text not null,
  held_at timestamptz,          -- paid at Stripe without a recorded agreement: needs review, never paid here
  held_reason text check (held_reason in ('no_agreement')),
  created_by uuid,
  created_at timestamptz not null default now(),
  check (pg_column_size(quote) <= 16384)
);
comment on table public.signup_checkouts is
  'Zella Voice self sign-up: which application a sign-up checkout pays for, the priced choice, the agreement''s sha256 and the refund promise (ARCHITECTURE §10.21, sql/zella_signup_checkout.sql)';
create index if not exists signup_checkouts_application on public.signup_checkouts (application_id, created_at desc);
alter table public.signup_checkouts enable row level security;
revoke all on table public.signup_checkouts from public, anon, authenticated;
grant select, insert, update, delete on table public.signup_checkouts to service_role;

-- 2. the monthly add-ons a sign-up checkout charges as recurring lines (server only)
create table if not exists public.billing_checkout_plan_addons (
  id uuid primary key default gen_random_uuid(),
  checkout_id uuid not null references public.billing_checkouts (id) on delete cascade,
  business_id uuid not null references public.businesses (id) on delete cascade,
  addon_code text not null check (addon_code ~ '^[a-z0-9_]{3,60}$'),
  catalog_version text not null,
  quantity integer not null default 1 check (quantity between 1 and 50),
  unit_minor bigint not null check (unit_minor > 0),
  billing_interval text not null check (billing_interval in ('monthly', 'yearly')),
  created_at timestamptz not null default now(),
  unique (checkout_id, addon_code)
);
comment on table public.billing_checkout_plan_addons is
  'Zella Voice: the monthly add-ons a sign-up checkout charges, one recurring Stripe price each (sql/zella_signup_checkout.sql)';
alter table public.billing_checkout_plan_addons enable row level security;
revoke all on table public.billing_checkout_plan_addons from public, anon, authenticated;
grant select, insert, update, delete on table public.billing_checkout_plan_addons to service_role;

-- 3. the refund promise's words (D-323), kept with every sign-up agreement
create or replace function public.zella_signup_refund_promise() returns text
language sql immutable set search_path = '' as $$
  select 'No free trial. If Zella Voice can''t approve your business, you get everything back, setup fee included.'::text
$$;

-- 4. the price, from the server only: the plan at the application's pinned price list version and interval, the setup
-- fee, each add-on at its price for that plan (times 12 for yearly), and the total. Null when the choice is no longer
-- sold (the applicant chooses again).
create or replace function public.zella_signup_checkout_quote(a public.signup_applications) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare pl jsonb := a.draft -> 'plan'; v jsonb; v_months int; v_lines jsonb := '[]'::jsonb; v_addons bigint := 0; x text; y record;
begin
  if pl is null or pl ->> 'catalog_version' is null or pl ->> 'tier' is null or pl ->> 'interval' is null then return null; end if;
  v := public.zella_renewal_plan_values(pl ->> 'catalog_version', pl ->> 'tier', pl ->> 'interval');
  if v is null or (v ->> 'price_cents') is null or (v ->> 'price_cents')::bigint <= 0 then return null; end if;
  v_months := case pl ->> 'interval' when 'yearly' then 12 else 1 end;
  for x in select jsonb_array_elements_text(coalesce(pl -> 'addons', '[]'::jsonb)) order by 1 loop
    select ad.addon_code, ad.name, coalesce(ap.price_cents, ad.price_cents)::bigint price into y
      from public.pricing_addons ad join public.pricing_addon_plans ap on ap.catalog_version = ad.catalog_version and ap.addon_code = ad.addon_code
     where ad.catalog_version = pl ->> 'catalog_version' and ad.addon_code = x and ap.plan_code = pl ->> 'plan_code'
       and ap.availability = 'price' and ad.billing = 'monthly';
    if y.addon_code is null or y.price is null or y.price < 0 then return null; end if;
    continue when y.price = 0;   -- a free add-on (number porting, say) is no line to pay
    v_lines := v_lines || jsonb_build_object('code', y.addon_code, 'name', y.name, 'monthly_minor', y.price, 'months', v_months,
      'unit_minor', y.price * v_months, 'quantity', 1, 'amount_minor', y.price * v_months);
    v_addons := v_addons + y.price * v_months;
  end loop;
  return jsonb_build_object('catalog_version', pl ->> 'catalog_version', 'tier', pl ->> 'tier', 'plan_code', pl ->> 'plan_code',
    'interval', pl ->> 'interval', 'plan', v, 'plan_minor', (v ->> 'price_cents')::bigint, 'setup_minor', coalesce((v ->> 'setup_fee_cents')::bigint, 0),
    'addons', v_lines, 'addons_minor', v_addons,
    'total_minor', (v ->> 'price_cents')::bigint + coalesce((v ->> 'setup_fee_cents')::bigint, 0) + v_addons,
    'renewal_minor', (v ->> 'price_cents')::bigint + v_addons, 'currency', 'usd');
end $$;

-- 5a. the price before anything else (the page shows it on arrival): the caller's own application, read only, no
-- Stripe, no checkout. The checkout made later re-prices and refuses PRICE_CHANGED when this total changed.
create or replace function public.zella_signup_checkout_preview() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a public.signup_applications; q jsonb;
begin
  if not coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'self_signup_live'), false) then
    raise exception 'SELF_SIGNUP_OFF';
  end if;
  if auth.uid() is null then raise exception 'NOT_SIGNED_IN'; end if;
  select * into a from public.signup_applications where user_id = auth.uid() and status = any (public.zella_signup_open_states());
  if a.id is null then raise exception 'NO_APPLICATION'; end if;
  -- Review (plan chosen) and Payment (reviewed) both show the server's own total, never a sum made in the browser
  if a.status in ('plan_chosen', 'reviewed') then
    q := public.zella_signup_checkout_quote(a);
    if q is null then raise exception 'PLAN_CHANGED'; end if;
  elsif a.status in ('paid', 'checklist_done', 'submitted', 'changes_requested') then
    select x.quote into q from public.signup_checkouts x join public.billing_checkouts k on k.id = x.checkout_id
     where x.application_id = a.id and k.status = 'paid' order by k.created_at desc limit 1;
  else
    raise exception 'STEP_NOT_READY';
  end if;
  return jsonb_build_object('quote', q, 'refund_promise', public.zella_signup_refund_promise());
end $$;

-- 5. the applicant starts (or picks up) the payment
create or replace function public.zella_signup_checkout_start(p_idempotency_key text, p_expected_total_minor bigint) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications; q jsonb; p public.business_plans; c public.billing_checkouts; v_sel text; v_key text;
  v_attempt int; v_pkey text; x jsonb;
begin
  a := public.zella_signup_gate('payment', 7);   -- the switch, signed in, the limits, the caller's own open application, reviewed
  if a.status is distinct from 'reviewed' then raise exception 'STEP_NOT_READY'; end if;
  if p_idempotency_key is null or p_idempotency_key !~ '^[A-Za-z0-9_-]{8,100}$' then raise exception 'INVALID_INPUT'; end if;
  if a.business_id is null then raise exception 'STEP_NOT_READY'; end if;
  if coalesce((a.review ->> 'stale')::boolean, true) then raise exception 'REVIEW_STALE'; end if;
  if not public.zella_payments_live() then raise exception 'PAYMENTS_NOT_LIVE'; end if;
  if exists (select 1 from public.signup_checkouts s where s.application_id = a.id and s.held_at is not null) then raise exception 'PAYMENT_HELD'; end if;
  q := public.zella_signup_checkout_quote(a);
  if q is null then raise exception 'PLAN_CHANGED'; end if;
  -- the total the page showed (from the preview): a different total now is refused, nothing made
  if p_expected_total_minor is null or p_expected_total_minor <> (q ->> 'total_minor')::bigint then raise exception 'PRICE_CHANGED'; end if;
  perform 1 from public.businesses where id = a.business_id for update;   -- one start at a time per draft business
  v_sel := md5(q::text);
  v_key := 's' || md5(a.id::text || '|' || v_sel);
  -- the same priced choice (a reload, another tab): the same checkout (an expired or failed one is followed by a new attempt)
  select k.* into c from public.billing_checkouts k join public.signup_checkouts s on s.checkout_id = k.id
   where s.application_id = a.id and k.selection_key = v_key order by k.created_at desc limit 1;
  if c.id is not null and (c.status in ('expired', 'failed') or (c.status = 'open' and c.expires_at <= now())) then c := null; end if;
  if c.id is null then
    -- the application's latest live checkout, locked: one at a time
    select k.* into c from public.billing_checkouts k join public.signup_checkouts s on s.checkout_id = k.id
     where s.application_id = a.id and k.status in ('preparing', 'open', 'expiring', 'completed') order by k.created_at desc limit 1 for update of k;
    if c.id is not null and c.status = 'completed' then
      return jsonb_build_object('checkout_id', c.id, 'business_id', a.business_id, 'status', 'completed', 'amount_minor', c.first_amount_minor, 'currency', 'usd');
    end if;
    if c.id is not null and c.status in ('preparing', 'open') then
      if c.status = 'open' and c.expires_at > now() and c.stripe_session_id is not null then
        -- a different choice while a session could still be paid: Stripe expires it first; a new one comes after
        update public.billing_checkouts set status = 'expiring', url = null, updated_at = now() where id = c.id;
        perform public.zella_billing_outbox_add(a.business_id, 'checkout_expire', 'checkoutexpire:' || c.id, 'POST',
          '/v1/checkout/sessions/' || c.stripe_session_id || '/expire', '{}'::jsonb, 'signup_checkout', c.id);
        select * into c from public.billing_checkouts where id = c.id;
      else
        update public.billing_checkouts set status = 'expired', updated_at = now() where id = c.id;
        c := null;
      end if;
    end if;
  end if;
  if c.id is not null and c.status = 'expiring' then
    return jsonb_build_object('checkout_id', c.id, 'business_id', a.business_id, 'status', 'expiring', 'amount_minor', c.first_amount_minor, 'currency', 'usd');
  end if;
  if c.id is null then
    -- the plan's row for the draft business, from the price list (never typed), one per priced choice
    v_pkey := 'signup:' || a.id || ':' || v_sel;
    select * into p from public.business_plans where business_id = a.business_id and idempotency_key = v_pkey;
    if p.id is null then
      insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, setup_fee_cents, currency, minutes, texts, emails,
          team_seats, phone_numbers, locations, languages, trial_enabled, overage_cents_per_minute, contact_limits, estimate, acknowledged_warnings,
          effective_from, idempotency_key, values_hash, created_by, catalog_version)
      values (a.business_id, coalesce((select max(version) from public.business_plans where business_id = a.business_id), 0) + 1,
          q ->> 'tier', q ->> 'interval', (q ->> 'plan_minor')::bigint, (q ->> 'setup_minor')::bigint, 'USD',
          coalesce((q #>> '{plan,minutes}')::int, 0), coalesce((q #>> '{plan,texts}')::int, 0), coalesce((q #>> '{plan,emails}')::int, 0),
          coalesce((q #>> '{plan,team_seats}')::int, 1000), coalesce((q #>> '{plan,phone_numbers}')::int, 1), coalesce((q #>> '{plan,locations}')::int, 1),
          array['en'], false, (q #>> '{plan,overage_cents_per_minute}')::int, '{}'::jsonb, '{}'::jsonb, '[]'::jsonb,
          now(), v_pkey, md5((q -> 'plan')::text), auth.uid(), q ->> 'catalog_version')
      returning * into p;
    end if;
    v_attempt := (select count(*) from public.billing_checkouts where business_id = a.business_id and selection_key = v_key) + 1;
    insert into public.billing_checkouts (business_id, business_plan_id, mode, first_amount_minor, setup_fee_minor, trial_end_at, idempotency_key,
        selection_key, desired_autopay, created_by, ui_mode)
    values (a.business_id, p.id, 'pay', (q ->> 'total_minor')::bigint, (q ->> 'setup_minor')::bigint, null, v_key || '-' || v_attempt,
        v_key, true, auth.uid(), 'custom')
    returning * into c;
    insert into public.signup_checkouts (checkout_id, application_id, business_id, quote, refund_promise, created_by)
    values (c.id, a.id, a.business_id, q, public.zella_signup_refund_promise(), auth.uid());
    for x in select * from jsonb_array_elements(q -> 'addons') loop
      insert into public.billing_checkout_plan_addons (checkout_id, business_id, addon_code, catalog_version, quantity, unit_minor, billing_interval)
      values (c.id, a.business_id, x ->> 'code', q ->> 'catalog_version', (x ->> 'quantity')::int, (x ->> 'unit_minor')::bigint, q ->> 'interval');
    end loop;
    perform public.zella_signup_audit(a, 'payment_started', jsonb_build_object('checkout_id', c.id, 'amount_minor', c.first_amount_minor,
      'tier', q ->> 'tier', 'interval', q ->> 'interval', 'addons', (select coalesce(jsonb_agg(x2 ->> 'code'), '[]'::jsonb) from jsonb_array_elements(q -> 'addons') x2)));
  end if;
  return jsonb_build_object('checkout_id', c.id, 'business_id', a.business_id, 'status', c.status, 'mode', c.mode,
    'amount_minor', c.first_amount_minor, 'currency', 'usd',
    'quote', (select s.quote from public.signup_checkouts s where s.checkout_id = c.id));
end $$;

-- 5b. the agreement, when the applicant presses Pay (or a wallet's button), before Stripe's confirm: the approved
-- words exactly, the price checked again, then the consent record for what THIS checkout charges. Paid without it is
-- held (8), so a page that skips this can't make a sign-up paid.
create or replace function public.zella_signup_checkout_agree(p_consent_hash text, p_expected_total_minor bigint) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications; q jsonb; c public.billing_checkouts; s public.signup_checkouts; v_text text;
begin
  a := public.zella_signup_gate('payment', 7);
  if a.status is distinct from 'reviewed' then raise exception 'STEP_NOT_READY'; end if;
  if p_consent_hash is null or p_consent_hash !~ '^[0-9a-f]{64}$' then raise exception 'CONSENT_REQUIRED'; end if;
  if coalesce((a.review ->> 'stale')::boolean, true) then raise exception 'REVIEW_STALE'; end if;
  if not public.zella_payments_live() then raise exception 'PAYMENTS_NOT_LIVE'; end if;
  -- the approved words exactly (D-329); no figures in them, the amounts are on the same page from the server
  v_text := public.zella_billing_autopay_consent_text(true);
  perform public.zella_billing_consent_check(v_text, p_consent_hash);
  q := public.zella_signup_checkout_quote(a);
  if q is null then raise exception 'PLAN_CHANGED'; end if;
  -- the application's open checkout, locked: the one Stripe's form on the page belongs to
  select k.* into c from public.billing_checkouts k join public.signup_checkouts x on x.checkout_id = k.id
   where x.application_id = a.id and k.status = 'open' and k.expires_at > now() order by k.created_at desc limit 1 for update of k;
  if c.id is null then raise exception 'CHECKOUT_NOT_READY'; end if;
  select * into s from public.signup_checkouts where checkout_id = c.id for update;
  if s.held_at is not null then raise exception 'PAYMENT_HELD'; end if;
  -- the price again: the total shown, the server's price now and what this checkout charges must all be the same
  if p_expected_total_minor is null or p_expected_total_minor <> (q ->> 'total_minor')::bigint or s.quote <> q
     or c.first_amount_minor <> (q ->> 'total_minor')::bigint then
    raise exception 'PRICE_CHANGED';
  end if;
  perform public.zella_billing_consent_record(a.business_id, 'checkout', c.id, v_text, p_consent_hash, c.first_amount_minor, true,
    (s.quote ->> 'renewal_minor')::bigint,
    coalesce((select jsonb_agg(jsonb_build_object('code', pa.addon_code, 'price_cents', pa.unit_minor) order by pa.addon_code)
                from public.billing_checkout_plan_addons pa where pa.checkout_id = c.id), '[]'::jsonb));
  if s.consent_sha256 is null then
    update public.signup_checkouts set consent_sha256 = p_consent_hash, agreed_at = now() where checkout_id = c.id;
    perform public.zella_signup_audit(a, 'payment_agreed', jsonb_build_object('checkout_id', c.id, 'amount_minor', c.first_amount_minor));
  end if;
  return jsonb_build_object('checkout_id', c.id, 'status', 'agreed', 'amount_minor', c.first_amount_minor, 'currency', 'usd');
end $$;

-- 6. the next Stripe command of a sign-up checkout (server only): each from the outbox with its stored body and key
create or replace function public.zella_signup_checkout_continue(p_checkout_id uuid, p_livemode boolean) returns uuid
language plpgsql security definer set search_path = public as $$
declare c public.billing_checkouts; p public.business_plans; s public.signup_checkouts; o public.billing_outbox; pa public.billing_checkout_plan_addons;
  v_live boolean := coalesce(p_livemode, false); v_cus text; v_prod text; v_price text; v_fee text; v_app text; v_back text; v_lines jsonb;
begin
  select * into c from public.billing_checkouts where id = p_checkout_id for update;
  select * into s from public.signup_checkouts where checkout_id = p_checkout_id;
  if c.id is null or s.checkout_id is null then return null; end if;
  -- a command already waiting (the expiry, or a step not sent yet): that one first
  select * into o from public.billing_outbox where local_kind = 'signup_checkout' and local_id = c.id and status in ('pending', 'retry_wait')
   order by created_at limit 1;
  if o.id is not null then return o.id; end if;
  -- a command Stripe refused for good (a setup step, or the expiry of an earlier session) never leaves this checkout
  -- waiting: it fails, and the next start is a new attempt (an 'expiring' one too, which start would keep answering)
  if exists (select 1 from public.billing_outbox where local_kind = 'signup_checkout' and local_id = c.id and status = 'held') then
    update public.billing_checkouts set status = 'failed', updated_at = now() where id = c.id and status in ('preparing', 'expiring');
    return null;
  end if;
  if c.status <> 'preparing' then return null; end if;
  if exists (select 1 from public.billing_outbox where local_kind = 'signup_checkout' and local_id = c.id and status = 'sending') then return null; end if;
  select * into p from public.business_plans where id = c.business_plan_id;
  v_cus := (select stripe_id from public.billing_stripe_links where business_id = c.business_id and kind = 'customer' and livemode = v_live);
  v_prod := (select stripe_id from public.billing_stripe_links where business_id = c.business_id and kind = 'product' and livemode = v_live order by created_at limit 1);
  v_price := (select stripe_id from public.billing_stripe_links where local_id = p.id and local_kind = 'plan_price' and livemode = v_live);
  v_fee := (select stripe_id from public.billing_stripe_links where local_id = p.id and local_kind = 'setup_fee_price' and livemode = v_live);
  select * into pa from public.billing_checkout_plan_addons x where x.checkout_id = c.id and not exists (select 1 from public.billing_stripe_links l
    where l.kind = 'price' and l.local_kind = 'plan_addon_price' and l.local_id = x.id and l.livemode = v_live) order by x.addon_code limit 1;
  if v_cus is null then
    o := public.zella_billing_outbox_add(c.business_id, 'customer', 'customer:' || c.business_id, 'POST', '/v1/customers',
      jsonb_build_object('metadata', jsonb_build_object('business_id', c.business_id)), 'signup_checkout', c.id);
  elsif v_prod is null then
    o := public.zella_billing_outbox_add(c.business_id, 'product', 'product:' || c.business_id, 'POST', '/v1/products',
      jsonb_build_object('name', 'Zella Voice plan', 'metadata', jsonb_build_object('business_id', c.business_id)), 'signup_checkout', c.id);
  elsif v_price is null then
    o := public.zella_billing_outbox_add(c.business_id, 'price', 'price:' || p.id, 'POST', '/v1/prices',
      jsonb_build_object('product', v_prod, 'currency', 'usd', 'unit_amount', p.price_cents,
        'recurring', jsonb_build_object('interval', case p.billing_interval when 'yearly' then 'year' else 'month' end),
        'metadata', jsonb_build_object('business_id', c.business_id, 'plan_version_id', p.id, 'kind', 'plan_price')), 'signup_checkout', c.id);
  elsif p.setup_fee_cents > 0 and v_fee is null then
    o := public.zella_billing_outbox_add(c.business_id, 'price', 'price:' || p.id || ':setup', 'POST', '/v1/prices',
      jsonb_build_object('product', v_prod, 'currency', 'usd', 'unit_amount', p.setup_fee_cents,
        'metadata', jsonb_build_object('business_id', c.business_id, 'plan_version_id', p.id, 'kind', 'setup_fee_price')), 'signup_checkout', c.id);
  elsif pa.id is not null then
    -- each add-on chosen: a recurring price at its server price, made once for this checkout
    o := public.zella_billing_outbox_add(c.business_id, 'price', 'price:planaddon:' || pa.id, 'POST', '/v1/prices',
      jsonb_build_object('product', v_prod, 'currency', 'usd', 'unit_amount', pa.unit_minor,
        'recurring', jsonb_build_object('interval', case pa.billing_interval when 'yearly' then 'year' else 'month' end),
        'metadata', jsonb_build_object('business_id', c.business_id, 'plan_version_id', pa.id, 'kind', 'plan_addon_price', 'addon_code', pa.addon_code)),
      'signup_checkout', c.id);
  else
    -- the session opens before the agreement (Stripe's form shows on arrival); the agreement is recorded at Pay
    -- (zella_signup_checkout_agree), and a session paid without it is held, never paid (zella_signup_on_checkout_paid)
    v_app := nullif(trim(public.zella_setting('app_base_url', '""'::jsonb) #>> '{}'), '');
    if v_app is null or v_app !~ '^https://[^/?#]+' then raise exception 'APP_URL_MISSING'; end if;
    v_back := rtrim(v_app, '/') || '/signup/pay?checkout=';
    v_lines := jsonb_build_array(jsonb_build_object('price', v_price, 'quantity', 1))
      || case when v_fee is not null then jsonb_build_array(jsonb_build_object('price', v_fee, 'quantity', 1)) else '[]'::jsonb end
      || coalesce((select jsonb_agg(jsonb_build_object('price', l.stripe_id, 'quantity', x.quantity) order by x.addon_code)
                     from public.billing_checkout_plan_addons x join public.billing_stripe_links l
                       on l.kind = 'price' and l.local_kind = 'plan_addon_price' and l.local_id = x.id and l.livemode = v_live
                    where x.checkout_id = c.id), '[]'::jsonb);
    o := public.zella_billing_outbox_add(c.business_id, 'checkout_session', 'checkout:' || c.id, 'POST', '/v1/checkout/sessions',
      jsonb_strip_nulls(jsonb_build_object('mode', 'subscription', 'customer', v_cus, 'client_reference_id', c.id, 'line_items', v_lines,
        -- Stripe's Payment Element and Express Checkout in our page; Stripe returns to return_url only when a payment
        -- method needs a redirect, and the return proves nothing: the server confirms from Stripe's events
        'ui_mode', 'custom', 'return_url', v_back || 'return&session_id={CHECKOUT_SESSION_ID}',
        'payment_method_collection', 'always',
        -- cards only (Apple Pay and Google Pay carry a card): the approved autopay words say "saved card" (D-329)
        'payment_method_types', jsonb_build_array('card'),
        'metadata', jsonb_build_object('business_id', c.business_id, 'checkout_id', c.id, 'plan_version_id', c.business_plan_id,
          'signup_application_id', s.application_id),
        'subscription_data', jsonb_build_object('metadata', jsonb_build_object('business_id', c.business_id, 'checkout_id', c.id)))), 'signup_checkout', c.id);
  end if;
  if o.status = 'held' then
    update public.billing_checkouts set status = 'failed', updated_at = now() where id = c.id;
    return null;
  end if;
  return o.id;
end $$;

-- 7. the applicant's view of their payment: one read, no writes
create or replace function public.zella_signup_checkout_status() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a public.signup_applications; c public.billing_checkouts; s public.signup_checkouts;
begin
  if auth.uid() is null then raise exception 'NOT_SIGNED_IN'; end if;
  select * into a from public.signup_applications where user_id = auth.uid() and status = any (public.zella_signup_open_states());
  if a.id is null then raise exception 'NO_APPLICATION'; end if;
  select k.* into c from public.billing_checkouts k join public.signup_checkouts x on x.checkout_id = k.id
   where x.application_id = a.id order by k.created_at desc limit 1;
  select * into s from public.signup_checkouts where checkout_id = c.id;
  return jsonb_build_object('application_status', a.status, 'business_id', a.business_id,
    'payment', case when a.status in ('paid', 'checklist_done', 'submitted', 'changes_requested') then 'paid'
                    when exists (select 1 from public.signup_checkouts h where h.application_id = a.id and h.held_at is not null) then 'needs_review'
                    when c.id is null then 'not_started'
                    when c.status in ('completed') then 'processing'
                    when c.status = 'paid' then 'processing'
                    when c.status = 'open' and c.expires_at > now() then 'open'
                    when c.status in ('preparing', 'expiring') then 'preparing'
                    else 'not_started' end,
    'checkout_id', c.id, 'amount_minor', c.first_amount_minor, 'currency', 'usd',
    'quote', s.quote, 'refund_promise', public.zella_signup_refund_promise());
end $$;

-- 8. paid only from Stripe: the first invoice's binding (zella_stripe_grant_subscription_create, from a verified
-- invoice.paid) marks the checkout paid; that, and nothing else, moves the application to paid
create or replace function public.zella_signup_on_checkout_paid() returns trigger
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications; s public.signup_checkouts;
begin
  if new.status = 'paid' and old.status is distinct from 'paid' then
    select * into s from public.signup_checkouts where checkout_id = new.id for update;
    if s.checkout_id is null then return null; end if;   -- not a sign-up checkout
    -- the agreement must be recorded for THIS checkout (its words' sha256 on the link and the consent record)
    if s.consent_sha256 is null or not exists (select 1 from public.billing_payment_consents k where k.payment_kind = 'checkout'
         and k.payment_id = new.id and k.consent_sha256 = s.consent_sha256) then
      update public.signup_checkouts set held_at = now(), held_reason = 'no_agreement' where checkout_id = new.id;
      select * into a from public.signup_applications where id = s.application_id;
      perform public.zella_platform_alert('signup_payment_review', 'A signup was paid without a recorded agreement', null, 'urgent',
        new.business_id, 'signup_paid_no_agreement:' || new.id, jsonb_build_object('checkout_id', new.id));
      if a.id is not null then
        perform public.zella_signup_audit(a, 'payment_held', jsonb_build_object('checkout_id', new.id, 'reason', 'no_agreement'));
      end if;
      return null;   -- the application stays reviewed: never paid, never on to the checklist, until Zella Voice reviews it
    end if;
    update public.signup_applications sa set status = 'paid', updated_at = now()
     where sa.id = s.application_id and sa.status = 'reviewed'
     returning sa.* into a;
    if a.id is not null then
      perform public.zella_signup_audit(a, 'paid', jsonb_build_object('checkout_id', new.id, 'amount_minor', new.first_amount_minor));
    end if;
  end if;
  return null;
end $$;
drop trigger if exists zella_signup_checkout_paid on public.billing_checkouts;
create trigger zella_signup_checkout_paid after update of status on public.billing_checkouts
  for each row when (new.status = 'paid' and old.status is distinct from 'paid') execute function public.zella_signup_on_checkout_paid();

-- 9. the first invoice's binding also accepts this checkout's add-on lines (one clause; nothing else changes)
do $$
declare d text := pg_get_functiondef('public.zella_stripe_grant_subscription_create(jsonb,jsonb)'::regprocedure); n text;
  a_old constant text := '(l.local_kind = ''addon_price'' and l.local_id in (select a.id from public.billing_checkout_addons a where a.checkout_id = c.id))';
  a_new constant text := '(l.local_kind = ''addon_price'' and l.local_id in (select a.id from public.billing_checkout_addons a where a.checkout_id = c.id))'
    || E'\n                                                   or (l.local_kind = ''plan_addon_price'' and l.local_id in (select pa.id from public.billing_checkout_plan_addons pa where pa.checkout_id = c.id))';
begin
  if md5(d) = '29290a1596d10b6e9bd9a83acc886ef9' then
    if (length(d) - length(replace(d, a_old, ''))) / length(a_old) <> 1 then
      raise exception 'VERSION_MISMATCH: zella_stripe_grant_subscription_create does not have the expected text once';
    end if;
    n := replace(d, a_old, a_new);
    execute n;
  end if;
  if md5(pg_get_functiondef('public.zella_stripe_grant_subscription_create(jsonb,jsonb)'::regprocedure)) <> '9f700502f42e37fcdfd92e5b4995d83a' then
    raise exception 'VERSION_MISMATCH: zella_stripe_grant_subscription_create did not change to the expected version (md5 %)',
      md5(pg_get_functiondef('public.zella_stripe_grant_subscription_create(jsonb,jsonb)'::regprocedure));
  end if;
end $$;

-- grants: preview, start, agree and status to signed in people (each checks the caller's own application); everything else server only
revoke all on function public.zella_signup_refund_promise(), public.zella_signup_checkout_quote(public.signup_applications),
  public.zella_signup_checkout_start(text,bigint), public.zella_signup_checkout_continue(uuid,boolean), public.zella_signup_checkout_status(),
  public.zella_signup_checkout_preview(), public.zella_signup_checkout_agree(text,bigint), public.zella_signup_on_checkout_paid() from public, anon, authenticated;
grant execute on function public.zella_signup_refund_promise(), public.zella_signup_checkout_quote(public.signup_applications),
  public.zella_signup_checkout_continue(uuid,boolean), public.zella_signup_checkout_start(text,bigint), public.zella_signup_checkout_status(),
  public.zella_signup_checkout_preview(), public.zella_signup_checkout_agree(text,bigint) to service_role;
grant execute on function public.zella_signup_checkout_preview(), public.zella_signup_checkout_start(text,bigint), public.zella_signup_checkout_agree(text,bigint),
  public.zella_signup_checkout_status() to authenticated;

-- after: every function is this file's version (a concurrent change can't slip in)
do $$
declare f record;
  owned constant jsonb := '{
    "public.zella_signup_refund_promise()": "b81436b240e24876743ac851f4d0e3c3",
    "public.zella_signup_checkout_quote(public.signup_applications)": "1dcfcc334b9bbf2890d171198506e9d9",
    "public.zella_signup_checkout_start(text,bigint)": "8f8ee346c15ecafcd6b0fd4069b06ecd",
    "public.zella_signup_checkout_continue(uuid,boolean)": "a5a01add7c11336234e4cf7d49009107",
    "public.zella_signup_checkout_status()": "cdf204d1ebb7e3df325a9e1ebc3c45a6",
    "public.zella_signup_checkout_preview()": "93ba6d2311c1833494296a05c2b87b3d",
    "public.zella_signup_checkout_agree(text,bigint)": "cfebc7cf8c0fd46d5ce2ce481e1c56bc",
    "public.zella_signup_on_checkout_paid()": "34273e2a218ede1e3af7695864a67686"
  }';
begin
  for f in select key, value from jsonb_each_text(owned) loop
    if to_regprocedure(f.key) is null or md5(pg_get_functiondef(f.key::regprocedure)) <> f.value then
      raise exception 'VERSION_MISMATCH: % did not end as this file''s version', f.key;
    end if;
  end loop;
end $$;
commit;
