#!/usr/bin/env bash
# sql/zella_emergency_callback_late_failure.sql (owner decision D-108, AI-20) on ISOLATED copies of production's database
# (tests/lib/build_live.sh) with what production has since 7 Dec 2026 (#678, then #725 sql/zella_callback_customer.sql),
# #235's sql/zella_tool_policy_shared.sql and #278's sql/zella_one_callback_per_transfer.sql, the versions this file
# builds on. Never production (QA-1). Made up data (SEC-4); nothing is sent and no call is made (NN-3). Checks:
#   - on contact window's writer (#725, #235 and #278 on it: c4cf9211) the file gives 0c55bd05/fa305457, twice; its
#     cases and #278's pass; the rollback, twice, gives the state before back exactly;
#   - on production's (f208fe14): the behavior test fails without the file; the file refuses any isolation level but
#     read committed; applies (0c55bd05/35dbcd8d), twice; its cases, #278's, #235's and #725's (on a copy) pass;
#   - #278's rollback refuses while this file sits on top;
#   - the archived originals: a re-run with one missing, altered, or holding the other accepted original stops
#     (VERSION_MISMATCH); the rollback with one missing stops with ROLLBACK_ARCHIVE_MISSING, with one altered (even
#     with a matching stored md5) with ROLLBACK_DRIFT; each changes nothing;
#   - the rollback, twice, restores the state before exactly; the file and its rollback refuse a changed function;
#     the file applies again; running zella_voice_assistant.sql again changes nothing (its marker stays).
#   - production's order (#678, #725, the live switches chain, contact window 3a3e563f, #235 8786da22, #278 c4cf9211):
#     the file gives 0c55bd05/fa305457, its cases and #278's pass, and the rollback gives c4cf9211 back exactly. It
#     runs on main's sql/zella_contact_window.sql (#731's rebuild, merged); a contact window file that refuses
#     production's zella_create_callback is reported NOT RUN, never passed (ZCONTACT_WINDOW_FILE names another file).
# Test databases (handoff rule 8): run-unique names by default (ZTEST_DB, plus _w and _c; the template ZPG_TEMPLATE).
# Each name is claimed for the whole run with a session advisory lock (a second run with the same name refuses at
# once), every database this run makes is recorded by its OID right after it is made, and only those are dropped; a
# name that already exists is refused; a template passed in that already existed is used, never dropped. A lookup that
# fails refuses the run (never read as "doesn't exist"), and a template this run made must be recorded (#740). The
# template name is claimed whether or not it exists, and a structure fingerprint that can't be read fails the run
# (tests/one_callback_per_transfer/harness_test.sh tests/emergency_callback_late_failure/run.sh checks both).
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
ZSFX="$$_$RANDOM"; DB=${ZTEST_DB:-zt292_$ZSFX}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zt292_tpl_$ZSFX}
for n in "$DB" "${DB}_w" "${DB}_c" "$ZPG_TEMPLATE"; do
  [[ "$n" =~ ^z[a-z0-9_]{1,40}$ ]] || { echo "REFUSED: '$n' is not a test database name (z..., lower case letters, digits and _, at most 41 characters)" >&2; exit 1; }
done
[ "$ZPG_TEMPLATE" != "$DB" ] && [ "$ZPG_TEMPLATE" != "${DB}_w" ] && [ "$ZPG_TEMPLATE" != "${DB}_c" ] || { echo "REFUSED: the template must differ from the test databases" >&2; exit 1; }
. "$REPO/tests/lib/isolated_guard.sh"
for n in "$DB" "${DB}_w" "${DB}_c" "$ZPG_TEMPLATE"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1; done
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
# $1 a name: its OID, or nothing when there is no such database; fails when the lookup itself failed (#740: an empty
# answer from a failed lookup is never read as "doesn't exist")
dboid() { "${P[@]}" -d postgres -c "select oid from pg_database where datname = '$1'"; }
absent() { local o; o=$(dboid "$1") || { echo "REFUSED: could not check whether database $1 exists; nothing was dropped or made" >&2; exit 1; }
  [ -z "$o" ]; }

# the names are claimed before they are checked, for the whole run: a session advisory lock per name, in one psql
# session kept open beside this run (it ends, and the locks with it, when the run does)
coproc ZLK { exec "${P[@]}" -d postgres 2> /dev/null; }
ZLK_PID=$ZLK_PID
zlock() { echo "select pg_try_advisory_lock(hashtextextended('zella_test_db:' || '$1', 0));" >&"${ZLK[1]}"
  local got=""; read -r -t 10 got <&"${ZLK[0]}"; [ "$got" = t ]; }
for n in "$DB" "${DB}_w" "${DB}_c"; do
  zlock "$n" || { echo "REFUSED: another run is using the name $n (set ZTEST_DB to a new name)" >&2; exit 1; }
  absent "$n" || { echo "REFUSED: $n already exists; this suite uses only databases it makes (set ZTEST_DB to a new name)" >&2; exit 1; }
done
# the template name is claimed whether or not it exists (CodeAnt on #278, the same harness): a template another run has
# just made exists, and that run drops it at its end, so seeing it is no reason to skip the claim. While another run
# holds it, this run refuses; only after the claim is "made by this run" decided, by whether it exists now
zlock "$ZPG_TEMPLATE" || { echo "REFUSED: another run is using the name $ZPG_TEMPLATE (set ZPG_TEMPLATE to a new name)" >&2; exit 1; }
TPL_NEW=0; absent "$ZPG_TEMPLATE" && TPL_NEW=1
# a passed-in template that exists is used, never rebuilt (CodeAnt nitpick on #292): build_live drops and rebuilds a
# template whose fingerprint (its comment, the md5 of the baseline, sql/MANIFEST and every file it lists, as build_live
# computes it) is not the current inputs', so a stale one is refused here, before any build, and left as it is
# (tests/emergency_callback_late_failure/stale_template_test.sh)
if [ "$TPL_NEW" = 0 ]; then
  ZIN=("$REPO"/sql/baseline/*.sql "$REPO/sql/MANIFEST")
  while read -r f; do ZIN+=("$REPO/sql/$f.sql"); done < <(sed -e 's/#.*//' -e 's/[[:space:]]//g' "$REPO/sql/MANIFEST" | grep -v '^$')
  want=$(cat "${ZIN[@]}" | md5sum | cut -c1-12) || { echo "REFUSED: could not compute the build inputs' fingerprint" >&2; exit 1; }
  have=$("${P[@]}" -d postgres -c "select shobj_description(oid, 'pg_database') from pg_database where datname = '$ZPG_TEMPLATE'") \
    || { echo "REFUSED: could not read the template's fingerprint; nothing was dropped or made" >&2; exit 1; }
  [ "$have" = "$want" ] || { echo "REFUSED: the template $ZPG_TEMPLATE is stale (fingerprint '$have', the inputs are $want); build_live would rebuild it, so it is left as it is (set ZPG_TEMPLATE to a new name)" >&2; exit 1; }
fi
# the names this run holds, the template always: tests/lib/build_live.sh (#740) refuses a name another run has claimed,
# never these
export ZELLA_NAME_CLAIMED="$DB ${DB}_w ${DB}_c $ZPG_TEMPLATE"
declare -A MADE=()
mark() { local o; o=$(dboid "$1") || { echo "FAIL $1: its OID could not be read; if this run made it, drop it by this exact name"; exit 1; }
  if [ -n "$o" ]; then MADE[$1]=$o; else unset "MADE[$1]"; fi; }
dropmade() { local o rec=${MADE[$1]:-}; unset "MADE[$1]"; [[ "$rec" =~ ^[0-9]+$ ]] || return 0
  o=$(dboid "$1") || { echo "FAIL cleanup: $1 could not be checked; drop it by this exact name if it is this run's"; return 1; }
  [ "$o" = "$rec" ] || return 0   # gone, or another database of that name since: never dropped
  "${P[@]}" -d postgres -c "drop database if exists \"$1\" with (force)" > /dev/null 2>&1 \
    || { echo "FAIL cleanup: $1 could not be dropped; drop it by this exact name"; return 1; }
  # the lookup that proves it is gone must itself succeed: a failed one prints nothing, which is not "gone" (CodeAnt
  # nitpick on #292; tests/emergency_callback_late_failure/cleanup_check_test.sh)
  o=$(dboid "$1") || { echo "FAIL cleanup: $1 could not be checked after the drop; drop it by this exact name if it is still there"; return 1; }
  [ -z "$o" ] || { echo "FAIL cleanup: $1 could not be dropped; drop it by this exact name"; return 1; }; }
cleanup() { local rc=$? d; for d in "${!MADE[@]}"; do [ "$d" = "$ZPG_TEMPLATE" ] || dropmade "$d" || rc=1; done
  [ "$TPL_NEW" = 1 ] && { dropmade "$ZPG_TEMPLATE" || rc=1; }; kill "$ZLK_PID" 2> /dev/null; rm -f "${FPFAIL:-}"; exit $rc; }
trap cleanup EXIT
FPFAIL=$(mktemp)
finish() { [ -s "$FPFAIL" ] && bad "the structure fingerprint could not be read ($(sort -u "$FPFAIL" | head -3 | tr '\n' ' ')); every check comparing fingerprints is void"
  rm -f "$FPFAIL"; echo "$passes passed, $fails failed"; [ "$fails" = 0 ]; exit; }

F="$REPO/sql/zella_emergency_callback_late_failure.sql"; RB="$REPO/sql/rollback/zella_emergency_callback_late_failure_rollback.sql"
RB278="$REPO/sql/rollback/zella_one_callback_per_transfer_rollback.sql"
S="public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)"; T="public.zella_calls_to_callbacks()"
M="migration = 'zella_emergency_callback_late_failure'"
q() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "$1" 2>&1 | tail -1; }
md() { q "select left(md5(pg_get_functiondef('$T'::regprocedure)), 8) || '/' || left(md5(pg_get_functiondef('$S'::regprocedure)), 8)"; }
# the structure fingerprint of $DB. A psql that fails, or answers nothing, is never hashed (CodeAnt nitpick on #278: two
# failed fingerprints would hash alike and a rollback check would pass): it is recorded, and finish fails the run
# ("FAIL the structure fingerprint could not be read"); the value given back is unique, so it matches nothing
fp() { local out; if out=$("${P[@]}" -d "$DB" -f "$REPO/sql/live/fingerprint.sql" 2> /dev/null) && [ -n "$out" ]; then
    printf '%s\n' "$out" | md5sum | cut -c1-32
  else echo "$DB" >> "$FPFAIL"; echo "FP_FAILED_${RANDOM}_${RANDOM}_$(date +%s%N)"; fi; }
err() { "${P[@]}" -d "$DB" -f "$1" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p; t; s/^.*ERROR: .*/ERROR/p' | head -1; }
chain() { local f e; for f in "$@"; do e=$(err "$REPO/sql/$f.sql"); [ -z "$e" ] || { echo "$f:$e"; return; }; done; }
# a behavior test (each fails at the end if any case failed): its "<n> passed, <m> failed" line and its exit status
beh() { local out rc; out=$("${P[@]}" -d "$DB" -f "$1" 2>&1); rc=$?
  echo "$(echo "$out" | grep -m1 -xE '[0-9]+ passed, [0-9]+ failed' || echo 'no summary'), exit $rc"; }
FAILS_RE='^[0-9]+ passed, [1-9][0-9]* failed, exit [1-9]'
b64() { q "select translate(encode(convert_to(pg_get_functiondef('$1'::regprocedure), 'UTF8'), 'base64'), E'\n', '')"; }
fresh() { local rc; "${P[@]}" -d postgres -c "create database \"$1\"" > /dev/null 2>&1 \
    || { echo "REFUSED: $1 could not be made (it may exist now); this suite uses only databases it creates" >&2; exit 1; }
  mark "$1"; DB=$1; "$REPO/tests/lib/build_live.sh" "$DB" --until zella_message_caller_match > /dev/null; rc=$?
  mark "$DB"; [ "$TPL_NEW" = 1 ] && mark "$ZPG_TEMPLATE"; [ $rc = 0 ] || { bad "build $1"; finish; }
  # a template this run made must be recorded, or a passing run would leave it behind (#740)
  [ "$TPL_NEW" = 0 ] || [ -n "${MADE[$ZPG_TEMPLATE]:-}" ] || { bad "the template $ZPG_TEMPLATE was made but not recorded; drop it by this exact name"; finish; }; }
CW="zella_admin_access_safety zella_live_switches zella_customer_timezone zella_reminder_times zella_usage_month zella_contact_window"
UNDER="zella_message_caller_match zella_callback_customer zella_tool_policy_shared zella_one_callback_per_transfer"

# contact window's writer first (its #278 version's text is the "other accepted original" in the re-run check below)
MAIN=$DB; fresh "${MAIN}_w"
r=$(chain $CW $UNDER)
[ -z "$r" ] && [ "$(md)" = d806852d/c4cf9211 ] && ok "contact window, #678, #725, #235, #278: d806852d/c4cf9211" || { bad "contact window chain: [$r] $(md)"; finish; }
CC_W=$(b64 "$S"); W=$(fp)
[ -z "$(err "$F")" ] && [ -z "$(err "$F")" ] && [ "$(md)" = 0c55bd05/fa305457 ] && ok "on it the file gives 0c55bd05/fa305457, twice" || bad "on contact window: $(err "$F") $(md)"
[ "$(beh "$HERE/test.sql")" = "19 passed, 0 failed, exit 0" ] && [ "$(beh "$REPO/tests/one_callback_per_transfer/test.sql")" = "20 passed, 0 failed, exit 0" ] \
  && ok "its cases (19) and #278's (20) pass on contact window's writer" || bad "behavior on contact window: $(beh "$HERE/test.sql") / $(beh "$REPO/tests/one_callback_per_transfer/test.sql")"
[ -z "$(err "$RB")" ] && [ -z "$(err "$RB")" ] && [ "$(md)" = d806852d/c4cf9211 ] && [ "$(fp)" = "$W" ] \
  && ok "and the rollback, twice, gives d806852d/c4cf9211 back exactly" || bad "rollback on contact window: $(err "$RB") $(md)"
dropmade "${MAIN}_w" || bad "cleanup of ${MAIN}_w"

fresh "$MAIN"
r=$(chain $UNDER); [ -z "$r" ] && [ "$(md)" = d806852d/f208fe14 ] && ok "production now (#678, #725), #235, #278: d806852d/f208fe14" || { bad "base: [$r] $(md)"; finish; }
[[ "$(beh "$HERE/test.sql")" =~ $FAILS_RE ]] && ok "without the file its behavior test fails ($(beh "$HERE/test.sql"))" || bad "passed without the file: $(beh "$HERE/test.sql")"
B=$(fp)
[[ "$("${P[@]}" -d "$DB" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] \
  && [[ "$("${P[@]}" -d "$DB" -c "set default_transaction_isolation = 'repeatable read'" -f "$RB" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fp)" = "$B" ] \
  && ok "the file and its rollback run only at read committed (ISOLATION_REQUIRED), nothing changed" || bad "isolation"
[ -z "$(err "$F")" ] && [ "$(md)" = 0c55bd05/35dbcd8d ] && ok "applies: 0c55bd05/35dbcd8d" || bad "apply: $(err "$F") $(md)"
A=$(fp)
[ -z "$(err "$F")" ] && [ "$(fp)" = "$A" ] && ok "applies twice, same state" || bad "second apply: $(err "$F")"
[ "$(beh "$HERE/test.sql")" = "19 passed, 0 failed, exit 0" ] && ok "every case passes (19)" || bad "behavior: $(beh "$HERE/test.sql")"
[ "$(beh "$REPO/tests/one_callback_per_transfer/test.sql")" = "20 passed, 0 failed, exit 0" ] && ok "#278's cases still pass (20)" || bad "#278 behavior: $(beh "$REPO/tests/one_callback_per_transfer/test.sql")"
out=$("${P[@]}" -d "$DB" -f "$REPO/tests/tool_policy_shared/test.sql" 2>&1) && echo "$out" | grep -q '^PASS one tool policy' \
  && ok "#235's tool policy test passes with this file on top" || bad "tool policy test: $(echo "$out" | grep -m1 ERROR)"
C=${MAIN}_c
if "${P[@]}" -d postgres -c "create database \"$C\" template \"$MAIN\"" > /dev/null 2>&1; then mark "$C"; DB=$C
  r=$(chain zella_callback_scheduling_edit); out=$("${P[@]}" -d "$DB" -f "$REPO/tests/callback_customer/behavior.sql" 2>&1)
  [ -z "$r" ] && echo "$out" | grep -qx 'ALL PASSED' && ok "#725's callback key holds with this file on top: tests/callback_customer/behavior.sql ALL PASSED ($(echo "$out" | grep -c '^PASS ') checks; an emergency giving another number keeps its own callback)" \
    || bad "#725 behavior with this file: [$r] $(echo "$out" | grep -m1 -oE 'FAILED: .*|ERROR: .*')"
  DB=$MAIN; dropmade "$C" || bad "cleanup of $C"
else bad "#725 behavior: the copy $C could not be made (the check did not run)"; fi
[ "$(err "$RB278")" = ROLLBACK_DRIFT ] && [ "$(fp)" = "$A" ] && ok "#278's rollback refuses while this file sits on top (ROLLBACK_DRIFT), nothing changed" || bad "#278 rollback: $(err "$RB278")"

# the archived originals (rollback hardening): each refusal changes nothing
for sig in "$T" "$S"; do
  w="$M and signature = '$sig'"
  q "update public.zella_function_archive set migration = 'zz_hidden' where $w" > /dev/null; f0=$(fp)
  e1=$(err "$F"); e2=$(err "$RB"); f1=$(fp)
  q "update public.zella_function_archive set migration = 'zella_emergency_callback_late_failure' where migration = 'zz_hidden' and signature = '$sig'" > /dev/null
  q "update public.zella_function_archive set definition = definition || ' ' where $w" > /dev/null; g0=$(fp)
  e3=$(err "$F"); e4=$(err "$RB")
  q "update public.zella_function_archive set definition_md5 = md5(definition) where $w" > /dev/null
  e5=$(err "$F"); e6=$(err "$RB"); g1=$(fp)
  q "update public.zella_function_archive set definition = left(definition, length(definition) - 1) where $w;
     update public.zella_function_archive set definition_md5 = md5(definition) where $w" > /dev/null
  [ "$e1/$e2" = VERSION_MISMATCH/ROLLBACK_ARCHIVE_MISSING ] && [ "$e3$e5" = VERSION_MISMATCHVERSION_MISMATCH ] && [ "$e4$e6" = ROLLBACK_DRIFTROLLBACK_DRIFT ] \
    && [ "$f1" = "$f0" ] && [ "$(fp)" = "$A" ] \
    && ok "archive of ${sig%%(*} missing (re-run VERSION_MISMATCH, rollback ROLLBACK_ARCHIVE_MISSING) or altered, with or without a matching md5 (VERSION_MISMATCH, ROLLBACK_DRIFT): nothing changed" \
    || bad "archive of ${sig%%(*}: missing [$e1] [$e2] altered [$e3] [$e4] md5 matched [$e5] [$e6]"
done
w="$M and signature = '$S'"
q "update public.zella_function_archive set migration = 'zz_hidden' where $w;
   insert into public.zella_function_archive (migration, signature, definition, definition_md5)
   select 'zella_emergency_callback_late_failure', '$S', t, md5(t) from (select convert_from(decode('$CC_W', 'base64'), 'UTF8') t) x" > /dev/null; f0=$(fp)
e1=$(err "$F"); e2=$(err "$RB"); f1=$(fp)
q "delete from public.zella_function_archive where $w;
   update public.zella_function_archive set migration = 'zella_emergency_callback_late_failure' where migration = 'zz_hidden' and signature = '$S'" > /dev/null
[ "$e1/$e2" = VERSION_MISMATCH/ROLLBACK_DRIFT ] && [ "$f1" = "$f0" ] && [ "$(fp)" = "$A" ] \
  && ok "the writer's archive holding the other accepted original (c4cf9211, whole): VERSION_MISMATCH, ROLLBACK_DRIFT, nothing changed" || bad "archive other original: [$e1] [$e2]"

[ -z "$(err "$RB")" ] && [ "$(md)" = d806852d/f208fe14 ] && [ "$(fp)" = "$B" ] && [ "$(q "select count(*) from public.zella_function_archive where $M")" = 0 ] \
  && ok "the rollback gives d806852d/f208fe14 back exactly and leaves no archive row" || bad "rollback: $(err "$RB") $(md)"
[ -z "$(err "$RB")" ] && [ "$(fp)" = "$B" ] && ok "the rollback runs twice" || bad "second rollback: $(err "$RB")"
[[ "$(beh "$HERE/test.sql")" =~ $FAILS_RE ]] && ok "after the rollback the behavior test fails again" || bad "behavior after the rollback: $(beh "$HERE/test.sql")"
# a changed trigger function: the file refuses it, and the rollback refuses one on top of this file's versions
q "do \$\$ begin execute replace(pg_get_functiondef('$T'::regprocedure), 'begin', 'begin perform 1;'); end \$\$" > /dev/null; f0=$(fp)
e1=$(err "$F"); f1=$(fp)
q "do \$\$ begin execute replace(pg_get_functiondef('$T'::regprocedure), 'begin perform 1;', 'begin'); end \$\$" > /dev/null
[ -z "$(err "$F")" ] && [ "$(fp)" = "$A" ] && ok "applies again after the rollback, same state" || bad "re-apply: $(err "$F")"
q "do \$\$ begin execute replace(pg_get_functiondef('$T'::regprocedure), 'begin', 'begin perform 1;'); end \$\$" > /dev/null; g0=$(fp)
e2=$(err "$RB"); g1=$(fp)
q "do \$\$ begin execute replace(pg_get_functiondef('$T'::regprocedure), 'begin perform 1;', 'begin'); end \$\$" > /dev/null
[ "$e1/$e2" = VERSION_MISMATCH/ROLLBACK_DRIFT ] && [ "$f1" = "$f0" ] && [ "$g1" = "$g0" ] && [ "$(fp)" = "$A" ] \
  && ok "a changed trigger function: the file refuses it (VERSION_MISMATCH) and so does the rollback (ROLLBACK_DRIFT), nothing changed" || bad "changed function: [$e1] [$e2]"
# zella_voice_assistant.sql (applied, safe to run again) re-patches zella_calls_to_callbacks only when its marker is
# missing: this file keeps the marker, so running it again changes nothing and never brings back the failed-transfer
# cancellation (CodeAnt threads on #292)
[ "$(q "select pg_get_functiondef('$T'::regprocedure) like '%zella_transfer_connected_closes_callback%'")" = t ] \
  && "${P[@]}" -d "$DB" -f "$REPO/sql/zella_voice_assistant.sql" > /dev/null 2>&1 && [ "$(md)" = 0c55bd05/35dbcd8d ] \
  && ok "the voice assistant marker stays; running zella_voice_assistant.sql again changes nothing" || bad "voice assistant re-run: $(md)"

# production's order (docs/admin/deploy-order.txt; review of #292): production now (#678, #725), the live switches
# chain, contact window (3a3e563f), #235 (8786da22), #278 (c4cf9211), this file (0c55bd05/fa305457). Main's
# sql/zella_contact_window.sql (#731's rebuild, merged) accepts production's zella_create_callback, so this path runs; a
# contact window file that refuses it is reported NOT RUN, never passed. ZCONTACT_WINDOW_FILE runs it with another file.
CWF=${ZCONTACT_WINDOW_FILE:-$REPO/sql/zella_contact_window.sql}
dropmade "$MAIN" || bad "cleanup of $MAIN"; fresh "${MAIN}_w"
r=$(chain zella_message_caller_match zella_callback_customer ${CW% zella_contact_window})
[ -z "$r" ] || { bad "production order, before contact window: $r"; finish; }
e=$(err "$CWF")
if [ "$e" = VERSION_MISMATCH ] && [ -z "${ZCONTACT_WINDOW_FILE:-}" ]; then
  echo "NOT RUN production order: main's sql/zella_contact_window.sql does not accept production's zella_create_callback; set ZCONTACT_WINDOW_FILE to a contact window file that does"
elif [ -n "$e" ] || [ "$(md)" != d806852d/3a3e563f ]; then bad "production order: contact window: [$e] $(md)"
else
  r=$(chain zella_tool_policy_shared); m1=$(md); r2=$(chain zella_one_callback_per_transfer); m2=$(md); W=$(fp)
  [ -z "$r$r2" ] && [ "$m1/$m2" = d806852d/8786da22/d806852d/c4cf9211 ] && ok "production order: contact window 3a3e563f, #235 8786da22, #278 c4cf9211"     || { bad "production order: [$r] [$r2] $m1 $m2"; finish; }
  [ -z "$(err "$F")" ] && [ "$(md)" = 0c55bd05/fa305457 ] && [ "$(beh "$HERE/test.sql")" = "19 passed, 0 failed, exit 0" ]     && [ "$(beh "$REPO/tests/one_callback_per_transfer/test.sql")" = "20 passed, 0 failed, exit 0" ]     && ok "production order: this file gives 0c55bd05/fa305457; its cases (19) and #278's (20) pass" || bad "production order apply: $(err "$F") $(md) $(beh "$HERE/test.sql")"
  [ -z "$(err "$RB")" ] && [ "$(md)" = d806852d/c4cf9211 ] && [ "$(fp)" = "$W" ] && ok "production order: the rollback gives d806852d/c4cf9211 back exactly" || bad "production order rollback: $(err "$RB") $(md)"
fi
finish
