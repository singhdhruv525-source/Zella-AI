#!/usr/bin/env bash
# The Zella Voice Help chat (D-341, D-342; sql/zella_support_chat.sql; ARCHITECTURE §10.22), on an ISOLATED copy of
# production's schema (tests/lib/build_live.sh plus every pending file before this one, in deploy order), never
# production (QA-1). Made up people and businesses only (SEC-4); nothing reaches an AI provider: the assistant's
# answers are written here as the support-assistant function would report them.
# Checks: apply, apply again, the rollback exact (and twice), apply again; drift refused both ways; the switch off;
# open (the greeting, one open chat a person); a person reads only their own chats and never a note (functions and row
# security); card numbers masked before storage (Luhn) and the team called; the rules (billing, security, upset, a live
# business's calls, a person asked for: the button only); escalation and its alert (urgent or a heads up), upgraded to
# critical; the assistant's claim (the person's own sign-up context, no model: the team is called) and report (actions
# filtered, a stale lease dropped, two unsure answers call the team, silent once a person joined); the team: the list
# (critical first, then the longest wait; no permission, no list), join (one at a time, TAKEN, take over), reply only
# in the chat, notes only for the team, leave, close, the audit, the alert resolved; rating once; the business panel
# (each section behind its permission, last 4 digits only, counts only); rate limits; the sweep (quiet chats close, a
# year after closing they go); a removed sign-up removes its chats; many people chatting at once; the rollback refuses
# while in use.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zschat_run_$$}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zschat_live_tpl}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists \"$DB\"" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || { echo "FAIL build"; exit 1; }
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1"; }
for f in $(cd "$REPO" && node scripts/deploy_order.mjs 2>/dev/null | grep -v ' skip:' | sed -n '/^zella_support_chat$/q;p'); do
  "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || { echo "FAIL prerequisite $f: $("${P[@]}" -f "$REPO/sql/$f.sql" 2>&1 | grep -m1 ERROR)"; exit 1; }
done
F="$REPO/sql/zella_support_chat.sql"; RB="$REPO/sql/rollback/zella_support_chat_rollback.sql"
pick() { local o; o=$(cat); if grep -q 'ERROR:' <<< "$o"; then grep -m1 'ERROR:' <<< "$o" | sed -E 's/^.*ERROR: +([A-Z_]+)([: ].*)?$/\1/; s/^.*ERROR: +(.*)$/\1/'; else grep -v '^$' <<< "$o" | tail -1; fi; }
as() { "${P[@]}" -c "set client_min_messages = warning" -c "begin" \
  -c "select set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated')::text, true)" \
  -c "set local role authenticated" -c "$2" -c "commit" 2>&1 | pick; }
anon() { "${P[@]}" -c "set client_min_messages = warning" -c "begin" -c "set local role anon" -c "$1" -c "commit" 2>&1 | pick; }
srv() { "${P[@]}" -c "set client_min_messages = warning" -c "$1" 2>&1 | pick; }
SNAP="select md5(string_agg(x, E'\n' order by x)) from (
 select 'f ' || p.oid::regprocedure || ' ' || md5(pg_get_functiondef(p.oid)) x from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.prokind in ('f', 'p')
 union all select 'c ' || table_name || '.' || column_name || ' ' || data_type || ' ' || is_nullable || ' ' || coalesce(column_default, '') from information_schema.columns where table_schema = 'public'
 union all select 'k ' || conrelid::regclass || ' ' || conname || ' ' || pg_get_constraintdef(oid) from pg_constraint where connamespace = 'public'::regnamespace
 union all select 'i ' || indexname || ' ' || indexdef from pg_indexes where schemaname = 'public'
 union all select 'p ' || tablename || ' ' || policyname || ' ' || coalesce(qual, '') from pg_policies where schemaname = 'public'
 union all select 'cg ' || grantee || ' ' || table_name || '.' || column_name || ' ' || privilege_type from information_schema.column_privileges where table_schema = 'public'
 union all select 'r ' || grantee || ' ' || specific_name || ' ' || privilege_type from information_schema.routine_privileges where routine_schema = 'public'
 union all select 's ' || key || ' ' || value::text from public.platform_settings
 union all select 'j ' || jobname || ' ' || schedule from cron.job
 union all select 'a ' || migration || ' ' || signature from public.zella_function_archive) t"

# --- apply, again, rollback exact, twice, apply again
BEFORE_SNAP=$(q "$SNAP")
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || { bad "applies: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "passed $passes, failed $fails"; exit 1; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again" || bad "second apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
[ "$(q "select value from public.platform_settings where key = 'support_chat_live'")" = "false" ] && ok "the chat is off" || bad "switch"
[ "$(q "select count(*) from cron.job where jobname = 'zella_support_chat_sweep' and schedule = '23 * * * *'")" = "1" ] && ok "the sweep runs hourly" || bad "cron"
[ "$(q "select count(*) from public.platform_settings where key = 'support_chat_ai_model'")" = "0" ] && ok "no AI model is set by the file (AI-19)" || bad "model setting"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rolls back" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
[ "$(q "$SNAP")" = "$BEFORE_SNAP" ] && ok "the rollback is exact (functions, tables, policies, grants, settings, cron, archive)" || bad "rollback not exact"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rolls back twice" || bad "second rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again after the rollback" || bad "re-apply"
SEED="$REPO/sql/seed/zella_help_articles_seed.sql"
"${P[@]}" -f "$SEED" > /dev/null 2>&1 && ok "the help library seed runs" || bad "seed: $("${P[@]}" -f "$SEED" 2>&1 | grep -m1 ERROR)"
N_ART=$(q "select count(*) from public.help_articles where status = 'published'"); [ "$N_ART" -ge 15 ] && ok "the seed publishes the library ($N_ART articles)" || bad "seed count: $N_ART"
"${P[@]}" -f "$SEED" > /dev/null 2>&1; [ "$(q "select count(*) from public.help_article_versions")" = "$N_ART" ] && ok "the seed runs twice without changing anything" || bad "seed twice"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(q "$SNAP")" = "$BEFORE_SNAP" ] && ok "a seeded library still rolls back exactly" || bad "rollback after seed"
"${P[@]}" -f "$F" > /dev/null 2>&1 && "${P[@]}" -f "$SEED" > /dev/null 2>&1 && ok "applies and seeds again" || bad "re-apply and seed"
q "create or replace function public.zella_support_reason_words(p text) returns text language sql immutable set search_path = '' as \$\$ select p \$\$" > /dev/null
r=$("${P[@]}" -f "$F" 2>&1 | pick); [ "$r" = "VERSION_MISMATCH" ] && ok "drift: apply refused" || bad "drift apply: $r"
r=$("${P[@]}" -f "$RB" 2>&1 | pick); [ "$r" = "ROLLBACK_DRIFT" ] && ok "drift: rollback refused" || bad "drift rollback: $r"
q "drop function public.zella_support_reason_words(text)" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies after the drift is removed" || bad "apply after drift: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"

# --- pure helpers
r=$(q "select public.zella_support_luhn('4242424242424242')::text || public.zella_support_luhn('4242424242424241')::text || public.zella_support_luhn('12345')::text")
[ "$r" = "truefalsefalse" ] && ok "Luhn check" || bad "luhn: $r"
r=$(q "select (public.zella_support_mask_cards('card 4242 4242 4242 4242 thanks') ->> 'text') || '|' || (public.zella_support_mask_cards('order 1234 5678 9012 3456') ->> 'masked') || '|' || (public.zella_support_mask_cards('call 555 123 4567') ->> 'masked')")
[ "$r" = "card [card number hidden] thanks|false|false" ] && ok "a card number is hidden; an order number and a phone number stay (D-347)" || bad "mask: $r"
# CodeAnt on #930 (critical) and D-347 (only real card numbers): a card glued to more digits is hidden whole; order
# numbers that fail the Luhn check, 12 digits and phone numbers stay. The same rule as logic.ts.
mk() { q "select (public.zella_support_mask_cards(\$m\$$1\$m\$) ->> 'text') || '|' || (public.zella_support_mask_cards(\$m\$$1\$m\$) ->> 'masked')"; }
H='[card number hidden]'
[ "$(mk '4242 4242 4242 4242 9999')" = "$H|true" ] && ok "mask: a card with digits after it" || bad "mask 20: $(mk '4242 4242 4242 4242 9999')"
[ "$(mk 'my card 4242 4242 4242 4242 9999 thanks')" = "my card $H thanks|true" ] && ok "mask: the 20 digit run inside a sentence" || bad "mask 20s: $(mk 'my card 4242 4242 4242 4242 9999 thanks')"
[ "$(mk '4242-4242-4242-4242')" = "$H|true" ] && ok "mask: dashes" || bad "mask dashes"
[ "$(mk '4242.4242.4242.4242')" = "$H|true" ] && ok "mask: dots" || bad "mask dots: $(mk '4242.4242.4242.4242')"
[ "$(mk '4242 4242-4242.4242')" = "$H|true" ] && ok "mask: mixed separators" || bad "mask mixed: $(mk '4242 4242-4242.4242')"
[ "$(mk 'card4242424242424242thanks')" = "card${H}thanks|true" ] && ok "mask: digits glued to text" || bad "mask glued: $(mk 'card4242424242424242thanks')"
[ "$(mk 'first 4242 4242 4242 4242 then 4000-0566-5566-5556 ok')" = "first $H then $H ok|true" ] && ok "mask: two cards in one message" || bad "mask two: $(mk 'first 4242 4242 4242 4242 then 4000-0566-5566-5556 ok')"
[ "$(mk '4222222222222')" = "$H|true" ] && ok "mask: 13 digits" || bad "mask 13"
[ "$(mk '4242 4242 4242 4242 999')" = "$H|true" ] && ok "mask: 19 digits" || bad "mask 19"
[ "$(mk '12 4242 4242 4242 4242')" = "$H|true" ] && ok "mask: a card with digits before it" || bad "mask before: $(mk '12 4242 4242 4242 4242')"
[ "$(mk 'amex 3782 822463 10005')" = "amex $H|true" ] && ok "mask: a 15 digit card" || bad "mask amex: $(mk 'amex 3782 822463 10005')"
[ "$(mk '4567 8901 2345 6789 012')" = "$H|true" ] && ok "mask: a valid 19 digit card" || bad "mask 19 valid"
[ "$(mk '4222222222222 and 4242 4242 4242 4242 9999')" = "$H and $H|true" ] && ok "mask: a short card then a longer run, nothing left" || bad "mask nested: $(mk '4222222222222 and 4242 4242 4242 4242 9999')"
[ "$(mk 'order 1234567890123456')" = "order 1234567890123456|false" ] && ok "mask: a 16 digit order number that fails the check stays" || bad "mask order 16"
[ "$(mk 'tracking 9400 1000 0000 0000 0000 00')" = "tracking 9400 1000 0000 0000 0000 00|false" ] && ok "mask: a long number with no card inside stays" || bad "mask tracking: $(mk 'tracking 9400 1000 0000 0000 0000 00')"
[ "$(mk 'ref 1234 5678 9012')" = "ref 1234 5678 9012|false" ] && ok "mask: 12 digits stay" || bad "mask 12"
[ "$(mk 'call 555-123-4567 or +1 555 123 4567')" = "call 555-123-4567 or +1 555 123 4567|false" ] && ok "mask: phone numbers stay" || bad "mask phone"
r=$(q "select concat_ws(',', public.zella_support_chat_rules('I was charged twice this month', false), public.zella_support_chat_rules('I don''t recognize this charge', false),
        public.zella_support_chat_rules('someone else logged in to my account', false), public.zella_support_chat_rules('this is ridiculous, I want to cancel my account', false),
        public.zella_support_chat_rules('Ava is not answering my calls', true), coalesce(public.zella_support_chat_rules('Ava is not answering my calls', false), 'none'),
        public.zella_support_chat_rules('can I talk to a real person?', false), coalesce(public.zella_support_chat_rules('what does Ava do?', false), 'none'))")
[ "$r" = "critical_billing,critical_billing,critical_security,critical_upset,critical_service,none,person,none" ] && ok "the rules: billing, security, upset, a live business's calls, a person" || bad "rules: $r"

# --- fixtures
U=5c000000-0000-0000-0000-0000000000; OWNER=${U}0a; SUP=${U}0b; BILL=${U}0c; A1=${U}a1; A2=${U}a2; A3=${U}a3; A4=${U}a4; A5=${U}a5
B1=5c000000-0000-0000-0000-0000000001b1; B2=5c000000-0000-0000-0000-0000000001b2
IND=$(q "select id from public.industries where slug = 'plumbing'")
q "insert into auth.users (id, email, invited_at) values ('$OWNER','owner@chat.test',now()), ('$SUP','priya@chat.test',now()), ('$BILL','bill@chat.test',now()),
     ('$A1','alex@examplepipe.test',now()), ('$A2','sam@coolair.test',now()), ('$A3','kim@third.test',now()), ('$A4','lee@fourth.test',now()), ('$A5','pat@fifth.test',now());
   insert into public.profiles (id, first_name, last_name) values ('$SUP', 'Priya', 'Shah') on conflict (id) do update set first_name = excluded.first_name, last_name = excluded.last_name;
   insert into public.platform_admins (user_id, role) values ('$OWNER', 'zella_owner'), ('$SUP', 'support_admin'), ('$BILL', 'billing_admin') on conflict do nothing;
   -- the starting matrix of roles (sql/zella_settings_system.sql); the isolated copy has the table without its rows
   insert into public.platform_role_permissions (role, permission) values ('support_admin', 'businesses.view'), ('support_admin', 'support.manage'),
     ('billing_admin', 'businesses.view'), ('billing_admin', 'billing.view'), ('billing_admin', 'billing.manage') on conflict do nothing;
   insert into public.businesses (id, name, industry_id, onboarding_status, is_active, timezone)
     values ('$B1', 'Example Pipe Pros', '$IND', 'started', false, 'America/Chicago'), ('$B2', 'Example Cool Air', '$IND', 'ready', true, 'America/Los_Angeles');
   insert into public.signup_applications (user_id, business_id, status, draft)
     values ('$A1', '$B1', 'teach_saved', '{\"plan\": {\"tier\": \"nova\", \"interval\": \"monthly\"}, \"voice\": {\"name\": \"Katie\"}}');
   insert into public.business_phone_numbers (business_id, e164, status) values ('$B2', '+14155550199', 'active');" > /dev/null || { echo "FAIL fixtures"; exit 1; }

# --- off
r=$(as "$A1" "select public.zella_support_chat_open('teach') ->> 'live'"); [ "$r" = "false" ] && ok "off: open says not live" || bad "off open: $r"
r=$(as "$A1" "select public.zella_support_chat_send('hello', 'teach')"); [ "$r" = "NOT_AVAILABLE" ] && ok "off: send refused" || bad "off send: $r"
q "update public.platform_settings set value = 'true'::jsonb where key = 'support_chat_live'" > /dev/null
r=$(anon "select public.zella_support_chat_open('teach')"); [[ "$r" == *"permission denied"* ]] && ok "signed out: no chat" || bad "anon: $r"

# --- open
r=$(as "$A1" "select (x -> 'messages' -> 0 ->> 'kind') || '|' || (x -> 'messages' -> 0 ->> 'body') || '|' || (x -> 'chat' ->> 'status') from public.zella_support_chat_open('teach') x")
[ "$r" = "assistant|Hi, I'm the Zella Voice assistant. Ask me anything about Zella Voice.|assistant" ] && ok "open: the assistant's greeting" || bad "open: $r"
C1=$(q "select id from public.support_chats where user_id = '$A1'")
r=$(as "$A1" "select (public.zella_support_chat_open('teach') -> 'chat' ->> 'id') = '$C1'"); [ "$r" = "t" ] && ok "open again: the same chat" || bad "reopen: $r"
[ "$(q "select count(*) from public.support_chat_messages where chat_id = '$C1'")" = "1" ] && ok "one greeting only" || bad "greetings"
[ "$(q "select application_id is not null and business_id = '$B1' from public.support_chats where id = '$C1'")" = "t" ] && ok "tied to the person's own sign-up and draft business" || bad "bind"

# --- send
r=$(as "$A1" "select (x ->> 'answer') || '|' || jsonb_array_length(x -> 'messages') from public.zella_support_chat_send('What do I write for emergencies?', 'teach') x")
[ "$r" = "true|1" ] && ok "a question is for the assistant" || bad "send: $r"
r=$(as "$A1" "select public.zella_support_chat_send('', 'teach')"); [ "$r" = "BAD_MESSAGE" ] && ok "an empty message is refused" || bad "empty: $r"
r=$(as "$A1" "select public.zella_support_chat_send(repeat('a', 2001), 'teach')"); [ "$r" = "BAD_MESSAGE" ] && ok "over 2000 characters is refused" || bad "long: $r"

# --- isolation
as "$A2" "select public.zella_support_chat_open(null)" > /dev/null
C2=$(q "select id from public.support_chats where user_id = '$A2'")
r=$(as "$A2" "select count(*) from public.support_chats where id = '$C1'"); [ "$r" = "0" ] && ok "row security: another person's chat is not readable" || bad "rls chats: $r"
r=$(as "$A2" "select count(*) from public.support_chat_messages where chat_id = '$C1'"); [ "$r" = "0" ] && ok "row security: another person's messages are not readable" || bad "rls messages: $r"
r=$(as "$A2" "select public.zella_support_chat_mine() -> 'chat' ->> 'id'"); [ "$r" = "$C2" ] && ok "mine is only the caller's own chat" || bad "mine: $r"
r=$(as "$A2" "select public.zella_support_chat_rate('$C1', 'up')"); [ "$r" = "NOT_FOUND" ] && ok "another person's chat can't be rated" || bad "rate other: $r"
r=$(as "$A2" "select claim_token from public.support_chats"); [[ "$r" == *"permission denied"* ]] && ok "the assistant's lease is not readable" || bad "lease column: $r"
r=$(as "$A2" "insert into public.support_chat_messages (chat_id, sender_kind, body) values ('$C2', 'team', 'fake')"); [[ "$r" == *"permission denied"* ]] && ok "nobody writes the tables directly" || bad "direct write: $r"
r=$(as "$A2" "select public.zella_support_assistant_claim('$A2')"); [[ "$r" == *"permission denied"* ]] && ok "the assistant's claim is server only" || bad "claim grant: $r"
r=$(as "$A2" "select public.zella_admin_support_chats('all', null, 50)"); [ "$r" = "NOT_ALLOWED" ] && ok "a person can't read the team's list" || bad "list as person: $r"

# --- card numbers
r=$(as "$A2" "select x -> 'chat' ->> 'status' from public.zella_support_chat_send('my card is 4242 4242 4242 4242, exp 12/29', null) x")
[ "$r" = "waiting" ] && ok "a card number calls the team" || bad "card status: $r"
[ "$(q "select count(*) from public.support_chat_messages where body ~ '4242 ?4242'")" = "0" ] && ok "the card number was never stored" || bad "card stored"
as "$A2" "select public.zella_support_chat_send('again 4242 4242 4242 4242 9999 sorry', null)" > /dev/null
[ "$(q "select count(*) from public.support_chat_messages where body ~ '4242|9999'")" = "0" ] && ok "a card with digits after it was never stored (CodeAnt on #930)" || bad "20 digit card stored"
[ "$(q "select count(*) from public.support_chat_messages where chat_id = '$C2' and card_masked and body = 'again [card number hidden] sorry'")" = "1" ] && ok "it is stored hidden and marked" || bad "20 digit stored: $(q "select body from public.support_chat_messages where chat_id = '$C2' order by created_at desc limit 1")"
[ "$(q "select card_masked from public.support_chat_messages where chat_id = '$C2' and sender_kind = 'customer' order by created_at limit 1")" = "t" ] && ok "the message is marked masked" || bad "masked flag"
[ "$(q "select escalation_reason || ',' || critical from public.support_chats where id = '$C2'")" = "critical_security,true" ] && ok "critical: security" || bad "card reason"
[ "$(q "select severity || '|' || title from public.platform_alerts where kind = 'support_chat_waiting' and dedupe_key = '$C2' and status = 'open'")" = "urgent|A business needs our team in chat" ] && ok "the owners' alert is urgent" || bad "card alert"
r=$(as "$A2" "select x ->> 'answer' from public.zella_support_chat_send('what does Ava do?', null) x"); [ "$r" = "false" ] && ok "waiting for a person: the assistant stays silent" || bad "silent: $r"

# --- rules
as "$A3" "select public.zella_support_chat_open('plan')" > /dev/null; C3=$(q "select id from public.support_chats where user_id = '$A3'")
r=$(as "$A3" "select (x ->> 'answer') || '|' || (x -> 'messages' -> 1 -> 'actions' -> 0 ->> 'kind') || '|' || (x -> 'chat' ->> 'status') from public.zella_support_chat_send('Can I talk to a real person?', 'plan') x")
[ "$r" = "false|connect_team|assistant" ] && ok "asking for a person: the Connect button, nobody called yet" || bad "person: $r"
[ "$(q "select count(*) from public.platform_alerts where dedupe_key = '$C3'")" = "0" ] && ok "no alert until they press it" || bad "person alert"
r=$(as "$A3" "select x -> 'chat' ->> 'status' from public.zella_support_chat_escalate('asked_for_person') x"); [ "$r" = "waiting" ] && ok "Connect: the chat waits for a person" || bad "connect: $r"
[ "$(q "select severity from public.platform_alerts where dedupe_key = '$C3' and status = 'open'")" = "warning" ] && ok "a person asked: a heads up, not urgent" || bad "person severity"
r=$(as "$A3" "select public.zella_support_chat_escalate('anything')"); [ "$r" = "BAD_REASON" ] && ok "only the two reasons a page may give" || bad "bad reason: $r"
as "$A3" "select public.zella_support_chat_send('I was charged twice!!', null)" > /dev/null
[ "$(q "select escalation_reason || ',' || critical from public.support_chats where id = '$C3'")" = "critical_billing,true" ] && ok "a waiting chat moves up to critical" || bad "upgrade"
[ "$(q "select string_agg(severity || ',' || status, ';' order by first_seen_at, status desc) from public.platform_alerts where dedupe_key = '$C3'")" = "warning,resolved;urgent,open" ] && ok "moved up: the heads up is replaced by an urgent alert" || bad "alert upgrade: $(q "select string_agg(severity || ',' || status, ';' order by first_seen_at, status desc) from public.platform_alerts where dedupe_key = '$C3'")"

# --- the assistant: claim and report
r=$(srv "select public.zella_support_assistant_claim('$A1') ->> 'state'"); [ "$r" = "handed_over" ] && ok "no AI model set: the team is called, nothing guessed" || bad "no model: $r"
[ "$(q "select escalation_reason from public.support_chats where id = '$C1'")" = "cannot_answer" ] && ok "reason: the assistant could not answer" || bad "no model reason"
q "insert into public.platform_settings (key, value) values ('support_chat_ai_model', '\"model-test\"') on conflict (key) do update set value = excluded.value" > /dev/null
as "$A4" "select public.zella_support_chat_open('business')" > /dev/null; C4=$(q "select id from public.support_chats where user_id = '$A4'")
r=$(srv "select public.zella_support_assistant_claim('$A4') ->> 'state'"); [ "$r" = "nothing" ] && ok "nothing to answer before a question" || bad "nothing: $r"
as "$A4" "select public.zella_support_chat_send('Which plan fits a plumber with 3 people?', 'plan')" > /dev/null
CL=$(srv "select public.zella_support_assistant_claim('$A4')")
[ "$(jq -r '.state + "|" + .model + "|" + (.messages | length | tostring) + "|" + .context.step' <<< "$CL")" = "claimed|model-test|2|plan" ] && ok "claim: the model from the setting, the messages, their own step" || bad "claim: $CL"
TOK=$(jq -r .token <<< "$CL")
r=$(srv "select public.zella_support_assistant_claim('$A4') ->> 'state'"); [ "$r" = "busy" ] && ok "one claim at a time" || bad "busy: $r"
r=$(srv "select public.zella_support_assistant_report('$C4', gen_random_uuid(), '{\"kind\": \"reply\", \"text\": \"x\"}') ->> 'state'"); [ "$r" = "stale" ] && ok "a wrong lease is dropped" || bad "wrong token: $r"
r=$(srv "select public.zella_support_assistant_report('$C4', '$TOK', '{\"kind\": \"reply\", \"text\": \"Nova is usually the best fit. Card 4000 0566 5566 5556.\", \"actions\": [{\"kind\": \"open_plans\"}, {\"kind\": \"go_step\", \"step\": \"plan\"}, {\"kind\": \"go_step\", \"step\": \"admin\"}, {\"kind\": \"run_sql\"}]}') ->> 'state'")
[ "$r" = "saved" ] && ok "report: the reply is saved" || bad "report: $r"
r=$(q "select body || '|' || actions::text from public.support_chat_messages where chat_id = '$C4' and sender_kind = 'assistant' order by seq desc limit 1")
[ "$r" = 'Nova is usually the best fit. Card [card number hidden].|[{"kind": "open_plans"}, {"kind": "go_step", "step": "plan"}]' ] && ok "report: only known buttons, card numbers hidden" || bad "report body: $r"
r=$(srv "select public.zella_support_assistant_report('$C4', '$TOK', '{\"kind\": \"reply\", \"text\": \"again\"}') ->> 'state'"); [ "$r" = "stale" ] && ok "a used lease can't report twice" || bad "reuse: $r"
r=$(srv "select public.zella_support_assistant_claim('$A4') ->> 'state'"); [ "$r" = "nothing" ] && ok "an answered question is not claimed again" || bad "answered: $r"
for i in 1 2; do
  as "$A4" "select public.zella_support_chat_send('Something odd number $i', null)" > /dev/null
  T=$(srv "select public.zella_support_assistant_claim('$A4') ->> 'token'")
  srv "select public.zella_support_assistant_report('$C4', '$T', '{\"kind\": \"unsure\", \"text\": \"I am not sure.\"}')" > /dev/null
done
[ "$(q "select status || ',' || escalation_reason || ',' || unsure_count from public.support_chats where id = '$C4'")" = "waiting,cannot_answer,2" ] && ok "two unsure answers call the team" || bad "unsure: $(q "select status || ',' || coalesce(escalation_reason,'') || ',' || unsure_count from public.support_chats where id = '$C4'")"
as "$A5" "select public.zella_support_chat_open(null)" > /dev/null; C5=$(q "select id from public.support_chats where user_id = '$A5'")
as "$A5" "select public.zella_support_chat_send('What does Ava do after hours?', null)" > /dev/null
T5=$(srv "select public.zella_support_assistant_claim('$A5') ->> 'token'")
r=$(srv "select public.zella_support_assistant_report('$C5', '$T5', '{\"kind\": \"handover\", \"reason\": \"critical_upset\"}') ->> 'state'")
[ "$r" = "handed_over" ] && [ "$(q "select escalation_reason from public.support_chats where id = '$C5'")" = "critical_upset" ] && ok "the assistant hands over a critical chat" || bad "handover: $r"

# --- the team
r=$(as "$BILL" "select public.zella_admin_support_chats('all', null, 50)"); [ "$r" = "NOT_ALLOWED" ] && ok "without support.manage: no list" || bad "billing admin list: $r"
r=$(as "$SUP" "select string_agg(x ->> 'id', ',' order by o) from public.zella_admin_support_chats('waiting', null, 50) z, jsonb_array_elements(z -> 'rows') with ordinality t(x, o)")
EXPECT=$(q "select string_agg(id::text, ',' order by critical desc, escalated_at) from public.support_chats where status = 'waiting'")
[ "$r" = "$EXPECT" ] && ok "the list: critical first, then the longest wait" || bad "order: $r vs $EXPECT"
r=$(as "$SUP" "select (z -> 'counts' ->> 'waiting') || ',' || (z -> 'counts' ->> 'critical') from public.zella_admin_support_chats('all', null, 50) z")
[ "$r" = "$(q "select count(*) filter (where status = 'waiting') || ',' || count(*) filter (where status = 'waiting' and critical) from public.support_chats")" ] && ok "the list's counts" || bad "counts: $r"
r=$(as "$SUP" "select z::text ~ '\\+1415|5550199' from public.zella_admin_support_chats('all', null, 50) z"); [ "$r" = "f" ] && ok "the list has no phone numbers" || bad "list phones"
r=$(as "$SUP" "select jsonb_array_length(z -> 'rows') from public.zella_admin_support_chats('all', 'examplepipe', 50) z"); [ "$r" = "1" ] && ok "search by email or business" || bad "search: $r"
r=$(as "$SUP" "select x -> 'chat' ->> 'status' from public.zella_admin_support_chat_join('$C3', false) x"); [ "$r" = "team" ] && ok "join: the chat is with the team" || bad "join: $r"
[ "$(q "select body from public.support_chat_messages where chat_id = '$C3' and sender_kind = 'system' order by seq desc limit 1")" = "Priya S. from Zella Voice joined the chat" ] && ok "the person is told who joined" || bad "join line"
[ "$(q "select count(*) from public.platform_alerts where dedupe_key = '$C3' and status = 'open'")" = "0" ] && ok "joining resolves the alert" || bad "alert resolved"
[ "$(q "select count(*) from public.audit_logs where entity_id = '$C3' and action = 'support_chat.join' and user_id = '$SUP'")" = "1" ] && ok "joining is audited" || bad "audit join"
r=$(as "$OWNER" "select public.zella_admin_support_chat_join('$C3', false)"); [ "$r" = "TAKEN" ] && ok "one person at a time: TAKEN" || bad "taken: $r"
r=$(as "$OWNER" "select public.zella_admin_support_chat_post('$C3', 'Hi from the owner', false)"); [ "$r" = "NOT_IN_CHAT" ] && ok "only the person in the chat replies" || bad "post other: $r"
r=$(as "$OWNER" "select (x -> 'messages' -> -1 ->> 'internal') from public.zella_admin_support_chat_post('$C3', 'Owner prefers a call after 5 PM', true) x"); [ "$r" = "true" ] && ok "anyone on the team adds a note" || bad "note: $r"
as "$SUP" "select public.zella_admin_support_chat_post('$C3', 'Hi Kim, I''m Priya. I can see the double charge.', false)" > /dev/null
r=$(as "$A3" "select count(*) filter (where x ->> 'internal' = 'true') || ',' || count(*) filter (where x ->> 'kind' = 'team') from public.zella_support_chat_mine() m, jsonb_array_elements(m -> 'messages') x")
[ "$r" = "0,1" ] && ok "the person sees the reply, never the note" || bad "mine notes: $r"
r=$(as "$A3" "select count(*) from public.support_chat_messages where internal"); [ "$r" = "0" ] && ok "row security: notes are never readable by the person" || bad "rls notes: $r"
r=$(as "$A3" "select x ->> 'answer' from public.zella_support_chat_send('Thank you', null) x"); [ "$r" = "false" ] && ok "with a person: the assistant stays silent" || bad "silent with team: $r"
r=$(srv "select public.zella_support_assistant_claim('$A3') ->> 'state'"); [ "$r" = "nothing" ] && ok "with a person: nothing to claim" || bad "claim with team: $r"
r=$(as "$OWNER" "select x -> 'chat' ->> 'with' from public.zella_admin_support_chat_join('$C3', true) x"); [ "$r" = "Owner" ] && ok "take over: the owner has the chat" || bad "take over: $r"
[ "$(q "select count(*) from public.audit_logs where entity_id = '$C3' and action = 'support_chat.take_over'")" = "1" ] && ok "take over is audited" || bad "audit take over"
r=$(as "$OWNER" "select x -> 'chat' ->> 'status' from public.zella_admin_support_chat_leave('$C3') x"); [ "$r" = "waiting" ] && ok "leave: the chat waits for a person again" || bad "leave: $r"
r=$(as "$SUP" "select public.zella_admin_support_chat_leave('$C3')"); [ "$r" = "NOT_IN_CHAT" ] && ok "only the person in the chat leaves it" || bad "leave other: $r"
# a late assistant report after a person joined is dropped
as "$A1" "select 1" > /dev/null
as "$OWNER" "select public.zella_admin_support_chat_join('$C5', false)" > /dev/null
r=$(srv "select public.zella_support_assistant_report('$C5', gen_random_uuid(), '{\"kind\": \"reply\", \"text\": \"late\"}') ->> 'state'"); [ "$r" = "stale" ] && ok "silent once a person joined: a late answer is dropped" || bad "late: $r"
r=$(as "$SUP" "select x -> 'chat' ->> 'status' from public.zella_admin_support_chat_close('$C3') x"); [ "$r" = "closed" ] && ok "close" || bad "close: $r"
r=$(as "$A3" "select public.zella_support_chat_send('hello?', null)"); [ "$r" = "NO_CHAT" ] && ok "a closed chat takes no messages" || bad "closed send: $r"
r=$(as "$A3" "select public.zella_support_chat_rate('$C3', 'up') ->> 'rating'"); [ "$r" = "up" ] && ok "rate: helpful" || bad "rate: $r"
r=$(as "$A3" "select public.zella_support_chat_rate('$C3', 'down')"); [ "$r" = "ALREADY_RATED" ] && ok "rated once" || bad "rate twice: $r"
r=$(as "$A3" "select public.zella_support_chat_mine() -> 'chat' ->> 'status'"); [ "$r" = "closed" ] && ok "the closed chat still shows for a day, to rate it" || bad "mine closed: $r"
r=$(as "$A3" "select (public.zella_support_chat_open(null) -> 'chat' ->> 'id') <> '$C3'"); [ "$r" = "t" ] && ok "a new chat after a closed one" || bad "new chat: $r"

# --- abuse (D-345): polite and firm, flagged, paused at the threshold; a threat is always urgent
q "insert into auth.users (id, email, invited_at) values ('${U}d1', 'rude@abuse.test', now()), ('${U}d2', 'threat@abuse.test', now()), ('${U}d3', 'mixed@abuse.test', now())" > /dev/null
as "${U}d1" "select public.zella_support_chat_open(null)" > /dev/null; CD1=$(q "select id from public.support_chats where user_id = '${U}d1'")
r=$(as "${U}d1" "select (x ->> 'answer') || '|' || (x -> 'messages' -> 1 ->> 'body') from public.zella_support_chat_send('you are useless, you idiots', null) x")
[ "$r" = "false|I want to help, but please keep this respectful. What can I help you with?" ] && ok "abuse: a polite, firm answer; the assistant is not asked" || bad "abuse reply: $r"
[ "$(q "select flag from public.support_chat_messages where chat_id = '$CD1' and sender_kind = 'customer'")" = "abusive" ] && ok "abuse: the message is flagged and kept" || bad "abuse flag"
as "${U}d1" "select public.zella_support_chat_send('shut up', null)" > /dev/null
[ "$(q "select status || ',' || abuse_count from public.support_chats where id = '$CD1'")" = "assistant,2" ] && ok "abuse: still with the assistant below the threshold" || bad "abuse two"
as "${U}d1" "select public.zella_support_chat_send('screw you', null)" > /dev/null
[ "$(q "select status || ',' || escalation_reason || ',' || critical from public.support_chats where id = '$CD1'")" = "waiting,abusive_language,false" ] && ok "abuse: the third pauses replies and marks the chat for the team, not critical" || bad "abuse three: $(q "select status || ',' || coalesce(escalation_reason,'') from public.support_chats where id = '$CD1'")"
[ "$(q "select severity from public.platform_alerts where dedupe_key = '$CD1' and status = 'open'")" = "warning" ] && ok "abuse: a heads up, not urgent" || bad "abuse alert"
[ "$(q "select count(*) from public.support_chat_messages where chat_id = '$CD1' and body like 'I''m pausing my replies here.%'")" = "1" ] && ok "abuse: the pause is said politely" || bad "abuse pause line"
as "${U}d2" "select public.zella_support_chat_open(null)" > /dev/null; CD2=$(q "select id from public.support_chats where user_id = '${U}d2'")
as "${U}d2" "select public.zella_support_chat_send('I know where you live', null)" > /dev/null
[ "$(q "select escalation_reason || ',' || critical from public.support_chats where id = '$CD2'")" = "critical_threat,true" ] && [ "$(q "select severity from public.platform_alerts where dedupe_key = '$CD2' and status = 'open'")" = "urgent" ] && ok "a threat: the team at once, urgent" || bad "threat"
[ "$(q "select flag from public.support_chat_messages where chat_id = '$CD2' and sender_kind = 'customer'")" = "threat" ] && ok "a threat is flagged" || bad "threat flag"
as "${U}d3" "select public.zella_support_chat_open(null)" > /dev/null; CD3=$(q "select id from public.support_chats where user_id = '${U}d3'")
as "${U}d3" "select public.zella_support_chat_send('you idiots charged me twice', null)" > /dev/null
[ "$(q "select escalation_reason || ',' || critical || ',' || abuse_count from public.support_chats where id = '$CD3'")" = "critical_billing,true,1" ] && ok "abuse with a billing problem: critical billing, the abuse flagged too" || bad "mixed: $(q "select escalation_reason || ',' || critical || ',' || abuse_count from public.support_chats where id = '$CD3'")"
q "insert into auth.users (id, email, invited_at) values ('${U}d4', 'model@abuse.test', now())" > /dev/null
as "${U}d4" "select public.zella_support_chat_open(null)" > /dev/null; CD4=$(q "select id from public.support_chats where user_id = '${U}d4'")
as "${U}d4" "select public.zella_support_chat_send('you are all clowns', null)" > /dev/null
TD4=$(srv "select public.zella_support_assistant_claim('${U}d4') ->> 'token'")
srv "select public.zella_support_assistant_report('$CD4', '$TD4', '{\"kind\": \"abusive\"}')" > /dev/null
[ "$(q "select flag from public.support_chat_messages where chat_id = '$CD4' and sender_kind = 'customer'")" = "abusive" ] && [ "$(q "select abuse_count from public.support_chats where id = '$CD4'")" = "1" ] && ok "abuse as the model reads it: the same handling" || bad "model abuse"

# --- the assistant's settings, from the admin dashboard (D-346); the protected rules are not settings
r=$(as "$SUP" "select public.zella_admin_assistant_settings() ->> 'abuse_threshold'"); [ "$r" = "3" ] && ok "settings: the defaults" || bad "settings get: $r"
r=$(as "$SUP" "select public.zella_admin_assistant_settings_save('{\"greeting\": \"Hello from Zella Voice. Ask me anything.\"}') ->> 'greeting'"); [ "$r" = "Hello from Zella Voice. Ask me anything." ] && ok "settings: support changes the greeting" || bad "greeting: $r"
q "insert into auth.users (id, email, invited_at) values ('${U}d5', 'greet@settings.test', now())" > /dev/null
r=$(as "${U}d5" "select public.zella_support_chat_open(null) -> 'messages' -> 0 ->> 'body'"); [ "$r" = "Hello from Zella Voice. Ask me anything." ] && ok "settings: a new chat uses the new greeting" || bad "new greeting: $r"
r=$(as "$SUP" "select public.zella_admin_assistant_settings_save('{\"ai_label\": false}')"); [ "$r" = "PROTECTED" ] && ok "settings: the AI label can't be turned off" || bad "protected: $r"
r=$(as "$SUP" "select public.zella_admin_assistant_settings_save('{\"other_business_rule\": false}')"); [ "$r" = "PROTECTED" ] && ok "settings: the no-other-business rule can't be turned off" || bad "protected 2: $r"
r=$(as "$SUP" "select public.zella_admin_assistant_settings_save('{\"support_chat_live\": true}')"); [ "$r" = "PROTECTED" ] && ok "settings: the live switch is not a setting here (NN-3)" || bad "switch: $r"
r=$(as "$SUP" "select public.zella_admin_assistant_settings_save('{\"abuse_threshold\": 50}')"); [ "$r" = "BAD_SETTING" ] && ok "settings: values checked" || bad "bad value: $r"
q "insert into public.ai_model_choices (setting_key, value, reason) values ('review_ai_model', 'model-listed', 'test') on conflict do nothing" > /dev/null
r=$(as "$SUP" "select public.zella_admin_assistant_settings_save('{\"model\": \"model-listed\"}')"); [ "$r" = "OWNER_ONLY" ] && ok "settings: only a Zella Voice owner picks the model" || bad "model support: $r"
r=$(as "$OWNER" "select public.zella_admin_assistant_settings_save('{\"model\": \"model-unlisted\"}')"); [ "$r" = "BAD_SETTING" ] && ok "settings: only a model on the platform's list" || bad "model unlisted: $r"
r=$(as "$OWNER" "select public.zella_admin_assistant_settings_save('{\"model\": \"model-listed\"}') ->> 'model'"); [ "$r" = "model-listed" ] && ok "settings: the owner picks a listed model" || bad "model owner: $r"
[ "$(q "select count(*) from public.audit_logs where action = 'support_assistant.setting'")" = "2" ] && ok "settings: every change is audited" || bad "settings audit: $(q "select count(*) from public.audit_logs where action = 'support_assistant.setting'")"
as "$SUP" "select public.zella_admin_assistant_settings_save('{\"critical_rules\": {\"billing\": false}}')" > /dev/null
q "insert into auth.users (id, email, invited_at) values ('${U}d6', 'toggle@settings.test', now())" > /dev/null
as "${U}d6" "select public.zella_support_chat_open(null)" > /dev/null
r=$(as "${U}d6" "select x ->> 'answer' from public.zella_support_chat_send('I was charged twice', null) x"); [ "$r" = "true" ] && ok "settings: billing switched off goes to the assistant" || bad "toggle: $r"
r=$(as "${U}d6" "select x -> 'chat' ->> 'status' from public.zella_support_chat_send('card 4242 4242 4242 4242', null) x"); [ "$r" = "waiting" ] && ok "settings: card numbers stay protected" || bad "card protected: $r"
as "$SUP" "select public.zella_admin_assistant_settings_save('{\"critical_rules\": {\"billing\": true}}')" > /dev/null
q "update public.platform_settings set value = '\"model-test\"' where key = 'support_chat_ai_model'" > /dev/null

# --- the help library, from the admin dashboard (D-346)
ART=$(as "$SUP" "select x -> 'article' ->> 'id' from public.zella_admin_help_article_save(null, 'gift-cards', 'billing', 'everyone', 'Gift cards', 'Zella Voice does not sell gift cards.', 'Owner, test') x")
[ -n "$ART" ] && [ "$(q "select status || ',' || (title is null) from public.help_articles where id = '$ART'")" = "draft,true" ] && ok "library: support writes a draft" || bad "draft: $ART"
q "insert into auth.users (id, email, invited_at) values ('${U}d7', 'library@help.test', now())" > /dev/null
as "${U}d7" "select public.zella_support_chat_open(null)" > /dev/null; as "${U}d7" "select public.zella_support_chat_send('Do you sell gift cards?', null)" > /dev/null
CL7=$(srv "select public.zella_support_assistant_claim('${U}d7')")
[ "$(jq '[.articles[] | select(.slug == "gift-cards")] | length' <<< "$CL7")" = "0" ] && ok "library: a draft never reaches the assistant" || bad "draft in claim"
[ "$(jq '[.articles[] | select(.title == null or .body == null)] | length' <<< "$CL7")" = "0" ] && [ "$(jq '.articles | length' <<< "$CL7")" -ge 10 ] && ok "library: the claim carries the published articles" || bad "claim articles"
[ "$(jq '[.articles[] | select(.slug == "texting-registration")] | length' <<< "$CL7")" = "0" ] && ok "library: an article for live businesses is not given to a sign-up" || bad "audience"
r=$(as "$SUP" "select public.zella_admin_help_article_publish('$ART')"); [ "$r" = "OWNER_ONLY" ] && ok "library: only a Zella Voice owner publishes" || bad "publish support: $r"
r=$(as "$OWNER" "select x -> 'article' ->> 'status' from public.zella_admin_help_article_publish('$ART') x"); [ "$r" = "published" ] && ok "library: the owner publishes" || bad "publish: $r"
q "update public.support_chats set claim_token = null where user_id = '${U}d7'" > /dev/null
[ "$(srv "select jsonb_path_exists(public.zella_support_assistant_claim('${U}d7'), '\$.articles[*] ? (@.slug == \"gift-cards\")')")" = "t" ] && ok "library: a published article reaches the assistant" || bad "published in claim"
as "$SUP" "select public.zella_admin_help_article_save('$ART', null, 'billing', 'everyone', 'Gift cards', 'Changed draft words.', null)" > /dev/null
[ "$(q "select body || '|' || draft_body from public.help_articles where id = '$ART'")" = "Zella Voice does not sell gift cards.|Changed draft words." ] && ok "library: editing a published article keeps the published words until Publish" || bad "draft over published"
V1=$(q "select id from public.help_article_versions where article_id = '$ART' and action = 'published'")
r=$(as "$SUP" "select x -> 'article' ->> 'draft_body' from public.zella_admin_help_article_restore('$ART', '$V1') x"); [ "$r" = "Zella Voice does not sell gift cards." ] && ok "library: Restore brings a version back into the draft" || bad "restore: $r"
r=$(as "$SUP" "select public.zella_admin_help_article_save(null, 'bad-card', 'billing', 'everyone', 'Bad', 'Pay with 4242 4242 4242 4242', null)"); [ "$r" = "BAD_ARTICLE" ] && ok "library: a card number never goes in" || bad "bad article: $r"
r=$(as "$BILL" "select public.zella_admin_help_articles('all', null, null)"); [ "$r" = "NOT_ALLOWED" ] && ok "library: needs support.manage" || bad "library perm: $r"
as "$OWNER" "select public.zella_admin_help_article_archive('$ART')" > /dev/null
q "update public.support_chats set claim_token = null where user_id = '${U}d7'" > /dev/null
[ "$(srv "select jsonb_path_exists(public.zella_support_assistant_claim('${U}d7'), '\$.articles[*] ? (@.slug == \"gift-cards\")')")" = "f" ] && ok "library: an archived article leaves the assistant" || bad "archived in claim"
[ "$(q "select count(*) from public.help_article_versions where article_id = '$ART'")" = "5" ] && [ "$(q "select count(*) from public.audit_logs where entity_id = '$ART'")" = "5" ] && ok "library: every change is kept and audited" || bad "versions: $(q "select count(*) from public.help_article_versions where article_id = '$ART'")"

# --- isolation (D-344): the assistant's claim holds only the person's own sign-up
r=$(srv "select public.zella_support_assistant_claim('$A4')::text")
grep -q "Example Cool Air\|0199\|sam@coolair" <<< "$r" && bad "the claim holds another business" || ok "isolation: the claim holds nothing about another business"

# --- the business panel
CL2=$(q "insert into public.support_chats (user_id, business_id, surface, status, escalation_reason, critical, escalated_at) values ('$A2', null, 'crm', 'closed', null, false, null) returning id" 2>&1 | head -1)
q "update public.support_chats set business_id = '$B2' where id = '$C2'" > /dev/null
q "insert into public.calls (business_id, direction, status, from_number, to_number) values ('$B2', 'inbound', 'completed', '+14155550111', '+14155550199'), ('$B2', 'inbound', 'completed', '+14155550112', '+14155550199')" > /dev/null 2>&1
CTX=$(as "$OWNER" "select public.zella_admin_support_chat_context('$C2')")
[ "$(jq -r '.header.business + "|" + .header.state + "|" + (.ava.number_last4 // "") + "|" + (.activity.calls_7_days | tostring)' <<< "$CTX")" = "Example Cool Air|live|0199|2" ] && ok "panel: the business, live, the number's last 4, calls as a count" || bad "panel: $(jq -c '{h: .header, a: .ava, c: .activity.calls_7_days}' <<< "$CTX")"
grep -qE '\+1415|555011' <<< "$CTX" && bad "panel shows a full phone number" || ok "panel: no full phone numbers, no callers"
CTXS=$(as "$SUP" "select public.zella_admin_support_chat_context('$C1')")
[ "$(jq -r '[.billing.locked, .ava.locked, (.signup.locked // false)] | map(tostring) | join(",")' <<< "$CTXS")" = "true,true,false" ] && ok "panel: billing and Ava locked for support, the sign-up shown" || bad "panel locks: $(jq -c '{b: .billing, a: .ava, s: .signup}' <<< "$CTXS")"
[ "$(jq -r '.header.plan.tier + "|" + .header.state + "|" + .header.email' <<< "$CTXS")" = "nova|signing_up|al•••@examplepipe.test" ] || [ "$(jq -r '.header.plan.tier + "|" + .header.state' <<< "$CTXS")" = "nova|signing_up" ] && ok "panel: the sign-up's plan and state, the email masked" || bad "panel header: $(jq -c .header <<< "$CTXS")"
jq -e '.header.email | test("alex@")' <<< "$CTXS" > /dev/null && bad "panel email not masked" || ok "panel: the email is masked"
r=$(as "$BILL" "select public.zella_admin_support_chat_context('$C1')"); [ "$r" = "NOT_ALLOWED" ] && ok "panel: needs support.manage" || bad "panel perm: $r"

# --- rate limits
q "insert into auth.users (id, email) values ('${U}e1', 'loop@limit.test')" > /dev/null
as "${U}e1" "select public.zella_support_chat_open(null)" > /dev/null
q "update public.support_chats set status = 'waiting', escalation_reason = 'asked_for_person', escalated_at = now() where user_id = '${U}e1'" > /dev/null
for i in $(seq 1 20); do as "${U}e1" "select public.zella_support_chat_send('message $i', null)" > /dev/null; done
r=$(as "${U}e1" "select public.zella_support_chat_send('message 21', null)"); [ "$r" = "RATE_LIMITED" ] && ok "at most 20 messages in 10 minutes" || bad "message limit: $r"
q "update public.support_chats set status = 'closed', closed_at = now(), closed_by = 'customer' where user_id = '${U}e1';
   insert into public.support_chats (user_id, status, closed_at, closed_by) select '${U}e1', 'closed', now(), 'customer' from generate_series(1, 4)" > /dev/null
r=$(as "${U}e1" "select public.zella_support_chat_open(null)"); [ "$r" = "RATE_LIMITED" ] && ok "at most 5 new chats a day" || bad "chat limit: $r"

# --- the sweep and removal
q "update public.support_chats set last_message_at = now() - interval '25 hours' where id = '$C4' or user_id = '$A5'" > /dev/null
OLD=$(q "insert into public.support_chats (user_id, status, closed_at, closed_by, created_at) values ('$A5', 'closed', now() - interval '13 months', 'team', now() - interval '13 months') returning id" | head -1)
q "update public.support_chats set status = 'assistant', escalation_reason = null where id = '$C4'" > /dev/null
r=$(srv "select public.zella_support_chat_sweep()::text"); [ "$(jq -r '.deleted' <<< "$r")" = "1" ] && ok "sweep: a chat closed over a year ago is deleted" || bad "sweep delete: $r"
[ "$(q "select status from public.support_chats where id = '$C4'")" = "closed" ] && ok "sweep: an assistant chat quiet for 24 hours closes" || bad "sweep quiet"
[ "$(q "select status from public.support_chats where id = '$C5'")" = "team" ] && ok "sweep: a chat with the team stays open for 7 days" || bad "sweep team"
q "delete from public.signup_applications where user_id = '$A1'" > /dev/null
[ "$(q "select count(*) from public.support_chats where id = '$C1'")" = "0" ] && [ "$(q "select count(*) from public.support_chat_messages where chat_id = '$C1'")" = "0" ] && ok "a removed sign-up removes its chats and messages" || bad "cascade"

# --- many people at once: 60 people open a chat and send 3 messages each, in parallel
q "insert into auth.users (id, email) select ('5c000000-0000-0000-0000-00000000' || lpad(to_hex(4096 + g), 4, '0'))::uuid, 'load' || g || '@load.test' from generate_series(1, 60) g" > /dev/null
pids=()
for g in $(seq 1 60); do
  id="5c000000-0000-0000-0000-00000000$(printf '%04x' $((4096 + g)))"
  ( for k in 1 2 3; do as "$id" "select public.zella_support_chat_open(null); select public.zella_support_chat_send('question $k from $g', null)" > /dev/null; done ) &
  pids+=($!)
done
for p in "${pids[@]}"; do wait "$p"; done
r=$(q "select count(*) || ',' || count(distinct user_id) || ',' || sum(n) from (select c.user_id, (select count(*) from public.support_chat_messages m where m.chat_id = c.id and m.sender_kind = 'customer') n
        from public.support_chats c join auth.users u on u.id = c.user_id where u.email like '%@load.test') x")
[ "$r" = "60,60,180" ] && ok "60 people at once: one chat each, every message kept" || bad "load: $r"

# --- the rollback refuses while in use
r=$("${P[@]}" -f "$RB" 2>&1 | pick); [ "$r" = "ROLLBACK_IN_USE" ] && ok "rollback refused while the chat is on" || bad "rollback on: $r"
q "update public.platform_settings set value = 'false'::jsonb where key = 'support_chat_live'" > /dev/null
r=$("${P[@]}" -f "$RB" 2>&1 | pick); [ "$r" = "ROLLBACK_IN_USE" ] && ok "rollback refused while chats exist" || bad "rollback chats: $r"
q "delete from public.support_chats" > /dev/null
r=$("${P[@]}" -f "$RB" 2>&1 | pick); [ "$r" = "ROLLBACK_IN_USE" ] && ok "rollback refused while a help article was changed in the admin dashboard" || bad "rollback articles: $r"

echo "passed $passes, failed $fails"
[ "$fails" = 0 ]
