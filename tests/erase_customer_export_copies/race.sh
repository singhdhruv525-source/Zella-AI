#!/usr/bin/env bash
# Zella Voice: an export being made while a customer is erased never keeps the erased customer in a file it offers
# (D-139 follow-up 2, PRV-5; owner decision D-230: the export under way goes first). Usage: race.sh <db>, on a database
# built with the erasure files applied (isolated test server only, QA-1; called by run.sh after its guard).
#   copy:    session A copies a table of a running export (zella_export_rows) and holds its transaction open; session B
#            erases meanwhile. B waits for the copy; the export goes on (same claim), is marked, and when it finishes it
#            is ended.
#   finish:  session A finishes a running export (zella_export_finish, it becomes ready) and holds its transaction open;
#            session B erases meanwhile. The erasure waits for A, then ends the export it finds ready.
#   erasure: session A erases first and holds its transaction open; session B then makes a new export and copies the
#            customers table (CodeAnt on #692: the erasure's scan can't lock a job made after it). B's copy waits for
#            the erasure (the business's export copy lock), so it copies the customer already erased; the export
#            becomes ready with nothing of them.
# Synchronized on the locks themselves, never on timing: A holds its transaction open until B is seen waiting on a lock
# in pg_locks (the activity snapshot cleared before every look). A also holds a run-unique advisory lock that B takes
# last, so B is always seen waiting: on the race itself, or, when it did not wait for A at all, on that last lock (then
# the checks below fail). Each look is limited to this run's database and run-unique application names; if neither
# happens within 10 seconds, A stops with RACE_TIMEOUT and the test fails. Prints "RACE_OK" or "RACE_FAIL <detail>".
# Fake values (SEC-4).
set -uo pipefail
DB=$1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
RUN="$$_$RANDOM"; AAPP="zr_ex_race_a_$RUN"; BAPP="zr_ex_race_b_$RUN"
DONE_KEY="hashtextextended('zr_ex_race_done_$RUN', 0)"
ALOG=$(mktemp); BLOG=$(mktemp); trap 'rm -f "$ALOG" "$BLOG"' EXIT
setup() {   # a business, its owner, a customer and (unless "nojob") a running export: prints "biz cust owner job token"
  "${P[@]}" <<SQL
with i as (select id from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1),
     b as (insert into public.businesses (name, industry_id, is_active) select 'Export race test', id, true from i returning id),
     u as (insert into auth.users (id, email, email_confirmed_at) values (gen_random_uuid(), 'race-owner-' || gen_random_uuid() || '@example.com', now()) returning id),
     m as (insert into public.business_members (business_id, user_id, role, status) select b.id, u.id, 'owner', 'active' from b, u returning business_id),
     c as (insert into public.customers (business_id, first_name, phone, created_at) select id, 'RACESECRET', '+15555550150', now() - interval '1 day' from b returning id, business_id),
     j as (insert into public.business_export_jobs (requested_by, request_reason, business_id, business_name, status, attempts, claim_token, claimed_at, started_at, progress)
           select u.id, 'Race export', b.id, 'Export race test', 'running', 1, gen_random_uuid(), now(), now(), '{}'::jsonb from b, u where '${1:-}' <> 'nojob'
           returning id, claim_token),
     ids as (select gen_random_uuid() id, gen_random_uuid() claim_token)
select c.business_id || ' ' || c.id || ' ' || u.id || ' ' || coalesce(j.id, ids.id) || ' ' || coalesce(j.claim_token, ids.claim_token)
  from c cross join u cross join m cross join ids left join j on true;
SQL
}
erase_sql() { echo "select set_config('request.jwt.claims', json_build_object('sub', '$3', 'role', 'authenticated', 'aal', 'aal1')::text, true);
  set local role authenticated; select public.zella_erase_customer('$1', '$2'); reset role;"; }
# race <A's statements, run in one open transaction> <B's statements>: A runs, then waits for B to wait on a lock,
# then commits; B starts once A is waiting, and takes A's run lock last. B's output goes to $BLOG. Fails on a timeout.
race() {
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
status() { "${P[@]}" -c "select status from public.business_export_jobs where id = '$1'"; }
out=""
# copy: the erasure waits for the copy; the export goes on and ends when it finishes
read -r biz cust owner job token <<< "$(setup)"
r=$(race "set local role service_role; select public.zella_export_rows('$job', '$token', 'customers', null, 10) is not null; reset role;" \
         "begin; $(erase_sql "$biz" "$cust" "$owner") commit;") || out="$out copy: $r;"
[ "$("${P[@]}" -c "select status || ' ' || (claim_token = '$token') from public.business_export_jobs where id = '$job'")" = "running true" ] || out="$out copy: the export was stopped;"
"${P[@]}" -c "select public.zella_export_finish('$job', '$token', true, '$job/manifest.json', null)" > /dev/null
[ "$(status "$job")" = expired ] || out="$out copy: the finished export became ready;"
# finish: the erasure waits for the finish, then ends the export it finds ready
read -r biz cust owner job token <<< "$(setup)"
r=$(race "select public.zella_export_finish('$job', '$token', true, '$job/manifest.json', null);" \
         "begin; $(erase_sql "$biz" "$cust" "$owner") commit;") || out="$out finish: $r;"
[ "$(status "$job")" = expired ] || out="$out finish: an export finishing during the erasure stayed ready;"
# erasure first: a new export's copy waits for the erasure and copies the customer already erased
read -r biz cust owner job token <<< "$(setup nojob)"
r=$(race "$(erase_sql "$biz" "$cust" "$owner")" \
         "insert into public.business_export_jobs (id, requested_by, request_reason, business_id, business_name, status, attempts, claim_token, claimed_at, started_at, progress)
            values ('$job', '$owner', 'Race export', '$biz', 'Export race test', 'running', 1, '$token', now(), now(), '{}'::jsonb);
          set role service_role; select public.zella_export_rows('$job', '$token', 'customers', null, 10); reset role;") || out="$out erasure: $r;"
grep -q RACESECRET "$BLOG" && out="$out erasure: a copy made during the erasure read the erased customer;"
"${P[@]}" -c "select public.zella_export_finish('$job', '$token', true, '$job/manifest.json', null)" > /dev/null
st=$(status "$job")
grep -q RACESECRET "$BLOG" && [ "$st" = ready ] && out="$out erasure: the export holding the erased customer became ready;"
grep -q RACESECRET "$BLOG" || [ "$st" = ready ] || out="$out erasure: a clean export did not become ready ($st);"
[ -z "$out" ] && echo RACE_OK || echo "RACE_FAIL$out"
