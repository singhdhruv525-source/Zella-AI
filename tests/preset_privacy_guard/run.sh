#!/usr/bin/env bash
# sql/zella_preset_privacy_guard.sql on an isolated copy of production's schema: the test fails without the file,
# passes with it (applied twice), the rollback (twice) removes it exactly, and it applies again. Never production.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=zpr_preset_privacy_guard
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
"$REPO/tests/lib/build_live.sh" "$DB"
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
fp() { "${P[@]}" -c "select coalesce(md5(string_agg(pg_get_triggerdef(oid), '|')), 'none') from pg_trigger where tgrelid = 'public.industry_crm_presets'::regclass and not tgisinternal"; }
if "${P[@]}" -f "$HERE/test.sql" > /dev/null 2>&1; then echo "FAIL the test passed without the migration"; exit 1; fi
before=$(fp)
"${P[@]}" -f "$REPO/sql/zella_preset_privacy_guard.sql"; "${P[@]}" -f "$REPO/sql/zella_preset_privacy_guard.sql"
"${P[@]}" -f "$HERE/test.sql"
"${P[@]}" -f "$REPO/sql/rollback/zella_preset_privacy_guard_rollback.sql"; "${P[@]}" -f "$REPO/sql/rollback/zella_preset_privacy_guard_rollback.sql"
[ "$(fp)" = "$before" ] && [ "$("${P[@]}" -c "select to_regprocedure('public.zella_preset_privacy_guard_trg()') is null")" = t ] || { echo "FAIL rollback left something"; exit 1; }
"${P[@]}" -f "$REPO/sql/zella_preset_privacy_guard.sql"
echo "PASS fails without the file; applies twice; rollback twice is exact; applies again"
