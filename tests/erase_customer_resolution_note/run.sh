#!/usr/bin/env bash
# Covers the post-privacy-retention migration on the isolated production-shaped schema.
set -euo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
. "$REPO/tests/lib/own_state.sh" zella_erase_customer_resolution_note   # applied (sql/MANIFEST): the state just before it, then production now
. "$REPO/tests/lib/now_helpers.sh"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=zpr_erase_note_$$   # one database per run, dropped at the end, so overlapping runs never share one
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
bash "$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"}
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
zella_launch_industries
zown_sql "$REPO/tests/erase_customer_resolution_note/flow.sql"   # production now: the flow alone, nothing applied
# without the migration the flow must fail (QA-3): the note is not scrubbed
if "${P[@]}" -f "$REPO/tests/erase_customer_resolution_note/flow.sql" > /dev/null 2>&1; then
  echo "FAIL the flow passed without the migration"; exit 1
fi
MIG="$REPO/sql/zella_erase_customer_resolution_note.sql"
ROLLBACK="$REPO/sql/rollback/zella_erase_customer_resolution_note_rollback.sql"
snapshot() {
  "${P[@]}" -c "select pg_get_functiondef(oid), proowner, proacl from pg_proc
    where oid = 'public.zella_erase_customer(uuid,uuid)'::regprocedure"
}
before=$(snapshot)
"${P[@]}" -f "$MIG"
"${P[@]}" -f "$MIG"
"${P[@]}" -f "$REPO/tests/erase_customer_resolution_note/flow.sql"
"${P[@]}" -f "$ROLLBACK"
"${P[@]}" -f "$ROLLBACK"
[[ "$(snapshot)" == "$before" ]]
"${P[@]}" -f "$MIG"
echo "PASS erasure scrubs resolution notes, queues Vapi deletion, and supports exact rollback and reapply"
