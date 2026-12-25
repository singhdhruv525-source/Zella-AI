#!/usr/bin/env bash
# Zella Voice: a voice-path writer that meets an erasure never deadlocks with it (D-232; found by review on #690, the
# reviewer's probe scratchpad/ec/dl_race.sh). Usage: deadlock_race.sh <db> <status|ustatus|ureport|cbresult|cbattempt>, on a database
# built with sql/zella_erase_customer_call_metadata.sql applied (isolated test server only, QA-1; called by run.sh
# after its guard). Fake values only (SEC-4).
# The erasure (session E) locks the customer row before its first write, then writes the customer's rows (texts,
# calls, callbacks). A trigger this test adds holds E at its first write (the customer's text message), after it holds
# the customer. Session R then runs the real writer:
#   status      zella_record_call_status: the call ends with an error, so zella_call_integrity_trg makes a callback
#               (which needs the customer);
#   ustatus     the same status event, for a call not linked to anyone yet from the customer's number (CodeAnt on #690);
#   ureport     the end-of-call report asking for a callback, for that unlinked call;
#   cbresult    zella_record_call_result for the customer's callback at its last attempt, with the fallback text on
#               (zella_record_callback_attempt adds a follow-up text for the customer);
#   cbattempt   zella_record_callback_attempt itself, the same way.
# E goes on once R is seen waiting on a lock in pg_locks (the activity snapshot cleared before every look), or once R
# has finished. Taken the old way round, R holds the call or the callback and waits for the customer while E waits for
# that row: a deadlock, and PostgreSQL ends one of them. Fixed, R takes the customer first, so it just waits for E.
# Both must succeed, R must have waited, the customer must be erased, and nothing for them may be written after it
# (no callback, no follow-up, no attempt). Synchronized on the locks, never on timing; run-unique names; 15 second
# limits. Prints "DL_RACE_OK" or "DL_RACE_FAIL <why>".
set -uo pipefail
DB=$1; CASE=$2
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
EAPP="zr_dl_e_$$_$RANDOM"; RAPP="zr_dl_r_$$_$RANDOM"; EXT="zr-dl-$$-$RANDOM"; TRG="zr_dl_hold_$$_$RANDOM"
ELOG=$(mktemp); RLOG=$(mktemp)
cleanup() { "${P[@]}" -c "drop trigger if exists $TRG on public.sms_messages" -c "drop function if exists public.$TRG()" > /dev/null 2>&1; rm -f "$ELOG" "$RLOG"; }
trap cleanup EXIT
ids=$("${P[@]}" <<SQL
with i as (select id from public.industries where launch_state = 'launched' order by slug limit 1),
     b as (insert into public.businesses (name, industry_id, is_active) select 'Deadlock race test', id, true from i returning id),
     u as (insert into auth.users (id, email, email_confirmed_at) values (gen_random_uuid(), 'dl-race-' || gen_random_uuid() || '@example.com', now()) returning id),
     m as (insert into public.business_members (business_id, user_id, role, status) select b.id, u.id, 'owner', 'active' from b, u returning business_id),
     c as (insert into public.customers (business_id, first_name, phone) select id, 'DLSECRET', '+15555550179' from b returning id, business_id),
     s as (insert into public.sms_messages (business_id, customer_id, direction, status, from_number, to_number, message_body)
           select business_id, id, 'inbound', 'received', '+15555550179', '+15555550100', 'DLSECRET text' from c returning id),
     k as (insert into public.calls (business_id, customer_id, direction, status, from_number, started_at, ai_handled, external_call_id, metadata)
           select c.business_id, c.id, 'inbound', 'answered', '+15555550179', now() - interval '1 minute', true, '$EXT',
                  jsonb_build_object('provider_status_rank', 3) from c returning id),
     cb as (insert into public.callbacks (business_id, customer_id, call_id, reason, status, contact_number, summary, auto_call, due_at, attempts, max_attempts)
           select c.business_id, c.id, k.id, 'missed_call', 'in_progress', '+15555550179', 'DLSECRET', true, now(), 3, 3 from c, k returning id),
     au as (insert into public.automations (business_id, name, trigger_type, status, trigger_config)
           select c.business_id, 'DL fallback', 'missed_call_follow_up', 'active', '{"fallback_sms": true}'::jsonb from c returning id)
select c.business_id || ' ' || c.id || ' ' || u.id || ' ' || k.id || ' ' || cb.id from c, u, m, s, k, cb, au;
SQL
)
read -r biz cust owner call cb <<< "$ids"
[ -n "${cb:-}" ] || { echo "DL_RACE_FAIL setup"; exit 1; }
case $CASE in status|ustatus|ureport) "${P[@]}" -c "delete from public.callbacks where id = '$cb'" > /dev/null ;; esac
case $CASE in ustatus|ureport) "${P[@]}" -c "update public.calls set customer_id = null where id = '$call'" > /dev/null ;; esac
case $CASE in
  status|ustatus) ACT="select public.zella_record_call_status('$EXT', 'ended', '+15555550199', null, '+15555550179', 'inbound', now(), 'pipeline-error-openai-llm-failed')" ;;
  ureport)   ACT="select public.zella_record_inbound_call('$EXT', '+15555550199', null, '+15555550179', now() - interval '1 minute', now(), 60, 'customer-ended-call', 'DLSECRET summary', null, 'DLSECRET transcript', true)" ;;
  cbresult)  ACT="select public.zella_record_call_result('callback', '$cb', 'no_answer', 'prov-$EXT', 'DLSECRET note')" ;;
  cbattempt) ACT="select public.zella_record_callback_attempt('$cb', 'no_answer', 'prov-$EXT', null, 'DLSECRET note')" ;;
  *) echo "DL_RACE_FAIL unknown case $CASE"; exit 1 ;;
esac
# the hold: E, at its first write (the customer's text), after it holds the customer row
"${P[@]}" > /dev/null <<SQL || { echo "DL_RACE_FAIL hold trigger"; exit 1; }
create function public.$TRG() returns trigger language plpgsql as \$f\$
declare n integer := 0;
begin
  if new.business_id = '$biz' and current_setting('application_name') = '$EAPP' then
    loop
      perform pg_stat_clear_snapshot();
      if exists (select 1 from pg_locks l join pg_stat_activity a on a.pid = l.pid
                  where a.datname = current_database() and a.application_name = '$RAPP' and not l.granted) then
        raise notice 'R_WAITED'; exit;
      end if;
      exit when exists (select 1 from pg_stat_activity a where a.datname = current_database() and a.application_name = '${RAPP}_done');
      n := n + 1; if n > 300 then raise exception 'DL_RACE_TIMEOUT: the writer neither waited nor finished'; end if;
      perform pg_sleep(0.05);
    end loop;
  end if;
  return new;
end \$f\$;
create trigger $TRG before update on public.sms_messages for each row execute function public.$TRG();
SQL
( PGAPPNAME=$EAPP "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '$owner', 'role', 'authenticated', 'aal', 'aal1')::text, true);
    set local role authenticated; select public.zella_erase_customer('$biz', '$cust'); commit;" > "$ELOG" 2>&1; echo "e $?" >> "$ELOG" ) &
epid=$!
n=0; until [ "$("${P[@]}" -c "select count(*) from pg_stat_activity where datname = current_database() and application_name = '$EAPP' and wait_event = 'PgSleep'")" = 1 ]; do
  n=$((n + 1)); [ $n -gt 300 ] && { wait "$epid"; echo "DL_RACE_FAIL the erasure was never held: $(cat "$ELOG")"; exit 1; }
  kill -0 "$epid" 2> /dev/null || { wait "$epid"; echo "DL_RACE_FAIL the erasure ended early: $(cat "$ELOG")"; exit 1; }
  "${P[@]}" -c "select pg_sleep(0.05)" > /dev/null; done
PGAPPNAME=$RAPP "${P[@]}" -c "$ACT" > "$RLOG" 2>&1; rrc=$?
PGAPPNAME=${RAPP}_done "${P[@]}" -c "select pg_sleep(1)" > /dev/null &
wait "$epid"
wait
erased=$("${P[@]}" -c "select count(*) from public.audit_logs where entity_type = 'customer' and action = 'customer_erased' and entity_id = '$cust'")
late=$("${P[@]}" -c "select (select count(*) from public.callbacks where business_id = '$biz' and status not in ('cancelled', 'completed'))
                         + (select count(*) from public.followup_tasks where business_id = '$biz' and status <> 'cancelled')
                         + (select count(*) from public.calls where business_id = '$biz' and (from_number is not null or to_jsonb(calls)::text ~ 'DLSECRET'))
                         + (select count(*) from public.callback_attempts where business_id = '$biz')")
if grep -qi deadlock "$ELOG" "$RLOG"; then echo "DL_RACE_FAIL deadlock: E: $(grep -m1 ERROR "$ELOG") R: $(grep -m1 ERROR "$RLOG")"
elif ! grep -qx 'e 0' "$ELOG" || [ "$erased" != 1 ]; then echo "DL_RACE_FAIL the erasure: $(grep -m1 ERROR "$ELOG")"
elif [ "$rrc" != 0 ]; then echo "DL_RACE_FAIL the writer: $(grep -m1 ERROR "$RLOG")"
elif [ "$late" != 0 ]; then echo "DL_RACE_FAIL $late row(s) written for the erased customer after the erasure"
elif ! grep -q R_WAITED "$ELOG"; then echo "DL_RACE_FAIL the writer never waited for the held erasure (not synchronized on the locks)"
else echo DL_RACE_OK; fi
