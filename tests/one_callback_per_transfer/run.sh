#!/usr/bin/env bash
# sql/zella_one_callback_per_transfer.sql (owner decision D-95, AI-20) on ISOLATED copies of production's database
# (tests/lib/build_live.sh) with what production has since 7 Dec 2026 (#678 sql/zella_message_caller_match.sql, then
# #725 sql/zella_callback_customer.sql) and #235's sql/zella_tool_policy_shared.sql, the version this file builds on.
# Never production (QA-1). Made up data (SEC-4); nothing is sent and no call is made (NN-3). Checks:
#   - the behavior test (test.sql) fails without the file;
#   - the file refuses any isolation level but read committed, changing nothing;
#   - on production's function with #725 and #235 (zella_create_callback 9285ad0b) the file gives f208fe14, twice;
#     every behavior case passes, and #235's tool policy test still passes on top;
#   - #725's callback key behavior (tests/callback_customer/behavior.sql) still passes with this file on top;
#   - #235's and #725's rollbacks refuse while this file sits on top (newest first), changing nothing;
#   - two sessions writing the two callbacks of one call at once, in either order, leave one open urgent callback (the
#     second waits for the first);
#   - the rollback (twice) restores the state before the file exactly (structure fingerprint);
#   - the archived original: a re-run with it missing, altered, or holding the other accepted original stops
#     (VERSION_MISMATCH); the rollback with it missing stops with ROLLBACK_ARCHIVE_MISSING, with it altered (even with a
#     matching stored md5) with ROLLBACK_DRIFT; each changes nothing;
#   - the file applies again after the rollback; it and its rollback refuse a version they were not written for
#     (production's now, without #235);
#   - on contact window's function (#725 and #235 on it: 8786da22) the file gives c4cf9211, the behavior cases pass,
#     and the rollback gives 8786da22 back exactly;
#   - without this file #235's test runs main's exact checks (it passes, and a mutation deleting a1's callback fails it);
#   - production's order (#678, #725, the live switches chain, #731's contact window, #235, this file): 3a3e563f,
#     8786da22, c4cf9211; reported NOT RUN while main's contact window file can't apply on production's function.
# Test databases (handoff rule 8): run-unique names by default (ZTEST_DB, plus _w and _c; the template ZPG_TEMPLATE). Each name
# is claimed for the whole run with a session advisory lock (a second run with the same name refuses at once), every
# database this run makes is recorded by its OID right after it is made, and only those are dropped; a name that
# already exists is refused; a template passed in that already existed is used, never dropped. The template name is
# claimed whether or not it exists. A structure fingerprint that can't be read fails the run (tests/one_callback_per_
# transfer/harness_test.sh checks both, CodeAnt on #278).
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
ZSFX="$$_$RANDOM"; DB=${ZTEST_DB:-zt1cb_$ZSFX}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zt1cb_tpl_$ZSFX}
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
# the template name is claimed whether or not it exists (CodeAnt on #278): a template another run has just made exists,
# and that run drops it at its end, so seeing it is no reason to skip the claim. While another run holds it, this run
# refuses; only after the claim is "made by this run" decided, by whether it exists now
zlock "$ZPG_TEMPLATE" || { echo "REFUSED: another run is using the name $ZPG_TEMPLATE (set ZPG_TEMPLATE to a new name)" >&2; exit 1; }
TPL_NEW=0; absent "$ZPG_TEMPLATE" && TPL_NEW=1
# the names this run holds, the template always: tests/lib/build_live.sh (#740) refuses a name another run has claimed,
# never these
export ZELLA_NAME_CLAIMED="$DB ${DB}_w ${DB}_c $ZPG_TEMPLATE"
declare -A MADE=()
mark() { local o; o=$(dboid "$1") || { echo "FAIL $1: its OID could not be read; if this run made it, drop it by this exact name"; exit 1; }
  if [ -n "$o" ]; then MADE[$1]=$o; else unset "MADE[$1]"; fi; }
dropmade() { local o rec=${MADE[$1]:-}; unset "MADE[$1]"; [[ "$rec" =~ ^[0-9]+$ ]] || return 0
  o=$(dboid "$1") || { echo "FAIL cleanup: $1 could not be checked; drop it by this exact name if it is this run's"; return 1; }
  [ "$o" = "$rec" ] || return 0   # gone, or another database of that name since: never dropped
  "${P[@]}" -d postgres -c "drop database if exists \"$1\" with (force)" > /dev/null 2>&1 && [ -z "$(dboid "$1")" ] \
    || { echo "FAIL cleanup: $1 could not be dropped; drop it by this exact name"; return 1; }; }
cleanup() { local rc=$? d; for d in "${!MADE[@]}"; do [ "$d" = "$ZPG_TEMPLATE" ] || dropmade "$d" || rc=1; done
  [ "$TPL_NEW" = 1 ] && { dropmade "$ZPG_TEMPLATE" || rc=1; }; kill "$ZLK_PID" 2> /dev/null; rm -f "${FPFAIL:-}"; exit $rc; }
trap cleanup EXIT
FPFAIL=$(mktemp)
finish() { [ -s "$FPFAIL" ] && bad "the structure fingerprint could not be read ($(sort -u "$FPFAIL" | head -3 | tr '\n' ' ')); every check comparing fingerprints is void"
  rm -f "$FPFAIL"; echo "$passes passed, $fails failed"; [ "$fails" = 0 ]; exit; }

F="$REPO/sql/zella_one_callback_per_transfer.sql"; RB="$REPO/sql/rollback/zella_one_callback_per_transfer_rollback.sql"
RB235="$REPO/sql/rollback/zella_tool_policy_shared_rollback.sql"; RB725="$REPO/sql/rollback/zella_callback_customer_rollback.sql"
S="public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)"
AW="migration = 'zella_one_callback_per_transfer' and signature = '$S'"
q() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "$1" 2>&1 | tail -1; }
md() { q "select md5(pg_get_functiondef('$S'::regprocedure))"; }
# the structure fingerprint of $DB. A psql that fails, or answers nothing, is never hashed (CodeAnt nitpick on #278: two
# failed fingerprints would hash alike and a rollback check would pass): it is recorded, and finish fails the run
# ("FAIL the structure fingerprint could not be read"); the value given back is unique, so it matches nothing
fp() { local out; if out=$("${P[@]}" -d "$DB" -f "$REPO/sql/live/fingerprint.sql" 2> /dev/null) && [ -n "$out" ]; then
    printf '%s\n' "$out" | md5sum | cut -c1-32
  else echo "$DB" >> "$FPFAIL"; echo "FP_FAILED_${RANDOM}_${RANDOM}_$(date +%s%N)"; fi; }
err() { "${P[@]}" -d "$DB" -f "$1" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p; t; s/^.*ERROR: .*/ERROR/p' | head -1; }
chain() { local f e; for f in "$@"; do e=$(err "$REPO/sql/$f.sql"); [ -z "$e" ] || { echo "$f:$e"; return; }; done; }
# the behavior test: its "<n> passed, <m> failed" line and its exit status (it fails at the end if any case failed)
beh() { local out rc; out=$("${P[@]}" -d "$DB" -f "$HERE/test.sql" 2>&1); rc=$?
  echo "$(echo "$out" | grep -m1 -xE '[0-9]+ passed, [0-9]+ failed' || echo 'no summary'), exit $rc"; }
b64() { q "select translate(encode(convert_to(pg_get_functiondef('$S'::regprocedure), 'UTF8'), 'base64'), E'\n', '')"; }
# production's state before #678 (whether or not sql/MANIFEST lists #678 and #725 yet), in a database this run claims
fresh() { local rc; "${P[@]}" -d postgres -c "create database \"$1\"" > /dev/null 2>&1 \
    || { echo "REFUSED: $1 could not be made (it may exist now); this suite uses only databases it creates" >&2; exit 1; }
  mark "$1"; DB=$1; "$REPO/tests/lib/build_live.sh" "$DB" --until zella_message_caller_match > /dev/null; rc=$?
  mark "$DB"; [ "$TPL_NEW" = 1 ] && mark "$ZPG_TEMPLATE"; [ $rc = 0 ] || { bad "build $1"; finish; }
  # a template this run made must be recorded, or a passing run would leave it behind (#740)
  [ "$TPL_NEW" = 0 ] || [ -n "${MADE[$ZPG_TEMPLATE]:-}" ] || { bad "the template $ZPG_TEMPLATE was made but not recorded; drop it by this exact name"; finish; }; }
CW="zella_admin_access_safety zella_live_switches zella_customer_timezone zella_reminder_times zella_usage_month zella_contact_window"

# contact window's function first (its #235 version's text is the "other accepted original" in the re-run check below)
MAIN=$DB; fresh "${MAIN}_w"
r=$(chain $CW zella_message_caller_match zella_callback_customer zella_tool_policy_shared)
[ -z "$r" ] && [ "$(md)" = 8786da222d317e0da57ee11fd81ede69 ] && ok "contact window, #678, #725 and #235: zella_create_callback 8786da22" || { bad "contact window chain: [$r] $(md)"; finish; }
CC_W=$(b64); W=$(fp)
[ -z "$(err "$F")" ] && [ -z "$(err "$F")" ] && [ "$(md)" = c4cf921172d62093c7d852a7f984dbca ] && ok "on it the file gives c4cf9211, twice" || bad "on contact window: $(err "$F") $(md)"
[ "$(beh)" = "20 passed, 0 failed, exit 0" ] && ok "every behavior case passes on contact window's version (20)" || bad "behavior on contact window: $(beh)"
[ -z "$(err "$RB")" ] && [ -z "$(err "$RB")" ] && [ "$(md)" = 8786da222d317e0da57ee11fd81ede69 ] && [ "$(fp)" = "$W" ] \
  && ok "and the rollback, twice, gives 8786da22 back exactly" || bad "rollback on contact window: $(err "$RB") $(md)"
dropmade "${MAIN}_w" || bad "cleanup of ${MAIN}_w"

fresh "$MAIN"
r=$(chain zella_message_caller_match zella_callback_customer); [ -z "$r" ] || { bad "production since 7 Dec 2026: $r"; finish; }
[ "$(md)" = da0bf254779526bd621399be81e823ed ] && ok "production now (#678, #725): zella_create_callback da0bf254" || { bad "base: $(md)"; finish; }
P0=$(fp)
[ "$(err "$F")" = VERSION_MISMATCH ] && [ "$(fp)" = "$P0" ] && [ "$(err "$RB")" = ROLLBACK_DRIFT ] && [ "$(fp)" = "$P0" ] \
  && ok "without #235 the file refuses (VERSION_MISMATCH) and so does the rollback (ROLLBACK_DRIFT), nothing changed" || bad "without #235: $(err "$F") / $(err "$RB")"
r=$(chain zella_tool_policy_shared); [ -z "$r" ] && [ "$(md)" = 9285ad0b3f7c8b23739b5e597fdc54fc ] && ok "with #235: 9285ad0b, the version this file is written for" || { bad "#235: [$r] $(md)"; finish; }
# #235's own test without this file runs main's exact checks (QA-2, backend review of #278): it passes as is, and fails
# when call a1's needs_human callback is deleted before its check (a mutation main's test catches)
TP="$REPO/tests/tool_policy_shared/test.sql"; MUT=$(mktemp)
awk '/the call.s one hand over callback may carry either/ && !d { print "  delete from public.callbacks where call_id = (select id from public.calls where external_call_id = '"'"'zt-call-a1'"'"') and reason = '"'"'needs_human'"'"';"; d = 1 } { print }' "$TP" > "$MUT"
o1=$("${P[@]}" -d "$DB" -f "$TP" 2>&1); r1=$?; o2=$("${P[@]}" -d "$DB" -f "$MUT" 2>&1); r2=$?; rm -f "$MUT"
[ $r1 = 0 ] && echo "$o1" | grep -q '^PASS one tool policy' && [ $r2 != 0 ] && echo "$o2" | grep -q 'no high priority callback for the transfer' \
  && ok "without this file #235's test runs main's checks: passes, and fails when a1's needs_human callback is deleted (mutation)" \
  || bad "#235's test without this file: rc $r1 / mutated rc $r2: $(echo "$o2" | grep -m1 ERROR)"
[[ "$(beh)" =~ ^[0-9]+\ passed,\ [1-9][0-9]*\ failed,\ exit\ [1-9] ]] && ok "without the file the behavior test fails ($(beh))" || bad "the behavior test passed without the file: $(beh)"
B=$(fp)
[[ "$("${P[@]}" -d "$DB" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] \
  && [[ "$("${P[@]}" -d "$DB" -c "set default_transaction_isolation = 'repeatable read'" -f "$RB" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fp)" = "$B" ] \
  && ok "the file and its rollback run only at read committed (ISOLATION_REQUIRED), nothing changed" || bad "isolation"
[ -z "$(err "$F")" ] && [ "$(md)" = f208fe14aa494a44690d4455b8d39ae8 ] && ok "applies: f208fe14" || bad "apply: $(err "$F") $(md)"
A=$(fp)
[ -z "$(err "$F")" ] && [ "$(fp)" = "$A" ] && ok "applies twice, same state" || bad "second apply: $(err "$F")"
[ "$(beh)" = "20 passed, 0 failed, exit 0" ] && ok "every behavior case passes (20)" || bad "behavior: $(beh)"
out=$("${P[@]}" -d "$DB" -f "$REPO/tests/tool_policy_shared/test.sql" 2>&1) && echo "$out" | grep -q '^PASS one tool policy' \
  && ok "#235's tool policy test passes with this file on top" || bad "tool policy test: $(echo "$out" | grep -m1 ERROR)"
# #725's callback key with this file on top: its behavior file, on a copy with main's callback scheduling edit (which
# it also needs; the copy is dropped right after)
C=${MAIN}_c
if "${P[@]}" -d postgres -c "create database \"$C\" template \"$MAIN\"" > /dev/null 2>&1; then mark "$C"; DB=$C
  r=$(chain zella_callback_scheduling_edit); out=$("${P[@]}" -d "$DB" -f "$REPO/tests/callback_customer/behavior.sql" 2>&1)
  [ -z "$r" ] && echo "$out" | grep -qx 'ALL PASSED' && ok "#725's callback key holds with this file on top: tests/callback_customer/behavior.sql ALL PASSED ($(echo "$out" | grep -c '^PASS ') checks)" \
    || bad "#725 behavior with this file: [$r] $(echo "$out" | grep -m1 -oE 'FAILED: .*|ERROR: .*')"
  DB=$MAIN; dropmade "$C" || bad "cleanup of $C"
else bad "#725 behavior: the copy $C could not be made (the check did not run)"; fi
[ "$(err "$RB235")" = ROLLBACK_DRIFT ] && [ "$(err "$RB725")" = ROLLBACK_DRIFT ] && [ "$(fp)" = "$A" ] \
  && ok "#235's and #725's rollbacks refuse while this file sits on top (ROLLBACK_DRIFT; newest first), nothing changed" || bad "older rollbacks: $(err "$RB235") / $(err "$RB725")"

# two sessions at once, in either order: the second waits for the first and lands on its callback (DB-8)
q "insert into public.businesses (id, name) values ('f4000000-0000-0000-0000-0000000000c1', 'Concurrent C');
   insert into public.calls (business_id, direction, status, external_call_id, from_number) values
     ('f4000000-0000-0000-0000-0000000000c1', 'inbound', 'answered', 'zt-cc-1', '+15555550161'),
     ('f4000000-0000-0000-0000-0000000000c1', 'inbound', 'answered', 'zt-cc-2', '+15555550162')" > /dev/null
cb() { # external call id, number, reason, priority, summary
  echo "select public.zella_create_callback('f4000000-0000-0000-0000-0000000000c1', '$2', '$3', '$4', '$5', null, null,
    (select id from public.calls where external_call_id = '$1'), null, 'system', null)"; }
race() { # external call id, number, first reason, first priority, second reason, second priority
  { echo "begin;"; cb "$1" "$2" "$3" "$4" "First writer"; echo "; select pg_sleep(2); commit;"; } | "${P[@]}" -d "$DB" -f - > /dev/null &
  local first=$! t0 waited got; sleep 0.5
  t0=$(date +%s%N); cb "$1" "$2" "$5" "$6" "Second writer" | "${P[@]}" -d "$DB" -f - > /dev/null; waited=$(( ($(date +%s%N) - t0) / 1000000 ))
  wait "$first"
  got=$(q "select count(*) || ':' || min(priority) || ':' || bool_and(coalesce(note, '') ilike '%writer%')
    from public.callbacks b join public.calls c on c.id = b.call_id where c.external_call_id = '$1' and b.status not in ('completed', 'cancelled', 'needs_review')")
  [ "$got" = "1:urgent:true" ] && [ "$waited" -ge 1000 ] && ok "two sessions at once, $3 first: one open urgent callback (the second waited $waited ms)" \
    || bad "two sessions at once ($3 first): $got, waited $waited ms"; }
race zt-cc-1 +15555550161 transfer_failed urgent needs_human high
race zt-cc-2 +15555550162 needs_human high transfer_failed urgent
q "delete from public.staff_notifications where business_id = 'f4000000-0000-0000-0000-0000000000c1';
   delete from public.callbacks where business_id = 'f4000000-0000-0000-0000-0000000000c1';
   delete from public.calls where business_id = 'f4000000-0000-0000-0000-0000000000c1';
   delete from public.businesses where id = 'f4000000-0000-0000-0000-0000000000c1'" > /dev/null
[ "$(fp)" = "$A" ] || bad "the race's rows were not cleaned up"

# the archived original (rollback hardening): a re-run and the rollback run or keep it only when it is exactly the
# original paired with this version; each refusal changes nothing
q "update public.zella_function_archive set migration = 'zz_hidden' where $AW" > /dev/null; f0=$(fp)
e1=$(err "$F"); e2=$(err "$RB"); f1=$(fp)
q "update public.zella_function_archive set migration = 'zella_one_callback_per_transfer' where migration = 'zz_hidden' and signature = '$S'" > /dev/null
[ "$e1" = VERSION_MISMATCH ] && [ "$e2" = ROLLBACK_ARCHIVE_MISSING ] && [ "$f1" = "$f0" ] && [ "$(md)" = f208fe14aa494a44690d4455b8d39ae8 ] \
  && ok "archive row missing: a re-run stops (VERSION_MISMATCH), the rollback stops (ROLLBACK_ARCHIVE_MISSING), nothing changed" || bad "archive missing: [$e1] [$e2]"
q "update public.zella_function_archive set definition = definition || ' ' where $AW" > /dev/null; f0=$(fp)
e1=$(err "$F"); e2=$(err "$RB"); f1=$(fp)
q "update public.zella_function_archive set definition_md5 = md5(definition) where $AW" > /dev/null; g0=$(fp)
e3=$(err "$F"); e4=$(err "$RB"); g1=$(fp)
q "update public.zella_function_archive set definition = left(definition, length(definition) - 1) where $AW;
   update public.zella_function_archive set definition_md5 = md5(definition) where $AW" > /dev/null
[ "$e1$e3" = VERSION_MISMATCHVERSION_MISMATCH ] && [ "$e2$e4" = ROLLBACK_DRIFTROLLBACK_DRIFT ] && [ "$f1" = "$f0" ] && [ "$g1" = "$g0" ] && [ "$(md)" = f208fe14aa494a44690d4455b8d39ae8 ] \
  && ok "archived text altered (with or without a matching stored md5): a re-run stops (VERSION_MISMATCH), the rollback stops (ROLLBACK_DRIFT), nothing changed" \
  || bad "archive altered: [$e1] [$e2] [$e3] [$e4]"
q "update public.zella_function_archive set migration = 'zz_hidden' where $AW;
   insert into public.zella_function_archive (migration, signature, definition, definition_md5)
   select 'zella_one_callback_per_transfer', '$S', t, md5(t) from (select convert_from(decode('$CC_W', 'base64'), 'UTF8') t) x" > /dev/null; f0=$(fp)
e1=$(err "$F"); e2=$(err "$RB"); f1=$(fp)
q "delete from public.zella_function_archive where $AW;
   update public.zella_function_archive set migration = 'zella_one_callback_per_transfer' where migration = 'zz_hidden' and signature = '$S'" > /dev/null
[ "$e1" = VERSION_MISMATCH ] && [ "$e2" = ROLLBACK_DRIFT ] && [ "$f1" = "$f0" ] && [ "$(fp)" = "$A" ] \
  && ok "archive holding the other accepted original (8786da22, whole): a re-run stops (VERSION_MISMATCH), the rollback (ROLLBACK_DRIFT), nothing changed" \
  || bad "archive other original: [$e1] [$e2]"

[ -z "$(err "$RB")" ] && [ "$(md)" = 9285ad0b3f7c8b23739b5e597fdc54fc ] && [ "$(fp)" = "$B" ] \
  && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_one_callback_per_transfer'")" = 0 ] \
  && ok "the rollback gives 9285ad0b back exactly (structure fingerprint) and leaves no archive row" || bad "rollback: $(err "$RB") $(md)"
[ -z "$(err "$RB")" ] && [ "$(fp)" = "$B" ] && ok "the rollback runs twice" || bad "second rollback: $(err "$RB")"
[[ "$(beh)" =~ ^[0-9]+\ passed,\ [1-9][0-9]*\ failed,\ exit\ [1-9] ]] && ok "after the rollback the behavior test fails again" || bad "behavior after the rollback: $(beh)"
[ -z "$(err "$F")" ] && [ "$(fp)" = "$A" ] && ok "applies again after the rollback, same state" || bad "re-apply: $(err "$F")"

# production's order (docs/admin/deploy-order.txt): production now (#678, #725), the live switches chain, contact window
# (3a3e563f), #235 (8786da22), this file (c4cf9211). Main's sql/zella_contact_window.sql does not accept production's
# zella_create_callback (da0bf254) until #731 merges; until then this path is reported NOT RUN, never passed.
# ZCONTACT_WINDOW_FILE runs it with another contact window file (for example #731's) before that.
CWF=${ZCONTACT_WINDOW_FILE:-$REPO/sql/zella_contact_window.sql}
dropmade "$MAIN" || bad "cleanup of $MAIN"; fresh "${MAIN}_w"
r=$(chain zella_message_caller_match zella_callback_customer ${CW% zella_contact_window})
[ -z "$r" ] || { bad "production order, before contact window: $r"; finish; }
e=$(err "$CWF")
if [ "$e" = VERSION_MISMATCH ] && [ -z "${ZCONTACT_WINDOW_FILE:-}" ]; then
  echo "NOT RUN production order: main's sql/zella_contact_window.sql does not accept production's zella_create_callback yet (#731); set ZCONTACT_WINDOW_FILE to #731's file, or rerun once it merges"
elif [ -n "$e" ] || [ "$(md)" != 3a3e563f928e427288c628068d48d32d ]; then bad "production order: contact window: [$e] $(md)"
else
  r=$(chain zella_tool_policy_shared); W=$(fp)
  [ -z "$r" ] && [ "$(md)" = 8786da222d317e0da57ee11fd81ede69 ] && [ -z "$(err "$F")" ] && [ "$(md)" = c4cf921172d62093c7d852a7f984dbca ] \
    && [ "$(beh)" = "20 passed, 0 failed, exit 0" ] && ok "production order: 3a3e563f, then #235 8786da22, then this file c4cf9211; every behavior case passes" \
    || bad "production order: [$r] $(md) $(beh)"
  [ -z "$(err "$RB")" ] && [ "$(md)" = 8786da222d317e0da57ee11fd81ede69 ] && [ "$(fp)" = "$W" ] && ok "production order: the rollback gives 8786da22 back exactly" || bad "production order rollback: $(err "$RB") $(md)"
fi
finish
