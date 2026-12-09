#!/usr/bin/env bash
# Speed at scale for the Verification desk (zella_admin_documents_page; SCL-1), on an ISOLATED copy of production's
# database (tests/lib/build_live.sh). Never production. Loads 1,000 businesses across the 28 industries and 20,000
# verification documents (waiting, verified, rejected and replaced; 200 businesses with none) and 5,000 documents
# requests in the audit log, then times every filter and fails any read above 100 ms (best of 5).
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# run-unique names (the database and build_live.sh's template), claimed for the whole run (tests/lib/name_claim.sh,
# #740): concurrent runs never share or drop each other's database; only what this run made is dropped (CodeAnt on #750)
ZSFX="$$_$RANDOM"; DB=${ZT_DB:-zt_admin_documents_scale_$ZSFX}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zt_admin_documents_scale_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"; zclaim_init "$DB" "$ZPG_TEMPLATE"
# the state just before sql/zella_industry_identity.sql (applied 9 Dec 2026, sql/MANIFEST), which this suite applies itself
zclaim_build --until zella_industry_identity || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1"; }
q "truncate public.industries cascade" > /dev/null 2>&1
"$REPO/tests/fixtures/load_reference.sh" $DB > /dev/null || exit 1
for f in zella_industry_identity zella_admin_documents; do "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || { echo "FAIL $f"; exit 1; }; done
q "insert into auth.users (id, email, invited_at) values ('d5000000-0000-0000-0000-000000000001','o@scale.test',now())" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('d5000000-0000-0000-0000-000000000001','zella_owner')" > /dev/null
q "alter table public.businesses disable trigger user; alter table public.business_verification_documents disable trigger user" > /dev/null
q "insert into public.businesses (name, industry_id, onboarding_status, created_at)
   select 'Scale ' || g, (select id from public.industries order by slug offset (g % 28) limit 1),
          (array['active','active','owner_setup','testing'])[1 + g % 4], now() - (g || ' hours')::interval
     from generate_series(1, 1000) g" > /dev/null
# 20,000 documents over the first 800 businesses (25 each); the other 200 have none
q "insert into public.business_verification_documents (business_id, kind, file_path, file_name, mime_type, size_bytes, status, review_note, created_at)
   select b.id, (array['business_registration','owner_identity','tax_registration','professional_license'])[1 + g % 4],
          b.id || '/documents/' || g || '.pdf', 'doc-' || g || '.pdf', 'application/pdf', 1000 + g,
          (array['pending_review','verified','rejected','replaced','verified'])[1 + g % 5],
          case when g % 5 = 2 then 'Not readable, please send a clearer copy' end, now() - (g || ' minutes')::interval
     from generate_series(1, 20000) g join (select id, row_number() over (order by name) - 1 as n from public.businesses) b on b.n = g % 800" > /dev/null
q "insert into public.audit_logs (business_id, action, entity_type, created_at)
   select (select id from public.businesses offset (g % 1000) limit 1), 'business.documents_requested', 'business', now() - (g || ' minutes')::interval
     from generate_series(1, 5000) g" > /dev/null
q "analyze" > /dev/null
[ "$(q "select count(*) from public.business_verification_documents")" = 20000 ] || { echo "FAIL loading 20,000 documents"; exit 1; }
time_ms() { # request json -> best of 5 in ms, run as the owner
  "${P[@]}" -c "do \$\$ declare t timestamptz; best numeric := 1e9; i int; begin
    perform set_config('request.jwt.claims', json_build_object('sub','d5000000-0000-0000-0000-000000000001','role','authenticated','aal','aal2')::text, true);
    for i in 1..5 loop t := clock_timestamp(); perform public.zella_admin_documents_page('$1'::jsonb); best := least(best, extract(epoch from clock_timestamp() - t) * 1000); end loop;
    raise notice 'ms=%', round(best, 1); end \$\$" 2>&1 | sed -n 's/.*ms=\([0-9.]*\).*/\1/p'
}
BIZ=$(q "select id from public.businesses where name = 'Scale 7'")
fails=0
for spec in 'waiting, first page|{}' 'waiting, page 40 of 100|{"size":100,"page":40}' 'all, last page|{"status":"all","size":100,"page":999}' \
            'rejected|{"status":"rejected","size":50}' 'verified|{"status":"verified"}' 'missing|{"status":"missing","size":100}' \
            "one business|{\"businessId\":\"$BIZ\",\"status\":\"all\"}"; do
  name=${spec%%|*}; req=${spec#*|}; ms=$(time_ms "$req")
  if [ -n "$ms" ] && awk "BEGIN{exit !($ms <= 100)}"; then echo "PASS $name: ${ms} ms (budget 100)"; else echo "FAIL $name: ${ms:-error} ms (budget 100)"; fails=$((fails + 1)); fi
done
echo "$fails failed"; ZCLAIM_STATUS=$fails; [ $fails -eq 0 ]
