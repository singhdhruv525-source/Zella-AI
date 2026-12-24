#!/usr/bin/env bash
# Speed of every read the shared answered definition changed (D-286; SCL-1, SCL-4), before and after
# sql/zella_call_answered.sql and sql/zella_call_answered_readers.sql, on an ISOLATED copy of production with 1,000
# businesses and 300,000 calls over 30 days (every call ended, with a duration, an end reason and the caller-spoke fact,
# so the whole definition runs for each). Never production. Each read: best of 3, in milliseconds (the jobs: their
# steady state, after a first run has given the milestones due). A read fails when it is more than 50% and more than
# 30 ms slower after than before; every change is printed with its percentage.
#   [DB=<name>] [ZPG_TEMPLATE=<name>] tests/call_answered/scale.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${DB:-zcallans_scale}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zlive_callans}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
LOCKS=$(zella_lock_dir "$ZPG_HOST" "$ZPG_PORT") || exit 1; mkdir -p "$LOCKS" || exit 1
exec {run_lock}> "$LOCKS/$DB.run.lock" && flock "$run_lock" || { echo "FAIL could not lock $DB for this run"; exit 1; }
[ "$DB" = "$ZPG_TEMPLATE" ] && { echo "FAIL DB must not be the build template ($DB)"; exit 1; }
export PGOPTIONS='-c client_min_messages=warning'
P="psql -h $ZPG_HOST -p $ZPG_PORT -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB"
# both files are applied (sql/MANIFEST): the comparison starts from production just before them
"$REPO/tests/lib/build_live.sh" "$DB" --until zella_call_answered || { echo "FAIL build"; exit 1; }
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists \"$DB\"" > /dev/null 2>&1' EXIT
setup() { $P -c "$1" > /dev/null || { echo "FAIL fixture setup: ${1:0:60}..."; exit 1; }; }
$P -c "alter table public.calls add column if not exists caller_spoke boolean" > /dev/null   # part 1 adds it; the "before" reads ignore it
setup "insert into auth.users (id, email, invited_at) values ('d4000000-0000-0000-0000-000000000001','owner@example.com',now())"
setup "insert into public.platform_admins (user_id, role) values ('d4000000-0000-0000-0000-000000000001','zella_owner')"
setup "alter table public.businesses disable trigger user; alter table public.calls disable trigger user"
setup "insert into public.businesses (name, industry_id, onboarding_status, timezone)
   select 'Scale ' || g, (select id from public.industries order by slug offset (g % 28) limit 1), 'active',
          (array['America/New_York','America/Chicago','America/Denver','America/Los_Angeles',null])[1 + g % 5] from generate_series(1, 1000) g"
setup "create temp table b as select id, row_number() over (order by id) - 1 r from public.businesses;
   insert into public.calls (business_id, direction, status, created_at, started_at, answered_at, ended_at, duration_seconds, ai_handled, caller_spoke, transfer_status, metadata)
   select (select id from public.businesses order by id offset (g % 1000) limit 1), case when g % 50 = 0 then 'outbound' else 'inbound' end,
          (array['completed','completed','completed','missed','failed'])[1 + g % 5], now() - (g % 43200 || ' minutes')::interval,
          now() - (g % 43200 || ' minutes')::interval, now() - (g % 43200 || ' minutes')::interval, now() - (g % 43200 || ' minutes')::interval + interval '1 minute',
          g % 120, true, case g % 3 when 0 then true when 1 then false end, case when g % 17 = 0 then 'connected' end,
          jsonb_build_object('ended_reason', (array['customer-ended-call','assistant-ended-call','silence-timed-out','pipeline-error-x'])[1 + g % 4])
     from generate_series(1, 300000) g"
setup "analyze"
[ "$($P -c "select count(*) from public.calls")" = 300000 ] || { echo "FAIL fixture"; exit 1; }
B1=$($P -c "select id from public.businesses order by id limit 1")
READS=(
  "voice overview, 30 days|public.zella_admin_voice_overview(now() - interval '30 days', now())"
  "AI and phone Today|public.zella_aiphone_today('d4000000-0000-0000-0000-000000000001')"
  "admin Overview summary|public.zella_admin_industry_summary()"
  "admin call list, 30 days|public.zella_admin_calls(now() - interval '30 days', null, null, null, null, null, false, null, 25, 0)"
  "business metrics, 30 days|public.zella_business_metrics('$B1', now() - interval '30 days', now())"
  "performance review, 7 days|public.zella_performance_review('$B1', 7)"
  "milestones (every business)|public.zella_check_milestones()"
  "KPI checks (every business)|public.zella_check_kpis()"
)
time_ms() { # the admin reads as the owner admin; the business reads and the jobs as the server (no claims), as they run
  local who="''"; case "$1" in *zella_admin_*|*zella_aiphone_*) who="json_build_object('sub','d4000000-0000-0000-0000-000000000001','role','authenticated','aal','aal2')::text";; esac
  $P -c "do \$\$ declare t timestamptz; best numeric := 1e9; i int; begin
    perform set_config('request.jwt.claims', $who, true);
    for i in 1..3 loop t := clock_timestamp(); perform $1; best := least(best, extract(epoch from clock_timestamp() - t) * 1000); end loop;
    raise warning 'ms=%', round(best); end \$\$" 2>&1 | sed -n 's/.*ms=\([0-9]*\).*/\1/p'; }
declare -A BEFORE
for r in "${READS[@]}"; do BEFORE[${r%%|*}]=$(time_ms "${r#*|}"); done
$P -f "$REPO/sql/zella_call_answered.sql" > /dev/null && $P -f "$REPO/sql/zella_call_answered_readers.sql" > /dev/null || { echo "FAIL apply"; exit 1; }
setup "analyze"
fails=0
for r in "${READS[@]}"; do
  name=${r%%|*}; b=${BEFORE[$name]}; a=$(time_ms "${r#*|}")
  pct=$(( b > 0 ? (a - b) * 100 / b : 0 ))
  if [ -n "$a" ] && [ -n "$b" ] && { [ "$a" -le $((b + 30)) ] || [ $((a * 100)) -le $((b * 150)) ]; }; then echo "PASS $name: $b ms before, $a ms after (${pct}%)"
  else echo "FAIL $name: ${b:-error} ms before, ${a:-error} ms after (${pct}%)"; fails=$((fails + 1)); fi
done
# the Calls tabs (p_filter, new in part 2): each against the unfiltered list before
b=${BEFORE["admin call list, 30 days"]}
for f in answered transferred missed; do
  a=$(time_ms "public.zella_admin_calls(now() - interval '30 days', null, null, null, null, null, false, null, 25, 0, '$f')")
  pct=$(( b > 0 ? (a - b) * 100 / b : 0 ))
  if [ -n "$a" ] && { [ "$a" -le $((b + 30)) ] || [ $((a * 100)) -le $((b * 150)) ]; }; then echo "PASS admin call list, 30 days, $f tab: $b ms before (unfiltered), $a ms after (${pct}%)"
  else echo "FAIL admin call list, 30 days, $f tab: $b ms before (unfiltered), ${a:-error} ms after (${pct}%)"; fails=$((fails + 1)); fi
done
echo "$fails failed"; [ $fails -eq 0 ]
