#!/usr/bin/env bash
# Zella Voice: a writer racing a customer erasure never links the erased customer again (D-232, D-139 follow-up 4,
# PRV-5). Usage: race.sh <db>, on a database built with the erasure files applied (isolated test server only, QA-1;
# called by run.sh after its guard). For each writer (zella_relationship_save naming the customer as the related person,
# zella_create_charge and zella_recurring_save for the customer, and each for a record of the customer;
# zella_consent_record for the customer, for their record, and given by them for another customer; and
# zella_recurring_generate, which must not plan a visit from the erased customer's plan):
#   race:  session A erases the customer and holds its transaction open; session B (staff) calls the writer. B waits
#          for the erasure's lock on the customer row, then is refused with CUSTOMER_ERASED and writes nothing.
#   after: the same call once the erasure committed is refused too.
# Synchronized on the locks themselves, never on timing: A holds its transaction open until B is seen waiting on a lock
# in pg_locks (the activity snapshot cleared before every look). A also holds a run-unique advisory lock that B takes
# last, so B is always seen waiting: on the race itself, or, when it did not wait for A at all, on that last lock (then
# the checks below fail). Each look is limited to this run's database and run-unique application names; if neither
# happens within 10 seconds, A stops with RACE_TIMEOUT and the test fails. Prints "RACE_OK" or "RACE_FAIL <detail>".
# Fake values (SEC-4).
set -uo pipefail
DB=$1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
RUN="$$_$RANDOM"; AAPP="zr_or_race_a_$RUN"; BAPP="zr_or_race_b_$RUN"
DONE_KEY="hashtextextended('zr_or_race_done_$RUN', 0)"
ALOG=$(mktemp); BLOG=$(mktemp); trap 'rm -f "$ALOG" "$BLOG"' EXIT
setup() {   # a business with money and scheduling on, its owner, the customer to erase (X), their record, another customer (Y): "biz x y owner rec"
  "${P[@]}" <<SQL
with i as (select id from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1),
     b as (insert into public.businesses (name, industry_id, is_active) select 'Writer race test', id, true from i returning id),
     cap as (insert into public.business_capabilities (business_id, capability, enabled) select b.id, k, true from b, unnest(array['money', 'scheduling', 'records']) k
             on conflict do nothing returning business_id),
     u as (insert into auth.users (id, email, email_confirmed_at) values (gen_random_uuid(), 'race-owner-' || gen_random_uuid() || '@example.com', now()) returning id),
     m as (insert into public.business_members (business_id, user_id, role, status) select b.id, u.id, 'owner', 'active' from b, u returning business_id),
     x as (insert into public.customers (business_id, first_name, phone, created_at) select id, 'Erased', '+15555550152', now() - interval '1 day' from b returning id, business_id),
     y as (insert into public.customers (business_id, first_name, phone, created_at) select id, 'Other', '+15555550153', now() - interval '1 day' from b returning id),
     rt as (insert into public.crm_record_types (business_id, key, singular, plural, statuses, appointment_link)
            select id, 'vehicle', 'Vehicle', 'Vehicles', '["open", "closed"]'::jsonb, true from b returning business_id),
     r as (insert into public.crm_records (business_id, type_key, title, status, customer_id) select x.business_id, 'vehicle', 'Race record', 'open', x.id from x, rt returning id),
     -- X may approve for Y (a verified relationship), and X has a weekly plan with no visits yet
     rel as (insert into public.customer_relationships (business_id, customer_id, related_customer_id, kind, permissions, verified_at)
             select x.business_id, y.id, x.id, 'guardian', array['approve'], now() from x, y returning id),
     pl as (insert into public.recurring_plans (business_id, customer_id, title, service, duration_minutes, frequency, interval_count, weekday, start_at, starts_on, is_active)
            select x.business_id, x.id, 'Setup plan', 'setup', 60, 'weekly', 1, 1, '08:00', current_date + 1, true from x returning id)
select x.business_id || ' ' || x.id || ' ' || y.id || ' ' || u.id || ' ' || r.id from x cross join y cross join u cross join m cross join r cross join rel cross join pl;
SQL
}
as_owner() { echo "select set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated', 'aal', 'aal1')::text, true); set local role authenticated;"; }
erase_sql() { echo "$(as_owner "$3") select public.zella_erase_customer('$1', '$2'); reset role;"; }
# writer <kind> <biz> <x> <y> <rec>: one call as staff, in its own transaction
writer() {
  local w
  case $1 in
    relationship) w="select public.zella_relationship_save('$2', null, '$4', null, '$3', 'guardian', array['pickup'], null, null)";;
    charge)       w="select public.zella_create_charge('$2', 'invoice', 5000, 'Race', '$3')";;
    charge_rec)   w="select public.zella_create_charge('$2', 'invoice', 5000, 'Race', '$4', '$5')";;
    recurring)    w="select public.zella_recurring_save('$2', null, jsonb_build_object('title', 'Race plan', 'customer_id', '$3', 'frequency', 'weekly', 'interval_count', 1, 'weekday', 1, 'start_at', '08:00', 'duration_minutes', 60, 'starts_on', current_date + 7))";;
    consent_self) w="select public.zella_consent_record('$2', '$3', null, 'photo_media', 'granted', '$3')";;
    consent_rec)  w="select public.zella_consent_record('$2', null, '$5', 'photo_media', 'granted', '$3')";;
    consent_for)  w="select public.zella_consent_record('$2', '$4', null, 'photo_media', 'granted', '$3')";;
    generate)     w="select public.zella_recurring_generate('$2')";;
    recurring_rec) w="select public.zella_recurring_save('$2', null, jsonb_build_object('title', 'Race plan', 'customer_id', '$4', 'record_id', '$5', 'frequency', 'weekly', 'interval_count', 1, 'weekday', 1, 'start_at', '08:00', 'duration_minutes', 60, 'starts_on', current_date + 7))";;
  esac
  echo "begin; $(as_owner "$6") $w; commit;"
}
# what the writer left that names the erased customer or their record
links() { "${P[@]}" -c "select (select count(*) from public.customer_relationships where business_id = '$1' and related_customer_id = '$2' and revoked_at is null)
  + (select count(*) from public.customer_charges where business_id = '$1' and (customer_id = '$2' or record_id = '$3'))
  + (select count(*) from public.recurring_plans where business_id = '$1' and (customer_id = '$2' or record_id = '$3') and coalesce(service, '') <> 'setup')
  + (select count(*) from public.recurring_plans where business_id = '$1' and customer_id = '$2' and is_active)
  + (select count(*) from public.customer_consents where business_id = '$1' and (customer_id = '$2' or record_id = '$3' or given_by_customer_id = '$2'))
  + (select count(*) from public.appointments where business_id = '$1' and customer_id = '$2')"; }
race() {   # <A's statements, in one open transaction> <B's statements>; B's output goes to $BLOG
  : > "$ALOG"; : > "$BLOG"
  ( PGAPPNAME=$AAPP "${P[@]}" -c "begin" -c "select pg_advisory_xact_lock($DONE_KEY)" -c "$1" \
    -c "do \$\$ declare n integer := 0; begin
          loop
            perform pg_stat_clear_snapshot();   -- else this transaction keeps its first view of pg_locks and pg_stat_activity
            exit when exists (select 1 from pg_locks l join pg_stat_activity a on a.pid = l.pid
                               where a.datname = current_database() and a.application_name = '$BAPP' and not l.granted);
            n := n + 1; if n > 200 then raise exception 'RACE_TIMEOUT: session B never waited on a lock'; end if;
            perform pg_sleep(0.05); end loop; end \$\$" -c "commit" > "$ALOG" 2>&1; echo "a $?" >> "$ALOG" ) &
  local apid=$! n=0
  until [ "$("${P[@]}" -c "select count(*) from pg_stat_activity where datname = current_database() and application_name = '$AAPP' and wait_event = 'PgSleep'")" = 1 ]; do
    n=$((n + 1)); [ $n -gt 200 ] && { wait "$apid"; echo "A never held: $(cat "$ALOG")"; return 1; }
    kill -0 "$apid" 2> /dev/null || { wait "$apid"; echo "A ended early: $(cat "$ALOG")"; return 1; }
    "${P[@]}" -c "select pg_sleep(0.05)" > /dev/null; done
  # B: the writer may fail (that is the point); its last lock is taken in a separate call
  ( PGAPPNAME=$BAPP "${P[@]}" -c "$2" > "$BLOG" 2>&1; echo "b $?" >> "$BLOG"
    PGAPPNAME=$BAPP "${P[@]}" -c "select pg_advisory_lock($DONE_KEY)" -c "select pg_advisory_unlock($DONE_KEY)" > /dev/null 2>&1 ) &
  local bpid=$!
  wait "$apid"; wait "$bpid"
  grep -qx 'a 0' "$ALOG" || { echo "A failed: $(cat "$ALOG")"; return 1; }
}
out=""
for kind in relationship charge charge_rec recurring recurring_rec consent_self consent_rec consent_for generate; do
  read -r biz x y owner rec <<< "$(setup)"
  [ -n "$rec" ] || { out="$out $kind: setup failed;"; continue; }
  r=$(race "$(erase_sql "$biz" "$x" "$owner")" "$(writer $kind "$biz" "$x" "$y" "$rec" "$owner")") || out="$out $kind race: $r;"
  # the generator is not refused: it skips the erased customer's plan, which the erasure ended
  [ $kind = generate ] || grep -q CUSTOMER_ERASED "$BLOG" || out="$out $kind race: not refused with CUSTOMER_ERASED ($(grep -m1 -o 'ERROR.*\|b [0-9]' "$BLOG"));"
  [ "$(links "$biz" "$x" "$rec")" = 0 ] || out="$out $kind race: the erased customer was linked again;"
  e=$("${P[@]}" -c "$(writer $kind "$biz" "$x" "$y" "$rec" "$owner")" 2>&1)
  [ $kind = generate ] || [[ "$e" == *CUSTOMER_ERASED* || ( $kind = consent_for && "$e" == *NOT_AUTHORIZED_GIVER* ) ]] || out="$out $kind after: not refused with CUSTOMER_ERASED (${e:0:120});"
  [ "$(links "$biz" "$x" "$rec")" = 0 ] || out="$out $kind after: the erased customer was linked again;"
done
# another customer is still served: the writers still work for Y
read -r biz x y owner rec <<< "$(setup)"
e=$("${P[@]}" -c "begin; $(as_owner "$owner") select public.zella_create_charge('$biz', 'invoice', 5000, 'Race', '$y'); commit;" 2>&1) || out="$out a customer not erased was refused (${e:0:120});"
[ -z "$out" ] && echo RACE_OK || echo "RACE_FAIL$out"
