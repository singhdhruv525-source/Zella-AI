#!/usr/bin/env bash
# Checks zella_require_isolated with psql replaced by a shell function, so no database is contacted. The stub answers
# the guard's one query with STUB_DATA_DIR and records each call; a refusal that happened before the query (bad host or
# port) leaves no call behind, so each case shows which check refused it.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/isolated_guard.sh"
CALLS_FILE=$(mktemp); trap 'rm -f "$CALLS_FILE"' EXIT
psql() { echo call >> "$CALLS_FILE"; printf '%s\n' "$STUB_DATA_DIR"; }   # runs in $(...), so it counts in a file
fails=0
expect() {   # expect <accept|refuse> <calls expected> <label> <host> <port> <db>
  local want=$1 calls=$2 label=$3; shift 3
  : > "$CALLS_FILE"
  if zella_require_isolated "$@" > /dev/null 2>&1; then got=accept; else got=refuse; fi
  CALLS=$(wc -l < "$CALLS_FILE" | tr -d " ")
  if [ "$got" = "$want" ] && [ "$CALLS" = "$calls" ]; then echo "PASS guard: $label"; else echo "FAIL guard: $label (got $got after $CALLS server calls)"; fails=$((fails + 1)); fi
}
OK=/var/lib/postgresql/zella-sec
STUB_DATA_DIR=$OK/data
expect accept 2 "the isolated test cluster is accepted"                         "$OK" 55433 zrel
expect refuse 0 "a host with a space and a second -h is refused before connecting" "$OK -h elsewhere" 55433 zrel
expect refuse 0 "a port that isn't a number is refused before connecting"        "$OK" "55433 -h elsewhere" zrel
expect refuse 0 "a network host is refused before connecting"                    localhost 55433 zrel
expect refuse 0 "a database that isn't a test database is refused"               "$OK" 55433 postgres_prod
ZELLA_ISOLATED_DIR=/var/lib/postgresql STUB_DATA_DIR=/var/lib/postgresql/15/main \
  expect refuse 1 "another cluster is refused, even with the old directory setting widened" "$OK" 55433 zrel
STUB_DATA_DIR='' expect refuse 1 "a connection that isn't over a socket (no data directory returned) is refused" "$OK" 55433 zrel
# the second cluster (PostgreSQL 17): the same rule, one more exact path and nothing near it
OK17=/var/lib/postgresql/zella-sec17; STUB_DATA_DIR=$OK17/data
expect accept 2 "the PostgreSQL 17 test cluster is accepted"                     "$OK17" 55434 zrel
expect refuse 0 "17: a database that isn't a test database is refused"           "$OK17" 55434 postgres
expect refuse 0 "17: a network host is refused before connecting"                localhost 55434 zrel
expect refuse 0 "17: the shared template is refused"                             "$OK17" 55434 zlive
expect refuse 0 "17: so is one with a collation in its name"                     "$OK17" 55434 zlive_icu_und
expect accept 1 "17: unless the caller builds or copies it"                      "$OK17" 55434 zlive template
expect refuse 0 "16: the shared template is refused"                             "$OK" 55433 zlive
for d in /var/lib/postgresql/17/main /var/lib/postgresql/zella-sec17 /var/lib/postgresql/zella-sec17/data2 /var/lib/postgresql/zella-sec18/data /tmp/var/lib/postgresql/zella-sec17/data "$OK17/data $OK/data"; do
  want17=$d want=$d ZELLA_ISOLATED_DIR=$d STUB_DATA_DIR=$d expect refuse 1 "a server keeping its data in $d is refused, whatever the environment says" "$OK17" 55434 zrel
done
STUB_DATA_DIR='' expect refuse 1 "17: a connection that isn't over a socket is refused" "$OK17" 55434 zrel
# a template under any name (its fingerprint is the database's comment) is refused on both servers
psql() { echo call >> "$CALLS_FILE"; if [[ "$*" == *shobj_description* ]]; then echo 0123456789ab; else printf '%s\n' "$STUB_DATA_DIR"; fi; }
STUB_DATA_DIR=$OK/data expect refuse 2 "16: a database marked as a template is refused, whatever its name" "$OK" 55433 zbill_live
STUB_DATA_DIR=$OK17/data expect refuse 2 "17: a database marked as a template is refused, whatever its name" "$OK17" 55434 zbill_live
[ "$fails" = 0 ]
