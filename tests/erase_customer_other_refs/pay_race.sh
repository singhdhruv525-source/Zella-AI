#!/usr/bin/env bash
# Zella Voice: a payment recorded for a customer's charge while their erasure runs keeps its amount and loses its note
# (D-232; D-139 keeps money amounts for taxes; found by review on #698). Usage: pay_race.sh <db>, on a database built
# with sql/zella_erase_customer_other_refs.sql applied (isolated test server only, QA-1; called by run.sh after its
# guard). Fake values only (SEC-4). The erasure goes first: session E, the owner, erases the customer and keeps its
# transaction open. Session B, the server's money path, then records a payment with a note (zella_charge_payment_write).
# B waits for E (the customer, which zella_charge_payment_write now takes before the charge row: the erasure's order).
# E commits once B is seen waiting on a lock in pg_locks (the activity snapshot cleared before every look), or once B
# has finished. B must have waited, the payment must be recorded, and its note must be gone, with no deadlock.
# Synchronized on the locks, never on timing; run-unique application names; 10 second limits.
# Prints "PAY_RACE_OK" or "PAY_RACE_FAIL <why>".
set -uo pipefail
DB=$1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
EAPP="zr_pay_race_e_$$_$RANDOM"; BAPP="zr_pay_race_b_$$_$RANDOM"
ELOG=$(mktemp); BLOG=$(mktemp); trap 'rm -f "$ELOG" "$BLOG"' EXIT
ids=$("${P[@]}" <<'SQL'
with i as (select id from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1),
     b as (insert into public.businesses (name, industry_id, is_active) select 'Pay race test', id, true from i returning id),
     u as (insert into auth.users (id, email, email_confirmed_at) values (gen_random_uuid(), 'pay-race-' || gen_random_uuid() || '@example.com', now()) returning id),
     m as (insert into public.business_members (business_id, user_id, role, status) select b.id, u.id, 'owner', 'active' from b, u returning business_id),
     c as (insert into public.customers (business_id, first_name, phone) select id, 'PAYSECRET', '+15555550183' from b returning id, business_id),
     k as (insert into public.customer_charges (business_id, kind, amount_minor, currency, status, customer_id) select business_id, 'invoice', 5000, 'USD', 'open', id from c returning id)
select c.business_id || ' ' || c.id || ' ' || u.id || ' ' || k.id from c, u, m, k;
SQL
)
read -r biz cust owner charge <<< "$ids"
[ -n "${charge:-}" ] || { echo "PAY_RACE_FAIL setup"; exit 1; }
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
            n := n + 1; if n > 200 then raise exception 'PAY_RACE_TIMEOUT: the payment neither waited nor finished'; end if;
            perform pg_sleep(0.05); end loop; end \$\$" -c "commit" > "$ELOG" 2>&1; echo "e $?" >> "$ELOG" ) &
epid=$!
n=0; until [ "$("${P[@]}" -c "select count(*) from pg_stat_activity where datname = current_database() and application_name = '$EAPP' and wait_event = 'PgSleep'")" = 1 ]; do
  n=$((n + 1)); [ $n -gt 200 ] && { wait "$epid"; echo "PAY_RACE_FAIL the erasure never held: $(cat "$ELOG")"; exit 1; }
  kill -0 "$epid" 2> /dev/null || { wait "$epid"; echo "PAY_RACE_FAIL the erasure ended early: $(cat "$ELOG")"; exit 1; }
  "${P[@]}" -c "select pg_sleep(0.05)" > /dev/null; done
PGAPPNAME=$BAPP "${P[@]}" -c "select public.zella_charge_payment_write(null, 'manual', '$charge', 'payment', 1000, 'cash', 'PAYSECRET note', null, null)" > "$BLOG" 2>&1; brc=$?
PGAPPNAME=${BAPP}_done "${P[@]}" -c "select pg_sleep(1)" > /dev/null &
wait "$epid"
wait
grep -qx 'e 0' "$ELOG" || { echo "PAY_RACE_FAIL the erasure: $(grep -m1 ERROR "$ELOG")"; exit 1; }
row=$("${P[@]}" -c "select count(*) || '|' || coalesce(string_agg(coalesce(note, ''), ','), '') from public.customer_charge_payments where charge_id = '$charge'")
if [ "$brc" != 0 ]; then echo "PAY_RACE_FAIL the payment failed: $(head -1 "$BLOG")"
elif [ "$row" != "1|" ]; then echo "PAY_RACE_FAIL payment rows after the erasure: $row"
elif ! grep -q B_WAITED "$ELOG"; then echo "PAY_RACE_FAIL the payment never waited for the open erasure (not synchronized on the locks)"
else echo PAY_RACE_OK; fi
