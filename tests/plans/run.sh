#!/usr/bin/env bash
# Section 4 languages (sql/zella_plan_languages.sql) on an ISOLATED copy of the production state. WITHOUT_FIX=1 runs without it.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
. "$REPO/tests/lib/own_state.sh" zella_plan_languages   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${DB:-zplans_$$}
P="psql -h $ZPG_HOST -p $ZPG_PORT -U postgres -qtAX -v ON_ERROR_STOP=1"
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
trap '$P -d postgres -c "drop database if exists $DB with (force)" > /dev/null 2>&1' EXIT
APPLIED=(zella_platform_roles_fix zella_booking_buffers zella_channel_review zella_escalation_rules zella_knowledge_live zella_order_lookup_v2 zella_config_migration)
FIX=("$REPO/sql/zella_plan_languages.sql" "$REPO/sql/zella_plan_languages.sql"); [ "${WITHOUT_FIX:-}" = 1 ] && FIX=()
if zown_now; then "$REPO/tests/lib/build_live.sh" $DB > /dev/null || { echo "FAIL build"; exit 1; }; . "$REPO/tests/lib/now_helpers.sh"; zella_launch_industries
else
"$REPO/tests/lib/build_full.sh" $DB $(for m in "${APPLIED[@]}"; do echo "$REPO/sql/$m.sql"; done) "${FIX[@]}" || exit 1
fi
out=$($P -d $DB -v now=$(zown_now && echo 1 || echo 0) -f "$HERE/languages_test.sql" 2>&1); code=$?
echo "$out" | grep -o 'PASS .*'; [ $code -ne 0 ] && { echo "FAIL $(echo "$out" | grep -m3 -E 'ERROR|CONTEXT')"; exit 1; }
echo "ALL PASSED"
