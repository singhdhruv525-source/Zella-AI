#!/usr/bin/env bash
# Speed at scale for the admin Businesses list (zella_admin_businesses_page; SCL-1), on an ISOLATED copy of
# production's database (tests/lib/build_live.sh). Never production. Loads 1,000 businesses across the 28 industries,
# 1,000 owners (members with accounts), 1,000 owner invitations, 300,000 calls, 2,000 alerts and 500 failing
# integrations, then times four list requests and fails any above 150 ms (best of 5; owner decision 1 Dec 2026).
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# run-unique names (the database and build_live.sh's template), claimed for the whole run (tests/lib/name_claim.sh,
# #740): concurrent runs never share or drop each other's database; only what this run made is dropped (CodeAnt on #750)
ZSFX="$$_$RANDOM"; DB=${ZT_DB:-zt_admin_businesses_scale_$ZSFX}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zt_admin_businesses_scale_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"; zclaim_init "$DB" "$ZPG_TEMPLATE"
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1   # this process too, not only the builder's
# the state just before sql/zella_industry_identity.sql (applied 9 Dec 2026, sql/MANIFEST), which this suite applies itself
zclaim_build --until zella_industry_identity || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1"; }
# a fixture step that fails stops the test: timings on a partial dataset would prove nothing
setup() { "${P[@]}" -c "$1" > /dev/null || { echo "FAIL fixture setup: ${1:0:60}..."; exit 1; }; }
setup "truncate public.industries cascade"
"$REPO/tests/fixtures/load_reference.sh" $DB > /dev/null || exit 1
for f in zella_industry_identity zella_admin_businesses_page; do "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null || { echo "FAIL $f"; exit 1; }; done
setup "insert into auth.users (id, email, invited_at) values ('d4000000-0000-0000-0000-000000000001','o@scale.test',now())"
setup "insert into public.platform_admins (user_id, role) values ('d4000000-0000-0000-0000-000000000001','zella_owner')"
setup "alter table public.businesses disable trigger user; alter table public.calls disable trigger user; alter table public.business_members disable trigger user;
   alter table public.business_invitations disable trigger user; alter table public.platform_alerts disable trigger user; alter table public.integrations disable trigger user"
setup "insert into public.businesses (name, industry_id, onboarding_status, phone, created_at)
   select 'Scale ' || g, (select id from public.industries order by slug offset (g % 28) limit 1),
          (array['active','active','active','owner_setup','testing','failed'])[1 + g % 6], '+1555' || lpad(g::text, 7, '0'), now() - (g || ' hours')::interval
     from generate_series(1, 1000) g"
setup "insert into auth.users (id, email, invited_at) select ('e5000000-0000-0000-0000-' || lpad(g::text, 12, '0'))::uuid, 'owner' || g || '@scale.test', now() from generate_series(1, 1000) g"
setup "insert into public.business_members (business_id, user_id, role, status)
   select b.id, ('e5000000-0000-0000-0000-' || lpad(b.rn::text, 12, '0'))::uuid, 'owner', 'active' from (select id, row_number() over (order by id) rn from public.businesses) b"
setup "insert into public.business_invitations (business_id, email, owner_name, role, status, expires_at, invited_by)
   select b.id, 'owner' || b.rn || '@scale.test', 'Owner ' || b.rn, 'owner', (array['accepted','sent','failed','expired'])[1 + b.rn % 4], now() + interval '3 days', 'd4000000-0000-0000-0000-000000000001'
     from (select id, row_number() over (order by id) rn from public.businesses) b"
setup "insert into public.calls (business_id, direction, status, created_at, answered_at)
   select (select id from public.businesses offset (g % 1000) limit 1), 'inbound', 'completed', now() - (g % 43200 || ' minutes')::interval, now()
     from generate_series(1, 300000) g"
setup "insert into public.platform_alerts (business_id, kind, title, severity, status, dedupe_key)
   select (select id from public.businesses offset (g % 1000) limit 1), (array['voice_down','calendar_sync','integration_disconnected'])[1 + g % 3], 'Alert ' || g,
          (array['warning','urgent','info'])[1 + g % 3], (array['open','acknowledged','resolved'])[1 + g % 3], 'scale-' || g
     from generate_series(1, 2000) g"
setup "insert into public.integrations (business_id, provider, integration_type, status)
   select (select id from public.businesses offset (g * 2 % 1000) limit 1), 'google', 'calendar', (array['error','disconnected'])[1 + g % 2] from generate_series(1, 500) g"
setup "analyze"
# the dataset is all there before anything is timed
have=$(q "select (select count(*) from public.businesses) || '/' || (select count(*) from public.business_members where role = 'owner')
  || '/' || (select count(*) from public.business_invitations) || '/' || (select count(*) from public.calls)
  || '/' || (select count(*) from public.platform_alerts where dedupe_key like 'scale-%') || '/' || (select count(*) from public.integrations where provider = 'google')")
[ "$have" = "1000/1000/1000/300000/2000/500" ] || { echo "FAIL fixture counts: $have (want 1000/1000/1000/300000/2000/500)"; exit 1; }
time_ms() { # request json -> best of 5 in ms, run as the owner
  "${P[@]}" -c "do \$\$ declare t timestamptz; best numeric := 1e9; i int; begin
    perform set_config('request.jwt.claims', json_build_object('sub','d4000000-0000-0000-0000-000000000001','role','authenticated','aal','aal2')::text, true);
    for i in 1..5 loop t := clock_timestamp(); perform public.zella_admin_businesses_page('$1'::jsonb); best := least(best, extract(epoch from clock_timestamp() - t) * 1000); end loop;
    raise notice 'ms=%', round(best); end \$\$" 2>&1 | sed -n 's/.*ms=\([0-9]*\).*/\1/p'
}
IND=$(q "select id from public.industries where slug = 'dental'")
fails=0
for spec in 'first page|{}' 'search|{"q":"scale 99"}' 'problems sort, page 3|{"sort":"problems","page":3}' "industry and stage|{\"industryId\":\"$IND\",\"stage\":\"live\"}"; do
  name=${spec%%|*}; req=${spec#*|}; ms=$(time_ms "$req")
  if [ -n "$ms" ] && [ "$ms" -le 150 ]; then echo "PASS $name: ${ms} ms (budget 150)"; else echo "FAIL $name: ${ms:-error} ms (budget 150)"; fails=$((fails + 1)); fi
done
echo "$fails failed"; ZCLAIM_STATUS=$fails; [ $fails -eq 0 ]
