#!/usr/bin/env bash
# sql/zella_payment_stop_writes.sql (R12b) on top of #727 (owner decision D-258, 7 Dec 2026): #727 (applied to production
# 7 Dec 2026, card 727-1) created public.payment_stop_tables with its one row (zella_sms_stop_line_days, not guarded).
# This file used to adopt that list and its rollback dropped it whatever made it, so #727's own exact rollback then
# refused (ROLLBACK_DRIFT; NN-10). On ISOLATED copies of production's database (tests/lib/build_live.sh) with #678,
# #725 and #727 (fake vault secret), then what this file needs (admin access safety, live switches, platform approvers,
# the invitation email gate, R12a). Never production (QA-1). Made up data (SEC-4); nothing is sent (NN-3). Checks:
#   - over #727's list the file applies, twice: #727's row kept exactly, this file's rows added, the guard on its tables;
#   - its rollback (twice) removes only the rows it added and keeps #727's list and row: the structure and the list are
#     exactly as before it; while live switches sits on top of #727 (main's since #730), #727's rollback refuses
#     (ROLLBACK_DRIFT), changing nothing; with #727 on top (live switches, then #727), after this file's apply and
#     rollback #727's own rollback runs (it found its list and row as it made them);
#   - the file applies again after its rollback, same state;
#   - a row in the list for one of this file's tables with other values stops the file (VERSION_MISMATCH), nothing changed;
#   - the other order (this file makes the list, then #727 adds its row): rolled back newest first, the list goes with
#     this file's rollback once empty, and the structure is exactly as before both; rolled back out of order (this file
#     first), the list stays with #727's row and #727 now owns it, so #727's rollback then drops it: the structure is
#     exactly as before both, no empty list left behind;
#   - a writer holding a guarded table (calls, on the voice path): the file and its rollback each stop within the 5 second
#     lock timeout, changing nothing (SCL-4, backend review of #735);
#   - with #726's merge ledger (sql/zella_merge_ledger.sql) applied, its table zella_customer_merges is in the list (not
#     guarded: only zella_merge_customers writes it, a record of another write) and the rollback removes that row only;
#     applied after this file, running the file again lists it; once the ledger is rolled back, running the file again
#     removes that row (this file's, its table gone), and a row for a missing table that this file didn't add still
#     stops it.
#   ZPSW_LIVE_SWITCHES (default sql/zella_live_switches.sql) names the live switches file, for
#   tests/payment_stop_writes/ls_order_test.sh only.
#   ZTEST_DB (default zpsw727_$$) and ZPG_TEMPLATE (default zlive) choose the names; every database made here is dropped,
#   and only those (by OID): a ZTEST_DB, or a name derived from it, that already exists is refused up front.
#   Not supported: two runs at once with the same ZTEST_DB. The default names are run-unique (<pid>), so this only
#   happens when one is set by hand; build_live.sh drops and rebuilds a name, and a database is dropped by name after
#   its OID is checked, so two runs sharing a name could still remove each other's database.
# Base: tests/lib/build_live.sh --until zella_message_caller_match, production's state before #678, whether sql/MANIFEST
# lists #678, #725 and #727 yet (#729) or not; the files after it are applied here, in the order each check names.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZTEST_DB:-zpsw727_$$}
# the suite makes databases named ZTEST_DB plus a suffix of up to 3 characters (_o2, _g2): a name too long for them is
# refused here, before anything is built or dropped, never halfway through (CodeAnt on #735)
SUFFIX_MAX=3; MAIN=$DB   # every derived name is MAIN plus one suffix, never a suffix on another derived name
[[ "$DB" =~ ^z[a-z0-9_]{1,$((40 - SUFFIX_MAX))}$ ]] || { echo "REFUSED: ZTEST_DB is too long or not a test database name: '$DB' (z..., lower case, at most $((41 - SUFFIX_MAX)) characters: this suite adds suffixes of up to $SUFFIX_MAX)" >&2; exit 1; }
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
F="$REPO/sql/zella_payment_stop_writes.sql"; RB="$REPO/sql/rollback/zella_payment_stop_writes_rollback.sql"
SL="$REPO/sql/zella_sms_stop_line.sql"; SLR="$REPO/sql/rollback/zella_sms_stop_line_rollback.sql"; LS="${ZPSW_LIVE_SWITCHES:-$REPO/sql/zella_live_switches.sql}"
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
# every database this run makes is recorded by its OID once it exists, and only that very database is dropped (the
# MADE/dropmade pattern of tests/security/run.sh): a name that already exists is refused, never dropped or rebuilt
# (CodeAnt on #735). Each name is taken with create database, which fails when it exists, before it is built
declare -A MADE=()
dboid() { "${P[@]}" -d postgres -c "select oid from pg_database where datname = '$1'"; }
mark() { local o; o=$(dboid "$1") || { echo "FAIL $1: its OID could not be read; if this run made it, drop it by this exact name"; exit 1; }
  if [ -n "$o" ]; then MADE[$1]=$o; else unset "MADE[$1]"; fi; }
claim() { zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$1" || exit 1
  [ -z "$(dboid "$1")" ] && "${P[@]}" -d postgres -c "create database \"$1\"" > /dev/null 2>&1 \
    || { echo "REFUSED: $1 already exists (or could not be made); this suite uses only databases it creates: set ZTEST_DB to a new name" >&2; exit 1; }
  mark "$1"; }
dropmade() { local o rec=${MADE[$1]:-}; [[ "$rec" =~ ^[0-9]+$ ]] || { unset "MADE[$1]"; return 0; }
  o=$(dboid "$1") || { echo "FAIL cleanup: $1 could not be checked; drop it by this exact name if it is this run's"; return 1; }
  [ "$o" = "$rec" ] || { unset "MADE[$1]"; return 0; }   # gone, or another database of that name since: never dropped
  "${P[@]}" -d postgres -c "drop database if exists \"$1\" with (force)" > /dev/null 2>&1 && [ -z "$(dboid "$1")" ] \
    || { echo "FAIL cleanup: $1 could not be dropped; drop it by this exact name"; return 1; }
  unset "MADE[$1]"; }   # the record goes only once the database is gone, so a failed drop is tried again
trap 'rc=$?; for d in "${!MADE[@]}"; do dropmade "$d" || rc=1; done; exit $rc' EXIT
# every name this run will make, checked before anything is built: a name too long or one that already exists stops
# the suite here, never halfway
for n in "$MAIN" "${MAIN}_l" "${MAIN}_o" "${MAIN}_o2" "${MAIN}_w" "${MAIN}_g" "${MAIN}_g2"; do
  zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1
  [ -z "$(dboid "$n")" ] || { echo "REFUSED: $n already exists; this suite uses only databases it creates: set ZTEST_DB to a new name" >&2; exit 1; }
done
finish() { echo "$passes passed, $fails failed"; [ "$fails" = 0 ]; exit; }
err() { "${P[@]}" -d "$DB" -f "$1" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p; t; s/^.*ERROR: .*/ERROR/p' | head -1; }
rb() { "$REPO/sql/rollback/run.sh" "$1" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p; t; s/^.*ERROR: .*/ERROR/p' | head -1; }
q() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "$1" 2>&1 | tail -1; }
fp() { "${P[@]}" -d "$DB" -f "$REPO/sql/live/fingerprint.sql" | md5sum; }
s() { echo "$REPO/sql/$1.sql"; }
chain() { for f in "$@"; do e=$(err "$(s "$f")"); [ -z "$e" ] || { echo "$f:$e"; return; }; done; }
LIST="select count(*) || ':' || coalesce(md5(string_agg(table_name || ':' || guarded || ':' || why, ',' order by table_name)), '') from public.payment_stop_tables"
ROW727="select coalesce((select guarded || ':' || why from public.payment_stop_tables where table_name = 'zella_sms_stop_line_days'), 'none')"
HAS="select to_regclass('public.payment_stop_tables') is not null"
fresh() { claim "$1"; DB=$1; "$REPO/tests/lib/build_live.sh" "$DB" --until zella_message_caller_match > /dev/null; local rc=$?
  mark "$DB"; [ $rc = 0 ] || { bad "build $1"; finish; }
  r=$(chain zella_message_caller_match zella_callback_customer zella_admin_access_safety); [ -z "$r" ] || { bad "base: $r"; finish; }
  q "insert into vault.secrets (name, secret) values ('zella_contact_hash_key', 'test-secret-contact-key')" > /dev/null
  [ -z "$(err "$(s zella_contact_key)")" ] || { bad "contact key"; finish; }; }
PRE="zella_platform_approvers zella_invite_email_gate zella_payment_stop"

# production's order: #727 (it makes the list), then live switches and the rest, then this file
fresh "$DB"
[ -z "$(err "$SL")" ] || { bad "#727"; finish; }
# the order is chosen on what this tree's live switches file is written to accept, never on whether its apply happened to
# fail (CodeAnt on #738): since #730 it takes #727's zella_prepare_sms (a5e0c67e) as an exact pair, so in production's
# order it must apply on top of #727, and any failure there fails the suite (tests/payment_stop_writes/ls_order_test.sh).
# Only a file written before #730 (no a5e0c67e) goes the other way: live switches first, then #727 (same functions)
if grep -q a5e0c67e3eb9bcaa1ad88f13380860f0 "$LS"; then
  LS_ON_727=yes; e=$(err "$LS"); [ -z "$e" ] || { bad "live switches on top of #727 (production's order): $e"; finish; }
else
  LS_ON_727=no; [ -z "$(rb "$SLR")" ] && [ -z "$(err "$LS")" ] && [ -z "$(err "$SL")" ] || { bad "live switches and #727"; finish; }
fi
r=$(chain $PRE); [ -z "$r" ] || { bad "prerequisites: $r"; finish; }
[ "$(q "$ROW727")" = "false:written by the server, or a record of another write" ] && [ "$(q "$LIST" | cut -d: -f1)" = 1 ] \
  && ok "base: #727's list with its one row (zella_sms_stop_line_days, not guarded)" || { bad "base list: $(q "$LIST")"; finish; }
B=$(fp); BL=$(q "$LIST")
[ -z "$(err "$F")" ] && [ "$(q "$ROW727")" = "false:written by the server, or a record of another write" ] && [ "$(q "$LIST" | cut -d: -f1)" -gt 100 ] \
  && [ "$(q "select count(*) from pg_trigger where tgname = 'zella_payment_stop_guard' and not tgisinternal")" -gt 50 ] \
  && ok "applies over #727's list: #727's row kept exactly, $(q "$LIST" | cut -d: -f1) rows, the guard on $(q "select count(*) from pg_trigger where tgname = 'zella_payment_stop_guard' and not tgisinternal") tables" || bad "apply: $(err "$F") $(q "$LIST")"
A=$(fp); AL=$(q "$LIST")
[ -z "$(err "$F")" ] && [ "$(fp)" = "$A" ] && [ "$(q "$LIST")" = "$AL" ] && ok "applies twice, same state" || bad "second apply: $(err "$F")"
[ -z "$(rb "$RB")" ] && [ "$(q "$HAS")" = t ] && [ "$(q "$LIST")" = "$BL" ] && [ "$(fp)" = "$B" ] \
  && ok "its rollback removes only its own rows: #727's list and row stay, the structure is exactly as before it" || bad "rollback: $(rb "$RB") has=$(q "$HAS") list=$(q "$LIST")"
[ -z "$(rb "$RB")" ] && [ "$(fp)" = "$B" ] && [ "$(q "$LIST")" = "$BL" ] && ok "its rollback runs twice" || bad "second rollback: $(rb "$RB")"
[ -z "$(err "$F")" ] && [ "$(fp)" = "$A" ] && [ "$(q "$LIST")" = "$AL" ] && ok "applies again after its rollback, same state" || bad "re-apply: $(err "$F")"
[ -z "$(rb "$RB")" ] || bad "rollback before #727's"
if [ "$LS_ON_727" = yes ]; then
  # live switches (main's since #730) sits on top of #727 here: #727's rollback refuses (newest first), changing nothing
  e=$(rb "$SLR"); [ "$e" = ROLLBACK_DRIFT ] && [ "$(fp)" = "$B" ] && [ "$(q "$LIST")" = "$BL" ] \
    && ok "with live switches on top of #727, #727's rollback refuses (ROLLBACK_DRIFT), changing nothing" || bad "#727's rollback under live switches: [$e]"
  # #727's own rollback after this file's apply and rollback, on a copy where #727 is on top (live switches, then #727)
  L=${MAIN}_l; fresh "$L"
  r=$(chain zella_live_switches); [ -z "$r" ] && [ -z "$(err "$SL")" ] || { bad "live switches, then #727: $r $(err "$SL")"; finish; }
  r=$(chain $PRE); [ -z "$r" ] || { bad "prerequisites (#727 on top): $r"; finish; }
  LB=$(q "$LIST"); LF=$(fp)
  # this file's apply and rollback leave the structure exactly as before it, as on the main copy (tenant review on #738)
  [ -z "$(err "$F")" ] && [ -z "$(rb "$RB")" ] && [ "$(q "$LIST")" = "$LB" ] && [ "$(fp)" = "$LF" ] \
    || bad "#727 on top: apply and rollback: $(err "$F") $(q "$LIST") (structure $( [ "$(fp)" = "$LF" ] && echo exact || echo changed))"
fi
e=$(rb "$SLR"); [ -z "$e" ] && [ "$(q "$HAS")" = f ] && ok "#727's own rollback runs after this file's apply and rollback, and the list it made goes with it" || bad "#727's rollback after this file's apply and rollback: [$e] has=$(q "$HAS")"
[ -z "$(err "$SL")" ] || bad "#727 again"
if [ "$LS_ON_727" = yes ]; then dropmade "$L" || bad "cleanup of $L"; DB=$MAIN; fi
# a row for one of this file's tables with other values: refused, nothing changed
q "insert into public.payment_stop_tables (table_name, guarded, why) values ('customers', false, 'paying and billing')" > /dev/null
X=$(fp); XL=$(q "$LIST")
[ "$(err "$F")" = VERSION_MISMATCH ] && [ "$(fp)" = "$X" ] && [ "$(q "$LIST")" = "$XL" ] && ok "a listed row with other values than this file's stops it (VERSION_MISMATCH), nothing changed" || bad "different row: $(err "$F")"
q "delete from public.payment_stop_tables where table_name = 'customers'" > /dev/null

# the other order: this file makes the list, then #727 adds its row; rolled back newest first
O=${MAIN}_o; fresh "$O"
[ -n "$(err "$LS")" ] && { bad "live switches on production's"; finish; }
r=$(chain $PRE); [ -z "$r" ] || { bad "prerequisites (other order): $r"; finish; }
B0=$(fp)
[ -z "$(err "$F")" ] && [ -z "$(err "$SL")" ] && [ "$(q "$ROW727")" = "false:written by the server, or a record of another write" ] \
  && ok "other order: this file makes the list, then #727 adds its row" || bad "other order apply: $(err "$F") $(err "$SL")"
[ -z "$(rb "$SLR")" ] && [ -z "$(rb "$RB")" ] && [ "$(q "$HAS")" = f ] && [ "$(fp)" = "$B0" ] \
  && ok "newest first (#727's rollback, then this file's): the list goes once empty, the structure exactly as before both" || bad "other order undo: has=$(q "$HAS")"

# out of order: this file makes the list, #727 adds its row, this file is rolled back first
O2=${MAIN}_o2; fresh "$O2"
r=$(chain zella_live_switches $PRE); [ -z "$r" ] || { bad "prerequisites (out of order): $r"; finish; }
B2=$(fp)
[ -z "$(err "$F")" ] && [ -z "$(err "$SL")" ] || bad "out of order apply"
[ -z "$(rb "$RB")" ] && [ "$(q "$HAS")" = t ] && [ "$(q "$LIST")" = "1:$(q "select md5('zella_sms_stop_line_days:false:written by the server, or a record of another write')")" ] \
  && ok "out of order: this file's rollback keeps the list with #727's row only" || bad "out of order rollback: $(rb "$RB") $(q "$LIST")"
[ -z "$(rb "$SLR")" ] && [ "$(q "$HAS")" = f ] && [ "$(fp)" = "$B2" ] \
  && ok "then #727's rollback drops the list it now owns: the structure exactly as before both, no empty list left" || bad "out of order, then #727's rollback: has=$(q "$HAS")"

# locks (SCL-4): a writer holds calls (a guarded table, on the voice path) for 8 seconds
W=${MAIN}_w; fresh "$W"
r=$(chain zella_live_switches $PRE); [ -z "$r" ] || { bad "prerequisites (lock case): $r"; finish; }
hold() { "${P[@]}" -d "$DB" -c "begin" -c "$1" -c "select pg_sleep(8)" -c "commit" > /dev/null 2>&1 &
  for _ in $(seq 1 50); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and query = 'select pg_sleep(8)'")" -gt 0 ] && return 0; sleep 0.1; done; return 1; }
timed() { local t0; t0=$(date +%s%N); E=$("$@"); MS=$(( ($(date +%s%N) - t0) / 1000000 )); }
# a check under the writer: the result of this run only. E and MS are cleared first, and when the writer never held
# calls nothing is timed and the check fails, never passing on an earlier run's values (CodeAnt on #735)
held() { E=""; MS=""; hold "$1" || { E="the writer never held calls; not run"; return 1; }; shift; timed "$@"; }
q "insert into public.businesses (id, name) values ('c7350000-0000-0000-0000-0000000000a1', 'Lock Test Salon');
   insert into public.calls (business_id, direction, status, from_number) values ('c7350000-0000-0000-0000-0000000000a1', 'inbound', 'answered', '+15555550170')" > /dev/null
W0=$(fp)
held "update public.calls set updated_at = now() where business_id = 'c7350000-0000-0000-0000-0000000000a1'" err "$F" \
  && [ -n "$E" ] && [ "$MS" -lt 7000 ] && [ "$(fp)" = "$W0" ] && ok "with a writer holding calls, the file stops in ${MS} ms ($E), nothing changed" || bad "apply under a writer: [$E] ${MS} ms"
wait
[ -z "$(err "$F")" ] || bad "apply when quiet"
W1=$(fp)
held "update public.calls set updated_at = now() where business_id = 'c7350000-0000-0000-0000-0000000000a1'" rb "$RB" \
  && [ -n "$E" ] && [ "$MS" -lt 7000 ] && [ "$(fp)" = "$W1" ] && ok "with a writer holding calls, the rollback stops in ${MS} ms ($E), nothing changed" || bad "rollback under a writer: [$E] ${MS} ms"
wait
[ -z "$(rb "$RB")" ] && [ "$(fp)" = "$W0" ] && ok "when quiet, the rollback then runs, exactly" || bad "rollback when quiet"

# #726's merge ledger applied: its table is decided (not guarded), and only this file's row for it goes with the rollback
G=${MAIN}_g; fresh "$G"
r=$(chain zella_merge_ledger zella_live_switches $PRE); [ -z "$r" ] || { bad "prerequisites (ledger): $r"; finish; }
G0=$(fp)
[ -z "$(err "$F")" ] && [ "$(q "select guarded || ':' || why from public.payment_stop_tables where table_name = 'zella_customer_merges'")" = "false:written by the server, or a record of another write" ] \
  && [ "$(q "select count(*) from pg_trigger where tgname = 'zella_payment_stop_guard' and tgrelid = 'public.zella_customer_merges'::regclass")" = 0 ] \
  && ok "with the merge ledger applied, the file applies: zella_customer_merges listed, not guarded" || bad "with the ledger: $(err "$F")"
[ -z "$(rb "$RB")" ] && [ "$(fp)" = "$G0" ] && ok "and its rollback restores the structure exactly" || bad "ledger rollback: $(rb "$RB")"
# the ledger applied after this file: running the file again lists its table
[ -z "$(rb "$RB")" ] || true
L2=${MAIN}_g2; fresh "$L2"
r=$(chain zella_live_switches $PRE); [ -z "$r" ] || { bad "prerequisites (ledger after): $r"; finish; }
G20=$(fp)
[ -z "$(err "$F")" ] && [ "$(q "select count(*) from public.payment_stop_tables where table_name = 'zella_customer_merges'")" = 0 ] && GL=$(q "$LIST") \
  && [ -z "$(err "$REPO/sql/zella_merge_ledger.sql")" ] && [ -z "$(err "$F")" ] \
  && [ "$(q "select guarded || ':' || why from public.payment_stop_tables where table_name = 'zella_customer_merges'")" = "false:written by the server, or a record of another write" ] \
  && ok "the ledger applied after this file: without it the row isn't listed; running the file again lists it" || bad "ledger after: $(err "$F")"
# then the ledger is rolled back: its table goes, and the row this file added for it would be left naming a missing
# table. Running the file again removes that row and its record (rows this file added whose table is gone), and
# nothing else, rather than refusing on the next apply (CodeAnt on #735)
MK="select count(*) from public.zella_function_archive where migration = 'zella_payment_stop_writes' and signature = 'created: payment_stop_tables row zella_customer_merges'"
GR=$(rb "$REPO/sql/rollback/zella_merge_ledger_rollback.sql"); e=$(err "$F")
[ -z "$GR" ] && [ "$(q "select to_regclass('public.zella_customer_merges') is null")" = t ] && [ -z "$e" ] && [ "$(q "$LIST")" = "$GL" ] && [ "$(q "$MK")" = 0 ] \
  && ok "the ledger rolled back after that: the file applies again and removes the row it added for the dropped table (and its record), nothing else" \
  || bad "ledger rolled back: rollback [$GR] apply [$e] list $(q "$LIST") marker $(q "$MK")"
# a listed row for a missing table that this file did not add is never removed: the file refuses, nothing changed
q "insert into public.payment_stop_tables (table_name, guarded, why) values ('zz_not_this_files', false, 'Zella Voice platform data')" > /dev/null
X=$(fp); XL=$(q "$LIST"); e=$(err "$F")
[ "$e" = VERSION_MISMATCH ] && [ "$(fp)" = "$X" ] && [ "$(q "$LIST")" = "$XL" ] \
  && ok "a listed row for a missing table that another file added stops the file (VERSION_MISMATCH), nothing changed" || bad "another file's stale row: [$e]"
q "delete from public.payment_stop_tables where table_name = 'zz_not_this_files'" > /dev/null
[ -z "$(rb "$RB")" ] && [ "$(fp)" = "$G20" ] && ok "then its rollback restores the structure exactly" || bad "rollback after the ledger's: $(rb "$RB")"
# a row this file added whose values changed since (someone decided otherwise): the rollback refuses (ROLLBACK_DRIFT),
# changing nothing, rather than delete that later decision (DB-4; CodeAnt on #735)
[ -z "$(err "$F")" ] || bad "apply before the changed row"
q "update public.payment_stop_tables set guarded = false, why = 'decided later' where table_name = 'calls'" > /dev/null
X=$(fp); XL=$(q "$LIST"); e=$(rb "$RB")
[ "$e" = ROLLBACK_DRIFT ] && [ "$(fp)" = "$X" ] && [ "$(q "$LIST")" = "$XL" ] \
  && ok "a row this file added, changed since: its rollback refuses (ROLLBACK_DRIFT), nothing changed" || bad "changed row: rollback [$e]"
q "update public.payment_stop_tables set guarded = true, why = 'business data' where table_name = 'calls'" > /dev/null
[ -z "$(rb "$RB")" ] && [ "$(fp)" = "$G20" ] && ok "with the row as this file wrote it, the rollback runs, exactly" || bad "rollback after the row is put back: $(rb "$RB")"
# the same change made while the rollback runs (an uncommitted update of a row it added, committed 2 s later): the
# rollback waits for it, then sees the new values and refuses (ROLLBACK_DRIFT), never deleting them (CodeAnt on #735)
[ -z "$(err "$F")" ] || bad "apply before the concurrent change"
"${P[@]}" -d "$DB" -c "begin" -c "update public.payment_stop_tables set guarded = false, why = 'decided meanwhile' where table_name = 'calls'" -c "select pg_sleep(2)" -c "commit" > /dev/null 2>&1 & cp=$!
for _ in $(seq 1 50); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and query = 'select pg_sleep(2)'")" -gt 0 ] && break; sleep 0.1; done
e=$(rb "$RB"); wait $cp
[ "$e" = ROLLBACK_DRIFT ] && [ "$(q "select guarded || ':' || why from public.payment_stop_tables where table_name = 'calls'")" = "false:decided meanwhile" ] \
  && ok "a row changed while the rollback runs: it waits, refuses (ROLLBACK_DRIFT) and the newer values stay" \
  || bad "concurrent change: rollback [$e], row [$(q "select guarded || ':' || why from public.payment_stop_tables where table_name = 'calls'")]"
q "update public.payment_stop_tables set guarded = true, why = 'business data' where table_name = 'calls'" > /dev/null
[ -z "$(rb "$RB")" ] && [ "$(fp)" = "$G20" ] || bad "rollback after the concurrent change is put back: $(rb "$RB")"
finish
