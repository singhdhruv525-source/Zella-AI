#!/usr/bin/env bash
# Speed at scale for the admin Overview's database reads (SCL-1, SCL-4), on an ISOLATED copy of production's database
# (tests/lib/build_live.sh). Never production. Loads 1,000 businesses across the 28 industries with 300,000 calls,
# 200,000 texts, 300,000 audit rows and 20,000 documents, then times each read the Overview makes and fails above its
# budget. Budgets (milliseconds, best of 5): attention 50, industry summary 120, happening now 30 (measured 1 Dec 2026: 8, 52, 6).
# The summary is timed with sql/zella_call_answered.sql applied (the shared answered definition, D-286; built, not
# applied), and every call has an end time, a duration, an end reason and the caller-spoke fact, so the whole definition
# is evaluated for each of today's calls. tests/call_answered/scale.sh times it before and after.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# run-unique names (the database and build_live.sh's template), claimed for the whole run (tests/lib/name_claim.sh,
# #740): concurrent runs never share or drop each other's database; only what this run made is dropped (CodeAnt on #750)
ZSFX="$$_$RANDOM"; DB=${ZT_DB:-zt_admin_reads_scale_$ZSFX}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zt_admin_reads_scale_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"; zclaim_init "$DB" "$ZPG_TEMPLATE"
# the state just before sql/zella_industry_identity.sql (applied 9 Dec 2026, sql/MANIFEST), which this suite applies itself
zclaim_build --until zella_industry_identity || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1"; }
# a fixture step that fails stops the test: timings on a partial dataset would prove nothing
setup() { "${P[@]}" -c "$1" > /dev/null || { echo "FAIL fixture setup: ${1:0:60}..."; exit 1; }; }
q "truncate public.industries cascade" > /dev/null 2>&1
"$REPO/tests/fixtures/load_reference.sh" $DB > /dev/null || exit 1
for f in zella_admin_attention zella_industry_identity zella_admin_industry_reads zella_call_answered; do "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null || { echo "FAIL $f"; exit 1; }; done
setup "insert into auth.users (id, email, invited_at) values ('d4000000-0000-0000-0000-000000000001','o@scale.test',now())"
setup "insert into public.platform_admins (user_id, role) values ('d4000000-0000-0000-0000-000000000001','zella_owner')"
setup "alter table public.businesses disable trigger user; alter table public.calls disable trigger user; alter table public.sms_messages disable trigger user;
   alter table public.audit_logs disable trigger user; alter table public.business_verification_documents disable trigger user"
setup "insert into public.businesses (name, industry_id, onboarding_status, timezone, created_at)
   select 'Scale ' || g, (select id from public.industries order by slug offset (g % 28) limit 1),
          case when g % 4 = 0 then 'owner_setup' else 'active' end,
          (array['America/New_York','America/Chicago','America/Denver','America/Los_Angeles',null])[1 + g % 5], now() - (g || ' hours')::interval
     from generate_series(1, 1000) g"
setup "create temp table b as select id, row_number() over () r from public.businesses;
   insert into public.calls (business_id, direction, status, created_at, answered_at, ai_handled, ended_at, duration_seconds, caller_spoke, metadata)
   select (select id from public.businesses offset (g % 1000) limit 1), 'inbound', 'completed', now() - (g % 43200 || ' minutes')::interval, now(), g % 3 > 0, now(), g % 40,
          g % 4 > 0, jsonb_build_object('ended_reason', 'customer-ended-call')
     from generate_series(1, 300000) g"
setup "insert into public.sms_messages (business_id, direction, status, created_at)
   select (select id from public.businesses offset (g % 1000) limit 1), 'outbound', case when g % 50 = 0 then 'failed' else 'delivered' end, now() - (g % 43200 || ' minutes')::interval
     from generate_series(1, 200000) g"
setup "insert into public.audit_logs (business_id, user_id, action, entity_type, created_at)
   select (select id from public.businesses offset (g % 1000) limit 1), case when g % 2 = 0 then 'd4000000-0000-0000-0000-000000000001'::uuid end,
          case when g % 2 = 0 then 'business.profile_updated' else 'privileged_update' end, 'businesses', now() - (g || ' seconds')::interval
     from generate_series(1, 300000) g"
# a business member writes 150,000 audit rows newer than any admin's: Happening now must not walk through them
setup "insert into auth.users (id, email, invited_at) values ('d5000000-0000-0000-0000-000000000001','m@scale.test',now())"
setup "insert into public.audit_logs (business_id, user_id, action, entity_type, created_at)
   select (select id from public.businesses offset (g % 1000) limit 1), 'd5000000-0000-0000-0000-000000000001', 'customer.updated', 'customer', now() - (g || ' milliseconds')::interval
     from generate_series(1, 150000) g"
setup "insert into public.business_verification_documents (business_id, kind, file_path, file_name, mime_type, size_bytes, status, created_at)
   select (select id from public.businesses offset (g % 1000) limit 1), (array['business_registration','owner_identity'])[1 + g % 2], 's/' || g, g || '.pdf', 'application/pdf', 1,
          case when g % 40 = 0 then 'pending_review' else 'verified' end, now() - (g || ' minutes')::interval
     from generate_series(1, 20000) g"
setup "analyze"
# the dataset is all there before anything is timed
have=$(q "select (select count(*) from public.businesses) || '/' || (select count(*) from public.calls) || '/' || (select count(*) from public.sms_messages)
  || '/' || (select count(*) from public.audit_logs where (user_id = 'd4000000-0000-0000-0000-000000000001' and action = 'business.profile_updated')
       or user_id = 'd5000000-0000-0000-0000-000000000001' or (user_id is null and action = 'privileged_update' and entity_type = 'businesses'))
  || '/' || (select count(*) from public.business_verification_documents)")
[ "$have" = "1000/300000/200000/450000/20000" ] || { echo "FAIL fixture counts: $have (want 1000/300000/200000/450000/20000)"; exit 1; }
time_ms() { # sql -> best of 5 in ms, run as the owner
  "${P[@]}" -c "do \$\$ declare t timestamptz; best numeric := 1e9; i int; begin
    perform set_config('request.jwt.claims', json_build_object('sub','d4000000-0000-0000-0000-000000000001','role','authenticated','aal','aal2')::text, true);
    for i in 1..5 loop t := clock_timestamp(); perform $1; best := least(best, extract(epoch from clock_timestamp() - t) * 1000); end loop;
    raise notice 'ms=%', round(best); end \$\$" 2>&1 | sed -n 's/.*ms=\([0-9]*\).*/\1/p'
}
fails=0
for spec in "public.zella_admin_attention():50" "public.zella_admin_industry_summary():120" "public.zella_admin_happening_now(8):30"; do
  sql=${spec%:*}; budget=${spec##*:}; ms=$(time_ms "$sql")
  if [ -n "$ms" ] && [ "$ms" -le "$budget" ]; then echo "PASS $sql: ${ms} ms (budget $budget)"; else echo "FAIL $sql: ${ms:-error} ms (budget $budget)"; fails=$((fails + 1)); fi
done
echo "$fails failed"; ZCLAIM_STATUS=$fails; [ $fails -eq 0 ]
