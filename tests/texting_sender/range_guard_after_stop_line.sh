#!/usr/bin/env bash
# sql/zella_texting_range_guard.sql on top of #727 (owner decision D-258, 7 Dec 2026): on ISOLATED copies of production's
# database (tests/lib/build_live.sh) with #678, #725 and #727 (sql/zella_contact_key.sql, sql/zella_sms_stop_line.sql;
# fake vault secret) and the messaging safety order up to the texting sender. Never production (QA-1). Made up data and
# fake numbers (SEC-4); nothing is sent (NN-3). Checks:
#   - the base: zella_log_outbound_sms e0da1b39 (#727's on the sender's). Built in the D-258 order (#727 first) when the
#     rebuilt live switches, contact window and sender files are there, else in the earlier order (the messaging files,
#     then #678, #725 and #727), which gives the same functions (#730 to #732);
#   - the file applies, twice: zella_log_outbound_sms d44ad95c, exactly what #727 makes of this file's own version;
#   - #727's and the sender's rollbacks refuse while this file sits on top (ROLLBACK_DRIFT), changing nothing;
#   - the rollback puts e0da1b39 back exactly (structure fingerprint), twice; a drifted archive stops it; the file
#     applies again to the same state; then the inbound file still applies on top;
#   - the other order (this file, then #727 on top, d44ad95c too): this file's rollback refuses (ROLLBACK_DRIFT), nothing
#     changed, until #727 is rolled back first; then it restores the sender's version exactly;
#   - both files run only at read committed (ISOLATION_REQUIRED, nothing changed);
#   - across businesses (TEN-7, as for the sender): A logging from B's registered number is blocked and A's own task
#     skipped; C's refusal naming B's task leaves it in progress; a held text (paused range) naming B's task leaves it in
#     progress too;
#   - behavior: the stop line survives (tests/sms_stop_line/behavior.sql); a burst to one range is held (status held,
#     texting_range_paused) while another range goes; the dispatch boundary still blocks another number; a live text
#     over 1600 characters is logged at 1600 with its stop line kept whole.
#   ZTEST_DB (default zrg727_$$) and ZPG_TEMPLATE (default zlive) choose the names; every database made here is dropped.
# Base: tests/lib/build_live.sh --until zella_message_caller_match, production's state before #678, whether sql/MANIFEST
# lists #678, #725 and #727 yet (#729) or not; the files after it are applied here, in the order each check names.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZTEST_DB:-zrg727_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
F="$REPO/sql/zella_texting_range_guard.sql"; RB="$REPO/sql/rollback/zella_texting_range_guard_rollback.sql"
SLR="$REPO/sql/rollback/zella_sms_stop_line_rollback.sql"; TSR="$REPO/sql/rollback/zella_texting_sender_rollback.sql"
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
made=()
cleanup() { for d in "${made[@]}"; do "${P[@]}" -d postgres -c "drop database if exists \"$d\" with (force)" > /dev/null 2>&1; done; }
trap cleanup EXIT
finish() { echo "$passes passed, $fails failed"; [ "$fails" = 0 ]; exit; }
err() { "${P[@]}" -d "$DB" -f "$1" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p; t; s/^.*ERROR: .*/ERROR/p' | head -1; }
q() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "$1" 2>&1 | tail -1; }
t() { local got; got=$(q "$2"); [ "$got" = "$3" ] && ok "$1" || bad "$1: got [$got] want [$3]"; }
fp() { "${P[@]}" -d "$DB" -f "$REPO/sql/live/fingerprint.sql" | md5sum; }
s() { echo "$REPO/sql/$1.sql"; }
LOQ="select left(md5(pg_get_functiondef('public.zella_log_outbound_sms(uuid,uuid,text,text,text,text,text,jsonb)'::regprocedure)), 8)"
secret() { q "insert into vault.secrets (name, secret) values ('zella_contact_hash_key', 'test-secret-contact-key')" > /dev/null; }
chain() { for f in "$@"; do e=$(err "$(s "$f")"); [ -z "$e" ] || { echo "$f:$e"; return; }; done; }
fresh() { "${P[@]}" -d postgres -c "drop database if exists \"$DB\" with (force)" > /dev/null 2>&1; "$REPO/tests/lib/build_live.sh" "$DB" --until zella_message_caller_match > /dev/null || { bad "build"; finish; }; secret; }
MSO="zella_admin_access_safety zella_live_switches zella_customer_timezone zella_reminder_times zella_usage_month zella_contact_window zella_texting_registration zella_texting_sender"

zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1; made+=("$DB")
fresh; r=$(chain zella_message_caller_match zella_callback_customer zella_contact_key zella_sms_stop_line $MSO)
if [ -z "$r" ]; then order="D-258 order (#678, #725, #727, then the messaging files)"
else fresh; r=$(chain $MSO zella_message_caller_match zella_callback_customer zella_contact_key zella_sms_stop_line)
  order="earlier order (the messaging files, then #678, #725, #727)"; [ -z "$r" ] || { bad "base: $r"; finish; }
fi
[ "$(q "$LOQ")" = e0da1b39 ] && ok "base, $order: zella_log_outbound_sms e0da1b39" || { bad "base: $(q "$LOQ")"; finish; }
B=$(fp)
[ -z "$(err "$F")" ] && [ "$(q "$LOQ")" = d44ad95c ] && ok "applies on top: zella_log_outbound_sms d44ad95c, exactly what #727 makes of this file's own version" || bad "apply: $(err "$F") $(q "$LOQ")"
A=$(fp)
[ -z "$(err "$F")" ] && [ "$(fp)" = "$A" ] && ok "applies twice, same state" || bad "second apply: $(err "$F")"
[[ "$("${P[@]}" -d "$DB" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [[ "$("${P[@]}" -d "$DB" -c "set default_transaction_isolation = 'repeatable read'" -f "$RB" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fp)" = "$A" ] \
  && ok "the file and its rollback run only at read committed (ISOLATION_REQUIRED), nothing changed" || bad "isolation"
[ "$(err "$SLR")" = ROLLBACK_DRIFT ] && [ "$(fp)" = "$A" ] && ok "#727's rollback refuses while this file sits on top (ROLLBACK_DRIFT), changing nothing" || bad "#727 rollback under this file: $(err "$SLR")"
[ "$(err "$TSR")" = ROLLBACK_DRIFT ] && [ "$(fp)" = "$A" ] && ok "the sender's rollback refuses while this file sits on top (ROLLBACK_DRIFT), changing nothing" || bad "sender rollback under this file: $(err "$TSR")"
q "update public.zella_function_archive set definition = definition || ' ' where migration = 'zella_texting_range_guard'" > /dev/null
[ "$(err "$RB")" = ROLLBACK_DRIFT ] && [ "$(fp)" = "$A" ] && ok "a drifted archive stops the rollback (ROLLBACK_DRIFT), changing nothing" || bad "drifted archive: $(err "$RB") $(q "$LOQ")"
q "update public.zella_function_archive set definition = left(definition, length(definition) - 1) where migration = 'zella_texting_range_guard'" > /dev/null
[ -z "$(err "$RB")" ] && [ "$(q "$LOQ")" = e0da1b39 ] && [ "$(fp)" = "$B" ] && ok "the rollback puts e0da1b39 back exactly (structure fingerprint)" || bad "rollback: $(err "$RB") $(q "$LOQ")"
[ -z "$(err "$RB")" ] && [ "$(fp)" = "$B" ] && ok "the rollback runs twice" || bad "second rollback: $(err "$RB")"
[ -z "$(err "$F")" ] && [ "$(fp)" = "$A" ] && ok "applies again after the rollback, same state" || bad "re-apply: $(err "$F")"
I=${DB}_i; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$I" || exit 1; made+=("$I")
"${P[@]}" -d postgres -c "create database \"$I\" template \"$DB\"" > /dev/null; o=$DB; DB=$I
r=$(chain zella_shared_number_stop zella_texting_inbound); [ -z "$r" ] && ok "the inbound file (with the shared number stop it needs) still applies on top" || bad "inbound on top: $r"
DB=$o

# behavior
q "delete from vault.secrets where name = 'zella_contact_hash_key'" > /dev/null
out=$("${P[@]}" -d "$DB" -f "$REPO/tests/sms_stop_line/behavior.sql" 2>&1); secret
echo "$out" | grep -qx 'ALL PASSED' && ok "the stop line survives: tests/sms_stop_line/behavior.sql ALL PASSED ($(echo "$out" | grep -c '^PASS ') checks)" \
  || bad "stop line behavior: $(echo "$out" | grep -m1 -E 'FAILED|ERROR')"
X=c7280000-0000-0000-0000-0000000000
q "insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('${X}a1', 'Range Salon', 'UTC', true, 'active');
   insert into public.customers (id, business_id, first_name, phone) values ('${X}c1', '${X}a1', 'Pat', '+15555550111');
   insert into public.business_phone_numbers (business_id, e164, status) values ('${X}a1', '+15555550191', 'active');
   insert into public.texting_registrations (business_id, status, approved_at) values ('${X}a1', 'approved', now());
   insert into public.platform_settings (key, value) values ('sms_range_burst_limit', '2'), ('sms_live', 'false') on conflict (key) do update set value = excluded.value" > /dev/null
lg() { echo "public.zella_log_outbound_sms('${X}a1', null, '$1', '+15555550191', 'Hello. Reply STOP to opt out.', 'rg727-test:$2', 'queued') ->> 'status'"; }
t "a burst to one range: two texts go, the third is held (texting_range_paused)" "select ($(lg +15555550121 1)) || '/' || ($(lg +15555550122 2)) || '/' || ($(lg +15555550123 3))" "queued/queued/held"
t "another range still goes" "select $(lg +15554440124 4)" queued
t "the dispatch boundary still blocks another number (sender_not_business_number)" \
  "select r ->> 'status' || '/' || (r ->> 'reason') from (select public.zella_log_outbound_sms('${X}a1', null, '+15554440125', '+15555550100', 'Hello. Reply STOP to opt out.', 'rg727-test:5', 'queued') r) x" "blocked/sender_not_business_number"
t "a live text over 1600 characters is logged at 1600, its stop line kept whole (#727's log fit)" \
  "select public.zella_log_outbound_sms('${X}a1', null, '+15553330126', '+15555550191', repeat('a', 1700) || '. Reply STOP to opt out.', 'rg727-test:6', 'queued') ->> 'status';
   select length(message_body) <= 1600 and message_body like '%... Reply STOP to opt out.' from public.sms_messages where metadata ->> 'dedupe_key' = 'rg727-test:6'" "t"

# across businesses (TEN-7): another business's number is never a sender, and a refusal or a hold finishes only the
# refusing business's own task
q "insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('${X}b1', 'Other Number Salon', 'UTC', true, 'active'), ('${X}d1', 'Third Salon', 'UTC', true, 'active');
   insert into public.customers (id, business_id, first_name, phone) values ('${X}c3', '${X}b1', 'Lee', '+15555550113'), ('${X}c4', '${X}d1', 'Kim', '+15555550114');
   insert into public.business_phone_numbers (business_id, e164, status) values ('${X}b1', '+15555550192', 'active');
   insert into public.texting_registrations (business_id, status, approved_at) values ('${X}b1', 'approved', now())" > /dev/null
task() { q "insert into public.followup_tasks (business_id, customer_id, kind, channel, status, due_at, max_attempts, attempts) values ('${X}$1', '${X}$2', 'no_response_follow_up', 'sms', 'in_progress', now(), 2, 1) returning id"; }
TB=$(task b1 c3); TA=$(task a1 c1)
t "business A logging a live text from business B's registered number is blocked (sender_not_business_number)" \
  "select r ->> 'status' || '/' || (r ->> 'reason') from (select public.zella_log_outbound_sms('${X}a1', '${X}c1', '+15555550111', '+15555550192', 'Hello. Reply STOP to opt out.', 'rg727-test:7', 'queued', jsonb_build_object('task_id', '$TA')) r) x" "blocked/sender_not_business_number"
t "A's refusal finished A's own claimed task as skipped" "select status || '/' || outcome from public.followup_tasks where id = '$TA'" "skipped/sender_not_business_number"
t "business C's refusal naming B's claimed task leaves B's task in progress (TEN-3, TEN-13)" \
  "select (public.zella_log_outbound_sms('${X}d1', '${X}c4', '+15555550114', '+15555550192', 'Hello. Reply STOP to opt out.', 'rg727-test:8', 'queued', jsonb_build_object('task_id', '$TB')) ->> 'status') || '/' || (select status from public.followup_tasks where id = '$TB')" "blocked/in_progress"
t "a held text (paused range) of business A naming B's claimed task leaves B's task in progress" \
  "select (public.zella_log_outbound_sms('${X}a1', '${X}c1', '+15555550127', '+15555550191', 'Hello. Reply STOP to opt out.', 'rg727-test:9', 'queued', jsonb_build_object('task_id', '$TB')) ->> 'status') || '/' || (select status from public.followup_tasks where id = '$TB')" "held/in_progress"

# the other order: this file first, then #727 on top; rolled back newest first only
DB=${o}_o; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1; made+=("$DB"); fresh
r=$(chain zella_message_caller_match zella_callback_customer zella_contact_key)
if [ -n "$(chain $MSO)" ]; then fresh; r=$(chain $MSO zella_message_caller_match zella_callback_customer zella_contact_key); fi
if [ -n "$r" ] || [ "$(q "$LOQ")" != d4822732 ]; then bad "other order base: [$r] $(q "$LOQ")"
else
  O0=$(fp)
  [ -z "$(err "$F")" ] && [ -z "$(err "$REPO/sql/zella_sms_stop_line.sql")" ] && [ "$(q "$LOQ")" = d44ad95c ] && ok "other order: this file, then #727, gives the same d44ad95c" || bad "other order apply: $(q "$LOQ")"
  O1=$(fp)
  m=$("${P[@]}" -d "$DB" -f "$RB" 2>&1 | grep -m1 -o 'ROLLBACK_DRIFT: .*')
  [[ "$m" == *"roll back sql/zella_sms_stop_line.sql first"* ]] && [ "$(fp)" = "$O1" ] && ok "other order: this file's rollback refuses while #727 sits on top (\"$m\"), changing nothing" || bad "other order rollback under #727: [$m]"
  [ -z "$(err "$SLR")" ] && [ -z "$(err "$RB")" ] && [ "$(q "$LOQ")" = d4822732 ] && [ "$(fp)" = "$O0" ] \
    && ok "other order: #727's rollback, then this file's, gives the sender's d4822732 and the structure exactly" || bad "other order undo: $(q "$LOQ")"
fi
finish
