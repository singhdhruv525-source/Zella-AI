#!/usr/bin/env bash
# sql/zella_emergency_alert_email.sql on top of #678 and #725 (owner decision D-258, 7 Dec 2026): on ISOLATED copies of
# production's database (tests/lib/build_live.sh) with what production has since 7 Dec 2026 (#678
# sql/zella_message_caller_match.sql, then #725 sql/zella_callback_customer.sql) and #235 (sql/zella_tool_policy_shared.sql),
# which this file needs. Never production (QA-1). Made up data (SEC-4); nothing is sent and no call is made (NN-3).
#   - the base: zella_ai_voice 45d405b3 (#235 with #678 and #725). Built in the D-258 order (#678, #725, then #235) when
#     #235's file takes production's current version, else in the earlier order (#235, then #678 and #725), which #725
#     itself lists as the same function;
#   - the file applies, twice, and gives zella_ai_voice 84dc18a8: exactly what #678 and #725 make of this file's own
#     version (the md5 #725 lists for it), so the caller match and the emergency's caller ID customer stay;
#   - #725's, #678's and #235's rollbacks refuse while this file sits on top, changing nothing;
#   - the rollback puts 45d405b3 back exactly (structure fingerprint), twice; a drifted archive stops it; the file
#     applies again to the same state;
#   - behavior: this file's own checks (test.sql) pass; #725's behavior file passes; #678's behavior file runs exactly
#     as far as before this file (where #725 changed its cases 16 and 16b by the owner's decision).
#   ZTEST_DB (default zee678_$$) and ZPG_TEMPLATE (default zlive) choose the names; every database made here is dropped.
# Base: tests/lib/build_live.sh --until zella_message_caller_match, production's state before #678, whether sql/MANIFEST
# lists #678, #725 and #727 yet (#729) or not; the files after it are applied here, in the order each check names.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZTEST_DB:-zee678_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
F="$REPO/sql/zella_emergency_alert_email.sql"; RB="$REPO/sql/rollback/zella_emergency_alert_email_rollback.sql"
CBR="$REPO/sql/rollback/zella_callback_customer_rollback.sql"; MCR="$REPO/sql/rollback/zella_message_caller_match_rollback.sql"
TPR="$REPO/sql/rollback/zella_tool_policy_shared_rollback.sql"
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
made=()
cleanup() { for d in "${made[@]}"; do "${P[@]}" -d postgres -c "drop database if exists \"$d\" with (force)" > /dev/null 2>&1; done; }
trap cleanup EXIT
finish() { echo "$passes passed, $fails failed"; [ "$fails" = 0 ]; exit; }
err() { "${P[@]}" -d "$DB" -f "$1" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p; t; s/^.*ERROR: .*/ERROR/p' | head -1; }
q() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "$1" 2>&1 | tail -1; }
fp() { "${P[@]}" -d "$DB" -f "$REPO/sql/live/fingerprint.sql" | md5sum; }
s() { echo "$REPO/sql/$1.sql"; }
chain() { for f in "$@"; do e=$(err "$(s "$f")"); [ -z "$e" ] || { echo "$f:$e"; return; }; done; }
fresh() { "${P[@]}" -d postgres -c "drop database if exists \"$DB\" with (force)" > /dev/null 2>&1; "$REPO/tests/lib/build_live.sh" "$DB" --until zella_message_caller_match > /dev/null || { bad "build"; finish; }; }
AV="select left(md5(pg_get_functiondef('public.zella_ai_voice(text,uuid,text,jsonb)'::regprocedure)), 8)"
beh() { local out; out=$("${P[@]}" -d "$DB" -f "$1" 2>&1)
  echo "$out" | grep -qx 'ALL PASSED' && echo "ALL PASSED ($(echo "$out" | grep -c '^PASS ') checks)" \
    || echo "$(echo "$out" | grep -c '^PASS ') passed, then: $(echo "$out" | grep -m1 -oE 'FAILED: .*|ERROR: .*')"; }

zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1; made+=("$DB")
fresh; r=$(chain zella_message_caller_match zella_callback_customer zella_tool_policy_shared)
if [ -z "$r" ]; then order="D-258 order (#678, #725, then #235)"
else fresh; r=$(chain zella_tool_policy_shared zella_message_caller_match zella_callback_customer); order="earlier order (#235, then #678 and #725)"
  [ -z "$r" ] || { bad "base: $r"; finish; }
fi
[ "$(q "$AV")" = 45d405b3 ] && ok "base, $order: zella_ai_voice 45d405b3" || { bad "base: $(q "$AV")"; finish; }
M678=$(beh "$REPO/tests/message_caller_match/behavior.sql")
B=$(fp)
[ -z "$(err "$F")" ] && [ "$(q "$AV")" = 84dc18a8 ] && ok "applies on top: zella_ai_voice 84dc18a8, exactly what #678 and #725 make of this file's own version" || bad "apply: $(err "$F") $(q "$AV")"
A=$(fp)
[ -z "$(err "$F")" ] && [ "$(fp)" = "$A" ] && ok "applies twice, same state" || bad "second apply: $(err "$F")"
for x in "#725|$CBR" "#678|$MCR" "#235|$TPR"; do
  e=$(err "${x#*|}"); [ -n "$e" ] && [ "$(fp)" = "$A" ] && ok "${x%%|*}'s rollback refuses while this file sits on top ($e), changing nothing" || bad "${x%%|*} rollback under this file: [$e]"
done
q "update public.zella_function_archive set definition = definition || ' ' where migration = 'zella_emergency_alert_email' and signature = 'public.zella_ai_voice(text,uuid,text,jsonb)'" > /dev/null
[ "$(err "$RB")" = ROLLBACK_DRIFT ] && [ "$(fp)" = "$A" ] && ok "a drifted archive stops the rollback (ROLLBACK_DRIFT), changing nothing" || bad "drifted archive: $(err "$RB") $(q "$AV")"
q "update public.zella_function_archive set definition = left(definition, length(definition) - 1) where migration = 'zella_emergency_alert_email' and signature = 'public.zella_ai_voice(text,uuid,text,jsonb)'" > /dev/null
[ -z "$(err "$RB")" ] && [ "$(q "$AV")" = 45d405b3 ] && [ "$(fp)" = "$B" ] && ok "the rollback puts 45d405b3 back exactly (structure fingerprint)" || bad "rollback: $(err "$RB") $(q "$AV")"
[ -z "$(err "$RB")" ] && [ "$(fp)" = "$B" ] && ok "the rollback runs twice" || bad "second rollback: $(err "$RB")"
[ -z "$(err "$F")" ] && [ "$(fp)" = "$A" ] && ok "applies again after the rollback, same state" || bad "re-apply: $(err "$F")"

out=$("${P[@]}" -d "$DB" -f "$REPO/tests/emergency_alert_email/test.sql" 2>&1) && echo "$out" | grep -q 'PASS emergency alert email' \
  && ok "this file's behavior holds on top of #678 and #725: tests/emergency_alert_email/test.sql passes" || bad "emergency email behavior: $(echo "$out" | grep -m1 ERROR)"
[ "$(beh "$REPO/tests/message_caller_match/behavior.sql")" = "$M678" ] \
  && ok "#678's caller match holds: its behavior file gives exactly what it gave before this file ($M678)" || bad "#678 behavior: [$(beh "$REPO/tests/message_caller_match/behavior.sql")] was [$M678]"
C=${DB}_c; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$C" || exit 1; made+=("$C")
"${P[@]}" -d postgres -c "create database \"$C\" template \"$DB\"" > /dev/null; o=$DB; DB=$C
[ -z "$(err "$(s zella_callback_scheduling_edit)")" ] || bad "callback scheduling edit on the copy"
case "$(beh "$REPO/tests/callback_customer/behavior.sql")" in "ALL PASSED"*) ok "#725's callback key holds: tests/callback_customer/behavior.sql $(beh "$REPO/tests/callback_customer/behavior.sql") (on a copy with main's callback scheduling edit)";;
  *) bad "#725 behavior: $(beh "$REPO/tests/callback_customer/behavior.sql")";; esac
DB=$o
finish
