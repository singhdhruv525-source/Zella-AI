#!/usr/bin/env bash
# sql/zella_live_switches.sql on an ISOLATED copy of production's schema (tests/lib/build_live.sh) with
# sql/zella_admin_access_safety.sql, never production (QA-1). Made up people, businesses and settings only (SEC-4); no
# switch outside this copy is touched (NN-3). Checks: before, nothing turns a switch off from the admin, one server
# write turns one on, and there is no message only mode (the gap); applies, again, rolls back, again, applies again;
# turning OFF: platform.configure or platform.on_call, the word OFF and a reason, audited, cancels an open on request;
# turning ON: a request (platform.configure, reason), then an approver who isn't the requester types ON; expiry,
# reject, cancel; the server key can't turn a listed switch on or delete it, but can still turn it off; message only:
# the receptionist's booking and change tools are refused, texts and emails are refused with reason message_only, a due
# automatic callback goes to a person, a due follow up call is skipped, other businesses are untouched, and back to
# full service needs two people; grants; the rollback refuses while a business is in message only or a request waits,
# then restores the five functions exactly. In deploy order (docs/admin/deploy-order.txt) it also applies on
# zella_prepare_email as sql/zella_email_action_buttons.sql leaves it, and its rollback gives that version back exactly.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/isolated_guard.sh"; RID=$(zella_run_id)
DB=${DB:-zlswitch_$RID}; DB2=${DB}_mail_$RID   # run-unique (DB may be given; its second database always is)
# every name is checked before anything is built (CodeAnt on #288), so a DB too long for its second name (DB, then
# _mail_ and the 8 character run id) is refused up front, never half run: DB may have at most 27 characters
for n in "$DB" "$DB2"; do
  zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" \
    || { echo "REFUSED: '$n' is not a test database name (z and at most 40 characters); give a DB of at most 27 characters" >&2; exit 1; }
done
# never the shared template: build_live.sh would hand it back as it is, and this suite would change it (review 6182355085)
if [ "$DB" = "${ZPG_TEMPLATE:-zlive}" ]; then echo "run.sh: DB must differ from ZPG_TEMPLATE" >&2; exit 1; fi
zella_require_not_template "$DB" "$DB2" || exit 1
# its databases are its own (CodeAnt P2 and the tenant specialist on #288; conduct 19, QA-1): run-unique names, each
# recorded by OID when made (build_live.sh records into the exported list, and refuses to build over a database not in
# it) and dropped only while it is that very database (tests/lib/isolated_guard.sh zella_own_db_*); KEEP=1 keeps them
export ZELLA_OWN_DBS; ZELLA_OWN_DBS=$(mktemp); zella_install_cleanup_trap
"$REPO/tests/lib/build_live.sh" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
F="$REPO/sql/zella_live_switches.sql"; RB="$REPO/sql/rollback/zella_live_switches_rollback.sql"
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1"; }
srv() { "${P[@]}" -c "set client_min_messages = warning" -c "set role service_role" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | head -1; }
"${P[@]}" -f "$REPO/sql/zella_admin_access_safety.sql" > /dev/null 2>&1 || { bad "needs zella_admin_access_safety"; exit 1; }
U=c8000000-0000-0000-0000-00000000000
A=c8000000-0000-0000-0000-0000000000a1; B=c8000000-0000-0000-0000-0000000000b1; CA=c8000000-0000-0000-0000-0000000000c1; CB=c8000000-0000-0000-0000-0000000000c2
# 1 owner, 2 platform operations (platform.configure), 3 support admin on call (platform.on_call), 4 read only admin,
# 5 approving admin (security admin + can_approve), 6 second owner
q "insert into auth.users (id, email, invited_at) values ('${U}1','owner@switch.test',now()), ('${U}2','ops@switch.test',now()), ('${U}3','oncall@switch.test',now()),
     ('${U}4','readonly@switch.test',now()), ('${U}5','approver@switch.test',now()), ('${U}6','owner2@switch.test',now());
   insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner'), ('${U}2','platform_operations'), ('${U}3','support_admin'),
     ('${U}4','read_only_admin'), ('${U}5','security_admin'), ('${U}6','zella_owner');
   update public.platform_admins set can_approve = true where user_id = '${U}5';
   delete from public.platform_role_permissions where role in ('platform_operations','support_admin','read_only_admin','security_admin');
   insert into public.platform_role_permissions (role, permission) values ('platform_operations','platform.configure'), ('platform_operations','businesses.view'),
     ('support_admin','platform.on_call'), ('support_admin','businesses.view'), ('read_only_admin','businesses.view'), ('security_admin','businesses.view');
   insert into public.platform_settings (key, value) values ('sms_live', 'true'), ('email_live', 'false') on conflict (key) do update set value = excluded.value;
   insert into public.businesses (id, name) values ('$A', 'Switch Test Salon'), ('$B', 'Other Test Salon');
   insert into public.customers (id, business_id, first_name, phone) values ('$CA', '$A', 'Pat', '+15555550101'), ('$CB', '$B', 'Sam', '+15555550102')" > /dev/null || exit 1

# the gap
[ "$(q "select to_regprocedure('public.zella_live_switch_off(uuid,text,uuid,text,text)') is null and to_regclass('public.business_message_only') is null")" = "t" ] \
  && ok "before: no switch off from the admin and no message only mode (the gap)" || bad "before: functions"
[ "$(srv "begin; update public.platform_settings set value = 'true' where key = 'email_live' returning value; rollback")" = "true" ] \
  && ok "before: one server write turns a live switch on (the gap)" || bad "before: one write"

state() { q "select (select count(*) from pg_proc where proname in ('zella_message_only','zella_live_switch_guard','zella_live_switch_off','zella_live_switch_request_on',
  'zella_live_switch_decide','zella_live_switch_cancel','zella_live_switches')) || '/' || (to_regclass('public.business_message_only') is not null) || '/' ||
  (select count(*) from pg_proc where prosrc like '%zella_live_switches%' and proname in ('zella_setup_disabled_tools','zella_prepare_sms','zella_prepare_email','zella_claim_callbacks','zella_claim_followup_calls'))"; }
orig=$(q "select md5(string_agg(md5(pg_get_functiondef(p.oid)), ',' order by p.proname)) from pg_proc p where proname in ('zella_setup_disabled_tools','zella_prepare_sms','zella_prepare_email','zella_claim_callbacks','zella_claim_followup_calls')")
fp() { q "select md5(string_agg(md5(pg_get_functiondef(p.oid)), ',' order by p.proname)) from pg_proc p where proname in ('zella_setup_disabled_tools','zella_prepare_sms','zella_prepare_email','zella_claim_callbacks','zella_claim_followup_calls')"; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "7/true/5" ] && ok "applies (seven functions, five existing ones checked for message only)" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR) $(state)"; exit 1; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "7/true/5" ] && ok "applies again (idempotent)" || bad "second apply"
[ "$(q "select value from public.platform_settings where key = 'sms_live'")" = "true" ] && ok "applying changes no switch" || bad "apply changed a switch"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(state)" = "0/false/0" ] && [ "$(fp)" = "$orig" ] && ok "rollback restores the five functions exactly" || bad "rollback: $(state)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fp)" = "$orig" ] && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "7/true/5" ] && ok "applies again after the rollback" || bad "re-apply"

off() { srv "select public.zella_live_switch_off('$1', '$2', ${3:-null}, ${4:-null}, ${5:-null})${6:-}"; }
req() { srv "select public.zella_live_switch_request_on('$1', '$2', ${3:-null}, ${4:-null})"; }
dec() { srv "select public.zella_live_switch_decide('$1', '$2', $3, ${4:-null}, ${5:-null})${6:-}"; }
val() { q "select value from public.platform_settings where key = '$1'"; }

# turning off: one person, word and reason
[ "$(off "${U}4" sms_live null "'OFF'" "'Wrong texts going out'")" = "NOT_ALLOWED" ] && ok "a read only admin can't turn a switch off" || bad "read only off"
[ "$(off "${U}2" sms_live null "'off please'" "'Wrong texts going out'")" = "CONFIRM_MISMATCH" ] && ok "turning off needs the typed word OFF" || bad "confirm word"
[ "$(off "${U}2" sms_live null "'OFF'" "' '")" = "REASON_REQUIRED" ] && ok "and a reason" || bad "off reason"
[ "$(off "${U}2" payments_live null "'OFF'" "'Not listed'")" = "UNKNOWN_SWITCH" ] && ok "a switch with its own path (payments) isn't listed" || bad "payments"
R0=$(req "${U}2" sms_live null "'Turn back on later'")
[ "$R0" = "ALREADY_ON" ] && ok "asking to turn on a switch that is on is refused" || bad "already on: $R0"
[ "$(off "${U}3" sms_live null "'off'" "'Wrong texts going out'" "->> 'changed'")" = "true" ] && [ "$(val sms_live)" = "false" ] && ok "an on call admin turns texts off at once (INC-1)" || bad "on call off"
[ "$(q "select new_data ->> 'reason' from public.audit_logs where action = 'platform.live_switch_off' and user_id = '${U}3'")" = "Wrong texts going out" ] && ok "audited with the reason (platform.live_switch_off)" || bad "off audit"
[ "$(off "${U}2" sms_live null "'OFF'" "'Again'" "->> 'changed'")" = "false" ] && ok "turning off a switch that is off changes nothing" || bad "off twice"

# turning on: two people
[ "$(req "${U}3" sms_live null "'Fixed the template'")" = "NOT_ALLOWED" ] && ok "on call alone can't ask to turn on" || bad "on call request"
[ "$(req "${U}2" sms_live)" = "REASON_REQUIRED" ] && ok "a request needs a reason" || bad "request reason"
R1=$(req "${U}2" sms_live null "'Fixed the template'")
[[ "$R1" =~ ^[0-9a-f-]{36}$ ]] && ok "platform operations asks to turn texts on" || bad "request: $R1"
[ "$(val sms_live)" = "false" ] && ok "asking changes nothing yet" || bad "applied early"
[ "$(req "${U}1" sms_live null "'Me too'")" = "REQUEST_OPEN" ] && ok "one open request per switch" || bad "request twice"
[ "$(dec "${U}2" "$R1" true "'ON'")" = "APPROVER_REQUIRED" ] && ok "the requester, not an approver, can't approve" || bad "requester approve"
[ "$(dec "${U}4" "$R1" true "'ON'")" = "APPROVER_REQUIRED" ] && ok "a read only admin can't approve" || bad "read only approve"
[ "$(dec "${U}5" "$R1" true "'yes'")" = "CONFIRM_MISMATCH" ] && ok "approving needs the typed word ON" || bad "approve word"
[ "$(dec "${U}5" "$R1" true "'on'" "'Checked the fix'" "->> 'status'")" = "applied" ] && [ "$(val sms_live)" = "true" ] && ok "an approving admin approves and texts are on (R2)" || bad "approve"
[ "$(q "select (new_data ->> 'requested_by') || '/' || user_id from public.audit_logs where action = 'platform.live_switch_on'")" = "${U}2/${U}5" ] && ok "audited with both people (platform.live_switch_on)" || bad "on audit"
# an owner asks; the same owner can't approve; another owner can
q "update public.platform_settings set value = 'false' where key = 'email_live'" > /dev/null
R2=$(req "${U}1" email_live null "'Email provider verified'")
[ "$(dec "${U}1" "$R2" true "'ON'")" = "OWN_REQUEST" ] && ok "an owner can't approve their own request" || bad "own"
[ "$(dec "${U}6" "$R2" false)" = "REASON_REQUIRED" ] && ok "rejecting needs a reason" || bad "reject reason"
[ "$(dec "${U}6" "$R2" false null "'Not before Monday'" "->> 'status'")" = "rejected" ] && [ "$(val email_live)" = "false" ] && ok "another owner rejects it; nothing changes" || bad "reject"
R3=$(req "${U}1" email_live null "'Monday now'")
[ "$(off "${U}3" email_live null "'OFF'" "'Still testing'" "->> 'changed'")" = "false" ] && [ "$(q "select status from public.live_switch_requests where id = '$R3'")" = "cancelled" ] \
  && ok "turning off a switch that is already off still cancels its request to turn on" || bad "off cancels request"
q "update public.platform_settings set value = 'true' where key = 'email_live'" > /dev/null
q "update public.live_switch_requests set status = 'requested' where id = '$R3'" > /dev/null
q "update public.platform_settings set value = 'false' where key = 'email_live'" > /dev/null
q "update public.live_switch_requests set expires_at = now() - interval '1 minute' where id = '$R3'" > /dev/null
[ "$(dec "${U}6" "$R3" true "'ON'" null "->> 'status'")" = "expired" ] && [ "$(val email_live)" = "false" ] && ok "after 2 days a request expires instead of applying" || bad "expiry"
R4=$(req "${U}2" email_live null "'Try again'")
[ "$(srv "select public.zella_live_switch_cancel('${U}3', '$R4')")" = "NOT_ALLOWED" ] && ok "someone else can't cancel a request" || bad "cancel other"
[ "$(srv "select public.zella_live_switch_cancel(null, '$R4')")" = "NOT_ALLOWED" ] && ok "no actor can't cancel it either (fails closed)" || bad "cancel null actor"
[ "$(srv "select public.zella_live_switch_cancel('${U}2', '$R4')")" = "cancelled" ] && ok "the requester cancels it" || bad "cancel"
# review 6182355085: a 300 character reason never stops a switch off ("Switched off: " is cut to the column's 300)
LONG=$(printf 'r%.0s' $(seq 300))
R7=$(req "${U}2" email_live null "'Ask once more'")
[ "$(off "${U}3" email_live null "'OFF'" "'$LONG'" "->> 'requests_cancelled'")" = "1" ] && [ "$(q "select status || '/' || length(decision_reason) from public.live_switch_requests where id = '$R7'")" = "cancelled/300" ] \
  && ok "a switch off with a 300 character reason cancels the open request; its decision reason is cut to 300" || bad "long reason off: $(q "select status from public.live_switch_requests where id = '$R7'")"

# the guard on direct writes
[ "$(srv "update public.platform_settings set value = 'true' where key = 'email_live'")" = "SECOND_PERSON_REQUIRED" ] && ok "the server key can't turn a listed switch on directly" || bad "direct on"
[ "$(srv "insert into public.platform_settings (key, value) values ('calls_live', 'true')")" = "SECOND_PERSON_REQUIRED" ] && ok "nor add one switched on" || bad "direct insert on"
[ "$(srv "delete from public.platform_settings where key = 'sms_live'")" = "SECOND_PERSON_REQUIRED" ] && ok "nor delete one" || bad "direct delete"
[ "$(srv "begin; update public.platform_settings set value = 'false' where key = 'sms_live' returning value; rollback")" = "false" ] && ok "turning one off directly still works (off is always safe)" || bad "direct off"
[ "$(srv "begin; insert into public.platform_settings (key, value) values ('some_other_setting', '1') returning key; rollback")" = "some_other_setting" ] && ok "other settings aren't affected" || bad "other settings"
[ "$(srv "update public.platform_settings set key = 'sms_renamed' where key = 'sms_live'")" = "SECOND_PERSON_REQUIRED" ] && ok "nor rename a listed switch to a key that isn't listed" || bad "direct rename"

# message only
q "insert into public.callbacks (id, business_id, customer_id, status, due_at, auto_call) values ('c8000000-0000-0000-0000-0000000000d1', '$A', '$CA', 'scheduled', now() - interval '5 minutes', true),
     ('c8000000-0000-0000-0000-0000000000d2', '$B', '$CB', 'scheduled', now() + interval '1 day', true);
   insert into public.customers (id, business_id, first_name, phone, do_not_contact) values ('c8000000-0000-0000-0000-0000000000c3', '$A', 'Lee', '+15555550103', true);
   insert into public.callbacks (id, business_id, customer_id, status, due_at, auto_call) values ('c8000000-0000-0000-0000-0000000000d3', '$A', 'c8000000-0000-0000-0000-0000000000c3', 'scheduled', now() - interval '5 minutes', true);
   insert into public.followup_tasks (id, business_id, customer_id, kind, channel, status, due_at) values ('c8000000-0000-0000-0000-0000000000e1', '$A', '$CA', 'missed_call', 'call', 'pending', now() - interval '5 minutes')" > /dev/null || bad "fixtures"
tools() { q "select coalesce((select string_agg(t, ',' order by t) from jsonb_array_elements_text(public.zella_setup_disabled_tools('$1')) t), '')"; }
before_tools=$(tools "$A")
v=$(srv "begin; select public.zella_ai_tool(null, '$A', 'book_appointment', '{\"confirmed\": \"true\"}'::jsonb, 'k0') ->> 'status'; rollback")
[ "$v" != "not_available" ] && ok "before message only, a booking isn't refused as not available ($v)" || bad "booking before: $v"
[ "$(off "${U}3" full_service "'$A'" "'OFF'" "'Owner reports wrong bookings'" "->> 'changed'")" = "true" ] && ok "on call puts one business in message only" || bad "message only on"
[ "$(srv "select public.zella_message_only('$A')::text || public.zella_message_only('$B')::text")" = "truefalse" ] && ok "only that business" || bad "message only scope"
[ "$(q "select new_data ->> 'reason' from public.audit_logs where action = 'business.message_only_on' and business_id = '$A'")" = "Owner reports wrong bookings" ] && ok "audited on the business (business.message_only_on)" || bad "mo audit"
v=$(tools "$A")
[ "$v" = "book_appointment,cancel_appointment,check_availability,request_follow_up,reschedule_appointment,update_caller" ] && ok "the receptionist can't book, change or follow up for it" || bad "tools: $v"
[ "$(tools "$B")" = "$before_tools" ] && ok "other businesses' tools are unchanged" || bad "other tools"
v=$(srv "select public.zella_ai_tool(null, '$A', 'book_appointment', '{\"confirmed\": \"true\"}'::jsonb, 'k1') ->> 'status'")
[ "$v" = "not_available" ] && ok "a booking through the receptionist is refused" || bad "ai book: $v"
n0=$(q "select count(*) from public.call_messages where business_id = '$A'")
v=$(srv "select public.zella_ai_tool(null, '$A', 'take_message', '{\"message\": \"Please call me\", \"name\": \"Pat\", \"phone\": \"+15555550101\", \"confirmed\": \"true\"}'::jsonb, 'k2') ->> 'status'")
# the tool succeeded and saved the message (review 6182355085: an error, no output or a request for more never passes)
[ "$v" = message_saved ] && [ "$(q "select count(*) from public.call_messages where business_id = '$A'")" = "$((n0 + 1))" ] \
  && ok "taking a message still works ($v; the message is saved)" || bad "take message: $v"
[ "$(srv "select public.zella_prepare_sms('$A', '$CA', 'missed_call_text') ->> 'reason'")" = "message_only" ] && ok "no texts to its customers (reason message_only)" || bad "sms"
[ "$(srv "select public.zella_prepare_email('$A', '$CA', 'missed_call_email') ->> 'reason'")" = "message_only" ] && ok "no emails to its customers" || bad "email"
[ "$(srv "select public.zella_prepare_sms('$B', '$CB', 'missed_call_text') ->> 'reason'")" != "message_only" ] && ok "the other business's texts aren't stopped by it" || bad "other sms"
q "update public.callbacks set due_at = now() - interval '1 minute' where id = 'c8000000-0000-0000-0000-0000000000d2'" > /dev/null
srv "select public.zella_claim_callbacks(10)" > /dev/null
[ "$(q "select status || '/' || outcome from public.callbacks where id = 'c8000000-0000-0000-0000-0000000000d1'")" = "needs_review/message_only" ] && ok "a due automatic callback goes to a person instead" || bad "callback: $(q "select status || '/' || coalesce(outcome,'') from public.callbacks where id = 'c8000000-0000-0000-0000-0000000000d1'")"
[ "$(q "select coalesce(outcome, '') from public.callbacks where id = 'c8000000-0000-0000-0000-0000000000d2'")" != "message_only" ] && ok "the other business's callback isn't" || bad "other callback"
v=$(q "select status || '/' || coalesce(outcome, '') from public.callbacks where id = 'c8000000-0000-0000-0000-0000000000d3'")
[ "$v" = "cancelled/do_not_contact" ] && ok "a do not call customer's callback still closes as do not contact, not to a person" || bad "dnc callback: $v"
srv "select public.zella_claim_followup_calls(10, null)" > /dev/null
[ "$(q "select status || '/' || outcome from public.followup_tasks where id = 'c8000000-0000-0000-0000-0000000000e1'")" = "skipped/message_only" ] && ok "a due follow up call is skipped, with the reason" || bad "followup"
[ "$(off "${U}2" full_service "'$A'" "'OFF'" "'Twice'" "->> 'changed'")" = "false" ] && ok "message only twice changes nothing" || bad "mo twice"
RM=$(req "${U}2" full_service "'$A'" "'Bookings look fixed'")
[ "$(off "${U}3" full_service "'$A'" "'OFF'" "'$LONG'" "->> 'requests_cancelled'")" = "1" ] && [ "$(q "select status from public.live_switch_requests where id = '$RM'")" = "cancelled" ] \
  && [ "$(srv "select public.zella_message_only('$A')")" = "t" ] && ok "message only again cancels a waiting request to return to full service" || bad "mo cancels request"
[ "$(srv "insert into public.business_message_only (business_id, reason, set_by) values ('$B', 'sneak', '${U}2')" | grep -c 'permission denied')" = "1" ] && ok "the server key can't write the list directly" || bad "mo direct"
# back to full service: two people
v=$("${P[@]}" -f "$RB" 2>&1); echo "$v" | grep -q 'ROLLBACK_DRIFT: a business is in message only' && [ "$(state)" = "7/true/5" ] && [ "$(srv "select public.zella_message_only('$A')")" = "t" ] \
  && ok "rollback refuses while a business is in message only (that reason), changing nothing" || bad "rollback with message only: $(echo "$v" | grep -m1 ERROR)"
[ "$(req "${U}2" full_service "'$B'" "'Not in message only'")" = "ALREADY_ON" ] && ok "a business already at full service can't be asked for" || bad "full already"
R5=$(req "${U}2" full_service "'$A'" "'Bookings fixed'")
[ "$(dec "${U}2" "$R5" true "'ON'")" = "APPROVER_REQUIRED" ] && ok "the requester can't approve" || bad "full requester"
[ "$(dec "${U}1" "$R5" true "'ON'" "'Owner confirmed'" "->> 'status'")" = "applied" ] && [ "$(srv "select public.zella_message_only('$A')")" = "f" ] && ok "an owner approves; the business is back to full service" || bad "full approve"
[ "$(q "select count(*) from public.audit_logs where action = 'business.message_only_off' and business_id = '$A' and user_id = '${U}1'")" = "1" ] && ok "audited (business.message_only_off)" || bad "full audit"
[ "$(tools "$A")" = "$before_tools" ] && ok "its tools are back as before" || bad "tools back"
# review 6182355085: switch off and approval take one lock for the switch, even when its setting row doesn't exist yet:
# an approval in flight finishes first, then the switch off sees the switch on and turns it off (never "off" while on)
q "delete from public.platform_settings where key = 'calls_live'" > /dev/null
R9=$(req "${U}2" calls_live null "'Calls ready'")
TMPD=$(mktemp -d)
( PGAPPNAME=zap1 "${P[@]}" -c "set client_min_messages = warning" -c "begin" -c "set local role service_role" \
    -c "select public.zella_live_switch_decide('${U}5', '$R9', true, 'ON', 'Checked') ->> 'status'" -c "reset role" -c "select pg_sleep(3)" -c "commit" > "$TMPD/a1" 2>&1 ) &
UP=no; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zap1' and query like 'select pg_sleep%'")" = 1 ] && { UP=yes; break; }; sleep 0.1; done
( PGAPPNAME=zof1 "${P[@]}" -c "set client_min_messages = warning" -c "set role service_role" -c "select public.zella_live_switch_off('${U}3', 'calls_live', null, 'OFF', 'Stop calls') ->> 'changed'" > "$TMPD/o1" 2>&1 ) &
OW=no; for i in $(seq 25); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zof1' and wait_event_type = 'Lock'")" = 1 ] && { OW=yes; break; }; sleep 0.1; done
wait
[ "$UP/$OW" = yes/yes ] && grep -q applied "$TMPD/a1" && grep -qx true "$TMPD/o1" && [ "$(val calls_live)" = "false" ] \
  && ok "an approval of a switch with no setting row and a switch off at the same moment: the off waits, then turns it off" || bad "approval and off: $UP/$OW off=$(cat "$TMPD/o1") value=$(val calls_live)"
rm -rf "$TMPD"

# Revocation and approval use conflicting locks on the actor's admin row.
RREV=$(req "${U}2" calls_live null "'Ready after review'")
TMPD=$(mktemp -d)
revoke_sql="select public.zella_admin_access_set('${U}1', '${U}5', 'security_admin', true, null, false) -> 'after' ->> 'can_approve'"
( PGAPPNAME=zrev1 "${P[@]}" -c "begin" -c "set local role service_role" -c "$revoke_sql" \
    -c "select pg_sleep(3)" -c "commit" > "$TMPD/revoke" 2>&1 ) &
UP=no; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zrev1' and query like 'select pg_sleep%'")" = 1 ] && { UP=yes; break; }; sleep 0.1; done
( PGAPPNAME=zrev2 "${P[@]}" -c "set role service_role" \
    -c "select public.zella_live_switch_decide('${U}5', '$RREV', true, 'ON', null)" > "$TMPD/approve" 2>&1 ) &
AW=no; for i in $(seq 25); do [ "$(q "select count(*) from pg_stat_activity a join pg_stat_activity b on b.pid = any(pg_blocking_pids(a.pid)) where a.datname = current_database() and a.application_name = 'zrev2' and b.application_name = 'zrev1'")" = 1 ] && { AW=yes; break; }; sleep 0.1; done
wait
[ "$UP/$AW" = yes/yes ] && grep -qx false "$TMPD/revoke" && grep -q 'ERROR:  APPROVER_REQUIRED' "$TMPD/approve" \
  && [ "$(val calls_live)" = "false" ] && [ "$(q "select status from public.live_switch_requests where id = '$RREV'")" = requested ] \
  && ok "a decision waits for an in-flight approver revocation and leaves the switch off" || bad "revocation and approval: $UP/$AW $(cat "$TMPD/revoke" "$TMPD/approve")"
srv "select public.zella_live_switch_cancel('${U}2', '$RREV')" > /dev/null
rm -rf "$TMPD"

# Review 6194568225: a decision waiting for a revocation doesn't hold the switch's lock, so a switch off (INC-1) is not
# held up behind it; the off cancels the request, and the decision is then refused.
q "update public.platform_admins set can_approve = true where user_id = '${U}5'" > /dev/null
ROFF=$(req "${U}2" calls_live null "'Ready after a second review'")
TMPD=$(mktemp -d)
( PGAPPNAME=zrev3 "${P[@]}" -c "begin" -c "set local role service_role" -c "$revoke_sql" \
    -c "select pg_sleep(3)" -c "commit" > "$TMPD/revoke" 2>&1 ) &
UP=no; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zrev3' and query like 'select pg_sleep%'")" = 1 ] && { UP=yes; break; }; sleep 0.1; done
( PGAPPNAME=zrev4 "${P[@]}" -c "set role service_role" \
    -c "select public.zella_live_switch_decide('${U}5', '$ROFF', true, 'ON', null)" > "$TMPD/approve" 2>&1 ) &
AW=no; for i in $(seq 25); do [ "$(q "select count(*) from pg_stat_activity a join pg_stat_activity b on b.pid = any(pg_blocking_pids(a.pid)) where a.datname = current_database() and a.application_name = 'zrev4' and b.application_name = 'zrev3'")" = 1 ] && { AW=yes; break; }; sleep 0.1; done
OFFV=$("${P[@]}" -c "set client_min_messages = warning" -c "set statement_timeout = '1500ms'" -c "set role service_role" \
    -c "select public.zella_live_switch_off('${U}3', 'calls_live', null, 'OFF', 'Stop calls now') ->> 'requests_cancelled'" 2>&1 | head -1)
REVOKE_DONE=$([ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zrev3'")" = 0 ] && echo yes || echo no)
wait
[ "$UP/$AW/$REVOKE_DONE" = yes/yes/no ] && [ "$OFFV" = 1 ] && grep -qx false "$TMPD/revoke" && grep -q 'ERROR:  APPROVER_REQUIRED' "$TMPD/approve" \
  && [ "$(val calls_live)" = "false" ] && [ "$(q "select status from public.live_switch_requests where id = '$ROFF'")" = cancelled ] \
  && ok "a switch off isn't held up by a decision waiting for a revocation; it cancels the request and the decision is refused" \
  || bad "off during a revocation wait: $UP/$AW/$REVOKE_DONE off=$OFFV $(cat "$TMPD/revoke" "$TMPD/approve")"
srv "select public.zella_live_switch_cancel('${U}2', '$ROFF')" > /dev/null   # only when the check above failed
rm -rf "$TMPD"

# Review 6194568225: expiry is the moment of the decision, not the start of its transaction.
q "update public.platform_admins set can_approve = true where user_id = '${U}5'" > /dev/null
RLATE=$(req "${U}2" calls_live null "'Ready, just in time'")
v=$("${P[@]}" -c "set client_min_messages = warning" -c "begin" \
    -c "update public.live_switch_requests set expires_at = now() + interval '1 second' where id = '$RLATE'" -c "select pg_sleep(1.5)" \
    -c "set local role service_role" -c "select public.zella_live_switch_decide('${U}5', '$RLATE', true, 'ON', null) ->> 'status'" -c "commit" 2>&1 | grep -v '^$' | tail -1)
[ "$v" = expired ] && [ "$(val calls_live)" = "false" ] && [ "$(q "select status from public.live_switch_requests where id = '$RLATE'")" = expired ] \
  && ok "a request that expires while its decision runs expires instead of applying" || bad "expiry during the decision: $v value=$(val calls_live)"
q "update public.platform_settings set value = 'false' where key = 'calls_live'" > /dev/null 2>&1

# Review 6195833250: a decision that starts before the deadline and waits on the switch's lock until after it expires;
# the same wait with the deadline far off applies (control). The lock is the one a switch off holds.
for kind in late control; do
  q "update public.platform_admins set can_approve = true where user_id = '${U}5'" > /dev/null
  RW=$(req "${U}2" calls_live null "'Ready, the $kind case'")
  [ "$kind" = late ] && q "update public.live_switch_requests set expires_at = clock_timestamp() + interval '1500 milliseconds' where id = '$RW'" > /dev/null
  TMPD=$(mktemp -d)
  ( PGAPPNAME=zlk_$kind "${P[@]}" -c "begin" -c "select public.zella_live_switch_lock('calls_live', null)" -c "select pg_sleep(3)" -c "commit" > /dev/null 2>&1 ) &
  UP=no; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zlk_$kind' and query like 'select pg_sleep%'")" = 1 ] && { UP=yes; break; }; sleep 0.1; done
  ( PGAPPNAME=zdw_$kind "${P[@]}" -c "set client_min_messages = warning" -c "set role service_role" \
      -c "select public.zella_live_switch_decide('${U}5', '$RW', true, 'ON', null) ->> 'status'" > "$TMPD/d" 2>&1 ) &
  AW=no; for i in $(seq 10); do [ "$(q "select count(*) from pg_stat_activity a join pg_stat_activity b on b.pid = any(pg_blocking_pids(a.pid)) where a.datname = current_database() and a.application_name = 'zdw_$kind' and b.application_name = 'zlk_$kind'")" = 1 ] && { AW=yes; break; }; sleep 0.1; done
  # the decision was waiting before the deadline (the late case's deadline is 1.5 seconds after it was set)
  BEFORE=$(q "select (expires_at > clock_timestamp())::text from public.live_switch_requests where id = '$RW'")
  wait
  if [ "$kind" = late ]; then
    [ "$UP/$AW/$BEFORE" = yes/yes/true ] && grep -qx expired "$TMPD/d" && [ "$(val calls_live)" = "false" ] && [ "$(q "select status from public.live_switch_requests where id = '$RW'")" = expired ] \
      && ok "a decision that waits on the switch's lock past the deadline is expired, and the switch stays off" || bad "late wait: $UP/$AW/$BEFORE $(cat "$TMPD/d") value=$(val calls_live)"
  else
    [ "$UP/$AW/$BEFORE" = yes/yes/true ] && grep -qx applied "$TMPD/d" && [ "$(val calls_live)" = "true" ] \
      && ok "the same wait well before the deadline applies (control)" || bad "control wait: $UP/$AW/$BEFORE $(cat "$TMPD/d") value=$(val calls_live)"
    q "update public.platform_settings set value = 'false' where key = 'calls_live'" > /dev/null 2>&1
  fi
  srv "select public.zella_live_switch_cancel('${U}2', '$RW')" > /dev/null   # only if a check above failed
  rm -rf "$TMPD"
done

# the page's read
v=$(srv "select (j ->> 'can_turn_off') || (j ->> 'can_request') || (j ->> 'approver') || '/' || jsonb_array_length(j -> 'switches') from public.zella_live_switches('${U}3') j")
[ "$v" = "truefalsefalse/17" ] && ok "the page read says what on call may do, with 17 listed switches" || bad "read: $v"
[ "$(srv "select public.zella_live_switches('${U}4') ->> 'can_turn_off'")" = "false" ] && ok "read only can see, not switch" || bad "read only read"

# grants
for fn in "zella_live_switch_off(uuid,text,uuid,text,text)" "zella_live_switch_request_on(uuid,text,uuid,text)" "zella_live_switch_decide(uuid,uuid,boolean,text,text)" "zella_live_switches(uuid)" "zella_message_only(uuid)"; do
  v=$(q "select has_function_privilege('authenticated', 'public.$fn', 'execute')::text || has_function_privilege('anon', 'public.$fn', 'execute')::text || has_function_privilege('service_role', 'public.$fn', 'execute')::text")
  [ "$v" = "falsefalsetrue" ] && ok "only the server calls $fn" || bad "grant $fn: $v"
done

# rollback: refuses while a request waits; drift; then removes it and restores the functions
R6=$(req "${U}2" calls_live null "'Waiting one'")
v=$("${P[@]}" -f "$RB" 2>&1); echo "$v" | grep -q 'ROLLBACK_DRIFT: a request to turn a switch on is waiting' && [ "$(state)" = "7/true/5" ] \
  && [ "$(q "select status from public.live_switch_requests where id = '$R6'")" = requested ] && ok "rollback refuses while a request is waiting (that reason), changing nothing" || bad "rollback with a request: $(echo "$v" | grep -m1 ERROR)"
srv "select public.zella_live_switch_cancel('${U}2', '$R6')" > /dev/null
# review 6182355085: a request being created while the rollback runs: the rollback waits for it, then refuses
TMPD=$(mktemp -d)
( PGAPPNAME=zrq1 "${P[@]}" -c "set client_min_messages = warning" -c "begin" -c "set local role service_role" \
    -c "select public.zella_live_switch_request_on('${U}2', 'calls_live', null, 'Asked during the rollback')" -c "reset role" -c "select pg_sleep(3)" -c "commit" > "$TMPD/q1" 2>&1 ) &
UP=no; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zrq1' and query like 'select pg_sleep%'")" = 1 ] && { UP=yes; break; }; sleep 0.1; done
( PGAPPNAME=zrb1 "${P[@]}" -f "$RB" > "$TMPD/rb" 2>&1 ) &
RW=no; for i in $(seq 25); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zrb1' and wait_event_type = 'Lock'")" = 1 ] && { RW=yes; break; }; sleep 0.1; done
wait
R8=$(q "select id from public.live_switch_requests where reason = 'Asked during the rollback'")
[ "$UP/$RW" = yes/yes ] && grep -q 'ROLLBACK_DRIFT: a request to turn a switch on is waiting' "$TMPD/rb" && [ "$(state)" = "7/true/5" ] && [ -n "$R8" ] \
  && ok "a request created while the rollback runs: the rollback waits for it, then refuses; the request can still be decided" || bad "rollback during a request: $UP/$RW $(grep -m1 ERROR "$TMPD/rb")"
[ -n "$R8" ] && srv "select public.zella_live_switch_cancel('${U}2', '$R8')" > /dev/null
rm -rf "$TMPD"
srv "select public.zella_live_switch_cancel('${U}2', '$R6')" > /dev/null
q "create or replace function public.zella_live_switch_cancel(p_actor uuid, p_id uuid) returns text language sql as \$\$ select 'changed' \$\$" > /dev/null
[ "$("${P[@]}" -f "$F" 2>&1 | grep -c VERSION_MISMATCH)" -ge 1 ] && ok "apply refuses a changed function (VERSION_MISMATCH)" || bad "apply drift"
[ "$("${P[@]}" -f "$RB" 2>&1 | grep -c ROLLBACK_DRIFT)" -ge 1 ] && [ "$(state)" = "7/true/5" ] && ok "rollback refuses a changed function and changes nothing" || bad "rollback drift"
q "drop function public.zella_live_switch_cancel(uuid, uuid)" > /dev/null; "${P[@]}" -f "$F" > /dev/null 2>&1 || bad "re-apply after drift"
n=$(q "select count(*) from public.live_switch_requests")
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(state)" = "0/false/0" ] && [ "$(fp)" = "$orig" ] && [ "$(q "select count(*) from public.live_switch_requests")" = "$n" ] \
  && ok "rollback restores the functions exactly and keeps all $n requests" || bad "final rollback: $(state)"
[ "$(val sms_live)" = "true" ] && ok "rolling back changes no switch" || bad "rollback changed a switch"
# a changed function that is neither production's version nor this file's is drift, not "already the original"
q "create table public._ls_keep as select pg_get_functiondef('public.zella_prepare_sms(uuid,uuid,text,jsonb,text)'::regprocedure) d" > /dev/null
q "do \$\$ begin execute replace((select d from public._ls_keep), 'AS \$function\$', 'AS \$function\$ /* changed elsewhere */'); end \$\$" > /dev/null
[ "$("${P[@]}" -f "$RB" 2>&1 | grep -c 'ROLLBACK_DRIFT: public.zella_prepare_sms')" = "1" ] && ok "rollback refuses a function that matches neither known version" || bad "unknown version"
q "do \$\$ begin execute (select d from public._ls_keep); end \$\$; drop table public._ls_keep" > /dev/null
[ "$(fp)" = "$orig" ] && "${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "restored, the rollback runs again" || bad "restore after unknown version"

# in deploy order: zella_prepare_email as sql/zella_business_email_send.sql and sql/zella_email_action_buttons.sql
# leave it (ee7dbc4c...) gets the same message only check (4e9eeb46...); the rollback gives it back exactly
"$REPO/tests/lib/build_live.sh" "$DB2" > /dev/null || exit 1
P2=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB2")
PE=public.zella_prepare_email\(uuid,uuid,text,jsonb,text\)
pe() { "${P2[@]}" -c "select md5(pg_get_functiondef('$PE'::regprocedure))"; }
for f in zella_admin_access_safety zella_business_email zella_business_email_send zella_email_action_buttons; do
  "${P2[@]}" -c "set client_min_messages = warning" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || bad "email order: $f"
done
[ "$(pe)" = ee7dbc4c20c663f4d72c8abfaecca8de ] || bad "email order: zella_prepare_email is not the email buttons' version"
for i in 1 2; do "${P2[@]}" -c "set client_min_messages = warning" -f "$F" > /dev/null 2>&1 || bad "email order: apply $i: $("${P2[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; done
[ "$(pe)" = 4e9eeb46d66f80238c3f1c20481fc066 ] && ok "applies twice on the email buttons' zella_prepare_email (deploy order)" || bad "email order: version $(pe)"
for i in 1 2; do "${P2[@]}" -c "set client_min_messages = warning" -f "$RB" > /dev/null 2>&1 || bad "email order: rollback $i"; done
[ "$(pe)" = ee7dbc4c20c663f4d72c8abfaecca8de ] && ok "and its rollback (twice) gives that version back exactly" || bad "email order: rollback version $(pe)"

# one schema change at a time: the file and its rollback run only at read committed and take the schema change lock first,
# so a rollback can't overwrite a version contact window or texting sender committed meanwhile (CodeAnt review of #288)
for f in "$F" "$RB"; do
  out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -f "$f" 2>&1)
  [[ "$out" == *ISOLATION_REQUIRED* ]] && grep -qF "select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));" "$f" \
    && ok "$(basename "$f") refuses outside read committed and takes the schema change lock" || bad "$(basename "$f"): no isolation check or lock"
done

echo "$fails failed"; [ "$fails" = 0 ]
