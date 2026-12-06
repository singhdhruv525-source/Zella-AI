#!/usr/bin/env bash
# Zella Voice: a page of an export being copied while the customer is erased never leaves the customer's old data in
# the export (D-139 follow-up 2, PRV-5). Usage: race.sh <db>, on a database built with the erasure files applied
# (isolated test server only, QA-1; called by run.sh after its guard). Session A, the export worker, copies the
# customers table of a running export (zella_export_rows, which snapshots the table) and holds its transaction open;
# session B erases a customer meanwhile. zella_export_rows locks its job row, so the erasure waits for A, then drops
# the copies A made and restarts the export. Prints "RACE_OK" or "RACE_FAIL <detail>". Fake values (SEC-4).
set -uo pipefail
DB=$1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
ids=$("${P[@]}" <<'SQL'
with i as (select id from public.industries limit 1),
     b as (insert into public.businesses (name, industry_id, is_active) select 'Export race test', id, true from i returning id),
     u as (insert into auth.users (id, email, email_confirmed_at) values (gen_random_uuid(), 'race-owner-' || gen_random_uuid() || '@example.com', now()) returning id),
     m as (insert into public.business_members (business_id, user_id, role, status) select b.id, u.id, 'owner', 'active' from b, u returning business_id),
     c as (insert into public.customers (business_id, first_name, phone, created_at) select id, 'RACESECRET', '+15555550150', now() - interval '1 day' from b returning id, business_id),
     j as (insert into public.business_export_jobs (requested_by, request_reason, business_id, business_name, status, attempts, claim_token, claimed_at, started_at, progress)
           select u.id, 'Race export', b.id, 'Export race test', 'running', 1, gen_random_uuid(), now(), now(), '{}'::jsonb from b, u returning id, claim_token)
select c.business_id || ' ' || c.id || ' ' || u.id || ' ' || j.id || ' ' || j.claim_token from c, u, m, j;
SQL
)
read -r biz cust owner job token <<< "$ids"
[ -n "${token:-}" ] || { echo "RACE_FAIL setup"; exit 1; }
# A: the worker copies the customers table and holds its transaction open for 3 seconds
"${P[@]}" -c "begin; set local role service_role; select public.zella_export_rows('$job', '$token', 'customers', null, 10) is not null; select pg_sleep(3); commit;" > /dev/null 2>&1 &
apid=$!
sleep 1
# B: the owner erases the customer while A is still open
"${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '$owner', 'role', 'authenticated', 'aal', 'aal1')::text, true);
  set local role authenticated; select public.zella_erase_customer('$biz', '$cust'); commit;" > /dev/null || { echo "RACE_FAIL erasure"; wait "$apid"; exit 1; }
wait "$apid"
left=$("${P[@]}" -c "select count(*) from public.business_export_rows where job_id = '$job' and r::text like '%RACESECRET%'")
state=$("${P[@]}" -c "select status || ' ' || (claim_token is null) from public.business_export_jobs where id = '$job'")
[[ "$left" = 0 && "$state" = "approved true" ]] && echo RACE_OK || echo "RACE_FAIL copies with the old data: $left, job: $state"
