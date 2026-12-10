-- Zella Voice: the Plans and offers page's reads in database functions (admin redesign page 5; BIL-1 to BIL-9, DB-11,
-- SCL-1). Read only: nothing here creates, prices or changes a plan or an offer (BIL-1, BIZ-7), and nothing calls Stripe.
--   zella_admin_plans_page(p jsonb): one page of plans with exact totals.
--     p: { view: business (default) | shared, search (text, at most 80 characters, plain text, not a pattern),
--          plan: any (default) | saved | none, tier: base | pro, subscription: a subscription status | none,
--          page (from 0), size: 25 (default) | 50 | 100 }. plan, tier and subscription apply to the business view only.
--          An unknown view, plan, tier or subscription, a search that is too long or not text, or a request that isn't
--          an object is refused (INVALID_INPUT); another size is 25; a page past the end is the last page.
--     business view: one row per business (by name), with its own plan (business_plans, REQ-BIL-01) or null.
--       Answer: { view, page, size, total, totals: { businesses, with_plan, without_plan, by_tier: {base, pro},
--                 by_version: { "<n>": businesses whose newest saved version is n }, subscriptions_by_status:
--                 { <status>: n, none: n } } (all for the search, before the other filters), rows }.
--       Row: business_id, business_name, business_state (active | setup | suspended | cancelled),
--         plan: null | { id, name (Base | Pro), tier, current_version (newest saved), versions (how many saved),
--           in_force_version (the version the current period started with, as zella_plan_limits uses; before a
--           period, the newest), status (current | next_period: the newest isn't in force until the next period),
--           price { amount_minor, currency, interval }, setup_fee { amount_minor, currency },
--           overage_per_minute null | { amount_minor, currency }, limits { minutes, texts, emails, team_seats,
--           phone_numbers, locations, languages, trial_enabled, contact_limits }, last_changed_at, last_changed_by
--           null | { id, email } },
--         subscription: null | { status, billing_interval, trial_end_at, current_period_end, shared_plan_name }.
--     shared view: one row per shared plan (plans; their limits apply only to a business with no plan of its own).
--       Answer: { view, page, size, total, totals: { plans, active, inactive, subscriptions_by_status }, rows }.
--       Row: id, name, slug, status (active | inactive), current_version (null: shared plans aren't versioned),
--         price (always null: shared plan prices are stored as numeric dollars, not minor units, and are not used;
--         they never leave the database), limits and features (as stored), businesses (with a subscription on it),
--         subscriptions_by_status, last_changed_at (updated_at), last_changed_by (the newest plan.* audit row's admin).
--   zella_admin_offers_page(p jsonb): one page of offers and promotions with exact totals.
--     p: { status: all (default) | draft | pending_approval | scheduled | active | paused | expired | archived,
--          type: an offer type, search (name or code, at most 80 characters, plain text), page, size }.
--     Answer: { status, type, page, size, total, totals: { all, <status>: n } (for the search and type), rows }.
--       Row: id, name, offer_type, status, summary, discount { kind, percent_off_bp, amount_off_minor, currency },
--         duration, duration_months, timezone, starts_at, ends_at, code, channels, needs_approval, max_redemptions,
--         max_per_business, version, redemptions { pending, confirmed, failed, reversed, cancelled, lapsed, total },
--         businesses (with any redemption), businesses_holding (pending or confirmed), discount_confirmed
--         { amount_minor, currency } (amount_minor null when a confirmed redemption has no worked out amount),
--         created_at, updated_at, last_changed_at, last_changed_by null | { id, email }
--         (the newest admin change, never a business's claim). Active first, then waiting for approval, scheduled,
--         paused, draft, expired, archived; newest change first within each.
--       Never internal notes, eligibility rules or redemption keys.
-- Who: signed in platform admins with billing.view and a two step sign in (zella_admin_require, zella_mfa_satisfied;
-- SEC-5, SEC-9), like sql/zella_admin_documents.sql. Not callable signed out. Business members never get either.
-- Error codes (DB-12): NOT_ALLOWED, MFA_REQUIRED, INVALID_INPUT.
-- Needs zella_admin_ops.sql (zella_admin_require), zella_admin_mfa.sql, zella_billing_allowances.sql, zella_offers
-- (all live). Each function must be absent or exactly this file's version, otherwise VERSION_MISMATCH and nothing
-- changes. Nothing existing is replaced; the edge actions plans_list and business_plans_list keep working (DB-6).
-- Speed: tests/admin_plans_page/scale.sh (1,000 businesses): every read under 100 ms.
-- Needs the owner's approval before it is applied to production. Rollback: sql/rollback/zella_admin_plans_page_rollback.sql.
-- Tests: tests/admin_plans_page/run.sh.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text; known constant jsonb := '{
  "public.zella_admin_plans_page(jsonb)": "2a8cb5af336f389d61503bc0f665905b",
  "public.zella_admin_offers_page(jsonb)": "b45907a3b1ed4eaf4937c131e554315f"
}';
begin
  if to_regprocedure('public.zella_admin_require(text)') is null or to_regprocedure('public.zella_mfa_satisfied()') is null then
    raise exception 'VERSION_MISMATCH: zella_admin_require or zella_mfa_satisfied is missing';
  end if;
  if to_regclass('public.business_plans') is null or to_regclass('public.offers') is null or to_regclass('public.offer_redemptions') is null
     or to_regprocedure('public.zella_billing_period_bounds(uuid,timestamptz)') is null or to_regprocedure('public.zella_billing_plan_at(uuid,timestamptz)') is null
     or to_regprocedure('public.zella_offer_summary(public.offers)') is null then
    raise exception 'VERSION_MISMATCH: the billing tables, offers or their helpers are missing';
  end if;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is not null then
      if md5(pg_get_functiondef(to_regprocedure(s))) <> known ->> s then
        raise exception 'VERSION_MISMATCH: a different % already exists', s;
      end if;
    end if;
  end loop;
end $$;

create or replace function public.zella_admin_plans_page(p jsonb default '{}'::jsonb)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_view text; v_plan text; v_tier text; v_sub text; v_search text;
  v_size int; v_page int := 0; v_total int; v_totals jsonb; v_rows jsonb;
  c_subs constant text[] := array['trial','active','renewal_due','past_due','grace_period','cancelled','expired','pending_payment',
                                  'paused_nonpayment','suspended_dispute','none'];
begin
  perform public.zella_admin_require('billing.view');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  p := coalesce(p, '{}'::jsonb);
  if jsonb_typeof(p) <> 'object' then raise exception 'INVALID_INPUT'; end if;
  v_view := coalesce(nullif(p ->> 'view', ''), 'business');
  v_plan := coalesce(nullif(p ->> 'plan', ''), 'any');
  v_tier := nullif(p ->> 'tier', '');
  v_sub := nullif(p ->> 'subscription', '');
  if v_view not in ('business','shared') or v_plan not in ('any','saved','none') or v_tier not in ('base','pro')
     or not (v_sub = any (c_subs)) then raise exception 'INVALID_INPUT'; end if;
  if p ? 'search' and jsonb_typeof(p -> 'search') not in ('string','null') then raise exception 'INVALID_INPUT'; end if;
  v_search := nullif(btrim(p ->> 'search'), '');
  if length(v_search) > 80 then raise exception 'INVALID_INPUT'; end if;
  v_search := lower(v_search);
  v_size := case when p ->> 'size' in ('25','50','100') then (p ->> 'size')::int else 25 end;
  if coalesce(p ->> 'page', '') ~ '^\d{1,9}(\.\d+)?$' then v_page := least(100000, floor((p ->> 'page')::numeric)::int); end if;

  if v_view = 'shared' then
    select count(*), jsonb_build_object('plans', count(*), 'active', count(*) filter (where pl.is_active),
             'inactive', count(*) filter (where not pl.is_active),
             'subscriptions_by_status', coalesce((select jsonb_object_agg(x.status, x.n) from (
                 select s.status, count(*) as n from public.subscriptions s join public.plans q on q.id = s.plan_id
                  where v_search is null or strpos(lower(q.name), v_search) > 0 or strpos(lower(q.slug), v_search) > 0
                  group by s.status) x), '{}'::jsonb))
      into v_total, v_totals
      from public.plans pl
     where v_search is null or strpos(lower(pl.name), v_search) > 0 or strpos(lower(pl.slug), v_search) > 0;
    v_page := least(v_page, greatest(0, ceil(v_total::numeric / v_size)::int - 1));
    select coalesce(jsonb_agg(jsonb_build_object(
             'id', pl.id, 'name', pl.name, 'slug', pl.slug, 'status', case when pl.is_active then 'active' else 'inactive' end,
             'current_version', null, 'price', null, 'limits', pl.limits, 'features', pl.features,
             'businesses', (select count(distinct s.business_id) from public.subscriptions s where s.plan_id = pl.id),
             'subscriptions_by_status', coalesce((select jsonb_object_agg(x.status, x.n) from (
                 select s.status, count(*) as n from public.subscriptions s where s.plan_id = pl.id group by s.status) x), '{}'::jsonb),
             'last_changed_at', pl.updated_at,
             'last_changed_by', (select jsonb_build_object('id', a.user_id, 'email', u.email)
                                   from public.audit_logs a left join auth.users u on u.id = a.user_id
                                  where a.entity_type = 'plan' and a.entity_id = pl.id and a.user_id is not null
                                  order by a.created_at desc limit 1))
           order by pl.name, pl.id), '[]'::jsonb)
      into v_rows
      from (select * from public.plans pl
             where v_search is null or strpos(lower(pl.name), v_search) > 0 or strpos(lower(pl.slug), v_search) > 0
             order by pl.name, pl.id offset v_page * v_size limit v_size) pl;
    return jsonb_build_object('view', v_view, 'page', v_page, 'size', v_size, 'total', v_total, 'totals', v_totals, 'rows', v_rows);
  end if;

  -- business view: each business with its newest saved plan version (if any) and its one subscription (unique)
  with base as (
    select b.id, b.name, lp.version, lp.tier, s.status as sub_status
      from public.businesses b
      left join lateral (select bp.version, bp.tier from public.business_plans bp where bp.business_id = b.id
                          order by bp.version desc limit 1) lp on true
      left join public.subscriptions s on s.business_id = b.id
     where v_search is null or strpos(lower(b.name), v_search) > 0
  )
  select jsonb_build_object(
           'businesses', count(*),
           'with_plan', count(*) filter (where version is not null),
           'without_plan', count(*) filter (where version is null),
           'by_tier', jsonb_build_object('base', count(*) filter (where tier = 'base'), 'pro', count(*) filter (where tier = 'pro')),
           'by_version', coalesce((select jsonb_object_agg(x.version::text, x.n order by x.version) from (
               select b2.version, count(*) as n from base b2 where b2.version is not null group by b2.version) x), '{}'::jsonb),
           'subscriptions_by_status', coalesce((select jsonb_object_agg(x.st, x.n) from (
               select coalesce(b3.sub_status, 'none') as st, count(*) as n from base b3 group by 1) x), '{}'::jsonb)),
         count(*) filter (where (v_plan = 'any' or (v_plan = 'saved') = (version is not null))
                            and (v_tier is null or tier = v_tier)
                            and (v_sub is null or coalesce(sub_status, 'none') = v_sub))
    into v_totals, v_total
    from base;
  v_page := least(v_page, greatest(0, ceil(v_total::numeric / v_size)::int - 1));

  with base as (
    select b.id, b.name, b.onboarding_status, b.is_active, b.suspended_at, b.cancelled_at,
           (select max(bp.version) from public.business_plans bp where bp.business_id = b.id) as version,
           s.status as sub_status
      from public.businesses b
      left join public.subscriptions s on s.business_id = b.id
     where v_search is null or strpos(lower(b.name), v_search) > 0
  ), pg as (
    select base.* from base
     where (v_plan = 'any' or (v_plan = 'saved') = (base.version is not null))
       and (v_tier is null or (select bp.tier from public.business_plans bp where bp.business_id = base.id and bp.version = base.version) = v_tier)
       and (v_sub is null or coalesce(base.sub_status, 'none') = v_sub)
     order by base.name, base.id offset v_page * v_size limit v_size
  ), r as (
    select pg.*, bp as cur, s as sub, sp.name as shared_plan_name,
           (select count(*) from public.business_plans x where x.business_id = pg.id) as versions,
           public.zella_billing_period_bounds(pg.id, now()) as bnd
      from pg
      left join public.business_plans bp on bp.business_id = pg.id and bp.version = pg.version
      left join public.subscriptions s on s.business_id = pg.id
      left join public.plans sp on sp.id = s.plan_id
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'business_id', r.id, 'business_name', r.name,
           'business_state', case when r.cancelled_at is not null then 'cancelled' when r.suspended_at is not null then 'suspended'
                                  when r.onboarding_status = 'active' and r.is_active then 'active' else 'setup' end,
           'plan', case when (r.cur).id is null then null else jsonb_build_object(
             'id', (r.cur).id, 'name', case (r.cur).tier when 'pro' then 'Pro' else 'Base' end, 'tier', (r.cur).tier,
             'current_version', (r.cur).version, 'versions', r.versions, 'in_force_version', f.version,
             'status', case when f.version is distinct from (r.cur).version then 'next_period' else 'current' end,
             'price', jsonb_build_object('amount_minor', (r.cur).price_cents, 'currency', (r.cur).currency, 'interval', (r.cur).billing_interval),
             'setup_fee', jsonb_build_object('amount_minor', (r.cur).setup_fee_cents, 'currency', (r.cur).currency),
             'overage_per_minute', case when (r.cur).overage_cents_per_minute is null then null
                                        else jsonb_build_object('amount_minor', (r.cur).overage_cents_per_minute, 'currency', (r.cur).currency) end,
             'limits', jsonb_build_object('minutes', (r.cur).minutes, 'texts', (r.cur).texts, 'emails', (r.cur).emails,
                         'team_seats', (r.cur).team_seats, 'phone_numbers', (r.cur).phone_numbers, 'locations', (r.cur).locations,
                         'languages', to_jsonb((r.cur).languages), 'trial_enabled', (r.cur).trial_enabled, 'contact_limits', (r.cur).contact_limits),
             'last_changed_at', (r.cur).created_at,
             'last_changed_by', case when (r.cur).created_by is null then null
                                     else jsonb_build_object('id', (r.cur).created_by, 'email', (select u.email from auth.users u where u.id = (r.cur).created_by)) end) end,
           'subscription', case when (r.sub).id is null then null else jsonb_build_object(
             'status', (r.sub).status, 'billing_interval', (r.sub).billing_interval, 'trial_end_at', (r.sub).trial_end_at,
             'current_period_end', (r.sub).current_period_end, 'shared_plan_name', r.shared_plan_name) end)
         order by r.name, r.id), '[]'::jsonb)
    into v_rows
    from r
    left join lateral (select (case when r.bnd is not null then public.zella_billing_plan_at(r.id, (r.bnd ->> 'from')::timestamptz)
                                    else r.cur end).version) f on true;

  return jsonb_build_object('view', v_view, 'page', v_page, 'size', v_size, 'total', v_total, 'totals', v_totals, 'rows', v_rows);
end $$;

create or replace function public.zella_admin_offers_page(p jsonb default '{}'::jsonb)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_status text; v_type text; v_search text; v_size int; v_page int := 0; v_total int; v_totals jsonb; v_rows jsonb;
  c_status constant text[] := array['draft','pending_approval','scheduled','active','paused','expired','archived'];
  c_types constant text[] := array['percent_discount','fixed_discount','annual_promo','business_specific','industry_specific','size_specific',
                                   'promo_code','custom_negotiated','intro_pricing','referral','win_back','free_trial'];
begin
  perform public.zella_admin_require('billing.view');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  p := coalesce(p, '{}'::jsonb);
  if jsonb_typeof(p) <> 'object' then raise exception 'INVALID_INPUT'; end if;
  v_status := coalesce(nullif(p ->> 'status', ''), 'all');
  v_type := nullif(p ->> 'type', '');
  if not (v_status = 'all' or v_status = any (c_status)) or not (v_type = any (c_types)) then raise exception 'INVALID_INPUT'; end if;
  if p ? 'search' and jsonb_typeof(p -> 'search') not in ('string','null') then raise exception 'INVALID_INPUT'; end if;
  v_search := nullif(btrim(p ->> 'search'), '');
  if length(v_search) > 80 then raise exception 'INVALID_INPUT'; end if;
  v_search := lower(v_search);
  v_size := case when p ->> 'size' in ('25','50','100') then (p ->> 'size')::int else 25 end;
  if coalesce(p ->> 'page', '') ~ '^\d{1,9}(\.\d+)?$' then v_page := least(100000, floor((p ->> 'page')::numeric)::int); end if;

  select jsonb_build_object('all', count(*)) || coalesce((select jsonb_object_agg(k, 0) from unnest(c_status) k), '{}'::jsonb)
         || coalesce(jsonb_object_agg(o.status, o.n) filter (where o.status is not null), '{}'::jsonb),
         coalesce(sum(o.n) filter (where v_status = 'all' or o.status = v_status), 0)
    into v_totals, v_total
    from (select o.status, count(*) as n from public.offers o
           where (v_type is null or o.offer_type = v_type)
             and (v_search is null or strpos(lower(o.name), v_search) > 0 or strpos(lower(coalesce(o.code, '')), v_search) > 0)
           group by o.status) o;
  v_totals := jsonb_set(v_totals, '{all}', to_jsonb((select coalesce(sum(value::int), 0) from jsonb_each_text(v_totals - 'all'))));
  v_page := least(v_page, greatest(0, ceil(v_total::numeric / v_size)::int - 1));

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', o.id, 'name', o.name, 'offer_type', o.offer_type, 'status', o.status, 'summary', public.zella_offer_summary(o),
           'discount', jsonb_build_object('kind', o.discount_kind, 'percent_off_bp', o.percent_off_bp, 'amount_off_minor', o.amount_off_cents, 'currency', o.currency),
           'duration', o.duration, 'duration_months', o.duration_months, 'timezone', o.timezone, 'starts_at', o.starts_at, 'ends_at', o.ends_at,
           'code', o.code, 'channels', to_jsonb(o.channels), 'needs_approval', o.needs_approval, 'max_redemptions', o.max_redemptions,
           'max_per_business', o.max_per_business, 'version', o.version,
           'redemptions', jsonb_build_object('pending', rd.pending, 'confirmed', rd.confirmed, 'failed', rd.failed, 'reversed', rd.reversed,
                                             'cancelled', rd.cancelled, 'lapsed', rd.lapsed, 'total', rd.total),
           'businesses', rd.businesses, 'businesses_holding', rd.holding,
           'discount_confirmed', jsonb_build_object('amount_minor', rd.discount, 'currency', o.currency),
           'created_at', o.created_at, 'updated_at', o.updated_at, 'last_changed_at', o.updated_at,
           'last_changed_by', (select jsonb_build_object('id', e.actor, 'email', u.email)
                                 from public.offer_events e left join auth.users u on u.id = e.actor
                                where e.offer_id = o.id and e.business_id is null and e.actor is not null
                                order by e.created_at desc limit 1))
         order by k.rank, o.updated_at desc, o.id), '[]'::jsonb)
    into v_rows
    from (select o.id as offer_id, o.updated_at, array_position(array['active','pending_approval','scheduled','paused','draft','expired','archived'], o.status) as rank
            from public.offers o
           where (v_status = 'all' or o.status = v_status) and (v_type is null or o.offer_type = v_type)
             and (v_search is null or strpos(lower(o.name), v_search) > 0 or strpos(lower(coalesce(o.code, '')), v_search) > 0)
           order by rank, o.updated_at desc, o.id offset v_page * v_size limit v_size) k
    join public.offers o on o.id = k.offer_id
    cross join lateral (
      select count(*) filter (where x.status = 'pending') as pending, count(*) filter (where x.status = 'confirmed') as confirmed,
             count(*) filter (where x.status = 'failed') as failed, count(*) filter (where x.status = 'reversed') as reversed,
             count(*) filter (where x.status = 'cancelled') as cancelled, count(*) filter (where x.status = 'lapsed') as lapsed,
             count(*) as total, count(distinct x.business_id) as businesses,
             count(distinct x.business_id) filter (where x.status in ('pending','confirmed')) as holding,
             -- a confirmed redemption whose amount was never worked out makes the total unknown (null), never a
             -- partial sum; no confirmed redemption is 0
             case when bool_or(x.status = 'confirmed' and x.discount_cents is null) then null
                  else coalesce(sum(x.discount_cents) filter (where x.status = 'confirmed'), 0) end as discount
        from public.offer_redemptions x where x.offer_id = o.id) rd;

  return jsonb_build_object('status', v_status, 'type', v_type, 'page', v_page, 'size', v_size, 'total', v_total, 'totals', v_totals, 'rows', v_rows);
end $$;

revoke all on function public.zella_admin_plans_page(jsonb) from public, anon;
revoke all on function public.zella_admin_offers_page(jsonb) from public, anon;
grant execute on function public.zella_admin_plans_page(jsonb) to authenticated, service_role;
grant execute on function public.zella_admin_offers_page(jsonb) to authenticated, service_role;

commit;
