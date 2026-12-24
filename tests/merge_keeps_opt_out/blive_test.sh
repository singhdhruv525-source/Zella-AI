#!/usr/bin/env bash
# Two runs given the same ZTEST_DB (tests/merge_keeps_opt_out/run.sh and tests/consent_tie_opt_out/run.sh; CodeAnt on
# #728, thread 4835255493, and the CodeAnt-prep review): each suite claims its database, its template and every name it
# derives from ZTEST_DB with a session advisory lock for the whole run (#740's shared
# tests/lib/name_claim.sh), before it builds anything. While another session holds the claim on ZTEST_DB, on one of
# the derived names or on the template, the suite is refused at once and makes nothing; a derived name or ZTEST_DB that
# already exists is refused too and left as it is (the same OID). It used to take each name with create database,
# one name at a time, with no claim held for the run.
# Isolated server only (QA-1). Every name is unique to this run; the suites build nothing here (each case is refused
# before its first build); this script drops only the marker databases it made, by their OIDs.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/isolated_guard.sh"
PQ=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres)
pass=0; fail=0; ok() { echo "PASS $*"; pass=$((pass + 1)); }; bad() { echo "FAIL $*"; fail=$((fail + 1)); }
R=$(printf '%s' "$$:$RANDOM:$(date +%s%N)" | md5sum | cut -c1-8); N=zbl_$R; TPL=zbl_t_$R
zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$N" || exit 1
dboid() { "${PQ[@]}" -c "select oid from pg_database where datname = '$1'"; }   # fails when the lookup failed
# every name a case could make: none may exist before this script starts
ALL=("$N" "$TPL"); for sfx in _snd _mcm _cw _ec _er _cc _lt _cm _fl _prod _ord _lk; do ALL+=("$N$sfx"); done
for n in "${ALL[@]}"; do o=$(dboid "$n") || { echo "REFUSED: could not check $n"; exit 1; }; [ -z "$o" ] || { echo "REFUSED: $n already exists"; exit 1; }; done
declare -A MARK=()
cleanup() { local n o rc=$?
  kill "${HOLD_PID:-}" 2> /dev/null
  for n in "${!MARK[@]}"; do
    o=$(dboid "$n") || { echo "FAIL cleanup: $n could not be checked"; rc=1; continue; }
    [ -z "$o" ] && continue
    dropmark "$n" || { echo "FAIL cleanup: $n (OID $o, made ${MARK[$n]}) was not dropped; drop it by this exact name if it is this run's"; rc=1; }
  done
  exit $rc; }
trap cleanup EXIT
mark() { "${PQ[@]}" -c "create database \"$1\"" > /dev/null && MARK[$1]=$(dboid "$1"); }
dropmark() { local o; o=$(dboid "$1") && [ -n "$o" ] && [ "$o" = "${MARK[$1]:-}" ] || return 1   # only the very marker made
  "${PQ[@]}" -c "drop database \"$1\" with (force)" > /dev/null 2>&1 && o=$(dboid "$1") && [ -z "$o" ] && unset "MARK[$1]"; }
nothing_made() { local n; for n in "${ALL[@]}"; do [ -n "${MARK[$n]:-}" ] && continue; [ -z "$(dboid "$n")" ] || return 1; done; }
# another run's claim: a session of its own that holds the advisory lock on the given name
coproc HOLD { exec "${PQ[@]}"; }
hold() { local got=""; echo "select pg_advisory_unlock_all(); select pg_try_advisory_lock(hashtextextended('zella_test_db:' || '$1', 0));" >&"${HOLD[1]}"
  read -r -t 10 got <&"${HOLD[0]}"; read -r -t 10 got <&"${HOLD[0]}"; [ "$got" = t ]; }
release() { local got=""; echo "select pg_advisory_unlock_all(); select 'x';" >&"${HOLD[1]}"; read -r -t 10 got <&"${HOLD[0]}"; read -r -t 10 got <&"${HOLD[0]}"; }
# (one base, so one run of the suite: without ZBASE it goes on to its next part, under other names)
run() { out=$(ZBASE=past ZTEST_DB=$N ZPG_TEMPLATE=$TPL timeout 300 bash "$REPO/$1" 2>&1); rc=$?; }

for s in tests/merge_keeps_opt_out/run.sh tests/consent_tie_opt_out/run.sh; do
  for n in "$N" "${N}_cw" "$TPL"; do
    hold "$n" || { bad "could not hold the claim on $n"; continue; }
    run "$s"
    [ $rc != 0 ] && [[ "$out" == *"REFUSED: another run is using the name $n"* ]] && ! grep -q '^PASS' <<< "$out" && nothing_made \
      && ok "$s: with another run's claim on $n, it is refused before it builds anything, and makes nothing" \
      || bad "$s: claim held on $n: rc $rc, made nothing: $(nothing_made && echo yes || echo no): $(grep -m2 -E 'REFUSED|PASS|FAIL' <<< "$out")"
    release
  done
  for n in "${N}_cw" "$N"; do
    mark "$n" || { bad "could not make the marker $n"; continue; }
    run "$s"
    [ $rc != 0 ] && [[ "$out" == *"database $n already exists"* ]] && ! grep -q '^PASS' <<< "$out" && [ "$(dboid "$n")" = "${MARK[$n]}" ] && nothing_made \
      && ok "$s: $n already there: refused before it builds anything; that database kept (same OID)" \
      || bad "$s: existing $n: rc $rc, OID $(dboid "$n") (made ${MARK[$n]}): $(grep -m2 -E 'REFUSED|PASS|FAIL' <<< "$out")"
    dropmark "$n" || bad "could not drop the marker $n"
  done
done
echo "$pass passed, $fail failed"; [ "$fail" = 0 ]
