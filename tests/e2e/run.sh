#!/usr/bin/env bash
# Before-and-after scenarios (a CRM change, then the next call) through the real voice-rules, on an ISOLATED copy of
# production now (tests/lib/build_live.sh), with the function served behind the local Supabase stand-in on free ports
# (tests/lib/local_voice.sh). Never point this at production. UNTIL=<file> runs the same scenarios on the state before
# that file of sql/MANIFEST.
set -uo pipefail
export ZLIVE_BUSINESSES=1   # a business written as live gets its fallback number first, as a real one (tests/lib/live_businesses.sql)
export ZLIVE_PENDING="${ZLIVE_PENDING-zella_siva_transfer_number}"   # scenario 6 publishes a number held in transfer_to.phone, refused since sql/zella_siva_page.sql (found 25 Dec 2026); empty: production as it is
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433} ZDB=${ZDB:-ze2e_$$}
. "$REPO/tests/lib/isolated_guard.sh"
zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$ZDB" || exit 1
P="psql -X -h $ZPG_HOST -p $ZPG_PORT -U postgres -qtAX -v ON_ERROR_STOP=1"; UNTIL=${UNTIL:-}
trap '$P -d postgres -c "drop database if exists $ZDB with (force)" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$ZDB" ${UNTIL:+--until "$UNTIL"} > /dev/null || { echo "FAIL could not build the copy"; exit 1; }
. "$REPO/tests/lib/now_helpers.sh"; zella_launch_industries "$ZDB"
. "$REPO/tests/lib/local_voice.sh"
zvoice_start "$REPO" "$HERE/out" || { echo "FAIL voice-rules did not start"; exit 1; }
node "$HERE/scenarios.mjs"
