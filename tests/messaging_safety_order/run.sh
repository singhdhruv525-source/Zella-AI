#!/usr/bin/env bash
# sql/zella_live_switches.sql (ARC-8, NN-3, INC-1: message only mode) and sql/zella_contact_window.sql (COM-3: contact
# hours) both change zella_prepare_sms, zella_claim_callbacks and zella_claim_followup_calls. They stack in one order:
# live switches first, contact window on top, and then every rule of both holds at once.
#   part 1  the order: contact window alone on production refuses ("apply sql/zella_live_switches.sql first") and changes
#           nothing; live switches, then contact window, each applies and a second run changes nothing (DB-2); live
#           switches run again on top, or rolled back while contact window sits on top, refuses and changes nothing;
#           contact window's rollback puts live switches' version back exactly (md5), refuses on drift (DB-3, DB-4);
#           both rollbacks, newest first, put every function back exactly as production had it
#   part 2  the rules together, with businesses and customers in zones where it is now day or night (whole-hour zones
#           picked at run time): opt-out and do not contact always win (NN-8); message only sends nothing automated
#           (ARC-8, NN-3); outside contact hours work is moved to its next window, never dropped (COM-3, AUT-4); with
#           the texting switch off a text is recorded as a dry run (ARC-8); another business is unaffected (TEN-3)
#   part 3  sql/zella_texting_sender.sql (owner decision D1, COM-11) changes zella_prepare_sms too and goes third: on
#           production or live switches alone it refuses ("apply sql/zella_contact_window.sql first") and changes
#           nothing; on contact window it applies, twice; the two rollbacks below it refuse while it sits on top; its
#           rollback puts contact window's version back exactly (md5), refuses on drift; all three rollbacks, newest
#           first, put every function back as production had it. With all three applied: opt-out and do not contact
#           win, message only sends nothing, a marketing text at night waits, the switch off records a dry run, each
#           business texts from its own number (never the shared one), and another business is unaffected (TEN-3)
# Isolated server only, never production (QA-1); fake data only (SEC-4). Nothing is sent and no call is made (NN-3):
# work is only planned and claimed. The database it builds is dropped at the end (KEEP=1 keeps it).
#   tests/messaging_safety_order/run.sh
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433} ZPG_TEMPLATE=${ZPG_TEMPLATE:-zlive}
DB=${ZTEST_DB:-zmso_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
# only a database this run creates itself: an existing one (another test's, or a template) is refused before anything
# is built, and only this run's own database is ever dropped (tests/messaging_safety_order/target_guard_test.sh)
[ -z "$(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "select 1 from pg_database where datname = '$DB'")" ] \
  || { echo "REFUSED: database $DB already exists; this test only uses a database it creates itself" >&2; exit 1; }
OWN=1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1" 2>&1 | sed -E 's/^(psql:[^E]*)?ERROR: +([A-Za-z_:]+).*/\2/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\|SQL statement\|SQL function\|NOTICE\)' | tail -1; }
fails=0; passes=0
ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
t() { local got; got=$(q "$2"); [ "$got" = "$3" ] && ok "$1" || bad "$1: got [$got] want [$3]"; }
run() { "${P[@]}" -f "$1" > /dev/null 2>&1; }
err() { "${P[@]}" -f "$1" 2>&1 | grep -m1 ERROR; }
finish() {
  [ "${KEEP:-}" = 1 ] || [ "${OWN:-}" != 1 ] || psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres \
    -c "select pg_terminate_backend(pid) from pg_stat_activity where datname = '$DB' and pid <> pg_backend_pid()" -c "drop database if exists \"$DB\"" > /dev/null 2>&1
  echo "$passes passed, $fails failed"; [ "$fails" = 0 ]; exit $?
}
LS="$REPO/sql/zella_live_switches.sql"; LSRB="$REPO/sql/rollback/zella_live_switches_rollback.sql"
CW="$REPO/sql/zella_contact_window.sql"; CWRB="$REPO/sql/rollback/zella_contact_window_rollback.sql"
TS="$REPO/sql/zella_texting_sender.sql"; TSRB="$REPO/sql/rollback/zella_texting_sender_rollback.sql"
build() {
  # #729: the base is production just before #678 (--until), the state this suite was written for, now that sql/MANIFEST lists #678, #725 and #727 as applied (7 Dec 2026)
  "$REPO/tests/lib/build_live.sh" "$DB" --until zella_message_caller_match || { bad "build"; finish; }
  # what each file needs first: contact window's (PR #168), live switches' (admin access safety) and the texting
  # sender's (texting registration)
  for f in zella_customer_timezone zella_reminder_times zella_usage_month zella_admin_access_safety zella_texting_registration; do
    run "$REPO/sql/$f.sql" || { bad "apply sql/$f.sql: $(err "$REPO/sql/$f.sql")"; finish; }
  done
}

# every public function's definition, owner and grants (grantee and privilege)
FN="select md5(string_agg(p.oid::regprocedure::text || ':' || md5(pg_get_functiondef(p.oid)) || ':' || p.proowner::regrole::text || ':'
        || coalesce((select string_agg(a.grantee::regrole::text || '=' || a.privilege_type, ',' order by a.grantee::regrole::text, a.privilege_type) from aclexplode(p.proacl) a), 'default'),
        ',' order by p.oid::regprocedure::text))
      from pg_proc p where p.pronamespace = 'public'::regnamespace"
# tables (with row security), columns, triggers, policies and indexes, as sql/live/fingerprint.sql reads them, without
# live_switch_requests: sql/rollback/zella_live_switches_rollback.sql keeps that table and its rows on purpose (DB-4)
ST="select md5(string_agg(x, ',' order by x)) from (
      select 'r:' || c.relname || ':' || c.relrowsecurity x from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p', 'v')
      union all select 'c:' || table_name || '.' || column_name || ':' || data_type from information_schema.columns where table_schema = 'public'
      union all select 't:' || c.relname || '.' || t.tgname from pg_trigger t join pg_class c on c.oid = t.tgrelid where not t.tgisinternal and c.relnamespace = 'public'::regnamespace
      union all select 'p:' || schemaname || '.' || tablename || '.' || policyname from pg_policies where schemaname in ('public', 'storage')
      union all select 'i:' || indexname from pg_indexes where schemaname = 'public') s
    where x not like '%live_switch_requests%'"
# the three functions both files change, by md5: production's, live switches' (after sql/zella_live_switches.sql)
SIG_SMS='public.zella_prepare_sms(uuid,uuid,text,jsonb,text)'; SIG_CB='public.zella_claim_callbacks(integer)'; SIG_FC='public.zella_claim_followup_calls(integer,text[])'
M3="select md5(pg_get_functiondef('$SIG_SMS'::regprocedure)) || ',' || md5(pg_get_functiondef('$SIG_CB'::regprocedure)) || ',' || md5(pg_get_functiondef('$SIG_FC'::regprocedure))"
PROD3="8d7704f5f3400e7242fe00caede48b90,f461b104451734eb97ab673d9dcce9e0,d9c7b21d02cc49765aadeea1a54a2a4d"
LS3="d4d29b8c4ae326b01873024e20180de1,0852ba59a692af5bcaf267f21e2655ed,7fb3dfcf27bb757119632a36cc8a5a4e"
# both files' rules in each of the three: live switches' message only check and contact window's window
BOTH="select count(*) from unnest(array['$SIG_SMS', '$SIG_CB', '$SIG_FC']) s
       where pg_get_functiondef(s::regprocedure) like '%public.zella_message_only(%' and pg_get_functiondef(s::regprocedure) like '%public.zella_contact_%'"
# all three files' rules in zella_prepare_sms: message only, the contact window and the business's own sender
ALL="select (d like '%public.zella_message_only(%') || '/' || (d like '%public.zella_contact_window(%') || '/' || (d like '%public.zella_text_sender(%')
            || '/' || (d like '%sms_from_number%') from (select pg_get_functiondef('$SIG_SMS'::regprocedure) d) x"
LOGSIG='public.zella_log_outbound_sms(uuid,uuid,text,text,text,text,text,jsonb)'

# ---- part 1: the order
build
fn0=$(q "$FN"); st0=$(q "$ST")
[ "$(q "$M3")" = "$PROD3" ] && ok "start: the three shared functions are production's" || bad "start: not production's: $(q "$M3")"

e=$(err "$CW")
echo "$e" | grep -q 'VERSION_MISMATCH.*apply sql/zella_live_switches.sql first' && [ "$(q "$FN")" = "$fn0" ] && [ "$(q "$ST")" = "$st0" ] \
  && ok "wrong order: contact window alone on production refuses (VERSION_MISMATCH, apply sql/zella_live_switches.sql first) and changes nothing" \
  || bad "wrong order: contact window first: [$e]"
e=$(err "$TS")
echo "$e" | grep -q 'VERSION_MISMATCH.*apply sql/zella_live_switches.sql, then sql/zella_contact_window.sql first' && [ "$(q "$FN")" = "$fn0" ] && [ "$(q "$ST")" = "$st0" ] \
  && ok "wrong order: texting sender alone on production refuses (VERSION_MISMATCH, apply live switches, then contact window first) and changes nothing" \
  || bad "wrong order: texting sender first: [$e]"

run "$LS" && [ "$(q "$M3")" = "$LS3" ] && ok "live switches applies on production (the three functions are its version)" || bad "live switches apply: $(err "$LS")"
fn1=$(q "$FN"); st1=$(q "$ST")
run "$LS" && [ "$(q "$FN")" = "$fn1" ] && [ "$(q "$ST")" = "$st1" ] && ok "live switches: a second run changes nothing (DB-2)" || bad "live switches second run"
e=$(err "$TS")
echo "$e" | grep -q 'VERSION_MISMATCH.*apply sql/zella_contact_window.sql first' && [ "$(q "$FN")" = "$fn1" ] && [ "$(q "$ST")" = "$st1" ] \
  && ok "wrong order: texting sender on live switches alone refuses (VERSION_MISMATCH, apply sql/zella_contact_window.sql first) and changes nothing" \
  || bad "wrong order: texting sender before contact window: [$e]"

run "$CW" && [ "$(q "$BOTH")" = 3 ] && ok "contact window applies on top of live switches; each of the three functions keeps both files' rules" \
  || { bad "contact window on top: $(err "$CW") both=$(q "$BOTH")"; finish; }
fn2=$(q "$FN"); st2=$(q "$ST"); m2=$(q "$M3")
run "$CW" && [ "$(q "$FN")" = "$fn2" ] && [ "$(q "$ST")" = "$st2" ] && ok "contact window: a second run changes nothing (DB-2)" || bad "contact window second run"
t "contact window archives nothing it doesn't restore: live switches' archive is untouched (5 functions)" \
  "select count(*) from public.zella_function_archive where migration = 'zella_live_switches'" 5

e=$(err "$LS")
[ -n "$e" ] && [ "$(q "$FN")" = "$fn2" ] && [ "$(q "$ST")" = "$st2" ] \
  && ok "live switches run again on top of contact window refuses ($(echo "$e" | sed -E 's/.*ERROR: +([A-Z_]+).*/\1/')) and changes nothing" || bad "live switches over contact window: [$e]"
e=$(err "$LSRB")
echo "$e" | grep -q 'ROLLBACK_DRIFT' && [ "$(q "$FN")" = "$fn2" ] && [ "$(q "$ST")" = "$st2" ] \
  && ok "wrong rollback order: live switches' rollback refuses while contact window sits on top (ROLLBACK_DRIFT) and changes nothing" || bad "live switches rollback first: [$e]"

run "$CWRB" && [ "$(q "$FN")" = "$fn1" ] && [ "$(q "$ST")" = "$st1" ] && [ "$(q "$M3")" = "$LS3" ] \
  && ok "contact window's rollback puts live switches' version back exactly (every function, owner and grant; md5 of the three)" || bad "contact window rollback: $(err "$CWRB") $(q "$M3")"
run "$CWRB" && [ "$(q "$FN")" = "$fn1" ] && ok "contact window's rollback: a second run changes nothing" || bad "contact window rollback twice"

# drift: a changed shared function stops the apply (nothing changes), and stops the rollback (nothing changes)
q "create table public._mso_keep as select pg_get_functiondef('$SIG_CB'::regprocedure) d" > /dev/null
q "do \$\$ begin execute replace((select d from public._mso_keep), 'limit greatest(1', '/* changed by hand */ limit greatest(1'); end \$\$" > /dev/null
fnd=$(q "$FN"); e=$(err "$CW")
echo "$e" | grep -q 'VERSION_MISMATCH' && [ "$(q "$FN")" = "$fnd" ] && ok "a hand-changed zella_claim_callbacks stops contact window (VERSION_MISMATCH), nothing changed (DB-3)" || bad "apply drift: [$e]"
q "do \$\$ begin execute (select d from public._mso_keep); end \$\$" > /dev/null
[ "$(q "$FN")" = "$fn1" ] || bad "drift restore before apply"
run "$CW" && [ "$(q "$FN")" = "$fn2" ] && [ "$(q "$M3")" = "$m2" ] && ok "contact window applies again after its rollback, to the same functions" || bad "re-apply: $(err "$CW")"
q "drop table public._mso_keep; create table public._mso_keep as select pg_get_functiondef('$SIG_SMS'::regprocedure) d" > /dev/null
q "do \$\$ begin execute replace((select d from public._mso_keep), 'declare', 'declare /* changed by hand */'); end \$\$" > /dev/null
fnd=$(q "$FN"); e=$(err "$CWRB")
echo "$e" | grep -q "ROLLBACK_DRIFT: $SIG_SMS" && [ "$(q "$FN")" = "$fnd" ] && ok "a hand-changed zella_prepare_sms stops contact window's rollback (ROLLBACK_DRIFT), nothing changed" || bad "rollback drift: [$e]"
q "do \$\$ begin execute (select d from public._mso_keep); end \$\$; drop table public._mso_keep" > /dev/null
[ "$(q "$FN")" = "$fn2" ] || bad "drift restore before rollback"

# the texting sender, third (owner decision D1): on contact window's version only
logmd5=$(q "select md5(pg_get_functiondef('$LOGSIG'::regprocedure))")
run "$TS" && [ "$(q "$ALL")" = "true/true/true/false" ] \
  && ok "texting sender applies on top of contact window; zella_prepare_sms keeps message only and the contact window, and has the business's own sender instead of the shared number" \
  || { bad "texting sender on top: $(err "$TS") all=$(q "$ALL")"; finish; }
fn3=$(q "$FN"); st3=$(q "$ST")
run "$TS" && [ "$(q "$FN")" = "$fn3" ] && [ "$(q "$ST")" = "$st3" ] && ok "texting sender: a second run changes nothing (DB-2)" || bad "texting sender second run: $(err "$TS")"
[ "$(q "select md5(pg_get_functiondef('$SIG_CB'::regprocedure)) || ',' || md5(pg_get_functiondef('$SIG_FC'::regprocedure))")" = "$(echo "$m2" | cut -d, -f2,3)" ] \
  && ok "texting sender leaves the two claims as contact window made them" || bad "texting sender changed a claim"
t "texting sender archives contact window's zella_prepare_sms for its rollback (md5 checked)" \
  "select count(*) from public.zella_function_archive where migration = 'zella_texting_sender' and signature = '$SIG_SMS' and definition_md5 = '$(echo "$m2" | cut -d, -f1)' and md5(definition) = definition_md5" 1
for f in "$CW" "$LS"; do
  e=$(err "$f")
  [ -n "$e" ] && [ "$(q "$FN")" = "$fn3" ] && [ "$(q "$ST")" = "$st3" ] && ok "$(basename "$f") run again on top of texting sender refuses and changes nothing" || bad "$(basename "$f") over texting sender: [$e]"
done
for f in "$CWRB" "$LSRB"; do
  e=$(err "$f")
  echo "$e" | grep -q 'ROLLBACK_DRIFT' && [ "$(q "$FN")" = "$fn3" ] && [ "$(q "$ST")" = "$st3" ] \
    && ok "wrong rollback order: $(basename "$f") refuses while texting sender sits on top (ROLLBACK_DRIFT) and changes nothing" || bad "$(basename "$f") under texting sender: [$e]"
done
run "$TSRB" && [ "$(q "$FN")" = "$fn2" ] && [ "$(q "$ST")" = "$st2" ] && [ "$(q "$M3")" = "$m2" ] && [ "$(q "select md5(pg_get_functiondef('$LOGSIG'::regprocedure))")" = "$logmd5" ] \
  && ok "texting sender's rollback puts contact window's version back exactly (every function, owner and grant; md5 of the three; the logger as before)" \
  || bad "texting sender rollback: $(err "$TSRB") $(q "$M3")"
run "$TSRB" && [ "$(q "$FN")" = "$fn2" ] && ok "texting sender's rollback: a second run changes nothing" || bad "texting sender rollback twice"
run "$TS" && [ "$(q "$FN")" = "$fn3" ] && ok "texting sender applies again after its rollback, to the same functions" || bad "texting sender re-apply: $(err "$TS")"
q "create table public._mso_keep as select pg_get_functiondef('$SIG_SMS'::regprocedure) d" > /dev/null
q "do \$\$ begin execute replace((select d from public._mso_keep), 'declare', 'declare /* changed by hand */'); end \$\$" > /dev/null
fnd=$(q "$FN"); e=$(err "$TSRB")
echo "$e" | grep -q "ROLLBACK_DRIFT: $SIG_SMS" && [ "$(q "$FN")" = "$fnd" ] && ok "a hand-changed zella_prepare_sms stops texting sender's rollback (ROLLBACK_DRIFT), nothing changed" || bad "texting sender rollback drift: [$e]"
q "do \$\$ begin execute (select d from public._mso_keep); end \$\$; drop table public._mso_keep" > /dev/null
[ "$(q "$FN")" = "$fn3" ] || bad "drift restore before texting sender rollback"
q "update public.zella_function_archive set definition = replace(definition, 'declare', 'declare /* changed */'), definition_md5 = md5(replace(definition, 'declare', 'declare /* changed */'))
   where migration = 'zella_texting_sender' and signature = '$SIG_SMS'" > /dev/null
e=$(err "$TSRB")
echo "$e" | grep -q 'ROLLBACK_DRIFT' && [ "$(q "$FN")" = "$fn3" ] && ok "an archived zella_prepare_sms that isn't contact window's version stops texting sender's rollback, nothing changed" || bad "archive drift: [$e]"
q "update public.zella_function_archive set definition = replace(definition, 'declare /* changed */', 'declare'), definition_md5 = md5(replace(definition, 'declare /* changed */', 'declare'))
   where migration = 'zella_texting_sender' and signature = '$SIG_SMS'" > /dev/null

# all three rollbacks, newest first: production's functions exactly
run "$TSRB" && run "$CWRB" && run "$LSRB" && [ "$(q "$FN")" = "$fn0" ] && [ "$(q "$ST")" = "$st0" ] && [ "$(q "$M3")" = "$PROD3" ] \
  && ok "all three rollbacks, newest first: every function, owner, grant, table, column, trigger, policy and index as before the three files; the three are production's md5" \
  || bad "full rollback: $(q "$M3")"

# ---- part 2: the rules together
B=e1000000-0000-0000-0000-00000000000; K=e2000000-0000-0000-0000-0000000000
ZONES="array['Etc/GMT+12','Etc/GMT+11','Etc/GMT+10','Etc/GMT+9','Etc/GMT+8','Etc/GMT+7','Etc/GMT+6','Etc/GMT+5','Etc/GMT+4','Etc/GMT+3','Etc/GMT+2','Etc/GMT+1','Etc/GMT','Etc/GMT-1','Etc/GMT-2','Etc/GMT-3','Etc/GMT-4','Etc/GMT-5','Etc/GMT-6','Etc/GMT-7','Etc/GMT-8','Etc/GMT-9','Etc/GMT-10','Etc/GMT-11','Etc/GMT-12','Etc/GMT-13','Etc/GMT-14']"
DAY=$(q "select z from unnest($ZONES) z where extract(hour from now() at time zone z) between 10 and 16 limit 1")
NIGHT=$(q "select z from unnest($ZONES) z where extract(hour from now() at time zone z) in (22, 23, 0, 1, 2, 3, 4, 5)
            order by abs(extract(epoch from (now() at time zone z) - (now() at time zone '$DAY'))) limit 1")
# 6 day and 7 night: full service. 1 day and 2 night: message only (the live switch for one business, ARC-8).
# Customers n1 have no zone of their own; n2 does not contact (do_not_contact), 62 has texted STOP instead.
scene() {
"${P[@]}" -f "$REPO/tests/contact_window/fixture.sql" > /dev/null 2>&1 || { bad "fixture: $(err "$REPO/tests/contact_window/fixture.sql")"; finish; }
q "update public.businesses set timezone = '$DAY' where id in ('${B}6', '${B}1'); update public.businesses set timezone = '$NIGHT' where id in ('${B}7', '${B}2');
   update public.customers set timezone = null where business_id in ('${B}1', '${B}2', '${B}6', '${B}7');
   update public.customers set do_not_contact = true where id in ('${K}12', '${K}22', '${K}72');
   insert into public.contact_consents (business_id, customer_id, channel, purpose, status, source) values ('${B}6', '${K}62', 'sms', 'transactional', 'opted_out', 'inbound_sms_keyword');
   insert into public.contact_consents (business_id, customer_id, channel, purpose, status, source)
     select b, k, 'sms', 'marketing', 'opted_in', 'staff' from (values ('${B}6'::uuid, '${K}61'::uuid), ('${B}7', '${K}71'), ('${B}1', '${K}11'), ('${B}2', '${K}21')) v(b, k);
   insert into public.platform_settings (key, value) values ('sms_marketing_allowed', 'true'), ('sms_live', 'false') on conflict (key) do update set value = excluded.value;
   insert into public.message_templates (key, channel, purpose, locale, body) values
     ('welcome_new_customer', 'sms', 'transactional', 'en-US', 'Welcome {{first_name}} to {{business}}. Reply STOP to opt out.'),
     ('lead_reactivation', 'sms', 'marketing', 'en-US', 'We miss you at {{business}}. Reply STOP to opt out.');
   insert into public.business_message_only (business_id, reason, set_by) values ('${B}1', 'Test: message only', gen_random_uuid()), ('${B}2', 'Test: message only', gen_random_uuid());
   update public.followup_tasks set status = 'cancelled' where status = 'pending'; update public.callbacks set status = 'cancelled' where status in ('scheduled', 'retry_scheduled', 'due')" > /dev/null
}
[ -n "$DAY" ] && [ -n "$NIGHT" ] && ok "zones picked: day $DAY, night $NIGHT" || { bad "no day or night zone"; finish; }
build
run "$LS" && run "$CW" || { bad "apply both: $(err "$CW")"; finish; }
scene

# texts, prepared at send time (zella_prepare_sms)
sms() { q "select public.zella_prepare_sms('${B}${1:0:1}', '${K}$1', '$2', '{}', '$3') ->> '$4'"; }
t "opt-out wins: a customer who texted STOP gets no text (no_consent)" "select public.zella_prepare_sms('${B}6', '${K}62', 'welcome_new_customer') ->> 'reason'" no_consent
t "do not contact wins: no text, full service (no_consent: its own customer, do_not_contact)" "select public.zella_prepare_sms('${B}7', '${K}72', 'welcome_new_customer') ->> 'reason'" no_consent
[ "$(sms 61 welcome_new_customer transactional allowed)/$(sms 61 welcome_new_customer transactional live)" = "true/false" ] \
  && ok "texting switch off: a text that may go is prepared with live false (a dry run, ARC-8)" || bad "switch off: $(sms 61 welcome_new_customer transactional reason)"
t "... and the worker's record of it is a dry run, never sent" \
  "select public.zella_log_outbound_sms('${B}6', '${K}61', p ->> 'to', '', p ->> 'body', 'mso:dry-run:1', case when (p ->> 'live')::boolean then 'queued' else 'dry_run' end) ->> 'status'
     from (select public.zella_prepare_sms('${B}6', '${K}61', 'welcome_new_customer') p) x" dry_run
t "message only: no text to its customers, even in its daytime (message_only)" "select public.zella_prepare_sms('${B}1', '${K}11', 'welcome_new_customer') ->> 'reason'" message_only
t "contact hours: a marketing text at night on the business's clock is refused with the time it may go (outside_contact_hours)" \
  "select (public.zella_prepare_sms('${B}7', '${K}71', 'lead_reactivation', '{}', 'marketing') ->> 'reason') || '/' || ((public.zella_prepare_sms('${B}7', '${K}71', 'lead_reactivation', '{}', 'marketing') ->> 'retry_at')::timestamptz > now())" "outside_contact_hours/true"
t "both at once: a marketing text at night for a message only business is refused as message only" "select public.zella_prepare_sms('${B}2', '${K}21', 'lead_reactivation', '{}', 'marketing') ->> 'reason'" message_only
t "other business unaffected: a daytime marketing text, opted in, full service, may go (in test mode)" \
  "select (public.zella_prepare_sms('${B}6', '${K}61', 'lead_reactivation', '{}', 'marketing') ->> 'allowed') || '/' || (public.zella_prepare_sms('${B}6', '${K}61', 'lead_reactivation', '{}', 'marketing') ->> 'live')" "true/false"
q "update public.platform_settings set value = 'true' where key = 'sms_live'" > /dev/null
t "texting switch on: the same text is prepared live" "select public.zella_prepare_sms('${B}6', '${K}61', 'welcome_new_customer') ->> 'live'" true
t "texting switch on: still nothing for the message only business" "select public.zella_prepare_sms('${B}1', '${K}11', 'welcome_new_customer') ->> 'reason'" message_only
t "texting switch on: still nothing at night for marketing" "select public.zella_prepare_sms('${B}7', '${K}71', 'lead_reactivation', '{}', 'marketing') ->> 'reason'" outside_contact_hours
q "update public.platform_settings set value = 'false' where key = 'sms_live'" > /dev/null
task() { q "insert into public.followup_tasks (business_id, customer_id, kind, channel, due_at, max_attempts) values ('${B}${1:0:1}', '${K}$1', '$2', '$3', now() - interval '1 minute', 2) returning id"; }
st() { q "select status || '/' || case when due_at > now() then 'later' else 'now' end || '/' || coalesce(outcome, '') from public.followup_tasks where id = '$1'"; }
m=$(task 71 lead_reactivation sms); q "update public.followup_tasks set status = 'in_progress', attempts = 1 where id = '$m'" > /dev/null
t "contact hours: the worker's skip with outside_contact_hours moves that text to its next window, not dropped (AUT-4)" \
  "select public.zella_skip_followup_task('$m', 'outside_contact_hours'); select status || '/' || (due_at = public.zella_contact_window('marketing', business_id, customer_id, now())) || '/' || (due_at > now()) from public.followup_tasks where id = '$m'" "pending/true/true"

# callbacks, at hand-over (zella_claim_callbacks)
cb() { q "insert into public.callbacks (business_id, customer_id, reason, priority, status, contact_number, due_at, auto_call, max_attempts, retry_delay_minutes, created_by)
           values ('${B}${1:0:1}', '${K}$1', 'missed_call', 'normal', 'scheduled', '+155555501$1', now() - interval '1 minute', true, 3, 120, 'ai') returning id"; }
cst() { q "select status || '/' || coalesce(outcome, '') || '/' || case when due_at > now() then 'later' else 'now' end from public.callbacks where id = '$1'"; }
d=$(cb 61); n=$(cb 71); o1=$(cb 11); o2=$(cb 21); x1=$(cb 72); x2=$(cb 22)
R=$(q "select public.zella_claim_callbacks(50)")
inR() { q "select count(*) from jsonb_array_elements('$R'::jsonb) x where x ->> 'callback_id' = '$1' or x ->> 'task_id' = '$1'"; }
[ "$(cst "$d")/$(inR "$d")" = "in_progress//now/1" ] && ok "other business unaffected: daytime, full service: the callback is handed over" || bad "callback day: $(cst "$d")"
t "contact hours: a callback at night on the business's clock waits for its calling window (scheduled, moved, not dropped)" \
  "select status || '/' || (due_at = public.zella_contact_window('call', business_id, customer_id, now())) || '/' || (due_at > now()) from public.callbacks where id = '$n'" "scheduled/true/true"
[ "$(cst "$o1")/$(inR "$o1")" = "needs_review/message_only/now/0" ] && ok "message only: a due automatic callback goes to a person, no automated call" || bad "callback message only: $(cst "$o1")"
[ "$(cst "$o2")/$(inR "$o2")" = "needs_review/message_only/now/0" ] && ok "both at once: at night, message only: to a person (not just moved to the morning)" || bad "callback both: $(cst "$o2")"
[ "$(cst "$x1")/$(inR "$x1")" = "cancelled/do_not_contact/now/0" ] && ok "do not contact wins: at night, full service: closed as do not contact" || bad "callback dnc: $(cst "$x1")"
[ "$(cst "$x2")/$(inR "$x2")" = "cancelled/do_not_contact/now/0" ] && ok "do not contact wins over message only and contact hours: closed as do not contact" || bad "callback dnc mo: $(cst "$x2")"

# follow-up calls, at hand-over (zella_claim_followup_calls)
d=$(task 61 quote_follow_up call); n=$(task 71 quote_follow_up call); o1=$(task 11 quote_follow_up call); o2=$(task 21 quote_follow_up call); x1=$(task 72 quote_follow_up call); x2=$(task 22 quote_follow_up call)
R=$(q "select public.zella_claim_followup_calls(50, array['quote_follow_up'])")
[ "$(st "$d")/$(inR "$d")" = "in_progress/now//1" ] && ok "other business unaffected: daytime follow-up call handed over" || bad "call day: $(st "$d")"
[ "$(st "$n")/$(inR "$n")" = "pending/later//0" ] && ok "contact hours: a follow-up call at night is moved to its window (pending, not dropped)" || bad "call night: $(st "$n")"
[ "$(st "$o1")/$(inR "$o1")" = "skipped/now/message_only/0" ] && ok "message only: a due follow-up call is skipped with the reason" || bad "call message only: $(st "$o1")"
[ "$(st "$o2")/$(inR "$o2")" = "skipped/now/message_only/0" ] && ok "both at once: at night, message only: skipped as message only (no call in the morning either)" || bad "call both: $(st "$o2")"
[ "$(st "$x1")/$(inR "$x1")" = "skipped/now/do_not_contact/0" ] && ok "do not contact wins: no call, no text or email instead: skipped as do not contact" || bad "call dnc: $(st "$x1")"
[ "$(q "select status from public.followup_tasks where id = '$x2'")/$(inR "$x2")" = "skipped/0" ] && ok "do not contact in a message only business: skipped, nothing handed over" || bad "call dnc mo: $(st "$x2")"
t "nothing at all was handed over for a do not contact customer or a message only business" \
  "select count(*) from public.followup_tasks where status = 'in_progress' and customer_id in ('${K}11', '${K}21', '${K}12', '${K}22', '${K}72', '${K}62')" 0

# ---- part 3: the texting sender on top (owner decision D1, COM-11): every rule above, from each business's own number
build
for f in "$LS" "$CW" "$TS"; do run "$f" || { bad "apply three: $(err "$f")"; finish; }; done
scene
SHARED=+15555550199
q "insert into public.platform_settings (key, value) values ('sms_from_number', '\"$SHARED\"') on conflict (key) do update set value = excluded.value;
   insert into public.business_phone_numbers (business_id, e164, status) values ('${B}6', '+15555550906', 'active'), ('${B}7', '+15555550907', 'active'),
     ('${B}1', '+15555550901', 'active'), ('${B}2', '+15555550902', 'active');
   insert into public.texting_registrations (business_id, status, approved_at) select b, 'approved', now() from unnest(array['${B}6', '${B}7', '${B}1', '${B}2']::uuid[]) b" > /dev/null
p3() { q "select public.zella_prepare_sms('${B}$1', '${K}$2', '$3', '{}', '$4') ->> '$5'"; }
t "opt-out wins: a customer who texted STOP gets no text from a registered business (no_consent)" "select public.zella_prepare_sms('${B}6', '${K}62', 'welcome_new_customer') ->> 'reason'" no_consent
t "do not contact wins: no text from a registered business (no_consent)" "select public.zella_prepare_sms('${B}7', '${K}72', 'welcome_new_customer') ->> 'reason'" no_consent
t "message only: no text, though the business has its own registered number (message_only)" "select public.zella_prepare_sms('${B}1', '${K}11', 'welcome_new_customer') ->> 'reason'" message_only
t "both at once: a marketing text at night for a message only business is refused as message only" "select public.zella_prepare_sms('${B}2', '${K}21', 'lead_reactivation', '{}', 'marketing') ->> 'reason'" message_only
[ "$(p3 7 71 lead_reactivation marketing reason)/$([ -n "$(p3 7 71 lead_reactivation marketing retry_at)" ] && echo moved)" = "outside_contact_hours/moved" ] \
  && ok "contact hours: a marketing text at night is refused with the time it may go (outside_contact_hours)" || bad "night marketing: $(p3 7 71 lead_reactivation marketing reason)"
[ "$(p3 6 61 welcome_new_customer transactional allowed)/$(p3 6 61 welcome_new_customer transactional live)/$(p3 6 61 welcome_new_customer transactional from)" = "true/false/+15555550906" ] \
  && ok "texting switch off: a text that may go is prepared with live false (a dry run), from the business's own number" || bad "switch off: $(q "select public.zella_prepare_sms('${B}6', '${K}61', 'welcome_new_customer')")"
t "... and the worker's record of it is a dry run, never sent" \
  "select public.zella_log_outbound_sms('${B}6', '${K}61', p ->> 'to', p ->> 'from', p ->> 'body', 'mso:ts-dry:1', case when (p ->> 'live')::boolean then 'queued' else 'dry_run' end) ->> 'status'
     from (select public.zella_prepare_sms('${B}6', '${K}61', 'welcome_new_customer') p) x" dry_run
[ "$(p3 7 71 welcome_new_customer transactional from)" = "+15555550907" ] && ok "the sender is right per business: the night business texts from its own number, not the day business's" || bad "sender 7: $(p3 7 71 welcome_new_customer transactional from)"
t "the shared platform number is never a customer text's sender" \
  "select count(*) from (values ('6', '61'), ('7', '71')) v(b, k), lateral (select public.zella_prepare_sms(('${B}' || v.b)::uuid, ('${K}' || v.k)::uuid, 'welcome_new_customer') p) x where p ->> 'from' = '$SHARED'" 0
t "a business with no own number is refused with the reason (no_own_number), never the shared number" "select public.zella_prepare_sms('${B}3', '${K}31', 'welcome_new_customer') ->> 'reason'" no_own_number
q "update public.texting_registrations set status = 'rejected', approved_at = null, rejected_at = now(), rejection_reason = 'Test' where business_id = '${B}6'" > /dev/null
[ "$(p3 6 61 welcome_new_customer transactional reason)" = texting_registration_not_approved ] && [ "$(p3 7 71 welcome_new_customer transactional allowed)/$(p3 7 71 welcome_new_customer transactional from)" = "true/+15555550907" ] \
  && ok "other business unaffected: one business's registration withdrawn stops its texts only; the other still texts from its own number" || bad "tenant: $(p3 6 61 welcome_new_customer transactional reason) $(p3 7 71 welcome_new_customer transactional from)"
q "update public.platform_settings set value = 'true' where key = 'sms_live'" > /dev/null
[ "$(p3 7 71 welcome_new_customer transactional live)" = true ] && ok "texting switch on: the same text is prepared live" || bad "switch on"
t "texting switch on: still nothing for the message only business" "select public.zella_prepare_sms('${B}1', '${K}11', 'welcome_new_customer') ->> 'reason'" message_only
t "texting switch on: still nothing at night for marketing" "select public.zella_prepare_sms('${B}7', '${K}71', 'lead_reactivation', '{}', 'marketing') ->> 'reason'" outside_contact_hours
t "dispatch boundary: a live text from the shared number is blocked, even for a registered business" \
  "select public.zella_log_outbound_sms('${B}7', '${K}71', '+15555550171', '$SHARED', 'Hi', 'mso:ts-live:shared', 'queued') ->> 'reason'" sender_not_business_number
t "dispatch boundary: a live text from the business's own number is logged to go" \
  "select public.zella_log_outbound_sms('${B}7', '${K}71', '+15555550171', '+15555550907', 'Hi', 'mso:ts-live:own', 'queued') ->> 'status'" queued
q "update public.platform_settings set value = 'false' where key = 'sms_live'" > /dev/null

# ---- part 4: one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time"; CodeRabbit on
# #237): contact window's rollback and the texting sender's apply both check contact window's version, so each file and
# rollback of the two takes the schema change lock at read committed before its check. Overlapping, they run in turn
# and the second sees what the first committed: never contact window rolled back under an applied sender.
LOCK="hashtextextended('zella_schema_change', 0)"; KEY=$(q "select $LOCK"); HOLD=zmso_hold_$$; TMPD=$(mktemp -d)
for f in "$CW" "$CWRB" "$TS" "$TSRB"; do
  grep -qF "select pg_advisory_xact_lock($LOCK);" "$f" && ok "$(basename "$f") takes the schema change lock" || bad "$(basename "$f") does not take the schema change lock"
done
fnts=$(q "$FN")
for f in "$CW" "$CWRB" "$TS" "$TSRB"; do
  out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -f "$f" 2>&1)
  [[ "$out" == *ISOLATION_REQUIRED* ]] && [ "$(q "$FN")" = "$fnts" ] && ok "$(basename "$f") refuses to run unless the transaction is read committed (ISOLATION_REQUIRED), nothing changed" \
    || bad "$(basename "$f") at repeatable read: $(echo "$out" | grep -m1 ERROR)"
done
# n sessions of this database holding (granted) or waiting for (not l.granted) the schema change lock, within 10 s
waitlocks() { local k=0; until [ "$(q "select count(*) from pg_locks l join pg_database d on d.oid = l.database
    where l.locktype = 'advisory' and d.datname = '$DB' and ((l.classid::bigint << 32) | l.objid::bigint) = $KEY and $2")" -ge "$1" ]; do
  k=$((k + 1)); [ $k -gt 50 ] && return 1; sleep 0.2; done; }
file() { case "$1" in */rollback/*) "$REPO/sql/rollback/run.sh" "$1" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q ;; *) "${P[@]}" -f "$1" ;; esac; }
# race <first file> <second file>: a holder takes the lock; the two files start in turn and must both wait for it; then
# the holder is ended (by its backend pid) and the two run one after the other. QUEUED=yes when both were seen waiting.
race() {
  QUEUED=no; rm -f "$TMPD"/r1 "$TMPD"/r2
  PGAPPNAME=$HOLD "${P[@]}" -c "begin; select pg_advisory_xact_lock($LOCK); select pg_sleep(30); commit;" > /dev/null 2>&1 & local h=$!
  waitlocks 1 "l.granted" || { bad "the holding session did not take the lock"; finish; }
  file "$1" > "$TMPD/r1" 2>&1 & local p1=$!
  waitlocks 1 "not l.granted" && w1=yes || w1=no
  file "$2" > "$TMPD/r2" 2>&1 & local p2=$!
  [ $w1 = yes ] && waitlocks 2 "not l.granted" && QUEUED=yes
  psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "select pg_terminate_backend(pid) from pg_stat_activity where application_name = '$HOLD' and datname = '$DB'" > /dev/null
  wait $h; wait $p1; R1=$?; wait $p2; R2=$?
}
run "$TSRB" || bad "texting sender rollback before the races: $(err "$TSRB")"
fncw=$(q "$FN"); run "$CWRB" || bad "contact window rollback before the races"; fnls=$(q "$FN"); run "$CW" || bad "contact window again before the races"
[ "$(q "$FN")" = "$fncw" ] || bad "contact window again: not the same functions"
race "$CWRB" "$TS"
[ $QUEUED = yes ] && [ $R1 = 0 ] && [ $R2 != 0 ] && grep -q 'VERSION_MISMATCH.*apply sql/zella_contact_window.sql first' "$TMPD/r2" && [ "$(q "$FN")" = "$fnls" ] \
  && ok "contact window's rollback, then the texting sender, overlapping: both waited; the rollback ran, the sender saw it and refused (VERSION_MISMATCH); live switches' version stands" \
  || bad "race rollback then sender: queued=$QUEUED rb=$R1 ts=$R2 $(grep -m1 ERROR "$TMPD/r2") same=$([ "$(q "$FN")" = "$fnls" ] && echo yes || echo no)"
run "$CW" && [ "$(q "$FN")" = "$fncw" ] || bad "contact window again after the first race"
race "$TS" "$CWRB"
[ $QUEUED = yes ] && [ $R1 = 0 ] && [ $R2 != 0 ] && grep -q 'ROLLBACK_DRIFT' "$TMPD/r2" && [ "$(q "$FN")" = "$fnts" ] \
  && ok "the texting sender, then contact window's rollback, overlapping: both waited; the sender applied, the rollback saw it and refused (ROLLBACK_DRIFT); all three stand" \
  || bad "race sender then rollback: queued=$QUEUED ts=$R1 rb=$R2 $(grep -m1 ERROR "$TMPD/r2") same=$([ "$(q "$FN")" = "$fnts" ] && echo yes || echo no)"
rm -rf "$TMPD"

finish
