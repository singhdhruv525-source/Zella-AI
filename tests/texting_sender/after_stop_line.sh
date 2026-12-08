#!/usr/bin/env bash
# sql/zella_texting_sender.sql on top of #727 (owner decision D-258, 7 Dec 2026): on ISOLATED copies of production's
# database (tests/lib/build_live.sh) with what production has since 7 Dec 2026 (#678 sql/zella_message_caller_match.sql,
# #725 sql/zella_callback_customer.sql), #727 (sql/zella_contact_key.sql, sql/zella_sms_stop_line.sql), which deploys
# next, and the messaging safety order up to contact window. Never production (QA-1). Made up data, fake numbers and a
# fake vault secret (SEC-4); nothing is sent (NN-3). Checks:
#   - the base: zella_prepare_sms 57a87a76 (#727's on contact window's), zella_log_outbound_sms e33b6272 (#727's on
#     production's), zella_create_callback 3a3e563f (#725's on contact window's). Built in the D-258 order (#727 first)
#     when the rebuilt live switches and contact window files are there, else in the earlier order (live switches,
#     contact window, then #678, #725 and #727), which gives the same functions (#730, #731);
#   - texting registration and then this file apply, twice: zella_prepare_sms b99cfa39 and zella_log_outbound_sms
#     e0da1b39, exactly what #727 makes of this file's own versions;
#   - #727's and contact window's rollbacks refuse while this file sits on top (ROLLBACK_DRIFT), changing nothing;
#   - the rollback puts 57a87a76 and e33b6272 back exactly (structure fingerprint), twice; a drifted archive stops it;
#     the file applies again to the same state;
#   - behavior: the stop line survives (tests/sms_stop_line/behavior.sql); a business with no own number gets no text
#     (no_own_number), never the shared number; with its own registered number the text goes from it, with the exact
#     stop line once; the dispatch boundary refuses a live text from another number (blocked, sender_not_business_number);
#     a live text over 1600 characters is logged cut before its stop line, which is kept whole (#727's log fit);
#   - across businesses (TEN-7): business A logging a live text from business B's registered number is blocked
#     (sender_not_business_number); business C's refusal naming B's claimed task leaves that task in progress, while
#     A's refusal naming A's own task finishes it as skipped.
#   ZTEST_DB (default zts727_$$) and ZPG_TEMPLATE (default zlive) choose the names; every database made here is dropped,
#   and only those (by OID): a ZTEST_DB, or a name derived from it, that already exists is refused up front.
# Base: tests/lib/build_live.sh --until zella_message_caller_match, production's state before #678, whether sql/MANIFEST
# lists #678, #725 and #727 yet (#729) or not; the files after it are applied here, in the order each check names.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZTEST_DB:-zts727_$$}
# the suite makes databases named ZTEST_DB plus a suffix of up to 2 characters (_m): a name too long for them is
# refused here, before anything is built or dropped, never halfway through (CodeAnt on #735, the same pattern)
SUFFIX_MAX=2
[[ "$DB" =~ ^z[a-z0-9_]{1,$((40 - SUFFIX_MAX))}$ ]] || { echo "REFUSED: ZTEST_DB is too long or not a test database name: '$DB' (z..., lower case, at most $((41 - SUFFIX_MAX)) characters: this suite adds suffixes of up to $SUFFIX_MAX)" >&2; exit 1; }
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
F="$REPO/sql/zella_texting_sender.sql"; RB="$REPO/sql/rollback/zella_texting_sender_rollback.sql"
SL="$REPO/sql/zella_sms_stop_line.sql"; SLR="$REPO/sql/rollback/zella_sms_stop_line_rollback.sql"
CWR="$REPO/sql/rollback/zella_contact_window_rollback.sql"
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
# every database this run makes is recorded by its OID once it exists, and only that very database is dropped (the
# MADE/dropmade pattern of tests/security/run.sh): a name that already exists is refused, never dropped or rebuilt
# (CodeAnt on #732). Each name is taken with create database, which fails when it exists, before it is built
declare -A MADE=()
dboid() { "${P[@]}" -d postgres -c "select oid from pg_database where datname = '$1'"; }
mark() { local o; o=$(dboid "$1") || { echo "FAIL $1: its OID could not be read; if this run made it, drop it by this exact name"; exit 1; }
  if [ -n "$o" ]; then MADE[$1]=$o; else unset "MADE[$1]"; fi; }
claim() { zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$1" || exit 1
  [ -z "$(dboid "$1")" ] && "${P[@]}" -d postgres -c "create database \"$1\"" > /dev/null 2>&1 \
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
for n in "$DB" "${DB}_m"; do
  zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1
  [ -z "$(dboid "$n")" ] || { echo "REFUSED: $n already exists; this suite uses only databases it creates: set ZTEST_DB to a new name" >&2; exit 1; }
done
finish() { echo "$passes passed, $fails failed"; [ "$fails" = 0 ]; exit; }
err() { "${P[@]}" -d "$DB" -f "$1" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p; t; s/^.*ERROR: .*/ERROR/p' | head -1; }
q() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "$1" 2>&1 | tail -1; }
t() { local got; got=$(q "$2"); [ "$got" = "$3" ] && ok "$1" || bad "$1: got [$got] want [$3]"; }
fp() { "${P[@]}" -d "$DB" -f "$REPO/sql/live/fingerprint.sql" | md5sum; }
s() { echo "$REPO/sql/$1.sql"; }
SIG_PS='public.zella_prepare_sms(uuid,uuid,text,jsonb,text)'; SIG_LO='public.zella_log_outbound_sms(uuid,uuid,text,text,text,text,text,jsonb)'
SIG_CC='public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)'
THREE="select left(md5(pg_get_functiondef('$SIG_PS'::regprocedure)), 8) || '/' || left(md5(pg_get_functiondef('$SIG_LO'::regprocedure)), 8)
          || '/' || left(md5(pg_get_functiondef('$SIG_CC'::regprocedure)), 8)"
secret() { q "insert into vault.secrets (name, secret) values ('zella_contact_hash_key', 'test-secret-contact-key')" > /dev/null; }
chain() { for f in "$@"; do e=$(err "$(s "$f")"); [ -z "$e" ] || { echo "$f:$e"; return; }; done; }
# a fresh build of $DB: the copy this run made before (if any) is dropped first, by its OID; the name is then taken anew
fresh() { dropmade "$DB" || finish; claim "$DB"; "$REPO/tests/lib/build_live.sh" "$DB" --until zella_message_caller_match > /dev/null; local rc=$?
  mark "$DB"; [ $rc = 0 ] || { bad "build"; finish; }; }
MSO="zella_customer_timezone zella_reminder_times zella_usage_month"

fresh; secret
r=$(chain zella_message_caller_match zella_callback_customer zella_admin_access_safety zella_contact_key zella_sms_stop_line zella_live_switches $MSO zella_contact_window)
if [ -z "$r" ]; then order="D-258 order (#678, #725, #727, then live switches and contact window)"
else
  fresh; secret
  r=$(chain zella_admin_access_safety zella_live_switches $MSO zella_contact_window zella_message_caller_match zella_callback_customer zella_contact_key zella_sms_stop_line)
  order="earlier order (live switches, contact window, then #678, #725, #727)"
  [ -z "$r" ] || { bad "base: $r"; finish; }
fi
[ "$(q "$THREE")" = 57a87a76/e33b6272/3a3e563f ] && ok "base, $order: zella_prepare_sms 57a87a76, zella_log_outbound_sms e33b6272, zella_create_callback 3a3e563f" || { bad "base: $(q "$THREE")"; finish; }
[ -z "$(err "$(s zella_texting_registration)")" ] || { bad "texting registration"; finish; }
B=$(fp)

[ -z "$(err "$F")" ] && [ "$(q "$THREE")" = b99cfa39/e0da1b39/3a3e563f ] \
  && ok "applies on top: zella_prepare_sms b99cfa39 and zella_log_outbound_sms e0da1b39, exactly what #727 makes of this file's own versions" \
  || bad "apply: $(err "$F") $(q "$THREE")"
A=$(fp)
[ -z "$(err "$F")" ] && [ "$(fp)" = "$A" ] && ok "applies twice, same state" || bad "second apply: $(err "$F")"
[ "$(err "$SLR")" = ROLLBACK_DRIFT ] && [ "$(fp)" = "$A" ] && ok "#727's rollback refuses while this file sits on top (ROLLBACK_DRIFT), changing nothing" || bad "#727 rollback under this file: $(err "$SLR")"
[ "$(err "$CWR")" = ROLLBACK_DRIFT ] && [ "$(fp)" = "$A" ] && ok "contact window's rollback refuses while this file sits on top (ROLLBACK_DRIFT), changing nothing" || bad "contact window rollback under this file: $(err "$CWR")"
q "update public.zella_function_archive set definition = definition || ' ' where migration = 'zella_texting_sender' and signature = '$SIG_LO'" > /dev/null
[ "$(err "$RB")" = ROLLBACK_DRIFT ] && [ "$(fp)" = "$A" ] && ok "a drifted archive stops the rollback (ROLLBACK_DRIFT), changing nothing" || bad "drifted archive: $(err "$RB") $(q "$THREE")"
q "update public.zella_function_archive set definition = left(definition, length(definition) - 1) where migration = 'zella_texting_sender' and signature = '$SIG_LO'" > /dev/null
[ -z "$(err "$RB")" ] && [ "$(q "$THREE")" = 57a87a76/e33b6272/3a3e563f ] && [ "$(fp)" = "$B" ] \
  && ok "the rollback puts 57a87a76 and e33b6272 back exactly (structure fingerprint)" || bad "rollback: $(err "$RB") $(q "$THREE")"
[ -z "$(err "$RB")" ] && [ "$(fp)" = "$B" ] && ok "the rollback runs twice" || bad "second rollback: $(err "$RB")"
# an archived copy whose text no longer matches its checksum: the file refuses it, never keeps it (as #731, CodeAnt)
q "insert into public.zella_function_archive (migration, signature, definition, definition_md5)
   values ('zella_texting_sender', '$SIG_LO', pg_get_functiondef('$SIG_LO'::regprocedure) || ' ', md5(pg_get_functiondef('$SIG_LO'::regprocedure)))" > /dev/null
[ "$(err "$F")" = VERSION_MISMATCH ] && [ "$(fp)" = "$B" ] && [ "$(q "$THREE")" = 57a87a76/e33b6272/3a3e563f ] \
  && ok "an archived copy whose text no longer matches its checksum stops the file (VERSION_MISMATCH), changing nothing" || bad "tampered archive: $(err "$F") $(q "$THREE")"
q "delete from public.zella_function_archive where migration = 'zella_texting_sender'" > /dev/null
[ -z "$(err "$F")" ] && [ "$(fp)" = "$A" ] && ok "applies again after the rollback, same state" || bad "re-apply: $(err "$F")"

# behavior on the full stack
q "delete from vault.secrets where name = 'zella_contact_hash_key'" > /dev/null   # behavior.sql brings its own
out=$("${P[@]}" -d "$DB" -f "$REPO/tests/sms_stop_line/behavior.sql" 2>&1); secret
echo "$out" | grep -qx 'ALL PASSED' && ok "the stop line survives: tests/sms_stop_line/behavior.sql ALL PASSED ($(echo "$out" | grep -c '^PASS ') checks)" \
  || bad "stop line behavior: $(echo "$out" | grep -m1 -E 'FAILED|ERROR')"
X=c7270000-0000-0000-0000-0000000000
q "insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('${X}a1', 'Own Number Salon', 'UTC', true, 'active'), ('${X}a2', 'No Number Salon', 'UTC', true, 'active');
   insert into public.customers (id, business_id, first_name, phone) values ('${X}c1', '${X}a1', 'Pat', '+15555550111'), ('${X}c2', '${X}a2', 'Sam', '+15555550112');
   insert into public.business_phone_numbers (business_id, e164, status) values ('${X}a1', '+15555550191', 'active');
   insert into public.texting_registrations (business_id, status, approved_at) values ('${X}a1', 'approved', now());
   insert into public.platform_settings (key, value) values ('sms_from_number', '\"+15555550100\"'), ('sms_live', 'false') on conflict (key) do update set value = excluded.value;
   insert into public.message_templates (key, channel, purpose, locale, body) values ('welcome_new_customer', 'sms', 'transactional', 'en-US', 'Welcome {{first_name}} to {{business}}.')
     on conflict do nothing" > /dev/null
ps() { echo "public.zella_prepare_sms('${X}$1', '${X}$2', 'welcome_new_customer', '{}', 'transactional')"; }
t "no own number: no customer text, never the shared number (no_own_number)" "select ($(ps a2 c2) ->> 'allowed') || '/' || ($(ps a2 c2) ->> 'reason')" "false/no_own_number"
t "own registered number: the text goes from it, with the exact stop line once (#727)" \
  "select (p ->> 'allowed') || '/' || (p ->> 'from') || '/' || (p ->> 'body' like '% Reply STOP to opt out.') || '/' || ((length(p ->> 'body') - length(replace(p ->> 'body', 'Reply STOP', ''))) / 10)
     from (select $(ps a1 c1) p) x" "true/+15555550191/true/1"
t "the dispatch boundary refuses a live text from another number (blocked, sender_not_business_number)" \
  "select r ->> 'status' || '/' || (r ->> 'reason') from (select public.zella_log_outbound_sms('${X}a1', '${X}c1', '+15555550111', '+15555550100', 'Hello. Reply STOP to opt out.', 'ts727-test:1', 'queued') r) x" "blocked/sender_not_business_number"
t "a live text over 1600 characters is logged cut before its stop line, kept whole at the end (#727's log fit)" \
  "select public.zella_log_outbound_sms('${X}a1', '${X}c1', '+15555550111', '+15555550191', repeat('a', 1700) || '. Reply STOP to opt out.', 'ts727-test:2', 'queued') ->> 'status';
   select length(message_body) <= 1600 and message_body like '%... Reply STOP to opt out.' from public.sms_messages where metadata ->> 'dedupe_key' = 'ts727-test:2'" "t"
# across businesses (TEN-7): another business's registered number is never a sender, and a refusal finishes only the
# refusing business's own task
q "insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('${X}b1', 'Other Number Salon', 'UTC', true, 'active'), ('${X}d1', 'Third Salon', 'UTC', true, 'active');
   insert into public.customers (id, business_id, first_name, phone) values ('${X}c3', '${X}b1', 'Lee', '+15555550113'), ('${X}c4', '${X}d1', 'Kim', '+15555550114');
   insert into public.business_phone_numbers (business_id, e164, status) values ('${X}b1', '+15555550192', 'active');
   insert into public.texting_registrations (business_id, status, approved_at) values ('${X}b1', 'approved', now())" > /dev/null
task() { q "insert into public.followup_tasks (business_id, customer_id, kind, channel, status, due_at, max_attempts, attempts) values ('${X}$1', '${X}$2', 'no_response_follow_up', 'sms', 'in_progress', now(), 2, 1) returning id"; }
TB=$(task b1 c3); TA=$(task a1 c1)
t "business A logging a live text from business B's registered number is blocked (sender_not_business_number)" \
  "select r ->> 'status' || '/' || (r ->> 'reason') from (select public.zella_log_outbound_sms('${X}a1', '${X}c1', '+15555550111', '+15555550192', 'Hello. Reply STOP to opt out.', 'ts727-test:3', 'queued', jsonb_build_object('task_id', '$TA')) r) x" "blocked/sender_not_business_number"
t "A's refusal finished A's own claimed task as skipped" "select status || '/' || outcome from public.followup_tasks where id = '$TA'" "skipped/sender_not_business_number"
t "business C's refusal naming B's claimed task leaves B's task in progress (TEN-3, TEN-13)" \
  "select (public.zella_log_outbound_sms('${X}d1', '${X}c4', '+15555550114', '+15555550192', 'Hello. Reply STOP to opt out.', 'ts727-test:4', 'queued', jsonb_build_object('task_id', '$TB')) ->> 'status') || '/' || (select status from public.followup_tasks where id = '$TB')" "blocked/in_progress"

# a core function missing (and its archived copy too): the rollback refuses, changing nothing, rather than dropping the
# helpers and committing with the function absent (CodeAnt on #732)
M=${DB}_m; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$M" || exit 1
if [ -z "$(dboid "$M")" ] && "${P[@]}" -d postgres -c "create database \"$M\" template \"$DB\"" > /dev/null 2>&1; then
  mark "$M"; o=$DB; DB=$M
  q "delete from public.zella_function_archive where migration = 'zella_texting_sender' and signature = '$SIG_LO';
     drop function public.zella_log_outbound_sms(uuid,uuid,text,text,text,text,text,jsonb)" > /dev/null
  M0=$(fp)
  [ "$(err "$RB")" = ROLLBACK_DRIFT ] && [ "$(fp)" = "$M0" ] && [ "$(q "select to_regprocedure('public.zella_text_sender(uuid)') is not null")" = t ] \
    && ok "a missing zella_log_outbound_sms stops the rollback (ROLLBACK_DRIFT): the helpers stay, nothing changed" || bad "missing core function: $(err "$RB")"
  DB=$o
else bad "the copy $M could not be made (the check did not run)"; fi
finish
