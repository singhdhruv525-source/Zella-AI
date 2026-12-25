#!/usr/bin/env bash
# Zella Voice: an end-of-call report that arrives while the customer's erasure runs is thrown away (D-232, PRV-5).
# Usage: late_race.sh <db> [404 | 500 | not_ended | ended], on a database already built with sql/zella_erase_customer_call_metadata.sql applied
# (isolated test server only, QA-1; called by run.sh after its guard). Session A erases the customer and keeps its
# transaction open; session B delivers the call's end-of-call report meanwhile. B reads the call under its row lock, so
# it waits for A's commit, then finds the call marked erased and writes nothing. With a second argument, B is instead
# reconciliation (zella_reconcile_call), whose worker read the call before the erasure and now has that answer from the
# provider: gone, an error, not ended yet, or the ended call. It writes nothing either (CodeAnt on #690). Prints "RACE_OK" or "RACE_FAIL <why>".
# Synchronized on the locks themselves, never on timing: A holds its erasure open until B is seen waiting on a lock in
# pg_locks (the activity snapshot cleared before every look); B starts only once A is in that loop. Each look is limited to this run's database and run-unique application
# names. If neither happens within 10 seconds, A stops with RACE_TIMEOUT and the test fails. Fake values (SEC-4).
set -uo pipefail
DB=$1; KIND=${2:-report}
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
AAPP="zr_late_race_a_$$_$RANDOM"; BAPP="zr_late_race_b_$$_$RANDOM"; EXT="late-race-$$-$RANDOM"
ALOG=$(mktemp); BLOG=$(mktemp); trap 'rm -f "$ALOG" "$BLOG"' EXIT
ids=$("${P[@]}" <<SQL
with i as (select id from public.industries where launch_state = 'launched' order by slug limit 1),
     b as (insert into public.businesses (name, industry_id, is_active) select 'Late race test', id, true from i returning id),
     u as (insert into auth.users (id, email, email_confirmed_at) values (gen_random_uuid(), 'late-race-' || gen_random_uuid() || '@example.com', now()) returning id),
     m as (insert into public.business_members (business_id, user_id, role, status) select b.id, u.id, 'owner', 'active' from b, u returning business_id),
     c as (insert into public.customers (business_id, first_name, phone) select id, 'RACESECRET', '+15555550160' from b returning id, business_id),
     k as (insert into public.calls (business_id, customer_id, direction, status, from_number, started_at, answered_at, ai_handled, external_call_id, metadata)
           select c.business_id, c.id, 'inbound', 'answered', '+15555550160', now() - interval '5 minutes', now() - interval '5 minutes', true, '$EXT',
                  jsonb_build_object('awaiting_report', 'true', 'provider_status_rank', 3) from c returning id)
select c.business_id || ' ' || c.id || ' ' || u.id || ' ' || k.id from c, u, m, k;
SQL
)
read -r biz cust owner call <<< "$ids"
[ -n "${call:-}" ] || { echo "RACE_FAIL setup"; exit 1; }
# A: erase, then keep the transaction open until B waits on a lock or B has finished
( PGAPPNAME=$AAPP "${P[@]}" -c "begin" \
  -c "select set_config('request.jwt.claims', json_build_object('sub', '$owner', 'role', 'authenticated', 'aal', 'aal1')::text, true)" \
  -c "set local role authenticated" -c "select public.zella_erase_customer('$biz', '$cust')" -c "reset role" \
  -c "do \$\$ declare n integer := 0; begin
        loop
          perform pg_stat_clear_snapshot();   -- else this transaction keeps its first view of pg_locks and pg_stat_activity
          exit when exists (select 1 from pg_locks l join pg_stat_activity a on a.pid = l.pid
                             where a.datname = current_database() and a.application_name = '$BAPP' and not l.granted);
          n := n + 1; if n > 200 then raise exception 'RACE_TIMEOUT: the report never waited for the erasure'; end if;
          perform pg_sleep(0.05); end loop; end \$\$" -c "commit" > "$ALOG" 2>&1; echo "a $?" >> "$ALOG" ) &
apid=$!
n=0; until [ "$("${P[@]}" -c "select count(*) from pg_stat_activity where datname = current_database() and application_name = '$AAPP' and wait_event = 'PgSleep'")" = 1 ]; do
  n=$((n + 1)); [ $n -gt 200 ] && { wait "$apid"; echo "RACE_FAIL the erasure never held: $(cat "$ALOG")"; exit 1; }
  kill -0 "$apid" 2> /dev/null || { wait "$apid"; echo "RACE_FAIL the erasure ended early: $(cat "$ALOG")"; exit 1; }
  "${P[@]}" -c "select pg_sleep(0.05)" > /dev/null; done
# B: the provider's end-of-call report, with the caller's words and a call back request
case $KIND in
  404) Q="select public.zella_reconcile_call('$EXT', 404, null)" ;;
  500) Q="select public.zella_reconcile_call('$EXT', 500, null)" ;;
  not_ended) Q="select public.zella_reconcile_call('$EXT', 200, jsonb_build_object('id', '$EXT', 'status', 'in-progress'))" ;;
  ended) Q="select public.zella_reconcile_call('$EXT', 200, jsonb_build_object('id', '$EXT', 'status', 'ended', 'endedReason', 'customer-ended-call', 'startedAt', now() - interval '5 minutes', 'endedAt', now(), 'cost', 0.5,
    'customer', jsonb_build_object('number', '+15555550160'), 'summary', 'RACESECRET summary', 'transcript', 'RACESECRET transcript'))" ;;
  report) Q="select public.zella_record_inbound_call('$EXT', '+15555550199', null, '+15555550160', now() - interval '5 minutes', now(), 300,
  'customer-ended-call', 'RACESECRET summary', 'https://example.com/RACESECRET.mp3', 'RACESECRET transcript', true)" ;;
  *) echo "RACE_FAIL unknown kind $KIND"; exit 1 ;;
esac
PGAPPNAME=$BAPP "${P[@]}" -c "$Q" > "$BLOG" 2>&1 &
bpid=$!
wait "$apid"; wait "$bpid"
grep -qx 'a 0' "$ALOG" || { echo "RACE_FAIL the erasure: $(cat "$ALOG")"; exit 1; }
row=$("${P[@]}" -c "select coalesce(transcript, '') || ' | ' || coalesce(summary, '') || ' | ' || coalesce(from_number, '') || ' | ' || coalesce(recording_url, '') from public.calls where id = '$call'")
cbs=$("${P[@]}" -c "select count(*) from public.callbacks where business_id = '$biz' and (summary ~ 'RACESECRET' or contact_number ~ '5555550160')")
if [ "$KIND" != report ]; then   # the call's metadata is exactly what the erasure left, and the answer is 'ignored'
  meta=$("${P[@]}" -c "select (metadata = jsonb_build_object('awaiting_report', 'true', 'provider_status_rank', 3, 'reconcile_attempts', 6, 'reconcile_status', 'erased', 'erased', true))::text || ' ' || metadata::text from public.calls where id = '$call'")
  [[ "$meta" == true* && "$(cat "$BLOG")" == ignored ]] || { echo "RACE_FAIL $KIND: ${meta#* }; reconciliation answered: $(cat "$BLOG")"; exit 1; }
fi
[[ -n "$row" && "$row" != *RACESECRET* && "$row" != *5555550160* && "$cbs" = 0 ]] && echo RACE_OK || echo "RACE_FAIL $row; callbacks $cbs; report: $(cat "$BLOG")"
