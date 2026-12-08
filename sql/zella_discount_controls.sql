-- Zella Voice: offers and discounts an owner can run at scale (owner controls review "plans-offers-missing", sections 3,
-- 5, 6, 9.1, 9.2, 9.6; owner decisions O1, O2, O6; NN-11, NN-3, SCL-1, DB-13).
-- Purpose:
--   1. Claims no longer expire while nothing could charge them. zella_offers_tick (exact text replacement) lapses an
--      unpaid claim after its hold only when payments are on AND the business has paid a plan invoice since the claim
--      that did not carry it. While payments are off a claim stays pending ("waiting for payments"). The same run
--      expires approval requests past their date and keeps the daily reminder and digest records
--      (zella_discount_approvals_sweep, zella_discount_daily_digest; records only, never messages: NN-3).
--   2. Offer edits are audited with before and after (trigger on offers: offer.terms_changed with every changed term),
--      not only a version number.
--   3. Coupon codes (O6): zella_admin_offer_code_generate (a Zella Voice owner, MFA, draft offers: a unique 10 character
--      code without look-alike characters), zella_admin_offer_code_switch (turn one code off without ending its offer:
--      billing.manage + MFA, like pause; back on: owner only), and zella_admin_offer_claims_page (who used it, paginated).
--      Codes keep the existing matching (ignoring case) and the 10 wrong tries an hour limit; a code turned off answers
--      "not valid" like an unknown one (zella_offer_find_code, exact text replacement).
--   4. zella_admin_discount_report(): how many businesses have a discount (setup discount, offer, waiting) and their total
--      a month at list price, labeled "not charged" while payments are off (billing.view + MFA).
--   5. zella_admin_plan_change_preview(business, tier, interval): the new plan's list fee, the business's discount carried
--      to it (the same setup discount percent, still approved; a running offer; the yearly rule), the fee after it, and
--      the setup fee difference (new minus old, never below 0, never discounted). Integer cents. Read only; Core, Nova,
--      Apex only (Custom is quoted). billing.view + MFA.
--   6. zella_admin_business_billing_view(business): support's read-only view of one business (businesses.view + MFA):
--      plan, price list version, price held until, the discount and its source and approval, every claim with its state
--      in words, the fee after the discount, price history and a billing timeline. No cost or margin. Each read writes
--      an audit row (support.billing_viewed).
-- Dependencies: sql/zella_plan_discount_rule.sql, sql/zella_plan_catalog_lock.sql, sql/zella_plans_offers_reads.sql
-- (built, not applied: apply them first); zella_offers (live), zella_payments_live (live).
-- Who can do what after it: listed per function above; business members get nothing new.
-- Version guard (DB-3): zella_offers_tick and zella_offer_find_code must be production's versions or this file's; new
-- functions absent or this file's. Otherwise VERSION_MISMATCH and nothing changes. Safe to run twice.
-- Verify: tests/discount_controls/run.sh. Rollback: sql/rollback/zella_discount_controls_rollback.sql (refuses while a
-- code is turned off, so that record isn't lost, DB-4).
-- Needs the owner's approval before it is applied to production (NN-4). Nothing here calls Stripe or sends a message.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- offers carries the voice and call path: wait at most 2 seconds for a lock on it, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

create or replace function pg_temp.zella_discount_controls_swap(p_sig text, p_md5 text, p_old text, p_new text) returns void
language plpgsql as $$
declare d text := pg_get_functiondef(p_sig::regprocedure);
begin
  if position(p_new in d) > 0 then return; end if;
  if md5(d) <> p_md5 and not exists (select 1 from public.zella_function_archive a where a.migration = 'zella_discount_controls'
                                       and a.signature = p_sig and a.definition_md5 = p_md5) then
    raise exception 'VERSION_MISMATCH: % is not a version this file was written for', p_sig;
  end if;
  if (length(d) - length(replace(d, p_old, ''))) / length(p_old) <> 1 then raise exception 'VERSION_MISMATCH: % block not found once', p_sig; end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_discount_controls', p_sig, d, md5(d)) on conflict (migration, signature) do nothing;
  execute replace(d, p_old, p_new);
end $$;

do $$
declare s text;
  changed constant jsonb := '{
    "public.zella_offers_tick(text)": ["477d173392027c5111f69d1e6dc71373", "b201020bb3cf8ae10964b90e300993dd"],
    "public.zella_offer_find_code(text)": ["711c0fdcb8a49a8ddf48af01697e6fff", "ee776a4e6d7a561d389e3353b6ddb45b"],
    "public.zella_offers_list()": ["46a5ad3933bef3859bc238f0b5368079", "d4fb810a83779d2917b654b5f08da37a"],
    "public.zella_offer_detail(uuid)": ["66c4f126eaee775fe7d80083e0a1c476", "2e9619d6c01fe625b90943baa5a0cde7"]
  }';
  -- every function this file makes: absent, or exactly this file's version (a re-run never overwrites a newer one)
  owned constant jsonb := '{
    "public.zella_offer_hold_may_lapse(uuid,timestamp with time zone)": "685ffa0facd1a016b9ad4cc45d04723b",
    "public.zella_offer_terms_audit_trg()": "4dcd901921411cfe47ec5f79e269ce12",
    "public.zella_offer_code_new()": "77c565d880dc1bda639b9496cad4b8b5",
    "public.zella_admin_offer_code_generate(uuid)": "012c948284dcc957f4f8f561d2d0d80d",
    "public.zella_admin_offer_code_switch(uuid,boolean,text)": "7c2d805946b481e9fe9baf3dd30a5f38",
    "public.zella_admin_offer_claims_page(jsonb)": "d18bbd2cd0ec27ab169133c5f75e4121",
    "public.zella_admin_discount_report()": "ce67aae8b3d15d9c173382c8433d7f68",
    "public.zella_admin_plan_change_preview(uuid,text,text)": "0234e2f7e5b239ff39e50cc7af907a57",
    "public.zella_admin_business_billing_view(uuid)": "cf6424c0383f14cebc82956e0ad9addb"
  }';
begin
  if to_regprocedure('public.zella_discount_approvals_sweep()') is null or to_regprocedure('public.zella_business_pricing_flags(text)') is null
     or to_regprocedure('public.zella_plan_evaluate_internal(jsonb)') is null or to_regclass('public.zella_function_archive') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_plan_discount_rule.sql, sql/zella_plan_catalog_lock.sql and sql/zella_plans_offers_reads.sql first';
  end if;
  for s in select jsonb_object_keys(changed) loop
    if md5(pg_get_functiondef(s::regprocedure)) not in (changed -> s ->> 0, changed -> s ->> 1) then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s;
    end if;
  end loop;
  if exists (select 1 from jsonb_object_keys(owned) f where to_regprocedure(f) is not null)
     and not exists (select 1 from public.zella_function_archive where migration = 'zella_discount_controls') then
    raise exception 'VERSION_MISMATCH: a function this file makes already exists';
  end if;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: % is not the version this file makes', s;
    end if;
  end loop;
end $$;

-- a code can be turned off without ending its offer (section 3)
alter table public.offers add column if not exists code_disabled_at timestamptz;
alter table public.offers add column if not exists code_disabled_by uuid;

-- ---------------------------------------------------------------------------------------------------------------
-- 1. Claims don't lapse while nothing could charge them; approvals expire; daily records
-- ---------------------------------------------------------------------------------------------------------------
-- an unpaid claim may lapse only once payments are on and the business has paid a plan invoice since the claim (that
-- invoice did not carry it, or the claim would be confirmed)
create or replace function public.zella_offer_hold_may_lapse(p_business_id uuid, p_claimed_at timestamptz) returns boolean
language sql stable security definer set search_path = public as $$
  select public.zella_payments_live() and exists (
    select 1 from public.payments p where p.business_id = p_business_id and p.status in ('succeeded', 'refunded') and p.paid_at > p_claimed_at
       and p.metadata ->> 'billing_reason' in ('subscription_create', 'subscription_cycle', 'subscription_update'));
$$;

-- the offer reads say whether the code works (code_enabled: no turned-off time), so a turned-off code never shows as on
do $$ begin
  perform pg_temp.zella_discount_controls_swap('public.zella_offers_list()', '46a5ad3933bef3859bc238f0b5368079',
    E'''max_redemptions'', o.max_redemptions, ''needs_approval'', o.needs_approval, ''updated_at'', o.updated_at,\n',
    E'''max_redemptions'', o.max_redemptions, ''needs_approval'', o.needs_approval, ''updated_at'', o.updated_at,\n'
    || E'        ''code_enabled'', o.code_disabled_at is null,   /* zella_discount_controls */\n');
  perform pg_temp.zella_discount_controls_swap('public.zella_offer_detail(uuid)', '66c4f126eaee775fe7d80083e0a1c476',
    E'      ''needs_approval_now'', public.zella_offer_needs_approval(o)),\n',
    E'      ''needs_approval_now'', public.zella_offer_needs_approval(o),\n'
    || E'      ''code_enabled'', o.code_disabled_at is null),   /* zella_discount_controls */\n');
end $$;

do $$ begin
  perform pg_temp.zella_discount_controls_swap('public.zella_offers_tick(text)', '477d173392027c5111f69d1e6dc71373',
    E'    where status = ''pending'' and hold_until < now() returning id, offer_id, business_id)\n',
    E'    where status = ''pending'' and hold_until < now()\n'
    || E'      and public.zella_offer_hold_may_lapse(business_id, created_at)   /* zella_discount_controls: never while payments are off */\n'
    || E'    returning id, offer_id, business_id)\n');
  perform pg_temp.zella_discount_controls_swap('public.zella_offers_tick(text)', '477d173392027c5111f69d1e6dc71373',
    E'  get diagnostics v_lapsed = row_count;\n',
    E'  get diagnostics v_lapsed = row_count;\n'
    || E'  -- approvals past their date expire; the reminder and digest records, once a day (zella_discount_controls)\n'
    || E'  perform public.zella_discount_approvals_sweep();\n'
    || E'  if not exists (select 1 from public.platform_alerts where dedupe_key = ''discount_digest:'' || to_char(now() at time zone ''UTC'', ''YYYY-MM-DD'')) then\n'
    || E'    perform public.zella_discount_daily_digest();\n'
    || E'  end if;\n');
  perform pg_temp.zella_discount_controls_swap('public.zella_offer_find_code(text)', '711c0fdcb8a49a8ddf48af01697e6fff',
    E'  where o.code is not null and',
    E'  where o.code is not null and o.code_disabled_at is null and');
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 2. Offer edits audited with before and after
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_offer_terms_audit_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare k text; o jsonb := to_jsonb(old); n jsonb := to_jsonb(new); b jsonb := '{}'; a jsonb := '{}';
  c_terms constant text[] := array['name', 'description', 'offer_type', 'discount_kind', 'percent_off_bp', 'amount_off_cents', 'currency',
    'duration', 'duration_months', 'timezone', 'starts_at', 'ends_at', 'eligibility', 'max_redemptions', 'max_per_business', 'code',
    'code_case_sensitive', 'stackable', 'channels', 'code_disabled_at'];
begin
  foreach k in array c_terms loop
    if (o -> k) is distinct from (n -> k) then b := b || jsonb_build_object(k, o -> k); a := a || jsonb_build_object(k, n -> k); end if;
  end loop;
  if a <> '{}'::jsonb then
    insert into public.audit_logs (user_id, action, entity_type, entity_id, old_data, new_data)
    values (auth.uid(), 'offer.terms_changed', 'offer', new.id, b, a || jsonb_build_object('version', new.version));
  end if;
  return new;
end $$;

drop trigger if exists zella_offer_terms_audit on public.offers;
create trigger zella_offer_terms_audit after update on public.offers for each row execute function public.zella_offer_terms_audit_trg();

-- ---------------------------------------------------------------------------------------------------------------
-- 3. Coupon codes (O6)
-- ---------------------------------------------------------------------------------------------------------------
-- a readable code: 10 characters from 31 (no 0, O, 1, I or L), from the random bytes of a version 4 UUID
create or replace function public.zella_offer_code_new() returns text
language plpgsql volatile set search_path = public as $$
declare c constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789'; b bytea; v text; i int; n int := 0;
begin
  loop
    b := uuid_send(gen_random_uuid()); v := '';
    for i in 0..9 loop v := v || substr(c, get_byte(b, i + (case when i >= 6 then 1 else 0 end)) % 31 + 1, 1); end loop;
    exit when not exists (select 1 from public.offers where lower(code) = lower(v));
    n := n + 1; if n > 20 then raise exception 'CODE_SPACE'; end if;
  end loop;
  return v;
end $$;

-- a Zella Voice owner gives a draft offer a generated code (codes are terms: set while the offer is a draft). Codes:
-- NOT_ALLOWED, OWNER_ONLY, MFA_REQUIRED, NOT_FOUND, NOT_DRAFT.
create or replace function public.zella_admin_offer_code_generate(p_offer_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare o public.offers; v text;
begin
  perform public.zella_admin_require('billing.manage');
  if not public.zella_is_zella_owner() then raise exception 'OWNER_ONLY'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  select * into o from public.offers where id = p_offer_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  if o.status <> 'draft' then raise exception 'NOT_DRAFT'; end if;
  v := public.zella_offer_code_new();
  update public.offers set code = v, code_case_sensitive = false, updated_at = now() where id = o.id;   -- audited by the terms trigger
  return jsonb_build_object('offer_id', o.id, 'code', v);
end $$;

-- turn one code off (a leaked code) without ending its offer, or back on. Off: billing.manage + MFA (a kill switch, like
-- pause, INC-1); on: a Zella Voice owner. A reason is required to turn it off. Audited by the terms trigger and here.
-- Codes: NOT_ALLOWED, OWNER_ONLY, MFA_REQUIRED, NOT_FOUND, NO_CODE, NOTE_REQUIRED.
create or replace function public.zella_admin_offer_code_switch(p_offer_id uuid, p_enabled boolean, p_note text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid; o public.offers;
begin
  v_uid := public.zella_admin_require('billing.manage');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if p_enabled is null then raise exception 'INVALID_INPUT'; end if;
  if p_enabled and not public.zella_is_zella_owner() then raise exception 'OWNER_ONLY'; end if;
  if not p_enabled and length(btrim(coalesce(p_note, ''))) not between 5 and 500 then raise exception 'NOTE_REQUIRED'; end if;
  select * into o from public.offers where id = p_offer_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  if o.code is null then raise exception 'NO_CODE'; end if;
  if p_enabled = (o.code_disabled_at is null) then return jsonb_build_object('result', 'unchanged', 'code_enabled', p_enabled); end if;
  update public.offers set code_disabled_at = case when p_enabled then null else now() end,
         code_disabled_by = case when p_enabled then null else v_uid end, updated_at = now() where id = o.id;
  insert into public.audit_logs (user_id, action, entity_type, entity_id, old_data, new_data)
  values (v_uid, case when p_enabled then 'offer.code_enabled' else 'offer.code_disabled' end, 'offer', o.id,
          jsonb_build_object('code_enabled', o.code_disabled_at is null), jsonb_build_object('code_enabled', p_enabled, 'note', nullif(btrim(p_note), '')));
  return jsonb_build_object('result', 'saved', 'code_enabled', p_enabled);
end $$;

-- who used an offer or its code, one page at a time (SCL-1). billing.view + MFA.
-- p: { offer_id (required), status: all | pending | confirmed | cancelled | lapsed | reversed | failed, page, size: 25 | 50 | 100 }
create or replace function public.zella_admin_offer_claims_page(p jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_offer uuid; v_status text; v_size int; v_page int := 0; v_total int; v_totals jsonb; v_rows jsonb;
begin
  perform public.zella_admin_require('billing.view');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if p is null or jsonb_typeof(p) <> 'object' or coalesce(p ->> 'offer_id', '') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    raise exception 'INVALID_INPUT';
  end if;
  v_offer := (p ->> 'offer_id')::uuid;
  if not exists (select 1 from public.offers where id = v_offer) then raise exception 'NOT_FOUND'; end if;
  v_status := coalesce(nullif(p ->> 'status', ''), 'all');
  if v_status not in ('all', 'pending', 'confirmed', 'cancelled', 'lapsed', 'reversed', 'failed') then raise exception 'INVALID_INPUT'; end if;
  v_size := case when p ->> 'size' in ('25', '50', '100') then (p ->> 'size')::int else 25 end;
  if coalesce(p ->> 'page', '') ~ '^\d{1,9}$' then v_page := least(100000, (p ->> 'page')::int); end if;
  select jsonb_build_object('all', count(*), 'pending', count(*) filter (where status = 'pending'), 'confirmed', count(*) filter (where status = 'confirmed'),
           'cancelled', count(*) filter (where status = 'cancelled'), 'lapsed', count(*) filter (where status = 'lapsed'),
           'reversed', count(*) filter (where status = 'reversed'), 'failed', count(*) filter (where status = 'failed'),
           'by_code', count(*) filter (where source = 'code')),
         count(*) filter (where v_status = 'all' or status = v_status)
    into v_totals, v_total from public.offer_redemptions where offer_id = v_offer;
  v_page := least(v_page, greatest(0, ceil(v_total::numeric / v_size)::int - 1));
  select coalesce(jsonb_agg(jsonb_build_object('redemption_id', r.id, 'business_id', r.business_id, 'business_name', b.name, 'status', r.status,
           'source', r.source, 'claimed_at', r.created_at,
           'claimed_by', case when r.claimed_by is null then null else jsonb_build_object('id', r.claimed_by, 'email', u.email) end,
           'approval', a.status, 'hold_until', r.hold_until, 'confirmed_at', r.confirmed_at, 'ended_at', r.ended_at,
           'charged', r.status = 'confirmed' and pm.metadata ->> 'offer_redemption_id' = r.id::text,
           'discount_charged', case when r.status = 'confirmed' and pm.metadata ->> 'offer_redemption_id' = r.id::text
                                    then jsonb_build_object('amount_minor', r.discount_cents, 'currency', upper(coalesce(r.terms ->> 'currency', 'usd'))) end)
         order by r.created_at desc, r.id), '[]'::jsonb)
    into v_rows
    from (select * from public.offer_redemptions x where x.offer_id = v_offer and (v_status = 'all' or x.status = v_status)
           order by x.created_at desc, x.id offset v_page * v_size limit v_size) r
    join public.businesses b on b.id = r.business_id
    left join auth.users u on u.id = r.claimed_by
    left join public.discount_approvals a on a.redemption_id = r.id
    left join public.payments pm on pm.id = r.payment_id;
  return jsonb_build_object('offer_id', v_offer, 'status', v_status, 'page', v_page, 'size', v_size, 'total', v_total, 'totals', v_totals,
    'payments', case when public.zella_payments_live() then 'on' else 'off' end, 'rows', v_rows);
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 4. How many businesses have a discount, and its value at list price
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_admin_discount_report() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v jsonb; v_live boolean := public.zella_payments_live();
begin
  perform public.zella_admin_require('billing.view');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  with f as (select * from public.zella_business_pricing_flags(null) where setup or offer or pending),
       e as (select f.*, public.zella_plan_effective_price(f.id) as ep from f)
  select jsonb_build_object(
      'businesses_with_discount', count(*) filter (where setup or offer),
      'setup_discounts', count(*) filter (where setup), 'offers', count(*) filter (where offer and not setup),
      'waiting_for_approval', count(*) filter (where pending),
      -- a month at list price: a yearly fee's discount counted as a twelfth, half up (whole cents)
      'monthly_value_at_list', jsonb_build_object('amount_minor', coalesce(sum(case when ep ->> 'interval' = 'yearly'
              then ((ep ->> 'discount_minor')::bigint + 6) / 12 else (ep ->> 'discount_minor')::bigint end) filter (where (ep ->> 'discount_minor') is not null), 0),
            'currency', 'USD'),
      'not_counted', count(*) filter (where (setup or offer) and (ep ->> 'discount_minor') is null))
    into v from e;
  return v || jsonb_build_object('payments', case when v_live then 'on' else 'off' end, 'charged', false,
    'label', case when v_live then 'Discounts at list price, a month. Not yet taken off any Stripe charge.'
                  else 'Discounts at list price, a month. Not charged: payments are off.' end);
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 5. Upgrade or downgrade preview: the discount carried, the setup fee difference (read only)
-- ---------------------------------------------------------------------------------------------------------------
-- Codes: NOT_ALLOWED, MFA_REQUIRED, NOT_FOUND, INVALID_INPUT, NO_PLAN, CUSTOM_IS_QUOTED.
create or replace function public.zella_admin_plan_change_preview(p_business_id uuid, p_tier text, p_interval text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare b public.business_plans; pp public.pricing_plans; cv text; cur jsonb; d public.business_plan_discounts; pol public.billing_discount_policy;
        v_list bigint; v_disc bigint := 0; v_source text; st jsonb; v_old_month numeric; v_new_month numeric; v_yearly_reason text;
begin
  perform public.zella_admin_require('billing.view');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if p_business_id is null or not exists (select 1 from public.businesses where id = p_business_id) then raise exception 'NOT_FOUND'; end if;
  if p_tier = 'custom' then raise exception 'CUSTOM_IS_QUOTED'; end if;
  if coalesce(p_tier, '') not in ('core', 'nova', 'apex') or coalesce(p_interval, '') not in ('monthly', 'yearly') then raise exception 'INVALID_INPUT'; end if;
  b := public.zella_billing_plan_current(p_business_id);
  if b.id is null then raise exception 'NO_PLAN'; end if;
  pol := public.zella_discount_policy();
  select version into cv from public.pricing_catalog_versions where is_current;
  select * into pp from public.pricing_plans where catalog_version = cv and tier = p_tier;
  v_list := case when p_interval = 'yearly' then pp.yearly_price_cents else pp.monthly_price_cents end;
  cur := public.zella_plan_effective_price(p_business_id);
  -- the discount carries over (O1, O2): the setup discount in force as the same percent (already approved), else the
  -- running offer that applies now: a percent as a percent, a fixed amount capped at the new fee, the yearly rule again
  d := public.zella_plan_discount_in_force(p_business_id);
  if d.id is not null and d.percent_bp > 0 then
    v_disc := v_list - public.zella_plan_fee_after_discount(v_list, d.percent_bp); v_source := 'setup';
  else
    select x.value into st from jsonb_array_elements(cur -> 'steps') as x(value) where (x.value ->> 'applied')::boolean and x.value ->> 'source' = 'offer' limit 1;
    if st is not null then
      v_disc := case when st ->> 'kind' = 'percent' then v_list - public.zella_plan_fee_after_discount(v_list, (st ->> 'percent_off_bp')::int)
                     else least((st ->> 'amount_off_minor')::bigint, v_list) end;
      if p_interval = 'yearly' and not public.zella_offer_for_yearly((select o.eligibility from public.offers o where o.id = (st ->> 'offer_id')::uuid)) then
        if pol.yearly_offer_rule = 'refuse' then v_disc := 0; v_yearly_reason := 'not_on_yearly_plans'; else v_disc := (v_disc + 6) / 12; end if;
      end if;
      v_source := case when v_disc > 0 then 'offer' end;
    end if;
  end if;
  v_old_month := case when b.billing_interval = 'yearly' then b.price_cents / 12.0 else b.price_cents end;
  v_new_month := case when p_interval = 'yearly' then v_list / 12.0 else v_list end;
  return jsonb_build_object('business_id', p_business_id, 'currency', 'USD', 'rounding', 'half_up_cents', 'catalog_version', cv,
    'direction', case when v_new_month > v_old_month then 'upgrade' when v_new_month < v_old_month then 'downgrade' else 'same_price' end,
    'current', jsonb_build_object('tier', b.tier, 'interval', b.billing_interval, 'list_minor', cur -> 'list_minor',
                 'discount_minor', cur -> 'discount_minor', 'amount_minor', cur -> 'amount_minor', 'setup_fee_minor', b.setup_fee_cents),
    'new', jsonb_build_object('tier', p_tier, 'interval', p_interval, 'list_minor', v_list, 'discount_minor', v_disc,
             'amount_minor', v_list - v_disc, 'discount_source', v_source, 'discount_not_carried', v_yearly_reason),
    -- the price list: an upgrade pays the difference in setup fee; never discounted (P3), never below 0
    'setup_fee_difference', jsonb_build_object('amount_minor', greatest(0, pp.setup_fee_cents - b.setup_fee_cents), 'currency', 'USD', 'discounted', false),
    'charged_by_stripe', false);
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 6. Support's read-only view of one business's billing (no cost or margin); every read is audited
-- ---------------------------------------------------------------------------------------------------------------
-- Codes: NOT_ALLOWED, MFA_REQUIRED, NOT_FOUND.
create or replace function public.zella_admin_business_billing_view(p_business_id uuid) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare v_uid uuid; b public.business_plans; v jsonb; cv text;
begin
  v_uid := public.zella_admin_require('businesses.view');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if p_business_id is null or not exists (select 1 from public.businesses where id = p_business_id) then raise exception 'NOT_FOUND'; end if;
  b := public.zella_billing_plan_current(p_business_id);
  select version into cv from public.pricing_catalog_versions where is_current;
  v := jsonb_build_object(
    'business_id', p_business_id, 'business_name', (select name from public.businesses where id = p_business_id),
    'payments', case when public.zella_payments_live() then 'on' else 'off' end,
    'plan', case when b.id is null then null else jsonb_build_object('version', b.version, 'tier', b.tier, 'interval', b.billing_interval,
              'catalog_version', b.catalog_version, 'current_catalog_version', cv, 'saved_at', b.created_at,
              -- the price list's 12 month hold, from when this version took effect
              'price_held_until', b.effective_from + interval '12 months') end,
    'price', public.zella_plan_effective_price(p_business_id),
    'claims', coalesce((select jsonb_agg(jsonb_build_object('redemption_id', r.id, 'offer_name', r.terms ->> 'offer_name', 'status', r.status,
                 'claimed_at', r.created_at, 'ended_at', r.ended_at, 'approval', a.status,
                 'in_words', case r.status
                   when 'pending' then case when a.status = 'pending' then 'Waiting for the owner''s approval.'
                                            when public.zella_payments_live() then 'Waiting for the next plan invoice.'
                                            else 'Saved. Payments are off, so nothing is charged or taken off yet.' end
                   -- the words follow the payment evidence, not the status alone: claims recorded before the invoice rule (or
                   -- confirmed by a payment that didn't carry them) are shown as recorded, never as taken off or skipped
                   when 'confirmed' then case when pm.metadata ->> 'offer_redemption_id' = r.id::text and coalesce(r.discount_cents, 0) > 0
                                              then 'Taken off a plan invoice.'
                                              else 'Marked as used. No plan invoice on record shows it taken off.' end
                   when 'lapsed' then case when exists (select 1 from public.payments p where p.business_id = r.business_id
                                                          and p.status in ('succeeded', 'refunded') and p.paid_at > r.created_at
                                                          and p.paid_at <= least(coalesce(r.hold_until, r.ended_at, now()), coalesce(r.ended_at, now()))
                                                          and p.metadata ->> 'billing_reason' in ('subscription_create', 'subscription_cycle', 'subscription_update'))
                                           then 'Ended: a plan invoice was paid without it during the hold.'
                                           else 'Ended: its hold ran out.' end
                   when 'cancelled' then coalesce(r.note, 'Cancelled.')
                   when 'reversed' then 'Reversed after a refund.'
                   else 'Failed.' end) order by r.created_at desc)
               from (select * from public.offer_redemptions x where x.business_id = p_business_id order by x.created_at desc limit 50) r
               left join public.discount_approvals a on a.redemption_id = r.id left join public.payments pm on pm.id = r.payment_id), '[]'::jsonb),
    'price_history', coalesce((select jsonb_agg(jsonb_build_object('version', x.version, 'tier', x.tier, 'interval', x.billing_interval,
                 'price_minor', x.price_cents, 'setup_fee_minor', x.setup_fee_cents, 'currency', x.currency, 'catalog_version', x.catalog_version,
                 'saved_at', x.created_at) order by x.version desc)
               from (select * from public.business_plans y where y.business_id = p_business_id order by y.version desc limit 50) x), '[]'::jsonb),
    'discount_history', coalesce((select jsonb_agg(jsonb_build_object('percent_bp', d.percent_bp, 'entered_at', d.entered_at,
                 'entered_by', (select u.email from auth.users u where u.id = d.entered_by), 'approval', a.status) order by d.seq desc)
               from (select * from public.business_plan_discounts z where z.business_id = p_business_id order by z.seq desc limit 50) d
               left join public.discount_approvals a on a.plan_discount_id = d.id), '[]'::jsonb),
    -- what happened, when and by whom; never the changed values (they may hold costs or personal data)
    'timeline', coalesce((select jsonb_agg(jsonb_build_object('action', l.action, 'at', l.created_at,
                 'by', (select u.email from auth.users u where u.id = l.user_id)) order by l.created_at desc)
               from (select * from public.audit_logs g where g.business_id = p_business_id
                       and (g.action like 'billing.%' or g.action like 'offer%') order by g.created_at desc limit 50) l), '[]'::jsonb));
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (p_business_id, v_uid, 'support.billing_viewed', 'business', p_business_id, jsonb_build_object('read', 'billing_view'));
  return v;
end $$;

revoke all on function public.zella_offer_hold_may_lapse(uuid, timestamptz) from public, anon, authenticated;
revoke all on function public.zella_offer_terms_audit_trg() from public, anon, authenticated;
revoke all on function public.zella_offer_code_new() from public, anon, authenticated;
revoke all on function public.zella_admin_offer_code_generate(uuid) from public, anon;
revoke all on function public.zella_admin_offer_code_switch(uuid, boolean, text) from public, anon;
revoke all on function public.zella_admin_offer_claims_page(jsonb) from public, anon;
revoke all on function public.zella_admin_discount_report() from public, anon;
revoke all on function public.zella_admin_plan_change_preview(uuid, text, text) from public, anon;
revoke all on function public.zella_admin_business_billing_view(uuid) from public, anon;
grant execute on function public.zella_admin_offer_code_generate(uuid) to authenticated, service_role;
grant execute on function public.zella_admin_offer_code_switch(uuid, boolean, text) to authenticated, service_role;
grant execute on function public.zella_admin_offer_claims_page(jsonb) to authenticated, service_role;
grant execute on function public.zella_admin_discount_report() to authenticated, service_role;
grant execute on function public.zella_admin_plan_change_preview(uuid, text, text) to authenticated, service_role;
grant execute on function public.zella_admin_business_billing_view(uuid) to authenticated, service_role;

do $$
declare s text;
  changed constant jsonb := '{
    "public.zella_offers_tick(text)": "b201020bb3cf8ae10964b90e300993dd",
    "public.zella_offer_find_code(text)": "ee776a4e6d7a561d389e3353b6ddb45b",
    "public.zella_offers_list()": "d4fb810a83779d2917b654b5f08da37a",
    "public.zella_offer_detail(uuid)": "2e9619d6c01fe625b90943baa5a0cde7"
  }';
begin
  for s in select jsonb_object_keys(changed) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> changed ->> s then raise exception 'VERSION_MISMATCH: % after the change is not this file''s version', s; end if;
  end loop;
end $$;

commit;
