#!/usr/bin/env bash
# tests/no_card_details/run.sh never drops or uses a database it didn't make (CodeAnt on #288; conduct 19, QA-1; the
# approach of #739): with DB naming a database that already exists, or with DB_x or DB_d (the names it derives) already
# there, the suite stops before it makes anything, and that database is still there: the same one (its OID) with its
# rows. Isolated server only; this script makes only its own marker databases (run-unique names) and drops only those,
# while they still have the OID it recorded.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
SUITE="$REPO/tests/no_card_details/run.sh"; PRE=zncdbt_$$_$RANDOM
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$PRE" || exit 1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
pass=0; fail=0; ok() { echo "PASS $*"; pass=$((pass + 1)); }; bad() { echo "FAIL $*"; fail=$((fail + 1)); }
export ZELLA_OWN_DBS; ZELLA_OWN_DBS=$(mktemp); zella_install_cleanup_trap   # its marker databases, dropped by OID at exit
dboid() { "${P[@]}" -d postgres -c "select oid from pg_database where datname = '$1'"; }
mk() { zella_own_db_create "$ZPG_HOST" "$ZPG_PORT" "$1" && "${P[@]}" -d "$1" -c "create table keep_me (v text); insert into keep_me values ('mine')" > /dev/null; }
same() { grep -qx "$1 $(dboid "$1")" "$ZELLA_OWN_DBS" && [ "$("${P[@]}" -d "$1" -c "select v from keep_me" 2>&1)" = mine ]; }
# the suite run with ZELLA_OWN_DBS cleared, so it keeps its own list, as a separate run would
suite() { env -u ZELLA_OWN_DBS DB=$1 bash "$SUITE" 2>&1; }

mk "$PRE" || { bad "the marker database $PRE could not be made"; exit 1; }
out=$(suite "$PRE"); rc=$?
[ $rc -ne 0 ] && [[ "$out" == *"$PRE' already exists"* ]] && ! grep -qE '^(PASS|made:)' <<< "$out" && same "$PRE" \
  && ok "DB naming an existing database: refused up front, nothing made or run, the database kept (same OID, its rows)" \
  || bad "existing DB: rc $rc, kept: $(same "$PRE" && echo yes || echo no), $(grep -m2 -E 'REFUSED|FAIL|made:' <<< "$out")"
for sfx in _x _d; do
  N=${PRE}n${sfx#_}; mk "$N$sfx" || { bad "the marker database $N$sfx could not be made"; continue; }
  out=$(suite "$N"); rc=$?
  [ $rc -ne 0 ] && [[ "$out" == *"$N$sfx' already exists"* ]] && same "$N$sfx" && [ -z "$(dboid "$N")" ] && ! grep -qE '^(PASS|made:)' <<< "$out" \
    && ok "DB$sfx already there: refused up front, no database made and nothing run, that database kept (same OID, its rows)" \
    || bad "existing $N$sfx: rc $rc, kept: $(same "$N$sfx" && echo yes || echo no), own DB left: $(dboid "$N"), $(grep -m3 -E '^(PASS|made:)|REFUSED' <<< "$out" | tr '\n' ' ')"
done
echo "$pass passed, $fail failed"; [ "$fail" = 0 ]
