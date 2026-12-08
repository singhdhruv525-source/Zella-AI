#!/usr/bin/env bash
# sql/zella_live_switches.sql on top of #727 (owner decision D-258, 7 Dec 2026): on ISOLATED copies of production's
# database (tests/lib/build_live.sh) with what production has since 7 Dec 2026 (#678 sql/zella_message_caller_match.sql
# and #725 sql/zella_callback_customer.sql) and #727 (sql/zella_contact_key.sql, sql/zella_sms_stop_line.sql), which
# deploys next, never production (QA-1). Made up data and a fake vault secret (SEC-4); nothing is sent (NN-3). Checks:
#   - #727's zella_prepare_sms (a5e0c67e) is accepted: the file applies, twice, and gives 4724dbb5, the same function as
#     the other order (this file first, then #727); the stop line survives (tests/sms_stop_line/behavior.sql passes) and
#     message only still refuses a text before anything else (reason message_only);
#   - #727's rollback refuses while this file sits on top (ROLLBACK_DRIFT), changing nothing;
#   - the rollback puts #727's zella_prepare_sms back exactly (md5 and the structure fingerprint), twice; the file applies
#     again to the same state; then #727's own rollback works;
#   - drift in the archived original stops the rollback (ROLLBACK_DRIFT), changing nothing;
#   - platform_settings is read on the voice path (SCL-4): with a reader holding it, the file applies again within 5
#     seconds without waiting for it (its trigger is replaced, never dropped); with a writer holding it, the file and the
#     rollback each stop within the 5 second lock timeout, changing nothing.
#   ZTEST_DB (default zls727_$$) and ZPG_TEMPLATE (default zlive) choose the names; every database made here is dropped,
#   and only those (by OID): a ZTEST_DB, or a name derived from it, that already exists is refused up front.
# Base: tests/lib/build_live.sh --until zella_message_caller_match, production's state before #678, whether sql/MANIFEST
# lists #678, #725 and #727 yet (#729) or not; the files after it are applied here, in the order each check names.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZTEST_DB:-zls727_$$}
# the suite makes databases named ZTEST_DB plus a suffix of up to 2 characters (_o, _l): a name too long for them is
# refused here, before anything is built or dropped, never halfway through (CodeAnt on #735, the same pattern)
SUFFIX_MAX=2
[[ "$DB" =~ ^z[a-z0-9_]{1,$((40 - SUFFIX_MAX))}$ ]] || { echo "REFUSED: ZTEST_DB is too long or not a test database name: '$DB' (z..., lower case, at most $((41 - SUFFIX_MAX)) characters: this suite adds suffixes of up to $SUFFIX_MAX)" >&2; exit 1; }
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
F="$REPO/sql/zella_live_switches.sql"; RB="$REPO/sql/rollback/zella_live_switches_rollback.sql"
SL="$REPO/sql/zella_sms_stop_line.sql"; SLR="$REPO/sql/rollback/zella_sms_stop_line_rollback.sql"
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
# every database this run makes is recorded by its OID once it exists, and only that very database is dropped (the
# MADE/dropmade pattern of tests/security/run.sh): a name that already exists is refused, never dropped or rebuilt
# (build_live.sh drops its target first). Each name is taken with create database, which fails when it exists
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
for n in "$DB" "${DB}_o" "${DB}_l"; do
  zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1
  [ -z "$(dboid "$n")" ] || { echo "REFUSED: $n already exists; this suite uses only databases it creates: set ZTEST_DB to a new name" >&2; exit 1; }
done
# the first error of a file run: its stable code, LOCK_TIMEOUT for Postgres's lock timeout, else ERROR; empty if none
err() { "${P[@]}" -d "$1" -f "$2" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p; t; s/^.*ERROR: +canceling statement due to lock timeout.*/LOCK_TIMEOUT/p; t; s/^.*ERROR: .*/ERROR/p' | head -1; }
q() { "${P[@]}" -d "$1" -c "set client_min_messages = warning" -c "$2" 2>&1 | tail -1; }
fp() { "${P[@]}" -d "$1" -f "$REPO/sql/live/fingerprint.sql" | md5sum; }
# the structure without live_switch_requests, which the rollback keeps on purpose (a rollback never deletes requests)
fpk() { "${P[@]}" -d "$1" -c "begin" -c "drop table if exists public.live_switch_requests" -f "$REPO/sql/live/fingerprint.sql" -c "rollback" | md5sum; }
PSQ="select md5(pg_get_functiondef('public.zella_prepare_sms(uuid,uuid,text,jsonb,text)'::regprocedure))"
# production since 7 Dec 2026 (#678, then #725; both safe to run twice, so this also holds once sql/MANIFEST lists them)
fresh() {
  claim "$1"; "$REPO/tests/lib/build_live.sh" "$1" --until zella_message_caller_match > /dev/null; local rc=$?
  mark "$1"; [ $rc = 0 ] || { bad "build $1"; return 1; }
  for f in zella_message_caller_match zella_callback_customer zella_admin_access_safety; do
    [ -z "$(err "$1" "$REPO/sql/$f.sql")" ] || { bad "$f on $1: $(err "$1" "$REPO/sql/$f.sql")"; return 1; }
  done
  q "$1" "insert into vault.secrets (name, secret) values ('zella_contact_hash_key', 'test-secret-contact-key')" > /dev/null
  [ -z "$(err "$1" "$REPO/sql/zella_contact_key.sql")" ] || { bad "contact key on $1"; return 1; }
}
behavior() { q "$1" "delete from vault.secrets where name = 'zella_contact_hash_key'" > /dev/null   # behavior.sql brings its own
  local out; out=$("${P[@]}" -d "$1" -f "$REPO/tests/sms_stop_line/behavior.sql" 2>&1)
  q "$1" "insert into vault.secrets (name, secret) values ('zella_contact_hash_key', 'test-secret-contact-key')" > /dev/null
  echo "$out" | grep -qx 'ALL PASSED' && echo "ALL PASSED $(echo "$out" | grep -c '^PASS ')" || echo "$out" | grep -m1 -E 'FAILED|ERROR'; }
message_only() {   # a business in message only: a text is refused first, with reason message_only (then rolled back)
  q "$1" "begin;
    insert into public.businesses (id, name, timezone) values ('c8270000-0000-0000-0000-0000000000a1', 'Message Only Test Salon', 'UTC');
    insert into public.customers (id, business_id, first_name, phone) values ('c8270000-0000-0000-0000-0000000000c1', 'c8270000-0000-0000-0000-0000000000a1', 'Pat', '+15555550101');
    insert into public.business_message_only (business_id, reason, set_by) values ('c8270000-0000-0000-0000-0000000000a1', 'test', 'c8270000-0000-0000-0000-0000000000e1');
    select public.zella_prepare_sms('c8270000-0000-0000-0000-0000000000a1', 'c8270000-0000-0000-0000-0000000000c1', 'appointment_reminder', '{}'::jsonb, null) ->> 'reason';
    rollback"; }

# the other order (this file, then #727) gives the function this file must give on top of #727
O="${DB}_o"; fresh "$O" && {
  [ -z "$(err "$O" "$F")" ] && [ -z "$(err "$O" "$SL")" ] && [ "$(q "$O" "$PSQ")" = 4724dbb5adca331d7074fdfdd2b59f17 ] \
    && ok "the other order (this file, then #727) gives zella_prepare_sms 4724dbb5" || bad "other order: $(q "$O" "$PSQ")"
  dropmade "$O" || bad "cleanup of $O"
}

fresh "$DB" || exit 1
[ -z "$(err "$DB" "$SL")" ] && [ "$(q "$DB" "$PSQ")" = a5e0c67e3eb9bcaa1ad88f13380860f0 ] && ok "#727 applied: zella_prepare_sms is a5e0c67e" || { bad "#727: $(q "$DB" "$PSQ")"; exit 1; }
B=$(fpk "$DB")
[ -z "$(err "$DB" "$F")" ] && [ "$(q "$DB" "$PSQ")" = 4724dbb5adca331d7074fdfdd2b59f17 ] \
  && ok "on #727 the file applies and gives 4724dbb5 (#727's version with only the message only check added)" || bad "apply on #727: $(err "$DB" "$F") $(q "$DB" "$PSQ")"
A=$(fp "$DB")
[ -z "$(err "$DB" "$F")" ] && [ "$(fp "$DB")" = "$A" ] && ok "applies twice, same state" || bad "second apply"
case "$(behavior "$DB")" in "ALL PASSED"*) ok "the stop line survives: tests/sms_stop_line/behavior.sql $(behavior "$DB")";; *) bad "stop line behavior: $(behavior "$DB")";; esac
[ "$(message_only "$DB")" = message_only ] && ok "message only still refuses a text first (reason message_only)" || bad "message only: $(message_only "$DB")"
[ "$(err "$DB" "$SLR")" = ROLLBACK_DRIFT ] && [ "$(fp "$DB")" = "$A" ] && ok "#727's rollback refuses while this file sits on top (ROLLBACK_DRIFT), changing nothing" || bad "#727 rollback under this file: $(err "$DB" "$SLR")"
# drift in the archived original stops the rollback, changing nothing
q "$DB" "update public.zella_function_archive set definition = definition || ' ' where migration = 'zella_live_switches' and signature = 'public.zella_prepare_sms(uuid,uuid,text,jsonb,text)'" > /dev/null
[ "$(err "$DB" "$RB")" = ROLLBACK_DRIFT ] && [ "$(q "$DB" "$PSQ")" = 4724dbb5adca331d7074fdfdd2b59f17 ] && ok "a drifted archive stops the rollback (ROLLBACK_DRIFT), changing nothing" || bad "drifted archive: $(err "$DB" "$RB")"
q "$DB" "update public.zella_function_archive set definition = left(definition, length(definition) - 1) where migration = 'zella_live_switches' and signature = 'public.zella_prepare_sms(uuid,uuid,text,jsonb,text)'" > /dev/null
[ "$(err "$DB" "$RB")" = "" ] && [ "$(q "$DB" "$PSQ")" = a5e0c67e3eb9bcaa1ad88f13380860f0 ] && [ "$(fpk "$DB")" = "$B" ] \
  && ok "the rollback puts #727's zella_prepare_sms back exactly (a5e0c67e; structure fingerprint, live_switch_requests kept by design)" || bad "rollback: $(err "$DB" "$RB") $(q "$DB" "$PSQ")"
[ "$(err "$DB" "$RB")" = "" ] && [ "$(fpk "$DB")" = "$B" ] && ok "the rollback runs twice" || bad "second rollback"
[ -z "$(err "$DB" "$F")" ] && [ "$(fp "$DB")" = "$A" ] && [ "$(q "$DB" "$PSQ")" = 4724dbb5adca331d7074fdfdd2b59f17 ] && ok "applies again after the rollback, same state" || bad "re-apply"
[ "$(err "$DB" "$RB")" = "" ] && [ "$(err "$DB" "$SLR")" = "" ] && [ "$(q "$DB" "$PSQ")" = 8d7704f5f3400e7242fe00caede48b90 ] \
  && ok "newest first: this rollback, then #727's, gives production's zella_prepare_sms (8d7704f5)" || bad "full undo: $(q "$DB" "$PSQ")"

# locks on platform_settings (SCL-4): a transaction holds a lock on it for 8 seconds, started in the background; each
# run below is timed. The holder is waited for (pg_locks), then the run starts
hold() {   # $1 database, $2 statement taking the lock
  "${P[@]}" -d "$1" -c "begin" -c "$2" -c "select pg_sleep(8)" -c "commit" > /dev/null 2>&1 &
  for _ in $(seq 1 50); do
    [ "$(q "$1" "select count(*) from pg_locks l join pg_stat_activity a on a.pid = l.pid where l.relation = 'public.platform_settings'::regclass and a.query = 'select pg_sleep(8)'")" -gt 0 ] && return 0
    sleep 0.1
  done; return 1; }
timed() { local t0; t0=$(date +%s%N); E=$(err "$1" "$2"); MS=$(( ($(date +%s%N) - t0) / 1000000 )); }
# a check under the lock holder: the result of this run only. E and MS are cleared first, and when the holder never
# took the lock nothing is timed and the check fails, never passing on an earlier run's values (as CodeAnt on #735)
held() { E="not run"; MS=""; hold "$1" "$2" || { E="the holder never took platform_settings; not run"; return 1; }; timed "$1" "$3"; }
L="${DB}_l"; fresh "$L" && {
  [ -z "$(err "$L" "$SL")" ] && LB=$(fpk "$L") && [ -z "$(err "$L" "$F")" ] || bad "lock case: base"
  LA=$(fp "$L")
  held "$L" "select count(*) from public.platform_settings" "$F" && [ -z "$E" ] && [ "$MS" -lt 5000 ] && [ "$(fp "$L")" = "$LA" ] \
    && ok "with a reader holding platform_settings, the file applies again in ${MS} ms without waiting for it" || bad "apply under a reader: [$E] ${MS} ms"
  wait
  held "$L" "update public.platform_settings set updated_at = updated_at where key = 'sms_live'" "$F" && [ "$E" = LOCK_TIMEOUT ] && [ "$MS" -ge 4500 ] && [ "$MS" -lt 6500 ] && [ "$(fp "$L")" = "$LA" ] \
    && ok "with a writer holding platform_settings, the file stops in ${MS} ms (lock timeout), nothing changed" || bad "apply under a writer: [$E] ${MS} ms"
  wait
  # the rollback's drop trigger needs ACCESS EXCLUSIVE on platform_settings: behind an open reader it waits at most 300 ms
  # (backend review of #730), so a voice-path read that queues behind it is held under 800 ms (AI-12), not 5 s
  E=""; MS=""; VR=""; VMS=""; H=0
  hold "$L" "select count(*) from public.platform_settings" && { H=1
    RBO=$(mktemp); ( timed "$L" "$RB"; echo "$E|$MS" > "$RBO" ) &
    for _ in $(seq 1 50); do [ "$(q "$L" "select count(*) from pg_locks l where l.relation = 'public.platform_settings'::regclass and not l.granted")" -gt 0 ] && break; sleep 0.02; done
    t0=$(date +%s%N); VR=$("${P[@]}" -d "$L" -c "set statement_timeout = '2s'" -c "select count(*) from public.platform_settings where key = 'sms_live'" 2>&1 | tail -1); VMS=$(( ($(date +%s%N) - t0) / 1000000 ))
    wait $!; IFS='|' read -r E MS < "$RBO"; rm -f "$RBO"; }
  [ $H = 1 ] && [ "$E" = LOCK_TIMEOUT ] && [ "$MS" -lt 1500 ] && [ "$VMS" -lt 800 ] && [[ "$VR" =~ ^[0-9]+$ ]] && [ "$(fp "$L")" = "$LA" ] \
    && ok "with a reader holding platform_settings, the rollback stops in ${MS} ms (300 ms lock timeout), nothing changed, and a voice read queued behind it finished in ${VMS} ms" \
    || bad "rollback under a reader: [$E] ${MS} ms, voice read [$VR] ${VMS} ms"
  wait
  [ -z "$(err "$L" "$RB")" ] && [ "$(fpk "$L")" = "$LB" ] && ok "with nothing holding it, the rollback then runs, exactly (structure fingerprint)" || bad "rollback after the lock case"
  dropmade "$L" || bad "cleanup of $L"
}

echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
