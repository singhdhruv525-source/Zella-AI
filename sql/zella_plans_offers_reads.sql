-- Zella Voice: the reads the Plans and offers page still needs (admin redesign page 5; owner decisions O1 to O4; owner
-- controls audit for Offers, Must 1 and 7, section 7; SCL-1, DB-11, NN-11). Read only: nothing here creates, prices or
-- changes a plan, discount or offer (BIL-1, BIZ-7), and nothing calls Stripe.
-- Purpose:
--   1. zella_plan_catalog_differences(plan) and zella_business_pricing_summary(business) (server only): one business's
--      price against the price list: tier, the catalog version it was priced from, the list price, the saved price, the
--      setup discount (in force or waiting), the offer, the fee after the discount (zella_plan_effective_price, the one
--      place that combines them) and whether it differs from the price list, with the reasons.
--   2. zella_admin_business_pricing_page(p jsonb) (billing.view + MFA): every business's discount and price in one
--      paginated read. p: { show: all (default) | discounted | pending_approval | differs | no_plan, search (business
--      name, at most 80 characters, plain text), page (from 0), size: 25 (default) | 50 | 100 }. Exact totals for the
--      search: businesses, with_plan, discounted, setup_discounts, offers, pending_approval, differs. Rows by name.
--   3. zella_admin_offers_page (exact text replacement): adds payments (on | off), capabilities and is_owner (what the
--      older zella_offers_list gave the screen), claims totals for the search and type { pending, applied_to_charge,
--      waiting_for_approval, total }, and per offer problems (for draft, waiting, scheduled and paused offers) and charges
--      { not_applied (pending claims: recorded, not taken off any charge), applied (confirmed by the plan invoice that
--      carried them), confirmed_unverified (confirmed before that rule, by any payment) }.
--   4. zella_admin_plans_page (exact text replacement, business view only): adds payments (on | off) and per row
--      pricing (the summary of item 1), so the list can show the fee after the discount and a "differs" flag.
-- Dependencies: sql/zella_admin_plans_page.sql, sql/zella_pricing_v11.sql, sql/zella_plan_discount_rule.sql,
-- sql/zella_plan_catalog_lock.sql (all built, not applied: apply them first), zella_payments_live (live).
-- Who can do what after it: billing.view + MFA reads; nobody else gets anything new.
-- Version guard (DB-3): the two page functions must be the versions this file was written against or this file's; the
-- four new functions absent or exactly this file's (md5 of each). Otherwise VERSION_MISMATCH and nothing changes. Safe to
-- run twice.
-- Verify: tests/plans_offers_reads/run.sh. Rollback: sql/rollback/zella_plans_offers_reads_rollback.sql.
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

create or replace function pg_temp.zella_plans_offers_reads_swap(p_sig text, p_md5 text, p_old text, p_new text) returns void
language plpgsql as $$
declare d text := pg_get_functiondef(p_sig::regprocedure);
begin
  if position(p_new in d) > 0 then return; end if;
  if md5(d) <> p_md5 and not exists (select 1 from public.zella_function_archive a where a.migration = 'zella_plans_offers_reads'
                                       and a.signature = p_sig and a.definition_md5 = p_md5) then
    raise exception 'VERSION_MISMATCH: % is not a version this file was written for', p_sig;
  end if;
  if (length(d) - length(replace(d, p_old, ''))) / length(p_old) <> 1 then raise exception 'VERSION_MISMATCH: % block not found once', p_sig; end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_plans_offers_reads', p_sig, d, md5(d)) on conflict (migration, signature) do nothing;
  execute replace(d, p_old, p_new);
end $$;

do $$
declare s text;
  changed constant jsonb := '{
    "public.zella_admin_offers_page(jsonb)": ["b45907a3b1ed4eaf4937c131e554315f", "4c57d0773fadb8b1321f4b38d8f96c38"],
    "public.zella_admin_plans_page(jsonb)": ["53f927fbde5f08c5acf7015c5bace588", "1858090d5e5d021dcdeadcb0b3583107"]
  }';
  -- the four reads this file makes, with this file's fingerprint: on a re-run each one present must still be exactly this
  -- file's, so a later change to one is never overwritten
  owned constant jsonb := '{
    "public.zella_plan_catalog_differences(public.business_plans)": "4f25b6c88681b37238fbc97c7e854449",
    "public.zella_business_pricing_summary(uuid)": "b4acbf600d7398bfce98e6b117f5f890",
    "public.zella_business_pricing_flags(text)": "9d50974369857877d76e1dea2c99bed3",
    "public.zella_admin_business_pricing_page(jsonb)": "9e12eb84692087d996fbbf60893e1f64"
  }';
begin
  if to_regprocedure('public.zella_plan_effective_price(uuid)') is null or to_regprocedure('public.zella_plan_evaluate_internal(jsonb)') is null
     or to_regprocedure('public.zella_payments_live()') is null or to_regclass('public.zella_function_archive') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_plan_discount_rule.sql and sql/zella_plan_catalog_lock.sql first';
  end if;
  for s in select jsonb_object_keys(changed) loop
    if to_regprocedure(s) is null or md5(pg_get_functiondef(s::regprocedure)) not in (changed -> s ->> 0, changed -> s ->> 1) then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s;
    end if;
  end loop;
  if exists (select 1 from jsonb_object_keys(owned) f where to_regprocedure(f) is not null)
     and not exists (select 1 from public.zella_function_archive where migration = 'zella_plans_offers_reads') then
    raise exception 'VERSION_MISMATCH: a function this file makes already exists';
  end if;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: % changed after this file made it', s;
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 1. One business's price against the price list (server only)
-- ---------------------------------------------------------------------------------------------------------------
-- why a saved plan version differs from the current price list; empty when it matches (or no plan is saved)
create or replace function public.zella_plan_catalog_differences(b public.business_plans) returns text[]
language plpgsql stable security definer set search_path = public as $$
declare cv text; pp public.pricing_plans; lim jsonb; v_ov bigint; d text[] := '{}';
begin
  if b.id is null then return d; end if;
  select version into cv from public.pricing_catalog_versions where is_current;
  if b.tier in ('base', 'pro') then return array['retired_tier']; end if;
  if b.catalog_version is null then d := d || 'no_catalog_version'::text;
  elsif b.catalog_version is distinct from cv then d := d || 'older_price_list'::text; end if;
  select * into pp from public.pricing_plans where catalog_version = cv and tier = b.tier;
  if pp.plan_code is null then return d; end if;
  if b.tier = 'custom' then
    if b.price_cents < (case when b.billing_interval = 'yearly' then pp.monthly_price_cents * 10 else pp.monthly_price_cents end)
       or b.setup_fee_cents < pp.setup_fee_cents then d := d || 'below_from_price'::text; end if;
    return d;
  end if;
  select jsonb_object_agg(limit_key, value) into lim from public.pricing_plan_limits where catalog_version = cv and plan_code = pp.plan_code;
  select unit_price_millicents into v_ov from public.pricing_overage where catalog_version = cv and plan_code = pp.plan_code and resource = 'minutes';
  if b.price_cents is distinct from (case when b.billing_interval = 'yearly' then pp.yearly_price_cents else pp.monthly_price_cents end) then d := d || 'price'::text; end if;
  if b.setup_fee_cents is distinct from pp.setup_fee_cents then d := d || 'setup_fee'::text; end if;
  if b.minutes is distinct from (lim ->> 'minutes')::int or b.texts is distinct from (lim ->> 'texts')::int or b.emails is distinct from (lim ->> 'emails')::int
     or b.team_seats is distinct from coalesce((lim ->> 'users')::int, 1000) or b.phone_numbers is distinct from (lim ->> 'phone_numbers_included')::int
     or b.locations is distinct from (lim ->> 'locations_included')::int then d := d || 'limits'::text; end if;
  -- the evaluator's rule: no minute rate in the price list, or one that isn't whole cents, is saved as no rate, so compare
  -- against null then (a plan saved with a rate the price list no longer has differs)
  if b.overage_cents_per_minute is distinct from (case when v_ov is not null and v_ov % 1000 = 0 then (v_ov / 1000)::int end) then
    d := d || 'overage'::text;
  end if;
  return d;
end $$;

create or replace function public.zella_business_pricing_summary(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare b public.business_plans := public.zella_billing_plan_current(p_business_id); ep jsonb; cv text; pp public.pricing_plans;
        v_diff text[]; v_list bigint; st jsonb; o jsonb;
begin
  select version into cv from public.pricing_catalog_versions where is_current;
  if b.id is not null then select * into pp from public.pricing_plans where catalog_version = cv and tier = b.tier; end if;
  v_list := case when pp.plan_code is null then null when b.billing_interval = 'yearly' then pp.yearly_price_cents else pp.monthly_price_cents end;
  v_diff := public.zella_plan_catalog_differences(b);
  ep := public.zella_plan_effective_price(p_business_id);
  select x.value into st from jsonb_array_elements(ep -> 'steps') as x(value) where x.value ->> 'source' = 'setup' limit 1;
  select x.value into o from jsonb_array_elements(ep -> 'steps') as x(value) where x.value ->> 'source' = 'offer'
   order by (x.value ->> 'applied')::boolean desc, x.value ->> 'claimed_at' desc limit 1;
  return jsonb_build_object(
    'tier', b.tier, 'plan_version', b.version, 'billing_interval', b.billing_interval, 'currency', coalesce(b.currency, 'USD'),
    'catalog_version', b.catalog_version, 'current_catalog_version', cv, 'locked', b.tier in ('core', 'nova', 'apex'),
    'list_price', case when pp.plan_code is null then null else jsonb_build_object('amount_minor', v_list, 'currency', pp.currency,
                  'from', pp.priced_per_business) end,
    'saved_price', case when b.id is null then null else jsonb_build_object('amount_minor', b.price_cents, 'currency', b.currency) end,
    'setup_discount', case when st is null then null else jsonb_build_object('percent_bp', st -> 'percent_bp', 'entered_at', st -> 'entered_at',
                      'entered_by', st -> 'entered_by', 'approved_by', st -> 'approved_by') end,
    'pending_setup_discount', ep -> 'pending_setup_discount',
    'offer', case when o is null then null else jsonb_build_object('redemption_id', o -> 'redemption_id', 'offer_id', o -> 'offer_id',
             'offer_name', o -> 'offer_name', 'status', o -> 'status', 'approval', o -> 'approval', 'applied', o -> 'applied',
             'reason', o -> 'reason', 'claimed_at', o -> 'claimed_at',
             'claimed_by', (select case when r.claimed_by is null then null else jsonb_build_object('id', r.claimed_by,
                             'email', (select u.email from auth.users u where u.id = r.claimed_by)) end
                              from public.offer_redemptions r where r.id = (o ->> 'redemption_id')::uuid)) end,
    'discount_minor', ep -> 'discount_minor', 'amount_minor', ep -> 'amount_minor', 'applied', ep -> 'applied',
    'differs_from_price_list', cardinality(v_diff) > 0, 'differences', to_jsonb(v_diff),
    'charged_by_stripe', false);
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 2. Every business's discount and price, one page at a time (billing.view and a two step sign in)
-- ---------------------------------------------------------------------------------------------------------------
-- each business's flags for the list's filters and totals (server only); search is lower-case plain text or null
create or replace function public.zella_business_pricing_flags(p_search text)
returns table (id uuid, name text, has_plan boolean, setup boolean, offer boolean, pending boolean, differs boolean)
language sql stable security definer set search_path = public as $$
  select b.id, b.name, (bp.c).id is not null,
         coalesce((public.zella_plan_discount_in_force(b.id)).percent_bp, 0) > 0,
         exists (select 1 from public.offer_redemptions x left join public.discount_approvals a on a.redemption_id = x.id
                  where x.business_id = b.id and public.zella_offer_redemption_running(x) and (a.id is null or a.status = 'approved')),
         exists (select 1 from public.discount_approvals a where a.business_id = b.id and a.status = 'pending'),
         cardinality(public.zella_plan_catalog_differences(bp.c)) > 0
    from public.businesses b
    cross join lateral (select public.zella_billing_plan_current(b.id) as c) bp
   where p_search is null or strpos(lower(b.name), p_search) > 0;
$$;

create or replace function public.zella_admin_business_pricing_page(p jsonb default '{}'::jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_show text; v_search text; v_size int; v_page int := 0; v_total int; v_totals jsonb; v_rows jsonb;
begin
  perform public.zella_admin_require('billing.view');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  p := coalesce(p, '{}'::jsonb);
  if jsonb_typeof(p) <> 'object' then raise exception 'INVALID_INPUT'; end if;
  v_show := coalesce(nullif(p ->> 'show', ''), 'all');
  if v_show not in ('all', 'discounted', 'pending_approval', 'differs', 'no_plan') then raise exception 'INVALID_INPUT'; end if;
  if p ? 'search' and jsonb_typeof(p -> 'search') not in ('string', 'null') then raise exception 'INVALID_INPUT'; end if;
  v_search := nullif(btrim(p ->> 'search'), '');
  if length(v_search) > 80 then raise exception 'INVALID_INPUT'; end if;
  v_search := lower(v_search);
  v_size := case when p ->> 'size' in ('25', '50', '100') then (p ->> 'size')::int else 25 end;
  if coalesce(p ->> 'page', '') ~ '^\d{1,9}(\.\d+)?$' then v_page := least(100000, floor((p ->> 'page')::numeric)::int); end if;

  select jsonb_build_object('businesses', count(*), 'with_plan', count(*) filter (where has_plan),
           'discounted', count(*) filter (where setup or offer), 'setup_discounts', count(*) filter (where setup),
           'offers', count(*) filter (where offer), 'pending_approval', count(*) filter (where pending),
           'differs', count(*) filter (where differs), 'no_plan', count(*) filter (where not has_plan)),
         count(*) filter (where v_show = 'all' or (v_show = 'discounted' and (setup or offer)) or (v_show = 'pending_approval' and pending)
                            or (v_show = 'differs' and differs) or (v_show = 'no_plan' and not has_plan))
    into v_totals, v_total from public.zella_business_pricing_flags(v_search);
  v_page := least(v_page, greatest(0, ceil(v_total::numeric / v_size)::int - 1));

  select coalesce(jsonb_agg(jsonb_build_object('business_id', k.id, 'business_name', k.name)
                            || public.zella_business_pricing_summary(k.id) order by k.name, k.id), '[]'::jsonb)
    into v_rows
    from (select * from public.zella_business_pricing_flags(v_search)
           where v_show = 'all' or (v_show = 'discounted' and (setup or offer)) or (v_show = 'pending_approval' and pending)
              or (v_show = 'differs' and differs) or (v_show = 'no_plan' and not has_plan)
           order by name, id offset v_page * v_size limit v_size) k;

  return jsonb_build_object('show', v_show, 'page', v_page, 'size', v_size, 'total', v_total, 'totals', v_totals,
    'payments', case when public.zella_payments_live() then 'on' else 'off' end, 'rows', v_rows);
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 3 and 4. The two existing page reads gain what the screens still read from older calls
-- ---------------------------------------------------------------------------------------------------------------
do $$ begin
  perform pg_temp.zella_plans_offers_reads_swap('public.zella_admin_offers_page(jsonb)', 'b45907a3b1ed4eaf4937c131e554315f',
    E'  return jsonb_build_object(''status'', v_status, ''type'', v_type, ''page'', v_page, ''size'', v_size, ''total'', v_total, ''totals'', v_totals, ''rows'', v_rows);\n',
    E'  -- zella_plans_offers_reads: problems and charges per offer; payments, capabilities, owner and claim totals\n'
    || E'  select coalesce(jsonb_agg(x.value || jsonb_build_object(\n'
    || E'           ''problems'', case when o.status in (''draft'', ''pending_approval'', ''scheduled'', ''paused'') then to_jsonb(public.zella_offer_problems(o)) else ''[]''::jsonb end,\n'
    || E'           ''charges'', (select jsonb_build_object(\n'
    || E'               ''not_applied'', count(*) filter (where r.status = ''pending''),\n'
    || E'               ''applied'', count(*) filter (where r.status = ''confirmed'' and pm.metadata ->> ''offer_redemption_id'' = r.id::text),\n'
    || E'               ''confirmed_unverified'', count(*) filter (where r.status = ''confirmed'' and pm.metadata ->> ''offer_redemption_id'' is distinct from r.id::text),\n'
    || E'               ''waiting_for_approval'', count(*) filter (where a.status = ''pending''))\n'
    || E'             from public.offer_redemptions r left join public.payments pm on pm.id = r.payment_id\n'
    || E'             left join public.discount_approvals a on a.redemption_id = r.id where r.offer_id = o.id))\n'
    || E'         order by x.n), ''[]''::jsonb)\n'
    || E'    into v_rows\n'
    || E'    from jsonb_array_elements(v_rows) with ordinality as x(value, n) join public.offers o on o.id = (x.value ->> ''id'')::uuid;\n'
    || E'  return jsonb_build_object(''status'', v_status, ''type'', v_type, ''page'', v_page, ''size'', v_size, ''total'', v_total, ''totals'', v_totals, ''rows'', v_rows,\n'
    || E'    ''payments'', case when public.zella_payments_live() then ''on'' else ''off'' end,\n'
    || E'    ''capabilities'', public.zella_offer_capabilities(), ''is_owner'', public.zella_is_zella_owner(),\n'
    || E'    ''claims'', (select jsonb_build_object(''pending'', count(*) filter (where r.status = ''pending''),\n'
    || E'                 ''applied_to_charge'', count(*) filter (where r.status = ''confirmed'' and pm.metadata ->> ''offer_redemption_id'' = r.id::text),\n'
    || E'                 ''waiting_for_approval'', count(*) filter (where a.status = ''pending''), ''total'', count(*))\n'
    || E'       from public.offer_redemptions r join public.offers o on o.id = r.offer_id\n'
    || E'       left join public.payments pm on pm.id = r.payment_id left join public.discount_approvals a on a.redemption_id = r.id\n'
    || E'      where (v_type is null or o.offer_type = v_type)\n'
    || E'        and (v_search is null or strpos(lower(o.name), v_search) > 0 or strpos(lower(coalesce(o.code, '''')), v_search) > 0)));\n');

  perform pg_temp.zella_plans_offers_reads_swap('public.zella_admin_plans_page(jsonb)', '53f927fbde5f08c5acf7015c5bace588',
    E'\n  return jsonb_build_object(''view'', v_view, ''page'', v_page, ''size'', v_size, ''total'', v_total, ''totals'', v_totals, ''rows'', v_rows);\n',
    E'\n  -- zella_plans_offers_reads: the fee after the discount and the price list check per business, and the payments switch\n'
    || E'  select coalesce(jsonb_agg(x.value || jsonb_build_object(''pricing'', public.zella_business_pricing_summary((x.value ->> ''business_id'')::uuid))\n'
    || E'                            order by x.n), ''[]''::jsonb)\n'
    || E'    into v_rows from jsonb_array_elements(v_rows) with ordinality as x(value, n);\n'
    || E'  return jsonb_build_object(''view'', v_view, ''page'', v_page, ''size'', v_size, ''total'', v_total, ''totals'', v_totals, ''rows'', v_rows,\n'
    || E'    ''payments'', case when public.zella_payments_live() then ''on'' else ''off'' end);\n');
end $$;

revoke all on function public.zella_plan_catalog_differences(public.business_plans) from public, anon, authenticated;
revoke all on function public.zella_business_pricing_summary(uuid) from public, anon, authenticated;
revoke all on function public.zella_business_pricing_flags(text) from public, anon, authenticated;
revoke all on function public.zella_admin_business_pricing_page(jsonb) from public, anon;
grant execute on function public.zella_business_pricing_summary(uuid) to service_role;
grant execute on function public.zella_admin_business_pricing_page(jsonb) to authenticated, service_role;

do $$
declare s text;
  changed constant jsonb := '{
    "public.zella_admin_offers_page(jsonb)": "4c57d0773fadb8b1321f4b38d8f96c38",
    "public.zella_admin_plans_page(jsonb)": "1858090d5e5d021dcdeadcb0b3583107"
  }';
  owned constant jsonb := '{
    "public.zella_plan_catalog_differences(public.business_plans)": "4f25b6c88681b37238fbc97c7e854449",
    "public.zella_business_pricing_summary(uuid)": "b4acbf600d7398bfce98e6b117f5f890",
    "public.zella_business_pricing_flags(text)": "9d50974369857877d76e1dea2c99bed3",
    "public.zella_admin_business_pricing_page(jsonb)": "9e12eb84692087d996fbbf60893e1f64"
  }';
begin
  for s in select jsonb_object_keys(changed) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> changed ->> s then raise exception 'VERSION_MISMATCH: % after the change is not this file''s version', s; end if;
  end loop;
  for s in select jsonb_object_keys(owned) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then raise exception 'VERSION_MISMATCH: % is not this file''s version', s; end if;
  end loop;
end $$;

commit;
