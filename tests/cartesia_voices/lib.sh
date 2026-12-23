#!/usr/bin/env bash
# The isolated copy for sql/zella_cartesia_voices.sql (never production, QA-1): production just before that file (it is applied,
# sql/MANIFEST), then production now (tests/lib/own_state.sh). Databases are named zcar_<name>_<process>. Test people only.
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/own_state.sh" zella_cartesia_voices   # the whole suite runs twice, see there
. "$REPO/tests/lib/isolated_guard.sh"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
DBS=""; drop_dbs() { local d; [ -n "${KEEP:-}" ] || for d in $DBS; do "${P[@]}" -d postgres -c "drop database if exists $d with (force)" > /dev/null 2>&1; done; }; trap drop_dbs EXIT
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
fresh_db() {   # fresh_db <name>: sets DB=zcar_<name>_<process> and builds it, before the file or production now
  DB="zcar_$1_$$"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
  DBS="$DBS $DB"
  "$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build $DB"; exit 1; }
  . "$REPO/tests/lib/now_helpers.sh"; zella_launch_industries "$DB"
}
q() { "${P[@]}" -d "$DB" -c "$1"; }
apply() { "${P[@]}" -d "$DB" -f "$1" 2>&1; }
# as_user <uuid> <aal> <sql>: runs <sql> as the signed in role with that person's claims, prints NOTICE R=<value>
as_user() {
  q "do \$\$ begin perform set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated', 'aal', '$2')::text, true);
    set local role authenticated; begin $3 exception when others then raise notice 'R=ERR:%', sqlerrm; end; reset role; end \$\$" 2>&1 | sed -n 's/.*R=//p' | head -1
}
finish() { echo; [ $fails -eq 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }; }
