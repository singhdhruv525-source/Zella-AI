#!/usr/bin/env bash
# An erase against a merge (backend review on #728, owner ruling). Run by run.sh on an ISOLATED database with the main
# erase chain's qualification and lost-reason files, the tie file and the D-247 file applied ($1): production's
# zella_erase_customer can't erase at all (its NOT NULL qualification), so the chain's fix comes first. Made up data
# (SEC-4). Prints PASS/FAIL lines.
set -u
DB="$1"; P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d "$DB")
B=0e550000-0000-0000-0000-0000000000a1; O=0e550000-0000-0000-0000-0000000000e1
K=0e550000-0000-0000-0000-000000000011; D=0e550000-0000-0000-0000-000000000012; T=0e550000-0000-0000-0000-000000000013
"${P[@]}" -v ON_ERROR_STOP=1 > /dev/null <<SQL || { echo "FAIL erase fixtures"; exit 0; }
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('$B', 'Erase race', 'UTC', true, 'active');
insert into auth.users (id, email, email_confirmed_at) values ('$O', 'owner@erase.test', now());
insert into public.profiles (id) values ('$O') on conflict do nothing;
insert into public.business_members (business_id, user_id, role, status) values ('$B', '$O', 'owner', 'active');
insert into public.customers (id, business_id, first_name, phone) values ('$K', '$B', 'K', '+15555550931'), ('$D', '$B', 'D', '+15555550932');
insert into public.sms_messages (business_id, customer_id, direction, message_body) values ('$B', '$D', 'inbound', 'hello');
insert into public.followup_tasks (id, business_id, customer_id, kind, channel, due_at, max_attempts) values ('$T', '$B', '$D', 'lead_reactivation', 'sms', now(), 1);
SQL
as_owner() { echo "begin; select set_config('request.jwt.claims', '{\"sub\": \"$O\", \"role\": \"authenticated\", \"aal\": \"aal2\"}', true); set local role authenticated;"; }
# the erase writes the customer's messages first, then waits on the task row a session holds; a merge of that customer
# starts meanwhile. Before: the merge held both customers and waited for the messages, the erase waited for the
# customer (a deadlock). Now the erase holds the customer-structure lock (shared) from before its first write, so the
# merge waits for it: no deadlock, the erase completes, and the merge is refused (the record is erased)
o1=$(mktemp); o2=$(mktemp)
( "${P[@]}" -c "begin" -c "select 1 from public.followup_tasks where id = '$T' for update" -c "select pg_sleep(1.5)" -c "commit" > /dev/null 2>&1 ) &
"${P[@]}" > "$o1" 2>&1 <<SQL &
select pg_sleep(0.2);
$(as_owner)
select public.zella_erase_customer('$B', '$D');
commit;
SQL
"${P[@]}" > "$o2" 2>&1 <<SQL &
select pg_sleep(0.5);
$(as_owner)
select public.zella_merge_customers('$B', '$K', '$D') is not null;
commit;
SQL
wait
if ! grep -qi "deadlock" "$o1" "$o2" && grep -q "^erased$" "$o1" && grep -q "ERROR:  MERGE_ALREADY_MERGED" "$o2" \
   && [ "$("${P[@]}" -c "select first_name = 'Deleted' and status = 'archived' and do_not_contact and not (metadata ? 'merged_into') from public.customers where id = '$D'")" = t ] \
   && [ "$("${P[@]}" -c "select status = 'active' and not coalesce(do_not_contact, false) from public.customers where id = '$K'")" = t ] \
   && [ "$("${P[@]}" -c "select message_body from public.sms_messages where customer_id = '$D'")" = "[removed]" ]; then
  echo "PASS an erase against a merge of that customer: no deadlock, the erase completes and the merge is refused (MERGE_ALREADY_MERGED); the kept customer is untouched"
else echo "FAIL erase against a merge: $(grep -hi "deadlock\|error" "$o1" "$o2" | head -1) erase=$(tail -1 "$o1")"; fi
rm -f "$o1" "$o2"
