#!/usr/bin/env bash
# The CRM's Messages page (sql/zella_crm_messages.sql, 23 Dec 2026) on an ISOLATED copy of production's schema
# (tests/lib/build_live.sh), never production (QA-1). Made up people and businesses only (SEC-4). Nothing is sent: a message
# ends as a queued row. BEFORE=1 runs the same checks with a file that changes nothing.
# Checks: a viewer can write in the Inbox today, and not after; the page's channels, unread, waiting, days, search and
# paging, without calls; nothing of another business, to a member, a stranger or anon; a typed message goes once however
# often, and at the same moment, it is asked for; opt outs win; one open conversation per customer and channel; what each
# role may do; read committed only, twice, rollback exact, twice, apply again; drift refused both ways.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"; N=zella_crm_messages
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=zcrmmsg_$$; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zlive}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
T=$(mktemp -d); P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists $DB with (force)" > /dev/null 2>&1; rm -rf "$T"' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" --until "$N" > "$T/build" 2>&1 || { echo "FAIL build: $(tail -1 "$T/build")"; exit 1; }
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
is() { [ "$2" = "$3" ] && ok "$1" || bad "$1: got '${2:0:300}', expected '${3:0:200}'"; }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1"; }
code() { sed -nE 's/^(psql:[^:]*:[0-9]+: )?ERROR: +([A-Z_]+|permission denied|function [a-z_.]+).*/\2/p' | head -1; }
F="$REPO/sql/$N.sql"; RB="$REPO/sql/rollback/${N}_rollback.sql"
if [ "${BEFORE:-0}" = 1 ]; then printf 'begin;\ncommit;\n' > "$T/noop.sql"; F=$T/noop.sql; fi
A=5d700000-0000-4000-8000-0000000000a1; B=5d700000-0000-4000-8000-0000000000b1; U=5d700000-0000-4000-8000-0000000001; C=5d700000-0000-4000-8000-0000000002; V=5d700000-0000-4000-8000-0000000003
# A: 01 owner, 02 Admin, 03 manager, 04 staff, 05 viewer; B: 09 owner; 08 belongs to nobody. One conversation per line below.
q "set session_replication_role = replica;
 insert into auth.users (id, email, email_confirmed_at) select ('$U' || lpad(n::text, 2, '0'))::uuid, 'person' || n || '@crmmsg.test', now() from generate_series(1, 9) n;
 insert into public.profiles (id) select id from auth.users where email like '%@crmmsg.test' on conflict do nothing;
 insert into public.businesses (id, name, timezone, is_active, onboarding_status, industry_id) select v.id::uuid, v.n, 'UTC', true, 'active', (select industry_id from public.industry_modules where slug = 'calls' and is_active limit 1) from (values ('$A', 'Maple Test Salon'), ('$B', 'Birch Test Salon')) v(id, n);
 insert into public.business_members (business_id, user_id, role, status) values ('$A','${U}01','owner','active'), ('$A','${U}02','admin','active'), ('$A','${U}03','manager','active'),
   ('$A','${U}04','staff','active'), ('$A','${U}05','viewer','active'), ('$B','${U}09','owner','active');
 insert into public.customers (id, business_id, first_name, last_name, company_name, phone, email, do_not_sms) values
   ('${C}01','$A','Ana','Example',null,'+15555550101','ana@crmmsg.test',false), ('${C}02','$A','Ben','100%_Example',null,'+15555550102','ben@crmmsg.test',false),
   ('${C}03','$A','Cara','Example','Cara Flowers','+15555550103','cara@crmmsg.test',true), ('${C}04','$A','Dan','Example',null,'+15555550104',null,false), ('${C}09','$B','Ana','Other',null,'+15555550109','other@crmmsg.test',false);
 insert into public.conversations (id, business_id, customer_id, channel, status, subject, ai_handled, last_message_at, last_inbound_at, last_read_at, handover_at) values
   ('${V}01','$A','${C}01','sms','open',null,true,'2026-12-20 10:00Z','2026-12-20 10:00Z',null,null),
   ('${V}02','$A','${C}02','email','open','Gift card question',false,'2026-12-19 10:00Z','2026-12-19 10:00Z','2026-12-19 11:00Z','2026-12-19 10:00Z'),
   ('${V}03','$A','${C}03','sms','closed',null,false,'2026-12-18 10:00Z','2026-12-18 10:00Z','2026-12-18 11:00Z','2026-12-18 10:00Z'),
   ('${V}04','$A','${C}04','instagram','open',null,true,'2026-12-17 10:00Z','2026-12-17 10:00Z',null,null),
   ('${V}05','$A','${C}01','call','open',null,false,'2026-12-21 10:00Z',null,null,'2026-12-21 10:00Z'),
   ('${V}06','$A','${C}01','sms','open',null,false,'2026-12-21 11:00Z',null,null,'2026-12-21 11:00Z'),
   ('${V}09','$B','${C}09','sms','open','Gift card question',true,'2026-12-21 10:00Z','2026-12-21 10:00Z',null,null);
 insert into public.calls (id, business_id, customer_id, conversation_id, status, direction, created_at) values ('5d700000-0000-4000-8000-0000000004a1','$A','${C}01','${V}06','completed','inbound','2026-12-21 11:00Z');
 insert into public.business_modules (business_id, module_id, enabled) select '$A', id, true from public.industry_modules where slug = 'calls' and industry_id = (select industry_id from public.businesses where id = '$A') on conflict do nothing" > /dev/null || { echo "FAIL fixtures"; exit 1; }

jwt() { echo "{\"sub\":\"$U$1\",\"role\":\"authenticated\",\"aal\":\"aal2\"}"; }
as() { "${P[@]}" -c "set client_min_messages = warning" -c begin -c "select set_config('request.jwt.claims', '$(jwt "$1")', true)" -c "set local role ${ROLE:-authenticated}" -c "$2" ${3:+-c "$3"} -c "${END:-commit}" 2>&1 | grep -v '^{"sub"'; }
page() { as "$1" "select string_agg(right(r ->> 'id', 1), '' order by n) from public.zella_messages_page('${3:-$A}'${2:+, $2}) p, jsonb_array_elements(p -> 'rows') with ordinality x(r, n)"; }
send() { as "$1" "select public.zella_message_send('${3:-$A}', '$2', $4) ->> 'result'"; }
said() { local o; o=$(cat); [[ "$o" == *ERROR* ]] && code <<< "$o" || echo "$o"; }
req() { cat /proc/sys/kernel/random/uuid; }
texts() { q "select count(*) from public.sms_messages where business_id = '$A' and direction = 'outbound' $1"; }
waiting() { local i; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and wait_event_type = 'Lock'")" != 0 ] && { echo yes; return; }; sleep 0.05; done; echo no; }
SNAP="select md5(string_agg(x, E'\n' order by x)) from (
 select 'f ' || p.oid::regprocedure || ' ' || md5(pg_get_functiondef(p.oid)) || coalesce(p.proacl::text, '') || coalesce(obj_description(p.oid), '') x from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind in ('f', 'p')
 union all select 'c ' || conrelid::regclass || conname || pg_get_constraintdef(oid) from pg_constraint where connamespace = 'public'::regnamespace
 union all select 'i ' || indexrelid::regclass || pg_get_indexdef(indexrelid) from pg_index join pg_class k on k.oid = indexrelid where k.relnamespace = 'public'::regnamespace
 union all select 'a ' || migration || signature || definition_md5 from public.zella_function_archive) t"
S0=$(q "$SNAP")

is "the gap: today a viewer can write a note, and hand a conversation over" "$(END=rollback as 05 "select public.zella_inbox_add_note('${V}01', 'hi') is not null" "select public.zella_inbox_handover('${V}01', false) is not null" | said)" $'t\nt'
is "refuses repeatable read" "$(PGOPTIONS="-c default_transaction_isolation=repeatable\\ read" "${P[@]}" -f "$F" 2>&1 | code)" ISOLATION_REQUIRED
"${P[@]}" -f "$F" > "$T/apply" 2>&1 && ok "applies" || bad "applies: $(tail -1 "$T/apply")"
S1=$(q "$SNAP"); "${P[@]}" -f "$F" > "$T/apply" 2>&1; is "applies again, changing nothing" "$(q "$SNAP")" "$S1"

# 1. who may write
for x in "zella_inbox_add_note('${V}01', 'hi')" "zella_inbox_handover('${V}01', false)" "zella_inbox_mark_read('${V}01', true)" "zella_inbox_update('${V}01', null, 'high', null, false)" "zella_inbox_reply('${V}01', 'hi', null)"; do
  is "a viewer can't: ${x%%(*}" "$(END=rollback as 05 "select public.$x is not null" | said)" NOT_ALLOWED
  is "staff can: ${x%%(*}" "$(END=rollback as 04 "select public.$x is not null" | said)" t; done
is "someone of another business can't" "$(as 09 "select public.zella_inbox_add_note('${V}01', 'hi')" | said)" NOT_ALLOWED
is "the server's own key is refused, as before" "$("${P[@]}" -c "set role service_role" -c "select public.zella_inbox_add_note('${V}01', 'hi')" 2>&1 | code)" NOT_ALLOWED

# 2. the page
is "newest first, without calls; a text conversation that had a call stays" "$(page 04)" 61234
is "texts, emails, everything else" "$(page 04 "'sms'") $(page 04 "'email'") $(page 04 "'social'")" "613 2 4"
is "unread, and waiting for a person (never a closed one)" "$(page 04 "'all', 'unread'") $(page 04 "'all', 'human'")" "14 62"
is "the days shown: from is kept, to is not" "$(page 04 "'all', 'all', null, '2026-12-18 10:00Z', '2026-12-20 10:00Z'")" 23
is "a name, a company, a subject" "$(page 04 "'all','all','ana ex'") $(page 04 "'all','all','flowers'") $(page 04 "'all','all','gift'")" "61 3 2"
is "a percent sign or underscore is a letter, not a pattern" "$(page 04 "'all','all','100%_'") $(page 04 "'all','all','%'") $(page 04 "'all','all','n_e'")|" "2 2 |"
is "a phone number however it is written; three digits aren't one" "$(page 04 "'all','all','(555) 555-0104'") $(page 04 "'all','all','010'")|" "4 |"
is "how many wait and are unread, whatever is filtered" "$(as 04 "select (p ->> 'waiting') || (p ->> 'unread') || (p ->> 'has_social') || (p ->> 'total') from public.zella_messages_page('$A', 'email') p")" '{"all": 2, "sms": 1, "email": 1, "social": 0}2true1'
# the menu's read (web/src/home/homeReads.js messagesWaiting), as the member: the same number, though a call waits too
is "the menu's count is what waits inside" "$(as 04 "select count(*) from public.conversations where business_id = '$A' and not ai_handled and handover_at is not null and status <> 'closed' and channel <> 'call'")" "$(as 04 "select p #>> '{waiting,all}' from public.zella_messages_page('$A') p")"
is "a viewer reads the page" "$(page 05)" 61234
is "two a page: every one once, in order" "$(as 04 "with recursive t(p, n) as (select public.zella_messages_page('$A', p_limit => 1), 1 union all select public.zella_messages_page('$A', p_limit => 1, p_after => p -> 'next'), n + 1 from t where p -> 'next' <> 'null') select string_agg(right(p #>> '{rows,0,id}', 1), '' order by n) from t")" 61234
is "another business's owner is refused, and sees only their own" "$(page 09 | said) $(page 09 '' "$B")" "NOT_A_MEMBER 9"
is "someone who belongs to nobody is refused" "$(page 08 | said)" NOT_A_MEMBER
is "anon can't run either" "$(ROLE=anon as 04 "select public.zella_messages_page('$A')" | said) $(ROLE=anon as 04 "select public.zella_message_send('$A', gen_random_uuid(), 'hi', '${V}01')" | said)" "permission denied permission denied"
is "unknown filters and cursors are refused" "$(page 04 "'fax'" | said) $(page 04 "'all','late'" | said) $(page 04 "p_after => '{\"t\": 1}'" | said)" "BAD_FILTER BAD_FILTER BAD_CURSOR"

# 3. a typed message
R=$(req); is "a reply is queued" "$(send 04 "$R" "$A" "'See you then', '${V}01'" | said)" queued
is "the same one again is the first one" "$(send 04 "$R" "$A" "'See you then', '${V}01'" | said) $(texts "and conversation_id = '${V}01'")" "already 1"
is "the conversation is the team's now, assigned to who wrote" "$(q "select ai_handled, assigned_to = '${U}04', handover_at is not null from public.conversations where id = '${V}01'")" "f|t|t"
is "the text and the thread's message share their moment, so the thread can say what became of it" "$(q "select count(*) from public.sms_messages s join public.conversation_messages m on m.conversation_id = s.conversation_id and m.created_at = s.created_at and m.content = s.message_body where s.conversation_id = '${V}01'")" 1
R=$(req); (HOLD=1 as 04 "select public.zella_message_send('$A', '$R', 'At once', '${V}01') ->> 'result'" "select pg_sleep(1.5)" > "$T/1") & h=$!
for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and wait_event = 'PgSleep'")" != 0 ] && break; sleep 0.05; done
(send 04 "$R" "$A" "'At once', '${V}01'" > "$T/2") & g=$!; w=$(waiting); wait $h $g
is "asked twice at the same moment: the second waits and finds the first" "$w $(head -1 "$T/1") $(cat "$T/2") $(texts "and message_body like 'At once%'")" "yes queued already 1"
is "one person's id is not another's answer" "$(send 03 "$R" "$A" "'Mine', '${V}01'" | said)" queued
is "a new text to someone with an open conversation joins it" "$(send 04 "$(req)" "$A" "'Hello again', null, '${C}01', 'sms'" | said) $(q "select count(*) from public.conversations where customer_id = '${C}01' and channel = 'sms'")" "queued 2"
is "a new text to someone without one opens it, ours to answer" "$(send 04 "$(req)" "$A" "'Hello Dan', null, '${C}04', 'sms'" | said) $(q "select ai_handled, status, assigned_to = '${U}04' from public.conversations where customer_id = '${C}04' and channel = 'sms'")" "queued f|open|t"
is "a new email keeps its subject" "$(send 04 "$(req)" "$A" "'Your quote is ready', null, '${C}01', 'email', 'Your quote'" | said) $(q "select c.subject || '/' || e.subject || '/' || e.status from public.conversations c join public.email_messages e on e.conversation_id = c.id where c.customer_id = '${C}01' and c.channel = 'email'")" "queued Your quote/Your quote/queued"
n=$(texts "")
is "no texts means no texts" "$(send 04 "$(req)" "$A" "'Hi', '${V}03'" | said) $(send 04 "$(req)" "$A" "'Hi', null, '${C}03', 'sms'" | said)" "OPTED_OUT OPTED_OUT"
q "insert into public.contact_consents (business_id, customer_id, phone_digits, channel, purpose, status, source) values ('$A','${C}04', public.zella_digits('+15555550104'), 'sms', 'transactional', 'opted_out', 'verbal_call')" > /dev/null || bad "consent fixture"
is "nor for an opt out kept only in the consent record" "$(send 04 "$(req)" "$A" "'Hi', null, '${C}04', 'sms'" | said)" OPTED_OUT
is "no email address, no email" "$(send 04 "$(req)" "$A" "'Hi', null, '${C}04', 'email'" | said)" NO_RECIPIENT
is "not by Instagram, or by call" "$(send 04 "$(req)" "$A" "'Hi', '${V}04'" | said) $(send 04 "$(req)" "$A" "'Hi', null, '${C}01', 'call'" | said)" "CHANNEL_NOT_SUPPORTED CHANNEL_NOT_SUPPORTED"
is "nothing to say, no id, or no one named" "$(send 04 "$(req)" "$A" "'  ', '${V}01'" | said) $(as 04 "select public.zella_message_send('$A', null, 'Hi', '${V}01')" | said) $(send 04 "$(req)" "$A" "'Hi'" | said) $(send 04 "$(req)" "$A" "'Hi', '${V}01', '${C}01', 'sms'" | said)" "MESSAGE_REQUIRED REQUEST_ID_REQUIRED ONE_RECIPIENT ONE_RECIPIENT"
is "a viewer, or another business's owner, can't send" "$(send 05 "$(req)" "$A" "'Hi', '${V}01'" | said) $(send 09 "$(req)" "$A" "'Hi', '${V}01'" | said)" "NOT_ALLOWED NOT_ALLOWED"
is "nor reach another business's conversation or customer through their own" "$(send 09 "$(req)" "$B" "'Hi', '${V}01'" | said) $(send 09 "$(req)" "$B" "'Hi', null, '${C}01', 'sms'" | said)" "NOT_ALLOWED NO_RECIPIENT"
is "none of the refused ones left a text or an empty conversation" "$(texts "") $(q "select count(*) from public.conversations c where business_id = '$A' and created_at > now() - interval '1 hour' and last_message_at is null")" "$n 0"

# 4. rollback
[ "${BEFORE:-0}" = 1 ] || {
  D=$(q "select pg_get_functiondef('public.zella_messages_page(uuid,text,text,text,timestamptz,timestamptz,integer,jsonb)'::regprocedure)")
  q "${D/100), 1), 100)/100), 1), 99)}" > /dev/null; q "$(sed 's/, 50), 1), 100)/, 50), 1), 90)/' <<< "$D")" > /dev/null
  is "a changed function stops the file and the rollback" "$("${P[@]}" -f "$F" 2>&1 | code) $("${P[@]}" -f "$RB" 2>&1 | code)" "VERSION_MISMATCH ROLLBACK_DRIFT"
  q "$D" > /dev/null
  "${P[@]}" -f "$RB" > "$T/rb" 2>&1 || bad "rollback: $(tail -1 "$T/rb")"; is "the rollback is exact" "$(q "$SNAP")" "$S0"
  "${P[@]}" -f "$RB" > /dev/null 2>&1; is "and again" "$(q "$SNAP")" "$S0"
  "${P[@]}" -f "$F" > /dev/null 2>&1; is "and it applies again" "$(q "$SNAP")" "$S1"; }
echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
