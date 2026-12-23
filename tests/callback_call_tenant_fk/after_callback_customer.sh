#!/usr/bin/env bash
# sql/zella_callback_call_tenant_fk.sql (tenant isolation finding F-01; TEN-5) on top of #725 (owner decision D-258, as
# widened by the #729 backend review, 7 Dec 2026): production has #678 and #725, so zella_create_callback is #725's
# (da0bf254) and the file refused it. This file never changes that function (its guard only checks that every writer
# version stores the callback with business_id = p_business_id), so each accepted version stays as it is. ISOLATED copies
# of production's database only (QA-1); made up data (SEC-4); nothing is sent (NN-3). Checks:
#   - on production now (#678, #725) the file applies, twice; zella_create_callback stays da0bf254; F-01's proof
#     (tests/security/callback_call_link_test.sql: B's callback can't be saved with A's call) fails before and passes
#     after; tests/tenant_isolation/proof_test.sql shows F-01 fixed and every other finding exactly as before; #725's
#     behavior file still passes; the rollback restores the structure exactly, twice; the file applies again;
#   - locks (backend review of #737): with a reader holding calls for 13 s, the rollback never queues behind it (it
#     takes calls and callbacks together with NOWAIT, retried every 0.1 s for 10 s, holding nothing while it waits), so
#     voice-path reads of calls and callbacks during it finish at once; it then refuses (LOCK_BUSY), changing nothing;
#     when quiet it is exact;
#   - on the other versions it can meet, built from main's files in the earlier orders: contact window with #725
#     (3a3e563f), tool policy with #725 (9285ad0b), and both (8786da22): the file applies, the function is unchanged, F-01's
#     proof passes, and the rollback is exact.
# Base: tests/lib/build_live.sh --until zella_message_caller_match, production's state before #678, whether sql/MANIFEST
# lists #678, #725 and #727 yet (#729) or not; the files after it are applied here.
#   ZTEST_DB (default zfk725_$$) and ZPG_TEMPLATE (default zlive) choose the names; every database made here is dropped,
#   and only those (by OID): a ZTEST_DB, or a name derived from it, that already exists is refused up front.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZTEST_DB:-zfk725_$$}
# the suite makes databases named ZTEST_DB plus a suffix of up to 3 characters (_c, _v1 to _v3): a name too long for them is
# refused here, before anything is built or dropped, never halfway through (CodeAnt on #735, the same pattern)
SUFFIX_MAX=3
[[ "$DB" =~ ^z[a-z0-9_]{1,$((40 - SUFFIX_MAX))}$ ]] || { echo "REFUSED: ZTEST_DB is too long or not a test database name: '$DB' (z..., lower case, at most $((41 - SUFFIX_MAX)) characters: this suite adds suffixes of up to $SUFFIX_MAX)" >&2; exit 1; }
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
F="$REPO/sql/zella_callback_call_tenant_fk.sql"; RB="$REPO/sql/rollback/zella_callback_call_tenant_fk_rollback.sql"
T="$REPO/tests/security/callback_call_link_test.sql"
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
# every database this run makes is recorded by its OID once it exists, and only that very database is dropped (the
# MADE/dropmade pattern of tests/security/run.sh): a name that already exists is refused, never dropped or rebuilt
# (build_live.sh drops its target first). Each name is taken with create database, which fails when it exists
declare -A MADE=()
dboid() { "${P[@]}" -d postgres -c "select oid from pg_database where datname = '$1'"; }
mark() { local o; o=$(dboid "$1") || { echo "FAIL $1: its OID could not be read; if this run made it, drop it by this exact name"; exit 1; }
  if [ -n "$o" ]; then MADE[$1]=$o; else unset "MADE[$1]"; fi; }
claim() { zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$1" || exit 1
  [ -z "$(dboid "$1")" ] && "${P[@]}" -d postgres -c "create database \"$1\" ${2:+template \"$2\"}" > /dev/null 2>&1 \
    || { echo "REFUSED: $1 already exists (or could not be made); this suite uses only databases it creates: set ZTEST_DB to a new name" >&2; exit 1; }
  mark "$1"; }
dropmade() { local o rec=${MADE[$1]:-}; unset "MADE[$1]"; [[ "$rec" =~ ^[0-9]+$ ]] || return 0
  o=$(dboid "$1") || { echo "FAIL cleanup: $1 could not be checked; drop it by this exact name if it is this run's"; return 1; }
  [ "$o" = "$rec" ] || return 0   # gone, or another database of that name since: never dropped
  "${P[@]}" -d postgres -c "drop database if exists \"$1\" with (force)" > /dev/null 2>&1 && [ -z "$(dboid "$1")" ] \
    || { echo "FAIL cleanup: $1 could not be dropped; drop it by this exact name"; return 1; }; }
trap 'rc=$?; for d in "${!MADE[@]}"; do dropmade "$d" || rc=1; done; exit $rc' EXIT
# every name this run will make, checked before anything is built: a name too long or one that already exists stops
# the suite here, never halfway
for n in "$DB" "${DB}_c" "${DB}_v1" "${DB}_v2" "${DB}_v3"; do
  zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1
  [ -z "$(dboid "$n")" ] || { echo "REFUSED: $n already exists; this suite uses only databases it creates: set ZTEST_DB to a new name" >&2; exit 1; }
done
finish() { echo "$passes passed, $fails failed"; [ "$fails" = 0 ]; exit; }
err() { "${P[@]}" -d "$DB" -f "$1" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p; t; s/^.*ERROR: .*/ERROR/p' | head -1; }
rb() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p; t; s/^.*ERROR: .*/ERROR/p' | head -1; }
q() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "$1" 2>&1 | tail -1; }
fp() { "${P[@]}" -d "$DB" -f "$REPO/sql/live/fingerprint.sql" | md5sum; }
s() { echo "$REPO/sql/$1.sql"; }
chain() { for f in "$@"; do e=$(err "$(s "$f")"); [ -z "$e" ] || { echo "$f:$e"; return; }; done; }
# production just before #678: before zella_message_caller_match once sql/MANIFEST lists it (#729); main's manifest has
# no 7 Dec file yet, so there it is the state before the 8 Dec 2026 deploy (its first file, zella_rollback_approvals)
BEFORE678=$(sed -e 's/#.*//' -e 's/[[:space:]]//g' "$REPO/sql/MANIFEST" | grep -x zella_message_caller_match > /dev/null && echo zella_message_caller_match || echo zella_rollback_approvals)
fresh() { claim "$1"; DB=$1
  "$REPO/tests/lib/build_live.sh" "$DB" --until "$BEFORE678" > /dev/null; local rc=$?; mark "$DB"; [ $rc = 0 ] || { bad "build $1"; finish; }; }
CC="select left(md5(pg_get_functiondef('public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)'::regprocedure)), 8)"
link() { "${P[@]}" -d "$DB" -f "$T" > /dev/null 2>&1 && echo pass || echo fail; }
proof() { "${P[@]}" -d "$DB" -f "$REPO/tests/tenant_isolation/proof_test.sql" 2>&1 | grep -E '^(PASS|KNOWN FAIL) F-' | sed -E 's/^(PASS|KNOWN FAIL) (F-[0-9]+):.*/\1 \2/'; }

MAIN=$DB; fresh "$MAIN"
r=$(chain zella_message_caller_match zella_callback_customer); [ -z "$r" ] || { bad "production since 7 Dec 2026: $r"; finish; }
[ "$(q "$CC")" = da0bf254 ] && ok "production now (#678, #725): zella_create_callback da0bf254" || { bad "base: $(q "$CC")"; finish; }
[ "$(link)" = fail ] && ok "before: F-01's proof fails (B's callback is saved with A's call)" || bad "before: F-01's proof passed without the file"
P0=$(proof); B=$(fp)
[ -z "$(err "$F")" ] && [ "$(q "$CC")" = da0bf254 ] && ok "applies on production now; zella_create_callback stays da0bf254" || bad "apply: $(err "$F") $(q "$CC")"
A=$(fp)
[ -z "$(err "$F")" ] && [ "$(fp)" = "$A" ] && ok "applies twice, same state" || bad "second apply: $(err "$F")"
[ "$(link)" = pass ] && ok "F-01's proof passes: B's callback can't be saved with A's call (TENANT_MISMATCH)" || bad "F-01's proof after the file"
P1=$(proof)
diff <(echo "$P0" | grep -v ' F-01$') <(echo "$P1" | grep -v ' F-01$') > /dev/null && [ "$(echo "$P0" | grep ' F-01$')" = "KNOWN FAIL F-01" ] && [ "$(echo "$P1" | grep ' F-01$')" = "PASS F-01" ] \
  && [ "$(echo "$P1" | wc -l)" -ge 19 ] && ok "tenant isolation proof: F-01 goes from KNOWN FAIL to PASS, the other $(( $(echo "$P1" | wc -l) - 1 )) results exactly as before" \
  || bad "tenant isolation proof: before [$(echo $P0)] after [$(echo $P1)]"
C=${MAIN}_c; claim "$C" "$MAIN"; DB=$C
[ -z "$(err "$(s zella_callback_scheduling_edit)")" ] || bad "callback scheduling edit on the copy"
out=$("${P[@]}" -d "$DB" -f "$REPO/tests/callback_customer/behavior.sql" 2>&1)
echo "$out" | grep -qx 'ALL PASSED' && ok "#725's callback key holds: tests/callback_customer/behavior.sql ALL PASSED ($(echo "$out" | grep -c '^PASS ') checks)" || bad "#725 behavior: $(echo "$out" | grep -m1 -E 'FAILED|ERROR')"
DB=$MAIN; dropmade "$C" || bad "cleanup of $C"
[ -z "$(rb)" ] && [ "$(fp)" = "$B" ] && [ "$(q "$CC")" = da0bf254 ] && ok "the rollback restores the structure exactly" || bad "rollback: $(rb)"
[ -z "$(rb)" ] && [ "$(fp)" = "$B" ] && ok "the rollback runs twice" || bad "second rollback"
[ -z "$(err "$F")" ] && [ "$(fp)" = "$A" ] && ok "applies again after the rollback, same state" || bad "re-apply"
# locks: a reader holds calls for 13 s; the rollback is timed in the background while voice reads run
"${P[@]}" -d "$DB" -c "begin" -c "select count(*) from public.calls" -c "select pg_sleep(13)" -c "commit" > /dev/null 2>&1 & hp=$!
for _ in $(seq 1 50); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and query = 'select pg_sleep(13)'")" -gt 0 ] && break; sleep 0.1; done
RBO=$(mktemp); ( t0=$(date +%s%N); e=$(rb); echo "$e|$(( ($(date +%s%N) - t0) / 1000000 ))" > "$RBO" ) & rp=$!
sleep 1; VMAX=0
for _ in 1 2 3 4 5; do
  t0=$(date +%s%N); "${P[@]}" -d "$DB" -c "set statement_timeout = '2s'" -c "select (select count(*) from public.calls) + (select count(*) from public.callbacks)" > /dev/null 2>&1 || VMAX=99999
  v=$(( ($(date +%s%N) - t0) / 1000000 )); [ "$v" -gt "$VMAX" ] && VMAX=$v; sleep 0.5
done
wait $rp; IFS='|' read -r E MS < "$RBO"; rm -f "$RBO"; wait $hp
[ "$E" = LOCK_BUSY ] && [ "$MS" -lt 13000 ] && [ "$VMAX" -lt 300 ] && [ "$(fp)" = "$A" ] \
  && ok "with a reader holding calls, the rollback refuses (LOCK_BUSY) in ${MS} ms, nothing changed, and voice reads of calls and callbacks during it took at most ${VMAX} ms" \
  || bad "rollback under a reader: [$E] ${MS} ms, voice reads up to ${VMAX} ms"
[ -z "$(rb)" ] && [ "$(fp)" = "$B" ] && ok "when quiet, the rollback is exact" || bad "rollback when quiet: $(rb)"
[ -z "$(err "$F")" ] && [ "$(fp)" = "$A" ] || bad "re-apply after the lock case"
# once the rollback holds calls and callbacks, reads of them queue behind it until it ends (NOWAIT only covers taking
# the lock): a drop that then has to wait (here another session holds a lock on the guard function for 8 s) stops it
# within its short lock timeout, so the voice path's reads are held well under 800 ms, never the 8 s (CodeAnt on #737)
"${P[@]}" -d "$DB" -c "begin" -c "comment on function public.zella_callback_call_guard() is 'held by the test'" -c "select pg_sleep(8)" -c "rollback" > /dev/null 2>&1 & hp=$!
for _ in $(seq 1 50); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and query = 'select pg_sleep(8)'")" -gt 0 ] && break; sleep 0.1; done
RBO=$(mktemp); ( t0=$(date +%s%N); e=$(rb); echo "$e|$(( ($(date +%s%N) - t0) / 1000000 ))" > "$RBO" ) & rp=$!
for _ in $(seq 1 50); do [ "$(q "select count(*) from pg_locks l where l.relation = 'public.calls'::regclass and l.mode = 'AccessExclusiveLock' and l.granted")" -gt 0 ] && break; sleep 0.02; done
VMAX=0
for _ in 1 2 3; do
  t0=$(date +%s%N); "${P[@]}" -d "$DB" -c "set statement_timeout = '3s'" -c "select (select count(*) from public.calls) + (select count(*) from public.callbacks)" > /dev/null 2>&1 || VMAX=99999
  v=$(( ($(date +%s%N) - t0) / 1000000 )); [ "$v" -gt "$VMAX" ] && VMAX=$v; sleep 0.2
done
wait $rp; IFS='|' read -r E MS < "$RBO"; rm -f "$RBO"; wait $hp
[ "$E" = LOCK_BUSY ] && [ "$MS" -lt 2000 ] && [ "$VMAX" -lt 800 ] && [ "$(fp)" = "$A" ] \
  && ok "a drop that has to wait once the rollback holds calls and callbacks: it stops (LOCK_BUSY) in ${MS} ms, nothing changed, and voice reads queued behind it took at most ${VMAX} ms" \
  || bad "rollback waiting while it holds calls and callbacks: [$E] ${MS} ms, voice reads up to ${VMAX} ms"

# the other versions it can meet, built from main's files in the earlier orders (the same md5s #731 and #733 give)
n=0; MSO="zella_admin_access_safety zella_live_switches zella_customer_timezone zella_reminder_times zella_usage_month"
for st in "contact window with #725|3a3e563f|$MSO zella_contact_window zella_message_caller_match zella_callback_customer" \
          "tool policy with #725|9285ad0b|zella_tool_policy_shared zella_message_caller_match zella_callback_customer" \
          "contact window and tool policy with #725|8786da22|$MSO zella_contact_window zella_tool_policy_shared zella_message_caller_match zella_callback_customer"; do
  IFS='|' read -r label md files <<< "$st"
  V="${MAIN}_v$((++n))"; fresh "$V"
  r=$(chain $files); [ -z "$r" ] && [ "$(q "$CC")" = "$md" ] || { bad "$label: [$r] $(q "$CC")"; continue; }
  W=$(fp)
  [ -z "$(err "$F")" ] && [ "$(q "$CC")" = "$md" ] && [ "$(link)" = pass ] && ok "$label ($md): applies, the function unchanged, F-01's proof passes" || bad "$label: apply $(err "$F") $(q "$CC") proof $(link)"
  [ -z "$(rb)" ] && [ "$(fp)" = "$W" ] && ok "$label: the rollback restores the structure exactly" || bad "$label: rollback $(rb)"
  dropmade "$V" || bad "cleanup of $V"
done
finish
