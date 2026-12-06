#!/usr/bin/env bash
# Proves the repository rebuilds production's database: builds sql/baseline plus sql/MANIFEST on an ISOLATED Postgres
# (tests/lib/build_live.sh) and compares its fingerprint (sql/live/fingerprint.sql) with production's, captured read
# only in sql/live/production.fingerprint. Exits 1 and names the differing groups when they disagree. On a difference,
# run sql/live/fingerprint.sql's items for those groups read only on production to see which items differ.
#   tests/lib/live_check.sh            Never point this at production.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# the guard in this process too: it clears libpq settings (PGHOSTADDR and others) for this script's own psql calls
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" zlive || exit 1
ZPG_BUILD_TEMPLATE=1 "$REPO/tests/lib/build_live.sh" zlive || { echo "FAIL the manifest does not build"; exit 1; }
mine=$(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d zlive -f "$REPO/sql/live/fingerprint.sql" \
  | awk -F'|' '{print $1 " " substr($2, 1, 8)}') || { echo "FAIL fingerprint query"; exit 1; }
want=$(grep -v '^#' "$REPO/sql/live/production.fingerprint")
differ=$(diff <(echo "$want") <(echo "$mine") | sed -n 's/^< \(..\) .*/\1/p' | tr '\n' ' ')
items=$(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d zlive -f "$REPO/sql/live/fingerprint.sql" | awk -F'|' '{s += $3} END {print s}')
if [ -z "$differ" ] && [ "$(echo "$mine" | wc -l)" = 256 ]; then
  echo "PASS the repository rebuilds production: 256 of 256 groups, $items items"
else
  echo "FAIL these groups differ from production: ${differ:-group count}"; exit 1
fi
