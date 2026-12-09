#!/usr/bin/env bash
# Checks that tests/lib/build_live.sh never drops another test's template when it is asked to build a copy there.
# Isolated test server only (tests/lib/isolated_guard.sh). It makes two empty databases, marks one the way
# build_live.sh marks a template, and drops both at the end. Nothing is rebuilt: the refusal comes before any build.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/isolated_guard.sh"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres)
# run-unique names (CodeAnt P2 on #288; conduct 19, QA-1): another run of this test may be going on at the same time, so
# this run never cleans up by name. It refuses to start if one of its names exists, records the OID of every database
# it makes, and drops only those (tests/lib/isolated_guard.sh zella_own_db_*). ZBLT_RUN sets the run id (this test's
# own check that another run's database survives)
RUN=${ZBLT_RUN:-$(zella_run_id)}
[[ "$RUN" =~ ^[0-9a-f]{8}$ ]] || { echo "REFUSED: ZBLT_RUN must be 8 hex characters"; exit 1; }
OTHER=zbltest_${RUN}_other; MINE=zbltest_${RUN}_tpl; COPY=zbltest_${RUN}_copy; UNUSED=zbltest_${RUN}_unused
OWN=zbltest_${RUN}_own; THEIRS=zbltest_${RUN}_theirs; FLAGONLY=zbltest_${RUN}_flagonly
zella_own_db_absent "$ZPG_HOST" "$ZPG_PORT" $OTHER $MINE $COPY $UNUSED $OWN $THEIRS $FLAGONLY || exit 1
# a cleanup that fails (a database or template it made is left) fails the test (conduct 19 and 39, NN-11)
zella_install_cleanup_trap 'rm -rf "${LOCKS:-}" "${LOCKS2:-}" "${LOCKS3:-}"'   # this test's own lock folders, on any exit
export ZPG_RUN_ID="zbltest-$RUN"   # this run's owner id: the templates it builds are recorded as its own
H=("$ZPG_HOST" "$ZPG_PORT")
# another run's database under this run's name survives (CodeAnt P2 on #288): a second run given this run's id refuses
# to start, and nothing of this run's is dropped or changed
if [ -z "${ZBLT_RUN:-}" ]; then
  zella_own_db_create "${H[@]}" $OTHER || { echo "FAIL setup"; exit 1; }
  before=$("${P[@]}" -c "select oid from pg_database where datname = '$OTHER'")
  out=$(ZBLT_RUN=$RUN bash "$0" 2>&1); rc=$?
  [ $rc -ne 0 ] && grep -q "REFUSED: database '$OTHER' already exists" <<< "$out" && [ "$("${P[@]}" -c "select oid from pg_database where datname = '$OTHER'")" = "$before" ] \
    && echo "PASS a second run with the same names refuses to start; the first run's database survives (same OID)" \
    || { echo "FAIL another run's database was touched (exit $rc: $(head -2 <<< "$out"))"; exit 1; }
  "${P[@]}" -c "drop database $OTHER" > /dev/null; sed -i "/^$OTHER /d" "$ZELLA_OWN_DBS"
fi
zella_own_db_create "${H[@]}" $OTHER "comment on database $OTHER is '0123456789ab'" || { echo "FAIL setup"; exit 1; }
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
rm -rf "$LOCKS"; unset ZPG_LOCK_DIR   # else the exit handler's template drops (zella_drop_own_template) recreate it there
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
zella_own_db_create "${H[@]}" $MINE "comment on database $MINE is '$inputs'" || { echo "FAIL setup"; exit 1; }
out=$(ZPG_TEMPLATE=$MINE "$REPO/tests/lib/build_live.sh" $COPY 2>&1); rc=$?; zella_own_db_track "${H[@]}" $COPY
[ $rc -eq 0 ] && [ "$("${P[@]}" -c "select datistemplate from pg_database where datname = '$MINE'")" = t ] \
  && echo "PASS build_live: its template is marked as a database template" \
  || { echo "FAIL build_live: template not marked (exit $rc: $out)"; fails=$((fails + 1)); }
out=$("${P[@]}" -c "drop database $MINE" 2>&1); rc=$?
[ $rc -ne 0 ] && [ "$("${P[@]}" -c "select count(*) from pg_database where datname = '$MINE'")" = 1 ] \
  && echo "PASS a direct drop of build_live's template is refused by the server" \
  || { echo "FAIL a direct drop removed the template (exit $rc: $out)"; fails=$((fails + 1)); }
# the runner CodeAnt named: tests/no_card_details/run.sh drops its target before build_live.sh; with MINE as its target
# (its own ZPG_TEMPLATE is another name) it stops, and MINE is still there
out=$(DB=$MINE ZPG_TEMPLATE=$UNUSED bash "$REPO/tests/no_card_details/run.sh" 2>&1); rc=$?
[ $rc -ne 0 ] && [ "$("${P[@]}" -c "select count(*) from pg_database where datname = '$MINE'")" = 1 ] && ! grep -q '^PASS' <<< "$out" \
  && echo "PASS no_card_details: a target that is another run's template is refused, never dropped" \
  || { echo "FAIL no_card_details dropped or used another run's template (exit $rc: $(head -2 <<< "$out"))"; fails=$((fails + 1)); }
# CodeAnt P1 on #288: zella_drop_test_db refuses a database marked as a template by the flag alone (no build_live stamp,
# not this process's ZPG_TEMPLATE), and the server refuses a direct DROP of it ("cannot drop a template database")
zella_own_db_create "${H[@]}" $FLAGONLY "alter database $FLAGONLY is_template true" || { echo "FAIL setup"; exit 1; }
. "$REPO/tests/lib/isolated_guard.sh"
out=$(ZPG_TEMPLATE=$UNUSED zella_drop_test_db "$ZPG_HOST" "$ZPG_PORT" $FLAGONLY 2>&1); rc=$?
[ $rc -ne 0 ] && grep -q "REFUSED: '$FLAGONLY' is a template" <<< "$out" && [ "$("${P[@]}" -c "select count(*) from pg_database where datname = '$FLAGONLY'")" = 1 ] \
  && echo "PASS zella_drop_test_db: a database marked as a template (flag only) is refused" || { echo "FAIL zella_drop_test_db did not refuse a flag-only template (exit $rc: $out)"; fails=$((fails + 1)); }
out=$("${P[@]}" -c "drop database $FLAGONLY" 2>&1); rc=$?
[ $rc -ne 0 ] && grep -q "cannot drop a template database" <<< "$out" && echo "PASS the server refuses DROP DATABASE on a template database: $out" \
  || { echo "FAIL the server dropped a template database (exit $rc: $out)"; fails=$((fails + 1)); }
"${P[@]}" -c "alter database $FLAGONLY is_template false" -c "drop database $FLAGONLY" > /dev/null

# a run drops its own template on purpose with zella_drop_own_template (conduct 39): only the template this process
# names as its own (ZPG_TEMPLATE), never zlive, never one another run is using or building (its lock or a connection)
. "$REPO/tests/lib/isolated_guard.sh"
mktpl() { # name owner: a template, recorded as that owner's (as build_live.sh records the templates it builds)
  zella_own_db_create "${H[@]}" $1 "comment on database $1 is '$inputs'" "alter database $1 is_template true" && zella_template_owner_record "${H[@]}" $1 "$2"; }
mktpl $OWN "$ZPG_RUN_ID"; mktpl $THEIRS "zbltest-other-$RUN"
out=$(ZPG_TEMPLATE=$OWN zella_drop_own_template "$ZPG_HOST" "$ZPG_PORT" $OWN 2>&1); rc=$?
[ $rc -eq 0 ] && [ "$("${P[@]}" -c "select count(*) from pg_database where datname = '$OWN'")" = 0 ] \
  && echo "PASS zella_drop_own_template: a run drops its own template" || { echo "FAIL own template not dropped (exit $rc: $out)"; fails=$((fails + 1)); }
zl=$("${P[@]}" -c "select coalesce(max(oid::text), 'none') from pg_database where datname = 'zlive'")
out=$(ZPG_TEMPLATE=zlive zella_drop_own_template "$ZPG_HOST" "$ZPG_PORT" zlive 2>&1); rc=$?
[ $rc -ne 0 ] && grep -q REFUSED <<< "$out" && [ "$("${P[@]}" -c "select coalesce(max(oid::text), 'none') from pg_database where datname = 'zlive'")" = "$zl" ] \
  && echo "PASS zella_drop_own_template: zlive is always refused" || { echo "FAIL zlive was not refused (exit $rc: $out)"; fails=$((fails + 1)); }
out=$(ZPG_TEMPLATE=$OWN zella_drop_own_template "$ZPG_HOST" "$ZPG_PORT" $THEIRS 2>&1); rc=$?
[ $rc -ne 0 ] && grep -q REFUSED <<< "$out" && [ "$("${P[@]}" -c "select count(*) from pg_database where datname = '$THEIRS'")" = 1 ] \
  && echo "PASS zella_drop_own_template: another run's template (not this process's ZPG_TEMPLATE) is refused" || { echo "FAIL another run's template was dropped (exit $rc: $out)"; fails=$((fails + 1)); }
# CodeAnt P2 on #288: naming another run's idle template as this run's ZPG_TEMPLATE proves nothing; ownership is the
# record made when the template was built (its OID and the run that built it). Refused, and the template survives
out=$(ZPG_TEMPLATE=$THEIRS zella_drop_own_template "$ZPG_HOST" "$ZPG_PORT" $THEIRS 2>&1); rc=$?
[ $rc -ne 0 ] && grep -q "REFUSED: '$THEIRS' is not recorded as this run's template" <<< "$out" && [ "$("${P[@]}" -c "select datistemplate from pg_database where datname = '$THEIRS'")" = t ] \
  && echo "PASS zella_drop_own_template: another run's idle template named as this run's ZPG_TEMPLATE is refused; it survives, still marked" \
  || { echo "FAIL another run's idle template was dropped or unmarked (exit $rc: $out)"; fails=$((fails + 1)); }
# a template built without a run id (only its stamp, no owner) is never dropped this way, and "unowned" is never a run
# id (senior review on #288)
"${P[@]}" -c "comment on database $THEIRS is '$inputs'" > /dev/null
out=$(ZPG_TEMPLATE=$THEIRS ZPG_RUN_ID=zbltest-anyone zella_drop_own_template "$ZPG_HOST" "$ZPG_PORT" $THEIRS 2>&1); rc=$?
out2=$(ZPG_TEMPLATE=$THEIRS ZPG_RUN_ID=unowned zella_drop_own_template "$ZPG_HOST" "$ZPG_PORT" $THEIRS 2>&1); rc2=$?
out3=$(zella_template_owner_record "${H[@]}" $THEIRS unowned 2>&1); rc3=$?
[ $rc -ne 0 ] && [ $rc2 -ne 0 ] && [ $rc3 -ne 0 ] && grep -q REFUSED <<< "$out$out2$out3" \
  && [ "$("${P[@]}" -c "select datistemplate::text || shobj_description(oid, 'pg_database') from pg_database where datname = '$THEIRS'")" = "true$inputs" ] \
  && echo "PASS zella_drop_own_template: a template with no owner is never dropped, and 'unowned' is never a run id (to drop or to record)" \
  || { echo "FAIL an unowned template was dropped, or 'unowned' accepted (exit $rc/$rc2/$rc3: $out $out2 $out3)"; fails=$((fails + 1)); }
# a run id is compared as text: a "." in it matches only a "." (as a pattern it would match the "x" of another run's id)
zella_template_owner_record "${H[@]}" $THEIRS "zbltestx$RUN"
out=$(ZPG_TEMPLATE=$THEIRS ZPG_RUN_ID="zbltest.$RUN" zella_drop_own_template "$ZPG_HOST" "$ZPG_PORT" $THEIRS 2>&1); rc=$?
[ $rc -ne 0 ] && grep -q REFUSED <<< "$out" && [ "$("${P[@]}" -c "select datistemplate from pg_database where datname = '$THEIRS'")" = t ] \
  && echo "PASS zella_drop_own_template: a run id is compared as text (zbltest.<id> is not zbltestx<id>)" \
  || { echo "FAIL a run id matched as a pattern (exit $rc: $out)"; fails=$((fails + 1)); }
zella_template_owner_record "${H[@]}" $THEIRS "zbltest-other-$RUN"
# ownership lives in the template's own comment; nothing is kept in a shared table (senior review on #288)
[ "$("${P[@]}" -c "select shobj_description(oid, 'pg_database') from pg_database where datname = '$THEIRS'")" = "$inputs owner=zbltest-other-$RUN oid=$("${P[@]}" -c "select oid from pg_database where datname = '$THEIRS'")" ] \
  && [ -z "$("${P[@]}" -c "select 1 from pg_class where relname = 'zella_test_template_owners'")" ] \
  && echo "PASS ownership is recorded in the template's own comment (stamp, owner, OID); no shared table" \
  || { echo "FAIL ownership not in the template's comment, or a shared table exists"; fails=$((fails + 1)); }
LOCKS2=$(mktemp -d); ( flock 9; sleep 3 ) 9> "$LOCKS2/$THEIRS.lock" & bg=$!; sleep 0.5
out=$(ZPG_LOCK_DIR=$LOCKS2 ZPG_TEMPLATE=$THEIRS zella_drop_own_template "$ZPG_HOST" "$ZPG_PORT" $THEIRS 2>&1); rc=$?; wait $bg; rm -rf "$LOCKS2"
[ $rc -ne 0 ] && grep -q REFUSED <<< "$out" && [ "$("${P[@]}" -c "select count(*) from pg_database where datname = '$THEIRS'")" = 1 ] \
  && echo "PASS zella_drop_own_template: a template another run is building or copying (its lock held) is refused" || { echo "FAIL a template in use was dropped (exit $rc: $out)"; fails=$((fails + 1)); }
# CodeAnt P2 on #288: while build_live.sh rebuilds a stale template, a runner's direct DROP DATABASE of the live name
# (which never takes build_live's lock) can't remove it at any moment: the new one is built under another name and
# swapped in by rename, and the old one keeps its mark until it no longer has the live name. Here MINE is stale (a stamp
# that matches no inputs), so it is rebuilt (a full build), while another session keeps trying to drop it. Only this
# template's own working copies are checked (another run's build may have its own at the same time)
# MINE was dropped above (the server refused, then the stale stand-in replaces it under the same run-unique name)
"${P[@]}" -c "alter database $MINE is_template false" -c "drop database if exists $MINE" > /dev/null 2>&1
zella_own_db_create "${H[@]}" $MINE "comment on database $MINE is 'stale0000000'" "alter database $MINE is_template true" || { echo "FAIL setup"; exit 1; }
LOCKS3=$(mktemp -d)
( for i in $(seq 1 3000); do "${P[@]}" -c "drop database if exists $MINE" > /dev/null 2>&1; [ -f "$LOCKS3/done" ] && exit 0; sleep 0.2; done ) &
dropper=$!
out=$(export ZELLA_OWN_DBS; ZPG_TEMPLATE=$MINE "$REPO/tests/lib/build_live.sh" $COPY 2>&1); rc=$?; zella_own_db_track "${H[@]}" $MINE; zella_own_db_track "${H[@]}" $COPY; touch "$LOCKS3/done"; kill $dropper 2>/dev/null; wait $dropper 2>/dev/null; rm -rf "$LOCKS3"
rm -rf "$LOCKS3"
[ $rc -eq 0 ] && [ "$("${P[@]}" -c "select datistemplate::text || shobj_description(oid, 'pg_database') from pg_database where datname = '$MINE'")" = "true$inputs owner=$ZPG_RUN_ID oid=$("${P[@]}" -c "select oid from pg_database where datname = '$MINE'")" ] \
  && [ -z "$("${P[@]}" -c "select datname from pg_database where datname ~ '^zb$(printf '%s' "$MINE" | md5sum | cut -c1-8)_[no][0-9a-f]{8}$'")" ] \
  && echo "PASS build_live: a rebuild keeps the live template marked; a concurrent direct drop never removes it, and no working copy is left" \
  || { echo "FAIL build_live: the template was dropped during its rebuild or left unmarked (exit $rc: $(tail -2 <<< "$out"))"; fails=$((fails + 1)); }
# CodeAnt P2 on #288 (the coordinator's ruling): the generic cleanup never clears a template's mark or force-drops it.
# A template it tracked goes to zella_drop_own_template (ownership, the build lock, open connections); only plain
# databases it made are dropped directly. Another run copying this run's template (connected to it, as a run with
# ZPG_TEMPLATE set to it does) keeps it: still there, still marked, and the cleanup says so and fails
CLN=zbltest_${RUN}_cln
zella_own_db_absent "${H[@]}" $CLN || exit 1
mktpl $CLN "$ZPG_RUN_ID"
cl_list=$(mktemp); echo "$CLN $("${P[@]}" -c "select oid from pg_database where datname = '$CLN'")" > "$cl_list"
( psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d $CLN -c "select pg_sleep(4)" > /dev/null 2>&1 ) & copier=$!; sleep 1
out=$(ZELLA_OWN_DBS=$cl_list; cp "$cl_list" "$cl_list.keep"; zella_own_db_cleanup "$ZPG_HOST" "$ZPG_PORT" 2>&1); rc=$?
alive=$(kill -0 $copier 2>/dev/null && echo yes || echo no); wait $copier 2>/dev/null
[ $rc -ne 0 ] && [ "$alive" = yes ] && grep -q "$CLN" <<< "$out" \
  && [ "$("${P[@]}" -c "select datistemplate from pg_database where datname = '$CLN'")" = t ] \
  && echo "PASS cleanup: a template another run is copying is kept, still marked, and reported" \
  || { echo "FAIL cleanup touched a template in use (exit $rc, copier alive $alive: $out)"; fails=$((fails + 1)); }
# with no one using it, the same cleanup hands it to zella_drop_own_template, which drops it (this run's own)
out=$(ZELLA_OWN_DBS=$cl_list.keep; zella_own_db_cleanup "$ZPG_HOST" "$ZPG_PORT" 2>&1); rc=$?
[ $rc -eq 0 ] && [ "$("${P[@]}" -c "select count(*) from pg_database where datname = '$CLN'")" = 0 ] \
  && echo "PASS cleanup: this run's own idle template is dropped through zella_drop_own_template" \
  || { echo "FAIL cleanup did not drop this run's own idle template (exit $rc: $out)"; fails=$((fails + 1)); }
rm -f "$cl_list" "$cl_list.keep"
# a drop that fails after the mark was cleared (a connection arriving in between; here a stand-in psql refuses the
# drop) never leaves the template unmarked: it is marked again
FD=zbltest_${RUN}_faildrop
zella_own_db_absent "${H[@]}" $FD || exit 1
mktpl $FD "$ZPG_RUN_ID"
REALPSQL=$(command -v psql)   # resolved before the stand-in is put first on PATH
out=$(PATH="$REPO/tests/lib/fixtures/psql_drop_fails:$PATH" ZBLT_REAL_PSQL=$REALPSQL ZBLT_FAILDROP=$FD ZPG_TEMPLATE=$FD zella_drop_own_template "$ZPG_HOST" "$ZPG_PORT" $FD 2>&1); rc=$?
[ $rc -ne 0 ] && [ "$("${P[@]}" -c "select datistemplate from pg_database where datname = '$FD'")" = t ] \
  && echo "PASS zella_drop_own_template: a failed drop leaves the template marked" \
  || { echo "FAIL a failed drop left the template unmarked (exit $rc: $out)"; fails=$((fails + 1)); }
out=$(ZPG_TEMPLATE=$FD zella_drop_own_template "$ZPG_HOST" "$ZPG_PORT" $FD 2>&1) \
  || { echo "FAIL cleanup: $FD could not be dropped ($out)"; fails=$((fails + 1)); }
# the connection check counts only client backends, and waits briefly for one that is closing (the coordinator on
# #288): a session that is not a client (a stand-in reports one, as an autovacuum worker would be) never blocks the
# drop, and a client that disconnects within a second doesn't either
NC=zbltest_${RUN}_nonclient; RT=zbltest_${RUN}_retry
zella_own_db_absent "${H[@]}" $NC $RT || exit 1
mktpl $NC "$ZPG_RUN_ID"; mktpl $RT "$ZPG_RUN_ID"
out=$(PATH="$REPO/tests/lib/fixtures/psql_nonclient:$PATH" ZBLT_REAL_PSQL=$REALPSQL ZPG_TEMPLATE=$NC zella_drop_own_template "$ZPG_HOST" "$ZPG_PORT" $NC 2>&1); rc=$?
[ $rc -eq 0 ] && [ "$("${P[@]}" -c "select count(*) from pg_database where datname = '$NC'")" = 0 ] \
  && echo "PASS zella_drop_own_template: a session that is not a client backend doesn't block the drop" \
  || { echo "FAIL a non-client session blocked the drop (exit $rc: $out)"; fails=$((fails + 1)); }
( psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d $RT -c "select pg_sleep(0.4)" > /dev/null 2>&1 ) & closing=$!; sleep 0.2
out=$(ZPG_TEMPLATE=$RT zella_drop_own_template "$ZPG_HOST" "$ZPG_PORT" $RT 2>&1); rc=$?; wait $closing 2>/dev/null
[ $rc -eq 0 ] && [ "$("${P[@]}" -c "select count(*) from pg_database where datname = '$RT'")" = 0 ] \
  && echo "PASS zella_drop_own_template: a client that disconnects within a second is waited for, then the template is dropped" \
  || { echo "FAIL a closing client made the drop refuse (exit $rc: $out)"; fails=$((fails + 1)); }
# the rebuild's swap names are this run's own (CodeAnt P2 on #288; conduct 19, QA-1): they carry a run-unique id, never
# the shell's pid, a name that already exists is refused before anything is made, and only a database whose OID this run
# recorded is dropped. Here a database with the old pid-based name (the build is started with exec, so its pid is
# known) survives a rebuild; and a database already holding the new swap name makes the build refuse, untouched
SW=zbltest_${RUN}_swap; SWH=$(printf '%s' "$SW" | md5sum | cut -c1-8)
zella_own_db_absent "${H[@]}" $SW || exit 1
out=$( ( pid=$BASHPID; OLDN="zb${SWH}_n$pid"
         zella_own_db_create "${H[@]}" "$OLDN" "comment on database $OLDN is 'not the build''s'" > /dev/null || exit 9
         echo "OLDNAME $OLDN"
         ZPG_BUILD_TEMPLATE=1 ZPG_TEMPLATE=$SW exec "$REPO/tests/lib/build_live.sh" $SW ) 2>&1 ); rc=$?
OLDN=$(sed -n 's/^OLDNAME //p' <<< "$out")
[ -n "$("${P[@]}" -c "select 1 from pg_database where datname = '$SW'")" ] && zella_own_db_track "${H[@]}" $SW
[ -n "$OLDN" ] && [ "$("${P[@]}" -c "select shobj_description(oid, 'pg_database') from pg_database where datname = '$OLDN'")" = "not the build's" ] \
  && echo "PASS build_live: a database with the old pid-based swap name survives a rebuild" \
  || { echo "FAIL build_live: the database named like the old swap name was dropped or changed (exit $rc: $(tail -2 <<< "$out"))"; fails=$((fails + 1)); }
SW2=zbltest_${RUN}_swap2; SWH2=$(printf '%s' "$SW2" | md5sum | cut -c1-8); SRID=${RUN}
zella_own_db_absent "${H[@]}" $SW2 || exit 1
zella_own_db_create "${H[@]}" "zb${SWH2}_n${SRID}" "comment on database zb${SWH2}_n${SRID} is 'someone else''s'" || { echo "FAIL setup"; exit 1; }
out=$(ZBL_RUN_ID=$SRID ZPG_BUILD_TEMPLATE=1 ZPG_TEMPLATE=$SW2 "$REPO/tests/lib/build_live.sh" $SW2 2>&1); rc=$?
[ -n "$("${P[@]}" -c "select 1 from pg_database where datname = '$SW2'")" ] && zella_own_db_track "${H[@]}" $SW2   # a wrong build is cleaned up too
[ $rc -ne 0 ] && grep -q "already exists" <<< "$out" \
  && [ "$("${P[@]}" -c "select shobj_description(oid, 'pg_database') from pg_database where datname = 'zb${SWH2}_n${SRID}'")" = "someone else's" ] \
  && [ "$("${P[@]}" -c "select count(*) from pg_database where datname = '$SW2'")" = 0 ] \
  && echo "PASS build_live: a swap name that already exists makes the build refuse cleanly; that database is untouched" \
  || { echo "FAIL build_live: an existing swap name was used or dropped (exit $rc: $(tail -2 <<< "$out"))"; fails=$((fails + 1)); }
# build_live never builds over a database it can't prove the caller made (the tenant specialist on #288; conduct 19):
# another run's database under the target name survives and the build refuses; the caller's own (its name and OID in
# its exported list) is rebuilt and recorded again
TGT=zbltest_${RUN}_target
zella_own_db_create "${H[@]}" $TGT "comment on database $TGT is 'another run''s'" || { echo "FAIL setup"; exit 1; }
out=$(ZELLA_OWN_DBS= ZPG_TEMPLATE=$MINE "$REPO/tests/lib/build_live.sh" $TGT 2>&1); rc=$?
[ $rc -ne 0 ] && grep -q "already exists and is not recorded as the caller's own" <<< "$out" \
  && [ "$("${P[@]}" -c "select shobj_description(oid, 'pg_database') from pg_database where datname = '$TGT'")" = "another run's" ] \
  && echo "PASS build_live: an existing database under the target name survives, and the build refuses" \
  || { echo "FAIL build_live: built over a database it can't prove is the caller's (exit $rc: $(tail -1 <<< "$out"))"; fails=$((fails + 1)); }
old=$("${P[@]}" -c "select oid from pg_database where datname = '$TGT'")
out=$(export ZELLA_OWN_DBS; ZPG_TEMPLATE=$MINE "$REPO/tests/lib/build_live.sh" $TGT 2>&1); rc=$?
new=$("${P[@]}" -c "select oid from pg_database where datname = '$TGT'")
[ $rc -eq 0 ] && [ -n "$new" ] && [ "$new" != "$old" ] && grep -qx "$TGT $new" "$ZELLA_OWN_DBS" \
  && echo "PASS build_live: the caller's own database (recorded name and OID) is rebuilt, and the new one recorded" \
  || { echo "FAIL build_live: the caller's own database was not rebuilt and recorded (exit $rc: $(tail -1 <<< "$out"))"; fails=$((fails + 1)); }
# a rebuild stopped part way (TERM while its working database is being loaded) leaves no working database behind (the
# backend specialist on #288): the EXIT trap drops it by the OID restore.sh recorded when it made it
KT=zbltest_${RUN}_killed; KH=$(printf '%s' "$KT" | md5sum | cut -c1-8); KRID=${RUN}
zella_own_db_absent "${H[@]}" $KT || exit 1
( ZBL_RUN_ID=$KRID ZPG_BUILD_TEMPLATE=1 ZPG_TEMPLATE=$KT exec "$REPO/tests/lib/build_live.sh" $KT > /dev/null 2>&1 ) & kp=$!
for i in $(seq 1 300); do [ -n "$("${P[@]}" -c "select 1 from pg_database where datname = 'zb${KH}_n${KRID}'")" ] && break; sleep 0.1; done
seen=$("${P[@]}" -c "select count(*) from pg_database where datname = 'zb${KH}_n${KRID}'")
kill -TERM $kp 2>/dev/null; wait $kp 2>/dev/null
[ -n "$("${P[@]}" -c "select 1 from pg_database where datname = '$KT'")" ] && zella_own_db_track "${H[@]}" $KT
left=$("${P[@]}" -c "select count(*) from pg_database where datname ~ '^zb${KH}_[no]${KRID}$'")
[ "$seen" = 1 ] && [ "$left" = 0 ] \
  && echo "PASS build_live: a rebuild stopped part way leaves no working database behind" \
  || { echo "FAIL build_live: a stopped rebuild left its working database (seen $seen, left $left)"; fails=$((fails + 1)); }
# a caller's stand-in psql never makes build_live lose track of a database it made (the backend specialist on #288,
# conduct 19 and 39): with a psql first on PATH whose lookups in the database list fail, the rebuild of a stale template
# still drops both its working databases (the new one's name moved to the template, the old one moved aside), through
# the installation's own psql in every step, the shared helpers' steps included. Anything a failed run leaves is dropped
# here by its exact name, as that build would
LK=zbltest_${RUN}_lookup; LKH=$(printf '%s' "$LK" | md5sum | cut -c1-8); LRID=$(zella_run_id)
zella_own_db_absent "${H[@]}" $LK "zb${LKH}_n${LRID}" "zb${LKH}_o${LRID}" || exit 1
zella_own_db_create "${H[@]}" $LK "comment on database $LK is 'stale0000000'" "alter database $LK is_template true" || { echo "FAIL setup"; exit 1; }
out=$(PATH="$REPO/tests/lib/fixtures/psql_lookup_fails:$PATH" ZBLT_REAL_PSQL=$REALPSQL ZBL_RUN_ID=$LRID ZPG_BUILD_TEMPLATE=1 ZPG_TEMPLATE=$LK \
      "$REPO/tests/lib/build_live.sh" $LK 2>&1); rc=$?
[ -n "$("${P[@]}" -c "select 1 from pg_database where datname = '$LK'")" ] && zella_own_db_track "${H[@]}" $LK
left=$("${P[@]}" -c "select coalesce(string_agg(datname, ' '), '') from pg_database where datname ~ '^zb${LKH}_[no]${LRID}$'")
[ $rc -eq 0 ] && [ -z "$left" ] \
  && echo "PASS build_live: a caller's stand-in psql whose lookups fail never makes a rebuild leave a working database" \
  || { echo "FAIL build_live: with a stand-in psql the rebuild left [${left}] (exit $rc: $(tail -2 <<< "$out"))"; fails=$((fails + 1)); }
for d in $left; do
  if [ "$("${P[@]}" -c "select datistemplate from pg_database where datname = '$d'")" = t ]; then
    ( ZPG_RUN_ID="build-$LRID" ZPG_TEMPLATE=$d zella_drop_own_template "$ZPG_HOST" "$ZPG_PORT" $d ) || echo "FAIL cleanup: $d is left; drop it by this exact name"
  else "${P[@]}" -c "drop database \"$d\" with (force)" > /dev/null || echo "FAIL cleanup: $d is left; drop it by this exact name"; fi
done
# no swap database is left by any rebuild above (the old template moved aside is dropped, whatever its stamp)
left=$(for t in $MINE $SW; do hh=$(printf '%s' "$t" | md5sum | cut -c1-8); "${P[@]}" -c "select datname from pg_database where datname ~ '^zb${hh}_[no][0-9a-f]{8}$'"; done | tr '\n' ' ')
[ -z "${left// /}" ] && echo "PASS build_live: no swap database is left after a rebuild" || { echo "FAIL build_live: swap databases left: $left"; fails=$((fails + 1)); }
# another run's template this test made stays out of this run's cleanup: dropped here as that run would
out=$(ZPG_RUN_ID="zbltest-other-$RUN" ZPG_TEMPLATE=$THEIRS zella_drop_own_template "$ZPG_HOST" "$ZPG_PORT" $THEIRS 2>&1) \
  || { echo "FAIL cleanup: $THEIRS could not be dropped ($out)"; fails=$((fails + 1)); }
[ "$fails" = 0 ]
