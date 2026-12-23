#!/usr/bin/env bash
# sql/zella_setup_closures.sql (owner, 14 Dec 2026, Create a business step 5: closed days) on an ISOLATED copy of
# production's structure (never production; QA-1). Test data only (SEC-4). Nothing is called outside this copy.
# Checks:
#   - before the file, a Zella Voice admin has no way to add a closed day (these checks must fail);
#   - an admin with businesses.manage adds, lists and removes a business's closed day; the audit row names the admin;
#   - an admin without it is refused; a closure of another business reads as not found and stays;
#   - the rules are the members' rules: bad dates, the past and hours out of order are refused the same way;
#   - the business's own owner still adds and removes as before, audited as the owner;
#   - nobody signed in can call the admin functions or the shared rules directly (server only);
#   - applies twice; the rollback restores every changed definition exactly, refuses repeatable read, and runs twice.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
ZSFX="$$_$RANDOM"; DB=${DB:-zclos_$ZSFX}
. "$REPO/tests/lib/own_state.sh" zella_setup_closures   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zclos_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
zclaim_build ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; ZCLAIM_STATUS=1; exit 1; }
# the state this file meets when it is deployed: production plus the pending files before it in the deploy order
# (sql/zella_business_clock.sql among them, which changes zella_add_business_closure first; tests/lib/pending_until.sh)
FILE="$REPO/sql/zella_setup_closures.sql"; RB="$REPO/sql/rollback/zella_setup_closures_rollback.sql"
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "$1" 2>&1; }
# the server (service_role) asking, as owner-provision-business does
srv() { q "do \$\$ declare r text; begin set local role service_role; begin r := $1; exception when others then r := 'ERR:' || sqlerrm; end; reset role; raise warning 'R=%', r; end \$\$" | sed -n 's/.*R=//p' | head -1; }
# a signed in user (aal2) asking directly
as() { q "do \$\$ declare r text; begin perform set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  perform set_config('request.jwt.claim.sub', '$1', true); set local role authenticated; begin r := $2; exception when others then r := 'ERR:' || sqlerrm; end; reset role;
  raise warning 'R=%', r; end \$\$" | sed -n 's/.*R=//p' | head -1; }
chk() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (got '$2', want '$3')"; fi; }
defs() { q "select md5(string_agg(s || ':' || coalesce(md5(pg_get_functiondef(to_regprocedure(s))), 'absent'), '|' order by s)) from unnest(array[
  'public.zella_add_business_closure(uuid,date,date,text,time,time)', 'public.zella_delete_business_closure(uuid)',
  'public.zella_closure_insert(uuid,uuid,date,date,text,time,time)', 'public.zella_closure_remove(business_closures,uuid)',
  'public.zella_setup_closures(uuid,uuid)', 'public.zella_setup_closure_add(uuid,uuid,date,date,text,time,time)',
  'public.zella_setup_closure_delete(uuid,uuid,uuid)']) s"; }

ADMIN=e9300000-0000-4000-8000-000000000001; SUPPORT=e9300000-0000-4000-8000-000000000002; OWNER=e9300000-0000-4000-8000-000000000003
q "insert into auth.users (id, email, invited_at) values ('$ADMIN', 'ops@clos.test', now()), ('$SUPPORT', 'support@clos.test', now()), ('$OWNER', 'owner@clos.test', now());
   insert into public.platform_admins (user_id, role) values ('$ADMIN', 'zella_owner'), ('$SUPPORT', 'support_admin') on conflict do nothing;
   delete from public.platform_role_permissions where role = 'support_admin' and permission = 'businesses.manage'" > /dev/null || { echo "FAIL users"; ZCLAIM_STATUS=1; exit 1; }
biz() { local b; b=$(q "insert into public.businesses (name, industry_id, onboarding_status, timezone) values ('$1', (select id from public.industries where slug = 'plumbing'), 'owner_setup', 'America/Chicago') returning id" | head -1)
  [[ "$b" =~ ^[0-9a-f-]{36}$ ]] || { echo "FAIL setup: business $1 ($b)"; ZCLAIM_STATUS=1; exit 1; }; echo "$b"; }
A=$(biz "Example Closures Plumbing") || exit 1
B=$(biz "Example Other Plumbing") || exit 1
q "insert into public.business_members (business_id, user_id, role, status) values ('$A', '$OWNER', 'owner', 'active')" > /dev/null || bad "member"
OTHER=$(q "insert into public.business_closures (business_id, starts_on, ends_on, label) values ('$B', current_date + 10, current_date + 10, 'Other business day') returning id" | head -1)
D1="(current_date + 30)"; D2="(current_date + 31)"

if ! zown_now; then
before=$(defs)
echo "-- before the file (each of these must FAIL)"
out=$(chk "before: an admin adds a closed day" "$(srv "public.zella_setup_closure_add('$ADMIN', '$A', $D1, $D1, 'Christmas Day', null, null)::text ~ '^[0-9a-f-]{36}\$'")" "true")
echo "$out" | sed 's/^/   /'
case "$out" in PASS*) bad "the admin could add before the file";; *) ok "an admin can't add a closed day before the file";; esac

"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && ok "applies" || bad "applies"
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && ok "applies twice" || bad "applies twice"
fi
after=$(defs)
echo "-- after the file"
C=$(srv "public.zella_setup_closure_add('$ADMIN', '$A', $D1, $D1, 'Christmas Day', null, null)::text")
chk "an admin adds a closed day" "$([[ "$C" =~ ^[0-9a-f-]{36}$ ]] && echo yes || echo "$C")" "yes"
chk "the audit row names the admin" "$(q "select user_id || ':' || action from public.audit_logs where entity_id = '$C'")" "$ADMIN:business.closure_added"
chk "the admin lists it" "$(srv "(select string_agg(x ->> 'label', ',' order by x ->> 'starts_on') from jsonb_array_elements(public.zella_setup_closures('$ADMIN', '$A')) x)")" "Christmas Day"
S=$(srv "public.zella_setup_closure_add('$ADMIN', '$A', $D2, $D2, 'Short day', '09:00', '12:00')::text")
chk "special hours are kept" "$(srv "(select (x ->> 'opens') || '-' || (x ->> 'closes') from jsonb_array_elements(public.zella_setup_closures('$ADMIN', '$A')) x where x ->> 'id' = '$S')")" "09:00:00-12:00:00"
chk "an admin without businesses.manage is refused" "$(srv "public.zella_setup_closure_add('$SUPPORT', '$A', $D1, $D1, 'Nope', null, null)::text")" "ERR:NOT_ALLOWED"
chk "another business's closure reads as not found" "$(srv "public.zella_setup_closure_delete('$ADMIN', '$A', '$OTHER')::text")" "ERR:NOT_FOUND"
chk "and it stays" "$(q "select count(*) from public.business_closures where id = '$OTHER'")" "1"
chk "the same rules: dates in order" "$(srv "public.zella_setup_closure_add('$ADMIN', '$A', $D2, $D1, 'x', null, null)::text")" "ERR:BAD_DATES"
chk "the same rules: not in the past" "$(srv "public.zella_setup_closure_add('$ADMIN', '$A', current_date - 10, current_date - 9, 'x', null, null)::text")" "ERR:IN_THE_PAST"
chk "the same rules: hours in order" "$(srv "public.zella_setup_closure_add('$ADMIN', '$A', $D1, $D1, 'x', '12:00', '09:00')::text")" "ERR:BAD_HOURS"
chk "an admin removes it" "$(srv "public.zella_setup_closure_delete('$ADMIN', '$A', '$C')::text")" "true"
chk "the removal names the admin" "$(q "select user_id || ':' || action from public.audit_logs where entity_id = '$C' and action = 'business.closure_removed'")" "$ADMIN:business.closure_removed"
M=$(as "$OWNER" "public.zella_add_business_closure('$A', $D1, $D1, 'Owner day', null, null)::text")
chk "the business's owner still adds" "$([[ "$M" =~ ^[0-9a-f-]{36}$ ]] && echo yes || echo "$M")" "yes"
chk "audited as the owner" "$(q "select user_id from public.audit_logs where entity_id = '$M'")" "$OWNER"
chk "the owner still can't add to another business" "$(as "$OWNER" "public.zella_add_business_closure('$B', $D1, $D1, 'x', null, null)::text")" "ERR:NOT_ALLOWED"
chk "the business's owner still removes" "$(as "$OWNER" "public.zella_delete_business_closure('$M')::text")" "true"
chk "signed in users can't call the admin add" "$(as "$OWNER" "public.zella_setup_closure_add('$OWNER', '$A', $D1, $D1, 'x', null, null)::text" | sed 's/ for function.*//')" "ERR:permission denied"
chk "signed in users can't call the shared rules" "$(as "$OWNER" "public.zella_closure_insert('$A', '$OWNER', $D1, $D1, 'x', null, null)::text" | sed 's/ for function.*//')" "ERR:permission denied"
chk "the server can't call the shared rules directly either" "$(srv "public.zella_closure_insert('$A', '$ADMIN', $D1, $D1, 'x', null, null)::text" | sed 's/ for function.*//')" "ERR:permission denied"

if ! zown_now; then
out=$("${P[@]}" -d "$DB" -c "set default_transaction_isolation = 'repeatable read'" -f "$RB" 2>&1)
case "$out" in *ISOLATION_REQUIRED*) ok "rollback refuses repeatable read";; *) bad "rollback refuses repeatable read (got: ${out:0:160})";; esac
chk "nothing undone at repeatable read" "$(defs)" "$after"
"${P[@]}" -d "$DB" -f "$RB" > /dev/null 2>&1 && ok "rollback runs" || bad "rollback runs"
"${P[@]}" -d "$DB" -f "$RB" > /dev/null 2>&1 && ok "rollback runs twice" || bad "rollback runs twice"
chk "rollback restores every definition exactly" "$(defs)" "$before"

echo "setup_closures: $fails failed"
fi
[ "$fails" = 0 ] || ZCLAIM_STATUS=1
exit $ZCLAIM_STATUS
