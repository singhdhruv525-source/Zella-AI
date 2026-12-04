#!/usr/bin/env bash
# sql/zella_legal_hold_deletions.sql on an isolated copy of production's schema: the test fails without the file and
# passes with it (applied twice); the rollback refuses while a deletion is cancelled, then (twice) restores everything
# exactly; the file applies again. Never production.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=zpr_legal_hold_del_$$
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
"$REPO/tests/lib/build_live.sh" "$DB"
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
F="$REPO/sql/zella_legal_hold_deletions.sql"; RB="$REPO/sql/rollback/zella_legal_hold_deletions_rollback.sql"
fp() { "${P[@]}" -f "$REPO/sql/live/fingerprint.sql" | md5sum | cut -c1-32; }
if "${P[@]}" -f "$HERE/test.sql" > /dev/null 2>&1; then echo "FAIL the test passed without the migration"; exit 1; fi
echo "PASS the test fails without the migration"
before=$(fp)
"${P[@]}" -f "$F"; "${P[@]}" -f "$F"
"${P[@]}" -f "$HERE/test.sql"
# a cancelled deletion blocks the rollback, and nothing changes
"${P[@]}" -c "insert into public.provider_deletions (provider, object_kind, external_id, reason, status) values ('vapi', 'call', 'zt-kept', 'retention', 'cancelled')"
applied=$(fp)
out=$("${P[@]}" -f "$RB" 2>&1) && { echo "FAIL the rollback ran with a cancelled deletion"; exit 1; }
[[ "$out" == *ROLLBACK_BLOCKED* ]] && [ "$(fp)" = "$applied" ] || { echo "FAIL rollback guard: $out"; exit 1; }
echo "PASS the rollback refuses while a deletion is cancelled, changing nothing"
"${P[@]}" -c "delete from public.provider_deletions where external_id = 'zt-kept'"
"$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q
"$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q
[ "$(fp)" = "$before" ] && [ "$("${P[@]}" -c "select count(*) from public.zella_function_archive where migration = 'zella_legal_hold_deletions'")" = 0 ] \
  || { echo "FAIL the rollback did not restore production's structure exactly"; exit 1; }
echo "PASS rollback twice restores production's structure exactly"
"${P[@]}" -f "$F"
echo "PASS applies again after the rollback"
