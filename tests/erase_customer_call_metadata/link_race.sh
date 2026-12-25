#!/usr/bin/env bash
# Zella Voice: a provider report, lead form or callback request that matches a customer by phone while their erasure
# runs brings nothing about them back (D-232: late details for an erased customer are thrown away; found by review on
# #690). Usage: link_race.sh <db> <call|call_new|status|status_new|lead|callback>, on a database built with sql/zella_erase_customer_call_metadata.sql
# applied (isolated test server only, QA-1; called by run.sh after its guard). Fake values only (SEC-4).
# The erasure goes first: session E, the owner, erases the customer and keeps its transaction open. Session B then sends
# what arrives for the customer's number:
#   call        the end-of-call report (zella_record_inbound_call) for a call not yet linked to anyone, from the customer's
#               number, asking for a callback; call_new: the same for a call not recorded yet
#   status      a status event (zella_record_call_status) that the unlinked call ended with an error, which makes a
#               callback; status_new: the first event of a call not recorded yet (CodeAnt on #690)
#             Each must be thrown away ('ignored'): the one call row is unlinked, marked and holds no number and no words, with
#             no last contact on the customer, no callback and no new lead or customer; and the call's next event (ended
#             with an error, once the erasure is done) is thrown away too.
#   lead      a lead form (zella_capture_lead) with the number and a note. It must be refused (CUSTOMER_ERASED) and the
#             note must not reach the erased customer's row.
#   callback  a callback request staff enter (zella_create_callback) for the number (only a trusted number is matched to
#             a customer, D-128). It must be refused (CUSTOMER_ERASED), and no
#             callback may be kept.
# B matches the customer by phone before E commits, then waits for E (the customer row, which E holds FOR UPDATE). E
# commits once B is seen waiting on a lock in pg_locks (the activity snapshot cleared before every look), or once B has
# finished; B must have waited. Synchronized on the locks, never on timing; run-unique application names; 10 second
# limits. Prints "LINK_RACE_OK" or "LINK_RACE_FAIL <why>".
set -uo pipefail
DB=$1; MODE=$2
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
EAPP="zr_cm_link_e_$$_$RANDOM"; BAPP="zr_cm_link_b_$$_$RANDOM"; EXT="zr-cm-link-$$-$RANDOM"
PHONE="+1555555$(printf '%04d' $((RANDOM % 10000)))"; LINE="+1555554$(printf '%04d' $((RANDOM % 10000)))"
ELOG=$(mktemp); BLOG=$(mktemp); trap 'rm -f "$ELOG" "$BLOG"' EXIT
ids=$("${P[@]}" <<SQL
with i as (select id from public.industries where launch_state = 'launched' order by slug limit 1),
     b as (insert into public.businesses (name, industry_id, is_active) select 'Call link race test', id, true from i returning id),
     u as (insert into auth.users (id, email, email_confirmed_at) values (gen_random_uuid(), 'cm-link-' || gen_random_uuid() || '@example.com', now()) returning id),
     m as (insert into public.business_members (business_id, user_id, role, status) select b.id, u.id, 'owner', 'active' from b, u returning business_id),
     c as (insert into public.customers (business_id, first_name, phone) select id, 'LINKSECRET', '$PHONE' from b returning id, business_id),
     k as (insert into public.calls (business_id, direction, status, from_number, started_at, answered_at, ai_handled, external_call_id, metadata)
           select c.business_id, 'inbound', 'answered', '$PHONE', now() - interval '5 minutes', now() - interval '5 minutes', true, '$EXT',
                  jsonb_build_object('awaiting_report', 'true') from c returning id)
select c.business_id || ' ' || c.id || ' ' || u.id || ' ' || k.id from c, u, m, k;
SQL
)
read -r biz cust owner call <<< "$ids"
[ -n "${call:-}" ] || { echo "LINK_RACE_FAIL setup"; exit 1; }
"${P[@]}" -c "insert into public.business_phone_numbers (business_id, e164) values ('$biz', '$LINE')" > /dev/null || { echo "LINK_RACE_FAIL setup (number)"; exit 1; }
case "$MODE" in *_new) "${P[@]}" -c "delete from public.calls where id = '$call'" > /dev/null ;; esac
case "$MODE" in
  status) BSQL="select public.zella_record_call_status('$EXT', 'ended', '$LINE', null, '$PHONE', 'inbound', now(), 'pipeline-error-provider-failed')" ;;
  status_new) BSQL="select public.zella_record_call_status('$EXT', 'ringing', '$LINE', null, '$PHONE', 'inbound', now(), null)" ;;
  call|call_new) BSQL="select public.zella_record_inbound_call('$EXT', '$LINE', null, '$PHONE', now() - interval '5 minutes', now(), 300,
          'customer-ended-call', 'LINKSECRET summary', 'https://example.com/LINKSECRET.mp3', 'LINKSECRET transcript', true)" ;;
  lead) BSQL="select public.zella_capture_lead('$biz', 'LINKSECRET', 'Lead', '$PHONE', null, 'website', 'LINKSECRET lead note')" ;;
  callback) BSQL="select public.zella_create_callback('$biz', '$PHONE', 'requested', 'normal', 'LINKSECRET callback summary', p_created_by => 'staff')" ;;
  *) echo "LINK_RACE_FAIL unknown mode $MODE"; exit 1 ;;
esac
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
            n := n + 1; if n > 200 then raise exception 'LINK_RACE_TIMEOUT: B neither waited nor finished'; end if;
            perform pg_sleep(0.05); end loop; end \$\$" -c "commit" > "$ELOG" 2>&1; echo "e $?" >> "$ELOG" ) &
epid=$!
# B starts only once E holds its erasure open (E is in its loop)
n=0; until [ "$("${P[@]}" -c "select count(*) from pg_stat_activity where datname = current_database() and application_name = '$EAPP' and wait_event = 'PgSleep'")" = 1 ]; do
  n=$((n + 1)); [ $n -gt 200 ] && { wait "$epid"; echo "LINK_RACE_FAIL the erasure never held: $(cat "$ELOG")"; exit 1; }
  kill -0 "$epid" 2> /dev/null || { wait "$epid"; echo "LINK_RACE_FAIL the erasure ended early: $(cat "$ELOG")"; exit 1; }
  "${P[@]}" -c "select pg_sleep(0.05)" > /dev/null; done
got=$(PGAPPNAME=$BAPP "${P[@]}" -c "$BSQL" 2> "$BLOG"); brc=$?
PGAPPNAME=${BAPP}_done "${P[@]}" -c "select pg_sleep(1)" > /dev/null &
wait "$epid"
wait
grep -qx 'e 0' "$ELOG" || { echo "LINK_RACE_FAIL the erasure: $(grep -m1 ERROR "$ELOG")"; exit 1; }
grep -q B_WAITED "$ELOG" || { echo "LINK_RACE_FAIL $MODE never waited for the open erasure (not synchronized on the locks)"; exit 1; }
cust_row=$("${P[@]}" -c "select coalesce(notes, '') || '|' || coalesce(last_contacted_at::text, '') || '|' || first_name from public.customers where id = '$cust'")
others=$("${P[@]}" -c "select count(*) from public.customers where business_id = '$biz' and id <> '$cust'")
cbs=$("${P[@]}" -c "select count(*) from public.callbacks where business_id = '$biz'")
[ "$cust_row" = "||Deleted" ] || { echo "LINK_RACE_FAIL the erased customer's row took a late detail: $cust_row"; exit 1; }
case "$MODE" in
  call|call_new|status|status_new)
    # the call's next event, after the erasure
    late=$("${P[@]}" -c "select public.zella_record_call_status('$EXT', 'ended', '$LINE', null, '$PHONE', 'inbound', now(), 'pipeline-error-provider-failed')" 2>&1)
    row=$("${P[@]}" -c "select count(*) || ' ' || count(*) filter (where customer_id is null and from_number is null and to_number is null and metadata ->> 'erased' = 'true'
                                                               and to_jsonb(k)::text !~ 'LINKSECRET|${PHONE#+1}') from public.calls k where business_id = '$biz'")
    cbs=$("${P[@]}" -c "select count(*) from public.callbacks where business_id = '$biz'")
    if [ "$brc" != 0 ] || [ "$got" != ignored ]; then echo "LINK_RACE_FAIL the event was not thrown away: $got $(head -1 "$BLOG")"
    elif [ "$late" != ignored ]; then echo "LINK_RACE_FAIL the call's next event was not thrown away: $late"
    elif [ "$row" != "1 1" ]; then echo "LINK_RACE_FAIL the call is linked, not marked or keeps the customer's details ($row)"
    elif [ "$cbs" != 0 ] || [ "$others" != 0 ]; then echo "LINK_RACE_FAIL a callback ($cbs) or a new customer ($others) was made for the erased customer's number"
    else echo LINK_RACE_OK; fi ;;
  lead|callback)
    if [ "$brc" = 0 ]; then echo "LINK_RACE_FAIL the $MODE was taken for the erased customer: $got"
    elif ! grep -q CUSTOMER_ERASED "$BLOG"; then echo "LINK_RACE_FAIL the $MODE failed, but not with CUSTOMER_ERASED: $(head -1 "$BLOG")"
    elif [ "$cbs" != 0 ] || [ "$others" != 0 ]; then echo "LINK_RACE_FAIL a callback ($cbs) or a new customer ($others) was kept"
    else echo LINK_RACE_OK; fi ;;
esac
