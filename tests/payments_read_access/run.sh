#!/usr/bin/env bash
# Exercise the payments migration against the isolated production schema (synthetic rows only).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
DB=zpayments_read_access
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/isolated_guard.sh"
zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
"$REPO/tests/lib/build_live.sh" "$DB"
psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -v ON_ERROR_STOP=1 -q -f "$HERE/test.sql"
