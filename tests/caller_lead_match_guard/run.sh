#!/usr/bin/env bash
# Exercise the voice server's gateway on the isolated production schema fixture.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=zcaller_match_$$
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
"$REPO/tests/lib/build_live.sh" "$DB" --until zella_caller_lead_match_guard
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" >/dev/null' EXIT
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
F="$REPO/sql/zella_caller_lead_match_guard.sql"; RB="$REPO/sql/rollback/zella_caller_lead_match_guard_rollback.sql"
fp() { "${P[@]}" -f "$REPO/sql/live/fingerprint.sql" | md5sum; }
before=$(fp)
"${P[@]}" -f "$F"
"${P[@]}" -f "$F"
"${P[@]}" -f "$HERE/test.sql"
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q; }
rollback
rollback
[[ "$(fp)" == "$before" ]]
"${P[@]}" -f "$F"
echo "PASS repeated apply, exact rollback twice, and reapply"
