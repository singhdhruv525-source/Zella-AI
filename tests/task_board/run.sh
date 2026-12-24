#!/usr/bin/env bash
# The CRM's Tasks board (sql/zella_task_board.sql, 24 Dec 2026) on an ISOLATED copy of production's schema
# (tests/lib/build_live.sh), never production (QA-1). Made up people and businesses only (SEC-4). Nothing is sent and no AI is
# asked: the receptionist's tool is called as its worker would. BEFORE=1 runs the same checks with a file that changes nothing.
# Checks: old and new tasks from a call know their call; changing, notes, adding, reopening and finishing for every role and two
# businesses; two people at the same moment; the story, and who sees a call in it; "Zella Voice" for our own people; the
# receptionist's task from a text; erasure, merge, purge, payment stop, overdue notices, export; read committed only, twice,
# rollback exact, twice, apply again; drift refused both ways.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"; N=zella_task_board
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=ztaskboard_$$; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zlive}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
T=$(mktemp -d); P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists $DB with (force)" > /dev/null 2>&1; rm -rf "$T"' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" --until "$N" > "$T/build" 2>&1 || { echo "FAIL build: $(tail -1 "$T/build")"; exit 1; }
listed() { sed -e 's/#.*//' "$REPO/sql/MANIFEST" | awk '{print $1}' | grep -xF -- "$1" > /dev/null; }
for d in zella_support_identity_hidden zella_task_title_number zella_crm_messages; do
  listed "$d" || "${P[@]}" -f "$REPO/sql/$d.sql" > "$T/dep" 2>&1 || { echo "FAIL $d: $(tail -1 "$T/dep")"; exit 1; }; done
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
is() { [ "$2" = "$3" ] && ok "$1" || bad "$1: got '${2:0:300}', expected '${3:0:200}'"; }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1"; }
code() { sed -nE 's/^(psql:[^:]*:[0-9]+: )?ERROR: +([A-Z_]+|permission denied|function [a-z_.]+|column "[a-z_]+").*/\2/p' | head -1; }
F="$REPO/sql/$N.sql"; RB="$REPO/sql/rollback/${N}_rollback.sql"
if [ "${BEFORE:-0}" = 1 ]; then printf 'begin;\ncommit;\n' > "$T/noop.sql"; F=$T/noop.sql; fi
A=5d800000-0000-4000-8000-0000000000a1; B=5d800000-0000-4000-8000-0000000000b1; U=5d800000-0000-4000-8000-0000000001; C=5d800000-0000-4000-8000-0000000002
V=5d800000-0000-4000-8000-0000000003; L=5d800000-0000-4000-8000-0000000004; K=5d800000-0000-4000-8000-0000000005; I=5d800000-0000-4000-8000-0000000006
# A: 01 owner, 02 Admin, 03 manager, 04 and 06 staff, 05 viewer, 07 a manager who is also Zella Voice staff, 10 a member who left; B: 09 owner; 08 nobody
q "set session_replication_role = replica;
 insert into auth.users (id, email, email_confirmed_at) select ('$U' || lpad(n::text, 2, '0'))::uuid, 'person' || n || '@board.test', now() from generate_series(1, 10) n;
 insert into public.profiles (id, first_name, last_name) select ('$U' || lpad(n::text, 2, '0'))::uuid, 'Person', 'N' || n from generate_series(1, 10) n on conflict (id) do update set first_name = excluded.first_name, last_name = excluded.last_name;
 insert into public.businesses (id, name, timezone, is_active, onboarding_status, industry_id) select v.id::uuid, v.n, 'America/New_York', true, 'active', (select industry_id from public.industry_modules where slug = 'calls' and is_active limit 1) from (values ('$A', 'Maple Test Salon'), ('$B', 'Birch Test Salon')) v(id, n);
 insert into public.business_members (business_id, user_id, role, status) values ('$A','${U}01','owner','active'), ('$A','${U}02','admin','active'), ('$A','${U}03','manager','active'),
   ('$A','${U}04','staff','active'), ('$A','${U}05','viewer','active'), ('$A','${U}06','staff','active'), ('$A','${U}07','manager','active'), ('$A','${U}10','staff','suspended'), ('$B','${U}09','owner','active');
 insert into public.platform_admins (user_id, role, is_active) values ('${U}07', 'support_admin', true);
 insert into public.customers (id, business_id, first_name, last_name, phone) values ('${C}01','$A','Ana','Example','+15555550101'), ('${C}02','$A','Ben','Example','+15555550102'), ('${C}03','$A','Bea','Example','+15555550103'), ('${C}09','$B','Ana','Other','+15555550109');
 insert into public.conversations (id, business_id, customer_id, channel, status, ai_handled, last_message_at, last_inbound_at) values ('${V}01','$A','${C}01','sms','open',true,now(),now()), ('${V}02','$A','${C}02','sms','open',true,now(),now()), ('${V}09','$B','${C}09','sms','open',true,now(),now());
 insert into public.conversation_messages (conversation_id, business_id, sender_type, message_type, content, created_at) values
   ('${V}01','$A','customer','text','Hello', now() - interval '3 hours'), ('${V}01','$A','customer','text','Do you have the blue one?', now() - interval '2 hours'), ('${V}01','$A','ai','text','I''ll pass that on.', now() - interval '119 minutes');
 insert into public.calls (id, business_id, customer_id, status, direction, started_at, duration_seconds, summary, created_at) values
   ('${L}01','$A','${C}01','completed','inbound','2026-12-20 15:00Z', 95, 'Wants a quote for the wall.', '2026-12-20 15:00Z'), ('${L}09','$B','${C}09','completed','inbound','2026-12-20 15:00Z', 30, 'Theirs.', '2026-12-20 15:00Z');
 insert into public.crm_tasks (id, business_id, customer_id, title, source, entity_id, assigned_to, due_at) values
   ('${K}01','$A','${C}01','Call follow up: the wall','ai','${L}01',null,'2026-12-24 20:00Z'), ('${K}02','$A',null,'Theirs by mistake','ai','${L}09',null,null),
   ('${K}03','$A',null,'Not from a call','automation','${L}01',null,null), ('${K}04','$A',null,'Staff one''s','staff',null,'${U}04',null), ('${K}05','$A',null,'Staff two''s','staff',null,'${U}06',null), ('${K}09','$B',null,'Theirs','staff',null,null,null);
 insert into public.business_modules (business_id, module_id, enabled) select b.id, m.id, true from public.businesses b join public.industry_modules m on m.industry_id = b.industry_id and m.slug = 'calls' where b.id in ('$A', '$B') on conflict do nothing" > /dev/null || { echo "FAIL fixtures"; exit 1; }

jwt() { echo "{\"sub\":\"$U$1\",\"role\":\"authenticated\",\"aal\":\"${AAL:-aal2}\"}"; }
as() { "${P[@]}" -c "set client_min_messages = warning" -c begin -c "select set_config('request.jwt.claims', '$(jwt "$1")', true)" -c "set local role ${ROLE:-authenticated}" -c "$2" ${3:+-c "$3"} -c "${END:-commit}" 2>&1 | grep -v '^{"sub"'; }
said() { local o; o=$(cat); [[ "$o" == *ERROR* ]] && code <<< "$o" || echo "$o"; }
change() { as "$1" "select t ->> '${4:-priority}' from public.zella_task_change('$K$2', '$3') t" | said; }
note() { as "$1" "select n ->> 'text' from public.zella_task_note('$K$2', '$3') n" | said; }
add() { as "$1" "select public.zella_task_add('${3:-$A}', '$2') is not null" | said; }
story() { as "$1" "select s ${3:-} from public.zella_task_story('$K$2') s" | said; }
row() { q "select $2 from public.crm_tasks where id = '$K$1'"; }
settle() { local i; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and $1")" != 0 ] && { echo yes; return; }; sleep 0.05; done; echo no; }
SNAP="select md5(string_agg(x, E'\n' order by x)) from (
 select 'f ' || p.oid::regprocedure || ' ' || md5(pg_get_functiondef(p.oid)) || coalesce(p.proacl::text, '') || coalesce(obj_description(p.oid), '') x from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind in ('f', 'p')
 union all select 'c ' || conrelid::regclass || conname || pg_get_constraintdef(oid) from pg_constraint where connamespace = 'public'::regnamespace
 union all select 'i ' || indexrelid::regclass || pg_get_indexdef(indexrelid) from pg_index join pg_class k on k.oid = indexrelid where k.relnamespace = 'public'::regnamespace
 union all select 'k ' || attname || atttypid::regtype || attnotnull || coalesce(col_description(attrelid, attnum), '') from pg_attribute where attrelid = 'public.crm_tasks'::regclass and attnum > 0 and not attisdropped
 union all select 't ' || tgrelid::regclass || pg_get_triggerdef(oid) from pg_trigger where not tgisinternal
 union all select 'a ' || migration || signature || definition_md5 from public.zella_function_archive) t"
S0=$(q "$SNAP"); q "select string_agg(pg_get_functiondef(oid), ';' || E'\n') from pg_proc where pronamespace = 'public'::regnamespace and proname in ('zella_approval_ok', 'zella_payment_stop_note')" > "$T/orig"

is "refuses repeatable read" "$(PGOPTIONS="-c default_transaction_isolation=repeatable\\ read" "${P[@]}" -f "$F" 2>&1 | code)" ISOLATION_REQUIRED
"${P[@]}" -f "$F" > "$T/apply" 2>&1 && ok "applies" || bad "applies: $(tail -1 "$T/apply")"
S1=$(q "$SNAP"); "${P[@]}" -f "$F" > "$T/apply" 2>&1; is "applies again, changing nothing" "$(q "$SNAP")" "$S1"

# 1. where a task came from
is "a task the receptionist made from a call knows it; never another business's call, nor another kind of task" "$(q "select string_agg(right(id::text, 2) || right(coalesce(call_id::text, '-'), 2), ' ' order by id) from public.crm_tasks where entity_id is not null" 2>&1)" "0101 02- 03-"
q "insert into public.call_insights (business_id, call_id, status) values ('$A', '${L}01', 'processing')" > /dev/null 2>&1 || q "update public.call_insights set status = 'processing' where call_id = '${L}01'" > /dev/null
is "a call report's new follow up too" "$(q "select public.zella_save_call_insight('${L}01', '{\"intent\": \"question\", \"summary\": \"Asked about parking.\", \"unresolved\": [{\"kind\": \"question\", \"text\": \"Is there parking\"}]}') ->> 'tasks'") $(q "select right(call_id::text, 2) from public.crm_tasks where title = 'Call follow up: Is there parking'" 2>&1)" "1 01"
is "a link to another business's call or conversation is refused" "$(q "update public.crm_tasks set call_id = '${L}09' where id = '${K}04'" 2>&1 | grep -c crm_tasks_call_same_biz) $(q "update public.crm_tasks set conversation_id = '${V}09' where id = '${K}04'" 2>&1 | grep -c crm_tasks_conversation_same_biz)" "1 1"

# 2. who may change, note, finish, open again
for x in 01 02 03; do is "person $x (owner, Admin, manager) changes anyone's" "$(change "$x" 05 '{"priority": "high"}')" high; done
is "staff change their own and nobody's, never someone else's" "$(change 04 04 '{"priority": "high"}') $(change 04 01 '{"priority": "urgent"}') $(change 04 05 '{"priority": "high"}')" "high urgent NOT_YOURS"
is "staff never take a task, give theirs away or let go of it (D-91); sending who has it already is nothing" "$(change 04 03 "{\"assigned_to\": \"${U}04\"}") $(change 04 04 "{\"assigned_to\": \"${U}06\"}") $(change 04 04 '{"assigned_to": null}') $(change 04 04 "{\"assigned_to\": \"${U}04\", \"priority\": \"high\"}")" "NOT_YOURS NOT_YOURS NOT_YOURS high"
is "a manager gives it to someone, or to nobody" "$(change 03 03 "{\"assigned_to\": \"${U}06\"}" assigned_to)$(change 03 03 '{"assigned_to": null}' assigned_to)" "${U}06"
is "not to a viewer, someone who left, or someone of another business" "$(change 03 03 "{\"assigned_to\": \"${U}05\"}") $(change 03 03 "{\"assigned_to\": \"${U}10\"}") $(change 03 03 "{\"assigned_to\": \"${U}09\"}")" "BAD_INPUT BAD_INPUT BAD_INPUT"
for x in 05 08 09; do is "person $x (viewer, nobody, another business) can't do any of it" "$(change "$x" 01 '{"priority": "high"}') $(note "$x" 01 Hi) $(as "$x" "select public.zella_task_reopen('${K}01')" | said) $(as "$x" "select public.zella_complete_task('${K}01')" | said) $(add "$x" '{"title": "x"}')" "NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED"; done
is "a task that isn't there answers the same" "$(change 01 99 '{"priority": "high"}')" NOT_ALLOWED
is "anon runs none; the server's key neither; the helpers are nobody's" "$(q "select string_agg(distinct x, ' ' order by x) from (select has_function_privilege('anon', p.oid, 'execute')::text || has_function_privilege('service_role', p.oid, 'execute')::text || has_function_privilege('authenticated', p.oid, 'execute')::text || (p.proname in ('zella_task_change','zella_task_note','zella_task_add','zella_task_reopen','zella_task_story'))::text x from (select oid, proname from pg_proc where pronamespace = 'public'::regnamespace and proname like 'zella\_task\_%' and proname <> 'zella_task_title_number') p) y" 2>&1 | head -1)" "falsefalsefalsefalse falsefalsetruetrue"
is "nobody writes the table themselves" "$(as 01 "update public.crm_tasks set notes = '[]' where id = '${K}01'" | said)" "permission denied"
q "insert into auth.mfa_factors (id, user_id, status, factor_type, created_at, updated_at) values (gen_random_uuid(), '${U}02', 'verified', 'totp', now(), now())" > /dev/null
is "someone with two step sign in who hasn't given their code yet is refused" "$(AAL=aal1 change 02 01 '{"priority": "high"}') $(AAL=aal1 story 02 01) $(AAL=aal1 add 02 '{"title": "x"}')" "MFA_REQUIRED MFA_REQUIRED MFA_REQUIRED"
is "nor can they finish or cancel one: it stays open" "$(AAL=aal1 as 02 "select public.zella_complete_task('${K}01')" | said) $(AAL=aal1 as 02 "select public.zella_complete_task('${K}01', true)" | said) $(row 01 status)" "MFA_REQUIRED MFA_REQUIRED open"

# 3. changing its time
DUE=$(q "select to_char(now() at time zone 'UTC' + interval '2 days', 'YYYY-MM-DD') || 'T21:00:00Z'")
q "update public.crm_tasks set overdue_notified_at = now(), escalated_at = now() where id = '${K}01'" > /dev/null
is "another day: a new overdue notice when it comes to that" "$(change 01 01 "{\"due_at\": \"$DUE\"}" due_at | cut -c1-10) $(row 01 "overdue_notified_at is null and escalated_at is null")" "${DUE:0:10} t"
is "only what was sent changes; null empties the time" "$(row 01 priority) $(change 01 01 '{"due_at": null}' due_at)$(row 01 "due_at is null")" "urgent t"
for x in '{}' '[]' 'null' '{"title": "x"}' '{"priority": null}' '{"priority": "low"}' '{"due_at": "tomorrow"}' '{"due_at": "2026-12-25T10:00:00"}' '{"due_at": "2026-13-45T10:00:00Z"}' '{"due_at": "2126-12-25T10:00:00Z"}' '{"due_at": 5}' '{"assigned_to": "me"}' "{\"priority\": \"normal\", \"assigned_to\": \"${U}99\"}"; do is "refused: $x" "$(change 01 01 "$x")" BAD_INPUT; done
is "and nothing of a refused change stays" "$(row 01 "priority || coalesce(assigned_to::text, '-')")" "urgent-"
is "overdue notices still go out, once for each time" "$(change 03 04 "{\"due_at\": \"$(q "select to_char((now() - interval '3 hours') at time zone 'UTC', 'YYYY-MM-DD\"T\"HH24:MI:SS\"Z\"')")\"}" id > /dev/null; for i in 1 2; do q "select public.zella_check_overdue_tasks()" > /dev/null; done; q "select count(*) from public.staff_notifications where entity_id = '${K}04' and kind = 'task_overdue' and user_id = '${U}04'")" 1

# 4. notes
is "a note, with who and when" "$(note 04 01 "  Called, no answer.  ")/$(row 01 "(notes #>> '{0,by_name}') || (notes #>> '{0,by}' = '${U}04') || jsonb_array_length(notes)")" "Called, no answer./Person N4true1"
is "staff only on what they may change; empty and too long refused" "$(note 04 05 Hi) $(note 04 01 ' ') $(note 04 01 "$(printf 'x%.0s' $(seq 1001))") $(note 04 01 "$(printf 'x%.0s' $(seq 1000))" | wc -c)" "NOT_YOURS BAD_INPUT BAD_INPUT 1001"
is "at most 50" "$(q "update public.crm_tasks set notes = (select jsonb_agg(jsonb_build_object('text', n)) from generate_series(1, 50) n) where id = '${K}03'" > /dev/null; note 01 03 Hi)" TOO_MANY
is "Zella Voice staff who are on the team too are Zella Voice" "$(note 07 01 "From us" > /dev/null; row 01 "(notes #>> '{2,by_name}') || coalesce(notes #>> '{2,by}', '-')")" "Zella Voice-"

# 5. done, and open again
is "who finished it" "$(as 03 "select public.zella_complete_task('${K}05')") $(row 05 "status || right(completed_by::text, 2) || (completed_at is not null)") $(as 03 "select public.zella_complete_task('${K}05')")" "t done03true f"
is "finished by the server: nobody" "$(q "insert into public.crm_tasks (id, business_id, title) values ('${K}20', '$A', 'x')" > /dev/null; q "select public.zella_complete_task('${K}20')"; row 20 "completed_by is null")" $'t\nt'
is "a finished one can't be changed, but can have a note" "$(change 03 05 '{"priority": "normal"}') $(note 03 05 "Paid")" "TASK_CLOSED Paid"
is "staff can't open someone else's again; its person can, once" "$(as 04 "select public.zella_task_reopen('${K}05')" | said) $(as 06 "select public.zella_task_reopen('${K}05')") $(as 06 "select public.zella_task_reopen('${K}05')") $(row 05 "status || (completed_at is null and completed_by is null)")" "NOT_YOURS t f opentrue"
q "insert into public.crm_tasks (id, business_id, customer_id, kind, title, status) values ('${K}21', '$A', '${C}02', 'overdue_contact', 'Call them', 'done'), ('${K}22', '$A', '${C}02', 'overdue_contact', 'Call them', 'open')" > /dev/null
is "not when the same reminder is open already" "$(as 01 "select public.zella_task_reopen('${K}21')" | said)" ALREADY_OPEN

# 6. two people at the same moment
two() { # a, its change, b, its change: a holds the row; prints whether b waited, then b's answer
  (END=commit as "$1" "select public.zella_task_change('${K}04', '$2') is not null" "select pg_sleep(1)" > /dev/null) & local h=$!; settle "wait_event = 'PgSleep'" > /dev/null
  (change "$3" 04 "$4" > "$T/b") & local g=$!; local w; w=$(settle "wait_event_type = 'Lock'"); wait $h $g; echo "$w $(cat "$T/b")"; }
is "different things: both stay" "$(two 01 '{"due_at": null}' 02 '{"priority": "urgent"}') $(row 04 "due_at is null and priority = 'urgent'")" "yes urgent t"
is "given to someone else meanwhile: staff are answered by that" "$(two 01 "{\"assigned_to\": \"${U}06\"}" 04 '{"priority": "normal"}') $(row 04 "priority || right(assigned_to::text, 2)")" "yes NOT_YOURS urgent06"
(as 01 "select public.zella_task_note('${K}04', 'one') is not null" "select pg_sleep(1)" > /dev/null) & h=$!; settle "wait_event = 'PgSleep'" > /dev/null; note 02 04 two > /dev/null; wait $h
is "two notes: both stay, in order" "$(row 04 "(notes #>> '{0,text}') || ' ' || (notes #>> '{1,text}')")" "one two"

# 7. a new one
is "every role that works; an id comes back" "$(add 01 '{"title": "One"}')$(add 02 '{"title": "Two"}')$(add 03 "{\"title\": \"Three\", \"assigned_to\": \"${U}04\", \"priority\": \"high\", \"due_at\": \"$DUE\"}")$(add 04 "{\"title\": \"Four\", \"assigned_to\": \"${U}04\"}")" tttt
is "from a conversation: it is about that customer" "$(add 04 "{\"title\": \"  Set aside   the blue one \", \"conversation_id\": \"${V}01\"}") $(q "select right(customer_id::text, 2) || right(conversation_id::text, 2) || source from public.crm_tasks where title = 'Set aside the blue one'")" "t 0101staff"
is "from a call" "$(add 04 "{\"title\": \"Send the quote\", \"call_id\": \"${L}01\", \"customer_id\": \"${C}01\"}") $(q "select right(customer_id::text, 2) || right(call_id::text, 2) from public.crm_tasks where title = 'Send the quote'")" "t 0101"
is "staff can't give it to someone else" "$(add 04 "{\"title\": \"x\", \"assigned_to\": \"${U}06\"}")" ASSIGN_NOT_ALLOWED
is "another business's customer, conversation or call" "$(add 01 "{\"title\": \"x\", \"customer_id\": \"${C}09\"}") $(add 01 "{\"title\": \"x\", \"conversation_id\": \"${V}09\"}") $(add 01 "{\"title\": \"x\", \"call_id\": \"${L}09\"}")" "NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED"
is "no title; two different customers; a word it doesn't know; a viewer to do it" "$(add 01 '{"title": "  "}') $(add 01 '{}') $(add 01 "{\"title\": \"x\", \"customer_id\": \"${C}02\", \"conversation_id\": \"${V}01\"}") $(add 01 '{"title": "x", "status": "done"}') $(add 01 "{\"title\": \"x\", \"assigned_to\": \"${U}05\"}") $(add 01 'null')" "EMPTY_TITLE EMPTY_TITLE BAD_INPUT BAD_INPUT BAD_INPUT BAD_INPUT"
is "a phone number moves from the title to the details" "$(add 01 '{"title": "Call 555-555-0144 back"}') $(q "select title || '/' || body from public.crm_tasks where title like 'Call % back'")" "t Call this number back/Number: 555-555-0144"
is "the old way of adding one stays" "$(as 04 "select public.zella_staff_create_task('$A', null, 'Old way') is not null")" t

# 8. the story
q "update public.crm_tasks set conversation_id = '${V}01', created_at = now() - interval '1 hour' where id = '${K}01'; insert into public.conversation_messages (conversation_id, business_id, sender_type, message_type, content) values ('${V}01','$A','customer','text','Thanks');" > /dev/null 2>&1
is "the call, for any member" "$(story 05 01 "#- '{call,at}' -> 'call'")" "{\"id\": \"${L}01\", \"seconds\": 95, \"summary\": \"Wants a quote for the wall.\"}"
is "the customer's last message before it, not the receptionist's or a later one" "$(story 04 01 "#- '{message,at}' -> 'message'")" "{\"text\": \"Do you have the blue one?\", \"channel\": \"sms\", \"conversation_id\": \"${V}01\"}"
is "what changed, newest first, by name; ours as Zella Voice" "$(change 07 01 "{\"due_at\": \"$DUE\"}" > /dev/null; as 05 "select string_agg((c ->> 'what') || ':' || (c ->> 'by_name'), ',' order by n) from public.zella_task_story('${K}01') s, jsonb_array_elements(s -> 'changes') with ordinality x(c, n)")" "due_at:Zella Voice,due_at:Person N1,due_at:Person N1,priority:Person N4"
is "who finished it, by name" "$(as 07 "select public.zella_complete_task('${K}04')" > /dev/null; story 01 04 "->> 'completed_by_name'") $(story 01 04 "->> 'completed_by' is null") $(as 03 "select public.zella_complete_task('${K}05')" > /dev/null; story 01 05 "->> 'completed_by_name'")" "Zella Voice t Person N3"
is "the newest 20 only" "$(for i in 1 2 3 4 5 6 7 8 9 10 11 12; do echo "select public.zella_task_change('${K}02', '{\"priority\": \"high\", \"due_at\": \"$DUE\"}'); select public.zella_task_change('${K}02', '{\"priority\": \"normal\", \"due_at\": null}');"; done > "$T/many"; as 01 "$(cat "$T/many")" > /dev/null; story 01 02 "-> 'changes' -> 19 is not null") $(story 01 02 "-> 'changes' -> 20 is null")" "t t"
is "without Calls, or without a link, there is no call" "$(q "update public.business_modules set enabled = false where business_id = '$A'" > /dev/null; story 01 01 "->> 'call' is null"; q "update public.business_modules set enabled = true where business_id = '$A'" > /dev/null; story 01 03 "->> 'call' is null")" $'t\nt'
is "nobody else reads it" "$(story 09 01) $(story 08 01) $(ROLE=anon story 01 01)" "NOT_ALLOWED NOT_ALLOWED permission denied"
is "the audit trail has no words of anybody" "$(q "select count(*) from public.audit_logs where entity_type = 'crm_task' and (coalesce(new_data::text, '') || coalesce(old_data::text, '')) ~* 'called|blue|wall|person n'") $(q "select count(*) > 10 from public.audit_logs where entity_type = 'crm_task'")" "0 t"

# 9. the receptionist's task from a text
q "insert into public.sms_messages (id, business_id, customer_id, conversation_id, direction, status, from_number, message_body) values ('${I}11','$A','${C}02','${V}02','inbound','received','+15555550102','Can someone hold my coat?')" > /dev/null 2>&1
q "delete from public.ai_text_replies where business_id = '$A'; insert into public.ai_text_replies (id, business_id, conversation_id, inbound_sms_id, customer_id, status, claim_token, claimed_at, claim_expires_at, attempts) values ('${I}01','$A','${V}02','${I}11','${C}02','claimed','${I}21',now(),now() + interval '4 minutes',1)" > /dev/null || bad "text fixture"
tool() { "${P[@]}" -c "set role service_role" -c "select public.zella_ai_text_tool('${I}01', '${3:-${I}21}', '${2:-team_task}', '${4:-add}', '$1') ->> 'status'" 2>&1 | said; }
is "noted once, however it is written" "$(tool '{"title": "Hold the  coat"}') $(tool '{"title": "hold the coat"}') $(q "select title || source || right(conversation_id::text, 2) || right(customer_id::text, 2) || (assigned_to is null) || priority from public.crm_tasks where conversation_id = '${V}02'")" "noted already_noted Hold the coatai0202truenormal"
is "done: the same can be asked again" "$(q "update public.crm_tasks set status = 'done' where conversation_id = '${V}02'" > /dev/null; tool '{"title": "Hold the coat"}')" noted
is "no phone number and no link in it" "$(tool '{"title": "Call (555) 555-0177 now, see https://bad.example/x"}') $(q "select title || coalesce(body, '-') from public.crm_tasks where conversation_id = '${V}02' and title like 'Call%'")" "noted Call now, see-"
is "nor one with a tab or a no-break space in it" "$(tool '{"title": "Ring 555\u00a0555\u00a00178 today"}') $(tool '{"title": "Phone 555\t555\t0179 today"}') $(q "select string_agg(title, ',' order by title) from public.crm_tasks where conversation_id = '${V}02' and title like '%today'")" "noted noted Phone today,Ring today"
is "nothing to do in it" "$(tool '{}') $(tool '{"title": "+1 555 555 0177"}') $(tool '{"title": ["x"]}') $(tool null)" "no_title no_title no_title no_title"
is "what it may say, and its log" "$("${P[@]}" -c "select public.zella_ai_text_tool('${I}01','${I}21','team_task','add','{\"title\": \"Hold the coat\"}') ->> 'say'" | grep -c "I'll pass that on") $(q "select string_agg(distinct x ->> 'tool', ',') from public.ai_text_replies, jsonb_array_elements(tool_log) x where id = '${I}01'")" "1 team_task"
is "not for a person, another claim or another action; the booking tools as before" "$(as 01 "select public.zella_ai_text_tool('${I}01','${I}21','team_task','add','{}')" | said) $(tool '{"title": "Hold it"}' team_task "${I}22") $(tool '{}' team_task "${I}21" book) $(tool '{}' booking "${I}21" book)" "permission denied CLAIM_INVALID BAD_TOOL not_allowed"
is "a person took over, or it is spam: no task" "$(q "update public.conversations set ai_handled = false where id = '${V}02'" > /dev/null; tool '{"title": "Another"}'; q "update public.conversations set ai_handled = true, spam = 'spam' where id = '${V}02'" > /dev/null; tool '{"title": "Another"}'; q "update public.conversations set spam = null where id = '${V}02'" > /dev/null)" $'team_has_it\nteam_has_it'
end() { q "select to_char(public.zella_task_day_end('$A', '$1') at time zone 'America/New_York', 'DD HH24:MI')"; }
is "no hours set: 5 pm, today or tomorrow" "$(end '2027-01-05 15:00Z') $(end '2027-01-05 23:00Z')" "05 17:00 06 17:00"
q "insert into public.business_hours (business_id, weekday, opens, closes) select '$A', d, o::time, c::time from generate_series(1, 5) d, (values ('09:00', '12:00'), ('13:00', '18:00')) h(o, c)" > /dev/null 2>&1 || q "insert into public.business_hours (business_id, weekday, opens, closes) select '$A', d, '09:00', '18:00' from generate_series(1, 5) d" > /dev/null
is "due when it closes: today, before opening, after closing, over the weekend" "$(end '2027-01-05 16:30Z') $(end '2027-01-05 10:00Z') $(end '2027-01-05 23:30Z') $(end '2027-01-09 15:00Z')" "05 18:00 05 18:00 06 18:00 11 18:00"
q "delete from public.business_hours where business_id = '$A'; insert into public.business_hours (business_id, weekday, opens, closes) select '$A', d, '18:00', '02:00' from generate_series(0, 6) d" > /dev/null
is "open past midnight" "$(end '2027-01-06 06:00Z') $(end '2027-01-06 01:00Z')" "06 02:00 06 02:00"
q "delete from public.business_hours where business_id = '$A'; insert into public.business_hours (business_id, weekday, opens, closes) select '$A', d, '00:00', '23:59' from generate_series(0, 6) d" > /dev/null
is "never closes: midnight" "$(end '2027-01-05 15:00Z')" "06 00:00"

# 10. what else touches tasks
is "a merge: tasks, notes and links follow the kept customer" "$(q "insert into public.crm_tasks (id, business_id, customer_id, title, notes, call_id) values ('${K}30','$A','${C}03','Merge me','[{\"text\": \"kept\"}]', '${L}01')" > /dev/null; as 01 "select public.zella_merge_customers('$A', '${C}02', '${C}03') ->> 'tables_skipped'" | said) $(row 30 "right(customer_id::text, 2) || (notes #>> '{0,text}') || right(call_id::text, 2)")" "[] 02kept01"
is "the call goes: the task stays, without it" "$(q "insert into public.calls (id, business_id, status, direction) values ('${L}02','$A','completed','inbound'); insert into public.crm_tasks (id, business_id, title, call_id, conversation_id) values ('${K}31','$A','Keep me','${L}02',null); delete from public.calls where id = '${L}02'" > /dev/null; row 31 "title || (call_id is null)")" "Keep metrue"
is "the conversation goes: the same" "$(q "insert into public.conversations (id, business_id, channel, status) values ('${V}03','$A','sms','open'); update public.crm_tasks set conversation_id = '${V}03' where id = '${K}31'; delete from public.conversations where id = '${V}03'" > /dev/null; row 31 "title || (conversation_id is null)")" "Keep metrue"
# erasing: the words, the notes and where it came from; nothing is written about them afterwards
stand_in() { q "$(q "select 'create or replace function ' || oid::regproc || '(' || pg_get_function_arguments(oid) || ') returns ' || pg_get_function_result(oid) || ' language sql as ''select $2''' from pg_proc where pronamespace = 'public'::regnamespace and proname = '$1'")" > /dev/null || bad "stand in $1"; }
stand_in zella_approval_ok true
is "an erasure takes the title, the notes and the links" "$(as 01 "select public.zella_erase_customer('$A', '${C}01')" | said) $(q "select count(*) || '/' || count(*) filter (where title = '[removed]' and notes = '[]' and call_id is null and conversation_id is null and body is null) from public.crm_tasks where customer_id = '${C}01'" | sed -E 's#^([0-9]+)/\1$#all#')" "erased all"
is "and nothing is written about them after it" "$(note 01 01 Hi) $(change 01 01 '{"priority": "high"}') $(as 01 "select public.zella_task_reopen('${K}01')" | said)" "CUSTOMER_ERASED CUSTOMER_ERASED CUSTOMER_ERASED"
is "but an open one can still be closed: it holds none of their words, and would stay on the board for good" "$(q "insert into public.crm_tasks (id, business_id, title) values ('${K}32','$A','[removed]'); set session_replication_role = replica; update public.crm_tasks set customer_id = '${C}01' where id = '${K}32'" > /dev/null; as 01 "select public.zella_complete_task('${K}32')" | said) $(row 32 "status || title")" "t done[removed]"
stand_in zella_payment_stop_note "jsonb_build_object(''''enforced'''', true)"
is "a business whose payment stopped changes nothing; its story still reads; the receptionist's side isn't held here" "$(change 01 31 '{"priority": "high"}') $(note 01 31 Hi) $(add 01 '{"title": "x"}') $(as 01 "select public.zella_complete_task('${K}31')" | said) $(story 01 31 "->> 'created_at' is not null")" "PAYMENT_REQUIRED PAYMENT_REQUIRED PAYMENT_REQUIRED PAYMENT_REQUIRED t"
q "insert into public.business_export_jobs (id, business_id, business_name, requested_by, request_reason, status, claim_token) values ('${K}40', '$A', 'Maple Test Salon', '${U}07', 'Owner asked for a copy', 'running', '${K}41')" > /dev/null || bad "export fixture"
is "the export has them with their notes" "$(q "select r #>> '{notes,0,text}' from jsonb_array_elements(public.zella_export_rows('${K}40', '${K}41', 'crm_tasks', null, 100) -> 'rows') r where r ->> 'id' = '${K}30'")" kept
is "a business deleted takes them, and its calls and conversations, with it" "$(q "begin; insert into public.crm_tasks (business_id, title, call_id, conversation_id) values ('$B', 'x', '${L}09', '${V}09'); delete from public.calls where business_id = '$B'; delete from public.conversations where business_id = '$B'; select count(*) from public.crm_tasks where business_id = '$B' and call_id is null and conversation_id is null; rollback")" 2

# 11. rollback
[ "${BEFORE:-0}" = 1 ] || {
  D=$(q "select pg_get_functiondef('public.zella_task_note(uuid,text)'::regprocedure)"); q "${D/>= 50/>= 60}" > /dev/null
  is "a changed function stops the file and the rollback" "$("${P[@]}" -f "$F" 2>&1 | code) $("${P[@]}" -f "$RB" 2>&1 | code)" "VERSION_MISMATCH ROLLBACK_DRIFT"
  q "$D" > /dev/null; is "put back, the file runs" "$("${P[@]}" -f "$F" 2>&1 | code)" ""
  # the two stand ins above (approval, payment) are this suite's own: the comparison starts after them
  S1=$(q "$SNAP"); "${P[@]}" -f "$RB" > "$T/rb" 2>&1 || bad "rollback: $(tail -1 "$T/rb")"; R1=$(q "$SNAP")
  "${P[@]}" -f "$RB" > /dev/null 2>&1; is "the rollback twice is the rollback once" "$(q "$SNAP")" "$R1"
  "${P[@]}" -f "$F" > /dev/null 2>&1; is "it applies again" "$(q "$SNAP")" "$S1"; "${P[@]}" -f "$RB" > /dev/null 2>&1
  q "$(cat "$T/orig")" > /dev/null; is "and the rollback is exact" "$(q "$SNAP")" "$S0"; }
echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
