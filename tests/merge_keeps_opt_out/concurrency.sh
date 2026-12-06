#!/usr/bin/env bash
# Two sessions, a merge and a consent write at the same time (CodeAnt P1 on #728; NN-8). Run by run.sh on an ISOLATED
# database that already has the D-247 files applied ($1). Made up data (SEC-4). Prints PASS/FAIL lines.
set -u
DB="$1"; P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d "$DB")
B=0e540000-0000-0000-0000-0000000000a1; O=0e540000-0000-0000-0000-0000000000e1
K1=0e540000-0000-0000-0000-000000000011; D1=0e540000-0000-0000-0000-000000000012
K2=0e540000-0000-0000-0000-000000000021; D2=0e540000-0000-0000-0000-000000000022; C3=0e540000-0000-0000-0000-000000000031
K4=0e540000-0000-0000-0000-000000000041; D4=0e540000-0000-0000-0000-000000000042
"${P[@]}" -v ON_ERROR_STOP=1 > /dev/null <<SQL || { echo "FAIL concurrency fixtures"; exit 0; }
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('$B', 'Race', 'UTC', true, 'active');
insert into auth.users (id, email, email_confirmed_at) values ('$O', 'owner@race.test', now());
insert into public.profiles (id) values ('$O') on conflict do nothing;
insert into public.business_members (business_id, user_id, role, status) values ('$B', '$O', 'owner', 'active');
insert into public.customers (id, business_id, first_name, phone) values
  ('$K1', '$B', 'K1', '+15555550861'), ('$D1', '$B', 'D1', '+15555550862'),
  ('$K2', '$B', 'K2', '+15555550863'), ('$D2', '$B', 'D2', '+15555550864'), ('$C3', '$B', 'C3', '+15555550865'),
  ('$K4', '$B', 'K4', '+15555550866'), ('$D4', '$B', 'D4', '+15555550867');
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
  && [ -n "$("${P[@]}" -c "select 1 from public.audit_logs where business_id = '$B' and action = 'customer.merged_flag_carried' and entity_id = '$K1' limit 1")" ] \
  && echo "PASS a STOP for the dropped customer that waited on the merge lands on the kept customer, which reads opted out and gets do-not-text (audited)" \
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
