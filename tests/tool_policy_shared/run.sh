#!/usr/bin/env bash
# sql/zella_tool_policy_shared.sql on an isolated copy of production's schema: the test fails without the file, passes
# with it (applied twice); the rollback (twice) restores production's structure exactly; the file applies again.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=zpr_tool_policy_$$
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
"$REPO/tests/lib/build_live.sh" "$DB"
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
F="$REPO/sql/zella_tool_policy_shared.sql"; RB="$REPO/sql/rollback/zella_tool_policy_shared_rollback.sql"
fp() { "${P[@]}" -f "$REPO/sql/live/fingerprint.sql" | md5sum | cut -c1-32; }
if "${P[@]}" -f "$HERE/test.sql" > /dev/null 2>&1; then echo "FAIL the test passed without the migration"; exit 1; fi
echo "PASS the test fails without the migration"
before=$(fp)
"${P[@]}" -f "$F"; "${P[@]}" -f "$F"
"${P[@]}" -f "$HERE/test.sql"
"$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q
"$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q
[ "$(fp)" = "$before" ] || { echo "FAIL the rollback did not restore production's structure exactly"; exit 1; }
echo "PASS rollback twice restores production's structure exactly"
"${P[@]}" -f "$F"
echo "PASS applies again after the rollback"
# sql/zella_transfer_numbers_us.sql's zella_transfer_destination (built, not applied): patched the same way, and the
# rollback gives it back
md() { "${P[@]}" -c "select md5(pg_get_functiondef('public.zella_transfer_destination(text,text,text,text)'::regprocedure))"; }
"$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q
awk '/^-- at call time a saved transfer/,/^end \$\$;/' "$REPO/sql/zella_transfer_numbers_us.sql" | "${P[@]}" -f - > /dev/null
[ "$(md)" = "9d3e7323b6afb696564d1fbad550ed9d" ] || { echo "FAIL the transfer_numbers_us version is not the expected one"; exit 1; }
"${P[@]}" -f "$F"
[ "$(md)" = "0ea3527d90777272974bb2d83ec7eec6" ] || { echo "FAIL the transfer_numbers_us version was not patched as expected"; exit 1; }
"$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q
[ "$(md)" = "9d3e7323b6afb696564d1fbad550ed9d" ] || { echo "FAIL the rollback did not give the transfer_numbers_us version back"; exit 1; }
echo "PASS patches sql/zella_transfer_numbers_us.sql's transfer destination too, and rolls back to it"
