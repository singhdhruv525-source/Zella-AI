#!/usr/bin/env bash
# sql/zella_tool_policy_shared.sql (#235) on top of #678 and #725 (owner decision D-258, 7 Dec 2026): on ISOLATED copies
# of production's database (tests/lib/build_live.sh) with what production has since 7 Dec 2026 (#678
# sql/zella_message_caller_match.sql, then #725 sql/zella_callback_customer.sql). Never production (QA-1). Made up data
# (SEC-4); nothing is sent and no call is made (NN-3). Checks:
#   - on production now (zella_ai_voice cf2dacc9, zella_create_callback da0bf254) the file applies, twice, and gives
#     zella_ai_voice 45d405b3 and zella_create_callback 9285ad0b: exactly what #678 and #725 make of this file's own
#     versions (the md5s #725 lists for them), so the caller match and the callback key stay;
#   - #725's and #678's rollbacks refuse while this file sits on top, changing nothing;
#   - the rollback puts cf2dacc9 and da0bf254 back exactly (structure fingerprint), twice; a drifted archive stops it;
#     the file applies again to the same state;
#   - behavior: this file's own checks (test.sql) pass on top of #678 and #725; #725's behavior file passes (the
#     callback key, and the emergency's customer from the caller ID); #678's behavior file runs exactly as far as on
#     production now (where #725 changed its cases 16 and 16b by the owner's decision), with the same checks passing;
#   - on contact window's zella_create_callback with #725 (3a3e563f; contact window built before #678 and #725) the file
#     gives 8786da22, #725's md5 for this file on contact window's, and rolls back to 3a3e563f exactly.
#   ZTEST_DB (default ztp678_$$) and ZPG_TEMPLATE (default zlive) choose the names; every database made here is dropped,
#   and only those (by OID): a ZTEST_DB, or a name derived from it, that already exists is refused up front.
# Base: tests/lib/build_live.sh --until zella_message_caller_match, production's state before #678, whether sql/MANIFEST
# lists #678, #725 and #727 yet (#729) or not; the files after it are applied here, in the order each check names.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZTEST_DB:-ztp678_$$}
# the suite makes databases named ZTEST_DB plus a suffix of up to 2 characters (_c, _w): a name too long for them is
# refused here, before anything is built or dropped, never halfway through (CodeAnt on #735, the same pattern)
SUFFIX_MAX=2
[[ "$DB" =~ ^z[a-z0-9_]{1,$((40 - SUFFIX_MAX))}$ ]] || { echo "REFUSED: ZTEST_DB is too long or not a test database name: '$DB' (z..., lower case, at most $((41 - SUFFIX_MAX)) characters: this suite adds suffixes of up to $SUFFIX_MAX)" >&2; exit 1; }
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
F="$REPO/sql/zella_tool_policy_shared.sql"; RB="$REPO/sql/rollback/zella_tool_policy_shared_rollback.sql"
CBR="$REPO/sql/rollback/zella_callback_customer_rollback.sql"; MCR="$REPO/sql/rollback/zella_message_caller_match_rollback.sql"
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
# every database this run makes is recorded by its OID once it exists, and only that very database is dropped (the
# MADE/dropmade pattern of tests/security/run.sh): a name that already exists is refused, never reused. Each name is
# taken with create database (which fails when it exists) before it is built, so a build that stops part way leaves
# nothing unrecorded (CodeAnt on #733)
declare -A MADE=()
dboid() { "${P[@]}" -d postgres -c "select oid from pg_database where datname = '$1'"; }
fresh_name() { zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$1" || exit 1
  [ -z "$(dboid "$1")" ] || { echo "REFUSED: $1 already exists; this suite uses only databases it creates: set ZTEST_DB to a new name" >&2; exit 1; }; }
mark() { local o; o=$(dboid "$1") || { echo "FAIL $1: its OID could not be read; if this run made it, drop it by this exact name"; exit 1; }
  if [ -n "$o" ]; then MADE[$1]=$o; else unset "MADE[$1]"; fi; }
claim() { fresh_name "$1"; "${P[@]}" -d postgres -c "create database \"$1\"" > /dev/null 2>&1 \
    || { echo "REFUSED: $1 could not be made (it may exist now); this suite uses only databases it creates" >&2; exit 1; }
  mark "$1"; }
clone() { fresh_name "$2"; "${P[@]}" -d postgres -c "create database \"$2\" template \"$1\"" > /dev/null 2>&1 || return 1; mark "$2"; }
dropmade() { local o rec=${MADE[$1]:-}; unset "MADE[$1]"; [[ "$rec" =~ ^[0-9]+$ ]] || return 0
  o=$(dboid "$1") || { echo "FAIL cleanup: $1 could not be checked; drop it by this exact name if it is this run's"; return 1; }
  [ "$o" = "$rec" ] || return 0   # gone, or another database of that name since: never dropped
  "${P[@]}" -d postgres -c "drop database if exists \"$1\" with (force)" > /dev/null 2>&1 && [ -z "$(dboid "$1")" ] \
    || { echo "FAIL cleanup: $1 could not be dropped; drop it by this exact name"; return 1; }; }
trap 'rc=$?; for d in "${!MADE[@]}"; do dropmade "$d" || rc=1; done; exit $rc' EXIT
# every name this run will make, checked before anything is built: a name too long or one that already exists stops
# the suite here, never halfway
for n in "$DB" "${DB}_c" "${DB}_w"; do fresh_name "$n"; done
finish() { echo "$passes passed, $fails failed"; [ "$fails" = 0 ]; exit; }
err() { "${P[@]}" -d "$DB" -f "$1" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p; t; s/^.*ERROR: .*/ERROR/p' | head -1; }
q() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "$1" 2>&1 | tail -1; }
fp() { "${P[@]}" -d "$DB" -f "$REPO/sql/live/fingerprint.sql" | md5sum; }
s() { echo "$REPO/sql/$1.sql"; }
chain() { for f in "$@"; do e=$(err "$(s "$f")"); [ -z "$e" ] || { echo "$f:$e"; return; }; done; }
fresh() { claim "$1"; DB=$1; "$REPO/tests/lib/build_live.sh" "$DB" --until zella_message_caller_match > /dev/null; local rc=$?
  mark "$DB"; [ $rc = 0 ] || { bad "build $1"; finish; }; }
SIG_AV='public.zella_ai_voice(text,uuid,text,jsonb)'
SIG_CC='public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)'
TWO="select left(md5(pg_get_functiondef('$SIG_AV'::regprocedure)), 8) || '/' || left(md5(pg_get_functiondef('$SIG_CC'::regprocedure)), 8)"
# a behavior file: "ALL PASSED (n checks)", or where it stopped and how many checks passed before
beh() { local out; out=$("${P[@]}" -d "$DB" -f "$1" 2>&1)
  echo "$out" | grep -qx 'ALL PASSED' && echo "ALL PASSED ($(echo "$out" | grep -c '^PASS ') checks)" \
    || echo "$(echo "$out" | grep -c '^PASS ') passed, then: $(echo "$out" | grep -m1 -oE 'FAILED: .*|ERROR: .*')"; }

MAIN=${DB}; fresh "$MAIN"
# production's zella_ai_voice and zella_create_callback before #678 and #725 (923639e6, f9221c13): kept as text for the
# exact pair checks below
b64() { "${P[@]}" -d "$DB" -c "select translate(encode(convert_to(pg_get_functiondef('$1'::regprocedure), 'UTF8'), 'base64'), E'\n', '')"; }
AV0=$(b64 "$SIG_AV"); CC0=$(b64 "$SIG_CC")
r=$(chain zella_message_caller_match zella_callback_customer); [ -z "$r" ] || { bad "production since 7 Dec 2026: $r"; finish; }
[ "$(q "$TWO")" = cf2dacc9/da0bf254 ] && ok "production now (#678, #725): zella_ai_voice cf2dacc9, zella_create_callback da0bf254" || { bad "base: $(q "$TWO")"; finish; }
M678=$(beh "$REPO/tests/message_caller_match/behavior.sql")
B=$(fp)
[ -z "$(err "$F")" ] && [ "$(q "$TWO")" = 45d405b3/9285ad0b ] \
  && ok "applies on top: zella_ai_voice 45d405b3 and zella_create_callback 9285ad0b, exactly what #678 and #725 make of this file's own versions" \
  || bad "apply: $(err "$F") $(q "$TWO")"
A=$(fp)
[ -z "$(err "$F")" ] && [ "$(fp)" = "$A" ] && ok "applies twice, same state" || bad "second apply: $(err "$F")"
[ "$(err "$CBR")" = ROLLBACK_DRIFT ] && [ "$(fp)" = "$A" ] && ok "#725's rollback refuses while this file sits on top (ROLLBACK_DRIFT), changing nothing" || bad "#725 rollback under this file: $(err "$CBR")"
[ "$(err "$MCR")" = ROLLBACK_DRIFT ] && [ "$(fp)" = "$A" ] && ok "#678's rollback refuses while this file sits on top (ROLLBACK_DRIFT), changing nothing" || bad "#678 rollback under this file: [$(err "$MCR")]"
[[ "$("${P[@]}" -d "$DB" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [[ "$("${P[@]}" -d "$DB" -c "set default_transaction_isolation = 'repeatable read'" -f "$RB" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fp)" = "$A" ] \
  && ok "the file and its rollback run only at read committed, under the schema change lock (ISOLATION_REQUIRED), nothing changed" || bad "isolation"
q "update public.zella_function_archive set definition = definition || ' ' where migration = 'zella_tool_policy_shared' and signature = '$SIG_AV'" > /dev/null
[ "$(err "$RB")" = ROLLBACK_DRIFT ] && [ "$(fp)" = "$A" ] && ok "a drifted archive stops the rollback (ROLLBACK_DRIFT), changing nothing" || bad "drifted archive: $(err "$RB") $(q "$TWO")"
q "update public.zella_function_archive set definition = left(definition, length(definition) - 1) where migration = 'zella_tool_policy_shared' and signature = '$SIG_AV'" > /dev/null
[ -z "$(err "$RB")" ] && [ "$(q "$TWO")" = cf2dacc9/da0bf254 ] && [ "$(fp)" = "$B" ] \
  && ok "the rollback puts cf2dacc9 and da0bf254 back exactly (structure fingerprint)" || bad "rollback: $(err "$RB") $(q "$TWO")"
[ -z "$(err "$RB")" ] && [ "$(fp)" = "$B" ] && ok "the rollback runs twice" || bad "second rollback: $(err "$RB")"
# an archived copy whose text no longer matches its checksum: the file refuses it, never keeps it (as #731, CodeAnt)
q "insert into public.zella_function_archive (migration, signature, definition, definition_md5)
   values ('zella_tool_policy_shared', '$SIG_AV', pg_get_functiondef('$SIG_AV'::regprocedure) || ' ', md5(pg_get_functiondef('$SIG_AV'::regprocedure)))" > /dev/null
[ "$(err "$F")" = VERSION_MISMATCH ] && [ "$(fp)" = "$B" ] && [ "$(q "$TWO")" = cf2dacc9/da0bf254 ] \
  && ok "an archived copy whose text no longer matches its checksum stops the file (VERSION_MISMATCH), changing nothing" || bad "tampered archive: $(err "$F") $(q "$TWO")"
q "delete from public.zella_function_archive where migration = 'zella_tool_policy_shared'" > /dev/null
[ -z "$(err "$F")" ] && [ "$(fp)" = "$A" ] && ok "applies again after the rollback, same state" || bad "re-apply: $(err "$F")"
# a re-run on this file's own versions checks their archived originals too: one missing or altered stops it
# (VERSION_MISMATCH), changing nothing, rather than succeeding with a rollback that would then refuse (CodeAnt on #733)
for sig in 'public.zella_ai_tool(text,uuid,text,jsonb,text)' "$SIG_AV" 'public.zella_transfer_destination(text,text,text,text)' "$SIG_CC"; do
  w="migration = 'zella_tool_policy_shared' and signature = '$sig'"
  q "update public.zella_function_archive set migration = 'zz_hidden' where $w" > /dev/null; f0=$(fp)
  e1=$(err "$F"); f1=$(fp)
  q "update public.zella_function_archive set migration = 'zella_tool_policy_shared' where migration = 'zz_hidden' and signature = '$sig'" > /dev/null
  q "update public.zella_function_archive set definition = definition || ' ' where $w" > /dev/null; g0=$(fp)
  e2=$(err "$F"); g1=$(fp)
  q "update public.zella_function_archive set definition = left(definition, length(definition) - 1) where $w" > /dev/null
  [ "$e1" = VERSION_MISMATCH ] && [ "$e2" = VERSION_MISMATCH ] && [ "$f1" = "$f0" ] && [ "$g1" = "$g0" ] && [ -z "$(err "$F")" ] && [ "$(fp)" = "$A" ] \
    && ok "a re-run with the archived original of ${sig%%(*} missing, or altered, stops (VERSION_MISMATCH), nothing changed" \
    || bad "re-run, archive of ${sig%%(*}: missing [$e1] altered [$e2]"
done
# exact pairs on a re-run (backend review of #733): an archived original that is whole but is the other version this
# file accepts (production's before #678 for zella_ai_voice 45d405b3, before #725 for zella_create_callback 9285ad0b)
# stops it (VERSION_MISMATCH), nothing changed, as the rollback would refuse it
for x in "$SIG_AV|$AV0|923639e6" "$SIG_CC|$CC0|f9221c13"; do
  IFS='|' read -r sig b v <<< "$x"
  w="migration = 'zella_tool_policy_shared' and signature = '$sig'"
  q "update public.zella_function_archive set migration = 'zz_hidden' where $w;
     insert into public.zella_function_archive (migration, signature, definition, definition_md5)
     select 'zella_tool_policy_shared', '$sig', t, md5(t) from (select convert_from(decode('$b', 'base64'), 'UTF8') t) x" > /dev/null
  got=$(q "select left(definition_md5, 8) || '/' || (md5(definition) = definition_md5) from public.zella_function_archive where $w"); f0=$(fp)
  e=$(err "$F"); f1=$(fp)
  q "delete from public.zella_function_archive where $w;
     update public.zella_function_archive set migration = 'zella_tool_policy_shared' where migration = 'zz_hidden' and signature = '$sig'" > /dev/null
  [ "$got" = "$v/true" ] && [ "$e" = VERSION_MISMATCH ] && [ "$f1" = "$f0" ] && [ -z "$(err "$F")" ] && [ "$(fp)" = "$A" ] \
    && ok "a re-run with ${sig%%(*}'s archive holding the other accepted original ($v, whole) stops (VERSION_MISMATCH), nothing changed" \
    || bad "re-run, ${sig%%(*} archive $got: [$e]"
done

# behavior on top of #678 and #725
# test.sql stops at its first failed assert and ends with one PASS line (tests/lib/live_migration_check.sh)
out=$("${P[@]}" -d "$DB" -f "$REPO/tests/tool_policy_shared/test.sql" 2>&1) && echo "$out" | grep -q '^PASS one tool policy' \
  && ok "this file's behavior holds on top of #678 and #725: tests/tool_policy_shared/test.sql passes (every assert)" || bad "tool policy behavior: $(echo "$out" | grep -m1 ERROR)"
[ "$(beh "$REPO/tests/message_caller_match/behavior.sql")" = "$M678" ] \
  && ok "#678's caller match holds: its behavior file gives exactly what it gives on production now ($M678)" || bad "#678 behavior: [$(beh "$REPO/tests/message_caller_match/behavior.sql")] was [$M678]"
C=${MAIN}_c
if ! clone "$MAIN" "$C"; then bad "#725 behavior: the copy $C could not be made (the check did not run)"; else DB=$C
[ -z "$(err "$(s zella_callback_scheduling_edit)")" ] || bad "callback scheduling edit on the copy"
case "$(beh "$REPO/tests/callback_customer/behavior.sql")" in "ALL PASSED"*) ok "#725's callback key holds: tests/callback_customer/behavior.sql $(beh "$REPO/tests/callback_customer/behavior.sql") (on a copy with main's callback scheduling edit, which it also checks)";;
  *) bad "#725 behavior: $(beh "$REPO/tests/callback_customer/behavior.sql")";; esac
DB=$MAIN; dropmade "$C" || bad "cleanup of $C"; fi

# contact window's zella_create_callback with #725 on it (contact window applied before #678 and #725)
fresh "${MAIN}_w"
r=$(chain zella_admin_access_safety zella_live_switches zella_customer_timezone zella_reminder_times zella_usage_month zella_contact_window zella_message_caller_match zella_callback_customer)
[ -z "$r" ] && [ "$(q "$TWO")" = cf2dacc9/3a3e563f ] && ok "contact window, then #678 and #725: zella_create_callback 3a3e563f" || { bad "contact window chain: [$r] $(q "$TWO")"; finish; }
W=$(fp)
[ -z "$(err "$F")" ] && [ "$(q "$TWO")" = 45d405b3/8786da22 ] && ok "on it the file gives zella_create_callback 8786da22 (#725's md5 for this file on contact window's)" || bad "on contact window: $(err "$F") $(q "$TWO")"
[ -z "$(err "$RB")" ] && [ "$(q "$TWO")" = cf2dacc9/3a3e563f ] && [ "$(fp)" = "$W" ] && ok "and rolls back to 3a3e563f exactly" || bad "rollback on contact window: $(err "$RB") $(q "$TWO")"
finish
