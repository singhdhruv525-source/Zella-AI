#!/usr/bin/env bash
# own_now.sh's loc_build refuses the name of a template other tests copy, and its clean up never drops a refused name (CodeAnt on
# #953). A decoy template stands in for the shared one; nothing is built. Isolated server only (QA-1).
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" zownnow_$$ || exit 1
A=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qtAX); D=zlive_icu_decoyown_$$; OWN=zownnow_$$; f=0
trap 'for n in "$D" "$OWN"; do "${A[@]}" -c "drop database if exists $n" > /dev/null 2>&1; done' EXIT
oid() { "${A[@]}" -c "select oid from pg_database where datname = '$1'"; }
say() { if [ "$1" = 0 ]; then echo "PASS $2"; else echo "FAIL $2"; f=1; fi; }
part2() { # name: as a suite's second part that already has a connection from an earlier build
  env -u DB -u ZT_DB bash -c '. "$1/tests/locations/lib.sh"; zown_now() { true; }; P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX)
    . "$1/tests/locations/own_now.sh"; [ "$3" = build ] || { DB=$2; exit 0; }; loc_build "$2"; echo BUILT' _ "$REPO" "$1" "$2" 2>&1; }
for n in "$D" "$OWN"; do "${A[@]}" -c "create database $n" > /dev/null || exit 1; done
was=$(oid "$D"); out=$(part2 "$D" build)
! grep -q BUILT <<< "$out"; say $? "a template's name is refused"
[ -n "$was" ] && [ "$(oid "$D")" = "$was" ]; say $? "the refused template is still there after the clean up"
part2 "$OWN" end > /dev/null; [ -z "$(oid "$OWN")" ]; say $? "the suite's own database is still dropped when it ends"
exit $f
