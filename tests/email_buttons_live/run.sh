#!/usr/bin/env bash
# sql/zella_business_email_send.sql then sql/zella_email_action_buttons.sql on an ISOLATED copy of production
# just before the first of them (tests/lib/own_state.sh), where the functions they edit were production's (13 Dec 2026):
# zella_prepare_email 7e84a439..., zella_business_email_sender 4869cab9... (sql/zella_business_email_caps.sql) and
# zella_log_outbound_email d524ef78.... The older tests (tests/business_email_send, tests/email_action_buttons) build
# an earlier picture of production; this one checks the files apply where they will really run.
# Checks: the copy holds those versions; both files apply, in order, and again (safe twice); zella_prepare_email then
# merges the sender and the buttons; both new functions are server only; both rollbacks, newest first, restore every
# function exactly (and run twice); both files apply again after them. Test data only; nothing is sent.
#   tests/email_buttons_live/run.sh      (env ZPG_HOST ZPG_PORT)
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${DB:-zemailbtnlive_$$}
. "$REPO/tests/lib/own_state.sh" zella_business_email_send
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists \"$DB\" with (force)" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; exit 1; }
SEND="$REPO/sql/zella_business_email_send.sql"; BTN="$REPO/sql/zella_email_action_buttons.sql"
PREP='public.zella_prepare_email(uuid,uuid,text,jsonb,text)'; SND='public.zella_business_email_sender(uuid)'
LOG='public.zella_log_outbound_email(uuid,uuid,text,text,text,text,text,text,text,jsonb)'
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
md5of() { "${P[@]}" -d "$DB" -c "select md5(pg_get_functiondef('$1'::regprocedure))"; }
src() { "${P[@]}" -d "$DB" -c "select pg_get_functiondef('$1'::regprocedure)"; }
apply() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -f "$1" 2>&1; }
rollback() { "$REPO/sql/rollback/run.sh" "$REPO/sql/rollback/$1_rollback.sql" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1; }
state() { echo "$(md5of "$PREP") $(md5of "$SND") $(md5of "$LOG")"; }

before=$(state)
if ! zown_now; then
[ "$before" = "7e84a439c90b9ef1733638854c756d6f 4869cab9ec6319740667de295508c884 d524ef783e77b316130bc169d036f18c" ] \
  && ok "the copy holds production's versions of 13 Dec 2026" || { bad "the copy isn't production's versions: $before"; exit 1; }

out=$(apply "$SEND"; echo "exit=$?"; apply "$SEND"; echo "exit=$?")
[ "$(echo "$out" | grep -c '^exit=0$')" = 2 ] && ok "sql/zella_business_email_send.sql applies on production's versions, twice" \
  || bad "zella_business_email_send: $(echo "$out" | grep -m1 -E 'ERROR|MISMATCH')"
grep -q "|| public.zella_business_email_sender(p_business_id)" <<< "$(src "$PREP")" && [ "$(md5of "$SND")" = 4869cab9ec6319740667de295508c884 ] \
  && ok "zella_prepare_email asks the sender; the sender itself is unchanged" || bad "zella_prepare_email doesn't ask the sender"

out=$(apply "$BTN"; echo "exit=$?"; apply "$BTN"; echo "exit=$?")
[ "$(echo "$out" | grep -c '^exit=0$')" = 2 ] && ok "sql/zella_email_action_buttons.sql applies after it, twice" \
  || bad "zella_email_action_buttons: $(echo "$out" | grep -m1 -E 'ERROR|MISMATCH')"
grep -q "|| public.zella_email_action_buttons(p_vars, v_body, v_html)" <<< "$(src "$PREP")" \
  && ok "zella_prepare_email adds the buttons after the sender" || bad "zella_prepare_email doesn't add the buttons"
fi
[ "$("${P[@]}" -d "$DB" -c "select count(*) from pg_proc p where p.oid in (to_regprocedure('public.zella_reschedule_attend(text,text)'), to_regprocedure('public.zella_email_action_buttons(jsonb,text,text)'))
      and has_function_privilege('service_role', p.oid, 'execute') and not has_function_privilege('authenticated', p.oid, 'execute') and not has_function_privilege('anon', p.oid, 'execute')")" = 2 ] \
  && ok "both new functions are server only" || bad "a new function is callable by app users or the public"
# what a customer gets: a reminder email for business Alpha (test data only; nothing is sent)
A=b3000000-0000-0000-0000-0000000000a1; C=c3000000-0000-4000-8000-0000000000e1; AP=d3000000-0000-4000-8000-0000000000e1
"${P[@]}" -d "$DB" -f "$REPO/tests/batch3/fixture.sql" > /dev/null 2>&1
out=$("${P[@]}" -d "$DB" -c "insert into customers (id, business_id, first_name, email) values ('$C', '$A', 'Ana', 'ana@example.test');
  insert into appointments (id, business_id, customer_id, title, status, start_time, end_time)
    values ('$AP', '$A', '$C', 'Cut', 'scheduled', now() + interval '2 days', now() + interval '2 days 1 hour');
  insert into message_templates (business_id, industry_id, key, channel, purpose, locale, subject, body, version, status)
    values (null, null, 'appointment_reminder', 'email', 'transactional', 'en-US', 'Reminder: {{appointment}}', E'Hi {{first_name}},\n\nSee you soon.{{reschedule_line}}', 1, 'active');
  set zella.sender_setting = 'on';   -- the sender address as an owner's save writes it (zella_sender_setting_guard)
  insert into platform_settings (key, value) values ('app_base_url', '\"https://app.example.test\"'), ('email_from_address', '\"no-reply@zv.example.test\"')
    on conflict (key) do update set value = excluded.value;" 2>&1) || { bad "seed: $(echo "$out" | grep -m1 ERROR)"; }
LINE=$("${P[@]}" -d "$DB" -c "select public.zella_reschedule_line('$AP')"); TOK=$(echo "$LINE" | grep -o '[0-9a-f]\{64\}')
prep() { "${P[@]}" -d "$DB" -c "select public.zella_prepare_email('$A', '$C', 'appointment_reminder', jsonb_build_object('appointment', 'Cut', 'reschedule_line', \$q\$$LINE\$q\$, 'action_buttons', '$1'), 'transactional') ->> '$2'"; }
html=$(prep true body_html); txt=$(prep true body_text)
grep -q "href=\"https://app.example.test/r/$TOK?do=confirm\"" <<< "$html" && grep -q '>Reschedule</a>' <<< "$html" && grep -q "?do=cancel\"" <<< "$html" \
  && grep -q "^Confirm: https://app.example.test/r/$TOK?do=confirm$" <<< "$txt" \
  && ok "a reminder that asks for them gets Confirm, Reschedule and Cancel on its own link (HTML and text)" || bad "buttons: $html"
[ "$(prep false body_html | grep -c 'do=confirm')" = 0 ] && ok "an email that doesn't ask gets no buttons" || bad "buttons without asking"
[ "$(prep true sender_route)" = fallback ] && [ "$(prep true from_name)" = "B3 Alpha" ] \
  && ok "it is sent in the business's name (fallback sender while the business email switches are off)" || bad "sender: $(prep true sender_route) $(prep true from_name)"
r=$("${P[@]}" -d "$DB" -c "select public.zella_reschedule_attend('$TOK', 'confirm') ->> 'result'")
r2=$("${P[@]}" -d "$DB" -c "select public.zella_reschedule_attend('$TOK', 'confirm') ->> 'result'")
[ "$r" = confirmed ] && [ "$r2" = already_confirmed ] && ok "the Confirm button confirms the visit once; pressing it again changes nothing" || bad "confirm: $r then $r2"
if ! zown_now; then
for i in 1 2; do out=$(rollback zella_email_action_buttons) || bad "buttons rollback run $i: $out"; done
for i in 1 2; do out=$(rollback zella_business_email_send) || bad "send rollback run $i: $out"; done
after=$(state)
[ "$after" = "$before" ] && [ -z "$("${P[@]}" -d "$DB" -c "select to_regprocedure('public.zella_email_action_buttons(jsonb,text,text)')")" ] \
  && ok "both rollbacks, newest first, run twice and restore every function exactly (the test rows stay)" || bad "after the rollbacks: $after"
out=$(apply "$SEND"; echo "exit=$?"; apply "$BTN"; echo "exit=$?")
[ "$(echo "$out" | grep -c '^exit=0$')" = 2 ] && ok "both apply again after the rollbacks" || bad "re-apply: $(echo "$out" | grep -m1 ERROR)"
fi

echo; [ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
