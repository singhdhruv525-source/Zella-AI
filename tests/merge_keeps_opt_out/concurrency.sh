#!/usr/bin/env bash
# Two or more sessions at once: a merge and a consent write, and merges that meet (CodeAnt P1 on #728, backend review; NN-8). Run by run.sh on an ISOLATED
# database that already has the D-247 files applied ($1). Made up data (SEC-4). Prints PASS/FAIL lines.
set -u
DB="$1"; P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d "$DB")
B=0e540000-0000-0000-0000-0000000000a1; O=0e540000-0000-0000-0000-0000000000e1
K1=0e540000-0000-0000-0000-000000000011; D1=0e540000-0000-0000-0000-000000000012
K2=0e540000-0000-0000-0000-000000000021; D2=0e540000-0000-0000-0000-000000000022; C3=0e540000-0000-0000-0000-000000000031
K4=0e540000-0000-0000-0000-000000000041; D4=0e540000-0000-0000-0000-000000000042
K5=0e540000-0000-0000-0000-000000000051; D5=0e540000-0000-0000-0000-000000000052
K6=0e540000-0000-0000-0000-000000000061; D6=0e540000-0000-0000-0000-000000000062
K7=0e540000-0000-0000-0000-000000000071; D7=0e540000-0000-0000-0000-000000000072
K8=0e540000-0000-0000-0000-000000000081; D8=0e540000-0000-0000-0000-000000000082
K9=0e540000-0000-0000-0000-000000000091; D9=0e540000-0000-0000-0000-000000000092
KA=0e540000-0000-0000-0000-0000000000a1; DA=0e540000-0000-0000-0000-0000000000a2
KB=0e540000-0000-0000-0000-0000000000b1; DB2=0e540000-0000-0000-0000-0000000000b2; XB=0e540000-0000-0000-0000-0000000000b3
KC=0e540000-0000-0000-0000-0000000000c1; DC=0e540000-0000-0000-0000-0000000000c2; KC2=0e540000-0000-0000-0000-0000000000c3
KE=0e540000-0000-0000-0000-0000000000e1; DE=0e540000-0000-0000-0000-0000000000e2
"${P[@]}" -v ON_ERROR_STOP=1 > /dev/null <<SQL || { echo "FAIL concurrency fixtures"; exit 0; }
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('$B', 'Race', 'UTC', true, 'active');
insert into auth.users (id, email, email_confirmed_at) values ('$O', 'owner@race.test', now());
insert into public.profiles (id) values ('$O') on conflict do nothing;
insert into public.business_members (business_id, user_id, role, status) values ('$B', '$O', 'owner', 'active');
insert into public.customers (id, business_id, first_name, phone) values
  ('$K1', '$B', 'K1', '+15555550861'), ('$D1', '$B', 'D1', '+15555550862'),
  ('$K2', '$B', 'K2', '+15555550863'), ('$D2', '$B', 'D2', '+15555550864'), ('$C3', '$B', 'C3', '+15555550865'),
  ('$K4', '$B', 'K4', '+15555550866'), ('$D4', '$B', 'D4', '+15555550867'),
  ('$K5', '$B', 'K5', '+15555550868'), ('$D5', '$B', 'D5', '+15555550869'),
  ('$K6', '$B', 'K6', '+15555550870'), ('$D6', '$B', 'D6', '+15555550871'),
  ('$K8', '$B', 'K8', null), ('$D8', '$B', 'D8', '+15555550872'),
  ('$K9', '$B', 'K9', '+15555550873'), ('$D9', '$B', 'D9', '+15555550874'),
  ('$KA', '$B', 'KA', '+15555550875'), ('$DA', '$B', 'DA', '+15555550876'),
  ('$KB', '$B', 'KB', '+15555550877'), ('$DB2', '$B', 'DB', '+15555550878'), ('$XB', '$B', 'XB', '+15555550879'),
  ('$KC', '$B', 'KC', '+15555550880'), ('$DC', '$B', 'DC', '+15555550881'), ('$KC2', '$B', 'KC2', '+15555550882'),
  ('$KE', '$B', 'KE', '+15555550883'), ('$DE', '$B', 'DE', '+15555550884');
-- K7 has no email; D7's email is the one that writes in to unsubscribe
insert into public.customers (id, business_id, first_name, email) values ('$K7', '$B', 'K7', null), ('$D7', '$B', 'D7', 'd7@race.example');
update public.businesses set inbound_email_token = '0e54000000000000000000000000abcd' where id = '$B';
select vault.create_secret('test-secret', 'zella_resend_webhook_key');
-- K5 texted STOP earlier (its consent row and do-not-text); K6 has do-not-text set by staff
select public.zella_record_consent('$B', 'sms', 'opted_out', 'inbound_sms_keyword', '$K5', null, null, 'transactional', 'STOP', '{}'::jsonb);
update public.customers set do_not_sms = true where id = '$K6';
SQL
merge() {  # $1 keep, $2 drop, $3 seconds to wait first, $4 seconds to hold the transaction open after
  "${P[@]}" > /dev/null 2>&1 <<SQL
select pg_sleep($3);
begin;
select set_config('request.jwt.claims', '{"sub": "$O", "role": "authenticated", "aal": "aal2"}', true);
set local role authenticated;
select public.zella_merge_customers('$B', '$1', '$2');
reset role;
select pg_sleep($4);
commit;
SQL
}
stop() {  # $1 customer, $2 seconds to wait first, $3 seconds to hold the transaction open after (a STOP by text)
  "${P[@]}" > /dev/null 2>&1 <<SQL
select pg_sleep($2);
begin;
select public.zella_record_consent('$B', 'sms', 'opted_out', 'inbound_sms_keyword', '$1', null, null, 'transactional', 'STOP', '{}'::jsonb);
select pg_sleep($3);
commit;
SQL
}
can() { "${P[@]}" -c "select public.zella_can_contact('$B', '$1', 'sms', 'transactional')"; }
# 1. the merge holds the customers; a STOP for the dropped customer waits on it, then lands on the kept one
merge "$K1" "$D1" 0 2 & stop "$D1" 0.7 0 & wait
[ "$(can "$K1")" = f ] && [ "$("${P[@]}" -c "select count(*) from public.contact_consents where customer_id = '$D1'")" = 0 ] \
  && [ "$("${P[@]}" -c "select do_not_sms from public.customers where id = '$K1'")" = t ] \
  && [ -n "$("${P[@]}" -c "select 1 from public.contact_consents where customer_id = '$K1' and evidence ->> 'redirected_from_merged' = '$D1' limit 1")" ] \
  && [ "$("${P[@]}" -c "select do_not_sms from public.customers where id = '$D1'")" = f ] \
  && echo "PASS a STOP for the dropped customer that waited on the merge lands on the kept customer (the row records the id it came from), which reads opted out and gets do-not-text directly" \
  || echo "FAIL waited STOP: can=$(can "$K1") on_dropped=$("${P[@]}" -c "select count(*) from public.contact_consents where customer_id = '$D1'") do_not_sms=$("${P[@]}" -c "select do_not_sms from public.customers where id = '$K1'")"
# 2. the other order: the STOP holds the dropped customer; the merge waits on it, then carries it
stop "$D2" 0 2 & merge "$K2" "$D2" 0.7 0 & wait
[ "$(can "$K2")" = f ] && [ "$("${P[@]}" -c "select do_not_sms from public.customers where id = '$K2'")" = t ] \
  && echo "PASS a STOP that the merge waited on is carried to the kept customer, which reads opted out and has do-not-text" \
  || echo "FAIL merge after STOP: can=$(can "$K2") do_not_sms=$("${P[@]}" -c "select do_not_sms from public.customers where id = '$K2'")"
# 3. two opt-outs for one customer at the same moment (a STOP texted twice): each writes its consent row, then sets the
#    flag, as zella_record_consent does; the first waits between the two. Neither may deadlock (NN-8: an opt-out never
#    fails), and the customer ends with do-not-text
twostop() {  # $1 seconds to wait first, $2 seconds between the consent row and the flag
  "${P[@]}" 2>&1 <<SQL
select pg_sleep($1);
begin;
insert into public.contact_consents (business_id, customer_id, channel, purpose, status, source, keyword)
values ('$B', '$C3', 'sms', 'transactional', 'opted_out', 'inbound_sms_keyword', 'STOP');
select pg_sleep($2);
update public.customers set do_not_sms = true where id = '$C3';
commit;
SQL
}
o1=$(mktemp); o2=$(mktemp)
twostop 0 1.5 > "$o1" & twostop 0.5 0 > "$o2" & wait
if ! grep -qi "deadlock\|error" "$o1" "$o2" && [ "$("${P[@]}" -c "select count(*) from public.contact_consents where customer_id = '$C3'")" = 2 ] \
   && [ "$("${P[@]}" -c "select do_not_sms from public.customers where id = '$C3'")" = t ]; then
  echo "PASS two opt-outs for one customer at the same moment both commit (no deadlock), and the customer has do-not-text"
else echo "FAIL two opt-outs at once: $(grep -hi "deadlock\|error" "$o1" "$o2" | head -1)"; fi
rm -f "$o1" "$o2"
# 4. CodeAnt's order: a STOP for the dropped customer writes its consent row, then (while a merge is already waiting for
#    that customer) sets its flag. Neither session may deadlock, and the kept customer ends opted out with do-not-text
stopslow() {  # $1 customer, $2 seconds between the consent row and the flag
  "${P[@]}" 2>&1 <<SQL
begin;
insert into public.contact_consents (business_id, customer_id, channel, purpose, status, source, keyword)
values ('$B', '$1', 'sms', 'transactional', 'opted_out', 'inbound_sms_keyword', 'STOP');
select pg_sleep($2);
update public.customers set do_not_sms = true where id = '$1';
commit;
SQL
}
mergeout() {  # $1 keep, $2 drop, $3 seconds to wait first
  "${P[@]}" 2>&1 <<SQL
select pg_sleep($3);
begin;
select set_config('request.jwt.claims', '{"sub": "$O", "role": "authenticated", "aal": "aal2"}', true);
set local role authenticated;
select public.zella_merge_customers('$B', '$1', '$2') is not null;
reset role;
commit;
SQL
}
o1=$(mktemp); o2=$(mktemp)
stopslow "$D4" 1.5 > "$o1" & mergeout "$K4" "$D4" 0.5 > "$o2" & wait
if ! grep -qi "deadlock\|error" "$o1" "$o2" && [ "$(can "$K4")" = f ] \
   && [ "$("${P[@]}" -c "select do_not_sms from public.customers where id = '$K4'")" = t ]; then
  echo "PASS a STOP that set its flag while a merge waited for the customer: no deadlock, the kept customer reads opted out with do-not-text"
else echo "FAIL STOP during a waiting merge: $(grep -hi "deadlock\|error" "$o1" "$o2" | head -1) can=$(can "$K4")"; fi
rm -f "$o1" "$o2"
# 5. a START with the dropped customer's old id while a merge holds its lock (CodeAnt P2 on #728): the START is
#    resolved after the merge wait, so its consent row and its flag clear both reach the kept customer, which can be
#    texted again
start() {  # $1 customer, $2 seconds to wait first (a START by text)
  "${P[@]}" 2>&1 <<SQL
select pg_sleep($2);
begin;
select public.zella_record_consent('$B', 'sms', 'opted_in', 'inbound_sms_keyword', '$1', null, null, 'transactional', 'START', '{}'::jsonb) is not null;
commit;
SQL
}
o1=$(mktemp)
merge "$K5" "$D5" 0 2 & start "$D5" 0.7 > "$o1" & wait
if ! grep -qi "deadlock\|error" "$o1" && [ "$("${P[@]}" -c "select do_not_sms from public.customers where id = '$K5'")" = f ] && [ "$(can "$K5")" = t ] \
   && [ "$("${P[@]}" -c "select count(*) from public.contact_consents where customer_id = '$D5'")" = 0 ]; then
  echo "PASS a START with the old id while a merge holds its lock clears the kept customer's do-not-text, and it can be texted again"
else echo "FAIL START during a merge: $(grep -hi "deadlock\|error" "$o1" | head -1) do_not_sms=$("${P[@]}" -c "select do_not_sms from public.customers where id = '$K5'") can=$(can "$K5")"; fi
rm -f "$o1"
# 6. staff clear do-not-text with the dropped customer's old id while a merge holds its lock: resolved after the merge
#    wait, the kept customer's flag is cleared and it can be texted again
prefs() {  # $1 customer, $2 seconds to wait first (staff clear do-not-text)
  "${P[@]}" 2>&1 <<SQL
select pg_sleep($2);
begin;
select set_config('request.jwt.claims', '{"sub": "$O", "role": "authenticated", "aal": "aal2"}', true);
set local role authenticated;
select public.zella_set_contact_preferences('$B', '$1', null, false, null, null) is not null;
reset role;
commit;
SQL
}
o1=$(mktemp)
merge "$K6" "$D6" 0 2 & prefs "$D6" 0.7 > "$o1" & wait
if ! grep -qi "deadlock\|error" "$o1" && [ "$("${P[@]}" -c "select do_not_sms from public.customers where id = '$K6'")" = f ] && [ "$(can "$K6")" = t ]; then
  echo "PASS staff clear do-not-text with the old id while a merge holds its lock: the kept customer's flag is cleared, and it can be texted again"
else echo "FAIL staff clear during a merge: $(grep -hi "deadlock\|error" "$o1" | head -1) do_not_sms=$("${P[@]}" -c "select do_not_sms from public.customers where id = '$K6'") can=$(can "$K6")"; fi
rm -f "$o1"
# 7. staff turn on do-not-text with the dropped customer's old id while a merge holds its lock, and the kept customer had
#    no phone before the merge (it takes the dropped one's): the staff opt-out row is written on the kept customer, with
#    the phone it has after the merge (the customer is read after the merge wait, in its own statement)
prefson() {  # $1 customer, $2 seconds to wait first (staff turn on do-not-text)
  "${P[@]}" 2>&1 <<SQL
select pg_sleep($2);
begin;
select set_config('request.jwt.claims', '{"sub": "$O", "role": "authenticated", "aal": "aal2"}', true);
set local role authenticated;
select public.zella_set_contact_preferences('$B', '$1', null, true, null, null) is not null;
reset role;
commit;
SQL
}
o1=$(mktemp)
merge "$K8" "$D8" 0 2 & prefson "$D8" 0.7 > "$o1" & wait
if ! grep -qi "deadlock\|error" "$o1" && [ "$("${P[@]}" -c "select count(*) from public.contact_consents where customer_id = '$K8' and source = 'staff' and status = 'opted_out' and channel = 'sms' and phone_digits = public.zella_digits('+15555550872')")" = 1 ] \
   && [ "$("${P[@]}" -c "select do_not_sms from public.customers where id = '$K8'")" = t ]; then
  echo "PASS staff opt-out with the old id while a merge holds its lock, the kept customer without a phone before: the opt-out row is written on the kept customer, with the phone it took over"
else echo "FAIL staff opt-out during a merge: $(grep -hi "deadlock\|error" "$o1" | head -1) rows=$("${P[@]}" -c "select count(*) from public.contact_consents where customer_id = '$K8' and source = 'staff'") do_not_sms=$("${P[@]}" -c "select do_not_sms from public.customers where id = '$K8'")"; fi
rm -f "$o1"
# 8. an unsubscribe reply by email from the dropped customer's address while a merge holds its lock: the suppression
#    (do-not-email, when and why) lands on the kept customer, not the archived one
unsub() {  # $1 seconds to wait first
  "${P[@]}" 2>&1 <<SQL
select pg_sleep($1);
select public.zella_receive_inbound_email('test-secret', '{"message_id": "<unsub-race@mail.example>", "from": "D7 <d7@race.example>", "to": ["0e54000000000000000000000000abcd@in.example"], "subject": "Please unsubscribe", "text": "Please unsubscribe me"}'::jsonb) ->> 'result';
SQL
}
o1=$(mktemp)
merge "$K7" "$D7" 0 2 & unsub 0.7 > "$o1" & wait
if ! grep -qi "deadlock\|error" "$o1" && [ "$("${P[@]}" -c "select do_not_email and email_suppressed_reason = 'unsubscribed' and email_suppressed_at is not null from public.customers where id = '$K7'")" = t ] \
   && [ "$("${P[@]}" -c "select email_suppressed_reason is null from public.customers where id = '$D7'")" = t ]; then
  echo "PASS an unsubscribe email from the dropped customer's address while a merge holds its lock suppresses the kept customer's email (when and why), not the archived one"
else echo "FAIL unsubscribe during a merge: $(grep -hi "deadlock\|error" "$o1" | head -1) out=$(tail -1 "$o1") kept=$("${P[@]}" -c "select do_not_email || ':' || coalesce(email_suppressed_reason, '-') from public.customers where id = '$K7'") dropped=$("${P[@]}" -c "select coalesce(email_suppressed_reason, '-') from public.customers where id = '$D7'")"; fi
rm -f "$o1"
# 9. a record already merged away can't be merged again (CodeAnt P2 on #728): while a session holds it and then sets its
#    flag, a second merge of it is refused (MERGE_ALREADY_MERGED) before it waits for it, so there is no deadlock, and
#    the flag still reaches the kept customer (NN-8)
holdflag() {  # $1 customer: hold its row, then set do-not-text 1.5 s later
  "${P[@]}" 2>&1 <<SQL
begin;
update public.customers set notes = coalesce(notes, '') where id = '$1';
select pg_sleep(1.5);
update public.customers set do_not_sms = true where id = '$1';
commit;
SQL
}
merge1() {  # $1 keep, $2 drop, at once, committed
  "${P[@]}" > /dev/null 2>&1 <<SQL
begin;
select set_config('request.jwt.claims', '{"sub": "$O", "role": "authenticated", "aal": "aal2"}', true);
set local role authenticated;
select public.zella_merge_customers('$B', '$1', '$2');
commit;
SQL
}
merge1 "$K9" "$D9"
o1=$(mktemp); o2=$(mktemp)
holdflag "$D9" > "$o1" & mergeout "$K9" "$D9" 0.5 > "$o2" & wait
if ! grep -qi "deadlock\|error" "$o1" && grep -q "ERROR:  MERGE_ALREADY_MERGED" "$o2" && ! grep -qi "deadlock" "$o2" \
   && [ "$("${P[@]}" -c "select do_not_sms from public.customers where id = '$K9'")" = t ] && [ "$(can "$K9")" = f ]; then
  echo "PASS merging a record already merged away is refused (MERGE_ALREADY_MERGED) while a session holds it and sets its flag: no deadlock, and the flag reaches the kept customer"
else echo "FAIL re-merge: $(grep -hi "deadlock\|error" "$o1" "$o2" | head -1) do_not_sms=$("${P[@]}" -c "select do_not_sms from public.customers where id = '$K9'")"; fi
rm -f "$o1" "$o2"
# 10. a first merge waiting for the dropped record that a session holds and then flags: no deadlock, and the merge
#     keeps the flag on the kept customer when it commits
o1=$(mktemp); o2=$(mktemp)
holdflag "$DA" > "$o1" & mergeout "$KA" "$DA" 0.5 > "$o2" & wait
if ! grep -qi "deadlock\|error" "$o1" "$o2" && [ "$("${P[@]}" -c "select do_not_sms from public.customers where id = '$KA'")" = t ] && [ "$(can "$KA")" = f ]; then
  echo "PASS a first merge waiting for a dropped record that a session holds and flags: no deadlock, and the flag reaches the kept customer"
else echo "FAIL first merge lock order: $(grep -hi "deadlock\|error" "$o1" "$o2" | head -1) do_not_sms=$("${P[@]}" -c "select do_not_sms from public.customers where id = '$KA'")"; fi
rm -f "$o1" "$o2"
# 11. a merge(K, X) holds K while the carry from a record D merged into K earlier waits for K: no deadlock, and the flag
#     lands on K once that merge commits
merge1 "$KB" "$DB2"
o1=$(mktemp)
merge "$KB" "$XB" 0 2 & ( "${P[@]}" -c "select pg_sleep(0.7)" -c "update public.customers set do_not_sms = true where id = '$DB2'" > "$o1" 2>&1 ) & wait
if ! grep -qi "deadlock\|error" "$o1" && [ "$("${P[@]}" -c "select do_not_sms from public.customers where id = '$KB'")" = t ] && [ "$(can "$KB")" = f ] \
   && [ "$("${P[@]}" -c "select (metadata ->> 'merged_into') = '$KB' from public.customers where id = '$XB'")" = t ]; then
  echo "PASS a carry from a merged-away record waits for a merge that holds its kept customer: no deadlock, and the flag lands after that merge commits"
else echo "FAIL carry behind a merge: $(grep -hi "deadlock\|error" "$o1" | head -1) do_not_sms=$("${P[@]}" -c "select do_not_sms from public.customers where id = '$KB'")"; fi
rm -f "$o1"
# 12. four sessions (backend review on #728): M2 merge(KC2, DC) holds both; C, a direct do-not-text write on DC, queues on
#     DC; M1 merge(KC, DC) starts while DC is still live and queues; M5 merge(KC2, KC) queues. Without one merge at a
#     time per business, when M2 commits C's carry waits on KC2, M5 holds KC2 and waits on KC, M1 holds KC and waits on
#     DC, which C holds: a deadlock whose victim can be the opt-out (NN-8). With the per-business merge lock: no
#     deadlock, C's flag reaches the end of DC's chain, M1 is refused (MERGE_ALREADY_MERGED) and M5 merges KC into KC2
mergeo() {  # $1 keep, $2 drop, $3 seconds to wait first, $4 seconds to hold the transaction open after
  "${P[@]}" 2>&1 <<SQL
select pg_sleep($3);
begin;
select set_config('request.jwt.claims', '{"sub": "$O", "role": "authenticated", "aal": "aal2"}', true);
set local role authenticated;
select public.zella_merge_customers('$B', '$1', '$2') is not null;
reset role;
select pg_sleep($4);
select 'MERGE_HELD ' || extract(epoch from clock_timestamp());   -- the last thing it does before it commits: whoever waited for it ends later
commit;
SQL
}
o1=$(mktemp); o2=$(mktemp); o3=$(mktemp); o4=$(mktemp)
mergeo "$KC2" "$DC" 0 3 > "$o1" &
( "${P[@]}" -c "select pg_sleep(0.5)" -c "update public.customers set do_not_sms = true where id = '$DC'" > "$o2" 2>&1 ) &
mergeo "$KC" "$DC" 1 0 > "$o3" &
mergeo "$KC2" "$KC" 1.5 0 > "$o4" &
wait
if ! grep -qi "deadlock" "$o1" "$o2" "$o3" "$o4" && ! grep -qi "error" "$o1" "$o2" "$o4" && grep -q "ERROR:  MERGE_ALREADY_MERGED" "$o3" \
   && [ "$("${P[@]}" -c "select do_not_sms from public.customers where id = '$KC2'")" = t ] && [ "$(can "$KC2")" = f ] \
   && [ "$("${P[@]}" -c "select (metadata ->> 'merged_into') = '$KC2' from public.customers where id = '$KC'")" = t ]; then
  echo "PASS four sessions (two merges sharing a kept customer, a third merge of it, and a flag write on the dropped record): no deadlock, the flag reaches the end of the chain, the stale merge is refused (MERGE_ALREADY_MERGED)"
else echo "FAIL four-session lock cycle: $(grep -hi "deadlock\|error" "$o1" "$o2" "$o3" "$o4" | head -1) do_not_sms=$("${P[@]}" -c "select do_not_sms from public.customers where id = '$KC2'")"; fi
rm -f "$o1" "$o2" "$o3" "$o4"
# 13. merge(KE, DE) and merge(DE, KE) at the same moment: a session holds both records, so each merge would take its
#     kept record as soon as it is free and then wait for the other's. One merge at a time per business: no deadlock,
#     one merge commits and the other is refused (KEEP_ARCHIVED or MERGE_ALREADY_MERGED)
o1=$(mktemp); o2=$(mktemp); o3=$(mktemp)
( "${P[@]}" -c "begin" -c "select id from public.customers where id in ('$KE', '$DE') for key share" -c "select pg_sleep(1.5)" -c "commit" > "$o1" 2>&1 ) &
mergeo "$KE" "$DE" 0.3 0 > "$o2" &
mergeo "$DE" "$KE" 0.6 0 > "$o3" &
wait
n_ok=$(grep -c "^t$" "$o2" "$o3" | awk -F: '{s += $2} END {print s}')
if ! grep -qi "deadlock\|error" "$o1" && ! grep -qi "deadlock" "$o2" "$o3" && [ "$n_ok" = 1 ] && grep -qE "ERROR:  (KEEP_ARCHIVED|MERGE_ALREADY_MERGED)" "$o2" "$o3" \
   && [ "$("${P[@]}" -c "select count(*) from public.customers where id in ('$KE', '$DE') and status = 'archived'")" = 1 ]; then
  echo "PASS merge(K, D) and merge(D, K) at once: no deadlock, one merge commits and the other is refused"
else echo "FAIL merge(K, D) against merge(D, K): $(grep -hi "deadlock\|error" "$o1" "$o2" "$o3" | head -1) merged=$n_ok"; fi
rm -f "$o1" "$o2" "$o3"
# 14. the merge lock is per business: while a merge in this business holds it, a merge in another business runs at once
#     (it would time out after 500 ms if it waited)
B2=0e540000-0000-0000-0000-0000000000f1; KF=0e540000-0000-0000-0000-0000000000f2; DF=0e540000-0000-0000-0000-0000000000f3
KG=0e540000-0000-0000-0000-0000000000f4; DG=0e540000-0000-0000-0000-0000000000f5
"${P[@]}" -v ON_ERROR_STOP=1 > /dev/null <<SQL || echo "FAIL second business fixtures"
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('$B2', 'Race two', 'UTC', true, 'active');
insert into public.business_members (business_id, user_id, role, status) values ('$B2', '$O', 'owner', 'active');
insert into public.customers (id, business_id, first_name, phone) values
  ('$KF', '$B2', 'KF', '+15555550885'), ('$DF', '$B2', 'DF', '+15555550886'),
  ('$KG', '$B', 'KG', '+15555550887'), ('$DG', '$B', 'DG', '+15555550888');
SQL
o1=$(mktemp)
merge "$KG" "$DG" 0 2 &
"${P[@]}" > "$o1" 2>&1 <<SQL &
select pg_sleep(0.7);
begin;
set local lock_timeout = '500ms';
select set_config('request.jwt.claims', '{"sub": "$O", "role": "authenticated", "aal": "aal2"}', true);
set local role authenticated;
select public.zella_merge_customers('$B2', '$KF', '$DF') is not null;
reset role;
commit;
SQL
wait
if ! grep -qi "error" "$o1" && [ "$("${P[@]}" -c "select (metadata ->> 'merged_into') = '$KF' from public.customers where id = '$DF'")" = t ] \
   && [ "$("${P[@]}" -c "select (metadata ->> 'merged_into') = '$KG' from public.customers where id = '$DG'")" = t ]; then
  echo "PASS the merge lock is per business: a merge in another business runs while one here holds the lock"
else echo "FAIL per-business merge lock: $(grep -hi "error" "$o1" | head -1)"; fi
rm -f "$o1"
# 15. an email complaint (it suppresses every customer with the address, more than one row) against a merge of two
#     records sharing that address (backend review on #728, probe P1; NN-8): the complaint takes the business's
#     customer-structure lock in shared mode before any customer row, so it waits for the merge instead of holding one
#     record while waiting for the other. No deadlock, and the kept customer ends suppressed
KP=0e540000-0000-0000-0000-000000000151; DP=0e540000-0000-0000-0000-000000000152
"${P[@]}" -v ON_ERROR_STOP=1 > /dev/null <<SQL || echo "FAIL complaint fixtures"
insert into public.customers (id, business_id, first_name, email, created_at) values ('$DP', '$B', 'DP', 'p15@race.example', now());
insert into public.customers (id, business_id, first_name, email, created_at) values ('$KP', '$B', 'KP', 'p15@race.example', now() - interval '1 day');
insert into public.email_messages (business_id, customer_id, direction, status, to_email, external_message_id) values ('$B', '$KP', 'outbound', 'sent', 'p15@race.example', 'ext-race-15');
SQL
o1=$(mktemp); o2=$(mktemp); o3=$(mktemp)
( "${P[@]}" -c "begin" -c "select 1 from public.customers where id = '$KP' for no key update" -c "select pg_sleep(1.5)" -c "commit" > "$o1" 2>&1 ) &
mergeo "$KP" "$DP" 0.3 0 > "$o2" &
( "${P[@]}" -c "select pg_sleep(0.6)" -c "select public.zella_record_email_event('test-secret', '{\"type\": \"email.complained\", \"data\": {\"email_id\": \"ext-race-15\", \"to\": [\"p15@race.example\"]}}'::jsonb, 'evt-race-15')" > "$o3" 2>&1 ) &
wait
if ! grep -qi "deadlock\|error" "$o2" "$o3" && [ "$("${P[@]}" -c "select do_not_email and email_suppressed_reason = 'complained' from public.customers where id = '$KP'")" = t ] \
   && [ "$("${P[@]}" -c "select status from public.customers where id = '$DP'")" = archived ]; then
  echo "PASS an email complaint against a merge of two records with that address: no deadlock, the merge commits and the kept customer is suppressed (complained)"
else echo "FAIL complaint during a merge: $(grep -hi "deadlock\|error" "$o2" "$o3" | head -1) kept=$("${P[@]}" -c "select do_not_email || ':' || coalesce(email_suppressed_reason, '-') from public.customers where id = '$KP'")"; fi
rm -f "$o1" "$o2" "$o3"
# 16 and 17. two duplicate reviews of one pair resolved at once (backend review on #728, probe P4), in opposite
#     directions and in the same direction: zella_resolve_duplicate takes the customer-structure lock exclusive before
#     its review row, so the second waits and then finds its review already resolved by the first merge. No deadlock
rv() {  # $1 review, $2 seconds to wait first
  "${P[@]}" 2>&1 <<SQL
select pg_sleep($2);
begin;
select set_config('request.jwt.claims', '{"sub": "$O", "role": "authenticated", "aal": "aal2"}', true);
set local role authenticated;
select public.zella_resolve_duplicate('$1', 'merge') is not null;
commit;
SQL
}
pairrv() {  # $1 case number, $2 opp or same
  local K="0e540000-0000-0000-0000-0000000001${1}1" D="0e540000-0000-0000-0000-0000000001${1}2" R1="0e540000-0000-0000-0000-0000000001${1}3" R2="0e540000-0000-0000-0000-0000000001${1}4" c2 d2
  if [ "$2" = opp ]; then c2=$D; d2=$K; else c2=$K; d2=$D; fi
  "${P[@]}" -v ON_ERROR_STOP=1 > /dev/null <<SQL || echo "FAIL review fixtures $1"
insert into public.customers (id, business_id, first_name) values ('$D', '$B', 'D$1'), ('$K', '$B', 'K$1');
insert into public.duplicate_reviews (id, business_id, customer_id, incoming) values
  ('$R1', '$B', '$K', jsonb_build_object('duplicate_customer_id', '$D')), ('$R2', '$B', '$c2', jsonb_build_object('duplicate_customer_id', '$d2'));
SQL
  local o1 o2 o3; o1=$(mktemp); o2=$(mktemp); o3=$(mktemp)
  ( "${P[@]}" -c "begin" -c "select id from public.customers where id in ('$K', '$D') for key share" -c "select pg_sleep(1.2)" -c "commit" > "$o3" 2>&1 ) &
  rv "$R1" 0.2 > "$o1" & rv "$R2" 0.4 > "$o2" & wait
  local n_ok; n_ok=$(cat "$o1" "$o2" | grep -c "^t$")
  if ! grep -qi "deadlock" "$o1" "$o2" && [ "$n_ok" = 1 ] && grep -q "ERROR:  ALREADY_RESOLVED" "$o1" "$o2" \
     && [ "$("${P[@]}" -c "select count(*) from public.customers where id in ('$K', '$D') and status = 'archived'")" = 1 ]; then
    echo "PASS two reviews of one pair resolved at once ($2 direction): no deadlock, one merges and the other finds its review already resolved"
  else echo "FAIL two reviews at once ($2): $(grep -hi "deadlock\|error" "$o1" "$o2" | head -1) merged=$n_ok"; fi
  rm -f "$o1" "$o2" "$o3"
}
pairrv 6 opp
pairrv 7 same
# 18. the merge's table loop never swallows a lock timeout (backend review on #728): a session holds a row of the
#     dropped customer's in a table the merge moves; with a short lock timeout the merge fails whole (nothing archived,
#     the row still on the dropped customer), never "skipped" with the merge committed
K18=0e540000-0000-0000-0000-000000000181; D18=0e540000-0000-0000-0000-000000000182; C18=0e540000-0000-0000-0000-000000000183
"${P[@]}" -v ON_ERROR_STOP=1 > /dev/null <<SQL || echo "FAIL loop fixtures"
insert into public.customers (id, business_id, first_name) values ('$K18', '$B', 'K18'), ('$D18', '$B', 'D18');
insert into public.conversations (id, business_id, customer_id, channel) values ('$C18', '$B', '$D18', 'sms');
SQL
o1=$(mktemp); o2=$(mktemp)
( "${P[@]}" -c "begin" -c "select 1 from public.conversations where id = '$C18' for update" -c "select pg_sleep(1.5)" -c "commit" > "$o1" 2>&1 ) &
"${P[@]}" > "$o2" 2>&1 <<SQL &
select pg_sleep(0.3);
begin;
set local lock_timeout = '300ms';
select set_config('request.jwt.claims', '{"sub": "$O", "role": "authenticated", "aal": "aal2"}', true);
set local role authenticated;
select public.zella_merge_customers('$B', '$K18', '$D18') is not null;
commit;
SQL
wait
if grep -q "lock timeout" "$o2" && [ "$("${P[@]}" -c "select status from public.customers where id = '$D18'")" != archived ] \
   && [ "$("${P[@]}" -c "select customer_id from public.conversations where id = '$C18'")" = "$D18" ]; then
  echo "PASS the merge's table loop never swallows a lock timeout: the merge fails whole, nothing moved or archived"
else echo "FAIL loop lock timeout: out=$(grep -m1 -i "error\|^t$" "$o2") dropped=$("${P[@]}" -c "select status from public.customers where id = '$D18'")"; fi
rm -f "$o1" "$o2"
# 19. nor a deadlock: a session holds a row of the dropped customer's, then waits for the kept customer, which the
#     merge holds while it waits for that row. The merge (which waited first) is the deadlock's victim and fails whole;
#     before, it swallowed the error, skipped the table and committed with that row left on the archived record
K19=0e540000-0000-0000-0000-000000000191; D19=0e540000-0000-0000-0000-000000000192; C19=0e540000-0000-0000-0000-000000000193
"${P[@]}" -v ON_ERROR_STOP=1 > /dev/null <<SQL || echo "FAIL loop deadlock fixtures"
insert into public.customers (id, business_id, first_name) values ('$K19', '$B', 'K19'), ('$D19', '$B', 'D19');
insert into public.conversations (id, business_id, customer_id, channel) values ('$C19', '$B', '$D19', 'sms');
SQL
o1=$(mktemp); o2=$(mktemp)
( "${P[@]}" -c "begin" -c "select 1 from public.conversations where id = '$C19' for update" -c "select pg_sleep(1)" -c "select 1 from public.customers where id = '$K19' for no key update" -c "commit" > "$o1" 2>&1 ) &
mergeo "$K19" "$D19" 0.3 0 > "$o2" &
wait
if grep -q "deadlock detected" "$o2" && ! grep -qi "error" "$o1" && [ "$("${P[@]}" -c "select status from public.customers where id = '$D19'")" != archived ] \
   && [ "$("${P[@]}" -c "select customer_id from public.conversations where id = '$C19'")" = "$D19" ]; then
  echo "PASS the merge's table loop never swallows a deadlock: the merge fails whole, the other session goes on, nothing moved or archived"
else echo "FAIL loop deadlock: merge=$(grep -m1 -i "error\|^t$" "$o2") other=$(grep -m1 -i error "$o1") dropped=$("${P[@]}" -c "select status from public.customers where id = '$D19'")"; fi
rm -f "$o1" "$o2"
# 20. a multi-row writer never touches a merged-away record (backend review on #728, owner ruling; one shared
#     predicate, zella_customer_merged_away). zella_move_open_work moves a staff member's leads while a do-not-text is
#     set on a record merged into one of them: before, the writer held the kept customer and waited for the merged-away
#     record while the flag's carry waited for the kept customer (a deadlock). Now: no deadlock, the flag reaches the
#     kept customer, the kept customer is moved, and the merged-away record is left as it was
U20=0e540000-0000-0000-0000-0000000000e2
F20=0e540000-0000-0000-0000-000000000201; X20=0e540000-0000-0000-0000-000000000202; R20=0e540000-0000-0000-0000-000000000203
"${P[@]}" -v ON_ERROR_STOP=1 > /dev/null <<SQL || echo "FAIL move fixtures"
insert into auth.users (id, email, email_confirmed_at) values ('$U20', 'staff@race.test', now());
insert into public.profiles (id) values ('$U20') on conflict do nothing;
insert into public.business_members (business_id, user_id, role, status) values ('$B', '$U20', 'staff', 'active');
update public.customers set assigned_to = null where business_id = '$B' and assigned_to = '$O';
insert into public.customers (id, business_id, first_name, assigned_to, lead_stage, created_at) values
  ('$R20', '$B', 'R20', '$O', 'new', now() - interval '3 hours'), ('$X20', '$B', 'X20', '$O', 'new', now() - interval '2 hours'),
  ('$F20', '$B', 'F20', '$O', 'new', now() - interval '1 hour');
SQL
merge1 "$F20" "$R20"
o1=$(mktemp); o2=$(mktemp)
( "${P[@]}" -c "begin" -c "select 1 from public.customers where id = '$X20' for no key update" -c "select pg_sleep(2)" -c "commit" > /dev/null 2>&1 ) &
( "${P[@]}" -c "select pg_sleep(0.3)" -c "select public.zella_move_open_work('$B', '$O', '$U20') ->> 'leads'" > "$o1" 2>&1 ) &
( "${P[@]}" -c "select pg_sleep(0.8)" -c "update public.customers set do_not_sms = true where id = '$R20'" > "$o2" 2>&1 ) &
wait
if ! grep -qi "deadlock\|error" "$o1" "$o2" && [ "$("${P[@]}" -c "select do_not_sms and assigned_to = '$U20' from public.customers where id = '$F20'")" = t ] \
   && [ "$("${P[@]}" -c "select assigned_to = '$O' from public.customers where id = '$R20'")" = t ]; then
  echo "PASS a multi-row writer skips a merged-away record: no deadlock with a flag carry from it, the flag reaches the kept customer, which is moved"
else echo "FAIL multi-row writer against a carry: $(grep -hi "deadlock\|error" "$o1" "$o2" | head -1)"; fi
rm -f "$o1" "$o2"
# 21 and 22. an email complaint for an address a merged-away record still holds: the kept customer is suppressed
#     (complained), whether or not it holds the address too; the merged-away record is not written
cmp() {  # $1 case, $2 the kept customer's email after the merge (the merge gives it the dropped one's when it has none)
  local K="0e540000-0000-0000-0000-0000000002${1}1" D="0e540000-0000-0000-0000-0000000002${1}2" mail="c$1@race.example"
  "${P[@]}" -v ON_ERROR_STOP=1 > /dev/null <<SQL || echo "FAIL complaint fixtures $1"
insert into public.customers (id, business_id, first_name, email) values ('$K', '$B', 'K$1', '$mail'), ('$D', '$B', 'D$1', '$mail');
SQL
  merge1 "$K" "$D"
  "${P[@]}" -v ON_ERROR_STOP=1 > /dev/null <<SQL || echo "FAIL complaint fixtures $1"
update public.customers set email = '$mail' where id = '$D';
update public.customers set email = $2 where id = '$K';
insert into public.email_messages (business_id, customer_id, direction, status, to_email, external_message_id) values ('$B', '$D', 'outbound', 'sent', '$mail', 'ext-race-$1');
SQL
  local o; o=$("${P[@]}" -c "select public.zella_record_email_event('test-secret', '{\"type\": \"email.complained\", \"data\": {\"email_id\": \"ext-race-$1\", \"to\": [\"$mail\"]}}'::jsonb, 'evt-race-$1')" 2>&1)
  if ! grep -qi error <<< "$o" && [ "$("${P[@]}" -c "select do_not_email and email_suppressed_reason = 'complained' from public.customers where id = '$K'")" = t ] \
     && [ "$("${P[@]}" -c "select email_suppressed_reason is null from public.customers where id = '$D'")" = t ]; then
    echo "PASS a complaint for an address a merged-away record holds$3 suppresses the kept customer (complained), not the merged-away record"
  else echo "FAIL complaint for a merged-away address$3: $(grep -m1 -i error <<< "$o") kept=$("${P[@]}" -c "select do_not_email || ':' || coalesce(email_suppressed_reason, '-') from public.customers where id = '$K'") dropped=$("${P[@]}" -c "select coalesce(email_suppressed_reason, '-') from public.customers where id = '$D'")"; fi
}
cmp 1 "'c1@race.example'" " (the kept customer has it too)"
cmp 2 "'other22@race.example'" " (the kept customer has another address)"
# 23. an email bounce for the dropped record's message during a merge (backend review on #728, probe p1b; NN-8): the
#     bounce marks the message failed before it suppresses the customers, so it takes the customer-structure lock
#     before its first write. Before, it held the message row the merge moves and waited for the lock: a deadlock in
#     which the bounce died and the kept customer stayed unsuppressed. Now: no deadlock, the kept customer is suppressed
K23=0e540000-0000-0000-0000-000000000231; D23=0e540000-0000-0000-0000-000000000232
"${P[@]}" -v ON_ERROR_STOP=1 > /dev/null <<SQL || echo "FAIL bounce fixtures"
insert into public.customers (id, business_id, first_name, email, created_at) values ('$D23', '$B', 'D23', 'b23@race.example', now());
insert into public.customers (id, business_id, first_name, email, created_at) values ('$K23', '$B', 'K23', 'b23@race.example', now() - interval '1 day');
insert into public.email_messages (business_id, customer_id, direction, status, to_email, external_message_id) values ('$B', '$D23', 'outbound', 'sent', 'b23@race.example', 'ext-race-23');
SQL
o1=$(mktemp); o2=$(mktemp)
( "${P[@]}" -c "begin" -c "select 1 from public.customers where id = '$K23' for no key update" -c "select pg_sleep(1.5)" -c "commit" > /dev/null 2>&1 ) &
mergeo "$K23" "$D23" 0.3 0 > "$o1" &
( "${P[@]}" -c "select pg_sleep(0.6)" -c "select public.zella_record_email_event('test-secret', '{\"type\": \"email.bounced\", \"data\": {\"email_id\": \"ext-race-23\", \"to\": [\"b23@race.example\"], \"bounce\": {\"type\": \"permanent\"}}}'::jsonb, 'evt-race-23')" > "$o2" 2>&1 ) &
wait
if ! grep -qi "deadlock\|error" "$o1" "$o2" && [ "$("${P[@]}" -c "select do_not_email and email_suppressed_reason = 'bounced' from public.customers where id = '$K23'")" = t ] \
   && [ "$("${P[@]}" -c "select status from public.customers where id = '$D23'")" = archived ]; then
  echo "PASS an email bounce for the dropped record's message during a merge: no deadlock, the merge commits and the kept customer is suppressed (bounced)"
else echo "FAIL bounce during a merge: $(grep -hi "deadlock\|error" "$o1" "$o2" | head -1) kept=$("${P[@]}" -c "select do_not_email || ':' || coalesce(email_suppressed_reason, '-') from public.customers where id = '$K23'")"; fi
rm -f "$o1" "$o2"
# 24. zella_recover_orphaned_work during a merge: it resets a stuck task of the dropped record before it changes any
#     customer, so it takes the lock of every business it changes before its first write. Before, it held that task
#     (which the merge moves) and waited for the lock: a deadlock. Now: no deadlock, the task moves to the kept
#     customer and is reset
U24=0e540000-0000-0000-0000-0000000000e4; K24=0e540000-0000-0000-0000-000000000241; D24=0e540000-0000-0000-0000-000000000242
O24=0e540000-0000-0000-0000-000000000243; T24=0e540000-0000-0000-0000-000000000244
"${P[@]}" -v ON_ERROR_STOP=1 > /dev/null <<SQL || echo "FAIL recover fixtures"
insert into auth.users (id, email, email_confirmed_at) values ('$U24', 'gone24@race.test', now());
insert into public.profiles (id) values ('$U24') on conflict do nothing;
insert into public.business_members (business_id, user_id, role, status) values ('$B', '$U24', 'staff', 'suspended');
insert into public.customers (id, business_id, first_name) values ('$K24', '$B', 'K24'), ('$D24', '$B', 'D24');
insert into public.customers (id, business_id, first_name, assigned_to) values ('$O24', '$B', 'O24', '$U24');
insert into public.followup_tasks (id, business_id, customer_id, kind, channel, due_at, status, claimed_at, attempts, max_attempts)
values ('$T24', '$B', '$D24', 'lead_reactivation', 'sms', now(), 'in_progress', now() - interval '1 hour', 0, 3);
SQL
o1=$(mktemp); o2=$(mktemp)
( "${P[@]}" -c "begin" -c "select 1 from public.customers where id = '$K24' for no key update" -c "select pg_sleep(1.5)" -c "commit" > /dev/null 2>&1 ) &
mergeo "$K24" "$D24" 0.2 0 > "$o1" &
( "${P[@]}" -c "select pg_sleep(0.5)" -c "select public.zella_recover_orphaned_work() >= 0" > "$o2" 2>&1 ) &
wait
if ! grep -qi "deadlock\|error" "$o1" "$o2" && [ "$("${P[@]}" -c "select customer_id = '$K24' and status = 'pending' from public.followup_tasks where id = '$T24'")" = t ] \
   && [ "$("${P[@]}" -c "select assigned_to is null from public.customers where id = '$O24'")" = t ]; then
  echo "PASS orphaned work recovery during a merge: no deadlock, the stuck task moves to the kept customer and is reset"
else echo "FAIL recovery during a merge: $(grep -hi "deadlock\|error" "$o1" "$o2" | head -1)"; fi
rm -f "$o1" "$o2"
# 25. zella_rebalance_assignments during a merge: it reassigns the dropped record's callback (an away member's) and then
#     a new lead of the same business, so it takes the lock of every business it changes, in business id order,
#     before its first write. Before, it held that callback (which the merge moves) and waited for the lock: a
#     deadlock. Now: no deadlock, the callback moves to the kept customer and both are reassigned
U25=0e540000-0000-0000-0000-0000000000e5; K25=0e540000-0000-0000-0000-000000000251; D25=0e540000-0000-0000-0000-000000000252
L25=0e540000-0000-0000-0000-000000000253; C25=0e540000-0000-0000-0000-000000000254
"${P[@]}" -v ON_ERROR_STOP=1 > /dev/null <<SQL || echo "FAIL rebalance fixtures"
insert into auth.users (id, email, email_confirmed_at) values ('$U25', 'away25@race.test', now());
insert into public.profiles (id) values ('$U25') on conflict do nothing;
insert into public.business_members (business_id, user_id, role, status, accepts_work) values ('$B', '$U25', 'staff', 'active', false);
insert into public.customers (id, business_id, first_name) values ('$K25', '$B', 'K25'), ('$D25', '$B', 'D25');
insert into public.customers (id, business_id, first_name, lead_stage) values ('$L25', '$B', 'L25', 'new');
insert into public.callbacks (id, business_id, customer_id, assigned_to, status) values ('$C25', '$B', '$D25', '$U25', 'new');
update public.customers set assigned_to = null where id = '$L25';   -- a new lead is assigned on insert; this one waits for rebalancing
SQL
o1=$(mktemp); o2=$(mktemp)
( "${P[@]}" -c "begin" -c "select 1 from public.customers where id = '$K25' for no key update" -c "select pg_sleep(1.5)" -c "commit" > /dev/null 2>&1 ) &
mergeo "$K25" "$D25" 0.2 0 > "$o1" &
( "${P[@]}" -c "select pg_sleep(0.5)" -c "select public.zella_rebalance_assignments() >= 0" > "$o2" 2>&1 ) &
wait
if ! grep -qi "deadlock\|error" "$o1" "$o2" && [ "$("${P[@]}" -c "select customer_id = '$K25' and assigned_to is distinct from '$U25' and assigned_to is not null from public.callbacks where id = '$C25'")" = t ] \
   && [ "$("${P[@]}" -c "select assigned_to is not null from public.customers where id = '$L25'")" = t ]; then
  echo "PASS rebalancing during a merge: no deadlock, the dropped record's callback moves to the kept customer, and the callback and the new lead are reassigned"
else echo "FAIL rebalancing during a merge: $(grep -hi "deadlock\|error" "$o1" "$o2" | head -1) cb=$("${P[@]}" -c "select customer_id || ':' || coalesce(assigned_to::text, '-') from public.callbacks where id = '$C25'")"; fi
rm -f "$o1" "$o2"
# 26. a START sent with the dropped record's id while a merge runs (backend review on #728, probe p6; NN-8 both ways):
#     the dropped record texted STOP earlier and the kept one START, so the merge carries the opt-out at the merge time.
#     The START waits for the merge in the consent write guard; it was stamped before that wait, so it was older than
#     the carried opt-out and lost to it. The guard now dates a row it redirects no earlier than the end of that wait
#     (keeping the time it arrived in its evidence, received_at), so the customer's START wins
K26=0e540000-0000-0000-0000-000000000261; D26=0e540000-0000-0000-0000-000000000262; V26=0e540000-0000-0000-0000-000000000263
"${P[@]}" -v ON_ERROR_STOP=1 > /dev/null <<SQL || echo "FAIL start fixtures"
insert into public.customers (id, business_id, first_name, phone) values ('$D26', '$B', 'D26', '+15555550961'), ('$K26', '$B', 'K26', '+15555550962');
insert into public.conversations (id, business_id, customer_id, channel) values ('$V26', '$B', '$D26', 'sms');
select public.zella_record_consent('$B', 'sms', 'opted_out', 'inbound_sms_keyword', '$D26', null, null, 'transactional', 'STOP', '{}'::jsonb);
select pg_sleep(0.05);
select public.zella_record_consent('$B', 'sms', 'opted_in', 'inbound_sms_keyword', '$K26', null, null, 'transactional', 'START', '{}'::jsonb);
SQL
o1=$(mktemp); o2=$(mktemp)
( "${P[@]}" -c "begin" -c "select 1 from public.conversations where id = '$V26' for update" -c "select pg_sleep(2)" -c "commit" > /dev/null 2>&1 ) &
mergeo "$K26" "$D26" 0.2 0 > "$o1" &
( "${P[@]}" -c "select pg_sleep(0.6)" -c "select public.zella_record_consent('$B', 'sms', 'opted_in', 'inbound_sms_keyword', '$D26', null, null, 'transactional', 'START', '{}'::jsonb) is not null" > "$o2" 2>&1 ) &
wait
if ! grep -qi "deadlock\|error" "$o1" "$o2" && [ "$(can "$K26")" = t ] \
   && [ "$("${P[@]}" -c "select count(*) from public.contact_consents where customer_id = '$K26' and keyword = 'START' and evidence ? 'received_at' and evidence ->> 'redirected_from_merged' = '$D26' and recorded_at >= (evidence ->> 'received_at')::timestamptz")" = 1 ]; then
  echo "PASS a START sent with the dropped record's id while the merge runs is dated after the merge wait and wins over the carried opt-out (its arrival time kept as received_at)"
else echo "FAIL START during a merge against the carried opt-out: $(grep -hi "deadlock\|error" "$o1" "$o2" | head -1) can=$(can "$K26")"; fi
rm -f "$o1" "$o2"
# 27. a write through a merged-away id after the merge, with its own older date (a service-role import, say), keeps
#     that date on the kept customer (tenant review on #728): only a write that raced the merge (its transaction began
#     before the merge time, and it is dated before it) is re-dated, as in case 26
K27=0e540000-0000-0000-0000-000000000271; D27=0e540000-0000-0000-0000-000000000272
"${P[@]}" -v ON_ERROR_STOP=1 > /dev/null <<SQL || echo "FAIL backdated fixtures"
insert into public.customers (id, business_id, first_name, phone) values ('$D27', '$B', 'D27', '+15555550971'), ('$K27', '$B', 'K27', '+15555550972');
SQL
merge1 "$K27" "$D27"
o1=$(mktemp)
"${P[@]}" > "$o1" 2>&1 <<SQL
insert into public.contact_consents (business_id, customer_id, channel, purpose, status, source, recorded_at)
values ('$B', '$D27', 'email', 'marketing', 'opted_in', 'import', '2026-11-01 09:00:00+00');
SQL
if ! grep -qi error "$o1" && [ "$("${P[@]}" -c "select count(*) from public.contact_consents where customer_id = '$K27' and source = 'import' and recorded_at = '2026-11-01 09:00:00+00'
       and evidence ->> 'redirected_from_merged' = '$D27' and not (evidence ? 'received_at')")" = 1 ]; then
  echo "PASS a backdated write through a merged-away id after the merge lands on the kept customer with its own date (it didn't race the merge)"
else echo "FAIL backdated write after the merge: $(grep -m1 -i error "$o1") $("${P[@]}" -c "select recorded_at || ' ' || evidence::text from public.contact_consents where customer_id = '$K27' and source = 'import'")"; fi
rm -f "$o1"
# 28. a shared-lock writer holds the business's customer-structure lock and updates the dropped record, then the kept
#     one, while a merge of that pair starts (CodeAnt P1 on #728): the merge takes its exclusive lock right after its
#     role check, before any customer row lock, so it waits holding nothing. No deadlock: the writer finishes, then the
#     merge
K28=0e540000-0000-0000-0000-000000000281; D28=0e540000-0000-0000-0000-000000000282
"${P[@]}" -v ON_ERROR_STOP=1 > /dev/null <<SQL || echo "FAIL lock order fixtures"
insert into public.customers (id, business_id, first_name, phone) values ('$D28', '$B', 'D28', '+15555550981'), ('$K28', '$B', 'K28', '+15555550982');
SQL
o1=$(mktemp); o2=$(mktemp)
( "${P[@]}" -c "begin" -c "select pg_catalog.pg_advisory_xact_lock_shared(pg_catalog.hashtextextended('zella_merge|$B', 0))" \
    -c "update public.customers set notes = 'w28' where id = '$D28'" -c "select pg_sleep(1)" -c "update public.customers set notes = 'w28' where id = '$K28'" -c "commit" > "$o1" 2>&1 ) &
mergeo "$K28" "$D28" 0.3 0 > "$o2" &
wait
if ! grep -qi "deadlock\|error" "$o1" "$o2" && [ "$("${P[@]}" -c "select status from public.customers where id = '$D28'")" = archived ] \
   && [ "$("${P[@]}" -c "select notes from public.customers where id = '$K28'")" != "" ]; then
  echo "PASS a merge of a record a shared-lock writer is changing waits for that writer holding nothing: no deadlock, both complete"
else echo "FAIL merge against a shared-lock writer: $(grep -hi "deadlock\|error" "$o1" "$o2" | head -1)"; fi
rm -f "$o1" "$o2"
# 29. a START sent with the KEPT record's own id while a merge runs (CodeAnt P1 on #728, owner ruling; NN-8 both ways):
#     as in case 26, the dropped record texted STOP earlier and the kept one START, so the merge carries the opt-out at
#     the merge time. The second START waits for the merge's lock on the kept customer; it was stamped before that
#     wait. The guard re-dates any write that raced a merge which touched its customer (that merge's time is later than
#     the row's date, and the write's transaction began before it), whether or not the id changed, so this START wins
K29=0e540000-0000-0000-0000-000000000291; D29=0e540000-0000-0000-0000-000000000292; V29=0e540000-0000-0000-0000-000000000293
"${P[@]}" -v ON_ERROR_STOP=1 > /dev/null <<SQL || echo "FAIL kept start fixtures"
insert into public.customers (id, business_id, first_name, phone) values ('$D29', '$B', 'D29', '+15555550991'), ('$K29', '$B', 'K29', '+15555550992');
insert into public.conversations (id, business_id, customer_id, channel) values ('$V29', '$B', '$D29', 'sms');
select public.zella_record_consent('$B', 'sms', 'opted_out', 'inbound_sms_keyword', '$D29', null, null, 'transactional', 'STOP', '{}'::jsonb);
select pg_sleep(0.05);
select public.zella_record_consent('$B', 'sms', 'opted_in', 'inbound_sms_keyword', '$K29', null, null, 'transactional', 'START', '{}'::jsonb);
SQL
o1=$(mktemp); o2=$(mktemp)
( "${P[@]}" -c "begin" -c "select 1 from public.conversations where id = '$V29' for update" -c "select pg_sleep(2)" -c "commit" > /dev/null 2>&1 ) &
mergeo "$K29" "$D29" 0.2 0 > "$o1" &
( "${P[@]}" -c "select pg_sleep(0.6)" -c "select public.zella_record_consent('$B', 'sms', 'opted_in', 'inbound_sms_keyword', '$K29', null, null, 'transactional', 'START', '{}'::jsonb) is not null" > "$o2" 2>&1 ) &
wait
if ! grep -qi "deadlock\|error" "$o1" "$o2" && [ "$("${P[@]}" -c "select status from public.customers where id = '$D29'")" = archived ] && [ "$(can "$K29")" = t ] \
   && [ "$("${P[@]}" -c "select count(*) from public.contact_consents where customer_id = '$K29' and keyword = 'START' and evidence ? 'received_at' and not (evidence ? 'redirected_from_merged') and recorded_at > (evidence ->> 'received_at')::timestamptz
          and recorded_at > (select recorded_at from public.contact_consents where customer_id = '$K29' and evidence ? 'carried_by_merge')")" = 1 ]; then
  echo "PASS a START sent with the kept record's own id while the merge runs is dated after the merge wait and wins over the carried opt-out (its arrival time kept as received_at)"
else echo "FAIL START with the kept id during a merge against the carried opt-out: $(grep -hi "deadlock\|error" "$o1" "$o2" | head -1) can=$(can "$K29")"; fi
rm -f "$o1" "$o2"
# 30. a write with the kept record's own id after the merge, with its own older date, keeps that date (it didn't race
#     the merge: its transaction began after the merge time), as case 27 for a merged-away id
K30=0e540000-0000-0000-0000-000000000301; D30=0e540000-0000-0000-0000-000000000302
"${P[@]}" -v ON_ERROR_STOP=1 > /dev/null <<SQL || echo "FAIL kept backdated fixtures"
insert into public.customers (id, business_id, first_name, phone) values ('$D30', '$B', 'D30', '+15555550993'), ('$K30', '$B', 'K30', '+15555550994');
select public.zella_record_consent('$B', 'sms', 'opted_out', 'inbound_sms_keyword', '$D30', null, null, 'transactional', 'STOP', '{}'::jsonb);
select pg_sleep(0.05);
select public.zella_record_consent('$B', 'sms', 'opted_in', 'inbound_sms_keyword', '$K30', null, null, 'transactional', 'START', '{}'::jsonb);
SQL
merge1 "$K30" "$D30"
o1=$(mktemp)
"${P[@]}" > "$o1" 2>&1 <<SQL
insert into public.contact_consents (business_id, customer_id, channel, purpose, status, source, recorded_at)
values ('$B', '$K30', 'email', 'marketing', 'opted_in', 'import', '2026-11-01 09:00:00+00');
SQL
if ! grep -qi error "$o1" && [ -n "$("${P[@]}" -c "select 1 from public.contact_consents where customer_id = '$K30' and evidence ? 'carried_by_merge'")" ] \
   && [ "$("${P[@]}" -c "select count(*) from public.contact_consents where customer_id = '$K30' and source = 'import' and recorded_at = '2026-11-01 09:00:00+00' and not (evidence ? 'received_at')")" = 1 ]; then
  echo "PASS a backdated write with the kept record's own id after the merge keeps its own date (it didn't race the merge)"
else echo "FAIL backdated write with the kept id after the merge: $(grep -m1 -i error "$o1") $("${P[@]}" -c "select recorded_at || ' ' || coalesce(evidence::text, '') from public.contact_consents where customer_id = '$K30' and source = 'import'")"; fi
rm -f "$o1"
# 31. the other side of cases 27 and 30 (the backend specialist on #728): a write with its own older date, from a
#     transaction that began BEFORE the merge and that lands after it, did race the merge, so the guard re-dates it to
#     the end of its wait (by design: it can't tell an explicit backdate from a stamp taken before the wait), keeping
#     the date it gave as received_at. Here an import with the kept record's own id
K31=0e540000-0000-0000-0000-000000000311; D31=0e540000-0000-0000-0000-000000000312
"${P[@]}" -v ON_ERROR_STOP=1 > /dev/null <<SQL || echo "FAIL raced backdated fixtures"
insert into public.customers (id, business_id, first_name, phone) values ('$D31', '$B', 'D31', '+15555550995'), ('$K31', '$B', 'K31', '+15555550996');
select public.zella_record_consent('$B', 'sms', 'opted_out', 'inbound_sms_keyword', '$D31', null, null, 'transactional', 'STOP', '{}'::jsonb);
select pg_sleep(0.05);
select public.zella_record_consent('$B', 'sms', 'opted_in', 'inbound_sms_keyword', '$K31', null, null, 'transactional', 'START', '{}'::jsonb);
SQL
o1=$(mktemp); o2=$(mktemp)
( "${P[@]}" -c "begin" -c "select now()" -c "select pg_sleep(1.2)" \
    -c "insert into public.contact_consents (business_id, customer_id, channel, purpose, status, source, recorded_at) values ('$B', '$K31', 'email', 'marketing', 'opted_in', 'import', '2026-11-01 09:00:00+00')" \
    -c "commit" > "$o2" 2>&1 ) &
mergeo "$K31" "$D31" 0.3 0 > "$o1" &
wait
if ! grep -qi "deadlock\|error" "$o1" "$o2" && [ "$("${P[@]}" -c "select status from public.customers where id = '$D31'")" = archived ] \
   && [ "$("${P[@]}" -c "select count(*) from public.contact_consents where customer_id = '$K31' and source = 'import'
          and public.zella_evidence_time(evidence, 'received_at') = '2026-11-01 09:00:00+00'
          and recorded_at > (select recorded_at from public.contact_consents where customer_id = '$K31' and evidence -> 'carried_by_merge' = 'true'::jsonb)")" = 1 ]; then
  echo "PASS a backdated write from a transaction that began before the merge is re-dated after the merge wait (by design), its own date kept as received_at"
else echo "FAIL raced backdated write: $(grep -hi "deadlock\|error" "$o1" "$o2" | head -1) $("${P[@]}" -c "select recorded_at || ' ' || coalesce(evidence::text, '') from public.contact_consents where customer_id = '$K31' and source = 'import'")"; fi
rm -f "$o1" "$o2"
# 32. a STOP from the dropped record's number while a merge runs, when a THIRD, older customer shares that number
#     (CodeAnt P1 on #728): the keyword handler found its customer by the number (the oldest, the third one), so it never
#     waited for the merge and committed after the merge had read the records' consent, outside it. Now every consent
#     write that finds its customer by phone or email takes the business's customer-structure lock, shared, first: the
#     STOP waits for the merge (which holds it exclusive), then lands on the number's live customer (the third one,
#     the dropped record's number now gone), both opt-outs recorded, its do-not-text set, nothing on the archived record
T32=0e540000-0000-0000-0000-000000000323; K32=0e540000-0000-0000-0000-000000000321; D32=0e540000-0000-0000-0000-000000000322
"${P[@]}" -v ON_ERROR_STOP=1 > /dev/null <<SQL || echo "FAIL third shared number fixtures"
insert into public.customers (id, business_id, first_name, phone, created_at) values ('$T32', '$B', 'T32', '+15555550997', now() - interval '30 days');
insert into public.customers (id, business_id, first_name, phone) values ('$D32', '$B', 'D32', '+15555550997'), ('$K32', '$B', 'K32', '+15555550998');
SQL
o1=$(mktemp); o2=$(mktemp)
mergeo "$K32" "$D32" 0.2 1.5 > "$o1" 2>&1 &
( "${P[@]}" -c "select pg_sleep(0.6)" -c "select 'STOP_SENT ' || extract(epoch from clock_timestamp())" -c "select public.zella_handle_inbound_sms_keyword('$B', '+15555550997', 'STOP') ->> 'action'" -c "select 'STOP_DONE ' || extract(epoch from clock_timestamp())" > "$o2" 2>&1 ) &
wait
# both times come from the sessions themselves: read by a third connection once the merge was over, a busy server made a STOP that had waited
# look 0.1 ms too early (24 Dec 2026). Sent before the merge was let go and done after it: it waited
md=$(sed -n 's/^MERGE_HELD //p' "$o1"); ss=$(sed -n 's/^STOP_SENT //p' "$o2"); sd=$(sed -n 's/^STOP_DONE //p' "$o2")
if ! grep -qi "deadlock\|error" "$o1" "$o2" && grep -q "^opted_out$" "$o2" && [ -n "$md" ] && [ -n "$ss" ] && [ -n "$sd" ] \
   && [ "$(awk -v s="$ss" -v a="$sd" -v b="$md" 'BEGIN { print (s < b && a >= b) ? "t" : "f" }')" = t ] \
   && [ "$("${P[@]}" -c "select status from public.customers where id = '$D32'")" = archived ] \
   && [ "$("${P[@]}" -c "select count(*) from public.contact_consents where customer_id = '$T32' and keyword = 'STOP' and status = 'opted_out'")" = 2 ] \
   && [ "$("${P[@]}" -c "select do_not_sms from public.customers where id = '$T32'")" = t ] \
   && [ "$("${P[@]}" -c "select count(*) from public.contact_consents where customer_id = '$D32'")" = 0 ]; then
  echo "PASS a STOP from the dropped number while a merge runs, a third older customer sharing it: it waits for the merge, then lands on that number's live customer, both opt-outs recorded"
else echo "FAIL STOP with a third customer on the number during a merge: $(grep -hi "deadlock\|error" "$o1" "$o2" | head -1) stop_sent=$ss stop_done=$sd merge_held=$md; the dropped record, opt outs of the third and the dropped one, do not text: $("${P[@]}" -c "select (select status from public.customers where id = '$D32') || ' ' || (select count(*) from public.contact_consents where customer_id = '$T32') || ' ' || (select count(*) from public.contact_consents where customer_id = '$D32') || ' ' || (select do_not_sms from public.customers where id = '$T32')")"; fi
rm -f "$o1" "$o2"
