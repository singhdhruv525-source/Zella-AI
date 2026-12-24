#!/usr/bin/env bash
# sql/zella_shared_opt_outs.sql (NN-8): a switch turned on one record holds for every record with that number or address, in every way a message leaves. On an ISOLATED copy
# of production now and the pending files before it (tests/lib/pending_cycle.sh), never production (QA-1). Made up people and businesses only (SEC-4); nothing is sent.
# BEFORE=1 runs the same checks without the file: those on a shared number or address must fail, which is the finding.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"; DB=${DB:-zshared_$$}
export ZLIVE_BUSINESSES=1   # a business written as live goes live as a real one, with a fallback number (tests/lib/live_businesses.sql)
. "$REPO/tests/lib/pending_cycle.sh"; pcy_start zella_shared_opt_outs; pcy_cycle
Z=6f500000-0000-4000-8000-0000000000; A=${Z}a1; B=${Z}b1; X=${Z}01; Y=${Z}02; K=${Z}03; OWN=${Z}e1
# X is who we want to reach. Y is the other record: with X's number written another way and X's address in capitals. K is alone. All of them of A; ${Z}09 is B's, with the same number and address
o=$(q "create or replace function public.zella_text_sender(p_business_id uuid) returns jsonb language sql stable as \$f\$ select jsonb_build_object('from', '+15555550100') \$f\$;
insert into auth.users (id, email, email_confirmed_at) values ('$OWN', 'owner@example.test', now());
insert into public.profiles (id, first_name) values ('$OWN','Olive') on conflict do nothing;
insert into public.businesses (id, name, timezone, onboarding_status) values ('$A','Maple Test Salon',(select name from pg_timezone_names where name ~ '^Etc/GMT[+-][0-9]+\$' and extract(hour from now() at time zone name) = 12 limit 1),'active'), ('$B','Birch Test Salon','UTC','active');
insert into public.business_members (business_id, user_id, role, status) values ('$A','$OWN','owner','active');
alter table public.customers disable trigger zella_welcome_new_customer; alter table public.followup_tasks disable trigger zella_message_policy;
insert into public.customers (id, business_id, first_name, phone, email) values ('$X','$A','Ana','+15555550111','ana@example.test'), ('$Y','$A','Ana again','(555) 555-0111','ANA@example.test'), ('$K','$A','Kai','+15555550112','kai@example.test'), ('${Z}09','$B','Ana','+15555550111','ana@example.test')"); grep -m1 ERROR <<< "$o" && bad fixtures
# what each channel says for a customer, after a change that isn't kept
can() { q "begin; $2; select string_agg(case when public.zella_can_contact('${3:-$A}', '$1', ch, '${4:-transactional}') then ch else '-' end, ' ' order by n) from unnest(array['call','sms','email','whatsapp','messenger']) with ordinality c(ch, n); rollback" | tail -1; }
set_() { echo "update public.customers set $1 = true where id = '${2:-$Y}'"; }
ALL="call sms email whatsapp messenger"
is "two records of one person, nothing turned off" "$(can "$X" 'select 1')" "$ALL"
is "the other record: no calls" "$(can "$X" "$(set_ do_not_call)")" "- sms email whatsapp messenger"
is "no texts" "$(can "$X" "$(set_ do_not_sms)")" "call - email whatsapp messenger"
is "no email" "$(can "$X" "$(set_ do_not_email)")" "call sms - whatsapp messenger"
is "no contact at all: every way that uses the number or the address" "$(can "$X" "$(set_ do_not_contact)")" "- - - - messenger"
is "an own switch closes as before" "$(can "$Y" "$(set_ do_not_contact)") / $(can "$K" "$(set_ do_not_sms "$K")")" "- - - - - / call - email whatsapp messenger"
is "somebody with another number and address is not closed" "$(can "$K" "$(set_ do_not_contact)")" "$ALL"
is "only the number is shared: email stays open" "$(can "$X" "$(set_ do_not_contact); update public.customers set email = null where id = '$Y'")" "- - email - messenger"
is "only the address is shared: calls and texts stay open" "$(can "$X" "$(set_ do_not_contact); update public.customers set phone = null where id = '$Y'")" "call sms - whatsapp messenger"
is "two records without a number or an address share nothing" "$(can "$K" "$(set_ do_not_contact); update public.customers set phone = null, email = null where id in ('$K','$Y')")" "$ALL"
is "another business's switch is not ours, nor ours theirs" "$(can "$X" "$(set_ do_not_contact "${Z}09")") / $(can "${Z}09" "$(set_ do_not_contact)" "$B")" "$ALL / $ALL"
is "turned off again on that record: open again" "$(can "$X" "$(set_ do_not_sms); update public.customers set do_not_sms = false where id = '$Y'")" "$ALL"
is "marketing too, however clearly they opted in on this record" "$(can "$X" "insert into public.contact_consents (business_id, customer_id, channel, purpose, status, source) values ('$A','$X','sms','marketing','opted_in','staff'); $(set_ do_not_sms)" "$A" marketing)" "- - - - -"
is "with the opt in and no switch, marketing texts are open" "$(can "$X" "insert into public.contact_consents (business_id, customer_id, channel, purpose, status, source) values ('$A','$X','sms','marketing','opted_in','staff')" "$A" marketing)" "- sms - - -"
# the other record's no kept as consent, not as a switch, with no number on it: it is theirs alone, and their number and address are shared
no_() { echo "insert into public.contact_consents (business_id, customer_id, channel, purpose, status, source, recorded_at) values ('${3:-$A}','${2:-$Y}','$1','transactional','${4:-opted_out}','staff', now() - interval '${5:-2} days')"; }
is "a no in the other record's consent, for each channel" "$(for c in call sms email; do can "$X" "$(no_ $c)"; done | tr '\n' '/')" "- sms email whatsapp messenger/call - email whatsapp messenger/call sms - whatsapp messenger/"
is "that they took back later: open again" "$(can "$X" "$(no_ sms); $(no_ sms "$Y" "$A" opted_in 1)")" "$ALL"
is "another business's consent is not ours" "$(can "$X" "$(no_ sms "${Z}09" "$B")")" "$ALL"
# merging: the switch goes to the kept record; the old one, with no number any more, closes nobody
is "merged: the kept record has the switch, and once it is turned off there it is open" "$(q "begin; $(set_ do_not_sms); $(as "$OWN") select public.zella_merge_customers('$A','$X','$Y') is null; reset role; select public.zella_can_contact('$A','$X','sms'); update public.customers set do_not_sms = false where id = '$X'; select public.zella_can_contact('$A','$X','sms') || ' ' || (select do_not_sms from public.customers where id = '$Y'); rollback" | tail -2 | tr '\n' ' ')" "f true true "

echo "-- the last check before a provider, and what is waiting"
q "$(set_ do_not_contact)" > /dev/null
ref() { q "select coalesce(public.zella_send_refused('${4:-$A}', $1, '$2', 'transactional', '{}', $3), 'may be sent')"; }
is "refused: a text, a call and an email" "$(for c in sms call email; do ref "'$X'" $c null; done | tr '\n' ' ')" "opted_out opted_out opted_out "
is "a number that was typed or called from, on nobody's name" "$(ref null call "'555-555-0111'") $(ref null sms "'+15555550111'") $(ref null call "'+15555550112'") $(ref null call "'+15555550111'" "$B")" "opted_out opted_out may be sent may be sent"
CB=$(q "insert into public.callbacks (business_id, customer_id, contact_number, reason, due_at, status, auto_call, attempts, max_attempts, locked_at) values ('$A','$X','+15555550111','requested',now(),'in_progress',true,1,2,now()) returning id")
has "a callback ends right before it is dialed" "$(q "select public.zella_call_attempt_begin('callback','$CB','as','pn')") $(q "select status || ' ' || outcome from public.callbacks where id = '$CB'")" "cancelled do_not_contact"
CN=$(q "insert into public.callbacks (business_id, contact_number, reason, due_at, status, auto_call, attempts, max_attempts, locked_at) values ('$A','+15555550111','requested',now(),'in_progress',true,1,2,now()) returning id")
q "update public.callbacks set customer_id = null where id = '$CN'" > /dev/null; has "and one on nobody's name" "$(q "select public.zella_call_attempt_begin('callback','$CN','as','pn')")" opted_out
# a callback to another number than the customer's own (review of #1012): Kai is called back on the number of Ana's other record
back() { q "begin; $1; insert into public.callbacks (id, business_id, customer_id, contact_number, reason, due_at, status, auto_call, attempts, max_attempts, locked_at) values ('${Z}c9','$A','$K','${2:-+15555550111}','requested',now(),'in_progress',true,1,2,now()); select public.zella_call_attempt_begin('callback','${Z}c9','as','pn') ->> 'why'; rollback" | tail -1; }
OPEN="update public.customers set do_not_contact = false where id = '$Y'"
is "a callback for one customer on the number of another who said no: by do not contact, no calls, or consent" "$(back 'select 1') $(back "$OPEN; $(set_ do_not_call)") $(back "$OPEN; $(no_ call)")" "opted_out opted_out opted_out"
is "on a number with only a consent record, on nobody's name" "$(back "insert into public.contact_consents (business_id, phone_digits, channel, purpose, status, source) values ('$A','5555550177','call','transactional','opted_out','staff')" +15555550177)" opted_out
is "no texts isn't no calls, another business's no isn't ours, and a number nobody said no for is called" "$(back "$OPEN; $(set_ do_not_sms)")$(back "$OPEN; $(set_ do_not_contact "${Z}09")")$(back 'select 1' +15555550178)" ""
is "the customer's own no still counts, whatever number is called" "$(back "$(set_ do_not_call "$K")" +15555550178)" opted_out
has "a text never goes to another number than the customer's own" "$(q "select public.zella_log_outbound_sms('$A','$K','+15555550111','+15555550100','Hello. Reply STOP to opt out.','shared-2','queued','{}'::jsonb)::text")" DESTINATION_MISMATCH
is "a call that follows up" "$(q "insert into public.followup_tasks (id, business_id, customer_id, kind, channel, status, due_at, attempts, max_attempts, claimed_at) values ('${Z}c8','$A','$X','call_recap','call','in_progress',now(),1,3,now()); select public.zella_call_attempt_begin('task','${Z}c8','as','pn') ->> 'why'")" opted_out
is "a message typed in the inbox, by text and by email" "$(for c in sms email; do asq "$OWN" "select public.zella_message_send('$A', gen_random_uuid(), 'Hello', null, '$X', '$c')" | grep -oE 'OPTED_OUT|result' | head -1; done | tr '\n' ' ')" "OPTED_OUT OPTED_OUT "
q "$OPEN" > /dev/null; o=$(asq "$OWN" "select public.zella_message_send('$A', gen_random_uuid(), 'Hello', null, '$X', 'sms') ->> 'result'"); q "$(set_ do_not_contact)" > /dev/null
M=$(q "select id from public.sms_messages where business_id = '$A' and customer_id = '$X' and conversation_id is not null and status = 'queued'")
# as the sender claims it (zella_typed_claim, which texting switched off keeps shut here)
q "update public.sms_messages set metadata = metadata || jsonb_build_object('typed', coalesce(metadata -> 'typed', '{}') || jsonb_build_object('token', encode(sha256('tok'), 'hex'), 'until', now() + interval '5 minutes')) where id = '$M'" > /dev/null
is "one typed before the other record said no is stopped when its turn comes" "$([ -n "$M" ] && echo "was waiting") $(q "select x ->> 'state' || ' ' || (x ->> 'reason') from public.zella_typed_begin('sms','$M','$A','tok') x") $(q "select status || ' ' || (metadata ->> 'error') from public.sms_messages where id = '$M'")" "was waiting done opted_out blocked opted_out"
AP=$(q "insert into public.appointments (business_id, customer_id, title, status, start_time, end_time, timezone) values ('$A','$X','Visit','confirmed',now() + interval '2 days',now() + interval '2 days 1 hour','America/New_York') returning id")
RM=$(q "delete from public.appointment_reminders where appointment_id = '$AP'; insert into public.appointment_reminders (business_id, appointment_id, customer_id, kind, channel, due_at, status, attempts, claim_token_hash) values ('$A','$AP','$X','reminder','sms',now(),'sending',1,encode(sha256('tok'),'hex')) returning id")
has "a reminder" "$(q "select public.zella_log_outbound_sms('$A','$X','+15555550111','+15555550100','Hello. Reply STOP to opt out.','reminder:$RM','queued',jsonb_build_object('reminder_id','$RM','claim_token','tok'))::text")" opted_out
TK=$(q "insert into public.followup_tasks (business_id, customer_id, kind, channel, status, due_at, attempts, max_attempts, claimed_at, claim_token_hash, claim_expires_at) values ('$A','$X','call_recap','sms','in_progress',now(),1,3,now(),encode(sha256('tok'),'hex'),now() + interval '20 minutes') returning id")
o=$(q "select public.zella_log_outbound_sms('$A','$X','+15555550111','+15555550100','Hello. Reply STOP to opt out.','task:$TK','queued',jsonb_build_object('task_id','$TK','claim_token','tok'))")
has "a text already claimed for the other record is refused" "$o" opted_out
has "and an email" "$(q "select public.zella_log_outbound_email('$A','$X','ana@example.test','a@example.com','Hello','Hello','<p>Hello</p>','shared-1')::text")" opted_out
is "nothing was left to send" "$(q "select (select count(*) from public.sms_messages where business_id = '$A' and status in ('queued','sent')) + (select count(*) from public.email_messages where business_id = '$A' and status in ('queued','sent'))")" 0
# the switch being turned on while the last check runs: the check waits for it, then refuses
q "update public.customers set do_not_contact = false where id = '$Y'" > /dev/null; is "open again before the next check" "$(ref "'$X'" sms null)" "may be sent"
("${PD[@]}" -c begin -c "$(set_ do_not_sms)" -c "select pg_sleep(2)" -c commit > /dev/null) & h=$!
for i in $(seq 60); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and wait_event = 'PgSleep'")" != 0 ] && break; sleep 0.05; done
s=$(date +%s%N); r=$(ref "'$X'" sms null); t=$(( ($(date +%s%N) - s) / 1000000 )); wait $h; is "a switch being saved on the other record at that moment is waited for, then wins" "$r $([ $t -gt 700 ] && echo waited)" "opted_out waited"

# two callbacks at once, each to the other customer's number: neither waits for the other for ever
q "$OPEN; update public.customers set do_not_sms = false where id = '$Y'" > /dev/null
for n in 1 2 3 4 5 6; do for x in "$X +15555550112" "$K +15555550111"; do set -- $x; q "begin; select coalesce(public.zella_send_refused('$A','$1','call','transactional','{}','$2'), 'may be sent'), pg_sleep(0.05); commit" > "/tmp/zshared_$$_$n${1: -1}" & done; done; wait
is "two calls at once, each to the other's number: no deadlock" "$(cat /tmp/zshared_$$_* | sort | uniq -c | xargs)" "12 may be sent|"; rm -f /tmp/zshared_$$_*

echo "-- one rule: the buttons and sending"
q "update public.customers set do_not_sms = false where id = '$Y'" > /dev/null
one_rule() { q "begin; $1; create temp table s as select c.id, ch, public.zella_can_contact('$A', c.id, ch, 'transactional') may from public.customers c, unnest(array['call','sms','email']) ch where c.business_id = '$A'; grant select on s to authenticated; $(as "$OWN")
  select count(*) || ' ' || count(*) filter (where s.may <> (a.x #>> array[s.id::text, s.ch] is distinct from 'opted_out')) from s, (select public.zella_contact_choices('$A', array['$X','$Y','$K']::uuid[]) -> 'people' x) a; rollback" | tail -1; }
is "the same answer from both, for every record, channel and switch" "$({ for f in call sms email; do one_rule "$(no_ $f)"; one_rule "$(no_ $f "$X")"; one_rule "$(no_ $f); $(no_ $f "$Y" "$A" opted_in 1)"; one_rule "$(no_ $f); $(no_ $f "$X" "$A" opted_in 1)"; done; for f in do_not_contact do_not_call do_not_sms do_not_email; do one_rule "$(set_ $f)"; one_rule "$(set_ $f "$X")"; one_rule "$(set_ $f); update public.customers set email = null where id = '$Y'"; one_rule "$(set_ $f); update public.customers set phone = null where id = '$Y'"; done; } | sort | uniq -c | xargs)" "28 9 0"
is "the app can't ask the new function" "$(q "select string_agg(has_function_privilege(r, 'public.zella_shared_opt_out(uuid,uuid,text,text,text,text)', 'execute')::text, ' ') from unnest(array['anon','authenticated','service_role']) r")" "false false false"
q "set session_replication_role = replica; insert into public.customers (business_id, first_name, phone, email) select '$A', 'Many', '+1646' || lpad(n::text, 7, '0'), 'm' || n || '@example.test' from generate_series(1, 100000) n; analyze public.customers" > /dev/null
ms=$(q "do \$\$ declare t timestamptz := clock_timestamp(); r record; begin for r in select id from public.customers where business_id = '$A' and first_name = 'Many' limit 500 loop perform public.zella_can_contact('$A', r.id, 'sms'), public.zella_can_contact('$A', r.id, 'email'); end loop; raise exception 'ms %', round(extract(epoch from clock_timestamp() - t) * 1000); end \$\$" | grep -oE 'ms [0-9]+' | grep -oE '[0-9]+' | head -1)
[ "${ms:-99999}" -lt 2000 ] && ok "quick with 100,000 customers: 1,000 answers in $ms ms" || bad "slow: 1,000 answers in $ms ms"
pcy_drift "create or replace function public.zella_shared_opt_out(p_business_id uuid, p_customer_id uuid, p_digits text, p_email text, p_channel text, p_purpose text) returns boolean language sql security definer set search_path = '' as \$\$ select false \$\$"
pcy_end
