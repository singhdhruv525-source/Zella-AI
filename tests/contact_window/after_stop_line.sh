#!/usr/bin/env bash
# sql/zella_contact_window.sql on top of #727 and #725 (owner decision D-258, 7 Dec 2026): on ISOLATED copies of
# production's database (tests/lib/build_live.sh) with what production has since 7 Dec 2026 (#678
# sql/zella_message_caller_match.sql, #725 sql/zella_callback_customer.sql), #727 (sql/zella_contact_key.sql,
# sql/zella_sms_stop_line.sql), which deploys next, then the messaging safety order up to contact window
# (sql/zella_admin_access_safety.sql, sql/zella_live_switches.sql, PR #168's three files). Never production (QA-1).
# Made up data and a fake vault secret (SEC-4); nothing is sent (NN-3). Checks:
#   - zella_prepare_sms is 4724dbb5 (#727's with live switches' check) whichever of #727 and live switches came first;
#     zella_create_callback is #725's (da0bf254). The file applies, twice, and gives exactly what #727 and #725 make of
#     this file's own versions: zella_prepare_sms 57a87a76 and zella_create_callback 3a3e563f;
#   - #727's and #725's rollbacks refuse while this file sits on top (ROLLBACK_DRIFT), changing nothing;
#   - the rollback puts 4724dbb5 and da0bf254 back exactly (structure fingerprint), twice; a drifted archive stops it;
#     the file applies again to the same state; newest-first undo reaches production's two functions, each step
#     checked (with #727 first, live switches' rollback gives #727's a5e0c67e);
#   - behavior on the full stack: the stop line survives (tests/sms_stop_line/behavior.sql), #725's callback key
#     survives (tests/callback_customer/behavior.sql), and the contact window holds with the other rules (opt-out,
#     do not contact, message only, a marketing text at night refused with its retry time, a daytime text prepared
#     with the stop line, a callback asked for at night due at the next calling time);
#   - with tool policy (#235) applied first, on its zella_create_callback with #725 (9285ad0b) the file gives 8786da22,
#     the same text as tool policy applied after this file (both orders built from main's files), and rolls back to
#     9285ad0b exactly;
#   - this file applied before #727 and #725 (its own versions, nothing archived), with them on top: its rollback refuses,
#     naming the file to roll back first (#727's sql/zella_sms_stop_line.sql, then #725's), changing nothing.
#   ZTEST_DB (default zcw727_$$) and ZPG_TEMPLATE (default zlive) choose the names; every database made here is dropped.
# Base: tests/lib/build_live.sh --until zella_message_caller_match, production's state before #678, whether sql/MANIFEST
# lists #678, #725 and #727 yet (#729) or not; the files after it are applied here, in the order each check names.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZTEST_DB:-zcw727_$$}
# the suite makes databases named ZTEST_DB plus a suffix of up to 4 characters (_m, _u, _tp1, _tp2, _old): a name too long for them is
# refused here, before anything is built or dropped, never halfway through (CodeAnt on #735, the same pattern)
SUFFIX_MAX=4
[[ "$DB" =~ ^z[a-z0-9_]{1,$((40 - SUFFIX_MAX))}$ ]] || { echo "REFUSED: ZTEST_DB is too long or not a test database name: '$DB' (z..., lower case, at most $((41 - SUFFIX_MAX)) characters: this suite adds suffixes of up to $SUFFIX_MAX)" >&2; exit 1; }
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
F="$REPO/sql/zella_contact_window.sql"; RB="$REPO/sql/rollback/zella_contact_window_rollback.sql"
SL="$REPO/sql/zella_sms_stop_line.sql"; SLR="$REPO/sql/rollback/zella_sms_stop_line_rollback.sql"
LS="$REPO/sql/zella_live_switches.sql"; LSR="$REPO/sql/rollback/zella_live_switches_rollback.sql"
CBR="$REPO/sql/rollback/zella_callback_customer_rollback.sql"
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
# every database this run makes is recorded by its OID once it exists, and only that very database is dropped (the
# MADE/dropmade pattern of tests/security/run.sh; CodeAnt on #731): a name that already exists is refused, never reused.
# Each name is taken with create database (which fails when it exists) before it is built, and its record goes only once
# it is really dropped, so a failed drop is tried again on exit (CodeAnt on #736, the same pattern). Temporary files go
# in one directory removed on exit, whatever ends the run (CodeAnt nitpick on #731). Two runs at once with the same
# ZTEST_DB are not supported (the default is run-unique).
declare -A MADE=()
TMPD=$(mktemp -d) || exit 1
dboid() { "${P[@]}" -d postgres -c "select oid from pg_database where datname = '$1'"; }
fresh_name() { zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$1" || exit 1
  [ -z "$(dboid "$1")" ] || { echo "REFUSED: $1 already exists; this suite uses only databases it creates: set ZTEST_DB to a new name" >&2; exit 1; }; }
mark() { local o; o=$(dboid "$1") || { echo "FAIL $1: its OID could not be read; if this run made it, drop it by this exact name"; exit 1; }
  if [ -n "$o" ]; then MADE[$1]=$o; else unset "MADE[$1]"; fi; }
claim() { fresh_name "$1"; "${P[@]}" -d postgres -c "create database \"$1\"" > /dev/null 2>&1 \
    || { echo "REFUSED: $1 could not be made (it may exist now); this suite uses only databases it creates" >&2; exit 1; }
  mark "$1"; }
clone() { fresh_name "$2"; "${P[@]}" -d postgres -c "create database \"$2\" template \"$1\"" > /dev/null 2>&1 || return 1; mark "$2"; }
dropmade() { local o rec=${MADE[$1]:-}; [[ "$rec" =~ ^[0-9]+$ ]] || { unset "MADE[$1]"; return 0; }
  o=$(dboid "$1") || { echo "FAIL cleanup: $1 could not be checked; drop it by this exact name if it is this run's"; return 1; }
  [ "$o" = "$rec" ] || { unset "MADE[$1]"; return 0; }   # gone, or another database of that name since: never dropped
  "${P[@]}" -d postgres -c "drop database if exists \"$1\" with (force)" > /dev/null 2>&1 && [ -z "$(dboid "$1")" ] \
    || { echo "FAIL cleanup: $1 could not be dropped; drop it by this exact name"; return 1; }
  unset "MADE[$1]"; }   # the record goes only once the database is gone, so a failed drop is tried again
trap 'rc=$?; rm -rf "$TMPD"; for d in "${!MADE[@]}"; do dropmade "$d" || rc=1; done; exit $rc' EXIT
# every name this run will make, checked before anything is built: a name too long or one that already exists stops
# the suite here, never halfway
for n in "$DB" "${DB}_m" "${DB}_u" "${DB}_tp1" "${DB}_tp2" "${DB}_old"; do fresh_name "$n"; done
finish() { echo "$passes passed, $fails failed"; [ "$fails" = 0 ]; exit; }
err() { "${P[@]}" -d "$DB" -f "$1" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p; t; s/^.*ERROR: .*/ERROR/p' | head -1; }
q() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "$1" 2>&1 | tail -1; }
t() { local got; got=$(q "$2"); [ "$got" = "$3" ] && ok "$1" || bad "$1: got [$got] want [$3]"; }
fp() { "${P[@]}" -d "$DB" -f "$REPO/sql/live/fingerprint.sql" | md5sum; }
SIG_PS='public.zella_prepare_sms(uuid,uuid,text,jsonb,text)'
SIG_CC='public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)'
TWO="select left(md5(pg_get_functiondef('$SIG_PS'::regprocedure)), 8) || '/' || left(md5(pg_get_functiondef('$SIG_CC'::regprocedure)), 8)"
secret() { q "insert into vault.secrets (name, secret) values ('zella_contact_hash_key', 'test-secret-contact-key')" > /dev/null; }
nosecret() { q "delete from vault.secrets where name = 'zella_contact_hash_key'" > /dev/null; }
behavior() {   # $1 behavior file: ALL PASSED and its PASS count, or the first failure (the stop line's brings its own secret)
  nosecret; local out; out=$("${P[@]}" -d "$DB" -f "$1" 2>&1); secret
  echo "$out" | grep -qx 'ALL PASSED' && echo "ALL PASSED ($(echo "$out" | grep -c '^PASS ') checks)" || echo "$out" | grep -m1 -E 'FAILED|ERROR'; }

claim "$DB"
"$REPO/tests/lib/build_live.sh" "$DB" --until zella_message_caller_match > /dev/null; rc=$?; mark "$DB"; [ $rc = 0 ] || { bad "build"; finish; }
# production since 7 Dec 2026 (#678, then #725; both safe to run twice, so this also holds once sql/MANIFEST lists them)
for f in zella_message_caller_match zella_callback_customer zella_admin_access_safety; do
  [ -z "$(err "$REPO/sql/$f.sql")" ] || { bad "$f: $(err "$REPO/sql/$f.sql")"; finish; }
done
secret; [ -z "$(err "$REPO/sql/zella_contact_key.sql")" ] || { bad "contact key"; finish; }
# #727 deploys first (D-258), then live switches; with a live switches file that doesn't take #727's version yet, the
# other order gives the same function (4724dbb5), checked below
[ -z "$(err "$SL")" ] || { bad "#727: $(err "$SL")"; finish; }
if [ -z "$(err "$LS")" ]; then order="#727, then live switches"
else order="live switches, then #727"; [ -z "$(err "$SLR")" ] && [ -z "$(err "$LS")" ] && [ -z "$(err "$SL")" ] || { bad "live switches, then #727: $(err "$LS") $(err "$SL")"; finish; }
fi
for f in zella_customer_timezone zella_reminder_times zella_usage_month; do
  [ -z "$(err "$REPO/sql/$f.sql")" ] || { bad "$f: $(err "$REPO/sql/$f.sql")"; finish; }
done
[ "$(q "$TWO")" = 4724dbb5/da0bf254 ] && ok "base ($order): zella_prepare_sms 4724dbb5 (#727 and live switches), zella_create_callback da0bf254 (#725)" || { bad "base: $(q "$TWO")"; finish; }
B=$(fp)

[ -z "$(err "$F")" ] && [ "$(q "$TWO")" = 57a87a76/3a3e563f ] \
  && ok "applies on top: zella_prepare_sms 57a87a76 and zella_create_callback 3a3e563f, exactly what #727 and #725 make of this file's own versions" \
  || bad "apply: $(err "$F") $(q "$TWO")"
A=$(fp)
[ -z "$(err "$F")" ] && [ "$(fp)" = "$A" ] && [ "$(q "$TWO")" = 57a87a76/3a3e563f ] && ok "applies twice, same state" || bad "second apply: $(err "$F")"
[ "$(err "$SLR")" = ROLLBACK_DRIFT ] && [ "$(fp)" = "$A" ] && ok "#727's rollback refuses while this file sits on top (ROLLBACK_DRIFT), changing nothing" || bad "#727 rollback under this file: $(err "$SLR")"
[ "$(err "$CBR")" = ROLLBACK_DRIFT ] && [ "$(fp)" = "$A" ] && ok "#725's rollback refuses while this file sits on top (ROLLBACK_DRIFT), changing nothing" || bad "#725 rollback under this file: $(err "$CBR")"
[ "$(err "$LSR")" = ROLLBACK_DRIFT ] && [ "$(fp)" = "$A" ] && ok "live switches' rollback refuses while this file sits on top (ROLLBACK_DRIFT), changing nothing" || bad "live switches rollback under this file: $(err "$LSR")"
q "update public.zella_function_archive set definition = definition || ' ' where migration = 'zella_contact_window' and signature = '$SIG_CC'" > /dev/null
[ "$(err "$RB")" = ROLLBACK_DRIFT ] && [ "$(q "$TWO")" = 57a87a76/3a3e563f ] && ok "a drifted archive stops the rollback (ROLLBACK_DRIFT), changing nothing" || bad "drifted archive: $(err "$RB") $(q "$TWO")"
q "update public.zella_function_archive set definition = left(definition, length(definition) - 1) where migration = 'zella_contact_window' and signature = '$SIG_CC'" > /dev/null
[ -z "$(err "$RB")" ] && [ "$(q "$TWO")" = 4724dbb5/da0bf254 ] && [ "$(fp)" = "$B" ] \
  && ok "the rollback puts 4724dbb5 and da0bf254 back exactly (structure fingerprint)" || bad "rollback: $(err "$RB") $(q "$TWO")"
[ -z "$(err "$RB")" ] && [ "$(fp)" = "$B" ] && [ "$(q "$TWO")" = 4724dbb5/da0bf254 ] && ok "the rollback runs twice" || bad "second rollback: $(err "$RB")"
# an archive row whose checksum matches the version found but whose text was changed: refused, never kept (CodeAnt on #731)
q "insert into public.zella_function_archive (migration, signature, definition, definition_md5)
   values ('zella_contact_window', '$SIG_CC', pg_get_functiondef('$SIG_CC'::regprocedure) || ' ', md5(pg_get_functiondef('$SIG_CC'::regprocedure)))" > /dev/null
[ "$(err "$F")" = VERSION_MISMATCH ] && [ "$(q "$TWO")" = 4724dbb5/da0bf254 ] && [ "$(fp)" = "$B" ] \
  && ok "an archived copy whose text no longer matches its checksum stops the file (VERSION_MISMATCH), changing nothing" || bad "tampered archive: $(err "$F") $(q "$TWO")"
q "delete from public.zella_function_archive where migration = 'zella_contact_window'" > /dev/null
[ -z "$(err "$F")" ] && [ "$(fp)" = "$A" ] && ok "applies again after the rollback, same state" || bad "re-apply: $(err "$F")"
# zella_prepare_sms missing: the file stops with VERSION_MISMATCH, never Postgres's raw error (CodeAnt nitpick on #731)
M="${DB}_m"
if ! clone "$DB" "$M"; then bad "missing prepare: the copy $M could not be made (the check did not run)"; else
  o=$DB; DB=$M; q "drop function public.zella_prepare_sms(uuid,uuid,text,jsonb,text)" > /dev/null; M0=$(fp)
  [ "$(err "$F")" = VERSION_MISMATCH ] && [ "$(fp)" = "$M0" ] && ok "with zella_prepare_sms missing the file stops (VERSION_MISMATCH), nothing changed" || bad "missing prepare: [$(err "$F")]"
  DB=$o; dropmade "$M" || bad "cleanup of $M"
fi
U="${DB}_u"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$U" || exit 1
if ! clone "$DB" "$U"; then bad "full undo: the copy $U could not be made (the check did not run)"; else
  o=$DB; DB=$U
  if [ "$order" = "#727, then live switches" ]; then u1=$LSR; u2=$SLR; else u1=$SLR; u2=$LSR; fi
  # each step on its own (CodeAnt on #731, thread 4835629572): this file's rollback gives 4724dbb5, and with #727 first
  # live switches' rollback (main's, #730) takes 4724dbb5 back to #727's a5e0c67e, never ROLLBACK_DRIFT
  e1=$(err "$RB"); s1=$(q "$TWO"); e2=$(err "$u1"); s2=$(q "$TWO")
  if [ "$order" = "#727, then live switches" ]; then want2=a5e0c67e/da0bf254; else want2=d4d29b8c/da0bf254; fi
  [ -z "$e1" ] && [ "$s1" = 4724dbb5/da0bf254 ] && [ -z "$e2" ] && [ "$s2" = "$want2" ] \
    && ok "step by step: this file's rollback gives 4724dbb5, then $( [ "$u1" = "$LSR" ] && echo "live switches'" || echo "#727's") rollback gives ${want2%%/*}" \
    || bad "step by step: this file's rollback [$e1] $s1, then [$e2] $s2 (want 4724dbb5, then $want2)"
  [ -z "$(err "$u2")" ] && [ -z "$(err "$CBR")" ] \
    && [ "$(q "$TWO")" = 8d7704f5/f9221c13 ] && ok "newest first (this file, then $order backwards, then #725): production's two functions (8d7704f5, f9221c13)" \
    || bad "full undo: $(q "$TWO")"
  DB=$o; dropmade "$U" || bad "cleanup of $U"
fi

# behavior on the full stack; #725's behavior file also checks the viewer fix for Add callback, so main's built
# sql/zella_callback_scheduling_edit.sql goes on first, as tests/callback_customer/run.sh does (it changes neither function)
[ -z "$(err "$REPO/sql/zella_callback_scheduling_edit.sql")" ] || { bad "callback scheduling edit: $(err "$REPO/sql/zella_callback_scheduling_edit.sql")"; finish; }
case "$(behavior "$REPO/tests/sms_stop_line/behavior.sql")" in "ALL PASSED"*) ok "the stop line survives: tests/sms_stop_line/behavior.sql $(behavior "$REPO/tests/sms_stop_line/behavior.sql")";;
  *) bad "stop line behavior: $(behavior "$REPO/tests/sms_stop_line/behavior.sql")";; esac
case "$(behavior "$REPO/tests/callback_customer/behavior.sql")" in "ALL PASSED"*) ok "#725's callback key survives: tests/callback_customer/behavior.sql $(behavior "$REPO/tests/callback_customer/behavior.sql")";;
  *) bad "callback behavior: $(behavior "$REPO/tests/callback_customer/behavior.sql")";; esac
BZ=e1000000-0000-0000-0000-00000000000; K=e2000000-0000-0000-0000-0000000000
ZONES="array['Etc/GMT+12','Etc/GMT+11','Etc/GMT+10','Etc/GMT+9','Etc/GMT+8','Etc/GMT+7','Etc/GMT+6','Etc/GMT+5','Etc/GMT+4','Etc/GMT+3','Etc/GMT+2','Etc/GMT+1','Etc/GMT','Etc/GMT-1','Etc/GMT-2','Etc/GMT-3','Etc/GMT-4','Etc/GMT-5','Etc/GMT-6','Etc/GMT-7','Etc/GMT-8','Etc/GMT-9','Etc/GMT-10','Etc/GMT-11','Etc/GMT-12','Etc/GMT-13','Etc/GMT-14']"
# the zones are picked by the hour now; the checks below run within minutes, and the hours leave room: a day zone (10 to
# 16) stays inside every window (they close at 19:00 or later), a night zone (22 to 5) outside every one (they open at 7:00
# or later), so an hour passing between the pick and a check changes no answer
DAY=$(q "select z from unnest($ZONES) z where extract(hour from now() at time zone z) between 10 and 16 limit 1")
NIGHT=$(q "select z from unnest($ZONES) z where extract(hour from now() at time zone z) in (22, 23, 0, 1, 2, 3, 4, 5) limit 1")
[ -n "$DAY" ] && [ -n "$NIGHT" ] || { bad "no day or night zone"; finish; }
"${P[@]}" -d "$DB" -f "$REPO/tests/contact_window/fixture.sql" > /dev/null 2>&1 || { bad "fixture"; finish; }
q "update public.businesses set timezone = '$DAY' where id in ('${BZ}6', '${BZ}1'); update public.businesses set timezone = '$NIGHT' where id = '${BZ}7';
   update public.customers set timezone = null where business_id in ('${BZ}1', '${BZ}6', '${BZ}7');
   update public.customers set do_not_contact = true where id = '${K}72';
   insert into public.contact_consents (business_id, customer_id, channel, purpose, status, source) values ('${BZ}6', '${K}62', 'sms', 'transactional', 'opted_out', 'inbound_sms_keyword');
   insert into public.contact_consents (business_id, customer_id, channel, purpose, status, source)
     select b, k, 'sms', 'marketing', 'opted_in', 'staff' from (values ('${BZ}6'::uuid, '${K}61'::uuid), ('${BZ}7', '${K}71'), ('${BZ}1', '${K}11')) v(b, k);
   insert into public.platform_settings (key, value) values ('sms_marketing_allowed', 'true'), ('sms_live', 'false') on conflict (key) do update set value = excluded.value;
   insert into public.message_templates (key, channel, purpose, locale, body) values
     ('welcome_new_customer', 'sms', 'transactional', 'en-US', 'Welcome {{first_name}} to {{business}}.'),
     ('lead_reactivation', 'sms', 'marketing', 'en-US', 'We miss you at {{business}}.');
   insert into public.business_message_only (business_id, reason, set_by) values ('${BZ}1', 'Test: message only', gen_random_uuid())" > /dev/null
ps() { echo "public.zella_prepare_sms('${BZ}${1:0:1}', '${K}$1', '$2', '{}', '$3')"; }
t "opt-out wins: a customer who texted STOP gets no text (no_consent)" "select $(ps 62 welcome_new_customer transactional) ->> 'reason'" no_consent
t "do not contact wins (no_consent)" "select $(ps 72 welcome_new_customer transactional) ->> 'reason'" no_consent
t "message only refuses first (message_only)" "select $(ps 11 lead_reactivation marketing) ->> 'reason'" message_only
# the retry time must be the marketing window's next opening itself (09:00-19:00 on the business's clock, COM-3), not just any
# future time: the same as the planner gives for now, inside [09:00, 19:00) on the night zone's clock (19:00 itself is outside), and within a day (one
# statement, so one now())
t "contact hours: a marketing text at night on the business's clock is refused with the time it may go (outside_contact_hours), the window's next opening" \
  "select (p ->> 'reason') || '/' || ((p ->> 'retry_at')::timestamptz > now())
          || '/' || ((p ->> 'retry_at')::timestamptz = public.zella_contact_window('marketing', '${BZ}7', '${K}71', now()))
          || '/' || (((p ->> 'retry_at')::timestamptz at time zone '$NIGHT')::time >= time '09:00' and ((p ->> 'retry_at')::timestamptz at time zone '$NIGHT')::time < time '19:00')
          || '/' || ((p ->> 'retry_at')::timestamptz < now() + interval '24 hours')
     from (select $(ps 71 lead_reactivation marketing) p) x" "outside_contact_hours/true/true/true/true"
t "a daytime text, opted in, is prepared in test mode with the exact stop line added once (#727)" \
  "select (p ->> 'allowed') || '/' || (p ->> 'live') || '/' || (p ->> 'body' like '% Reply STOP to opt out.') || '/' || ((length(p ->> 'body') - length(replace(p ->> 'body', 'Reply STOP', ''))) / 10)
     from (select $(ps 61 lead_reactivation marketing) p) x" "true/false/true/1"
# The next 3 a.m. on the night zone's clock (today's if it is still ahead, else tomorrow's), worked out once and used as a
# fixed literal by the call and by its check, so midnight passing on that clock between the two (separate psql calls)
# can't move the requested time, and the time asked for is never already past (CodeAnt, #731). 24 hours, not 1 day:
# a day follows the session's time zone and can be 23 or 25 hours across a daylight saving change
ATS=$(q "select case when t > now() then t else t + interval '24 hours' end
           from (select ((now() at time zone '$NIGHT')::date + time '03:00') at time zone '$NIGHT' t) x")
AT="'$ATS'::timestamptz"
[ -n "$ATS" ] && [ "$(q "select $AT::text || '/' || to_char($AT at time zone '$NIGHT', 'HH24:MI:SS.US')")" = "$ATS/03:00:00.000000" ] \
  || { bad "3 a.m. on $NIGHT's clock did not read back exactly: [$ATS]"; finish; }
cbid=$(q "select public.zella_create_callback('${BZ}7', '+15555550199', 'other', 'normal', 'test', $AT, null, null, null, 'staff', null)")
t "a callback asked for at 3 a.m. on the business's clock is due at its next calling time, after the time asked for and still ahead (the contact window in #725's zella_create_callback)" \
  "select (b.due_at = public.zella_contact_window('call', b.business_id, b.customer_id, $AT)) || '/' || (extract(hour from b.due_at at time zone '$NIGHT') between 8 and 20)
          || '/' || (b.due_at > $AT and b.due_at > now() and b.due_at < $AT + interval '24 hours')
          || '/' || b.contact_unverified from public.callbacks b where b.id = '$cbid'" "true/true/true/false"

CCQ="select pg_get_functiondef('$SIG_CC'::regprocedure)"
MSO="zella_admin_access_safety zella_live_switches zella_customer_timezone zella_reminder_times zella_usage_month"
chain() { for f in "$@"; do e=$(err "$REPO/sql/$f.sql"); [ -z "$e" ] || { echo "$f:$e"; return; }; done; }
fresh2() { claim "$1"; DB=$1; "$REPO/tests/lib/build_live.sh" "$DB" --until zella_message_caller_match > /dev/null; local rc=$?
  mark "$DB"; [ $rc = 0 ] || { bad "build $1"; finish; }; }
# tool policy first (its version with #725, 9285ad0b), then this file; and this file first, then tool policy (with #725 after
# both). Built from main's files: tool policy before #678 and #725 (the md5s #725 lists for them)
fresh2 "${MAIN:=$DB}_tp1"
r=$(chain $MSO zella_tool_policy_shared zella_message_caller_match zella_callback_customer)
[ -z "$r" ] && [ "$(q "select md5(($CCQ))")" = 9285ad0b3f7c8b23739b5e597fdc54fc ] || bad "tool policy first: [$r] $(q "select md5(($CCQ))")"
T0=$(fp)
[ -z "$(err "$F")" ] && [ "$(q "select md5(($CCQ))")" = 8786da222d317e0da57ee11fd81ede69 ] && ok "tool policy (with #725) first: the file gives zella_create_callback 8786da22" || bad "on tool policy's 9285ad0b: $(err "$F") $(q "select md5(($CCQ))")"
T1=$(mktemp "$TMPD/def.XXXXXX"); "${P[@]}" -d "$DB" -c "$CCQ" > "$T1"
[ -z "$(err "$RB")" ] && [ "$(q "select md5(($CCQ))")" = 9285ad0b3f7c8b23739b5e597fdc54fc ] && [ "$(fp)" = "$T0" ] && ok "and rolls back to 9285ad0b exactly (structure fingerprint)" || bad "rollback on 9285ad0b: $(err "$RB")"
fresh2 "${MAIN}_tp2"
r=$(chain $MSO zella_contact_window zella_tool_policy_shared zella_message_caller_match zella_callback_customer)
T2=$(mktemp "$TMPD/def.XXXXXX"); "${P[@]}" -d "$DB" -c "$CCQ" > "$T2"
[ -z "$r" ] && [ "$(md5sum < "$T2")" != "$(md5sum < /dev/null)" ] && cmp -s "$T1" "$T2" && grep -q 'zella_tool_policy_shared' "$T2" && grep -q 'zella_contact_window' "$T2" && ok "this file first, then tool policy (with #725): the same zella_create_callback text, character for character" || bad "the other order: [$r] $(q "select md5(($CCQ))")"; rm -f "$T1" "$T2"
# this file before #727 and #725, with them on top: its rollback names the file to roll back first
fresh2 "${MAIN}_old"
r=$(chain $MSO zella_contact_window zella_message_caller_match zella_callback_customer zella_contact_key zella_sms_stop_line)
[ -z "$r" ] && [ "$(q "$TWO")" = 57a87a76/3a3e563f ] || bad "the earlier order: [$r] $(q "$TWO")"
O0=$(fp); m=$("${P[@]}" -d "$DB" -f "$RB" 2>&1 | grep -m1 -o 'ROLLBACK_DRIFT: .*')
[[ "$m" == *"roll back sql/zella_sms_stop_line.sql first"* ]] && [ "$(fp)" = "$O0" ] && ok "with #727 on top of it, its rollback refuses: \"$m\", nothing changed" || bad "rollback under #727: [$m]"
[ -z "$(err "$SLR")" ] || bad "#727's rollback"
O1=$(fp); m=$("${P[@]}" -d "$DB" -f "$RB" 2>&1 | grep -m1 -o 'ROLLBACK_DRIFT: .*')
[[ "$m" == *"roll back sql/zella_callback_customer.sql first"* ]] && [ "$(fp)" = "$O1" ] && ok "with #725 on top of it, its rollback refuses: \"$m\", nothing changed" || bad "rollback under #725: [$m]"
finish
