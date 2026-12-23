#!/usr/bin/env bash
# Zella Voice: an erasure that runs while the rollback of sql/zella_erase_customer_export_copies.sql is under way never
# leaves an export marked (export.erasure_pending) with no trigger to end it (CodeAnt Major on #692, 9 Dec 2026).
# Usage: rollback_race.sh <db> <rollback file>, on a database built with the erasure files and the file applied
# (isolated test server only, QA-1; called by run.sh). Steps, synchronized on pg_locks, never on timing:
#   1. session K holds an uncommitted ALTER FUNCTION of zella_erase_customer_records (a row of pg_proc);
#   2. the rollback starts; it takes its table locks, then waits for K at its CREATE OR REPLACE of that function;
#   3. an erasure starts and is seen waiting on a lock (on the rollback's: before the fix, the export jobs lock inside
#      the file's erasure body; after it, the customer's row lock, before that body is called);
#   4. K rolls back; the rollback commits (it waits at most 2 seconds for K, so steps 2 to 4 stay well inside that);
#      the erasure goes on.
# Then: with the trigger gone, no export still being made may carry an erasure mark (the rollback's own refusal,
# ROLLBACK_BLOCKED, exists for exactly that). Prints "RACE_OK" or "RACE_FAIL <detail>". Fake values (SEC-4).
set -uo pipefail
DB=$1; RB=$2
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
RUN="$$_$RANDOM"; KAPP="zr_rb_k_$RUN"; RAPP="zr_rb_r_$RUN"; EAPP="zr_rb_e_$RUN"
DIR=$(mktemp -d); trap 'rm -rf "$DIR"' EXIT
read -r biz cust owner job <<< "$("${P[@]}" <<'SQL'
with i as (select id from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1),
     b as (insert into public.businesses (name, industry_id, is_active) select 'Rollback race test', id, true from i returning id),
     u as (insert into auth.users (id, email, email_confirmed_at) values (gen_random_uuid(), 'rbrace-' || gen_random_uuid() || '@example.com', now()) returning id),
     m as (insert into public.business_members (business_id, user_id, role, status) select b.id, u.id, 'owner', 'active' from b, u returning business_id),
     c as (insert into public.customers (business_id, first_name, phone, created_at) select id, 'RBRACESECRET', '+15555550187', now() - interval '1 day' from b returning id, business_id),
     j as (insert into public.business_export_jobs (requested_by, request_reason, business_id, business_name, status, attempts, claim_token, claimed_at, started_at, progress)
           select u.id, 'Race export', b.id, 'Rollback race test', 'running', 1, gen_random_uuid(), now(), now(), '{"done": ["customers"]}'::jsonb from b, u returning id),
     t as (insert into public.business_export_tables (job_id, table_name, row_count) select id, 'customers', 1 from j returning job_id)
select c.business_id || ' ' || c.id || ' ' || u.id || ' ' || t.job_id from c, u, m, t;
SQL
)"
[ -n "$job" ] || { echo "RACE_FAIL setup"; exit 0; }
waiting() { "${P[@]}" -c "select pg_stat_clear_snapshot()" -c "select count(*) from pg_locks l join pg_stat_activity a on a.pid = l.pid
  where a.datname = current_database() and a.application_name = '$1' and not l.granted" | tail -1; }
until_waiting() { local n=0; until [ "$(waiting "$1")" -ge 1 ]; do n=$((n + 1)); [ $n -gt 400 ] && return 1; done; return 0; }
mkfifo "$DIR/k"; : > "$DIR/k.out"   # there before it is read: session K's shell makes it only once the pipe opens
PGAPPNAME=$KAPP "${P[@]}" < "$DIR/k" > "$DIR/k.out" 2>&1 & KP=$!
exec {K}> "$DIR/k"
printf '%s\n' "begin; alter function public.zella_erase_customer_records(uuid, uuid) set work_mem = '64kB'; select 'held';" >&"$K"
n=0; until grep -qx held "$DIR/k.out"; do n=$((n + 1)); [ $n -gt 400 ] && { echo "RACE_FAIL K never held: $(cat "$DIR/k.out")"; exit 0; }; "${P[@]}" -c "select pg_sleep(0.01)" > /dev/null; done
PGAPPNAME=$RAPP "${P[@]}" -f "$RB" > "$DIR/r.out" 2>&1 & RP=$!
until_waiting "$RAPP" || { printf '%s\n' "rollback;" >&"$K"; exec {K}>&-; wait; echo "RACE_FAIL the rollback never waited: $(cat "$DIR/r.out")"; exit 0; }
PGAPPNAME=$EAPP "${P[@]}" -c "begin" -c "select set_config('request.jwt.claims', json_build_object('sub', '$owner', 'role', 'authenticated', 'aal', 'aal1')::text, true)" \
  -c "set local role authenticated" -c "select public.zella_erase_customer('$biz', '$cust')" -c "commit" > "$DIR/e.out" 2>&1 & EP=$!
until_waiting "$EAPP"; ew=$?
printf '%s\n' "rollback;" >&"$K"; exec {K}>&-; wait "$KP"
wait "$RP"; rrc=$?; wait "$EP"; erc=$?
out=""
[ "$ew" = 0 ] || out="$out the erasure never waited on a lock;"
[ "$erc" = 0 ] || out="$out the erasure failed: $(grep -m1 ERROR "$DIR/e.out");"
trg=$("${P[@]}" -c "select count(*) from pg_trigger where tgname = 'zella_export_erasure_end'")
marked=$("${P[@]}" -c "select count(*) from public.business_export_jobs j where j.id = '$job' and j.status in ('approved', 'running')
  and exists (select 1 from public.audit_logs a where a.action = 'export.erasure_pending' and a.entity_type = 'business_export' and a.entity_id = j.id)")
if [ "$rrc" = 0 ]; then
  [ "$trg" = 0 ] || out="$out the rollback ran but the trigger is still there;"
  [ "$marked" = 0 ] || out="$out the rollback committed and the erasure then marked an export still being made, with no trigger to end it;"
else
  # the rollback may also stop (lock timeout, or its refusal once the erasure's mark is counted): nothing changed then
  [ "$trg" = 1 ] || out="$out the rollback failed but the trigger is gone;"
fi
[ -z "$out" ] && echo "RACE_OK (rollback exit $rrc)" || echo "RACE_FAIL$out (rollback: $(grep -m1 -E 'ERROR|ROLLBACK' "$DIR/r.out"))"
