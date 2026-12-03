#!/usr/bin/env bash
# Checks that tests/lib/build_live.sh never drops another test's template when it is asked to build a copy there.
# Isolated test server only (tests/lib/isolated_guard.sh). It makes two empty databases, marks one the way
# build_live.sh marks a template, and drops both at the end. Nothing is rebuilt: the refusal comes before any build.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/isolated_guard.sh"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres)
OTHER=zbltest_other_tpl; MINE=zbltest_my_tpl
for d in $OTHER $MINE; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" $d || exit 1; done
cleanup() { for d in $OTHER $MINE; do "${P[@]}" -c "drop database if exists $d" > /dev/null 2>&1; done; }
trap cleanup EXIT; cleanup
"${P[@]}" -c "create database $OTHER" > /dev/null && "${P[@]}" -c "comment on database $OTHER is '0123456789ab'" > /dev/null || { echo "FAIL setup"; exit 1; }
fails=0
out=$(ZPG_TEMPLATE=$MINE "$REPO/tests/lib/build_live.sh" $OTHER 2>&1); rc=$?
[ $rc -ne 0 ] && echo "$out" | grep -q 'is a template' && [ "$("${P[@]}" -c "select count(*) from pg_database where datname = '$OTHER'")" = 1 ] \
  && [ "$("${P[@]}" -c "select count(*) from pg_database where datname = '$MINE'")" = 0 ] \
  && echo "PASS build_live: a target that is another test's template is refused before anything is built or dropped" \
  || { echo "FAIL build_live: target template not protected (exit $rc: $out)"; fails=$((fails + 1)); }
out=$(ZPG_TEMPLATE=$MINE "$REPO/tests/lib/build_live.sh" $OTHER --until zella_message_gate_no_plan 2>&1); rc=$?
[ $rc -ne 0 ] && echo "$out" | grep -q 'is a template' && [ "$("${P[@]}" -c "select count(*) from pg_database where datname = '$OTHER'")" = 1 ] \
  && echo "PASS build_live --until: a target that is another test's template is refused, not dropped" \
  || { echo "FAIL build_live --until: target template not protected (exit $rc: $out)"; fails=$((fails + 1)); }
[ "$fails" = 0 ]
