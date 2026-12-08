#!/usr/bin/env bash
# A template passed in ZPG_TEMPLATE that already exists is used, never rebuilt or dropped (CodeAnt nitpick on #292):
# tests/lib/build_live.sh drops and rebuilds a template whose build fingerprint (its comment) no longer matches the
# inputs, so tests/emergency_callback_late_failure/run.sh refuses a passed-in template that is stale, before any build,
# and leaves it exactly as it was. Isolated server only (QA-1). Made-up names, unique to this run; it drops only
# databases under those names.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
ZSFX="$$_$RANDOM"; DB=zt292st_$ZSFX; TPL=zt292st_tpl_$ZSFX
. "$REPO/tests/lib/isolated_guard.sh"
for n in "$DB" "$TPL"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1; done
PQ=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres)
dboid() { "${PQ[@]}" -c "select oid from pg_database where datname = '$1'"; }
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
for n in "$DB" "${DB}_w" "${DB}_c" "$TPL"; do [ -z "$(dboid "$n")" ] || { echo "REFUSED: $n already exists"; exit 1; }; done
cleanup() { local n; for n in "$DB" "${DB}_w" "${DB}_c" "$TPL"; do
    [ -n "$(dboid "$n")" ] || continue
    "${PQ[@]}" -c "comment on database \"$n\" is null" -c "alter database \"$n\" is_template false" -c "drop database \"$n\" with (force)" > /dev/null || echo "cleanup: could not drop $n" >&2
  done; }
trap cleanup EXIT
# a template from an older build: the right shape of fingerprint (12 hex), not the current inputs'
"${PQ[@]}" -c "create database \"$TPL\"" -c "comment on database \"$TPL\" is '000000000000'" > /dev/null || { echo "FAIL could not make $TPL"; exit 1; }
TOID=$(dboid "$TPL")
out=$(ZTEST_DB=$DB ZPG_TEMPLATE=$TPL timeout 600 bash "$REPO/tests/emergency_callback_late_failure/run.sh" 2>&1); rc=$?
[ $rc != 0 ] && [[ "$out" == *"REFUSED: the template $TPL is stale"* ]] && ok "a stale passed-in template: the suite refuses" || bad "stale template (rc $rc): $(echo "$out" | head -3)"
[ "$(dboid "$TPL")" = "$TOID" ] && [ "$("${PQ[@]}" -c "select shobj_description(oid, 'pg_database') from pg_database where datname = '$TPL'")" = 000000000000 ] \
  && [ -z "$(dboid "$DB")$(dboid "${DB}_w")" ] && ok "and leaves it exactly as it was (same OID, same fingerprint), making nothing" || bad "the template is $(dboid "$TPL") (was $TOID)"
echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
