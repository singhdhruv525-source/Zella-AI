#!/usr/bin/env bash
# Rehearse the voice tool policy migration and exact rollback on an isolated manifest build.
set -euo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
. "$REPO/tests/lib/zpsql.sh"
DB=zvoice_tool_policy
"$REPO/tests/lib/build_live.sh" "$DB"
zella_require_dbs "$DB"
P=(psql -X -qAt -v ON_ERROR_STOP=1 -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB")
migration="$REPO/sql/zella_voice_tool_policy.sql"
rollback="$REPO/sql/rollback/zella_voice_tool_policy_rollback.sql"
snapshot() {
  "${P[@]}" -c "select pg_get_functiondef(oid), proowner, proacl from pg_proc where oid = 'public.zella_ai_voice(text,uuid,text,jsonb)'::regprocedure"
}

before=$(snapshot)
"${P[@]}" -f "$migration" -f "$migration"
after=$(snapshot)
[[ "$before" != "$after" ]]
"${P[@]}" -f "$REPO/tests/voice_tool_policy/policy.sql"
"${P[@]}" -f "$rollback" -f "$rollback"
[[ $(snapshot) == "$before" ]]
"${P[@]}" -f "$migration"
[[ $(snapshot) == "$after" ]]
echo "PASS migration and rollback are idempotent; rollback restores the definition, owner and grants"
