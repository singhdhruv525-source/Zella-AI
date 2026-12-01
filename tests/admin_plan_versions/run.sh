#!/usr/bin/env bash
# zella_admin_plan_get's versions carry their id (sql/zella_admin_plan_version_ids.sql), so plan_change_start
# (zella_admin_plan_change_request) can be sent a version the admin chose. Checks: before, no id (the gap); applies and
# applies again; each id is that business's own version (cross-business); no other field is added (no new prices or
# Stripe ids); billing.view still required; the same on top of zella_stripe_plan_guard.sql (built, not applied);
# rollback restores each starting version exactly; a changed function stops both files.
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). Fake data only (SEC-4).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zella_mgbe_planids}
"$REPO/tests/lib/build_live.sh" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
q() { "${P[@]}" -c "$1"; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_admin_plan_version_ids.sql"; RB="$REPO/sql/rollback/zella_admin_plan_version_ids_rollback.sql"; G="$REPO/sql/zella_stripe_plan_guard.sql"
U=cb000000-0000-0000-0000-00000000000
. "$REPO/tests/lib/admin_as.sh"
body() { q "select md5(prosrc) from pg_proc where oid = 'public.zella_admin_plan_get(uuid)'::regprocedure"; }
q "insert into auth.users (id, email, invited_at) select id::uuid, email, now() from (values ('${U}1','owner@planids.test'), ('${U}2','support@planids.test'), ('${U}3','member@planids.test')) v(id, email)" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner'), ('${U}2','support_admin')" > /dev/null
q "delete from public.platform_role_permissions where role = 'support_admin'; insert into public.platform_role_permissions (role, permission) values ('support_admin','businesses.view')" > /dev/null
BA=$(q "insert into public.businesses (name) values ('Alpha Plans') returning id" | head -1); BB=$(q "insert into public.businesses (name) values ('Beta Plans') returning id" | head -1)
q "insert into public.business_members (business_id, user_id, role, status) values ('$BA','${U}3','owner','active')" > /dev/null
plan() { q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, idempotency_key, values_hash)
            values ('$1', $2, 'base', 'monthly', $3, 500, 200, 200, 3, 1, 1, array['en'], 'plan-key-$2-' || substr(md5(random()::text),1,8), md5(random()::text)) returning id" | head -1; }
A1=$(plan $BA 1 29900); A2=$(plan $BA 2 59900); B1=$(plan $BB 1 19900)
get() { as "${2:-1}" "select public.zella_admin_plan_get('$1')::text" "${3:-aal2}"; }
ids() { get "$1" | jq -r '[.versions[].id] | join(",")'; }
LIVE=$(body)

[ "$(get $BA | jq -r '[.versions[] | has("id")] | any')" = false ] && ok "before: versions carry no id, so no read gives plan_change_start one (the gap)" || bad "before"
BEFORE_KEYS=$(get $BA | jq -c '[.versions[0] | keys[]]')
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
NEW=$(body); "${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(body)" = "$NEW" ] && ok "applies again (idempotent)" || bad "second apply"
[ "$(ids $BA)" = "$A2,$A1" ] && ok "A's versions carry their own ids, newest first" || bad "A ids: $(ids $BA)"
[ "$(ids $BB)" = "$B1" ] && ok "B's read holds only B's version id (cross-business)" || bad "B ids: $(ids $BB)"
! get $BB | grep -q -e "$A1" -e "$A2" && ok "A's ids never appear in B's answer" || bad "A ids in B"
[ "$(get $BA | jq -c '[.versions[0] | keys[]]')" = "$(echo "$BEFORE_KEYS" | jq -c '. + ["id"] | sort')" ] && ok "the only new field is id (no new prices or Stripe ids)" || bad "keys: $(get $BA | jq -c '[.versions[0] | keys[]]')"
[ "$(get $BA 2)" = NOT_ALLOWED ] && ok "businesses.view without billing.view is still refused" || bad "support read"
[ "$(get $BA 3)" = NOT_ALLOWED ] && ok "the business's owner still can't use the admin read" || bad "member read"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(body)" = "$LIVE" ] && ok "rollback restores production's version exactly" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(body)" = "$LIVE" ] && ok "rollback runs twice" || bad "second rollback"
# on top of the plan guard (built, not applied): plan guard first, then this file
"${P[@]}" -f "$G" > /dev/null 2>&1 || bad "plan guard apply"; GUARD=$(body)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(ids $BA)" = "$A2,$A1" ] && [ "$(get $BA | jq -r 'has("stripe_managed")')" = true ] && ok "applies on top of the plan guard, keeping stripe_managed" || bad "on guard: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
G2=$(body); "${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(body)" = "$G2" ] && ok "applies again on top of the plan guard" || bad "second apply on guard"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(body)" = "$GUARD" ] && ok "rollback restores the plan guard's version exactly" || bad "rollback on guard"
"${P[@]}" -f "$F" > /dev/null 2>&1 || bad "re-apply"
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_admin_plan_get(uuid)'::regprocedure), 'declare b', 'declare  b'); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a changed function stops the migration" || bad "migration drift"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && ok "a changed function stops the rollback" || bad "rollback drift"
echo "$fails failed"; [ "$fails" = 0 ]
