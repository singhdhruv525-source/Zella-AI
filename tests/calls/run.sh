#!/usr/bin/env bash
# Two contrasting businesses in every industry through the real voice-rules (contrast_matrix.mjs), on an ISOLATED copy of
# production now (tests/lib/build_live.sh), with the function served behind the local Supabase stand-in on free ports
# (tests/lib/local_voice.sh). Never point this at production. UNTIL=<file> runs the same checks on the state before that
# file of sql/MANIFEST: UNTIL=zella_setup_enforcement fails, as it did before setup's choices were enforced.
set -uo pipefail
export ZLIVE_PENDING=${ZLIVE_PENDING-zella_slot_seconds}   # an offered time is never before the notice; pending (tests/slot_seconds)
export ZLIVE_BUSINESSES=1   # a business written as live gets its fallback number first, as a real one (tests/lib/live_businesses.sql)
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433} ZDB=${ZDB:-zcalls_$$}
. "$REPO/tests/lib/isolated_guard.sh"
zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$ZDB" || exit 1
P="psql -X -h $ZPG_HOST -p $ZPG_PORT -U postgres -qtAX -v ON_ERROR_STOP=1"; UNTIL=${UNTIL:-}
trap '$P -d postgres -c "drop database if exists $ZDB with (force)" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$ZDB" ${UNTIL:+--until "$UNTIL"} > /dev/null || { echo "FAIL could not build the copy"; exit 1; }
$P -d "$ZDB" -f "$HERE/industries_28.sql" > /dev/null || { echo "FAIL could not add production's other industries"; exit 1; }
. "$REPO/tests/lib/now_helpers.sh"; zella_launch_industries "$ZDB"
echo "database: $($P -d "$ZDB" -c "select count(*) from industries where is_active") industries"
. "$REPO/tests/lib/local_voice.sh"
zvoice_start "$REPO" "$HERE/out" || { echo "FAIL voice-rules did not start"; exit 1; }
export ZMATRIX_ASSISTANT=${ZMATRIX_ASSISTANT:-1}   # each call fetches its assistant through voice-rules too
node "$HERE/contrast_matrix.mjs"
