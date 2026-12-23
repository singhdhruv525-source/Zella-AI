#!/usr/bin/env bash
# The every-business STOP on the shared texting number (sql/zella_shared_number_stop.sql; owner decision D-178; NN-8,
# TEN-3, ARC-7, AUT-3) on an ISOLATED copy of production's database (tests/lib/build_live.sh). Never production. Test
# data and fake numbers only; nothing is sent anywhere. It builds its own database (DB, default zt6b_sns_<pid>) and
# drops it by exact name when it ends, pass or fail. Checks:
#   before: production has no router function, and a STOP routed for one business opts out of that business only (the gap);
#   the file applies, and applies again;
#   shared STOP: every business that texted the sender from the shared number (or with no sender recorded) in the last
#     90 days is opted out of TEXTS (service and marketing), never one that texted only from its own number,
#     a suspended and a cancelled business too (NN-8: never blocked); not one whose text is older than 90 days, a dry
#     run or a team alert; never email or calls; one alert with only the last 4 digits;
#   once per event: a second call for the same event changes nothing and returns the first result (repeated);
#   own number: a STOP to a business's own number opts out of that business only, the same result as today;
#   other texts: START, HELP and a normal text to the shared number give exactly today's result and change no other
#     business; with no shared number set, or no "to" in the event, a STOP is today's handling only;
#   bad events are refused (not found, not an inbound text, no body);
#   grants: server only; the routing table has row security and no access for signed-in users;
#   rollback: refuses while another function calls the rule (IN_USE) and on drift, runs twice, keeps the routing rows
#     when there are some (and the opt-outs always), removes everything when empty; apply refuses drift.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zt6b_sns_$$}   # one database per run, dropped by exact name at the end
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists \"$DB\"" > /dev/null 2>&1' EXIT
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
F="$REPO/sql/zella_shared_number_stop.sql"; R="$REPO/sql/rollback/zella_shared_number_stop_rollback.sql"
"$REPO/tests/lib/build_live.sh" "$DB" --until zella_shared_number_stop || exit 1
q() { "${P[@]}" -c "$1"; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
rb() { "$REPO/sql/rollback/run.sh" "$R" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1; }
NEW="'zella_sms_stop_keyword', 'zella_sms_e164', 'zella_shared_sms_number', 'zella_shared_number_stop', 'zella_route_inbound_sms_event'"
newfns() { q "select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ($NEW)"; }
fp() { q "select md5(coalesce(string_agg(p.oid::regprocedure::text || pg_get_functiondef(p.oid) || coalesce(array_to_string(p.proacl, ','), ''), '|' order by p.oid::regprocedure::text), ''))
          from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('zella_handle_inbound_sms_keyword', 'zella_record_consent', $NEW)"; }
before=$(fp)

# ---- test data (fake numbers +1555...) ----
A=f8100000-0000-0000-0000-00000000000a; B=f8100000-0000-0000-0000-00000000000b; C=f8100000-0000-0000-0000-00000000000c
D=f8100000-0000-0000-0000-00000000000d; E=f8100000-0000-0000-0000-00000000000e; G=f8100000-0000-0000-0000-00000000000f
H=f8100000-0000-0000-0000-000000000010
SHARED=+15555550199; PH=+15556670123; PH2=+15556670124
q "insert into public.businesses (id, name, timezone) values ('$A', 'A Test Salon', 'America/New_York'), ('$B', 'B Test Plumbing', 'America/New_York'),
     ('$C', 'C Test Dental', 'America/New_York'), ('$D', 'D Test Gym', 'America/New_York'), ('$E', 'E Test Spa', 'America/New_York'),
     ('$G', 'G Test Florist', 'America/New_York'), ('$H', 'H Test Bakery', 'America/New_York');
   update public.businesses set suspended_at = now() - interval '1 day' where id = '$B';
   update public.businesses set cancelled_at = now() - interval '1 day', is_active = false where id = '$D';
   insert into public.business_phone_numbers (business_id, e164, status) values ('$A', '+15555550101', 'active');
   insert into public.platform_settings (key, value) values ('sms_from_number', '\"$SHARED\"') on conflict (key) do update set value = excluded.value;
   insert into public.sms_messages (business_id, direction, status, from_number, to_number, message_body, created_at, metadata) values
     ('$A', 'outbound', 'sent', '$SHARED', '$PH', 'x', now() - interval '10 days', '{}'), ('$B', 'outbound', 'delivered', '$SHARED', '(555) 667-0123', 'x', now() - interval '89 days', '{}'),
     ('$D', 'outbound', 'sent', '$SHARED', '$PH', 'x', now() - interval '5 days', '{}'), ('$C', 'outbound', 'sent', '$SHARED', '$PH', 'x', now() - interval '91 days', '{}'),
     ('$C', 'outbound', 'dry_run', null, '$PH', 'x', now() - interval '1 day', '{}'), ('$E', 'outbound', 'sent', '$SHARED', '$PH', 'x', now(), '{\"staff_alert\": \"true\"}'),
     ('$G', 'outbound', 'sent', null, '$PH', 'x', now() - interval '2 days', '{}'), ('$H', 'outbound', 'sent', '+15555550108', '$PH', 'x', now() - interval '2 days', '{}')" > /dev/null || { echo "setup failed"; exit 1; }
ev() { q "insert into public.automation_events (business_id, event_type, source, idempotency_key, provider_event_id, payload)
          values ('$1', '${3:-message.received}', 'telnyx', 'test-' || gen_random_uuid(), 'test-msg', '$2'::jsonb) returning id" | head -1; }
route() { q "select public.zella_route_inbound_sms_event('$1')"; }
# each business's distinct opt-out state for a number (the event's own business gets today's row and the shared rule's row)
cons() { q "select coalesce(string_agg(distinct b.name || ':' || c.channel || ':' || c.purpose || ':' || c.status, ','), '-')
            from public.contact_consents c join public.businesses b on b.id = c.business_id where c.phone_digits = '$1'"; }
sms() { q "select count(*) from public.sms_messages where direction = 'inbound'"; }

# ---- before: the gap ----
E0=$(ev "$A" "{\"channel\": \"sms\", \"from\": \"$PH\", \"to\": \"$SHARED\", \"body\": \"STOP\"}")
gap=$(printf '%s\n' "begin;" "select public.zella_handle_inbound_sms_keyword('$A', '$PH', 'STOP') \\g /dev/null" \
  "select count(*) from public.contact_consents where phone_digits = '5556670123' and business_id <> '$A';" "rollback;" | "${P[@]}")
[ -z "$(q "select to_regprocedure('public.zella_route_inbound_sms_event(uuid)')")" ] && [ "$gap" = 0 ] \
  && ok "before: production has no router function; today's handler opts out of the event's business only (the gap)" || bad "before"

# ---- apply ----
out=$("${P[@]}" -f "$F" 2>&1) || { bad "apply: $(echo "$out" | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
out=$("${P[@]}" -f "$F" 2>&1) && ok "the file applies, and applies again" || bad "second apply: $(echo "$out" | grep -m1 ERROR)"
applied=$(fp)

# ---- shared STOP ----
r=$(route "$E0"); j() { q "select '$r'::jsonb $1"; }
[ "$(j "->> 'action'")" = opted_out ] && [ "$(j "-> 'shared_number' ->> 'businesses'")" = 4 ] \
  && [ "$(cons 5556670123)" = "A Test Salon:sms:marketing:opted_out,A Test Salon:sms:transactional:opted_out,B Test Plumbing:sms:marketing:opted_out,B Test Plumbing:sms:transactional:opted_out,D Test Gym:sms:marketing:opted_out,D Test Gym:sms:transactional:opted_out,G Test Florist:sms:marketing:opted_out,G Test Florist:sms:transactional:opted_out" ] \
  && [ "$(q "select count(*) filter (where c.evidence ->> 'via' = 'shared_number') || ':' || count(*) filter (where c.evidence ->> 'via' is null) from public.contact_consents c where c.phone_digits = '5556670123' and c.business_id = '$A'")" = "2:2" ] \
  && ok "a STOP to the shared number opts out of texts from the 4 businesses that texted the sender from it in 90 days (G with no sender recorded counts as the shared number), suspended and cancelled ones too; not C (91 days, dry run), E (team alert) or H (texted only from its own number)" || bad "shared stop: $r $(cons 5556670123)"
[ "$(q "select count(*) from public.contact_consents where phone_digits = '5556670123' and channel <> 'sms'")" = 0 ] && ok "texts only: no email or call opt-out recorded" || bad "channel"
al=$(q "select severity || '|' || detail || '|' || meta::text from public.platform_alerts where kind = 'inbound_stop_shared_number' and dedupe_key = 'stop:' || md5('$PH')")
[[ "$al" == warning* && "$al" == *"…0123"* && "$al" != *5556670123* ]] && ok "one alert, with only the last 4 digits" || bad "alert: $al"
c1=$(cons 5556670123); s1=$(sms); a1=$(q "select count(*) from public.platform_alerts where kind = 'inbound_stop_shared_number'")
r2=$(route "$E0")
[ "$(q "select ('$r2'::jsonb - 'repeated') = '$r'::jsonb and ('$r2'::jsonb ->> 'repeated')::boolean")" = t ] && [ "$(cons 5556670123)" = "$c1" ] && [ "$(sms)" = "$s1" ] \
  && [ "$(q "select count(*) from public.platform_alerts where kind = 'inbound_stop_shared_number'")" = "$a1" ] && [ "$(q "select count(*) from public.inbound_sms_routes where event_id = '$E0' and business_id = '$A'")" = 1 ] \
  && ok "once per event: a second call returns the first result (repeated) and changes nothing" || bad "repeat: $r2"

# ---- own number ----
E1=$(ev "$B" "{\"channel\": \"sms\", \"from\": \"$PH2\", \"to\": \"+15555550101\", \"body\": \"stop\"}")
r=$(route "$E1"); [ "$(q "select '$r'::jsonb = '{\"action\": \"opted_out\", \"keyword\": \"STOP\"}'::jsonb")" = t ] \
  && [ "$(cons 5556670124)" = "B Test Plumbing:sms:marketing:opted_out,B Test Plumbing:sms:transactional:opted_out" ] \
  && ok "a STOP not to the shared number opts out of the event's business only, today's result" || bad "own: $r $(cons 5556670124)"

# ---- other texts: exactly today's handling ----
same() {  # event business, body, to: the router's result and inbound rows equal today's handler's, each in its own rolled-back transaction
  local e; e=$(ev "$1" "{\"channel\": \"sms\", \"from\": \"$PH\", \"to\": \"$3\", \"body\": \"$2\"}")
  local x y; x=$(printf '%s\n' "begin;" "select public.zella_route_inbound_sms_event('$e')::text || '|' || (select count(*) from public.sms_messages) || '|' || (select count(*) from public.contact_consents);" "rollback;" | "${P[@]}")
  y=$(printf '%s\n' "begin;" "select public.zella_handle_inbound_sms_keyword('$1', '$PH', '$2')::text || '|' || (select count(*) from public.sms_messages) || '|' || (select count(*) from public.contact_consents);" "rollback;" | "${P[@]}")
  [ -n "$x" ] && [ "$x" = "$y" ] || { echo "  router: $x"; echo "  today:  $y"; return 1; }
}
for body in START HELP 'Hello, can I move my visit'; do
  same "$A" "$body" "$SHARED" && ok "'$body' to the shared number: exactly today's result and rows" || bad "same: $body"
done
c0=$(cons 5556670123); E2=$(ev "$E" "{\"channel\": \"sms\", \"from\": \"$PH\", \"to\": \"$SHARED\", \"body\": \"START\"}"); route "$E2" > /dev/null
[ "$(cons 5556670123)" = "$c0" ] && ok "START to the shared number opts no business back in" || bad "start: $(cons 5556670123)"
E3=$(ev "$C" "{\"channel\": \"sms\", \"from\": \"$PH\", \"body\": \"STOP\"}"); r=$(route "$E3")
[ "$(q "select '$r'::jsonb ? 'shared_number'")" = f ] && [ "$(q "select string_agg(distinct business_id::text, ',') from public.contact_consents where phone_digits = '5556670123' and keyword is not null and recorded_at >= (select received_at from public.automation_events where id = '$E3')")" = "$C" ] \
  && ok "an event with no \"to\": today's handling only (the event's business)" || bad "no to: $r $(cons 5556670123)"
q "update public.platform_settings set value = '\"\"' where key = 'sms_from_number'" > /dev/null
E4=$(ev "$E" "{\"channel\": \"sms\", \"from\": \"+15556670125\", \"to\": \"$SHARED\", \"body\": \"STOP\"}"); r=$(route "$E4")
[ "$(q "select '$r'::jsonb ? 'shared_number'")" = f ] && [ "$(cons 5556670125)" = "E Test Spa:sms:marketing:opted_out,E Test Spa:sms:transactional:opted_out" ] \
  && ok "with no shared number set: today's handling only" || bad "no shared: $r"
q "update public.platform_settings set value = '\"$SHARED\"' where key = 'sms_from_number'" > /dev/null

# ---- bad events ----
o1=$("${P[@]}" -c "select public.zella_route_inbound_sms_event(gen_random_uuid())" 2>&1)
o2=$("${P[@]}" -c "select public.zella_route_inbound_sms_event('$(ev "$A" "{\"channel\": \"email\", \"from\": \"a@example.com\", \"body\": \"STOP\"}")')" 2>&1)
o3=$("${P[@]}" -c "select public.zella_route_inbound_sms_event('$(ev "$A" "{\"channel\": \"sms\", \"from\": \"$PH\"}" message.received)')" 2>&1)
o4=$("${P[@]}" -c "select public.zella_route_inbound_sms_event('$(ev "$A" "{\"channel\": \"sms\", \"from\": \"$PH\", \"body\": \"STOP\"}" message.sent)')" 2>&1)
[[ "$o1" == *EVENT_NOT_FOUND* && "$o2" == *NOT_INBOUND_SMS* && "$o3" == *INVALID_INPUT* && "$o4" == *NOT_INBOUND_SMS* ]] && ok "bad events are refused" || bad "bad: $o1 $o2 $o3 $o4"
o5=$("${P[@]}" -c "select public.zella_shared_number_stop('$PH', 'START')" 2>&1); [[ "$o5" == *INVALID_INPUT* ]] && ok "the rule refuses anything but a STOP word" || bad "rule: $o5"
[ "$(q "select string_agg(coalesce(public.zella_sms_stop_keyword(w), '-'), ',') from unnest(array['stop', ' Stop! ', 'STOPALL', 'unsubscribe', 'cancel', 'end', 'quit', 'START', 'stop please']) w")" \
  = "STOP,STOP,STOPALL,UNSUBSCRIBE,CANCEL,END,QUIT,-,-" ] && ok "one STOP list: STOP, STOPALL, UNSUBSCRIBE, CANCEL, END, QUIT" || bad "list"
# the list is the same as today's handler's: each word opts out there, and nothing else does
x=$(q "select string_agg(w || ':' || (public.zella_handle_inbound_sms_keyword('$A', '+1555667' || lpad(i::text, 4, '0'), w) ->> 'action'), ',' order by i)
       from unnest(array['STOP', 'STOPALL', 'UNSUBSCRIBE', 'CANCEL', 'END', 'QUIT', 'STOPNOW', 'HALT']) with ordinality u(w, i)")
[ "$x" = "STOP:opted_out,STOPALL:opted_out,UNSUBSCRIBE:opted_out,CANCEL:opted_out,END:opted_out,QUIT:opted_out,STOPNOW:reply_received,HALT:reply_received" ] \
  && ok "today's handler opts out on exactly the same words" || bad "handler list: $x"

# ---- grants and row security ----
g=$(q "select string_agg(p.proname, ',' order by p.proname) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ($NEW)
       and (has_function_privilege('authenticated', p.oid, 'execute') or has_function_privilege('anon', p.oid, 'execute') or not has_function_privilege('service_role', p.oid, 'execute'))")
t=$(q "select relrowsecurity::text || has_table_privilege('authenticated', 'public.inbound_sms_routes', 'select')::text || has_table_privilege('anon', 'public.inbound_sms_routes', 'select')::text
       || has_table_privilege('service_role', 'public.inbound_sms_routes', 'select')::text || has_table_privilege('service_role', 'public.inbound_sms_routes', 'insert')::text
       from pg_class where oid = 'public.inbound_sms_routes'::regclass")
[ -z "$g" ] && [ "$t" = truefalsefalsetruefalse ] && ok "server only: functions run by service_role only; the routing table has row security, service_role reads only" || bad "grants: $g $t"

# ---- rollback ----
q "create function public.zt_calls_rule() returns jsonb language sql as \$x\$ select public.zella_shared_number_stop('+15556670199', 'STOP') \$x\$" > /dev/null
out=$(rb); [[ "$out" == *IN_USE* ]] && [ "$(newfns)" = 5 ] && ok "the rollback refuses while another function calls the rule, nothing dropped" || bad "in use: $out"
q "drop function public.zt_calls_rule()" > /dev/null
kept=$(q "select count(*) from public.contact_consents"); rows=$(q "select count(*) from public.inbound_sms_routes")
out=$(rb) || bad "rollback: $out"; out=$(rb) || bad "second rollback: $out"
[ "$(fp)" = "$before" ] && [ "$(newfns)" = 0 ] && [ "$(q "select count(*) from public.contact_consents")" = "$kept" ] && [ "$(q "select count(*) from public.inbound_sms_routes")" = "$rows" ] \
  && ok "the rollback (twice) restores production's functions exactly, keeps every opt-out and the $rows routing rows" || bad "rollback state: $(newfns)"
out=$("${P[@]}" -f "$F" 2>&1) && r3=$(route "$E0") && [ "$(fp)" = "$applied" ] && [ "$(q "select '$r3'::jsonb ->> 'repeated'")" = true ] \
  && ok "it applies again over the kept rows; an already routed event stays routed once" || bad "re-apply: $out"
q "create or replace function public.zella_shared_number_stop(p_from text, p_keyword text, p_provider_message_id text default null) returns jsonb language sql as \$x\$ select '{}'::jsonb \$x\$" > /dev/null
out=$("${P[@]}" -f "$F" 2>&1); o2=$(rb); [[ "$out" == *VERSION_MISMATCH* && "$o2" == *ROLLBACK_DRIFT* ]] && [ "$(newfns)" = 5 ] && ok "a changed function stops the file and its rollback" || bad "drift: $out $o2"
q "drop function public.zella_shared_number_stop(text, text, text)" > /dev/null; "${P[@]}" -f "$F" > /dev/null 2>&1 || bad "apply after drift"
q "delete from public.inbound_sms_routes" > /dev/null; out=$(rb) || bad "empty rollback: $out"; out=$(rb) || bad "second empty rollback: $out"
[ "$(fp)" = "$before" ] && [ -z "$(q "select to_regclass('public.inbound_sms_routes')")" ] && ok "with no routing rows the rollback removes the table too, and runs again after" || bad "empty rollback state"

echo "$fails failed"
[ "$fails" = 0 ]
