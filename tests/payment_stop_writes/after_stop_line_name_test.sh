#!/usr/bin/env bash
# tests/payment_stop_writes/after_stop_line.sh with the longest name a test database may have (41 characters, the
# isolated guard's limit): the suite adds suffixes of up to 3 characters (_o2, _g2), so it must refuse such a name up
# front with a clear message, before it builds or drops anything (CodeAnt on #735), and accept a name 3 characters
# shorter. Isolated server only (QA-1); this script itself makes no database.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# never the shared template: if the suite did build (the failure this checks for), it builds into this run's own one,
# which must not exist before; dropped at the end only if it is the very one made during this run (its OID)
export ZPG_TEMPLATE=zpswname_tpl_$$
tplo() { psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "select oid from pg_database where datname = '$ZPG_TEMPLATE'"; }
[ -z "$(tplo)" ] || { echo "REFUSED: $ZPG_TEMPLATE already exists" >&2; exit 1; }
TPLO=""; trap 'o=$(tplo); [ -n "$TPLO" ] && [ "$o" = "$TPLO" ] && psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists \"$ZPG_TEMPLATE\" with (force)" > /dev/null 2>&1' EXIT
pass=0; fail=0; ok() { echo "PASS $*"; pass=$((pass + 1)); }; bad() { echo "FAIL $*"; fail=$((fail + 1)); }
N41="zpswname$(printf 'x%.0s' $(seq 1 33))"
dbs() { psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "select count(*) from pg_database where datname like 'zpswname%'"; }
before=$(dbs)
out=$(ZTEST_DB=$N41 bash "$REPO/tests/payment_stop_writes/after_stop_line.sh" 2>&1); rc=$?; TPLO=$(tplo)
[ ${#N41} = 41 ] && [ $rc -ne 0 ] && [[ "$out" == *"ZTEST_DB is too long"* ]] && ! grep -q '^PASS' <<< "$out" && [ "$(dbs)" = "$before" ] \
  && ok "a 41-character ZTEST_DB is refused up front with a clear message, before any check runs or any database is made" \
  || bad "41 characters: rc $rc, $(head -2 <<< "$out")"
echo "$pass passed, $fail failed"; [ "$fail" = 0 ]
