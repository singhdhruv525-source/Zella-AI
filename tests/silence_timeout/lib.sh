#!/usr/bin/env bash
# The isolated copy for sql/zella_silence_timeout.sql (never production, QA-1): production just before that file (it is applied,
# sql/MANIFEST), then production now (tests/lib/own_state.sh). Databases are named zsil_<name>_<process>. Test people only.
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/own_state.sh" zella_silence_timeout   # the whole suite runs twice, see there
. "$REPO/tests/lib/isolated_guard.sh"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
DBS=""; drop_dbs() { local d; [ -n "${KEEP:-}" ] || for d in $DBS; do "${P[@]}" -d postgres -c "drop database if exists $d with (force)" > /dev/null 2>&1; done; }; trap drop_dbs EXIT
fails=0; skips=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }; skip() { echo "SKIP $*"; skips=$((skips + 1)); }
fresh_db() {   # fresh_db <name>: sets DB=zsil_<name>_<process> and builds it, before the file or production now
  DB="zsil_$1_$$"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
  DBS="$DBS $DB"
  "$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build $DB"; exit 1; }
  . "$REPO/tests/lib/now_helpers.sh"; zella_launch_industries "$DB"
}
q() { "${P[@]}" -d "$DB" -c "$1"; }
apply() { "${P[@]}" -d "$DB" -f "$1" 2>&1; }
finish() {
  echo; [ $skips -eq 0 ] || echo "$skips skipped"
  [ $fails -eq 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
}
