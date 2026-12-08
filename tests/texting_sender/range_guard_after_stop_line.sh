#!/usr/bin/env bash
# sql/zella_texting_range_guard.sql on top of #727 (owner decision D-258, 7 Dec 2026): on ISOLATED copies of production's
# database (tests/lib/build_live.sh) with #678, #725 and #727 (sql/zella_contact_key.sql, sql/zella_sms_stop_line.sql;
# fake vault secret) and the messaging safety order up to the texting sender. Never production (QA-1). Made up data and
# fake numbers (SEC-4); nothing is sent (NN-3). Checks:
#   - the base: zella_log_outbound_sms e0da1b39 (#727's on the sender's). Built in the D-258 order (#727 first) when the
#     rebuilt live switches, contact window and sender files are there, else in the earlier order (the messaging files,
#     then #678, #725 and #727), which gives the same functions (#730 to #732);
#   - the file applies, twice: zella_log_outbound_sms 4e198fda, exactly what #727's edit makes of this file's own version;
#   - #727's and the sender's rollbacks refuse while this file sits on top (ROLLBACK_DRIFT), changing nothing;
#   - the rollback puts e0da1b39 back exactly (structure fingerprint), twice; a drifted archive stops it; the file
#     applies again to the same state; then the inbound file still applies on top;
#   - the other order (this file first, 2c1420a6): #727, applied and not editable, refuses on top (VERSION_MISMATCH),
#     nothing changed; this file's rollback restores the sender's version exactly;
#   - the work envelope (owner ruling on #736) with sql/zella_envelope_reminders.sql and
#     sql/zella_envelope_followup_texts.sql on top: an enveloped task or reminder is held or skipped with its right
#     claim token, the hold and alert kept; a wrong or absent token refuses it (unchanged) while the text is still not
#     sent; a task claimed without an envelope is held as before; another business never finishes it, even with its
#     token; the token is never stored (every public and vault table scanned) or returned; zella_text_item_finish is
#     not callable by the service role;
#   - both files run only at read committed (ISOLATION_REQUIRED, nothing changed);
#   - across businesses (TEN-7, as for the sender): A logging from B's registered number is blocked and A's own task
#     skipped; C's refusal naming B's task leaves it in progress; a held text (paused range) naming B's task leaves it in
#     progress too;
#   - behavior: the stop line survives (tests/sms_stop_line/behavior.sql); a burst to one range is held (status held,
#     texting_range_paused) while another range goes; the dispatch boundary still blocks another number; a live text
#     over 1600 characters is logged at 1600 with its stop line kept whole.
#   ZTEST_DB (default zrg727_$$) and ZPG_TEMPLATE (default zlive) choose the names; every database made here is dropped,
#   and only those (by OID): a ZTEST_DB, or a name derived from it, that already exists is refused up front.
#   Not supported: two runs at once with the same ZTEST_DB. The default names are run-unique (<pid>), so this only
#   happens when one is set by hand; build_live.sh drops and rebuilds a name, and a database is dropped by name after
#   its OID is checked, so two runs sharing a name could still remove each other's database.
# Base: tests/lib/build_live.sh --until zella_message_caller_match, production's state before #678, whether sql/MANIFEST
# lists #678, #725 and #727 yet (#729) or not; the files after it are applied here, in the order each check names.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZTEST_DB:-zrg727_$$}
# the suite makes databases named ZTEST_DB plus a suffix of up to 2 characters (_i, _e, _o): a name too long for them is
# refused here, before anything is built or dropped, never halfway through (CodeAnt on #735, the same pattern)
SUFFIX_MAX=2
[[ "$DB" =~ ^z[a-z0-9_]{1,$((40 - SUFFIX_MAX))}$ ]] || { echo "REFUSED: ZTEST_DB is too long or not a test database name: '$DB' (z..., lower case, at most $((41 - SUFFIX_MAX)) characters: this suite adds suffixes of up to $SUFFIX_MAX)" >&2; exit 1; }
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
F="$REPO/sql/zella_texting_range_guard.sql"; RB="$REPO/sql/rollback/zella_texting_range_guard_rollback.sql"
SLR="$REPO/sql/rollback/zella_sms_stop_line_rollback.sql"; TSR="$REPO/sql/rollback/zella_texting_sender_rollback.sql"
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
# every database this run makes is recorded by its OID once it exists, and only that very database is dropped (the
# MADE/dropmade pattern of tests/security/run.sh): a name that already exists is refused, never dropped or rebuilt
# (as CodeAnt found on #732). Each name is taken with create database, which fails when it exists, before it is built
declare -A MADE=()
dboid() { "${P[@]}" -d postgres -c "select oid from pg_database where datname = '$1'"; }
mark() { local o; o=$(dboid "$1") || { echo "FAIL $1: its OID could not be read; if this run made it, drop it by this exact name"; exit 1; }
  if [ -n "$o" ]; then MADE[$1]=$o; else unset "MADE[$1]"; fi; }
claim() { zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$1" || exit 1
  [ -z "$(dboid "$1")" ] && "${P[@]}" -d postgres -c "create database \"$1\" ${2:+template \"$2\"}" > /dev/null 2>&1 \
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
for n in "$DB" "${DB}_i" "${DB}_e" "${DB}_o"; do
  zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1
  [ -z "$(dboid "$n")" ] || { echo "REFUSED: $n already exists; this suite uses only databases it creates: set ZTEST_DB to a new name" >&2; exit 1; }
done
finish() { echo "$passes passed, $fails failed"; [ "$fails" = 0 ]; exit; }
err() { "${P[@]}" -d "$DB" -f "$1" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p; t; s/^.*ERROR: .*/ERROR/p' | head -1; }
q() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "$1" 2>&1 | tail -1; }
t() { local got; got=$(q "$2"); [ "$got" = "$3" ] && ok "$1" || bad "$1: got [$got] want [$3]"; }
fp() { "${P[@]}" -d "$DB" -f "$REPO/sql/live/fingerprint.sql" | md5sum; }
s() { echo "$REPO/sql/$1.sql"; }
NEWLOG=4e198fda; OWNLOG=2c1420a6   # this file's log on #727's (e0da1b39) and on the sender's (d4822732)
LOQ="select left(md5(pg_get_functiondef('public.zella_log_outbound_sms(uuid,uuid,text,text,text,text,text,jsonb)'::regprocedure)), 8)"
secret() { q "insert into vault.secrets (name, secret) values ('zella_contact_hash_key', 'test-secret-contact-key')" > /dev/null; }
chain() { for f in "$@"; do e=$(err "$(s "$f")"); [ -z "$e" ] || { echo "$f:$e"; return; }; done; }
# a fresh build of $DB: the copy this run made before (if any) is dropped first, by its OID; the name is then taken anew
fresh() { dropmade "$DB" || { bad "cleanup of $DB before its rebuild"; finish; }; claim "$DB"; "$REPO/tests/lib/build_live.sh" "$DB" --until zella_message_caller_match > /dev/null; local rc=$?
  mark "$DB"; [ $rc = 0 ] || { bad "build"; finish; }; secret; }
MSO="zella_admin_access_safety zella_live_switches zella_customer_timezone zella_reminder_times zella_usage_month zella_contact_window zella_texting_registration zella_texting_sender"

fresh; r=$(chain zella_message_caller_match zella_callback_customer zella_contact_key zella_sms_stop_line $MSO)
if [ -z "$r" ]; then order="D-258 order (#678, #725, #727, then the messaging files)"
else fresh; r=$(chain $MSO zella_message_caller_match zella_callback_customer zella_contact_key zella_sms_stop_line)
  order="earlier order (the messaging files, then #678, #725, #727)"; [ -z "$r" ] || { bad "base: $r"; finish; }
fi
[ "$(q "$LOQ")" = e0da1b39 ] && ok "base, $order: zella_log_outbound_sms e0da1b39" || { bad "base: $(q "$LOQ")"; finish; }
B=$(fp)
[ -z "$(err "$F")" ] && [ "$(q "$LOQ")" = $NEWLOG ] && ok "applies on top: zella_log_outbound_sms $NEWLOG" || bad "apply: $(err "$F") $(q "$LOQ")"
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
FIQ="select left(md5(pg_get_functiondef(p)), 8) || '/' || has_function_privilege('service_role', p, 'execute') from (select 'public.zella_text_item_finish(uuid,jsonb,boolean,text)'::regprocedure p) x"
t "the rollback puts the sender's zella_text_item_finish back (0b4ae294) with its service role grant" "$FIQ" "0b4ae294/true"
[ -z "$(err "$RB")" ] && [ "$(fp)" = "$B" ] && ok "the rollback runs twice" || bad "second rollback: $(err "$RB")"
# an archived copy whose text no longer matches its checksum, before the file is applied: it stops (VERSION_MISMATCH),
# nothing changed, rather than keep a copy the rollback could not restore (CodeAnt on #736)
for sig in 'public.zella_log_outbound_sms(uuid,uuid,text,text,text,text,text,jsonb)' 'public.zella_text_item_finish(uuid,jsonb,boolean,text)'; do
  q "insert into public.zella_function_archive (migration, signature, definition, definition_md5)
     values ('zella_texting_range_guard', '$sig', pg_get_functiondef('$sig'::regprocedure) || ' ', md5(pg_get_functiondef('$sig'::regprocedure)))" > /dev/null
  e=$(err "$F"); q "delete from public.zella_function_archive where migration = 'zella_texting_range_guard'" > /dev/null
  [ "$e" = VERSION_MISMATCH ] && [ "$(fp)" = "$B" ] \
    && ok "an archived ${sig%%(*} whose text no longer matches its checksum stops the file (VERSION_MISMATCH), nothing changed" || bad "tampered archive of ${sig%%(*}: [$e]"
done
[ -z "$(err "$F")" ] && [ "$(fp)" = "$A" ] && ok "applies again after the rollback, same state" || bad "re-apply: $(err "$F")"
# a re-run over this file's own versions: the archived original must be whole and the exact pair of the version found,
# else VERSION_MISMATCH, nothing changed (CodeAnt on #736; as #731, #732 and #733 check)
for sig in 'public.zella_log_outbound_sms(uuid,uuid,text,text,text,text,text,jsonb)' 'public.zella_text_item_finish(uuid,jsonb,boolean,text)'; do
  w="migration = 'zella_texting_range_guard' and signature = '$sig'"
  q "update public.zella_function_archive set definition = definition || ' ' where $w" > /dev/null
  e1=$(err "$F"); f1=$(fp)
  q "update public.zella_function_archive set definition = left(definition, length(definition) - 1) where $w" > /dev/null
  q "update public.zella_function_archive set migration = 'zz_hidden' where $w;
     insert into public.zella_function_archive (migration, signature, definition, definition_md5)
     select 'zella_texting_range_guard', '$sig', t, md5(t) from (select pg_get_functiondef('public.zella_sms_range(text)'::regprocedure) t) x" > /dev/null
  e2=$(err "$F"); f2=$(fp)
  q "delete from public.zella_function_archive where $w;
     update public.zella_function_archive set migration = 'zella_texting_range_guard' where migration = 'zz_hidden' and signature = '$sig'" > /dev/null
  [ "$e1" = VERSION_MISMATCH ] && [ "$e2" = VERSION_MISMATCH ] && [ "$f1" = "$A" ] && [ "$f2" = "$A" ] && [ -z "$(err "$F")" ] && [ "$(fp)" = "$A" ] \
    && ok "a re-run with the archived ${sig%%(*} altered, or whole but not its pair, stops (VERSION_MISMATCH), nothing changed" \
    || bad "re-run, archive of ${sig%%(*}: altered [$e1] not its pair [$e2]"
done
t "applied: zella_text_item_finish is this file's 540b2de1, not callable by the service role" "$FIQ" "540b2de1/false"
I=${DB}_i; claim "$I" "$DB"; o=$DB; DB=$I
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

# the work envelope (owner ruling on #736, Option A; TEN-13, F-06): with sql/zella_envelope_reminders.sql and
# sql/zella_envelope_followup_texts.sql on top, a claimed item named in a refused or held text is finished only with its
# claim token, which the workers pass in p_meta and the log removes before anything is stored or returned
E=${o}_e; claim "$E" "$o"; DB=$E
r=$(chain zella_envelope_reminders zella_envelope_followup_texts)
if [ -n "$r" ]; then bad "the work envelope files on top: $r"
else
  ok "the work envelope files (reminders, follow-up texts) apply on top"
  H() { echo "encode(sha256(convert_to('$1', 'UTF8')), 'hex')"; }
  q "insert into public.customers (id, business_id, first_name, phone) values ('${X}c5', '${X}a1', 'Ray', '+15557770105');
     insert into public.appointments (id, business_id, customer_id, title, start_time, end_time, status)
       values ('${X}e1', '${X}a1', '${X}c5', 'Cut', now() + interval '2 days', now() + interval '2 days 30 minutes', 'scheduled')" > /dev/null
  etask() { q "insert into public.followup_tasks (business_id, customer_id, kind, channel, status, due_at, max_attempts, attempts, claimed_at, claim_token_hash, claim_expires_at)
     values ('${X}$1', '${X}$2', 'no_response_follow_up', 'sms', 'in_progress', now(), 2, 1, now(), $([ -n "$3" ] && H "$3" || echo null), now() + interval '15 minutes') returning id"; }
  erem() { q "insert into public.appointment_reminders (business_id, appointment_id, customer_id, kind, hours_before, reason, due_at, channel, status, attempts, claimed_at, claim_token_hash, claim_expires_at)
     values ('${X}a1', '${X}e1', '${X}c5', 'reminder', $2, 'test', now(), 'sms', 'sending', 1, now(), $(H "$1"), now() + interval '15 minutes') returning id"; }
  # log a live text for business $1 to $2 from $3, key $4, meta $5 (to customer $6, default c5, the customer of the
  # items below): the answer's status (and reason)
  lge() { q "select r ->> 'status' || coalesce('/' || (r ->> 'reason'), '') from (select public.zella_log_outbound_sms('${X}$1', '${X}${6:-c5}', '$2', '$3', 'Hello. Reply STOP to opt out.', 'rg736-env:$4', 'queued', '$5'::jsonb) r) x"; }
  st() { q "select status || '/' || coalesce(outcome, '') || '/' || (claim_token_hash is null) || '/' || attempts from public.followup_tasks where id = '$1'"; }
  rst() { q "select status || '/' || coalesce(error, '') || '/' || (claim_token_hash is null) || '/' || attempts from public.appointment_reminders where id = '$1'"; }
  holdalert() { q "select (select count(*) from public.sms_range_holds where range_prefix = '$1' and status = 'held') || '/' || (select count(*) from public.platform_alerts where kind = 'sms_range_paused' and meta ->> 'range' = '$1' and status = 'open')"; }
  OWN=+15555550191
  [ "$(lge a1 +15557770101 $OWN 1 '{}')/$(lge a1 +15557770102 $OWN 2 '{}')" = queued/queued ] || bad "burst setup"
  T1=$(etask a1 c5 rg736tok-1)
  t "an enveloped follow-up text held by a new pause (right token): the log answers held" "select '$(lge a1 +15557770103 $OWN 3 "{\"task_id\": \"$T1\", \"claim_token\": \"rg736tok-1\"}")'" "held/texting_range_paused"
  t "  its task is held: pending, held: texting_range_paused, claim cleared, attempt given back" "select '$(st "$T1")'" "pending/held: texting_range_paused/true/0"
  t "  the range's hold and its urgent alert are kept" "select '$(holdalert +1555777)'" "1/1"
  [ "$(lge a1 +15558880101 $OWN 4 '{}')/$(lge a1 +15558880102 $OWN 5 '{}')" = queued/queued ] || bad "burst setup 2"
  T2=$(etask a1 c5 rg736tok-2)
  t "a wrong token on an enveloped task: still held, nothing sent" "select '$(lge a1 +15558880103 $OWN 6 "{\"task_id\": \"$T2\", \"claim_token\": \"rg736tok-wrong\"}")'" "held/texting_range_paused"
  t "  the task is refused and unchanged (in progress, its claim kept)" "select '$(st "$T2")'" "in_progress//false/1"
  t "  the hold and alert it tripped are kept" "select '$(holdalert +1555888)'" "1/1"
  T3=$(etask a1 c5 rg736tok-3)
  t "no token on an enveloped task: held, the task unchanged" "select '$(lge a1 +15558880104 $OWN 7 "{\"task_id\": \"$T3\"}")' || ' ' || '$(st "$T3")'" "held/texting_range_paused in_progress//false/1"
  TN=$(etask a1 c5 '')
  t "a task claimed without an envelope is held as before" "select '$(lge a1 +15558880105 $OWN 8 "{\"task_id\": \"$TN\"}")' || ' ' || '$(st "$TN")'" "held/texting_range_paused pending/held: texting_range_paused/true/0"
  T4=$(etask a1 c5 rg736tok-4)
  t "a blocked text (another number) on an enveloped task, right token: skipped with the reason" "select '$(lge a1 +15556660101 +15555550100 9 "{\"task_id\": \"$T4\", \"claim_token\": \"rg736tok-4\"}")' || ' ' || '$(st "$T4")'" \
    "blocked/sender_not_business_number skipped/sender_not_business_number/true/1"
  T5=$(etask a1 c5 rg736tok-5)
  t "a blocked text on an enveloped task, wrong token: refused, the task unchanged" "select '$(lge a1 +15556660102 +15555550100 10 "{\"task_id\": \"$T5\", \"claim_token\": \"rg736tok-x\"}")' || ' ' || '$(st "$T5")'" \
    "blocked/sender_not_business_number in_progress//false/1"
  T6=$(etask a1 c5 rg736tok-6)
  t "across businesses (TEN-13): B's held text naming A's enveloped task, with its right token, leaves it in progress" \
    "select '$(lge b1 +15558880106 +15555550192 11 "{\"task_id\": \"$T6\", \"claim_token\": \"rg736tok-6\"}" c3)' || ' ' || '$(st "$T6")'" "held/texting_range_paused in_progress//false/1"
  t "across businesses: C's refused text (no own number) naming A's enveloped task, right token, leaves it in progress" \
    "select '$(lge d1 +15556660103 +15555550192 12 "{\"task_id\": \"$T6\", \"claim_token\": \"rg736tok-6\"}" c4)' || ' ' || '$(st "$T6")'" "blocked/no_own_number in_progress//false/1"
  R1=$(erem rg736tok-r1 24); R2=$(erem rg736tok-r2 2)   # one live reminder per appointment, kind and hours
  t "an enveloped reminder held (right token): pending in 15 minutes, held: texting_range_paused, claim cleared" \
    "select '$(lge a1 +15558880107 $OWN 13 "{\"reminder_id\": \"$R1\", \"claim_token\": \"rg736tok-r1\"}")' || ' ' || '$(rst "$R1")'" "held/texting_range_paused pending/held: texting_range_paused/true/0"
  t "an enveloped reminder, wrong token: refused, unchanged" \
    "select '$(lge a1 +15558880108 $OWN 14 "{\"reminder_id\": \"$R2\", \"claim_token\": \"rg736tok-x\"}")' || ' ' || '$(rst "$R2")'" "held/texting_range_paused sending//false/1"
  # the item's customer must be the text's (tenant hardening, review of #736): a right token for an item of customer c5
  # never holds or skips it through a text of the same business to another customer (c1), or to no customer
  T8=$(etask a1 c5 rg736tok-8)
  t "a held text to another customer naming a claimed task, with its right token: the task stays in progress" \
    "select '$(lge a1 +15558880109 $OWN 17 "{\"task_id\": \"$T8\", \"claim_token\": \"rg736tok-8\"}" c1)' || ' ' || '$(st "$T8")'" "held/texting_range_paused in_progress//false/1"
  t "a blocked text to another customer naming it, right token: still in progress" \
    "select '$(lge a1 +15556660104 +15555550100 18 "{\"task_id\": \"$T8\", \"claim_token\": \"rg736tok-8\"}" c1)' || ' ' || '$(st "$T8")'" "blocked/sender_not_business_number in_progress//false/1"
  t "a held text to no customer naming it, right token: still in progress" \
    "select (public.zella_log_outbound_sms('${X}a1', null, '+15558880110', '$OWN', 'Hello. Reply STOP to opt out.', 'rg736-env:19', 'queued', '{\"task_id\": \"$T8\", \"claim_token\": \"rg736tok-8\"}'::jsonb) ->> 'status') || ' ' || '$(st "$T8")'" "held in_progress//false/1"
  R3=$(erem rg736tok-r3 1)
  t "a held text to another customer naming a claimed reminder, right token: the reminder stays sending" \
    "select '$(lge a1 +15558880111 $OWN 20 "{\"reminder_id\": \"$R3\", \"claim_token\": \"rg736tok-r3\"}" c1)' || ' ' || '$(rst "$R3")'" "held/texting_range_paused sending//false/1"
  t "  and the same text to its own customer holds it" \
    "select '$(lge a1 +15558880112 $OWN 21 "{\"reminder_id\": \"$R3\", \"claim_token\": \"rg736tok-r3\"}")' || ' ' || '$(rst "$R3")'" "held/texting_range_paused pending/held: texting_range_paused/true/0"
  T7=$(etask a1 c5 rg736tok-7)
  out=$(lge a1 +15559990101 $OWN 15 "{\"task_id\": \"$T7\", \"claim_token\": \"rg736tok-7\"}")
  t "a text that goes is logged with its task, without the token" \
    "select '$out' || ' ' || (metadata ->> 'task_id' = '$T7') || '/' || (metadata ? 'claim_token') from public.sms_messages where metadata ->> 'dedupe_key' = 'rg736-env:15'" "queued true/false"
  t "a dry run is logged without the token too" \
    "select public.zella_log_outbound_sms('${X}a1', null, '+15559990102', '$OWN', 'Hello. Reply STOP to opt out.', 'rg736-env:16', 'dry_run', '{\"task_id\": \"$T7\", \"claim_token\": \"rg736tok-7\"}'::jsonb)::text not like '%rg736tok%'
       and not exists (select 1 from public.sms_messages where metadata ? 'claim_token')" "t"
  found=$("${P[@]}" -d "$DB" -c "do \$\$ declare r record; v boolean; n text := ''; begin
       for r in select c.oid::regclass as t from pg_class c join pg_namespace s on s.oid = c.relnamespace where s.nspname in ('public', 'vault') and c.relkind in ('r', 'p') loop
         execute format('select exists (select 1 from %s x where x::text like ''%%rg736tok%%'')', r.t) into v;
         if v then n := n || r.t || ' '; end if;
       end loop;
       if exists (select 1 from pg_proc where prosrc like '%rg736tok%') then n := n || 'functions'; end if;
       raise notice 'FOUND[%]', n; end \$\$" 2>&1 | grep -o 'FOUND\[.*\]')
  [ "$found" = "FOUND[]" ] && ok "no token anywhere in the database: no row of any public or vault table, no function body (archive included)" || bad "token stored: $found"
  t "zella_text_item_finish is server only through the log: not callable by the service role, the public, anon or signed-in users" \
    "select has_function_privilege('service_role', 'public.zella_text_item_finish(uuid,jsonb,boolean,text)', 'execute') or has_function_privilege('anon', 'public.zella_text_item_finish(uuid,jsonb,boolean,text)', 'execute')
       or has_function_privilege('authenticated', 'public.zella_text_item_finish(uuid,jsonb,boolean,text)', 'execute')" "f"
fi
DB=$o

# the other order: this file first; #727 then refuses on top
DB=${o}_o; fresh
r=$(chain zella_message_caller_match zella_callback_customer zella_contact_key)
if [ -n "$(chain $MSO)" ]; then fresh; r=$(chain $MSO zella_message_caller_match zella_callback_customer zella_contact_key); fi
if [ -n "$r" ] || [ "$(q "$LOQ")" != d4822732 ]; then bad "other order base: [$r] $(q "$LOQ")"
else
  O0=$(fp)
  # #727 is applied in production and can't be edited (DB-7): it knows this file's earlier log versions only, so on this
  # file's own version it refuses, changing nothing (D-258 puts #727 first; this order no longer happens)
  [ -z "$(err "$F")" ] && [ "$(q "$LOQ")" = $OWNLOG ] && ok "other order: this file on the sender's gives $OWNLOG" || bad "other order apply: $(err "$F") $(q "$LOQ")"
  O1=$(fp)
  [ "$(err "$REPO/sql/zella_sms_stop_line.sql")" = VERSION_MISMATCH ] && [ "$(fp)" = "$O1" ] && ok "other order: #727 on top of this file refuses (VERSION_MISMATCH), changing nothing" || bad "other order #727: $(err "$REPO/sql/zella_sms_stop_line.sql")"
  [ -z "$(err "$RB")" ] && [ "$(q "$LOQ")" = d4822732 ] && [ "$(fp)" = "$O0" ] \
    && ok "other order: this file's rollback gives the sender's d4822732 and the structure exactly" || bad "other order undo: $(err "$RB") $(q "$LOQ")"
fi
finish
