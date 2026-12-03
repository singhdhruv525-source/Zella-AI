#!/usr/bin/env bash
# Closed days from the admin's business page (sql/zella_admin_closures.sql; owner controls review R1).
#   zella_closure_check                 the one rule for a closed day, shared by the business app and the admin
#   zella_add_business_closure          the business app's add, now through that rule (version guarded replacement)
#   zella_admin_closures                list a business's upcoming closed days (businesses.view)
#   zella_admin_closure_add / _remove   add or remove one on the business's request, with a reason (businesses.manage)
# Checks: dates in the business's own time zone (DB-10), overlaps and past days refused, cross-business cases, wrong
# roles, two step sign in, audit rows with the reason, the business app's add, the rollback restoring the old add exactly.
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). Fake data only (SEC-4).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zella_mgbe_closures}
"$REPO/tests/lib/build_live.sh" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
q() { "${P[@]}" -c "$1"; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_admin_closures.sql"; RB="$REPO/sql/rollback/zella_admin_closures_rollback.sql"
U=c7000000-0000-0000-0000-00000000000
. "$REPO/tests/lib/admin_as.sh"
OLD_ADD=f11db8217743a29ff1892c6dbf9ea6b9
addmd5() { q "select md5(pg_get_functiondef('public.zella_add_business_closure(uuid,date,date,text,time,time)'::regprocedure))"; }
fns() { q "select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('zella_closure_check','zella_admin_closures','zella_admin_closure_add','zella_admin_closure_remove')"; }

[ "$(fns)" = 0 ] && [ "$(addmd5)" = $OLD_ADD ] && ok "before: no admin closed days, and the business app's add is production's version (the gap)" || bad "before: $(fns) $(addmd5)"

"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fns)" = 4 ] && ok "applies (four new functions)" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
NEW_ADD=$(addmd5)
[ "$NEW_ADD" != $OLD_ADD ] && ok "the business app's add now uses the shared rule" || bad "add unchanged"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fns)" = 4 ] && [ "$(addmd5)" = "$NEW_ADD" ] && ok "applies again (idempotent)" || bad "second apply"

# people: 1 a Zella Voice owner, 2 support with businesses.view only, 3 business A's manager (a member, not an admin),
# 4 a signed in user who isn't an admin or member, 5 an operations admin with businesses.manage
q "insert into auth.users (id, email, invited_at) select id::uuid, email, now() from (values ('${U}1','owner@closures.test'), ('${U}2','support@closures.test'), ('${U}3','manager@closures.test'),
   ('${U}4','someone@closures.test'), ('${U}5','ops@closures.test')) v(id, email)" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner'), ('${U}2','support_admin'), ('${U}5','platform_operations')" > /dev/null
q "delete from public.platform_role_permissions where role in ('support_admin','platform_operations');
   insert into public.platform_role_permissions (role, permission) values ('support_admin','businesses.view'), ('platform_operations','businesses.view'), ('platform_operations','businesses.manage')" > /dev/null
# A is in Kiritimati (UTC+14), B in Pago Pago (UTC-11): A's today is always one or two days after B's
BA=$(q "insert into public.businesses (name, timezone) values ('Alpha Closures', 'Pacific/Kiritimati') returning id" | head -1)
BB=$(q "insert into public.businesses (name, timezone) values ('Beta Closures', 'Pacific/Pago_Pago') returning id" | head -1)
BC=$(q "insert into public.businesses (name, timezone, cancelled_at) values ('Gone Closures', 'America/Chicago', now()) returning id" | head -1)
q "insert into public.business_members (business_id, user_id, role, status) values ('$BA','${U}3','manager','active')" > /dev/null
TA=$(q "select (now() at time zone 'Pacific/Kiritimati')::date"); TB=$(q "select (now() at time zone 'Pacific/Pago_Pago')::date")
d() { q "select ('$1'::date + $2)::text"; }   # a day relative to another
add() { as "${6:-1}" "select public.zella_admin_closure_add('$1', '$2', '$3', 'Holiday', ${4:-null}, ${5:-null}, '${7:-Owner asked by phone}') ->> 'id'" "${8:-aal2}"; }
audits() { q "select count(*) from public.audit_logs where action = '$1'"; }

# who may
[ "$(add $BA "$(d $TA 3)" "$(d $TA 3)" null null 2)" = NOT_ALLOWED ] && ok "support with businesses.view only can't add a closed day" || bad "support added"
[ "$(add $BA "$(d $TA 3)" "$(d $TA 3)" null null 3)" = NOT_ALLOWED ] && ok "the business's own manager can't use the admin function" || bad "member used admin add"
[ "$(add $BA "$(d $TA 3)" "$(d $TA 3)" null null 4)" = NOT_ALLOWED ] && ok "a signed in non-admin can't add" || bad "non-admin added"
[ "$(add $BA "$(d $TA 3)" "$(d $TA 3)" null null 1 'Owner asked' aal1)" = MFA_REQUIRED ] && ok "an admin without two step sign in is refused" || bad "aal1 added"
[[ "$(anon "select public.zella_admin_closure_add('$BA', current_date, current_date, 'x', null, null, 'Owner asked')")" == *"permission denied"* ]] && ok "signed out callers can't run it" || bad "anon"
[ "$(add $BA "$(d $TA 3)" "$(d $TA 3)" null null 1 'no')" = REASON_REQUIRED ] && ok "a reason (the business's request) is required" || bad "no reason"
[ "$(add c7000000-0000-0000-0000-0000000000ff "$(d $TA 3)" "$(d $TA 3)")" = NOT_FOUND ] && ok "an unknown business is refused" || bad "unknown business"
[ "$(add $BC "$(d $TA 3)" "$(d $TA 3)")" = BUSINESS_CLOSED ] && ok "a cancelled business is refused" || bad "cancelled business"
[ "$(audits business.closure_added)" = 0 ] && ok "nothing refused was recorded" || bad "audits after refusals"

# the rules, in the business's own time zone
[ "$(add $BA "$TB" "$TB")" = IN_THE_PAST ] && ok "a day already past in the business's time zone is refused (B's today is A's past)" || bad "past in A's zone"
B1=$(add $BB "$TB" "$TB"); [[ "$B1" =~ ^[0-9a-f-]{36}$ ]] && ok "the same calendar day is today for B and is accepted" || bad "today for B: $B1"
[ "$(add $BA "$(d $TA 5)" "$(d $TA 4)")" = BAD_DATES ] && ok "a last day before the first is refused" || bad "reversed"
[ "$(add $BA "$(d $TA 1)" "$(d $TA 400)")" = BAD_DATES ] && ok "more than a year is refused" || bad "too long"
[ "$(add $BA "$(d $TA 2)" "$(d $TA 2)" "'14:00'" "'10:00'")" = BAD_HOURS ] && ok "special hours that close before they open are refused" || bad "hours"
[ "$(add $BA "$(d $TA 2)" "$(d $TA 2)" "'10:00'" null)" = BAD_HOURS ] && ok "special hours need both times" || bad "half hours"
A1=$(add $BA "$(d $TA 10)" "$(d $TA 12)"); [[ "$A1" =~ ^[0-9a-f-]{36}$ ]] && ok "manage adds a three day closure" || bad "add: $A1"
A2=$(add $BA "$(d $TA 20)" "$(d $TA 20)" "'10:00'" "'14:00'" 5); [[ "$A2" =~ ^[0-9a-f-]{36}$ ]] && ok "operations (businesses.manage) adds special hours" || bad "special: $A2"
[ "$(add $BA "$(d $TA 12)" "$(d $TA 14)")" = OVERLAPS ] && ok "a closure overlapping another of the same business is refused" || bad "overlap"
[ "$(add $BA "$(d $TA 20)" "$(d $TA 20)")" = OVERLAPS ] && ok "a full closure over a special hours day is refused" || bad "overlap special"
B2=$(add $BB "$(d $TA 10)" "$(d $TA 12)"); [[ "$B2" =~ ^[0-9a-f-]{36}$ ]] && ok "another business's closure on the same days doesn't overlap" || bad "cross-business overlap: $B2"
[ "$(q "select count(*) from public.business_closures where business_id = '$BA'")" = 2 ] && ok "A has exactly its two closures" || bad "A rows"

# audit
[ "$(q "select count(*) from public.audit_logs where action = 'business.closure_added' and entity_id = '$A1' and business_id = '$BA' and user_id = '${U}1'
       and new_data ->> 'reason' = 'Owner asked by phone' and new_data ->> 'starts_on' = '$(d $TA 10)' and new_data ->> 'by' = 'platform_admin'")" = 1 ] \
  && ok "the add is audited with who, which business, the days and the reason" || bad "add audit"

# list
L=$(as 2 "select public.zella_admin_closures('$BA')")
[ "$(echo "$L" | jq -r '.rows | length')" = 2 ] && [ "$(echo "$L" | jq -r '.timezone')" = Pacific/Kiritimati ] && [ "$(echo "$L" | jq -r '.today')" = "$TA" ] \
  && ok "businesses.view lists A's two closures with A's time zone and today" || bad "list: $L"
[ "$(echo "$L" | jq -r '[.rows[].id] | sort | join(",")')" = "$(printf '%s\n' "$A1" "$A2" | sort | paste -sd,)" ] && ok "the list holds only A's rows" || bad "list rows"
[ "$(echo "$L" | jq -r '.rows[0].starts_on')" = "$(d $TA 10)" ] && ok "earliest first" || bad "order"
[ "$(as 4 "select public.zella_admin_closures('$BA')")" = NOT_ALLOWED ] && ok "a non-admin can't list" || bad "non-admin list"
[ "$(as 3 "select public.zella_admin_closures('$BA')")" = NOT_ALLOWED ] && ok "a member can't use the admin list" || bad "member list"
[ "$(as 1 "select public.zella_admin_closures('$BA')" aal1)" = MFA_REQUIRED ] && ok "the list needs two step sign in" || bad "list aal1"

# remove
[ "$(as 1 "select public.zella_admin_closure_remove('$BB', '$A1', 'Owner asked by phone')")" = NOT_FOUND ] && ok "removing A's closure through B is refused (the row's own business decides)" || bad "cross remove"
[ "$(as 2 "select public.zella_admin_closure_remove('$BA', '$A1', 'Owner asked by phone')")" = NOT_ALLOWED ] && ok "businesses.view can't remove" || bad "view removed"
[ "$(as 1 "select public.zella_admin_closure_remove('$BA', '$A1', 'x')")" = REASON_REQUIRED ] && ok "removing needs a reason" || bad "remove reason"
[ "$(as 1 "select public.zella_admin_closure_remove('$BA', '$A1', 'Owner reopened the shop') ->> 'removed'")" = true ] && ok "manage removes it" || bad "remove"
[ "$(q "select count(*) from public.business_closures where id = '$A1'")" = 0 ] && ok "the row is gone" || bad "row kept"
[ "$(q "select count(*) from public.audit_logs where action = 'business.closure_removed' and entity_id = '$A1' and business_id = '$BA' and user_id = '${U}1'
       and new_data ->> 'reason' = 'Owner reopened the shop' and old_data ->> 'starts_on' = '$(d $TA 10)'")" = 1 ] && ok "the removal is audited with the reason and what was removed" || bad "remove audit"
[ "$(as 1 "select public.zella_admin_closure_remove('$BA', '$A1', 'Owner reopened the shop')")" = NOT_FOUND ] && ok "removing it twice says it is gone" || bad "remove twice"

# the business app's add follows the same rule (one rule, one function)
mem() { as 3 "select public.zella_add_business_closure('$1', '$2', '$3', 'Closed', null, null)"; }
[ "$(mem $BA "$(d $TA 20)" "$(d $TA 21)")" = OVERLAPS ] && ok "the business app's add refuses an overlap too" || bad "member overlap"
[ "$(mem $BA "$(d $TA -1)" "$(d $TA 1)")" = IN_THE_PAST ] && ok "the business app's add refuses a past day in the business's time zone" || bad "member past"
M1=$(mem $BA "$TA" "$TA"); [[ "$M1" =~ ^[0-9a-f-]{36}$ ]] && ok "the business app's add accepts today" || bad "member add: $M1"
[ "$(mem $BB "$(d $TA 30)" "$(d $TA 30)")" = NOT_ALLOWED ] && ok "A's manager can't add to B" || bad "member cross add"
[ "$(q "select count(*) from public.audit_logs where action = 'business.closure_added' and entity_id = '$M1' and user_id = '${U}3'")" = 1 ] && ok "the business app's add still audits" || bad "member audit"

# concurrency: two overlapping adds at once, exactly one wins. The first adds its day and keeps its transaction open;
# the second starts while it is open, so it can't see the first's row: only the per-business lock in
# zella_closure_check makes it wait and then refuse (PR #169 review: the race must need the lock to pass).
TMPD=$(mktemp -d)
race() { # day -> how many closures that day, and the second add's answer in $TMPD/two
  ( as 1 "select public.zella_admin_closure_add('$BA', '$1', '$1', 'One', null, null, 'Owner asked by phone') ->> 'id'; select pg_sleep(1.5)" > /dev/null ) &
  ( as 5 "select pg_sleep(0.5), public.zella_admin_closure_add('$BA', '$1', '$1', 'Two', null, null, 'Owner asked by phone') ->> 'id'" > "$TMPD/two" ) &
  wait
  q "select count(*) from public.business_closures where business_id = '$BA' and starts_on = '$1'"; }
X=$(d $TA 40)
[ "$(race "$X")" = 1 ] && [ "$(cat "$TMPD/two")" = OVERLAPS ] && ok "two overlapping adds at once: the second waits for the first, then is refused (one closure)" || bad "concurrent overlap: $(cat "$TMPD/two")"
# the control: the same race without the lock lets both in, so the check above depends on the lock
CHK=$(q "select pg_get_functiondef('public.zella_closure_check(uuid,date,date,time,time)'::regprocedure)")
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_closure_check(uuid,date,date,time,time)'::regprocedure),
     'perform pg_advisory_xact_lock(hashtextextended(''zella_closures:'' || p_business_id::text, 0));', ''); end \$\$" > /dev/null
Y=$(d $TA 50)
[ "$(race "$Y")" = 2 ] && ok "control: without the lock the same race adds two closures" || bad "control: the race didn't need the lock"
q "delete from public.business_closures where business_id = '$BA' and starts_on = '$Y'" > /dev/null
q "delete from public.audit_logs where action = 'business.closure_added' and new_data ->> 'starts_on' = '$Y'" > /dev/null
"${P[@]}" -c "$CHK" > /dev/null && [ "$(q "select pg_get_functiondef('public.zella_closure_check(uuid,date,date,time,time)'::regprocedure)")" = "$CHK" ] \
  && ok "the lock is put back exactly" || bad "restore the check"
rm -rf "$TMPD"

# rollback
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fns)" = 0 ] && [ "$(addmd5)" = $OLD_ADD ] && ok "rollback restores the business app's add exactly and drops the rest" || bad "rollback: $(fns) $(addmd5) $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
[ "$(q "select count(*) from public.business_closures where business_id = '$BA'")" = 3 ] && ok "rollback keeps every closure" || bad "rollback lost rows"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(addmd5)" = $OLD_ADD ] && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fns)" = 4 ] && [ "$(addmd5)" = "$NEW_ADD" ] && ok "applies again after the rollback" || bad "re-apply"
# drift: a changed function stops both files
q "create or replace function public.zella_admin_closures(p_business_id uuid, p_page integer default 0) returns jsonb language sql as \$\$ select '{}'::jsonb \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a changed function stops the migration" || bad "migration drift"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(fns)" = 4 ] && ok "a changed function stops the rollback, nothing dropped" || bad "rollback drift"

echo "$fails failed"; [ "$fails" = 0 ]
