#!/usr/bin/env bash
# Zella Voice: the rollback of sql/zella_erase_customer_everything.sql never runs while an erasure that will mark its
# customer (its 'customer_erased' audit record) is in flight (D-232; the rollback's ROLLBACK_BLOCKED check). Usage: rollback_race.sh <db>, on a database
# built with the file applied and no customer erased yet (isolated test server only, QA-1; called by run.sh
# after its guard). Fake values only (SEC-4).
# Session E, the owner, erases a customer. A trigger this test adds holds E inside zella_erase_customer_records (at its
# meta_contacts update, a table only that function touches, after it has locked the customer row: row share on
# customers) before the customer is marked. Session
# R then runs the rollback. E goes on only once R is seen waiting on a lock in pg_locks (the activity snapshot cleared
# before every look), or once R has finished. The rollback must then refuse (ROLLBACK_BLOCKED, the file left as it is)
# or wait for E; it must never finish while E goes on to mark its customer. With a lock that doesn't wait for E's row
# lock (share mode), R checks, finds no erased customer, rolls back and commits, and E marks its customer afterwards
# with no guard left: that is what this test catches. Prints "RB_RACE_OK" or "RB_RACE_FAIL <why>". Run-unique names.
set -uo pipefail
DB=$1
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
EAPP="zr_rb_race_e_$$_$RANDOM"; RAPP="zr_rb_race_r_$$_$RANDOM"
ELOG=$(mktemp); RLOG=$(mktemp)
TRG="zr_rb_race_hold_$$_$RANDOM"
cleanup() { "${P[@]}" -c "drop trigger if exists $TRG on public.meta_contacts" -c "drop function if exists public.$TRG()" > /dev/null 2>&1; rm -f "$ELOG" "$RLOG"; }
trap cleanup EXIT
[ "$("${P[@]}" -c "select count(*) from public.audit_logs where entity_type = 'customer' and action = 'customer_erased'")" = 0 ] || { echo "RB_RACE_FAIL a customer was already erased"; exit 1; }
ids=$("${P[@]}" <<'SQL'
with i as (select id from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1),
     b as (insert into public.businesses (name, industry_id, is_active) select 'Rollback race test', id, true from i returning id),
     u as (insert into auth.users (id, email, email_confirmed_at) values (gen_random_uuid(), 'rb-race-' || gen_random_uuid() || '@example.com', now()) returning id),
     m as (insert into public.business_members (business_id, user_id, role, status) select b.id, u.id, 'owner', 'active' from b, u returning business_id),
     c as (insert into public.customers (business_id, first_name, phone) select id, 'RBSECRET', '+15555550180' from b returning id, business_id),
     a as (insert into public.meta_contacts (business_id, channel, external_id, display_name, customer_id)
           select business_id, 'messenger', 'rb-race-' || gen_random_uuid(), 'RBSECRET', id from c returning id)
select c.business_id || ' ' || c.id || ' ' || u.id from c, u, m, a;
SQL
)
read -r biz cust owner <<< "$ids"
[ -n "${owner:-}" ] || { echo "RB_RACE_FAIL setup"; exit 1; }
# the hold: only this test's business's Meta contact, only in E's session
"${P[@]}" > /dev/null <<SQL || { echo "RB_RACE_FAIL hold trigger"; exit 1; }
create function public.$TRG() returns trigger language plpgsql security definer set search_path = pg_catalog as \$f\$
declare n integer := 0;
begin
  if new.business_id = '$biz' and current_setting('application_name') = '$EAPP' then
    loop
      perform pg_stat_clear_snapshot();
      if exists (select 1 from pg_locks l join pg_stat_activity a on a.pid = l.pid
                  where a.datname = current_database() and a.application_name = '$RAPP' and not l.granted) then
        raise notice 'ROLLBACK_WAITED'; exit;
      end if;
      exit when exists (select 1 from pg_stat_activity a where a.datname = current_database() and a.application_name = '${RAPP}_done');
      n := n + 1; if n > 300 then raise exception 'RB_RACE_TIMEOUT: the rollback neither waited nor finished'; end if;
      perform pg_sleep(0.05);
    end loop;
  end if;
  return new;
end \$f\$;
create trigger $TRG before update on public.meta_contacts for each row execute function public.$TRG();
SQL
# E: the owner erases the customer; held inside the erasure by the trigger
( PGAPPNAME=$EAPP "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '$owner', 'role', 'authenticated', 'aal', 'aal1')::text, true);
    set local role authenticated; select public.zella_erase_customer('$biz', '$cust'); commit;" > "$ELOG" 2>&1; echo "e $?" >> "$ELOG" ) &
epid=$!
# R starts only once E is held inside the erasure
n=0; until [ "$("${P[@]}" -c "select count(*) from pg_stat_activity where datname = current_database() and application_name = '$EAPP' and wait_event = 'PgSleep'")" = 1 ]; do
  n=$((n + 1)); [ $n -gt 200 ] && { wait "$epid"; echo "RB_RACE_FAIL the erasure was never held: $(cat "$ELOG")"; exit 1; }
  kill -0 "$epid" 2> /dev/null || { wait "$epid"; echo "RB_RACE_FAIL the erasure ended early: $(cat "$ELOG")"; exit 1; }
  "${P[@]}" -c "select pg_sleep(0.05)" > /dev/null; done
PGAPPNAME=$RAPP "${P[@]}" -f "$REPO/sql/rollback/zella_erase_customer_everything_rollback.sql" > "$RLOG" 2>&1; rrc=$?
PGAPPNAME=${RAPP}_done "${P[@]}" -c "select pg_sleep(1)" > /dev/null &
wait "$epid"
wait
marked=$("${P[@]}" -c "select count(*) from public.audit_logs where entity_type = 'customer' and action = 'customer_erased' and entity_id = '$cust'")
guard=$("${P[@]}" -c "select to_regprocedure('public.zella_conversation_erased(uuid)') is not null")
if [ "$rrc" = 0 ] && [ "$marked" = 1 ]; then echo "RB_RACE_FAIL the rollback ran while the erasure marked its customer (guard left: $guard)"
elif ! grep -qx 'e 0' "$ELOG"; then echo "RB_RACE_FAIL the erasure: $(grep -m1 ERROR "$ELOG")"
elif [ "$rrc" = 0 ]; then echo "RB_RACE_FAIL the rollback ran (customer marked: $marked)"
elif ! grep -q "ROLLBACK_BLOCKED: 1 customer(s) were erased" "$RLOG" || [ "$guard" != t ] || [ "$marked" != 1 ]; then echo "RB_RACE_FAIL rollback: $(grep -m1 ERROR "$RLOG"); marked $marked, guard $guard"
elif ! grep -q ROLLBACK_WAITED "$ELOG"; then echo "RB_RACE_FAIL the rollback never waited for the erasure (not synchronized on the locks)"
else echo RB_RACE_OK; fi
