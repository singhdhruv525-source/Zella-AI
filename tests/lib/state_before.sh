#!/usr/bin/env bash
# Zella Voice: makes an ISOLATED test database the state sql/<name>.sql meets when it is applied, for that file's own
# suite, whether the file is still pending or already applied. Never production (QA-1).
#   applied (in sql/MANIFEST): production as it stood just before it (tests/lib/build_live.sh <db> --until <name>,
#     built afresh), so its suite keeps testing it after it is recorded as applied
#     It is built from the repository's files, so it holds what they say, not a slip that exists only in production:
#     sql/zella_business_clock.sql's copying slip in zella_admin_scheduler_health (15 Dec 2026) is not rebuilt, so the
#     copy has the tested version. A suite that needs production's slipped state makes it itself and proves its md5
#     against production's (tests/scheduler_health_fix/run.sh). Production's own text where it differs from the files is
#     in sql/live/production_text.sql, for the build of production now.
#   pending: the database must already hold production now (tests/lib/build_live.sh); every pending file before it in
#     the deploy order is applied (tests/lib/pending_until.sh)
#   tests/lib/state_before.sh <db> <name>     <name> without .sql
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
DB=${1:?database}; NAME=${2:?name}
ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec}; ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
[[ "$NAME" =~ ^[A-Za-z0-9_]+$ ]] && [ -f "$REPO/sql/$NAME.sql" ] || { echo "state_before: sql/$NAME.sql does not exist" >&2; exit 1; }
if sed -e 's/#.*//' -e 's/[[:space:]]//g' "$REPO/sql/MANIFEST" | grep -xF -- "$NAME" > /dev/null; then   # never grep -q: it stops reading early, and with pipefail a name that IS there read as missing at random
  exec "$REPO/tests/lib/build_live.sh" "$DB" --until "$NAME"
fi
exec "$REPO/tests/lib/pending_until.sh" "$DB" "$NAME"
