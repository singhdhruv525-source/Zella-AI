#!/usr/bin/env bash
# Zella Voice: applies, to an ISOLATED database that already holds production's state (tests/lib/build_live.sh), every
# pending migration that comes before sql/<name>.sql in the deploy order (scripts/deploy_order.mjs, the files of
# docs/admin/deploy-order.d/; skipped files are left out, as a deploy leaves them). The state a pending file really
# meets when it is deployed, for that file's own suite. Never production (QA-1): the database must be one a test made.
#   tests/lib/pending_until.sh <db> <name>     <name> without .sql; exit 1 (and the error) when an earlier file fails
#   tests/lib/pending_until.sh <db> --all      every pending file (the state after the whole queue)
#   tests/lib/pending_until.sh <db> <name> <from>   only those from sql/<from>.sql on (the earlier ones already applied:
#                                              a pending file is not always safe to run again once a later one changed
#                                              what it made)
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
DB=${1:?database}; UNTIL=${2:?name or --all}; FROM=${3:-}
ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec}; ZPG_PORT=${ZPG_PORT:-55433}
# the isolated test server and a test database only, checked before anything is applied (QA-1; CodeAnt on #838)
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtA -v ON_ERROR_STOP=1 -d "$DB")
found=0; started=0; [ -z "$FROM" ] && started=1
while read -r name rest; do
  [ -z "$name" ] && continue
  if [ "$name" = "$UNTIL" ]; then found=1; break; fi
  [ "$name" = "$FROM" ] && started=1
  [ $started = 1 ] || continue
  case "$rest" in skip:*) continue;; esac
  out=$("${P[@]}" -f "$REPO/sql/$name.sql" 2>&1 >/dev/null) || { echo "pending_until: sql/$name.sql failed: $(echo "$out" | grep -m1 ERROR)" >&2; exit 1; }
done < <(node "$REPO/scripts/deploy_order.mjs")
[ "$UNTIL" = --all ] || [ $found = 1 ] || { echo "pending_until: sql/$UNTIL.sql is not pending (not in the deploy order)" >&2; exit 1; }
[ -z "$FROM" ] || [ $started = 1 ] || { echo "pending_until: sql/$FROM.sql does not come before sql/$UNTIL.sql in the deploy order" >&2; exit 1; }
exit 0
