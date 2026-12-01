#!/usr/bin/env bash
# Usage months of a business without a subscription follow the business's own calendar month in its own time zone
# (owner decision T5, 1 Dec 2026; DB-10), not the UTC month: sql/zella_usage_month.sql.
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). Fake data only (SEC-4).
#   tests/usage_month/run.sh           apply, roll back, apply again, then the behavior checks
#   BEFORE=1 tests/usage_month/run.sh  the behavior checks against production's current state (they should fail)
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=zella_usage_month
"$REPO/tests/lib/build_live.sh" $DB || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Za-z_:]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\|SQL statement\)' | head -1; }
fails=0; passes=0
ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
t() { local got; got=$(q "$2"); [ "$got" = "$3" ] && ok "$1" || bad "$1: got [$got] want [$3]"; }
run() { "${P[@]}" -f "$1" > /dev/null 2>&1; }
M="$REPO/sql/zella_usage_month.sql"; RB="$REPO/sql/rollback/zella_usage_month_rollback.sql"
FNS="select string_agg(p.proname || '=' || md5(pg_get_functiondef(p.oid)) || coalesce(p.proacl::text, ''), ',' order by p.proname) from pg_proc p
  where p.pronamespace = 'public'::regnamespace and p.proname in ('zella_business_entitlements', 'zella_business_entitlements_internal', 'zella_entitlement_allows')"
NEW="select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = 'zella_business_month'"

if [ "${BEFORE:-}" != 1 ]; then
  before=$(q "$FNS")
  run "$M" && [ "$(q "$NEW")" = 1 ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$M" 2>&1 | grep -m1 ERROR)"; echo "$passes passed, $fails failed"; exit 1; }
  after=$(q "$FNS")
  [ "$after" != "$before" ] && ok "replaces the three entitlement functions" || bad "nothing replaced"
  run "$M" && [ "$(q "$FNS")" = "$after" ] && ok "applies a second time, unchanged (DB-2)" || bad "second apply"
  run "$RB" && [ "$(q "$NEW")" = 0 ] && [ "$(q "$FNS")" = "$before" ] && ok "rollback restores the three functions and their grants exactly (DB-4)" || bad "rollback"
  run "$RB" && [ "$(q "$FNS")" = "$before" ] && ok "rollback runs twice" || bad "second rollback"
  "${P[@]}" -c "create or replace function public.zella_entitlement_allows(p_business_id uuid, p_key text, p_add numeric default 1) returns boolean language sql as 'select true'" > /dev/null
  ! run "$M" && [ "$(q "$NEW")" = 0 ] && ok "a drifted function stops it (VERSION_MISMATCH), nothing changed (DB-3)" || bad "drift not refused"
  "$REPO/tests/lib/build_live.sh" $DB || exit 1
  run "$M" && [ "$(q "$FNS")" = "$after" ] && ok "applies again after the rollback" || bad "re-apply"
fi

B=f5000000-0000-0000-0000-00000000000
q "insert into public.businesses (id, name, industry_id, timezone, is_active, onboarding_status)
   select v.id::uuid, v.n, i.id, v.tz, true, 'active' from (values ('${B}1', 'Month New York', 'America/New_York'), ('${B}2', 'Month Los Angeles', 'America/Los_Angeles'),
   ('${B}3', 'Month Broken Zone', 'Not/AZone')) v(id, n, tz), public.industries i where i.slug = 'beauty-salon'" > /dev/null
# month <business digit> <instant (UTC)>: "from|to" in UTC
month() { q "select to_char(month_start at time zone 'UTC', 'YYYY-MM-DD HH24:MI') || '|' || to_char(month_end at time zone 'UTC', 'YYYY-MM-DD HH24:MI') from public.zella_business_month('${B}$1', timestamptz '$2')"; }
[ "$(month 1 '2027-02-01 04:30Z')" = "2027-01-01 05:00|2027-02-01 05:00" ] && ok "New York, 23:30 on 31 Jan local (already February in UTC): still January" || bad "NY end of Jan: $(month 1 '2027-02-01 04:30Z')"
[ "$(month 1 '2027-02-01 05:30Z')" = "2027-02-01 05:00|2027-03-01 05:00" ] && ok "New York, 00:30 on 1 Feb local: February" || bad "NY Feb: $(month 1 '2027-02-01 05:30Z')"
[ "$(month 2 '2027-02-01 05:30Z')" = "2027-01-01 08:00|2027-02-01 08:00" ] && ok "Los Angeles at that same instant (21:30 on 31 Jan): still January" || bad "LA Jan: $(month 2 '2027-02-01 05:30Z')"
[ "$(month 2 '2027-02-01 08:00Z')" = "2027-02-01 08:00|2027-03-01 08:00" ] && ok "Los Angeles at midnight local: February" || bad "LA Feb: $(month 2 '2027-02-01 08:00Z')"
[ "$(month 1 '2027-03-15 12:00Z')" = "2027-03-01 05:00|2027-04-01 04:00" ] && ok "March in New York starts on EST and ends on EDT (one hour shorter)" || bad "NY March: $(month 1 '2027-03-15 12:00Z')"
[ "$(month 2 '2027-11-15 12:00Z')" = "2027-11-01 07:00|2027-12-01 08:00" ] && ok "November in Los Angeles starts on PDT and ends on PST" || bad "LA Nov: $(month 2 '2027-11-15 12:00Z')"
[ "$(month 3 '2027-02-01 04:30Z')" = "2027-01-01 05:00|2027-02-01 05:00" ] && ok "a business whose stored zone isn't real uses America/New_York, never fails" || bad "broken zone: $(month 3 '2027-02-01 04:30Z')"

# the entitlements of a business without a subscription count its own month (now)
for n in 1 2; do
  S=$(q "select date_trunc('month', now() at time zone b.timezone) at time zone b.timezone from public.businesses b where b.id = '${B}$n'")
  q "insert into public.sms_messages (business_id, direction, status, created_at) values
     ('${B}$n', 'outbound', 'sent', timestamptz '$S' + interval '1 hour'), ('${B}$n', 'outbound', 'sent', timestamptz '$S' - interval '1 hour')" > /dev/null
  t "business $n: the period is its own month" "select (public.zella_business_entitlements_internal('${B}$n') #>> '{period,from}')::timestamptz = timestamptz '$S'" t
  t "business $n: a text an hour after its month began counts, one an hour before doesn't" "select public.zella_business_entitlements_internal('${B}$n') #>> '{usage,sms_messages}'" 1
done
echo "$passes passed, $fails failed"
[ $fails -eq 0 ]
