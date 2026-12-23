#!/usr/bin/env bash
# A build that fails says why, whatever psql printed (23 Dec 2026: "build_live: <file> failed:" and nothing, when the server was out of shared
# memory and psql said FATAL). A shell function stands in for psql: it passes everything to the real one, but fails the one call named by
# STUB_AT with STUB_SAYS. Isolated server only (tests/lib/isolated_guard.sh); it makes one database under its own name and drops it.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=zblerr_$$; . "$HERE/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
trap 'command psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
psql() {
  if [ -n "${STUB_AT:-}" ] && [[ "$*" == *"$STUB_AT"* ]]; then [ -z "$STUB_SAYS" ] || printf '%s\n' "$STUB_SAYS" >&2; return 2; fi
  command psql "$@"; }
export -f psql
files() { sed -e 's/#.*//' -e 's/[[:space:]]//g' "$REPO/sql/MANIFEST" | grep .; }
FIRST=$(files | sed -n 1p); SECOND=$(files | sed -n 2p)
fails=0
says() { # what, the call that fails, what psql prints, the line wanted
  local out; out=$(STUB_AT=$2 STUB_SAYS=$3 "$HERE/build_live.sh" "$DB" --until "$SECOND" 2>&1) && { echo "FAIL $1: the build passed"; fails=$((fails + 1)); return; }
  if grep -qxF -- "$4" <<< "$out"; then echo "PASS $1"; else echo "FAIL $1: $(tail -2 <<< "$out")"; fails=$((fails + 1)); fi; }
OOM='psql: error: connection to server on socket "x" failed: FATAL:  out of shared memory
HINT:  You might need to increase max_locks_per_transaction.'
NAMED='out of shared memory (too many locks on this server at once; max_locks_per_transaction, tests/README.md): psql: error: connection to server on socket "x" failed: FATAL:  out of shared memory'
says "a file, out of shared memory: named, with the setting"  "/sql/$FIRST.sql" "$OOM" "build_live: $FIRST failed: $NAMED"
says "a file, an ordinary error: the server's line, not a notice before it" "/sql/$FIRST.sql" $'NOTICE:  skipping\npsql:x.sql:3: ERROR:  VERSION_MISMATCH: x\nHINT:  y' "build_live: $FIRST failed: psql:x.sql:3: ERROR:  VERSION_MISMATCH: x"
says "a file, the session ended by someone else" "/sql/$FIRST.sql" 'psql:x.sql:1: FATAL:  terminating connection due to administrator command' "build_live: $FIRST failed: psql:x.sql:1: FATAL:  terminating connection due to administrator command"
says "a file, words of no known kind: the last line" "/sql/$FIRST.sql" $'one\ntwo\n' "build_live: $FIRST failed: two"
says "a file, nothing printed: that is said, with the exit code" "/sql/$FIRST.sql" "" "build_live: $FIRST failed: it printed nothing (exit 2)"
says "the baseline's restore, out of shared memory" "create database \"$DB\"" "$OOM" "build_live: restore failed: $NAMED"
[ "$fails" = 0 ]
