#!/usr/bin/env bash
# sql/zella_one_callback_per_transfer.sql (owner decision D-95, AI-20) on ISOLATED copies of production's database
# (tests/lib/build_live.sh) with what production has since 7 Dec 2026 (#678 sql/zella_message_caller_match.sql, then
# #725 sql/zella_callback_customer.sql) and #235's sql/zella_tool_policy_shared.sql, the version this file builds on.
# Never production (QA-1). Made up data (SEC-4); nothing is sent and no call is made (NN-3). Checks:
#   - the behavior test (test.sql) fails without the file;
#   - the file refuses any isolation level but read committed, changing nothing;
#   - on production's function with #725 and #235 (zella_create_callback 9285ad0b) the file gives b4101afb, twice;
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
#   - on contact window's function (#725 and #235 on it: 8786da22) the file gives 2390e0c9, the behavior cases pass,
#     and the rollback gives 8786da22 back exactly;
#   - without this file #235's test runs main's exact checks (it passes, and a mutation deleting a1's callback fails it);
#   - production's order (#678, #725, the live switches chain, #731's contact window, #235, this file): 3a3e563f,
#     8786da22, 2390e0c9; reported NOT RUN while main's contact window file can't apply on production's function.
# Test databases (handoff rule 8): run-unique names by default (ZTEST_DB, plus _w and _c; the template ZPG_TEMPLATE),
# claimed for the whole run through tests/lib/name_claim.sh (#740; below), the template's whether or not it exists. A
# structure fingerprint that can't be read fails the run (tests/one_callback_per_transfer/harness_test.sh checks both,
# CodeAnt on #278).
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
ZSFX="$$_$RANDOM"; DB=${ZTEST_DB:-zt1cb_$ZSFX}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zt1cb_tpl_$ZSFX}
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
# $1 a name: its OID, or nothing when there is no such database; fails when the lookup itself failed
dboid() { "${P[@]}" -d postgres -c "select oid from pg_database where datname = '$1'"; }
# The database and the template are claimed for the whole run by tests/lib/name_claim.sh (#740): its isolation check
# first; a name another run holds is refused, the template's whether or not it exists; a stale template passed in is
# refused, never rebuilt. This suite's two other databases (_w and _c) are claimed on the library's own claim session,
# whether or not they exist, and refused when they exist, so tests/lib/build_live.sh sees all four held by that live
# session. Every database this run makes is recorded by its OID right after its build or copy; only those are dropped, the
# OID checked and the drop done in one step (zclaim_drop); a failed drop fails the run.
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
EXTRA=("${DB}_w" "${DB}_c")
for n in "${EXTRA[@]}"; do
  [[ "$n" =~ ^z[a-z0-9_]{1,40}$ ]] && [ "$n" != "$ZPG_TEMPLATE" ] || { echo "REFUSED: '$n' is not a test database name, or it is the template" >&2; exit 1; }
  zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1
  got=$(zclaim_ask "select pg_try_advisory_lock(hashtextextended('zella_test_db:' || '$n', 0));") \
    || { echo "REFUSED: the claim session stopped answering while claiming $n" >&2; exit 1; }
  [ "$got" = t ] || { echo "REFUSED: another run is using the name $n (set ZTEST_DB to a new name)" >&2; exit 1; }
  o=$(dboid "$n") || { echo "REFUSED: could not check whether database $n exists; nothing was dropped or made" >&2; exit 1; }
  [ -z "$o" ] || { echo "REFUSED: $n already exists; this suite uses only databases it makes (set ZTEST_DB to a new name)" >&2; exit 1; }
done
export ZELLA_NAME_CLAIMED="$ZELLA_NAME_CLAIMED ${EXTRA[*]}"
TPL_NEW=$ZCLAIM_TPL_NEW
# The extra databases' OIDs go to the run's OID record ($ZCLAIM_OIDS: "<name> <oid>" lines, the last one of a name
# counts), the record tests/lib/build_live.sh writes each claimed database to the moment it has made it. So an extra
# that build_live.sh made is dropped at exit even when the run stops before its own lookup (reviews of #292: the extras
# were recorded only by that lookup). The run's own lookups are made under the claim, as zclaim_record does: the claim
# session is seen holding the names before and after, else nothing is recorded and the run fails. A drop writes
# "<name> -" (nothing of this run's under the name any more).
xrec() { local n o r=""; while read -r n o; do [ "$n" = "$1" ] && r=$o; done < "$ZCLAIM_OIDS"; [[ "$r" =~ ^[0-9]+$ ]] && echo "$r"; return 0; }
mark() { local o
  if [ "$1" = "$DB_MAIN" ] || [ "$1" = "$ZPG_TEMPLATE" ]; then zclaim_record; return 0; fi
  zclaim_alive || { zclaim_fail "the session holding this run's name claims has ended; $1 is not recorded as this run's"; exit 1; }
  o=$(dboid "$1") || { echo "FAIL $1: its OID could not be read; the exit cleanup drops it if this run made it"; exit 1; }
  zclaim_alive || { zclaim_fail "the session holding this run's name claims ended during the lookup; $1 is not recorded as this run's"; exit 1; }
  [ -z "$o" ] || echo "$1 $o" >> "$ZCLAIM_OIDS"; }
# Drops go straight to the library's zclaim_drop (#288: no drop helper of a suite's own; the OID checked and the drop
# done in one step), with the OID from the run's record (#292). An extra with no recorded OID is looked up by name only
# while the claim is held (its name didn't exist when this run claimed it), else left alone. A drop failed when the
# library recorded a new failure; after it, "<name> -" goes to the record (nothing of this run's under the name).
zfails() { wc -l < "$ZCLAIM_FAILS"; }
zclaim_on_exit() { local d rec a n0 r=0
  for d in "${EXTRA[@]}"; do
    rec=$(xrec "$d"); a=0; zclaim_alive && a=1
    [[ "$rec" =~ ^[0-9]+$ ]] || [ "$a" = 1 ] || continue
    n0=$(zfails); zclaim_drop "$d" "$rec" "$a"; echo "$d -" >> "$ZCLAIM_OIDS"; [ "$(zfails)" = "$n0" ] || r=1
  done
  rm -f "${FPFAIL:-}"; return $r; }
DB_MAIN=$DB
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
# build_live.sh makes the database itself (since #288 it refuses to build over a database it wasn't told is the
# caller's), only where none is: a name this run claimed and holds, absent until now (each is dropped before it is
# built again). Its OID is recorded right after the build, whether or not it passed
fresh() { local rc o; o=$(dboid "$1") || { echo "REFUSED: could not check whether $1 exists; nothing was made" >&2; exit 1; }
  [ -z "$o" ] || { echo "REFUSED: $1 exists now; this suite uses only databases it creates" >&2; exit 1; }
  DB=$1; "$REPO/tests/lib/build_live.sh" "$DB" --until zella_message_caller_match > /dev/null; rc=$?
  mark "$DB"; zclaim_record; [ $rc = 0 ] || { bad "build $1"; finish; }
  # a template this run made must be recorded, or a passing run would leave it behind (#740)
  [ "$TPL_NEW" = 0 ] || [ -n "$ZCLAIM_TPL_OID" ] || { bad "the template $ZPG_TEMPLATE was made but not recorded; drop it by this exact name"; finish; }; }
CW="zella_admin_access_safety zella_live_switches zella_customer_timezone zella_reminder_times zella_usage_month zella_contact_window"

# contact window's function first (its #235 version's text is the "other accepted original" in the re-run check below)
MAIN=$DB; fresh "${MAIN}_w"
r=$(chain $CW zella_message_caller_match zella_callback_customer zella_tool_policy_shared)
[ -z "$r" ] && [ "$(md)" = 8786da222d317e0da57ee11fd81ede69 ] && ok "contact window, #678, #725 and #235: zella_create_callback 8786da22" || { bad "contact window chain: [$r] $(md)"; finish; }
CC_W=$(b64); W=$(fp)
[ -z "$(err "$F")" ] && [ -z "$(err "$F")" ] && [ "$(md)" = 2390e0c9ea43b34471c738d53e7aa705 ] && ok "on it the file gives 2390e0c9, twice" || bad "on contact window: $(err "$F") $(md)"
[ "$(beh)" = "23 passed, 0 failed, exit 0" ] && ok "every behavior case passes on contact window's version (23)" || bad "behavior on contact window: $(beh)"
[ -z "$(err "$RB")" ] && [ -z "$(err "$RB")" ] && [ "$(md)" = 8786da222d317e0da57ee11fd81ede69 ] && [ "$(fp)" = "$W" ] \
  && ok "and the rollback, twice, gives 8786da22 back exactly" || bad "rollback on contact window: $(err "$RB") $(md)"
n0=$(zfails); zclaim_drop "${MAIN}_w" "$(xrec "${MAIN}_w")" 1; echo "${MAIN}_w -" >> "$ZCLAIM_OIDS"; [ "$(zfails)" = "$n0" ] || bad "cleanup of ${MAIN}_w"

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
[ -z "$(err "$F")" ] && [ "$(md)" = b4101afb7bd7287d40e8f73e877719b4 ] && ok "applies: b4101afb" || bad "apply: $(err "$F") $(md)"
A=$(fp)
[ -z "$(err "$F")" ] && [ "$(fp)" = "$A" ] && ok "applies twice, same state" || bad "second apply: $(err "$F")"
[ "$(beh)" = "23 passed, 0 failed, exit 0" ] && ok "every behavior case passes (23)" || bad "behavior: $(beh)"
out=$("${P[@]}" -d "$DB" -f "$REPO/tests/tool_policy_shared/test.sql" 2>&1) && echo "$out" | grep -q '^PASS one tool policy' \
  && ok "#235's tool policy test passes with this file on top" || bad "tool policy test: $(echo "$out" | grep -m1 ERROR)"
# #725's callback key with this file on top: its behavior file, on a copy with main's callback scheduling edit (which
# it also needs; the copy is dropped right after)
C=${MAIN}_c
if "${P[@]}" -d postgres -c "create database \"$C\" template \"$MAIN\"" > /dev/null 2>&1; then mark "$C"; DB=$C
  r=$(chain zella_callback_scheduling_edit); out=$("${P[@]}" -d "$DB" -f "$REPO/tests/callback_customer/behavior.sql" 2>&1)
  [ -z "$r" ] && echo "$out" | grep -qx 'ALL PASSED' && ok "#725's callback key holds with this file on top: tests/callback_customer/behavior.sql ALL PASSED ($(echo "$out" | grep -c '^PASS ') checks)" \
    || bad "#725 behavior with this file: [$r] $(echo "$out" | grep -m1 -oE 'FAILED: .*|ERROR: .*')"
  DB=$MAIN; n0=$(zfails); zclaim_drop "$C" "$(xrec "$C")" 1; echo "$C -" >> "$ZCLAIM_OIDS"; [ "$(zfails)" = "$n0" ] || bad "cleanup of $C"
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
[ "$e1" = VERSION_MISMATCH ] && [ "$e2" = ROLLBACK_ARCHIVE_MISSING ] && [ "$f1" = "$f0" ] && [ "$(md)" = b4101afb7bd7287d40e8f73e877719b4 ] \
  && ok "archive row missing: a re-run stops (VERSION_MISMATCH), the rollback stops (ROLLBACK_ARCHIVE_MISSING), nothing changed" || bad "archive missing: [$e1] [$e2]"
q "update public.zella_function_archive set definition = definition || ' ' where $AW" > /dev/null; f0=$(fp)
e1=$(err "$F"); e2=$(err "$RB"); f1=$(fp)
q "update public.zella_function_archive set definition_md5 = md5(definition) where $AW" > /dev/null; g0=$(fp)
e3=$(err "$F"); e4=$(err "$RB"); g1=$(fp)
q "update public.zella_function_archive set definition = left(definition, length(definition) - 1) where $AW;
   update public.zella_function_archive set definition_md5 = md5(definition) where $AW" > /dev/null
[ "$e1$e3" = VERSION_MISMATCHVERSION_MISMATCH ] && [ "$e2$e4" = ROLLBACK_DRIFTROLLBACK_DRIFT ] && [ "$f1" = "$f0" ] && [ "$g1" = "$g0" ] && [ "$(md)" = b4101afb7bd7287d40e8f73e877719b4 ] \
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
# (3a3e563f), #235 (8786da22), this file (2390e0c9). Main's sql/zella_contact_window.sql does not accept production's
# zella_create_callback (da0bf254) until #731 merges; until then this path is reported NOT RUN, never passed.
# ZCONTACT_WINDOW_FILE runs it with another contact window file (for example #731's) before that.
CWF=${ZCONTACT_WINDOW_FILE:-$REPO/sql/zella_contact_window.sql}
n0=$(zfails); [ -z "$ZCLAIM_DB_OID" ] || zclaim_drop "$MAIN" "$ZCLAIM_DB_OID" 1; ZCLAIM_DB_OID=""; [ "$(zfails)" = "$n0" ] || bad "cleanup of $MAIN"; fresh "${MAIN}_w"
r=$(chain zella_message_caller_match zella_callback_customer ${CW% zella_contact_window})
[ -z "$r" ] || { bad "production order, before contact window: $r"; finish; }
e=$(err "$CWF")
if [ "$e" = VERSION_MISMATCH ] && [ -z "${ZCONTACT_WINDOW_FILE:-}" ]; then
  echo "NOT RUN production order: main's sql/zella_contact_window.sql does not accept production's zella_create_callback yet (#731); set ZCONTACT_WINDOW_FILE to #731's file, or rerun once it merges"
elif [ -n "$e" ] || [ "$(md)" != 3a3e563f928e427288c628068d48d32d ]; then bad "production order: contact window: [$e] $(md)"
else
  r=$(chain zella_tool_policy_shared); W=$(fp)
  [ -z "$r" ] && [ "$(md)" = 8786da222d317e0da57ee11fd81ede69 ] && [ -z "$(err "$F")" ] && [ "$(md)" = 2390e0c9ea43b34471c738d53e7aa705 ] \
    && [ "$(beh)" = "23 passed, 0 failed, exit 0" ] && ok "production order: 3a3e563f, then #235 8786da22, then this file 2390e0c9; every behavior case passes" \
    || bad "production order: [$r] $(md) $(beh)"
  [ -z "$(err "$RB")" ] && [ "$(md)" = 8786da222d317e0da57ee11fd81ede69 ] && [ "$(fp)" = "$W" ] && ok "production order: the rollback gives 8786da22 back exactly" || bad "production order rollback: $(err "$RB") $(md)"
fi
finish
