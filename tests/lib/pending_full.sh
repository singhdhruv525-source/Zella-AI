#!/usr/bin/env bash
# Sourced by tests that start from production plus everything still pending: tests/lib/build_full.sh with the channel
# fixture, then the PENDING list of tests/deploy/run_all.sh, Batch 1 and Batch 3, in that order. Needs REPO, ZPG_HOST,
# ZPG_PORT and tests/lib/isolated_guard.sh already checked for the database. Never production (QA-1).
#   zella_build_pending_full <db>    builds <db>; on a problem prints one FAIL line and exits the calling script
zella_build_pending_full() {
  local db=$1 m out pending=() psql_cmd=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
  read -r -a pending <<< "$(sed -n '/^PENDING=(/,/)/p' "$REPO/tests/deploy/run_all.sh" | tr -d '()' | sed 's/^PENDING=//' | tr '\n' ' ')"
  for m in "${pending[@]}"; do [[ "$m" =~ ^zella_[a-z0-9_]+$ ]] || { echo "FAIL unexpected pending entry: $m"; exit 1; }; done
  "$REPO/tests/lib/build_full.sh" "$db" "$REPO/tests/channel/fixture.sql" || exit 1
  for m in "${pending[@]}" zella_batch1_security zella_batch3_pagination; do
    [ -f "$REPO/sql/$m.sql" ] || { echo "FAIL missing migration: $REPO/sql/$m.sql" >&2; exit 1; }
    out=$("${psql_cmd[@]}" -d "$db" -f "$REPO/sql/$m.sql" 2>&1) || { echo "FAIL apply $m: $(echo "$out" | grep -m1 ERROR)"; exit 1; }
  done
}
