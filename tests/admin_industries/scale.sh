#!/usr/bin/env bash
# Speed at scale for the Industries page (zella_admin_industries_page, zella_admin_industry_draft_diff; SCL-1), on an
# ISOLATED copy of production's database (tests/lib/build_live.sh). Never production. Loads the 28 industries, 1,000
# businesses across them, a published version 2 with "update available" records for every business, half of them
# accepted, a draft on every industry, 20,000 audit rows (2,000 about industries), then times each read and fails any
# above 100 ms (best of 5).
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZDB:-zella_indbe_scale}
"$REPO/tests/lib/build_live.sh" $DB || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1"; }
fx() { q "$1" > /dev/null || { echo "FAIL fixture: $2"; exit 1; }; }   # a fixture step that fails stops the run
fx "set client_min_messages = warning; truncate public.industries cascade" "clear industries"
"$REPO/tests/fixtures/load_reference.sh" $DB > /dev/null || exit 1
for f in zella_industry_identity zella_admin_industries; do "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || { echo "FAIL $f"; exit 1; }; done
O=d6000000-0000-0000-0000-000000000001
fx "insert into auth.users (id, email, invited_at) values ('$O','o@scale.test',now())" "owner user"
fx "insert into public.platform_admins (user_id, role) values ('$O','zella_owner')" "owner admin"
fx "alter table public.businesses disable trigger user" "business triggers off"
fx "insert into public.businesses (name, industry_id, onboarding_status, created_at, cancelled_at)
   select 'Scale ' || g, (select id from public.industries order by slug offset (g % 28) limit 1),
          (array['active','active','owner_setup','testing'])[1 + g % 4], now() - (g || ' hours')::interval,
          case when g % 50 = 0 then now() end
     from generate_series(1, 1000) g" "1,000 businesses"
# version 2 on every industry, with an update record for each business, half accepted; then a draft on each
fx "insert into public.industry_versions (industry_id, status, version_no, base_version, config, published_at)
   select industry_id, 'published', 2, 1, jsonb_set(config, '{details,description}', '\"Version two\"'), now() from public.industry_versions where version_no = 1" "version 2"
fx "insert into public.business_industry_updates (business_id, industry_id, version_id, from_version, to_version, status)
   select b.id, b.industry_id, v.id, 1, 2, case when row_number() over (order by b.id) % 2 = 0 then 'accepted' else 'available' end
     from public.businesses b join public.industry_versions v on v.industry_id = b.industry_id and v.version_no = 2 where b.cancelled_at is null" "update records"
fx "insert into public.industry_versions (industry_id, status, base_version, revision, config)
   select industry_id, 'draft', 2, 3, jsonb_set(config, '{safety_rules}', '\"Scale safety lines\"') from public.industry_versions where version_no = 2" "drafts"
fx "insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, created_at)
   select null, '$O', 'industry.draft_saved', 'industry', (select id from public.industries order by slug offset (g % 28) limit 1), now() - (g || ' minutes')::interval
     from generate_series(1, 2000) g" "industry audit rows"
fx "insert into public.audit_logs (business_id, action, entity_type, created_at)
   select (select id from public.businesses offset (g % 1000) limit 1), 'business.updated', 'business', now() - (g || ' minutes')::interval
     from generate_series(1, 18000) g" "business audit rows"
fx "analyze" "analyze"
# the whole fixture, or nothing is timed (a read of an empty draft or update path proves nothing)
FIX=$(q "select (select count(*) from public.businesses) || '/' || (select count(*) from public.industries) || '/'
  || (select count(*) from public.industry_versions where version_no = 2) || '/' || (select count(*) from public.industry_versions where status = 'draft') || '/'
  || (select count(*) from public.business_industry_updates) || '=' || (select count(*) from public.businesses where cancelled_at is null) || '/'
  || (select count(*) from public.audit_logs where entity_type = 'industry') || '/' || (select count(*) from public.audit_logs where entity_type = 'business')")
[ "$FIX" = "1000/28/28/28/980=980/2000/18000" ] || { echo "FAIL fixture counts (businesses/industries/version 2/drafts/updates=open businesses/industry audit/business audit): $FIX"; exit 1; }
time_ms() { # sql expression -> best of 5 in ms, run as the owner
  "${P[@]}" -c "do \$\$ declare t timestamptz; best numeric := 1e9; i int; begin
    perform set_config('request.jwt.claims', json_build_object('sub','$O','role','authenticated','aal','aal2')::text, true);
    for i in 1..5 loop t := clock_timestamp(); perform $1; best := least(best, extract(epoch from clock_timestamp() - t) * 1000); end loop;
    raise notice 'ms=%', round(best, 1); end \$\$" 2>&1 | sed -n 's/.*ms=\([0-9.]*\).*/\1/p'
}
DEN=$(q "select id from public.industries where slug = 'dental'")
BIZ=$(q "select business_id from public.business_industry_updates where status = 'available' limit 1")
fails=0
for spec in "page, first 25|public.zella_admin_industries_page('{}'::jsonb)" "page, all 28 at 100|public.zella_admin_industries_page('{\"size\":100}'::jsonb)" \
            "page, search|public.zella_admin_industries_page('{\"search\":\"care\"}'::jsonb)" "page, launch state|public.zella_admin_industries_page('{\"launchState\":\"not_launched\",\"page\":1}'::jsonb)" \
            "draft review|public.zella_admin_industry_draft_diff('$DEN')" "one business's industry|public.zella_business_industry('$BIZ')"; do
  name=${spec%%|*}; expr=${spec#*|}; ms=$(time_ms "$expr")
  if [ -n "$ms" ] && awk "BEGIN{exit !($ms <= 100)}"; then echo "PASS $name: ${ms} ms (budget 100)"; else echo "FAIL $name: ${ms:-error} ms (budget 100)"; fails=$((fails + 1)); fi
done
# the update job: every waiting update overdue, one batch of 200 (SCL-2), timed once
fx "update public.business_industry_updates set due_at = now() - interval '1 minute' where status = 'available'" "updates due"
ms=$("${P[@]}" -c "do \$\$ declare t timestamptz := clock_timestamp(); r jsonb; begin r := public.zella_industry_updates_due_batch(200);
  raise notice 'ms=% applied=%', round(extract(epoch from clock_timestamp() - t) * 1000, 1), r->>'applied'; end \$\$" 2>&1 | sed -n 's/.*ms=\([0-9.]*\) applied=\([0-9]*\).*/\1 \2/p')
set -- $ms
if [ "${2:-0}" = 200 ] && awk "BEGIN{exit !(${1:-99999} <= 5000)}"; then echo "PASS update job: 200 applied in $1 ms (budget 5,000)"; else echo "FAIL update job: ${ms:-error}"; fails=$((fails + 1)); fi
echo "$fails failed"; [ $fails -eq 0 ]
