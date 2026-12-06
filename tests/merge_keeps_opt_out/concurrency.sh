#!/usr/bin/env bash
# Two sessions, a merge and a consent write at the same time (CodeAnt P1 on #728; NN-8). Run by run.sh on an ISOLATED
# database that already has the D-247 files applied ($1). Made up data (SEC-4). Prints PASS/FAIL lines.
set -u
DB="$1"; P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d "$DB")
B=0e540000-0000-0000-0000-0000000000a1; O=0e540000-0000-0000-0000-0000000000e1
K1=0e540000-0000-0000-0000-000000000011; D1=0e540000-0000-0000-0000-000000000012
K2=0e540000-0000-0000-0000-000000000021; D2=0e540000-0000-0000-0000-000000000022
"${P[@]}" -v ON_ERROR_STOP=1 > /dev/null <<SQL || { echo "FAIL concurrency fixtures"; exit 0; }
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('$B', 'Race', 'UTC', true, 'active');
insert into auth.users (id, email, email_confirmed_at) values ('$O', 'owner@race.test', now());
insert into public.profiles (id) values ('$O') on conflict do nothing;
insert into public.business_members (business_id, user_id, role, status) values ('$B', '$O', 'owner', 'active');
insert into public.customers (id, business_id, first_name, phone) values
  ('$K1', '$B', 'K1', '+15555550861'), ('$D1', '$B', 'D1', '+15555550862'),
  ('$K2', '$B', 'K2', '+15555550863'), ('$D2', '$B', 'D2', '+15555550864');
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
