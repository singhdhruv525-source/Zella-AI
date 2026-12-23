#!/usr/bin/env bash
# No script may drop the template other tests copy, however it is called (CodeAnt on #962): each script whose database name
# can be given from outside is started with the name of a decoy template (zlive_icu_...), as its two parts would be. It must
# leave the decoy alone: refuse before it sets the clean up that drops its database. Isolated server only; nothing is built.
#   tests/lib/template_guard_test.sh [<script> ...]     default: every script under tests/ that takes such a name
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" zguard_$$ || exit 1
A=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qtAX); NAMES="DB ZT_DB ZTEST_DB OPC_DB ZPG_DB ZTI_DB ZTI_LOCK_DB"
if [ $# -gt 0 ]; then S=("$@"); else mapfile -t S < <(cd "$REPO" && grep -rlE '^[^#]*\$\{(DB|ZT_DB|ZTEST_DB|OPC_DB|ZPG_DB|ZTI_DB|ZTI_LOCK_DB):?-' tests --include=*.sh | grep -vE '^tests/lib/' | sort); fi
T=$(mktemp -d); trap 'rm -rf "$T"; for i in 0 1 2 3; do "${A[@]}" -c "drop database if exists zlive_icu_decoy$$_$i" > /dev/null 2>&1; done' EXIT
one() { # worker number, scripts: each script against this worker's own decoy
  local d=zlive_icu_decoy$$_$1 f o n v=(); shift
  for n in $NAMES; do v+=("$n=$d"); done
  "${A[@]}" -c "create database $d" > /dev/null || return 1
  for f in "$@"; do
    o=$("${A[@]}" -c "select oid from pg_database where datname = '$d'")
    # as part 1 of own_state.sh would run it, without its second part
    (cd "$REPO" && env "${v[@]}" BEFORE=1 timeout -k 2 ${GUARD_SECONDS:-5} bash "$f") > /dev/null 2>&1 < /dev/null
    n=$("${A[@]}" -c "select oid from pg_database where datname = '$d'")
    [ -n "$n" ] && [ "$n" = "$o" ] && echo "PASS $f" && continue
    echo "FAIL $f dropped the template it was given"; "${A[@]}" -c "create database $d" > /dev/null 2>&1
  done; }
for w in 0 1 2 3; do l=(); for ((i = w; i < ${#S[@]}; i += 4)); do l+=("${S[i]}"); done; [ ${#l[@]} = 0 ] || one $w "${l[@]}" > "$T/$w" & done; wait
cat "$T"/* | grep FAIL; p=$(cat "$T"/* | grep -c PASS); echo "$p of ${#S[@]} leave the shared template alone"; [ "$p" = "${#S[@]}" ]
