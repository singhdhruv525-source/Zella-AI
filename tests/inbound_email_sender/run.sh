#!/usr/bin/env bash
# Verify sender parsing and exact rollback on an isolated copy of the manifest.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zinbound_email_sender}
. "$REPO/tests/lib/isolated_guard.sh"
zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
bash "$REPO/tests/lib/build_live.sh" "$DB" --until zella_inbound_email_sender
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1 -v ON_ERROR_ROLLBACK=off)
FN="public.zella_receive_inbound_email(text,jsonb)"
SNAP="select pg_get_functiondef(oid), proacl from pg_proc where oid = '$FN'::regprocedure"
before=$("${P[@]}" -c "$SNAP")
MIGRATION="$REPO/sql/zella_inbound_email_sender.sql"
ROLLBACK="$REPO/sql/rollback/zella_inbound_email_sender_rollback.sql"
"${P[@]}" -c "alter function $FN stable"
drift=$("${P[@]}" -c "$SNAP")
if out=$("${P[@]}" -f "$MIGRATION" 2>&1) || [[ "$out" != *VERSION_MISMATCH* || "$("${P[@]}" -c "$SNAP")" != "$drift" ]]; then
  echo "FAIL: migration did not refuse drift"; exit 1
fi
"${P[@]}" -c "alter function $FN volatile"
"${P[@]}" -f "$MIGRATION" -f "$MIGRATION" -f "$HERE/check.sql"
[[ $("${P[@]}" -c "select has_function_privilege('service_role', '$FN', 'execute')
  and not has_function_privilege('anon', '$FN', 'execute')
  and not has_function_privilege('authenticated', '$FN', 'execute')") == t ]]
"${P[@]}" -f "$ROLLBACK" -f "$ROLLBACK"
[[ "$("${P[@]}" -c "$SNAP")" == "$before" ]]
"${P[@]}" -f "$MIGRATION"
echo 'PASS: sender parsing, consent, grants, drift guard, repeat apply and exact rollback'
