#!/usr/bin/env bash
# Zella Voice: a workflow run that finishes late never writes an erased customer's details back (D-232, D-139 follow-up
# 3, PRV-5). Usage: race.sh <db>, on a database built with the erasure files applied (isolated test server only, QA-1;
# called by run.sh after its guard).
#   erasure first: session A erases and holds its transaction open; session B (the workflow) finishes the run with
#            steps that carry the customer's words. B waits for the erasure's lock on the run; the erasure has ended
#            the run (cancelled, customer_erased), so B's finish is ignored (false) and nothing is written back.
#   finish first: session A finishes the run and holds its transaction open; session B erases. B waits for A, then
#            redacts the steps and the provider references A wrote and clears the step it stopped at.
#   after:   a finish that arrives after the erasure committed is ignored too.
#   retry during: session A erases and holds its transaction open; session B sends the customer's failed event back to
#            run, each of the three ways (zella_retry_event, zella_admin_run_retry, zella_retry_dead_letter). B read
#            the event as it was before the erasure, waits for the erasure's lock, and is then refused: the event stays
#            as the erasure left it (review of 25 Dec 2026).
# Synchronized on the locks themselves, never on timing: A holds its transaction open until B is seen waiting on a lock
# in pg_locks (the activity snapshot cleared before every look). A also holds a run-unique advisory lock that B takes
# last, so B is always seen waiting: on the race itself, or, when it did not wait for A at all, on that last lock (then
# the checks below fail). Each look is limited to this run's database and run-unique application names; if neither
# happens within 10 seconds, A stops with RACE_TIMEOUT and the test fails. Prints "RACE_OK" or "RACE_FAIL <detail>".
# Fake values (SEC-4).
set -uo pipefail
DB=$1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
RUN="$$_$RANDOM"; AAPP="zr_uk_race_a_$RUN"; BAPP="zr_uk_race_b_$RUN"
DONE_KEY="hashtextextended('zr_uk_race_done_$RUN', 0)"
ALOG=$(mktemp); BLOG=$(mktemp); trap 'rm -f "$ALOG" "$BLOG"' EXIT
setup() {   # a business, its owner, a customer, an event being processed and its running workflow: "biz cust owner run"
  "${P[@]}" <<SQL
with i as (select id from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1),
     b as (insert into public.businesses (name, industry_id, is_active) select 'Workflow race test', id, true from i returning id),
     u as (insert into auth.users (id, email, email_confirmed_at) values (gen_random_uuid(), 'race-owner-' || gen_random_uuid() || '@example.com', now()) returning id),
     m as (insert into public.business_members (business_id, user_id, role, status) select b.id, u.id, 'owner', 'active' from b, u returning business_id),
     c as (insert into public.customers (business_id, first_name, phone, created_at) select id, 'Race', '+15555550151', now() - interval '1 day' from b returning id, business_id),
     e as (insert into public.automation_events (business_id, event_type, source, idempotency_key, payload, status, claimed_at)
           select c.business_id, 'sms.received', 'telnyx', 'race-evt-' || gen_random_uuid(), jsonb_build_object('customer_id', c.id, 'text', 'hello'), 'processing', now() from c
           returning id, business_id),
     w as (insert into public.workflow_executions (business_id, workflow_key, event_id, status) select e.business_id, 'sms_reply', e.id, 'running' from e returning id)
select c.business_id || ' ' || c.id || ' ' || u.id || ' ' || w.id from c cross join u cross join m cross join w;
SQL
}
erase_sql() { echo "select set_config('request.jwt.claims', json_build_object('sub', '$3', 'role', 'authenticated', 'aal', 'aal1')::text, true);
  set local role authenticated; select public.zella_erase_customer('$1', '$2'); reset role;"; }
finish_sql() { echo "select 'finish=' || public.zella_finish_execution('$1', true, 'reply RACESECRET', '[{\"step\": \"reply\", \"text\": \"RACESECRET reply\"}]'::jsonb, '{\"sms\": \"RACESECRET-ref\"}'::jsonb);"; }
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
  PGAPPNAME=$BAPP "${P[@]}" -c "$2" -c "select pg_advisory_lock($DONE_KEY)" -c "select pg_advisory_unlock($DONE_KEY)" > "$BLOG" 2>&1 &
  local bpid=$!
  wait "$apid"; wait "$bpid" || { echo "B failed: $(cat "$BLOG")"; return 1; }
  grep -qx 'a 0' "$ALOG" || { echo "A failed: $(cat "$ALOG")"; return 1; }
}
# the steps, the step it stopped at and the provider references are whatever the workflow wrote, so each can hold the
# customer's words (review of 25 Dec 2026: the erasure left the last two as a finish just before it wrote them): all
# three are checked in every order
leaked() { "${P[@]}" -c "select count(*) from public.workflow_executions where id = '$1' and (steps::text like '%RACESECRET%' or provider_refs::text like '%RACESECRET%' or current_step like '%RACESECRET%')"; }
out=""
# erasure first: the late finish waits for the erasure, then is ignored; nothing is written back
read -r biz cust owner run <<< "$(setup)"
r=$(race "$(erase_sql "$biz" "$cust" "$owner")" "$(finish_sql "$run")") || out="$out erasure first: $r;"
grep -qx 'finish=false' "$BLOG" || out="$out erasure first: the late finish was not ignored ($(grep finish= "$BLOG"));"
[ "$(leaked "$run")" = 0 ] || out="$out erasure first: the late finish wrote the erased customer's details back;"
[ "$("${P[@]}" -c "select status || ' ' || coalesce(error_category, '') from public.workflow_executions where id = '$run'")" = "cancelled customer_erased" ] \
  || out="$out erasure first: the run was not ended as cancelled for the erasure;"
# finish first: the erasure waits for the finish, then redacts what it wrote
read -r biz cust owner run <<< "$(setup)"
r=$(race "$(finish_sql "$run")" "begin; $(erase_sql "$biz" "$cust" "$owner") commit;") || out="$out finish first: $r;"
[ "$(leaked "$run")" = 0 ] || out="$out finish first: the erasure left the details a finish wrote just before it;"
# after: a finish arriving once the erasure committed is ignored
read -r biz cust owner run <<< "$(setup)"
"${P[@]}" -c "begin" -c "$(erase_sql "$biz" "$cust" "$owner")" -c "commit" > /dev/null || out="$out after: the erasure failed;"
[ "$("${P[@]}" -c "$(finish_sql "$run")")" = 'finish=false' ] && [ "$(leaked "$run")" = 0 ] || out="$out after: a finish after the erasure wrote details back;"
# retry during the erasure: a failed event with a clean failed run and an open dead letter; a Zella Voice admin (a, b)
# or the business's owner (c) sends it back while the erasure holds its locks
setup_failed() {   # "biz cust owner admin event run dead_letter"
  "${P[@]}" <<SQL
with i as (select id from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1),
     b as (insert into public.businesses (name, industry_id, is_active) select 'Retry race test', id, true from i returning id),
     u as (insert into auth.users (id, email, email_confirmed_at) values (gen_random_uuid(), 'race-owner-' || gen_random_uuid() || '@example.com', now()) returning id),
     a as (insert into auth.users (id, email, email_confirmed_at) values (gen_random_uuid(), 'race-admin-' || gen_random_uuid() || '@example.com', now()) returning id, email),
     ai as (insert into auth.identities (user_id, provider, email, identity_data) select a.id, 'email', a.email, jsonb_build_object('sub', a.id, 'email', a.email, 'email_verified', true) from a returning user_id),
     pa as (insert into public.platform_admins (user_id, role) select user_id, 'zella_owner' from ai returning user_id),
     m as (insert into public.business_members (business_id, user_id, role, status) select b.id, u.id, 'owner', 'active' from b, u returning business_id),
     c as (insert into public.customers (business_id, first_name, phone, created_at) select id, 'Race', '+15555550152', now() - interval '1 day' from b returning id, business_id),
     e as (insert into public.automation_events (business_id, event_type, source, idempotency_key, payload, status, attempts, error_category, processed_at)
           select c.business_id, 'sms.received', 'telnyx', 'race-retry-' || gen_random_uuid(), jsonb_build_object('customer_id', c.id, 'text', 'hello'), 'failed', 5, 'invalid_input', now() from c
           returning id, business_id),
     w as (insert into public.workflow_executions (business_id, workflow_key, event_id, status, steps, error_category, finished_at)
           select e.business_id, 'sms_reply', e.id, 'failed', '[{"step": "route", "status": "failed"}]'::jsonb, 'invalid_input', now() from e returning id),
     d as (insert into public.automation_dead_letters (business_id, source_table, source_id, event_id, reason, error_category)
           select e.business_id, 'automation_events', e.id, e.id, 'Failed', 'invalid_input' from e returning id)
select c.business_id || ' ' || c.id || ' ' || u.id || ' ' || pa.user_id || ' ' || e.id || ' ' || w.id || ' ' || d.id from c cross join u cross join m cross join pa cross join e cross join w cross join d;
SQL
}
retry_sql() {   # <person> <aal> <call>: the call as that person; its answer or its refusal is printed as retry=...
  echo "begin; select set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated', 'aal', '$2')::text, true); set local role authenticated;
  do \$r\$ declare v text; begin begin execute \$c\$select ($3)::text\$c\$ into v; exception when others then v := sqlerrm; end; raise notice 'retry=%', v; end \$r\$; commit;"; }
for way in a b c; do
  read -r biz cust owner admin ev run dl <<< "$(setup_failed)"
  case $way in
    a) call="public.zella_retry_event('$ev', 'Race test')"; who=$admin; aal=aal2; want='NOT_RETRYABLE' ;;
    b) call="public.zella_admin_run_retry('workflow', '$run', 'Race test')"; who=$admin; aal=aal2; want='NOT_RETRYABLE' ;;
    c) call="public.zella_retry_dead_letter('$dl')"; who=$owner; aal=aal1; want='ALREADY_RESOLVED' ;;
  esac
  r=$(race "$(erase_sql "$biz" "$cust" "$owner")" "$(retry_sql "$who" "$aal" "$call")") || out="$out retry during ($way): $r;"
  got=$(grep -o 'retry=.*' "$BLOG" | head -1)
  [[ "$got" == "retry=$want"* ]] || out="$out retry during ($way): the retry was not refused ($got);"
  st=$("${P[@]}" -c "select status || ' ' || coalesce(error_category, '') || ' ' || attempts from public.automation_events where id = '$ev'")
  [ "$st" = "rejected customer_erased 5" ] || out="$out retry during ($way): the event is '$st', not as the erasure left it;"
done
[ -z "$out" ] && echo RACE_OK || echo "RACE_FAIL$out"
