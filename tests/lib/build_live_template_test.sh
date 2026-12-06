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
cleanup() { for d in $OTHER $MINE zbltest_copy zbltest_unused zbltest_own zbltest_theirs zbltest_flagonly; do   # this test's own databases; a template one is unflagged first
  [ -n "$("${P[@]}" -c "select 1 from pg_database where datname = '$d'")" ] && "${P[@]}" -c "alter database $d is_template false" > /dev/null 2>&1
  "${P[@]}" -c "drop database if exists $d" > /dev/null 2>&1; done; }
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
# a template being rebuilt is not stamped until the end: build_live holds a lock on every database it builds or drops
# (a file per name in ZPG_LOCK_DIR), so a second run aimed at it waits and then sees the stamp. Here a stand-in build
# holds that lock, and stamps the database 2 seconds in.
LOCKS=$(mktemp -d); export ZPG_LOCK_DIR=$LOCKS
"${P[@]}" -c "comment on database $OTHER is null" > /dev/null
( flock 9; sleep 2; "${P[@]}" -c "comment on database $OTHER is '0123456789ab'" > /dev/null ) 9> "$LOCKS/$OTHER.lock" &
bg=$!; sleep 0.5
out=$(ZPG_TEMPLATE=$MINE "$REPO/tests/lib/build_live.sh" $OTHER 2>&1); rc=$?; wait $bg
[ $rc -ne 0 ] && echo "$out" | grep -q 'is a template' && [ "$("${P[@]}" -c "select count(*) from pg_database where datname = '$OTHER'")" = 1 ] \
  && echo "PASS build_live: a target whose template build is still in progress is waited for, then refused, not dropped" \
  || { echo "FAIL build_live: in-progress template not protected (exit $rc: $out)"; fails=$((fails + 1)); }
rm -rf "$LOCKS"
# its own template as the target (CodeAnt on #288): refused before anything is built or dropped, unless the caller says
# building the template is the point (ZPG_BUILD_TEMPLATE=1); then it goes on to its next check (here a --until name that
# does not exist, so nothing is built either way)
out=$(ZPG_TEMPLATE=$MINE "$REPO/tests/lib/build_live.sh" $MINE 2>&1); rc=$?
[ $rc -ne 0 ] && echo "$out" | grep -q 'is the template tests/lib/build_live.sh copies from' && [ "$("${P[@]}" -c "select count(*) from pg_database where datname = '$MINE'")" = 0 ] \
  && echo "PASS build_live: its own template as the target is refused unless ZPG_BUILD_TEMPLATE=1" \
  || { echo "FAIL build_live: template as target not refused (exit $rc: $out)"; fails=$((fails + 1)); }
out=$(ZPG_BUILD_TEMPLATE=1 ZPG_TEMPLATE=$MINE "$REPO/tests/lib/build_live.sh" $MINE --until zbltest_no_such_file 2>&1); rc=$?
[ $rc -ne 0 ] && echo "$out" | grep -q 'zbltest_no_such_file.sql does not exist' && ! echo "$out" | grep -q 'is the template' \
  && echo "$out" | grep -qx "build_live: WARNING ZPG_BUILD_TEMPLATE=1: building the template itself on purpose ($MINE)" \
  && echo "PASS build_live: with ZPG_BUILD_TEMPLATE=1 the template itself may be built, and the run says so" \
  || { echo "FAIL build_live: ZPG_BUILD_TEMPLATE=1 refused or silent (exit $rc: $out)"; fails=$((fails + 1)); }
# the variable left exported in a shell (senior review on #288): every build from it says so, even one it doesn't affect
out=$(ZPG_BUILD_TEMPLATE=1 ZPG_TEMPLATE=$MINE "$REPO/tests/lib/build_live.sh" $OTHER --until zbltest_no_such_file 2>&1); rc=$?
[ $rc -ne 0 ] && echo "$out" | grep -q "build_live: WARNING ZPG_BUILD_TEMPLATE=1" \
  && echo "PASS build_live: ZPG_BUILD_TEMPLATE=1 is never silent, whatever the target" \
  || { echo "FAIL build_live: ZPG_BUILD_TEMPLATE=1 silent for another target (exit $rc: $out)"; fails=$((fails + 1)); }
# CodeAnt on #288: a runner that drops its target itself (before build_live.sh, or instead of it) never drops a template
# build_live.sh keeps, whatever ZPG_TEMPLATE that runner has: build_live.sh marks its template as a database template
# (datistemplate), which the server refuses to drop, from any script. Here MINE stands for an up-to-date template: an
# empty database stamped with the current inputs, so build_live.sh only copies it (nothing is rebuilt)
mapfile -t F < <(sed -e 's/#.*//' -e 's/[[:space:]]//g' "$REPO/sql/MANIFEST" | grep -v '^$')
IN=("$REPO"/sql/baseline/*.sql "$REPO/sql/MANIFEST"); for f in "${F[@]}"; do IN+=("$REPO/sql/$f.sql"); done
inputs=$(cat "${IN[@]}" | md5sum | cut -c1-12)
"${P[@]}" -c "drop database if exists zbltest_copy" -c "create database $MINE" -c "comment on database $MINE is '$inputs'" > /dev/null
out=$(ZPG_TEMPLATE=$MINE "$REPO/tests/lib/build_live.sh" zbltest_copy 2>&1); rc=$?
[ $rc -eq 0 ] && [ "$("${P[@]}" -c "select datistemplate from pg_database where datname = '$MINE'")" = t ] \
  && echo "PASS build_live: its template is marked as a database template" \
  || { echo "FAIL build_live: template not marked (exit $rc: $out)"; fails=$((fails + 1)); }
out=$("${P[@]}" -c "drop database $MINE" 2>&1); rc=$?
[ $rc -ne 0 ] && [ "$("${P[@]}" -c "select count(*) from pg_database where datname = '$MINE'")" = 1 ] \
  && echo "PASS a direct drop of build_live's template is refused by the server" \
  || { echo "FAIL a direct drop removed the template (exit $rc: $out)"; fails=$((fails + 1)); }
# the runner CodeAnt named: tests/no_card_details/run.sh drops its target before build_live.sh; with MINE as its target
# (its own ZPG_TEMPLATE is another name) it stops, and MINE is still there
out=$(DB=$MINE ZPG_TEMPLATE=zbltest_unused bash "$REPO/tests/no_card_details/run.sh" 2>&1); rc=$?
[ $rc -ne 0 ] && [ "$("${P[@]}" -c "select count(*) from pg_database where datname = '$MINE'")" = 1 ] && ! grep -q '^PASS' <<< "$out" \
  && echo "PASS no_card_details: a target that is another run's template is refused, never dropped" \
  || { echo "FAIL no_card_details dropped or used another run's template (exit $rc: $(head -2 <<< "$out"))"; fails=$((fails + 1)); }
# CodeAnt P1 on #288: zella_drop_test_db refuses a database marked as a template by the flag alone (no build_live stamp,
# not this process's ZPG_TEMPLATE), and the server refuses a direct DROP of it ("cannot drop a template database")
"${P[@]}" -c "create database zbltest_flagonly" -c "alter database zbltest_flagonly is_template true" > /dev/null
. "$REPO/tests/lib/isolated_guard.sh"
out=$(ZPG_TEMPLATE=zbltest_unused zella_drop_test_db "$ZPG_HOST" "$ZPG_PORT" zbltest_flagonly 2>&1); rc=$?
[ $rc -ne 0 ] && grep -q "REFUSED: 'zbltest_flagonly' is a template" <<< "$out" && [ "$("${P[@]}" -c "select count(*) from pg_database where datname = 'zbltest_flagonly'")" = 1 ] \
  && echo "PASS zella_drop_test_db: a database marked as a template (flag only) is refused" || { echo "FAIL zella_drop_test_db did not refuse a flag-only template (exit $rc: $out)"; fails=$((fails + 1)); }
out=$("${P[@]}" -c "drop database zbltest_flagonly" 2>&1); rc=$?
[ $rc -ne 0 ] && grep -q "cannot drop a template database" <<< "$out" && echo "PASS the server refuses DROP DATABASE on a template database: $out" \
  || { echo "FAIL the server dropped a template database (exit $rc: $out)"; fails=$((fails + 1)); }
"${P[@]}" -c "alter database zbltest_flagonly is_template false" -c "drop database zbltest_flagonly" > /dev/null

# a run drops its own template on purpose with zella_drop_own_template (conduct 39): only the template this process
# names as its own (ZPG_TEMPLATE), never zlive, never one another run is using or building (its lock or a connection)
. "$REPO/tests/lib/isolated_guard.sh"
mktpl() { "${P[@]}" -c "create database $1" -c "comment on database $1 is '$inputs'" -c "alter database $1 is_template true" > /dev/null; }
mktpl zbltest_own; mktpl zbltest_theirs
out=$(ZPG_TEMPLATE=zbltest_own zella_drop_own_template "$ZPG_HOST" "$ZPG_PORT" zbltest_own 2>&1); rc=$?
[ $rc -eq 0 ] && [ "$("${P[@]}" -c "select count(*) from pg_database where datname = 'zbltest_own'")" = 0 ] \
  && echo "PASS zella_drop_own_template: a run drops its own template" || { echo "FAIL own template not dropped (exit $rc: $out)"; fails=$((fails + 1)); }
zl=$("${P[@]}" -c "select coalesce(max(oid::text), 'none') from pg_database where datname = 'zlive'")
out=$(ZPG_TEMPLATE=zlive zella_drop_own_template "$ZPG_HOST" "$ZPG_PORT" zlive 2>&1); rc=$?
[ $rc -ne 0 ] && grep -q REFUSED <<< "$out" && [ "$("${P[@]}" -c "select coalesce(max(oid::text), 'none') from pg_database where datname = 'zlive'")" = "$zl" ] \
  && echo "PASS zella_drop_own_template: zlive is always refused" || { echo "FAIL zlive was not refused (exit $rc: $out)"; fails=$((fails + 1)); }
out=$(ZPG_TEMPLATE=zbltest_own zella_drop_own_template "$ZPG_HOST" "$ZPG_PORT" zbltest_theirs 2>&1); rc=$?
[ $rc -ne 0 ] && grep -q REFUSED <<< "$out" && [ "$("${P[@]}" -c "select count(*) from pg_database where datname = 'zbltest_theirs'")" = 1 ] \
  && echo "PASS zella_drop_own_template: another run's template (not this process's ZPG_TEMPLATE) is refused" || { echo "FAIL another run's template was dropped (exit $rc: $out)"; fails=$((fails + 1)); }
LOCKS2=$(mktemp -d); ( flock 9; sleep 3 ) 9> "$LOCKS2/zbltest_theirs.lock" & bg=$!; sleep 0.5
out=$(ZPG_LOCK_DIR=$LOCKS2 ZPG_TEMPLATE=zbltest_theirs zella_drop_own_template "$ZPG_HOST" "$ZPG_PORT" zbltest_theirs 2>&1); rc=$?; wait $bg; rm -rf "$LOCKS2"
[ $rc -ne 0 ] && grep -q REFUSED <<< "$out" && [ "$("${P[@]}" -c "select count(*) from pg_database where datname = 'zbltest_theirs'")" = 1 ] \
  && echo "PASS zella_drop_own_template: a template another run is building or copying (its lock held) is refused" || { echo "FAIL a template in use was dropped (exit $rc: $out)"; fails=$((fails + 1)); }
# CodeAnt P2 on #288: while build_live.sh rebuilds a stale template, a runner's direct DROP DATABASE of the live name
# (which never takes build_live's lock) can't remove it at any moment: the new one is built under another name and
# swapped in by rename, and the old one keeps its mark until it no longer has the live name. Here MINE is stale (a stamp
# that matches no inputs), so it is rebuilt (a full build), while another session keeps trying to drop it.
"${P[@]}" -c "create database $MINE" -c "comment on database $MINE is 'stale0000000'" -c "alter database $MINE is_template true" > /dev/null
LOCKS3=$(mktemp -d)
( for i in $(seq 1 3000); do "${P[@]}" -c "drop database if exists $MINE" > /dev/null 2>&1; [ -f "$LOCKS3/done" ] && exit 0; sleep 0.2; done ) &
dropper=$!
out=$(ZPG_TEMPLATE=$MINE "$REPO/tests/lib/build_live.sh" zbltest_copy 2>&1); rc=$?; touch "$LOCKS3/done"; kill $dropper 2>/dev/null; wait $dropper 2>/dev/null; rm -rf "$LOCKS3"
[ $rc -eq 0 ] && [ "$("${P[@]}" -c "select datistemplate::text || shobj_description(oid, 'pg_database') from pg_database where datname = '$MINE'")" = "true$inputs" ] \
  && [ -z "$("${P[@]}" -c "select datname from pg_database where datname ~ '^zb[0-9a-f]{8}_[no][0-9]+$'")" ] \
  && echo "PASS build_live: a rebuild keeps the live template marked; a concurrent direct drop never removes it, and no working copy is left" \
  || { echo "FAIL build_live: the template was dropped during its rebuild or left unmarked (exit $rc: $(tail -2 <<< "$out"))"; fails=$((fails + 1)); }
[ "$fails" = 0 ]
