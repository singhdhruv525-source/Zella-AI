#!/usr/bin/env bash
# Zella Voice: an appointment booked for the customer while their erasure runs is erased too (D-139, PRV-5).
# Usage: race.sh <db>, on a database already built with sql/zella_erase_customer_everything.sql applied (isolated test
# server only, QA-1; called by run.sh after its guard). Session A books an appointment for the customer and holds its
# transaction open; session B erases the customer meanwhile. The erasure locks the customer row first, so it waits for
# A's commit and then clears that appointment's title and notes. Prints "RACE_OK" or "RACE_FAIL <row>". Fake values (SEC-4).
set -uo pipefail
DB=$1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
ids=$("${P[@]}" <<'SQL'
with i as (select id from public.industries limit 1),
     b as (insert into public.businesses (name, industry_id, is_active) select 'Race test', id, true from i returning id),
     u as (insert into auth.users (id, email, email_confirmed_at) values (gen_random_uuid(), 'race-owner@example.com', now()) returning id),
     m as (insert into public.business_members (business_id, user_id, role, status) select b.id, u.id, 'owner', 'active' from b, u returning business_id),
     c as (insert into public.customers (business_id, first_name, phone) select id, 'RACESECRET', '+15555550150' from b returning id, business_id)
select c.business_id || ' ' || c.id || ' ' || u.id from c, u, m;
SQL
)
read -r biz cust owner <<< "$ids"
[ -n "${owner:-}" ] || { echo "RACE_FAIL setup"; exit 1; }
# A: book and hold the transaction open for 3 seconds
"${P[@]}" -c "begin; insert into public.appointments (business_id, customer_id, title, internal_notes, start_time, end_time)
  values ('$biz', '$cust', 'RACESECRET booked', 'RACESECRET notes', now() + interval '1 day', now() + interval '1 day 1 hour');
  select pg_sleep(3); commit;" > /dev/null &
apid=$!
sleep 1
# B: the owner erases the customer while A is still open
"${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '$owner', 'role', 'authenticated', 'aal', 'aal1')::text, true);
  set local role authenticated; select public.zella_erase_customer('$biz', '$cust'); commit;" > /dev/null || { echo "RACE_FAIL erasure"; wait "$apid"; exit 1; }
wait "$apid"
row=$("${P[@]}" -c "select title || ' | ' || coalesce(internal_notes, '') from public.appointments where customer_id = '$cust'")
[[ -n "$row" && "$row" != *RACESECRET* ]] && echo RACE_OK || echo "RACE_FAIL $row"
