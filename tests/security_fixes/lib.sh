#!/usr/bin/env bash
# Shared by the security fix suites: each one makes its own isolated database (never production) named
# zsec_fix_<suite>_<process>. Every one of these files is applied (sql/MANIFEST), so each suite runs twice
# (tests/lib/own_state.sh): on production's structure just before its own file, then on production now with nothing
# applied, where only its "after" checks run (wrap the rest in: if ! zown_now; then ... fi). Test people only.
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/isolated_guard.sh"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
fresh_db() {   # fresh_db <name> <file without .sql>: sets DB and builds it as production was just before that file, then as production is now
  . "$REPO/tests/lib/own_state.sh" "$2"
  DB="zsec_fix_$1_$$"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
  grep -qxF -- "$2" <<< "$(sed -e 's/#.*//' -e 's/[[:space:]]//g' "$REPO/sql/MANIFEST")" || { echo "FAIL sql/$2.sql is not in sql/MANIFEST: there is no state before it"; exit 1; }
  SF_MADE="${SF_MADE:-} $DB"
  trap '[ -n "${KEEP:-}" ] || for d in $SF_MADE; do "${P[@]}" -d postgres -c "drop database if exists $d with (force)" > /dev/null 2>&1; done' EXIT
  "$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build ${zown_until:+before }$2"; exit 1; }
  if zown_now; then . "$REPO/tests/lib/now_helpers.sh"; zella_launch_industries; fi   # today a business needs a launched industry
}
# the email addresses of test people, verified as the sign-in provider records it: an admin's must be
# (zella_platform_admin_email_check); a confirmed date alone is not proof
verified() { q "insert into auth.identities (user_id, provider, email, identity_data) select u.id, 'email', u.email, jsonb_build_object('sub', u.id, 'email', u.email, 'email_verified', true)
   from auth.users u where u.email like '$1' and not exists (select 1 from auth.identities i where i.user_id = u.id)" > /dev/null; }
q() { "${P[@]}" -d "$DB" -c "$1"; }
apply() { "${P[@]}" -d "$DB" -f "$1" 2>&1; }
# as_user <uuid> <aal> <sql>: runs <sql> as the signed in role with that person's claims, prints NOTICE R=<value>
as_user() {
  q "do \$\$ begin perform set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated', 'aal', '$2')::text, true);
    set local role authenticated; begin $3 exception when others then raise notice 'R=ERR:%', sqlerrm; end; reset role; end \$\$" 2>&1 | sed -n 's/.*R=//p' | head -1
}
finish() { [ -n "${KEEP:-}" ] || "${P[@]}" -d postgres -c "drop database if exists $DB" > /dev/null; echo; [ $fails -eq 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }; }
