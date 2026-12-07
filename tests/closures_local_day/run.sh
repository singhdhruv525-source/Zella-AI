#!/bin/bash
# The receptionist's closed days in the business's own day (sql/zella_closures_local_day.sql; ADMIN_GAPS #1, DB-10,
# NN-7). Before: zella_brain_context listed closures from the UTC date, so from 19:00 Eastern a closure ending that
# day vanished from the receptionist's instructions and it said a closed business was open.
#   BEFORE=1 tests/closures_local_day/run.sh   the same checks on today's state, without the migration (they fail)
# Part 5: in deploy order sql/zella_business_clock.sql comes first; this file then keeps its zella_brain_context.
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). Fake data only (SEC-4).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZT_DB:-zt_closures_local_day}
# never the template build_live.sh copies from: with that name build_live.sh returns at once and this suite would
# migrate the template other suites copy (CodeAnt review of #288)
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_not_template "$DB" || exit 1
# it builds the same database more than once (tests/lib/build_live.sh): its own list, exported before the first build, so
# build_live records each build and takes over its own database the next time (CodeAnt P1 on #288; conduct 19)
export ZELLA_OWN_DBS; ZELLA_OWN_DBS=$(mktemp)
trap '[ -n "${KEEP:-}" ] || zella_own_db_cleanup "$ZPG_HOST" "$ZPG_PORT" || { echo "FAIL cleanup: a database this run made is still there (see above)"; exit 1; }' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
q() { "${P[@]}" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | head -1; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_closures_local_day.sql"; RB="$REPO/sql/rollback/zella_closures_local_day_rollback.sql"
md5() { q "select md5(pg_get_functiondef('public.zella_brain_context(uuid)'::regprocedure))"; }
LIVE=$(md5)

if [ -z "${BEFORE:-}" ]; then
  "${P[@]}" -f "$F" > /dev/null && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
  AFTER=$(md5)
  "${P[@]}" -f "$F" > /dev/null && [ "$(md5)" = "$AFTER" ] && ok "applies twice, same result" || bad "second apply"
  "${P[@]}" -f "$RB" > /dev/null && [ "$(md5)" = "$LIVE" ] && [ "$(q "select to_regprocedure('public.zella_brain_closures(uuid,timestamptz)') is null")" = t ] \
    && ok "rollback restores production's zella_brain_context exactly and removes the helper" || bad "rollback: $(md5)"
  "${P[@]}" -f "$RB" > /dev/null && [ "$(md5)" = "$LIVE" ] && ok "rollback runs twice" || bad "second rollback"
  "${P[@]}" -f "$F" > /dev/null && [ "$(md5)" = "$AFTER" ] && ok "applies again after the rollback" || bad "re-apply"
  # one schema change at a time: both files run only at read committed and take the schema change lock first
  for f in "$F" "$RB"; do
    out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -f "$f" 2>&1)
    [[ "$out" == *ISOLATION_REQUIRED* ]] && [ "$(md5)" = "$AFTER" ] && grep -qF "select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));" "$f" \
      && ok "$(basename "$f") refuses outside read committed, changes nothing, and takes the schema change lock" || bad "$(basename "$f"): no isolation check or lock: $out"
  done
  # a different zella_brain_context is refused, nothing changes
  "${P[@]}" -f "$RB" > /dev/null
  q "create or replace function public.zella_brain_context(p_business_id uuid) returns jsonb language sql as \$\$ select '{}'::jsonb \$\$" > /dev/null
  other=$(md5)
  "${P[@]}" -f "$F" 2>&1 | grep -q 'ERROR: *VERSION_MISMATCH' && [ "$(md5)" = "$other" ] \
    && ok "refuses a zella_brain_context it wasn't written for, and changes nothing" || bad "no version guard"
  "${P[@]}" -c "drop function public.zella_brain_context(uuid)" > /dev/null
  "$REPO/tests/lib/build_live.sh" "$DB" || exit 1
  "${P[@]}" -f "$F" > /dev/null || { bad "apply on a fresh copy"; exit 1; }
fi

# businesses: one per time zone; the brain context lists a closure only while it is today or later in that zone
biz() { q "insert into public.businesses (name, timezone, onboarding_status) values ('$1', '$2', 'active') returning id"; }
closure() { q "insert into public.business_closures (business_id, starts_on, ends_on, label) values ('$1', '$2', '$3', '$4') returning id" > /dev/null; }
labels() { q "select coalesce(string_agg(x ->> 'label', ',' order by x ->> 'from'), '') from jsonb_array_elements(public.zella_brain_context('$1') -> 'closures') x"; }

# 1) the receptionist, right now, in a zone where the local date is still yesterday's UTC date (west of UTC)
WEST=$(q "select name from pg_timezone_names where name !~ '^(posix|right)/' and (now() at time zone name)::date < (now() at time zone 'UTC')::date order by utc_offset desc, name limit 1")
if [ -n "$WEST" ]; then
  B=$(biz 'West Clinic' "$WEST")
  closure "$B" "$(q "select (now() at time zone '$WEST')::date")" "$(q "select (now() at time zone '$WEST')::date")" 'Closed today'
  [ "$(labels "$B")" = 'Closed today' ] && ok "receptionist ($WEST, local date before UTC's): today's closure is in its instructions" \
    || bad "receptionist ($WEST): today's closure missing: '$(labels "$B")'"
else echo "SKIP no zone west of UTC is on yesterday's date at this hour"; fi

# 2) the reverse: a zone where the local date is already tomorrow's UTC date (east of UTC); yesterday's closure is over
EAST=$(q "select name from pg_timezone_names where name !~ '^(posix|right)/' and (now() at time zone name)::date > (now() at time zone 'UTC')::date order by utc_offset, name limit 1")
if [ -n "$EAST" ]; then
  B=$(biz 'East Salon' "$EAST")
  closure "$B" "$(q "select (now() at time zone '$EAST')::date - 1")" "$(q "select (now() at time zone '$EAST')::date - 1")" 'Closed yesterday'
  closure "$B" "$(q "select (now() at time zone '$EAST')::date + 60")" "$(q "select (now() at time zone '$EAST')::date + 61")" 'In 60 days'
  [ "$(labels "$B")" = 'In 60 days' ] && ok "receptionist ($EAST, local date after UTC's): yesterday's closure is gone, one 60 days out is listed" \
    || bad "receptionist ($EAST): got '$(labels "$B")'"
else echo "SKIP no zone east of UTC is on tomorrow's date at this hour"; fi

# 3) fixed moments, through the helper the receptionist uses (zella_brain_closures(business, at))
at() { q "select coalesce(string_agg(x ->> 'label', ',' order by x ->> 'from'), '') from jsonb_array_elements(public.zella_brain_closures('$1', '$2'::timestamp at time zone '$3')) x"; }
NY=$(biz 'New York Plumbing' 'America/New_York')
closure "$NY" 2027-01-15 2027-01-15 'Staff training'
[ "$(at "$NY" '2027-01-15 23:30' America/New_York)" = 'Staff training' ] \
  && ok "America/New_York at 23:30 local on a closed day (04:30 UTC the next day): the closure is listed" || bad "NY 23:30: '$(at "$NY" '2027-01-15 23:30' America/New_York)'"
[ "$(at "$NY" '2027-01-16 00:30' America/New_York)" = '' ] \
  && ok "America/New_York at 00:30 local the day after: it is over and not listed" || bad "NY 00:30 next day: '$(at "$NY" '2027-01-16 00:30' America/New_York)'"
[ "$(at "$NY" '2027-01-14 19:30' America/New_York)" = 'Staff training' ] \
  && ok "America/New_York at 19:30 the evening before (00:30 UTC on the closed day): listed as upcoming" || bad "NY day before"
# across daylight saving (spring forward 14 Mar 2027): 23:30 EDT is 03:30 UTC the next day
closure "$NY" 2027-03-14 2027-03-14 'Spring closure'
[ "$(at "$NY" '2027-03-14 23:30' America/New_York)" = 'Spring closure' ] && ok "the spring forward day at 23:30 EDT: listed" || bad "DST day"
GU=$(biz 'Guam Dental' 'Pacific/Guam')
closure "$GU" 2027-01-15 2027-01-15 'Island holiday'
[ "$(at "$GU" '2027-01-16 00:30' Pacific/Guam)" = '' ] \
  && ok "Pacific/Guam at 00:30 local the day after (14:30 UTC on the closed day): over, not listed" || bad "Guam reverse: '$(at "$GU" '2027-01-16 00:30' Pacific/Guam)'"
[ "$(at "$GU" '2027-01-15 08:00' Pacific/Guam)" = 'Island holiday' ] && ok "Pacific/Guam at 08:00 on the closed day (22:00 UTC the day before): listed" || bad "Guam same day"
# 60 days ahead in the business's own day
closure "$NY" 2027-03-16 2027-03-16 'Day 60'
closure "$NY" 2027-03-17 2027-03-17 'Day 61'
[ "$(at "$NY" '2027-01-15 23:30' America/New_York | tr ',' '\n' | grep -c 'Day 6')" = 1 ] && ok "the 60 day window counts from the business's own date" || bad "window: $(at "$NY" '2027-01-15 23:30' America/New_York)"
# a business with no zone uses America/New_York, like the rest of the receptionist
NZ=$(q "insert into public.businesses (name, timezone, onboarding_status) values ('No Zone', null, 'active') returning id")
closure "$NZ" 2027-01-15 2027-01-15 'Fallback zone'
[ "$(at "$NZ" '2027-01-15 23:30' America/New_York)" = 'Fallback zone' ] && ok "no time zone set: America/New_York" || bad "null zone"
# a blank or unknown zone (a business saved before zones were checked) uses the same fallback, never an error that would
# break the receptionist's closures (CodeAnt on #288)
for z in '' '  ' 'Not/A_Zone'; do
  BZ=$(q "insert into public.businesses (name, timezone, onboarding_status) values ('Bad Zone', '$z', 'active') returning id")
  closure "$BZ" 2027-01-15 2027-01-15 'Fallback zone'
  [ "$(at "$BZ" '2027-01-15 23:30' America/New_York 2>&1)" = 'Fallback zone' ] && ok "time zone '$z': America/New_York, no error" \
    || bad "time zone '$z': '$(at "$BZ" '2027-01-15 23:30' America/New_York 2>&1)'"
done

# 4) who may call the helper: server only (the receptionist runs it inside zella_brain_context)
[ "$(q "select has_function_privilege('authenticated', 'public.zella_brain_closures(uuid,timestamptz)', 'execute')::text || has_function_privilege('anon', 'public.zella_brain_closures(uuid,timestamptz)', 'execute')::text")" = falsefalse ] \
  && ok "the helper is not callable by signed in people or the public" || bad "helper grants"
[ "$(q "select prosecdef::text || coalesce(array_to_string(proconfig, ','), '') from pg_proc where oid = 'public.zella_brain_closures(uuid,timestamptz)'::regprocedure")" = 'falsesearch_path=public' ] \
  && ok "the helper runs as its caller with a pinned search path" || bad "helper definition"

# 5) in deploy order, sql/zella_business_clock.sql comes first (seven date files build on it; docs/admin/deploy-order.txt).
# Its zella_brain_context (bbbffb62) already lists closures from the business's own date (zella_business_today), so
# this file keeps it as it is and only adds its helper; its rollback then removes only the helper, and business
# clock's own rollback still gives production's version back.
if [ -z "${BEFORE:-}" ]; then
  "$REPO/tests/lib/build_live.sh" "$DB" || exit 1
  for f in zella_customer_timezone zella_reminder_times zella_usage_month zella_admin_access_safety zella_live_switches zella_contact_window zella_business_clock; do
    "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || { bad "business clock first: could not apply sql/$f.sql"; echo "$fails failed"; exit 1; }
  done
  CLOCK=$(md5)
  [ "$CLOCK" = bbbffb620a5a6a4ea953412f290f267b ] || bad "business clock first: its zella_brain_context is not bbbffb62 ($CLOCK)"
  if out=$("${P[@]}" -f "$F" 2>&1) && "${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md5)" = "$CLOCK" ] \
     && [ "$(q "select to_regprocedure('public.zella_brain_closures(uuid,timestamptz)') is not null")" = t ]; then
    ok "business clock first: this file applies (twice), keeps business clock's zella_brain_context and adds its helper"
  else bad "business clock first: $(echo "$out" | grep -m1 ERROR) (md5 $(md5))"; fi
  if [ -n "$WEST" ]; then
    B=$(biz 'West Clinic 2' "$WEST")
    closure "$B" "$(q "select (now() at time zone '$WEST')::date")" "$(q "select (now() at time zone '$WEST')::date")" 'Closed today'
    [ "$(labels "$B")" = 'Closed today' ] && ok "business clock first: the receptionist still lists today's closure on the business's own date ($WEST)" \
      || bad "business clock first: today's closure missing: '$(labels "$B")'"
  fi
  "${P[@]}" -f "$RB" > /dev/null && "${P[@]}" -f "$RB" > /dev/null && [ "$(md5)" = "$CLOCK" ] \
    && [ "$(q "select to_regprocedure('public.zella_brain_closures(uuid,timestamptz)') is null")" = t ] \
    && ok "business clock first: the rollback (twice) removes only the helper; business clock's zella_brain_context stays" || bad "business clock first: rollback (md5 $(md5))"
  "${P[@]}" -f "$REPO/sql/rollback/zella_business_clock_rollback.sql" > /dev/null 2>&1 && [ "$(md5)" = "$LIVE" ] \
    && ok "business clock first: then business clock's rollback gives production's zella_brain_context back" || bad "business clock rollback after it (md5 $(md5))"
fi

echo "$fails failed"; [ $fails -eq 0 ]
