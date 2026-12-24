#!/usr/bin/env bash
# sql/zella_message_suggestions.sql: every text in its conversation, and suggested replies a person sends (D-369). On an ISOLATED
# copy of production, never production (QA-1). No AI, provider or worker is called; the switches are on only in this copy.
#   BEFORE=1   the checks without the file: they must fail
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"; N=zella_message_suggestions
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZTEST_DB:-zsuggest_$$}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zsuggest_tpl_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" && zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$ZPG_TEMPLATE" template || exit 1
ADM=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1); P=("${ADM[@]}" -d "$DB")
trap '"${ADM[@]}" -d postgres -c "drop database if exists $DB with (force)" > /dev/null 2>&1; [ "$ZPG_TEMPLATE" != "zsuggest_tpl_$$" ] || "${ADM[@]}" -d postgres -c "drop database if exists $ZPG_TEMPLATE" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" $(grep -qE "^$N( |$)" "$REPO/sql/MANIFEST" && echo "--until $N") > /dev/null || { echo "FAIL build"; exit 1; }
F="${ZTEST_SQL:-$REPO/sql/$N.sql}"; R="$REPO/sql/rollback/${N}_rollback.sql"; fails=0; passes=0
# the file this one follows, until it is applied to production itself
grep -qE "^zella_crm_messages( |$)" "$REPO/sql/MANIFEST" || "${P[@]}" -f "$REPO/sql/zella_crm_messages.sql" > /dev/null || { echo "FAIL zella_crm_messages"; exit 1; }
. "$REPO/tests/lib/now_helpers.sh"; zella_launch_industries
is() { if [ "$2" = "$3" ]; then echo "PASS $1"; passes=$((passes + 1)); else echo "FAIL $1: got '$2', expected '$3'"; fails=$((fails + 1)); fi; }
clean() { sed -E 's/^(psql:[^:]*:[0-9]+: )?ERROR: +([A-Za-z_]+).*/\2/' | grep -vE '^(DETAIL|HINT|CONTEXT|LINE|PL/|NOTICE|WARNING|SQL|PERFORM|ROLLBACK$|SET$|BEGIN$| *\^)' | grep -v '^$' | tail -1; }
q() { "${P[@]}" -c "$1" 2>&1 | clean; }
# as <user> <sql>: that signed in person, two step sign in done; kept unless KEEP=0
as() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated', 'aal', 'aal2')::text, true); set local role authenticated; $2; $([ "${KEEP:-1}" = 1 ] && echo commit || echo rollback);" 2>&1 | clean; }
SNAP() { "${P[@]}" -f "$REPO/tests/release_rehearsal/schema.sql" | md5sum | cut -c1-32; }

if [ "${BEFORE:-}" != 1 ]; then
  before=$(SNAP)
  is "refuses repeatable read" "$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -f "$F" 2>&1 | clean)" ISOLATION_REQUIRED
  "${P[@]}" -f "$F" > /dev/null || { echo "FAIL apply"; exit 1; }; one=$(SNAP)
  "${P[@]}" -f "$F" > /dev/null; is "applies twice, the same" "$(SNAP)" "$one"
  "${P[@]}" -c "alter function public.zella_text_suggestion_claim(integer) cost 7" > /dev/null
  is "a changed copy stops the file" "$("${P[@]}" -f "$F" 2>&1 | clean)" VERSION_MISMATCH
  is "and stops the rollback" "$("${P[@]}" -f "$R" 2>&1 | clean)" ROLLBACK_DRIFT
  "${P[@]}" -c "alter function public.zella_text_suggestion_claim(integer) cost 100" > /dev/null
  "${P[@]}" -f "$R" > /dev/null && "${P[@]}" -f "$R" > /dev/null; is "the rollback, twice, gives everything before back exactly" "$(SNAP)" "$before"
  "${P[@]}" -f "$F" > /dev/null; is "and the file applies again" "$(SNAP)" "$one"
  is "the switch is off, in the switch list, and its worker's trigger and job are off" "false 1 D 0" "$(q "select (select value::text from public.platform_settings where key = 'text_suggestions_live') || ' ' || (select count(*) from public.live_switch_catalog where key = 'text_suggestions_live') || ' ' || (select tgenabled::text from pg_trigger where tgname = 'zella_kick_text_suggestions') || ' ' || (select count(*) from cron.job where jobname = 'zella_text_suggestions' and active)")"
  is "one person can't switch it on alone" "$(q "set role service_role; update public.platform_settings set value = 'true' where key = 'text_suggestions_live'")" SECOND_PERSON_REQUIRED
fi

# ---- made up people and businesses ----
AO=a7000000-0000-0000-0000-000000000003; AS=a7000000-0000-0000-0000-000000000004; AV=a7000000-0000-0000-0000-000000000006; BO=a7000000-0000-0000-0000-000000000005
A=b7000000-0000-0000-0000-00000000000a; B=b7000000-0000-0000-0000-00000000000b; R1=b7000000-0000-0000-0000-00000000000f; S1=b7000000-0000-0000-0000-000000000011
"${P[@]}" -c "insert into auth.users (id, email, invited_at) values ('$AO', 'o@a.test', now()), ('$AS', 's@a.test', now()), ('$AV', 'v@a.test', now()), ('$BO', 'o@b.test', now());
  insert into public.industries (id, name, slug, is_active, regulated, sensitive, launch_state) values ('c7000000-0000-0000-0000-000000000001', 'Test Salons', 'zt-salons', true, false, false, 'launched'),
    ('c7000000-0000-0000-0000-000000000002', 'Test Dental', 'zt-dental', true, true, true, 'launched');
  insert into public.businesses (id, name, timezone, industry_id) values ('$A', 'A Test Salon', 'America/New_York', 'c7000000-0000-0000-0000-000000000001'),
    ('$B', 'B Test Salon', 'America/New_York', 'c7000000-0000-0000-0000-000000000001'), ('$R1', 'R Test Dental', 'America/New_York', 'c7000000-0000-0000-0000-000000000002'),
    ('$S1', 'S Test AI Salon', 'America/New_York', 'c7000000-0000-0000-0000-000000000001');
  with a as (insert into public.ai_agents (business_id, name, is_default, agent_type) select id, 'Receptionist', true, 'receptionist' from public.businesses where id in ('$A', '$B', '$R1', '$S1') returning id, business_id)
  insert into public.ai_agent_configs (agent_id, business_id, escalation_rules) select id, business_id, '{\"fallback_number\": \"+12125550111\"}'::jsonb from a;
  update public.businesses set onboarding_status = 'active' where id in ('$A', '$B', '$R1', '$S1');   -- live, as a real one: with its fallback number
  insert into public.profiles (id) values ('$AO'), ('$AS'), ('$AV'), ('$BO') on conflict do nothing;
  insert into public.business_members (business_id, user_id, role, status) values ('$A', '$AO', 'owner', 'active'), ('$A', '$AS', 'staff', 'active'), ('$A', '$AV', 'viewer', 'active'), ('$B', '$BO', 'owner', 'active');
  insert into public.customers (business_id, first_name, phone) values ('$A', 'Ana', '+15555550120'), ('$A', 'Ben', '+15555550121'), ('$A', 'Cara', '+15555550122'), ('$A', 'Dan', '+15555550123'), ('$A', 'Eve', '+15555550124'),
    ('$B', 'Bea', '+15555550120'), ('$R1', 'Ria', '+15555550130'), ('$S1', 'Sam', '+15555550140'), ('$S1', 'Sue', '+15555550141')" > /dev/null || { echo "FAIL setup"; exit 1; }
IN() { q "select public.zella_handle_inbound_sms_keyword('$1', '$2', '$3') ->> 'action'"; }
CONV() { q "select id from public.conversations where business_id = '$1' and customer_id = (select id from public.customers where business_id = '$1' and phone = '$2') order by created_at desc limit 1"; }
JOB() { q "select coalesce((select status || coalesce(' ' || reason, '') from public.text_suggestion_jobs where conversation_id = '$1' order by created_at desc limit 1), 'none')"; }
DRAFT() { q "select coalesce((select status from public.message_drafts where conversation_id = '$1' order by created_at desc limit 1), 'none')"; }
claim() { "${P[@]}" -c "select e ->> 'itemId' || ' ' || (e ->> 'claimToken') from jsonb_array_elements(public.zella_text_suggestion_claim(${1:-1}) -> 'items') e"; }
report() { q "select public.zella_text_suggestion_report('$1', '$2', '$3'::jsonb)::text"; }
suggest() { local it; read -r it tok <<< "$(claim)"; report "$it" "$tok" "{\"kind\": \"suggestion\", \"text\": \"$1\"}"; }   # the newest waiting text gets this suggestion
ID() { q "select id from public.message_drafts where conversation_id = '$1' order by created_at desc limit 1"; }

# ---- every text in its conversation (the switch still off) ----
IN $A +15555550120 "Are you open Sunday?" > /dev/null; CA=$(CONV $A +15555550120)
is "without AI texting, a text is in a text conversation the team owns, on To do" "$(q "select channel || ' ' || ai_handled || ' ' || waiting || ' ' || (select string_agg(content, '|') from public.conversation_messages m where m.conversation_id = c.id and sender_type = 'customer') || ' ' || (select count(*) from public.sms_messages s where s.conversation_id = c.id) from public.conversations c where id = '$CA'")" "sms false true Are you open Sunday? 1"
[ "${BEFORE:-}" != 1 ] || { echo "$passes passed, $fails failed"; [ $fails = 0 ]; exit; }
is "with suggestions switched off, none is asked for" "$(JOB $CA)" none
IN $A +15555550120 "Hello?" > /dev/null; is "the next text joins it" "$(q "select count(*) || ' ' || (select count(*) from public.conversation_messages where conversation_id = '$CA') from public.conversations where business_id = '$A'")" "1 2"
IN $A +15555550199 "Do you do bridal hair?" > /dev/null
is "a number nobody knows becomes a new lead, with its conversation" "$(q "select c.source || ' ' || c.lead_stage || ' ' || v.waiting from public.customers c join public.conversations v on v.customer_id = c.id where c.business_id = '$A' and c.phone = '+15555550199'")" "text_message new true"
q "insert into public.spam_list_entries (business_id, list, channel, value_type, value) values ('$A', 'block', 'all', 'phone', public.zella_digits('+15555550198'))" > /dev/null
IN $A +15555550198 "Win a prize" > /dev/null
is "a blocked number never becomes a lead; its text is kept" "$(q "select (select count(*) from public.customers where phone = '+15555550198') || ' ' || (select count(*) from public.sms_messages where from_number = '+15555550198')")" "0 1"
for w in STOP START HELP; do IN $A +15555550124 $w > /dev/null; done
is "STOP, START and HELP make no conversation" "$(q "select count(*) from public.conversations where customer_id = (select id from public.customers where phone = '+15555550124')")" 0
is "and STOP then START are both recorded" "$(q "select string_agg(distinct status, ' ' order by status) from public.contact_consents where phone_digits = public.zella_digits('+15555550124')")" "opted_in opted_out"
IN $B +15555550120 "Same number, other business" > /dev/null
is "the same number at another business is that business's own conversation" "$(q "select count(*) || ' ' || count(distinct business_id) from public.conversations where customer_id in (select id from public.customers where phone = '+15555550120')")" "2 2"
for i in 1 2 3; do "${P[@]}" -c "select public.zella_handle_inbound_sms_keyword('$A', '+15555550197', 'text $i'), pg_sleep(0.3)" > /dev/null 2>&1 & done; wait
is "three texts at once from one new number: one lead, one conversation, nothing lost" "$(q "select (select count(*) from public.customers where phone = '+15555550197') || ' ' || (select count(*) from public.conversations v join public.customers c on c.id = v.customer_id where c.phone = '+15555550197') || ' ' || (select count(*) from public.conversation_messages m join public.conversations v on v.id = m.conversation_id join public.customers c on c.id = v.customer_id where c.phone = '+15555550197')")" "1 1 3"
"${P[@]}" -c "create function public.zt_break() returns trigger language plpgsql as 'begin raise exception ''broken''; end'; create trigger zt_break before insert on public.conversation_messages for each row execute function public.zt_break()" > /dev/null
IN $A +15555550120 "Kept anyway" > /dev/null
is "a failure never loses the text, and Zella Voice is told" "$(q "select (select count(*) from public.sms_messages where message_body = 'Kept anyway') || ' ' || (select count(*) from public.platform_alerts where kind = 'ai_text_enqueue_failed')")" "1 1"
"${P[@]}" -c "drop trigger zt_break on public.conversation_messages; drop function public.zt_break()" > /dev/null

# ---- a suggestion ----
"${P[@]}" -c "set session_replication_role = replica; update public.platform_settings set value = 'true' where key = 'text_suggestions_live'; update public.platform_settings set value = '\"test-model\"' where key = 'voice_llm_model'; insert into public.platform_settings (key, value) values ('voice_llm_model', '\"test-model\"') on conflict do nothing" > /dev/null
IN $A +15555550121 "Can I come in on Friday?" > /dev/null; CB=$(CONV $A +15555550121)
is "with the switch on, one is asked for" "$(JOB $CB)" pending
is "nothing is sent by asking" "$(q "select count(*) from public.sms_messages where direction = 'outbound'")" 0
is "signed in people can't claim or read the queue" "$(as $AO "select public.zella_text_suggestion_claim(1)") $(as $AO "select count(*) from public.text_suggestion_jobs")" "permission permission"
got=$("${P[@]}" -c "begin; select (e ->> 'careful') || ' ' || (e ->> 'customerFirstName') || ' ' || (e ->> 'inboundText') || ' ' || jsonb_array_length(e -> 'recent') || ' ' || (e ->> 'model') || ' ' || (e -> 'business' ? 'tools') || ' ' || (e ? 'knowledge') from jsonb_array_elements(public.zella_text_suggestion_claim(5) -> 'items') e; rollback")
is "the worker gets the message, the facts and no tools" "$got" "false Ben Can I come in on Friday? 1 test-model false true"
is "the suggestion is saved" "$(suggest "Hi Ben, yes. What time on Friday suits you?")" '{"result": "suggested"}'
is "it waits, tied to its conversation and text, and nothing was sent" "$(q "select d.status || ' ' || (d.conversation_id = '$CB') || ' ' || (s.message_body) || ' ' || (select count(*) from public.sms_messages where direction = 'outbound') from public.message_drafts d join public.sms_messages s on s.id = d.inbound_sms_id where d.conversation_id = '$CB'")" "pending true Can I come in on Friday? 0"
is "counted once for our cost, never charged" "$(q "select count(*) || ' ' || sum(quantity)::integer || ' ' || (select count(*) from public.usage_charges) from public.usage_records where usage_type = 'ai_text_suggestion'")" "1 1 0"
is "the team's list names its conversation" "$(KEEP=0 as $AS "select (e ->> 'kind') || ' ' || (e ->> 'conversation_id' = '$CB') || ' ' || (select string_agg(k, ',' order by k) from jsonb_object_keys(e) k) from jsonb_array_elements(public.zella_list_drafts('$A')) e")" "reply true body,conversation_id,created_at,customer,customer_id,id,kind,reason"
D=$(ID $CB)
is "a viewer can neither read nor decide" "$(as $AV "select public.zella_list_drafts('$A')") $(as $AV "select public.zella_decide_draft('$D', true)")" "NOT_ALLOWED NOT_ALLOWED"
is "nor can another business" "$(as $BO "select public.zella_list_drafts('$A')") $(as $BO "select public.zella_decide_draft('$D', true)") $(KEEP=0 as $BO "select jsonb_array_length(public.zella_list_drafts('$B'))")" "NOT_ALLOWED NOT_ALLOWED 0"
is "a price is refused, and it still waits" "$(as $AS "select public.zella_decide_draft('$D', true, 'It is \$40')") $(DRAFT $CB)" "NO_MARKETING_OR_PRICES pending"
# two people press Send at the same moment
for u in $AO $AS; do as $u "select public.zella_decide_draft('$D', true, 'Hi Ben, 3 PM on Friday?')" > "/tmp/$DB.$u" & done; wait
is "two people press Send: one sends, the other is told" "$(sort "/tmp/$DB.$AO" "/tmp/$DB.$AS" | tr '\n' ' ')" "ALREADY_DECIDED queued "; rm -f "/tmp/$DB.$AO" "/tmp/$DB.$AS"
is "it is one text and one message by a person, and off To do" "$(q "select (select count(*) from public.sms_messages where conversation_id = '$CB' and direction = 'outbound' and message_body like 'Hi Ben, 3 PM on Friday?%') || ' ' || (select count(*) from public.conversation_messages where conversation_id = '$CB' and sender_type = 'agent' and metadata ->> 'request_id' = '$D') || ' ' || waiting || ' ' || (last_team_at is not null) from public.conversations where id = '$CB'") $(DRAFT $CB)" "1 1 false true sent"
is "sending again after a lost answer sends nothing more" "$(as $AO "select public.zella_decide_draft('$D', true)") $(q "select count(*) from public.sms_messages where conversation_id = '$CB' and direction = 'outbound'")" "ALREADY_DECIDED 1"

# the customer writes, the team types and somebody presses Send, all at once, several times: nobody waits for each other in a circle
for i in 1 2 3 4; do IN $A +15555550121 "Round $i" > /dev/null; suggest "Answer $i" > /dev/null; X=$(ID $CB); before=$(q "select count(*) from public.sms_messages where conversation_id = '$CB' and direction = 'outbound'")
  as $AS "select public.zella_decide_draft('$X', true)" >> "/tmp/$DB.r" & as $AO "select public.zella_inbox_reply('$CB', 'Typed $i')" >> "/tmp/$DB.r" & IN $A +15555550121 "Meanwhile $i" >> "/tmp/$DB.r" & wait
  read -r st n <<< "$(q "select d.status || ' ' || (select count(*) - $before from public.sms_messages where conversation_id = '$CB' and direction = 'outbound') from public.message_drafts d where id = '$X'")"
  [ "$st $n" = "sent 2" ] || [ "$st $n" = "superseded 1" ] || echo "round $i: $st $n" >> "/tmp/$DB.r"; done
is "a text, a typed reply and Send together: no deadlock, and each suggestion sent once or not at all" "$(grep -vE '^(queued|ALREADY_DECIDED|reply_received)$' "/tmp/$DB.r" | tr '\n' ' ')" ""; rm -f "/tmp/$DB.r"; claim 9 > /dev/null

# ---- what ends one ----
IN $A +15555550122 "Where do I park?" > /dev/null; CC=$(CONV $A +15555550122); suggest "Parking is behind the building." > /dev/null
IN $A +15555550122 "And are you open now?" > /dev/null; is "a newer message ends it and asks again" "$(DRAFT $CC) $(JOB $CC) $(KEEP=0 as $AS "select jsonb_array_length(public.zella_list_drafts('$A'))")" "superseded pending 0"
is "Send on the ended one is refused" "$(as $AS "select public.zella_decide_draft((select id from public.message_drafts where conversation_id = '$CC'), true)")" ALREADY_DECIDED
read -r it tok <<< "$(claim)"; IN $A +15555550122 "Never mind, found it" > /dev/null
is "the customer writes while the AI works: that answer isn't kept, but its cost is" "$(report $it $tok '{"kind": "suggestion", "text": "We are open."}') $(q "select count(*) from public.message_drafts where conversation_id = '$CC' and status = 'pending'") $(q "select count(*) from public.usage_records where source_id = '$it'")" '{"result": "superseded"} 0 1'
read -r it tok <<< "$(claim)"; as $AO "select public.zella_inbox_reply('$CC', 'See you soon')" > /dev/null
is "the team replies while the AI works: nothing is suggested" "$(report $it $tok '{"kind": "suggestion", "text": "Great."}') $(DRAFT $CC)" '{"result": "superseded"} superseded'
IN $A +15555550122 "One more thing" > /dev/null; suggest "Of course, what is it?" > /dev/null; is "one waits again" "$(DRAFT $CC)" pending
as $AO "select public.zella_inbox_reply('$CC', 'Yes?')" > /dev/null; is "a typed reply ends it" "$(DRAFT $CC)" superseded
IN $A +15555550122 "Can I bring a friend?" > /dev/null; suggest "Yes, of course." > /dev/null; as $AO "select public.zella_inbox_update('$CC', null, null, 'closed')" > /dev/null; is "closing ends it" "$(DRAFT $CC)" superseded
IN $A +15555550122 "Hi again" > /dev/null; CC=$(CONV $A +15555550122); suggest "Hello Cara." > /dev/null; as $AO "select public.zella_conversation_mark_spam('$CC', true)" > /dev/null; is "spam ends it" "$(DRAFT $CC)" superseded
IN $A +15555550122 "Spam again" > /dev/null; is "a spam sender's next text joins the same conversation, with no suggestion and off To do" "$(CONV $A +15555550122) $(q "select waiting || ' ' || (select count(*) from public.text_suggestion_jobs j where j.conversation_id = c.id and status = 'pending') from public.conversations c where id = '$CC'")" "$CC false 0"
as $AO "select public.zella_conversation_mark_spam('$CC', false)" > /dev/null; is "not spam after all: one is asked for" "$(JOB $CC)" pending; claim 9 > /dev/null
IN $A +15555550123 "Do you have Saturday?" > /dev/null; CD=$(CONV $A +15555550123); suggest "Yes, what time?" > /dev/null; IN $A +15555550123 "STOP" > /dev/null
is "an opt out ends it, and Send is refused" "$(DRAFT $CD) $(as $AS "select public.zella_decide_draft((select id from public.message_drafts where conversation_id = '$CD'), true)")" "superseded ALREADY_DECIDED"
IN $A +15555550120 "Any news?" > /dev/null; is "Ana's text is asked for" "$(JOB $CA) $(q "select coalesce(spam, 'fine') || ' ' || waiting from public.conversations where id = '$CA'")" "pending fine true"; suggest "Checking now." > /dev/null; q "update public.customers set do_not_sms = true where business_id = '$A' and phone = '+15555550120'" > /dev/null
is "texts switched off on the customer: not offered, and refused" "$(KEEP=0 as $AS "select jsonb_array_length(public.zella_list_drafts('$A'))") $(as $AS "select public.zella_decide_draft('$(ID $CA)', true)")" "0 CANNOT_REACH"
q "update public.customers set do_not_sms = false where business_id = '$A' and phone = '+15555550120'" > /dev/null
is "dismissed: nothing is sent" "$(as $AS "select public.zella_decide_draft('$(ID $CA)', false)") $(DRAFT $CA) $(q "select count(*) from public.sms_messages where conversation_id = '$CA' and direction = 'outbound'")" "dismissed dismissed 0"

# ---- a number nobody knows that looks like spam: to check, never a lead ----
JUNK="You won a free gift card! Claim now https://bit.ly/a https://b.example https://c.example"
CV() { q "select c.id from public.conversations c join public.sms_messages m on m.conversation_id = c.id where c.business_id = '${2:-$A}' and m.from_number = '$1' order by c.created_at limit 1"; }
LEADS() { q "select count(*) from public.customers where business_id = '${2:-$A}' and phone = '$1'"; }
IN $A +15555550160 "$JUNK" > /dev/null; J=$(CV +15555550160)
is "our check flags it: a conversation to check, without a customer, off To do, and no lead" "$(LEADS +15555550160) $(q "select spam || ' ' || (customer_id is null) || ' ' || waiting || ' ' || ai_handled || ' ' || (select count(*) from public.conversation_messages where conversation_id = c.id) from public.conversations c where id = '$J'")" "0 review true false false 1"
is "its incident is there, once" "$(q "select count(*) || ' ' || sum(occurrences) from public.spam_incidents where business_id = '$A' and sender = public.zella_digits('+15555550160')")" "1 1"
IN $A +15555550160 "Hello?" > /dev/null
is "its next text, not flagged by itself, joins it; still no lead and no suggestion" "$(LEADS +15555550160) $(q "select spam || ' ' || (select count(*) from public.conversation_messages where conversation_id = c.id) || ' ' || (select count(*) from public.sms_messages where conversation_id = c.id) || ' ' || (select count(*) from public.conversations where business_id = '$A' and customer_id is null) from public.conversations c where id = '$J'") $(JOB $J)" "0 review 2 2 1 none"
is "the Spam list shows it, to the owner" "$(KEEP=0 as $AO "select count(*) from jsonb_array_elements(public.zella_messages_page('$A', 'all', 'spam') -> 'rows') r where r ->> 'id' = '$J' and r ->> 'customer_id' is null")" 1
as $AO "select public.zella_conversation_mark_spam('$J', false)" > /dev/null
is "Not spam makes the lead, links the conversation, its texts and its incident, and puts it on To do" "$(q "select k.source || ' ' || k.lead_stage || ' ' || k.phone || ' ' || (c.spam is null) || ' ' || c.waiting || ' ' || (select count(*) from public.sms_messages where conversation_id = c.id and customer_id = k.id) || ' ' || (select count(*) from public.spam_incidents where customer_id = k.id) from public.conversations c join public.customers k on k.id = c.customer_id where c.id = '$J'") $(LEADS +15555550160)" "text_message new +15555550160 true true 2 1 1"
is "and a reply is suggested" "$(JOB $J) $(suggest "Hello, how can we help?") $(DRAFT $J)" 'pending {"result": "suggested"} pending'
is "which a person sends" "$(as $AS "select public.zella_decide_draft('$(ID $J)', true)") $(q "select waiting::text from public.conversations where id = '$J'")" "queued false"
IN $A +15555550160 "Thanks" > /dev/null; is "the next text is in the same conversation, as any other" "$(q "select count(*) || ' ' || bool_and(waiting) from public.conversations where customer_id = (select id from public.customers where phone = '+15555550160')")" "1 true"; claim 9 > /dev/null
IN $A +15555550161 "$JUNK" > /dev/null; J=$(CV +15555550161); as $AO "select public.zella_conversation_mark_spam('$J', true)" > /dev/null; IN $A +15555550161 "Last chance" > /dev/null
is "marked as spam: no lead, and the next text stays there" "$(LEADS +15555550161) $(q "select spam || ' ' || (customer_id is null) || ' ' || (select count(*) from public.conversation_messages where conversation_id = c.id) from public.conversations c where id = '$J'")" "0 spam true 2"
as $AO "select public.zella_conversation_mark_spam('$J', false)" > /dev/null; is "changed to Not spam later: the lead is made then" "$(LEADS +15555550161)" 1; claim 9 > /dev/null
IN $A +15555550162 "$JUNK" > /dev/null; J=$(CV +15555550162); I=$(q "select id from public.spam_incidents where business_id = '$A' and sender = public.zella_digits('+15555550162')")
as $AO "select public.zella_spam_review('$I', 'false_positive', null, false)" > /dev/null; is "called not spam on the Spam protection page: the same" "$(LEADS +15555550162) $(q "select (spam is null) || ' ' || (customer_id is not null) from public.conversations where id = '$J'")" "1 true true"; claim 9 > /dev/null
q "insert into public.sms_range_holds (range_prefix, texts_in_window, window_minutes) values (public.zella_sms_range('+15556660170'), 99, 10)" > /dev/null
IN $A +15556660170 "Is anybody there?" > /dev/null; J=$(CV +15556660170); is "a held number range: to check, no lead, though the words are fine" "$(LEADS +15556660170) $(q "select spam || ' ' || (customer_id is null) from public.conversations where id = '$J'")" "0 review true"
as $AO "select public.zella_conversation_mark_spam('$J', true)" > /dev/null; is "marked as spam, its incident names the number" "$(q "select status || ' ' || (sender = public.zella_digits('+15556660170')) from public.spam_incidents where dedupe_key = 'conversation:$J'")" "confirmed_spam true"
q "delete from public.sms_range_holds" > /dev/null
for i in 1 2 3; do "${P[@]}" -c "select public.zella_handle_inbound_sms_keyword('$A', '+15555550163', '$JUNK $i'), pg_sleep(0.3)" > /dev/null 2>&1 & done; wait
is "three at once: one conversation, all three texts, no lead" "$(LEADS +15555550163) $(q "select count(distinct c.id) || ' ' || count(*) from public.conversation_messages m join public.conversations c on c.id = m.conversation_id where c.id in (select conversation_id from public.sms_messages where from_number = '+15555550163')")" "0 1 3"
# Not spam and the sender's next text at the same moment, several times
for i in 1 2 3 4; do n=+1555555018$i; IN $A $n "$JUNK" > /dev/null; J=$(CV $n); as $AO "select public.zella_conversation_mark_spam('$J', false)" > "/tmp/$DB.n" & IN $A $n "Meanwhile" > /dev/null & wait
  r="$(LEADS $n) $(q "select (select count(distinct conversation_id) || ' ' || count(*) filter (where customer_id is null) from public.sms_messages where from_number = '$n') || ' ' || c.waiting from public.conversations c where id = '$J'")"; [ "$r" = "1 1 0 true" ] || echo "round $i: $r"; done > "/tmp/$DB.r"; claim 9 > /dev/null
is "Not spam and a new text together: one lead, one conversation, every text linked" "$(cat "/tmp/$DB.r")" ""; rm -f "/tmp/$DB.r" "/tmp/$DB.n"
IN $A +15555550164 "$JUNK" > /dev/null; J=$(CV +15555550164); K=$(q "insert into public.customers (business_id, first_name, phone) values ('$A', 'Kim', '(555) 555-0164') returning id")
is "somebody adds that number as a customer: linked, still to check, no second person" "$(q "select (customer_id = '$K') || ' ' || spam || ' ' || (select count(*) from public.sms_messages where conversation_id = c.id and customer_id = '$K') || ' ' || (select count(*) from public.customers where business_id = '$A' and public.zella_digits(phone) = public.zella_digits('+15555550164')) from public.conversations c where id = '$J'")" "true review 1 1"
as $AO "select public.zella_conversation_mark_spam('$J', false)" > /dev/null; is "and Not spam then makes nobody new" "$(q "select count(*) from public.customers where business_id = '$A' and public.zella_digits(phone) = public.zella_digits('+15555550164')")" 1; claim 9 > /dev/null
q "select public.zella_erase_customer_records('$A', '$K')" > /dev/null; is "erasing that person clears those texts and messages too" "$(q "select count(*) filter (where from_number is not null) || ' ' || (select count(*) from public.conversation_messages where conversation_id = '$J' and content is not null) || ' ' || (select count(*) from public.spam_incidents where customer_id = '$K' and sender not like 'erased:%') from public.sms_messages where conversation_id = '$J'")" "0 0 0"
IN $B +15555550160 "$JUNK" > /dev/null; is "another business's text from the same number is that business's own, to check" "$(LEADS +15555550160 $B) $(q "select spam || ' ' || (customer_id is null) from public.conversations where id = '$(CV +15555550160 $B)'")" "0 review true"
IN $A +15555550165 "Do you do weddings?" > /dev/null; is "a text nothing is wrong with is still a new lead at once" "$(LEADS +15555550165) $(q "select waiting::text from public.conversations where id = '$(CV +15555550165)'")" "1 true"; claim 9 > /dev/null

# ---- who gets none, and the limits ----
q "insert into public.customers (business_id, first_name, phone) values ('$A', 'Fay', '+15555550125'), ('$A', 'Gus', '+15555550126')" > /dev/null; IN $A +15555550125 "Hello" > /dev/null; CF=$(CONV $A +15555550125); claim 9 > /dev/null
again() { IN $A +15555550125 "$1" > /dev/null; JOB $CF; }
q "update public.businesses set suspended_at = now() where id = '$A'" > /dev/null; n=$(q "select count(*) from public.text_suggestion_jobs"); again "Suspended?" > /dev/null
is "a suspended business gets none; its text is still in its conversation" "$(q "select count(*) - $n from public.text_suggestion_jobs") $(q "select count(*) from public.conversation_messages where conversation_id = '$CF' and content = 'Suspended?'")" "0 1"
q "update public.businesses set suspended_at = null where id = '$A'" > /dev/null
q "insert into public.spam_list_entries (business_id, list, channel, value_type, value) values ('$A', 'block', 'all', 'phone', public.zella_digits('+15555550126'))" > /dev/null; IN $A +15555550126 "Blocked?" > /dev/null
is "a blocked sender gets none" "$(q "select count(*) - $n from public.text_suggestion_jobs")" 0
again "Limit?" > /dev/null; q "update public.platform_settings set value = '0' where key = 'text_suggestions_daily_cap'" > /dev/null; claim > /dev/null; is "past the day's limit the AI isn't asked" "$(JOB $CF)" "skipped daily_cap"
q "update public.platform_settings set value = '200' where key = 'text_suggestions_daily_cap'" > /dev/null
again "Fail" > /dev/null; read -r it tok <<< "$(claim)"; r1=$(report $it $tok '{"kind": "failed"}'); q "update public.text_suggestion_jobs set due_at = now() where id = '$it'" > /dev/null; read -r it tok <<< "$(claim)"
is "a failure is tried once more, then given up, and Zella Voice is told" "$r1 $(report $it $tok '{"kind": "failed"}') $(q "select count(*) from public.platform_alerts where kind = 'text_suggestion_failed'")" '{"result": "retry"} {"result": "dead_letter"} 1'
again "Lease" > /dev/null; read -r it tok <<< "$(claim)"; q "update public.text_suggestion_jobs set claim_expires_at = now() - interval '1 second' where id = '$it'" > /dev/null
is "a late answer can't report" "$(report $it $tok '{"kind": "suggestion", "text": "Late"}')" CLAIM_INVALID
read -r it2 tok2 <<< "$(claim)"; is "and the text is given out again" "$([ "$it" = "$it2" ] && [ "$tok" != "$tok2" ] && echo yes)" yes
is "a wrong token can't report" "$(report $it $tok '{"kind": "suggestion", "text": "Old"}')" CLAIM_INVALID
is "a price from the AI is not suggested" "$(report $it $tok2 '{"kind": "suggestion", "text": "It is $40"}')" '{"reason": "price_or_promotion", "result": "skipped"}'
again "None" > /dev/null; read -r it tok <<< "$(claim)"; is "the AI may have nothing to suggest" "$(report $it $tok '{"kind": "none"}') $(report $it $tok '{"kind": "none"}')" '{"reason": "no_suggestion", "result": "skipped"} CLAIM_INVALID'
again "Bad" > /dev/null; read -r it tok <<< "$(claim)"
for b in '{"kind": "send", "text": "x"}' '{"kind": "suggestion", "text": 5}' '{"kind": "suggestion"}' '[]'; do is "refused report $b" "$(report $it $tok "$b")" INVALID_INPUT; done
report $it $tok '{"kind": "none"}' > /dev/null

"${P[@]}" -c "begin; create or replace function public.zella_payment_stop(p_business uuid) returns jsonb language sql stable as \$\$ select jsonb_build_object('enforced', true) \$\$; select 'x' from (select public.zella_text_suggestion_block((select id from public.sms_messages where conversation_id = '$CF' order by created_at desc limit 1)) b) x where b = 'payment_stopped'; rollback" > "/tmp/$DB.p" 2>&1
is "a business stopped for a failed payment gets none" "$(clean < "/tmp/$DB.p")" x; rm -f "/tmp/$DB.p"

# ---- a regulated or sensitive business ----
IN $R1 +15555550130 "Earlier words" > /dev/null; claim 9 > /dev/null; IN $R1 +15555550130 "My tooth hurts, what should I take?" > /dev/null
got=$("${P[@]}" -c "select (e ->> 'careful') || ' ' || coalesce(e ->> 'customerFirstName', '-') || ' ' || (e -> 'recent')::text || ' ' || (position('Ria' in e::text) + position('5555550130' in e::text) + position('Earlier' in e::text)) || ' ' || (e ->> 'inboundText') from jsonb_array_elements(public.zella_text_suggestion_claim(5) -> 'items') e")
is "only the one message goes to the AI: no name, number or earlier words" "$got" "true - [] 0 My tooth hurts, what should I take?"

# ---- AI texting: the receptionist answers, or the team gets it ----
"${P[@]}" -c "set session_replication_role = replica; insert into public.business_ai_texting (business_id, enabled) values ('$S1', true); insert into public.platform_settings (key, value) values ('ai_texting_live', 'true'), ('sms_live', 'true') on conflict (key) do update set value = 'true'" > /dev/null
IN $S1 +15555550140 "Hi there" > /dev/null; CS=$(CONV $S1 +15555550140); SMS=$(q "select id from public.sms_messages where conversation_id = '$CS' limit 1")
is "AI texting on and running: the receptionist's, not on To do, no suggestion" "$(q "select ai_handled || ' ' || waiting || ' ' || (select status from public.ai_text_replies where conversation_id = c.id) from public.conversations c where id = '$CS'") $(JOB $CS)" "true false pending none"
ends() { "${P[@]}" -c "begin; update public.ai_text_replies set status = '$1', reason = nullif('$2', ''), finished_at = now() where inbound_sms_id = '$SMS'; select c.ai_handled || ' ' || c.waiting || ' ' || (c.handover_at is null) || ' ' || (select count(*) from public.text_suggestion_jobs j where j.conversation_id = c.id and j.status = 'pending') from public.conversations c where c.id = '$CS'; rollback" 2>&1 | clean; }
for r in team_owns_conversation business_not_active business_switch_off message_only plan_not_included no_active_plan allowance_used; do is "skipped, $r: the team's, on To do, one asked for, no handover" "$(ends skipped $r)" "false true true 1"; done
for r in ai_texting_off texting_off number_not_ready; do is "dry run, $r: the same" "$(ends dry_run $r)" "false true true 1"; done
for r in claim_timed_out worker_failed; do is "given up, $r: the same" "$(ends dead_letter $r)" "false true true 1"; done
for r in opted_out spam; do is "skipped, $r: stays off To do, nothing asked for" "$(ends skipped $r)" "true false true 0"; done
is "claimed and really decided: without a plan it is the team's" "$(q "select public.zella_ai_text_claim(5) -> 'items'") $(q "select ai_handled || ' ' || waiting from public.conversations where id = '$CS'") $(q "select reason from public.ai_text_replies where inbound_sms_id = '$SMS'") $(JOB $CS)" "[] false true plan_not_included pending"
IN $S1 +15555550141 "I want a person" > /dev/null; CU=$(CONV $S1 +15555550141)
q "select public.zella_ai_text_handover((select id from public.ai_text_replies where conversation_id = '$CU'), 'asked_for_person', null)" > /dev/null
is "a real handover: the team's, with its time, and one asked for" "$(q "select ai_handled || ' ' || waiting || ' ' || (handover_at is not null) from public.conversations where id = '$CU'") $(JOB $CU)" "false true true pending"
q "update public.conversations set ai_handled = true, handover_at = null where id = '$CU'" > /dev/null; is "handed back to the receptionist: ended" "$(JOB $CU)" "superseded receptionist_answers"
q "insert into public.ai_text_replies (business_id, conversation_id, inbound_sms_id, customer_id) select business_id, conversation_id, id, customer_id from public.sms_messages where conversation_id = '$CU' on conflict do nothing; update public.conversations set spam = 'review' where id = '$CU'; update public.ai_text_replies set status = 'pending', reason = null, finished_at = null where conversation_id = '$CU'" > /dev/null
is "one the spam check isn't sure about: the receptionist doesn't answer" "$(q "select public.zella_ai_text_decide(id)::text from public.ai_text_replies where conversation_id = '$CU'") $(q "select public.zella_ai_text_answers('$S1', customer_id) from public.conversations where id = '$CU'")" '{"reason": "spam", "decision": "skip"} f'
q "update public.platform_settings set value = 'false' where key = 'ai_texting_live'" > /dev/null; q "update public.conversations set ai_handled = true where id = '$CS'" > /dev/null; IN $S1 +15555550140 "Still there?" > /dev/null
is "AI texting switched off for everyone: the next text is the team's at once" "$(q "select ai_handled || ' ' || waiting from public.conversations where id = '$CS'")" "false true"

# ---- an automation's drafts, as before; erasure; the export; the rollback ----
DF=$(q "insert into public.message_drafts (business_id, customer_id, body, reason) select '$A', id, 'Your color is ready', 'status' from public.customers where business_id = '$A' and phone = '+15555550121' returning id")
is "an automation's draft is listed without a conversation" "$(KEEP=0 as $AS "select (e ->> 'kind') || ' ' || coalesce(e ->> 'conversation_id', 'null') || ' ' || (e ->> 'reason') from jsonb_array_elements(public.zella_list_drafts('$A')) e where e ->> 'id' = '$DF'")" "follow_up null status"
is "and is sent the way it was" "$(as $AS "select public.zella_decide_draft('$DF', true)") $(q "select count(*) from public.followup_tasks where kind = 'record_status_update'")" "queued 1"
is "the export leaves the queue out and says why" "$(q "select why from public.zella_export_left_out() where table_name = 'text_suggestion_jobs'") $(q "select 'message_drafts' = any (public.zella_export_tables())")" "machinery t"
is "the rollback refuses while suggestions exist, and changes nothing" "$("${P[@]}" -f "$R" 2>&1 | clean) $(q "select to_regclass('public.text_suggestion_jobs') is not null")" "ROLLBACK_DATA t"
q "delete from public.businesses where id = '$B'" > /dev/null
is "a business deleted for good takes its unknown senders' conversations with it" "$(q "select (select count(*) from public.conversations where business_id = '$B') + (select count(*) from public.sms_messages where business_id = '$B')")" 0
is "links stay inside a business: another's conversation is refused" "$(q "insert into public.message_drafts (business_id, customer_id, body, conversation_id) select business_id, customer_id, 'x', '$CS' from public.conversations where id = '$CB'" | grep -c .)" 1
echo "$passes passed, $fails failed"; [ $fails = 0 ]
