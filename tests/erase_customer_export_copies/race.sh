#!/usr/bin/env bash
# Zella Voice: an export being made while a customer is erased finishes, and is ended instead of becoming ready, in
# both orders (D-139 follow-up 2, PRV-5; owner decision D-230: the export under way goes first). Usage: race.sh <db>, on a
# database built with the erasure files applied (isolated test server only, QA-1; called by run.sh after its guard).
#   copy:   session A copies a table of a running export (zella_export_rows) and holds its transaction open; session B
#           erases meanwhile. The export goes on (same claim), is marked, and when it finishes it is ended.
#   finish: session A finishes a running export (zella_export_finish, it becomes ready) and holds its transaction open;
#           session B erases meanwhile. The erasure waits for A, then ends the export it finds ready.
# Prints "RACE_OK" or "RACE_FAIL <detail>". Fake values (SEC-4).
set -uo pipefail
DB=$1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
setup() {   # a business, its owner, a customer and a running export: prints "biz cust owner job token"
  "${P[@]}" <<'SQL'
with i as (select id from public.industries limit 1),
     b as (insert into public.businesses (name, industry_id, is_active) select 'Export race test', id, true from i returning id),
     u as (insert into auth.users (id, email, email_confirmed_at) values (gen_random_uuid(), 'race-owner-' || gen_random_uuid() || '@example.com', now()) returning id),
     m as (insert into public.business_members (business_id, user_id, role, status) select b.id, u.id, 'owner', 'active' from b, u returning business_id),
     c as (insert into public.customers (business_id, first_name, phone, created_at) select id, 'RACESECRET', '+15555550150', now() - interval '1 day' from b returning id, business_id),
     j as (insert into public.business_export_jobs (requested_by, request_reason, business_id, business_name, status, attempts, claim_token, claimed_at, started_at, progress)
           select u.id, 'Race export', b.id, 'Export race test', 'running', 1, gen_random_uuid(), now(), now(), '{}'::jsonb from b, u returning id, claim_token)
select c.business_id || ' ' || c.id || ' ' || u.id || ' ' || j.id || ' ' || j.claim_token from c, u, m, j;
SQL
}
erase() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '$3', 'role', 'authenticated', 'aal', 'aal1')::text, true);
  set local role authenticated; select public.zella_erase_customer('$1', '$2'); commit;" > /dev/null; }
out=""
# copy: the export goes on and ends when it finishes
read -r biz cust owner job token <<< "$(setup)"
"${P[@]}" -c "begin; set local role service_role; select public.zella_export_rows('$job', '$token', 'customers', null, 10) is not null; select pg_sleep(3); commit;" > /dev/null 2>&1 &
apid=$!; sleep 1
erase "$biz" "$cust" "$owner" || out="$out copy: erasure failed;"
wait "$apid"
[ "$("${P[@]}" -c "select status || ' ' || (claim_token = '$token') from public.business_export_jobs where id = '$job'")" = "running true" ] || out="$out copy: the export was stopped;"
"${P[@]}" -c "select public.zella_export_finish('$job', '$token', true, '$job/manifest.json', null)" > /dev/null
[ "$("${P[@]}" -c "select status from public.business_export_jobs where id = '$job'")" = expired ] || out="$out copy: the finished export became ready;"
# finish: the erasure waits for the finish, then ends the export it finds ready
read -r biz cust owner job token <<< "$(setup)"
"${P[@]}" -c "begin; select public.zella_export_finish('$job', '$token', true, '$job/manifest.json', null); select pg_sleep(3); commit;" > /dev/null 2>&1 &
apid=$!; sleep 1
erase "$biz" "$cust" "$owner" || out="$out finish: erasure failed;"
wait "$apid"
[ "$("${P[@]}" -c "select status from public.business_export_jobs where id = '$job'")" = expired ] || out="$out finish: an export finishing during the erasure stayed ready;"
[ -z "$out" ] && echo RACE_OK || echo "RACE_FAIL$out"
