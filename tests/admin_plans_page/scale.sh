#!/usr/bin/env bash
# Speed at scale for the Plans and offers page (zella_admin_plans_page, zella_admin_offers_page; SCL-1), on an ISOLATED
# copy of production's database (tests/lib/build_live.sh). Never production. Fake data only: 1,000 businesses, 800 with
# their own plan (2,000 versions in all), 900 subscriptions over every status, 20 shared plans, 300 offers and 20,000
# redemptions. Times every view and filter and fails any read above 100 ms (best of 5).
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZT_DB:-zella_plansbe}_scale
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "${ZPG_HOST:-/var/lib/postgresql/zella-sec}" "${ZPG_PORT:-55433}" "$DB" || exit 1   # its own database: never another server's, never the shared template
"$REPO/tests/lib/build_live.sh" $DB || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1"; }
"${P[@]}" -f "$REPO/sql/zella_admin_plans_page.sql" > /dev/null 2>&1 || { echo "FAIL zella_admin_plans_page"; exit 1; }
A=d6000000-0000-0000-0000-000000000001
q "insert into auth.users (id, email, invited_at) values ('$A','o@scale.test',now())" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('$A','zella_owner')" > /dev/null
q "alter table public.businesses disable trigger user; alter table public.business_plans disable trigger user;
   alter table public.subscriptions disable trigger user; alter table public.offers disable trigger user;
   alter table public.offer_redemptions disable trigger user" > /dev/null
q "insert into public.businesses (name, onboarding_status, created_at)
   select 'Scale ' || lpad(g::text, 4, '0'), (array['active','active','owner_setup','testing'])[1 + g % 4], now() - (g || ' hours')::interval
     from generate_series(1, 1000) g" > /dev/null
q "insert into public.plans (name, slug, limits, is_active) select 'Scale shared ' || g, 'scale-shared-' || g, '{}', g % 3 > 0 from generate_series(1, 20) g" > /dev/null
q "with b as (select id, row_number() over (order by name) as n from public.businesses where name like 'Scale %')
   insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, setup_fee_cents, minutes, texts, emails, team_seats,
       phone_numbers, locations, languages, idempotency_key, values_hash, created_by, created_at, effective_from)
   select b.id, v, (array['base','pro'])[1 + (b.n + v) % 2], 'monthly', 1000 + b.n, 0, 100, 100, 100, 1, 1, 1, array['en'],
          'scale-' || b.n || '-' || v, 'h', '$A', now() - ((4 - v) || ' days')::interval, now() - ((4 - v) || ' days')::interval
     from b cross join generate_series(1, 3) v where b.n <= 800 and (v <= 2 or b.n % 2 = 0)" > /dev/null
q "with b as (select id, row_number() over (order by name) as n from public.businesses where name like 'Scale %')
   insert into public.subscriptions (business_id, plan_id, status, billing_interval, current_period_start, current_period_end)
   select b.id, case when b.n > 800 then (select id from public.plans where slug = 'scale-shared-' || (1 + b.n % 20)) end,
          (array['trial','active','renewal_due','past_due','grace_period','cancelled','expired','pending_payment'])[1 + b.n % 8], 'monthly',
          now() - interval '10 days', now() + interval '20 days'
     from b where b.n <= 900" > /dev/null
q "insert into public.offers (name, offer_type, status, discount_kind, percent_off_bp, currency, duration, starts_at, ends_at, code, updated_at)
   select 'Scale offer ' || g, (array['percent_discount','promo_code','win_back'])[1 + g % 3],
          (array['draft','pending_approval','scheduled','active','paused','expired','archived'])[1 + g % 7], 'percent', 500, 'usd', 'once',
          now() - interval '5 days', now() + interval '25 days', 'SCALE' || g, now() - (g || ' minutes')::interval
     from generate_series(1, 300) g" > /dev/null
q "with o as (select id, row_number() over (order by name) as n from public.offers where name like 'Scale offer %'),
        b as (select id, row_number() over (order by name) as n from public.businesses where name like 'Scale %')
   insert into public.offer_redemptions (offer_id, business_id, status, source, idempotency_key, discount_cents)
   select o.id, b.id, (array['pending','confirmed','failed','reversed','cancelled','lapsed'])[1 + g % 6], 'admin', 'scale-redeem-' || g, 100
     from generate_series(1, 20000) g join o on o.n = 1 + g % 300 join b on b.n = 1 + g % 1000" > /dev/null
q "analyze" > /dev/null
[ "$(q "select count(*) from public.offer_redemptions where idempotency_key like 'scale-%'")" = 20000 ] || { echo "FAIL loading 20,000 redemptions"; exit 1; }
time_ms() { # function, request json -> best of 5 in ms, run as the owner
  "${P[@]}" -c "do \$\$ declare t timestamptz; best numeric := 1e9; i int; begin
    perform set_config('request.jwt.claims', json_build_object('sub','$A','role','authenticated','aal','aal2')::text, true);
    for i in 1..5 loop t := clock_timestamp(); perform public.$1('$2'::jsonb); best := least(best, extract(epoch from clock_timestamp() - t) * 1000); end loop;
    raise notice 'ms=%', round(best, 1); end \$\$" 2>&1 | sed -n 's/.*ms=\([0-9.]*\).*/\1/p'
}
fails=0
for spec in 'plans, first page|zella_admin_plans_page|{}' 'plans, page 9 of 100|zella_admin_plans_page|{"size":100,"page":9}' \
            'plans, last page|zella_admin_plans_page|{"size":100,"page":999}' 'plans, no plan|zella_admin_plans_page|{"plan":"none","size":100}' \
            'plans, pro and past due|zella_admin_plans_page|{"tier":"pro","subscription":"past_due","size":100}' \
            'plans, search|zella_admin_plans_page|{"search":"scale 07"}' 'shared plans|zella_admin_plans_page|{"view":"shared","size":100}' \
            'offers, first page|zella_admin_offers_page|{}' 'offers, active|zella_admin_offers_page|{"status":"active","size":100}' \
            'offers, last page|zella_admin_offers_page|{"size":100,"page":999}' 'offers, search|zella_admin_offers_page|{"search":"scale1"}'; do
  name=${spec%%|*}; rest=${spec#*|}; fn=${rest%%|*}; req=${rest#*|}; ms=$(time_ms "$fn" "$req")
  if [ -n "$ms" ] && awk "BEGIN{exit !($ms <= 100)}"; then echo "PASS $name: ${ms} ms (budget 100)"; else echo "FAIL $name: ${ms:-error} ms (budget 100)"; fails=$((fails + 1)); fi
done
echo "$fails failed"; [ $fails -eq 0 ]
