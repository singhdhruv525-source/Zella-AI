#!/usr/bin/env bash
# The admin Businesses list and self signups (D-348, owner 21 Dec 2026: "whoever tries to signup comes there [Signups],
# then it will automatically show in business list" after approval; sql/zella_admin_businesses_signups.sql), on an
# ISOLATED copy of production's schema (tests/lib/build_live.sh plus every pending file before this one, in deploy
# order), never production (QA-1). Made up businesses only (SEC-4).
# Checks: apply, apply again, the rollback exact (and twice), apply again; drift refused both ways. The list: a self
# signup shows only once approved (approved or live); one still signing up, in review, declined or removed never shows,
# not in the rows, the totals, the statistics or the industry counts; a business created by the team always shows;
# each row says where it came from (cameFrom: self_signup or team); search and filters unchanged.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zbizsign_run_$$}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zbizsign_live_tpl}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists \"$DB\"" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || { echo "FAIL build"; exit 1; }
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1"; }
for f in $(cd "$REPO" && node scripts/deploy_order.mjs 2>/dev/null | grep -v ' skip:' | sed -n '/^zella_admin_businesses_signups$/q;p'); do
  "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || { echo "FAIL prerequisite $f: $("${P[@]}" -f "$REPO/sql/$f.sql" 2>&1 | grep -m1 ERROR)"; exit 1; }
done
F="$REPO/sql/zella_admin_businesses_signups.sql"; RB="$REPO/sql/rollback/zella_admin_businesses_signups_rollback.sql"
pick() { local o; o=$(cat); if grep -q 'ERROR:' <<< "$o"; then grep -m1 'ERROR:' <<< "$o" | sed -E 's/^.*ERROR: +([A-Z_]+)([: ].*)?$/\1/; s/^.*ERROR: +(.*)$/\1/'; else grep -v '^$' <<< "$o" | tail -1; fi; }
as() { "${P[@]}" -c "set client_min_messages = warning" -c "begin" \
  -c "select set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated', 'aal', 'aal2')::text, true)" \
  -c "set local role authenticated" -c "$2" -c "commit" 2>&1 | pick; }
SNAP="select md5(string_agg(x, E'\n' order by x)) from (
 select 'f ' || p.oid::regprocedure || ' ' || md5(pg_get_functiondef(p.oid)) x from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.prokind in ('f', 'p')
 union all select 'r ' || grantee || ' ' || specific_name || ' ' || privilege_type from information_schema.routine_privileges where routine_schema = 'public'
 union all select 'a ' || migration || ' ' || signature || ' ' || definition_md5 from public.zella_function_archive) t"
FN="public.zella_admin_businesses_page(jsonb)"
ORIG=$(q "select md5(pg_get_functiondef('$FN'::regprocedure))")

# --- apply, again, rollback exact, twice, apply again; drift
BEFORE_SNAP=$(q "$SNAP")
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || { bad "applies: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "passed $passes, failed $fails"; exit 1; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again" || bad "second apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rolls back" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
[ "$(q "select md5(pg_get_functiondef('$FN'::regprocedure))")" = "$ORIG" ] && ok "the rollback brings the list back exactly as it was" || bad "rollback not the original"
[ "$(q "$SNAP")" = "$BEFORE_SNAP" ] && ok "the rollback is exact (functions, grants, archive)" || bad "rollback not exact"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rolls back twice" || bad "second rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
q "create or replace function public.zella_admin_businesses_page(p jsonb default '{}'::jsonb) returns jsonb language sql stable as \$\$ select '{}'::jsonb \$\$" > /dev/null
r=$("${P[@]}" -f "$F" 2>&1 | pick); [ "$r" = "VERSION_MISMATCH" ] && ok "drift: apply refused when the list isn't the version it replaces" || bad "drift apply: $r"
q "drop function $FN" > /dev/null
"$REPO/tests/lib/build_live.sh" "${DB}_o" > /dev/null 2>&1
DEF=$(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d "${DB}_o" -c "select pg_get_functiondef('$FN'::regprocedure)")
psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists \"${DB}_o\"" > /dev/null 2>&1
q "$DEF" > /dev/null && q "grant execute on function $FN to authenticated, service_role; revoke all on function $FN from public, anon" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again after the drift is removed" || bad "re-apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
q "create or replace function public.zella_admin_businesses_came_from(o text) returns text language sql immutable as \$\$ select 'x' \$\$" > /dev/null
r=$("${P[@]}" -f "$RB" 2>&1 | pick); [ "$r" = "ROLLBACK_DRIFT" ] && ok "drift: rollback refused" || bad "drift rollback: $r"
q "drop function public.zella_admin_businesses_came_from(text)" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies after the drift is removed" || bad "apply after drift: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"

# --- fixtures: a team business and self signups in every state
U=5f000000-0000-0000-0000-0000000000; ADMIN=${U}0a; S1=${U}a1; S2=${U}a2; S3=${U}a3; S4=${U}a4; S5=${U}a5; S6=${U}a6
BB=5f000000-0000-0000-0000-0000000001; T1=${BB}c1; B1=${BB}b1; B2=${BB}b2; B3=${BB}b3; B4=${BB}b4; B5=${BB}b5; B6=${BB}b6
IND=$(q "select id from public.industries where slug = 'plumbing'")
q "insert into auth.users (id, email, invited_at) values ('$ADMIN','admin@bizsign.test',now()), ('$S1','a@one.test',now()), ('$S2','b@two.test',now()),
     ('$S3','c@three.test',now()), ('$S4','d@four.test',now()), ('$S5','e@five.test',now()), ('$S6','f@six.test',now());
   insert into public.platform_admins (user_id, role) values ('$ADMIN', 'zella_owner') on conflict do nothing;
   insert into public.businesses (id, name, industry_id, onboarding_status, is_active, timezone, origin) values
     ('$T1', 'Team Made Plumbing', '$IND', 'active', true, 'America/Chicago', 'team'),
     ('$B1', 'Still Signing Plumbing', '$IND', 'started', false, 'America/Chicago', 'self_signup'),
     ('$B2', 'In Review Plumbing', '$IND', 'started', false, 'America/Chicago', 'self_signup'),
     ('$B3', 'Approved Plumbing', '$IND', 'started', false, 'America/Chicago', 'self_signup'),
     ('$B4', 'Live Signup Plumbing', '$IND', 'started', false, 'America/Chicago', 'self_signup'),
     ('$B5', 'Declined Plumbing', '$IND', 'started', false, 'America/Chicago', 'self_signup'),
     ('$B6', 'Removed Plumbing', '$IND', 'started', false, 'America/Chicago', 'self_signup');
   insert into public.signup_applications (user_id, business_id, status, business_key, submitted_at, decided_at) values
     ('$S1', '$B1', 'teach_saved', gen_random_uuid(), null, null), ('$S2', '$B2', 'submitted', gen_random_uuid(), now(), null),
     ('$S3', '$B3', 'approved', gen_random_uuid(), now(), now()), ('$S4', '$B4', 'live', gen_random_uuid(), now(), now()),
     ('$S5', '$B5', 'declined', gen_random_uuid(), now(), now()), ('$S6', '$B6', 'abandoned', gen_random_uuid(), null, null);
   update public.businesses set onboarding_status = 'active', is_active = true where id = '$B4'" > /dev/null || { echo "FAIL fixtures"; exit 1; }
page() { as "$ADMIN" "select public.zella_admin_businesses_page('$1'::jsonb)"; }

L=$(page '{}')
r=$(echo "$L" | python3 -c "import json,sys; d=json.load(sys.stdin); print(sorted(x['name'] for x in d['rows']), d['total'])")
[ "$r" = "['Approved Plumbing', 'Live Signup Plumbing', 'Team Made Plumbing'] 3" ] && ok "the list: the team's business and approved self signups only (3)" || bad "rows: $r"
r=$(echo "$L" | python3 -c "import json,sys; d=json.load(sys.stdin); print({x['name']: x.get('cameFrom') for x in d['rows']})")
[ "$r" = "{'Approved Plumbing': 'self_signup', 'Live Signup Plumbing': 'self_signup', 'Team Made Plumbing': 'team'}" ] && ok "each row says where it came from" || bad "cameFrom: $r"
r=$(echo "$L" | python3 -c "import json,sys; d=json.load(sys.stdin); s=d['stats']; print(s['totalBusinesses'], s['live'], s['drafts'])")
[ "$r" = "3 2 1" ] && ok "the statistics count only listed businesses (3; 2 live; 1 setting up)" || bad "stats: $r"
r=$(echo "$L" | python3 -c "import json,sys; d=json.load(sys.stdin); print([i['businesses'] for i in d['industries'] if i['id']=='$IND'][0])")
[ "$r" = "3" ] && ok "the industry count leaves the sign-ups out" || bad "industry count: $r"
r=$(page '{"q": "review"}' | python3 -c "import json,sys; print(json.load(sys.stdin)['total'])"); [ "$r" = "0" ] && ok "a search never finds a signup still in review" || bad "search review: $r"
r=$(page '{"q": "approved"}' | python3 -c "import json,sys; print(json.load(sys.stdin)['total'])"); [ "$r" = "1" ] && ok "a search finds an approved one" || bad "search approved: $r"
r=$(page '{"stage": "draft"}' | python3 -c "import json,sys; d=json.load(sys.stdin); print([x['name'] for x in d['rows']])"); [ "$r" = "['Approved Plumbing']" ] && ok "the setting up filter: the approved signup, not the ones still signing up" || bad "draft filter: $r"
q "update public.signup_applications set status = 'approved', decided_at = now() where user_id = '$S2'" > /dev/null
r=$(page '{}' | python3 -c "import json,sys; print(json.load(sys.stdin)['total'])"); [ "$r" = "4" ] && ok "approving moves it into the list at once" || bad "after approve: $r"
r=$(as "$S1" "select public.zella_admin_businesses_page('{}'::jsonb)"); [ "$r" != "" ] && [[ "$r" != "{"* ]] && ok "a business person can't read the list" || bad "person: $r"

[ -n "${KEEP:-}" ] && trap - EXIT
echo "passed $passes, failed $fails"
[ "$fails" = 0 ]
