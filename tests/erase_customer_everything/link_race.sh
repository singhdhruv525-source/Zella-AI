#!/usr/bin/env bash
# Zella Voice: a row that links a customer while their erasure runs is refused once the erasure commits, never kept
# after it (D-232: late details for an erased customer are thrown away; D-139, PRV-5; found by review on #686).
# Usage: link_race.sh <db>, on a database already built with sql/zella_erase_customer_everything.sql applied (isolated
# test server only, QA-1; called by run.sh after its guard). Fake values only (SEC-4).
# The erasure goes first: session E, the owner, erases the customer and keeps its transaction open. Session B, a staff
# app or workflow, then books an appointment for that customer. B's insert waits for E (the customer row, which E
# holds FOR UPDATE). E commits once B is seen waiting on a lock in pg_locks (the activity snapshot cleared before
# every look), or once B has finished (without the fence B commits its booking after the erasure, which is the bug this
# test catches). B must then be refused with CUSTOMER_ERASED, no row of the booking may exist, and B must have waited.
# Synchronized on the locks, never on timing; run-unique application names; 10 second limits.
# Prints "LINK_RACE_OK" or "LINK_RACE_FAIL <why>".
set -uo pipefail
DB=$1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
EAPP="zr_link_race_e_$$_$RANDOM"; BAPP="zr_link_race_b_$$_$RANDOM"
ELOG=$(mktemp); BLOG=$(mktemp); trap 'rm -f "$ELOG" "$BLOG"' EXIT
ids=$("${P[@]}" <<'SQL'
with i as (select id from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1),
     b as (insert into public.businesses (name, industry_id, is_active) select 'Link race test', id, true from i returning id),
     u as (insert into auth.users (id, email, email_confirmed_at) values (gen_random_uuid(), 'link-race-' || gen_random_uuid() || '@example.com', now()) returning id),
     m as (insert into public.business_members (business_id, user_id, role, status) select b.id, u.id, 'owner', 'active' from b, u returning business_id),
     c as (insert into public.customers (business_id, first_name, phone) select id, 'LINKSECRET', '+15555550178' from b returning id, business_id)
select c.business_id || ' ' || c.id || ' ' || u.id from c, u, m;
SQL
)
read -r biz cust owner <<< "$ids"
[ -n "${owner:-}" ] || { echo "LINK_RACE_FAIL setup"; exit 1; }
# E: erase, then keep the transaction open until B waits on a lock or B has finished
( PGAPPNAME=$EAPP "${P[@]}" -c "begin" \
    -c "select set_config('request.jwt.claims', json_build_object('sub', '$owner', 'role', 'authenticated', 'aal', 'aal1')::text, true)" \
    -c "set local role authenticated" -c "select public.zella_erase_customer('$biz', '$cust')" -c "reset role" \
    -c "do \$\$ declare n integer := 0; begin
          loop
            perform pg_stat_clear_snapshot();
            if exists (select 1 from pg_locks l join pg_stat_activity a on a.pid = l.pid
                        where a.datname = current_database() and a.application_name = '$BAPP' and not l.granted) then
              raise notice 'B_WAITED'; exit;
            end if;
            exit when exists (select 1 from pg_stat_activity a where a.datname = current_database() and a.application_name = '${BAPP}_done');
            n := n + 1; if n > 200 then raise exception 'LINK_RACE_TIMEOUT: the booking neither waited nor finished'; end if;
            perform pg_sleep(0.05); end loop; end \$\$" -c "commit" > "$ELOG" 2>&1; echo "e $?" >> "$ELOG" ) &
epid=$!
# B starts only once E holds its erasure open (E is in its loop)
n=0; until [ "$("${P[@]}" -c "select count(*) from pg_stat_activity where datname = current_database() and application_name = '$EAPP' and wait_event = 'PgSleep'")" = 1 ]; do
  n=$((n + 1)); [ $n -gt 200 ] && { wait "$epid"; echo "LINK_RACE_FAIL the erasure never held: $(cat "$ELOG")"; exit 1; }
  kill -0 "$epid" 2> /dev/null || { wait "$epid"; echo "LINK_RACE_FAIL the erasure ended early: $(cat "$ELOG")"; exit 1; }
  "${P[@]}" -c "select pg_sleep(0.05)" > /dev/null; done
# B: a booking for the customer being erased; then it tells E it has finished (a session under the "done" name)
PGAPPNAME=$BAPP "${P[@]}" -c "insert into public.appointments (business_id, customer_id, title, description, internal_notes, start_time, end_time)
    values ('$biz', '$cust', 'LINKSECRET booked', 'LINKSECRET description', 'LINKSECRET notes', now() + interval '1 day', now() + interval '1 day 1 hour')" > "$BLOG" 2>&1
brc=$?
PGAPPNAME=${BAPP}_done "${P[@]}" -c "select pg_sleep(1)" > /dev/null &
wait "$epid"
wait
grep -qx 'e 0' "$ELOG" || { echo "LINK_RACE_FAIL the erasure: $(grep -m1 ERROR "$ELOG")"; exit 1; }
rows=$("${P[@]}" -c "select count(*) from public.appointments where business_id = '$biz' and (customer_id = '$cust' or title like 'LINKSECRET%')")
if [ "$brc" = 0 ] || [ "$rows" != 0 ]; then echo "LINK_RACE_FAIL the booking was kept after the erasure (insert exit $brc, $rows row(s))"
elif ! grep -q CUSTOMER_ERASED "$BLOG"; then echo "LINK_RACE_FAIL the booking failed, but not with CUSTOMER_ERASED: $(head -1 "$BLOG")"
elif ! grep -q B_WAITED "$ELOG"; then echo "LINK_RACE_FAIL the booking never waited for the open erasure (not synchronized on the locks)"
else echo LINK_RACE_OK; fi
