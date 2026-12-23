#!/usr/bin/env bash
# Zella Voice: an appointment booked for the customer while their erasure runs is erased too (D-139, PRV-5).
# Usage: race.sh <db>, on a database already built with sql/zella_erase_customer_everything.sql applied (isolated test
# server only, QA-1; called by run.sh after its guard). Session A books an appointment for the customer and keeps its
# transaction open; session B erases the customer meanwhile. The erasure locks the customer row first, so it waits for
# A's commit and then clears that appointment's title, description and notes. The description is cleared by
# zella_erase_customer itself, before its records helper: before the review fix, the customer row was locked only in
# that helper, so the description of a booking committed meanwhile was kept (the lock now comes before the first write). Prints "RACE_OK" or "RACE_FAIL <row>". Fake values (SEC-4).
# Synchronized on the locks themselves, never on timing: A holds its booking open until B is seen waiting on a lock in
# pg_locks (the activity snapshot cleared before every look), or until B's erasure has committed (without the row lock
# B never waits, which is the bug this test catches). B starts only once A is in that loop. Each look is limited to this
# run's database and run-unique application names, so two runs at once never see each other's sessions. If neither
# happens within 10 seconds, A stops with RACE_TIMEOUT and the test fails.
set -uo pipefail
DB=$1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
AAPP="zr_erase_race_a_$$_$RANDOM"; BAPP="zr_erase_race_b_$$_$RANDOM"
ALOG=$(mktemp); trap 'rm -f "$ALOG"' EXIT
ids=$("${P[@]}" <<'SQL'
with i as (select id from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1),
     b as (insert into public.businesses (name, industry_id, is_active) select 'Race test', id, true from i returning id),
     u as (insert into auth.users (id, email, email_confirmed_at) values (gen_random_uuid(), 'race-owner-' || gen_random_uuid() || '@example.com', now()) returning id),
     m as (insert into public.business_members (business_id, user_id, role, status) select b.id, u.id, 'owner', 'active' from b, u returning business_id),
     c as (insert into public.customers (business_id, first_name, phone) select id, 'RACESECRET', '+15555550150' from b returning id, business_id)
select c.business_id || ' ' || c.id || ' ' || u.id from c, u, m;
SQL
)
read -r biz cust owner <<< "$ids"
[ -n "${owner:-}" ] || { echo "RACE_FAIL setup"; exit 1; }
# A: book, then keep the transaction open until B waits on a lock or B's erasure has committed
( PGAPPNAME=$AAPP "${P[@]}" -c "begin" -c "insert into public.appointments (business_id, customer_id, title, description, internal_notes, start_time, end_time)
    values ('$biz', '$cust', 'RACESECRET booked', 'RACESECRET description', 'RACESECRET notes', now() + interval '1 day', now() + interval '1 day 1 hour')" \
  -c "do \$\$ declare n integer := 0; begin
        loop
          perform pg_stat_clear_snapshot();   -- else this transaction keeps its first view of pg_locks and pg_stat_activity
          exit when exists (select 1 from pg_locks l join pg_stat_activity a on a.pid = l.pid
                             where a.datname = current_database() and a.application_name = '$BAPP' and not l.granted)
                 or exists (select 1 from public.customers where id = '$cust' and first_name = 'Deleted');
          n := n + 1; if n > 200 then raise exception 'RACE_TIMEOUT: the erasure neither waited nor finished'; end if;
          perform pg_sleep(0.05); end loop; end \$\$" -c "commit" > "$ALOG" 2>&1; echo "a $?" >> "$ALOG" ) &
apid=$!
# B starts only once A holds its booking open (A is in its loop); up to 10 seconds
n=0; until [ "$("${P[@]}" -c "select count(*) from pg_stat_activity where datname = current_database() and application_name = '$AAPP' and wait_event = 'PgSleep'")" = 1 ]; do
  n=$((n + 1)); [ $n -gt 200 ] && { wait "$apid"; echo "RACE_FAIL session A never held its booking: $(cat "$ALOG")"; exit 1; }
  kill -0 "$apid" 2> /dev/null || { wait "$apid"; echo "RACE_FAIL session A ended early: $(cat "$ALOG")"; exit 1; }
  "${P[@]}" -c "select pg_sleep(0.05)" > /dev/null; done
# B: the owner erases the customer while A is still open
PGAPPNAME=$BAPP "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '$owner', 'role', 'authenticated', 'aal', 'aal1')::text, true);
  set local role authenticated; select public.zella_erase_customer('$biz', '$cust'); commit;" > /dev/null || { wait "$apid"; echo "RACE_FAIL erasure"; exit 1; }
wait "$apid"
grep -qx 'a 0' "$ALOG" || { echo "RACE_FAIL session A: $(cat "$ALOG")"; exit 1; }
row=$("${P[@]}" -c "select title || ' | ' || coalesce(description, '') || ' | ' || coalesce(internal_notes, '') from public.appointments where customer_id = '$cust'")
[[ -n "$row" && "$row" != *RACESECRET* ]] && echo RACE_OK || echo "RACE_FAIL $row"
