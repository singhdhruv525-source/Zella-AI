#!/usr/bin/env bash
# The CRM tab's server side through the real owner-provision-business (Deno, local stand in, ISOLATED database, test data
# only): before the migration the industries still list and the tab says it isn't installed; after it an admin reads it,
# one with platform.configure changes the dashboard and a part, everyone else is refused, and a copied industry takes both.
# The file is applied (sql/MANIFEST), so the run has two parts (tests/lib/own_state.sh): production just before the file, as
# above, then production now, where nothing is applied and everything from "after it" on runs again. Part 1 only: the two
# answers before the migration (production now has it).
#   tests/industry_crm_dashboard/function.sh        (env: BPORT=54343 FPORT=54442)
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${DB:-zt_industry_crm_fn_$$}
. "$REPO/tests/lib/own_state.sh" zella_industry_crm_dashboard   # applied (sql/MANIFEST): the state before it, then production now
BPORT=${BPORT:-54343}; FPORT=${FPORT:-54442}; B=http://localhost:$BPORT
command -v deno > /dev/null || { echo "FAIL deno isn't installed"; exit 1; }
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
LOG=$(mktemp -d); BPID=""; FPID=""
# (waits for both stand ins to end, so the next part finds their ports free)
trap 'kill $BPID $FPID 2>/dev/null; wait $BPID $FPID 2>/dev/null; rm -rf "$LOG"; "${P[@]}" -d postgres -c "drop database if exists $DB with (force)" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; exit 1; }
"${P[@]}" -d "$DB" -c "delete from public.industries" > /dev/null && "$REPO/tests/fixtures/load_reference.sh" "$DB" > /dev/null || { echo "FAIL reference industries"; exit 1; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d "$DB" -c "$1"; }
q "insert into auth.users (id, email, email_confirmed_at, invited_at) values ('a0000000-0000-0000-0000-0000000000f1','config@zella.test',now(),now()), ('a0000000-0000-0000-0000-0000000000f2','viewer@zella.test',now(),now()), ('a0000000-0000-0000-0000-0000000000f3','owner@pipes.test',now(),now());
  insert into auth.mfa_factors (id, user_id, factor_type, status) select gen_random_uuid(), id, 'totp', 'verified' from auth.users where id::text like 'a0000000%f_';
  insert into public.platform_admins (user_id, role) values ('a0000000-0000-0000-0000-0000000000f1','support_admin'), ('a0000000-0000-0000-0000-0000000000f2','billing_admin');
  delete from public.platform_role_permissions where role in ('support_admin','billing_admin');
  insert into public.platform_role_permissions (role, permission) values ('support_admin','businesses.view'), ('support_admin','platform.configure'), ('billing_admin','businesses.view');
  insert into public.businesses (id, name, industry_id, timezone) select 'b9000000-0000-0000-0000-000000000001', 'Example Pipes', id, 'America/New_York' from public.industries where slug = 'plumbing';
  insert into public.business_members (business_id, user_id, role, status) values ('b9000000-0000-0000-0000-000000000001','a0000000-0000-0000-0000-0000000000f3','owner','active')" > /dev/null || { echo "FAIL fixtures"; exit 1; }
for port in $BPORT $FPORT; do curl -s -o /dev/null --max-time 2 "http://localhost:$port/" && { echo "FAIL port $port is already in use"; exit 1; }; done
backend() {   # reads the table list once, so it is started again after the migration
  : > "$LOG/backend.log"
  ZDB=$DB PORT=$BPORT ZMAX_ROWS=1000 ZTEST_PASSWORD_AAL2=1 ZFUNCTIONS="{\"owner-provision-business\":$FPORT}" node "$REPO/tests/browser/local-backend.mjs" > "$LOG/backend.log" 2>&1 &
  BPID=$!
  for _ in $(seq 40); do grep -q "stand-in" "$LOG/backend.log" 2>/dev/null && break; sleep 0.25; done
}
backend
SUPABASE_URL=$B SUPABASE_ANON_KEY=sb_publishable_local_test_only ZELLA_SERVER_SECRET_KEY=sb_secret_local_test_only ZELLA_APP_URL=http://localhost:5160 \
  deno run -A --no-lock --config "$REPO/web/supabase/functions/owner-provision-business/deno.json" "$REPO/tests/browser/run-function.ts" owner-provision-business "$FPORT" > "$LOG/fn.log" 2>&1 &
FPID=$!
for _ in $(seq 60); do grep -q "on $FPORT" "$LOG/fn.log" 2>/dev/null && break; sleep 0.5; done
token() { curl -s "$B/auth/v1/token?grant_type=password" -H 'content-type: application/json' -d "{\"email\":\"$1\",\"password\":\"Test-pass-1\"}" | python3 -c 'import sys,json;print(json.load(sys.stdin).get("access_token",""))'; }
call() { curl -s -o "$LOG/out" -w '%{http_code}' "$B/functions/v1/owner-provision-business" -H "authorization: Bearer $1" -H "apikey: sb_publishable_local_test_only" -H 'content-type: application/json' -d "$2"; }
js() { python3 -c "import json; d=json.load(open('$LOG/out')); print($1)" 2>&1 | tail -1; }
is() { [ "$1" = "$2" ] && ok "$3" || bad "$3: got '$1', want '$2' ($(cut -c1-200 "$LOG/out"))"; }
CONFIG=$(token config@zella.test); VIEW=$(token viewer@zella.test); OWNER=$(token owner@pipes.test)
PLU=$(q "select id from public.industries where slug = 'plumbing'")
# production now: the file gave each industry it found its dashboard once, when the copy was built; the reference industries
# loaded above came after it and start with CRM, so plumbing gets by hand what the file gives it in part 1 (ARCHITECTURE 18.4a.3)
if zown_now; then q "update public.industry_configurations set crm_dashboard = 'logistics' where industry_id = '$PLU'" > /dev/null || { echo "FAIL plumbing's dashboard"; exit 1; }; fi
D="next(i for i in d['industries'] if i['slug'] == 'plumbing')['crmDashboard']"

if ! zown_now; then   # production now has the migration: nothing is applied there
s=$(call "$VIEW" '{"action":"industries_list"}'); is "$s $(js "$D")" "200 None" "before the migration the industries still list, the dashboard not known"
s=$(call "$VIEW" "{\"action\":\"industry_crm_get\",\"industryId\":\"$PLU\"}"); is "$s $(js "d['error']")" "503 This isn't installed on the database yet, so nothing was changed." "and the tab says it isn't installed"
"${P[@]}" -d "$DB" -f "$REPO/sql/zella_industry_crm_dashboard.sql" > /dev/null 2>&1 || { bad "apply"; exit 1; }
kill $BPID; wait $BPID 2>/dev/null; backend
fi
s=$(call "$VIEW" '{"action":"industries_list"}'); is "$s $(js "$D")" "200 logistics" "after it the list names the dashboard"
s=$(call "$VIEW" "{\"action\":\"industry_crm_get\",\"industryId\":\"$PLU\"}"); is "$s $(js "d['dashboard'], d['businesses'], d['can_edit']")" "200 logistics 1 False" "an admin with businesses.view reads the tab"
V=$(js "d['version']")
set_dash() { call "$1" "{\"action\":\"industry_dashboard_set\",\"industryId\":\"$PLU\",\"dashboard\":\"$2\",\"expectedDashboard\":\"$3\",\"reason\":\"The trades asked for this layout\"}"; }
set_part() { call "$1" "{\"action\":\"industry_part_set\",\"industryId\":\"$PLU\",\"part\":\"dispatch\",\"enabled\":false,\"expectedVersion\":\"$V\",\"losing\":$2,\"reason\":\"Dispatch moves to its own page\"}"; }
s=$(set_dash "$VIEW" crm logistics); is "$s" 403 "without platform.configure the dashboard can't be changed"
s=$(set_part "$VIEW" '{"dispatch":1}'); is "$s" 403 "nor a part"
s=$(call "$OWNER" "{\"action\":\"industry_crm_get\",\"industryId\":\"$PLU\"}"); is "$s" 403 "a business owner reads nothing here"
s=$(call sb_publishable_local_test_only "{\"action\":\"industry_crm_get\",\"industryId\":\"$PLU\"}"); is "$s" 401 "nor does anyone signed out"
s=$(set_dash "$CONFIG" crm hotel); is "$s" 409 "a page that showed another dashboard is refused"
s=$(set_dash "$CONFIG" crm logistics); is "$s $(js "d['dashboard'], d['businesses']")" "200 crm 1" "platform.configure changes it"
s=$(set_part "$CONFIG" '{}'); is "$s" 409 "a part isn't switched off without saying who loses it"
s=$(set_part "$CONFIG" '{"dispatch":1}'); is "$s $(js "d['on'], d['change']")" "200 False {'dispatch': 1}" "then it is"
is "$(q "select string_agg(action || ' ' || (user_id = 'a0000000-0000-0000-0000-0000000000f1') || ' ' || (new_data ->> 'reason'), ', ' order by action) from public.audit_logs where action like 'industry.crm%'")" \
  "industry.crm_dashboard_set true The trades asked for this layout, industry.crm_part_set true Dispatch moves to its own page" "each once in Audit logs, with who and why"
s=$(call "$CONFIG" "{\"action\":\"industry_create\",\"name\":\"Example Drain Cleaning\",\"copyFromId\":\"$PLU\"}"); NEW=$(js "d['industryId']")
is "$s $(q "select a.crm_dashboard || ' ' || (a.features -> 'capabilities' = b.features -> 'capabilities') from public.industry_configurations a, public.industry_configurations b where a.industry_id = '$NEW' and b.industry_id = '$PLU'")" "200 crm true" "a copied industry takes its dashboard and parts"
s=$(call "$CONFIG" '{"action":"industry_create","name":"Example Empty Trade"}'); is "$s $(q "select crm_dashboard from public.industry_configurations where industry_id = '$(js "d['industryId']")'")" "200 crm" "an empty one starts with CRM"
# HOLD=<file>: stays up, for a browser check by hand, until that file is deleted
[ -n "${HOLD:-}" ] && { echo "HOLD: $DB on $BPORT"; touch "$HOLD"; while [ -e "$HOLD" ]; do sleep 1; done; }
echo "$fails failed"; [ "$fails" = 0 ]
