#!/usr/bin/env bash
# sql/zella_email_delivery.sql on an ISOLATED copy of the production schema (never production), after the migrations it
# needs: applied twice; server only; the same email rules as the old n8n path (owners and admins, or the one person;
# summaries, warnings and urgent alerts; each person's choice); the old path returns nothing and the n8n dispatcher no
# longer counts it; the database only calls the edge function when it is set up and there is work; the secret check;
# the rollback (run twice) restores both changed functions exactly. Test data only.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${DB:-zemaildelivery_$$}
. "$REPO/tests/lib/own_state.sh" zella_email_delivery   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
trap '"${P[@]}" -d postgres -c "drop database if exists $DB" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; exit 1; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d $DB -c "$1"; }
before_owner=$(q "select md5(pg_get_functiondef('public.zella_claim_owner_emails(integer)'::regprocedure))")
before_dispatch=$(q "select md5(pg_get_functiondef('public.zella_dispatch_n8n()'::regprocedure))")
before_claim=$(q "select md5(pg_get_functiondef('public.zella_claim_platform_emails(integer)'::regprocedure))")
# a setting that already exists before the migration must survive its rollback
if ! zown_now; then
q "insert into platform_settings (key, value) values ('platform_emails_url', '\"\"'::jsonb)" > /dev/null
fi

# production's pg_cron refuses a direct edit of cron.job: the file must switch its job off through cron.alter_job.
# The copy's own alter_job (sql/baseline/00_supabase_stubs.sql) is replaced here by one that also records each call.
q "create table if not exists public._alter_job_calls (job_id bigint, active boolean)" > /dev/null
q "create or replace function cron.alter_job(job_id bigint, schedule text default null, command text default null, database text default null, username text default null, active boolean default null) returns void language plpgsql as \$f\$ begin insert into public._alter_job_calls values (alter_job.job_id, alter_job.active); perform set_config('zella_standin.cron_write', 'on', true); update cron.job j set active = coalesce(alter_job.active, j.active) where j.jobid = alter_job.job_id; perform set_config('zella_standin.cron_write', '', true); end \$f\$" > /dev/null

# Exercise the migration itself against supported and unsupported Vault signatures. The copy starts with production's
# own (sql/baseline/00_supabase_stubs.sql): the first change below replaces it and the last one puts it back.
if ! zown_now; then
vault_types='text,text,text,uuid'
set_vault_signature() {
  [ -z "$vault_types" ] || q "drop function vault.create_secret($vault_types)" > /dev/null || exit 1
  vault_types=$1
  q "create function vault.create_secret($2) returns uuid language sql as \$f\$ $3 \$f\$" > /dev/null || exit 1
}
for signature in \
  'text,text|new_secret text, new_name text' \
  'text,text,integer|new_secret text, new_name text, new_description integer' \
  'text,text,text,uuid|new_secret text, new_name text, new_description text, new_key_id uuid'; do
  IFS='|' read -r types args <<< "$signature"
  set_vault_signature "$types" "$args" 'select gen_random_uuid()'
  if out=$("${P[@]}" -d "$DB" -f "$REPO/sql/zella_email_delivery.sql" 2>&1); then
    bad "accepted incompatible Vault signature: $args"; exit 1
  elif [[ "$out" == *VERSION_MISMATCH* ]]; then
    ok "rejects incompatible Vault signature: $args"
  else
    bad "Vault signature check failed for another reason: $(echo "$out" | grep -m1 ERROR)"; exit 1
  fi
done
for signature in \
  'text,text,text|new_secret text, new_name text, new_description text default null' \
  'text,text,text|new_secret text, new_name text, new_description text' \
  'text,text,text,uuid|new_secret text, new_name text, new_description text, new_key_id uuid default null'; do
  IFS='|' read -r types args <<< "$signature"
  set_vault_signature "$types" "$args" 'insert into vault.secrets (name, secret, description) values (new_name, new_secret, new_description) returning id'
  out=$("${P[@]}" -d "$DB" -f "$REPO/sql/zella_email_delivery.sql" 2>&1) || { bad "apply with Vault signature $args: $(echo "$out" | grep -m1 ERROR)"; exit 1; }
  [ "$(q "select count(*) from vault.secrets where name = 'zella_platform_emails_secret'")" = 1 ] || { bad "secret missing with Vault signature: $args"; exit 1; }
  out=$("${P[@]}" -d "$DB" -f "$REPO/sql/rollback/zella_email_delivery_rollback.sql" 2>&1) || { bad "rollback with Vault signature $args: $(echo "$out" | grep -m1 ERROR)"; exit 1; }
  ok "applies and rolls back with Vault signature: $args"
done

# production's Vault has create_secret(secret, name, description, key_id default null): the file must accept that too
q "drop function vault.create_secret($vault_types)" > /dev/null
q "create function vault.create_secret(new_secret text, new_name text default null, new_description text default '', new_key_id uuid default null) returns uuid language sql as \$f\$ insert into vault.secrets (name, secret, description) values (new_name, new_secret, new_description) returning id \$f\$" > /dev/null

for i in 1 2; do out=$("${P[@]}" -d $DB -f "$REPO/sql/zella_email_delivery.sql" 2>&1) || { bad "apply (run $i): $(echo "$out" | grep -m2 -E 'ERROR|CONTEXT' | tr '\n' ' ')"; exit 1; }; done
ok "applies twice"
fi
[ "$(q "select bool_or(has_function_privilege(r, f, 'execute')) from unnest(array['anon','authenticated']) r, unnest(array['public.zella_claim_notification_emails(integer)','public.zella_platform_emails_check(text)','public.zella_dispatch_platform_emails()']) f")" = f ] \
  && ok "server only" || bad "callable from the browser"
[ "$(q "select count(*) from vault.secrets where name = 'zella_platform_emails_secret'")" = 1 ] && [ "$(q "select count(*) from cron.job where jobname = 'zella_platform_emails' and not active")" = 1 ] \
  && ok "one secret in Vault and one job, switched off, even after two runs" || bad "secret or job missing, doubled or switched on"
zown_now || { [ "$(q "select count(*) from public._alter_job_calls c join cron.job j on j.jobid = c.job_id where j.jobname = 'zella_platform_emails' and c.active = false")" -ge 1 ] \
  && ok "the job is switched off through cron.alter_job (production does not allow editing cron.job)" || bad "the job was not switched off through cron.alter_job"; }   # what the file does while it runs
[ "$(q "select count(*) filter (where tgenabled = 'D') || '/' || count(*) from pg_trigger where tgname = 'zella_kick_platform_emails'")" = 2/2 ] \
  && [ "$(q "select has_function_privilege('authenticated', 'public.zella_kick_platform_emails()', 'execute')")" = f ] \
  && ok "event triggers on both tables, one each after two runs, created switched off" || bad "event triggers missing, doubled or switched on"

out=$("${P[@]}" -d $DB 2>&1 <<'SQL'
insert into auth.users (id, email) values ('c0000000-0000-4000-8000-0000000000e1', 'owner@example.com'), ('c0000000-0000-4000-8000-0000000000e2', 'admin@example.com'),
  ('c0000000-0000-4000-8000-0000000000e3', 'staff@example.com');
insert into businesses (id, name) values ('b0000000-0000-4000-8000-0000000000d1', 'Test Clinic');
insert into business_members (business_id, user_id, role, status) values
  ('b0000000-0000-4000-8000-0000000000d1', 'c0000000-0000-4000-8000-0000000000e1', 'owner', 'active'),
  ('b0000000-0000-4000-8000-0000000000d1', 'c0000000-0000-4000-8000-0000000000e2', 'admin', 'active'),
  ('b0000000-0000-4000-8000-0000000000d1', 'c0000000-0000-4000-8000-0000000000e3', 'staff', 'active');
-- the admin switched off emails for on call gaps
insert into notification_preferences (business_id, user_id, notification_type, email_enabled)
  values ('b0000000-0000-4000-8000-0000000000d1', 'c0000000-0000-4000-8000-0000000000e2', 'on_call_gap', false);
insert into staff_notifications (id, business_id, kind, title, body, severity, page_key, user_id, delivery_status) values
  ('a1000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-0000000000d1', 'on_call_gap', 'Gaps in cover', 'Nobody from Saturday 18:00.', 'warning', 'on_call', null, 'pending'),
  ('a1000000-0000-4000-8000-000000000002', 'b0000000-0000-4000-8000-0000000000d1', 'new_lead', 'A new lead', null, 'info', 'leads', null, 'pending'),
  ('a1000000-0000-4000-8000-000000000003', 'b0000000-0000-4000-8000-0000000000d1', 'task_overdue', 'A task is late', 'Call Sam back', 'warning', 'tasks', 'c0000000-0000-4000-8000-0000000000e3', 'pending');
SQL
) || { bad "seed: $(echo "$out" | grep -m1 ERROR)"; exit 1; }

out=$("${P[@]}" -d $DB 2>&1 <<'SQL'
do $$ declare r jsonb; begin
  assert public.zella_claim_owner_emails(10) = '[]'::jsonb, 'old path retired';
  r := public.zella_claim_notification_emails(10);
  -- warning to owners and admins: only the owner (the admin switched it off); info: nobody (skipped); one person's: that person
  assert (select count(*) from jsonb_array_elements(r) x where x ->> 'notification_id' = 'a1000000-0000-4000-8000-000000000001') = 1, 'gap: owner only';
  assert (select x ->> 'to' from jsonb_array_elements(r) x where x ->> 'notification_id' = 'a1000000-0000-4000-8000-000000000001') = 'owner@example.com', 'gap to owner';
  assert (select x ->> 'to' from jsonb_array_elements(r) x where x ->> 'notification_id' = 'a1000000-0000-4000-8000-000000000003') = 'staff@example.com', 'personal to that person';
  assert not exists (select 1 from jsonb_array_elements(r) x where x ->> 'notification_id' = 'a1000000-0000-4000-8000-000000000002'), 'info not emailed';
  assert (select delivery_status from staff_notifications where id = 'a1000000-0000-4000-8000-000000000002') = 'skipped', 'info skipped';
  assert (select delivery_status from staff_notifications where id = 'a1000000-0000-4000-8000-000000000001') = 'sending', 'claimed';
  assert public.zella_claim_notification_emails(10) = '[]'::jsonb, 'not claimed twice';
  assert (select x ->> 'title' from jsonb_array_elements(r) x where x ->> 'notification_id' = 'a1000000-0000-4000-8000-000000000001') = 'Gaps in cover', 'facts carried';
  raise notice 'PASS the same rules as before: owners and admins or the one person, summaries and warnings, each person''s choice; claimed once; the old n8n path returns nothing';
end $$;
SQL
) && echo "$out" | grep -o 'PASS .*' || bad "claim: $(echo "$out" | grep -m2 -E 'ERROR|CONTEXT' | tr '\n' ' ')"

[ "$(q "select position('when ''owner-emails'' then' in pg_get_functiondef('public.zella_dispatch_n8n()'::regprocedure))")" = 0 ] && ok "the n8n dispatcher no longer wakes Owner Emails" || bad "n8n still counts owner emails"

out=$("${P[@]}" -d $DB 2>&1 <<'SQL'
do $$ begin
  assert public.zella_dispatch_platform_emails() = 'not_set_up', 'no url';
  update platform_settings set value = '"https://example.invalid/functions/v1/platform-emails"' where key = 'platform_emails_url';
  update staff_notifications set delivery_status = 'sent';
  delete from platform_emails;
  assert public.zella_dispatch_platform_emails() = 'nothing_due', 'no work, no call';
  update staff_notifications set delivery_status = 'pending' where id = 'a1000000-0000-4000-8000-000000000001';
  assert public.zella_dispatch_platform_emails() = 'called', 'work: called';
  assert public.zella_platform_emails_check((select decrypted_secret from vault.decrypted_secrets where name = 'zella_platform_emails_secret')), 'right secret';
  assert not public.zella_platform_emails_check('wrong') and not public.zella_platform_emails_check(null) and not public.zella_platform_emails_check(''), 'wrong secret';
  -- an email for someone who is no longer an active member is cancelled, never sent (even after a reactivation)
  insert into platform_emails (business_id, user_id, code, dedupe_key, to_email, subject, html, text_body, mandatory)
    values ('b0000000-0000-4000-8000-0000000000d1', 'c0000000-0000-4000-8000-0000000000e3', 'N1', 'email:N1:x:staff', 'staff@example.com', 's', 'h', 't', false),
           ('b0000000-0000-4000-8000-0000000000d1', 'c0000000-0000-4000-8000-0000000000e1', 'N1', 'email:N1:x:owner', 'owner@example.com', 's', 'h', 't', false);
  update business_members set status = 'suspended' where user_id = 'c0000000-0000-4000-8000-0000000000e3';
  perform public.zella_claim_platform_emails(10);
  assert (select status from platform_emails where dedupe_key = 'email:N1:x:staff') = 'suppressed', 'former member cancelled';
  assert (select status from platform_emails where dedupe_key = 'email:N1:x:owner') = 'dry_run', 'active member: test mode as usual';
  update business_members set status = 'active' where user_id = 'c0000000-0000-4000-8000-0000000000e3';
  perform public.zella_claim_platform_emails(10);
  assert (select status from platform_emails where dedupe_key = 'email:N1:x:staff') = 'suppressed', 'reactivation does not resend';
  raise notice 'PASS the edge function is called only when it is set up and there is work; only the Vault secret is accepted; an email to someone no longer an active member is cancelled';
end $$;
SQL
) && echo "$out" | grep -o 'PASS .*' || bad "dispatch: $(echo "$out" | grep -m2 -E 'ERROR|CONTEXT' | tr '\n' ' ')"

# (net.http_requests is the isolated copy's stand in for pg_net: it records calls and sends nothing)
# switched on, a new email wakes the sender at once, one call per statement; a failure never stops the insert
q "alter table platform_emails enable trigger zella_kick_platform_emails" > /dev/null
q "update platform_settings set value = '\"https://example.invalid/functions/v1/platform-emails\"'::jsonb where key = 'platform_emails_url'" > /dev/null
q "delete from net.http_requests" > /dev/null
q "insert into platform_emails (business_id, code, dedupe_key, to_email, subject, html, text_body, mandatory) select 'b0000000-0000-4000-8000-0000000000d1', 'N1', 'email:N1:kick:' || g, 'o@example.com', 's', 'h', 't', false from generate_series(1, 3) g" > /dev/null
[ "$(q "select count(*) from net.http_requests where url = 'https://example.invalid/functions/v1/platform-emails'")" = 1 ] \
  && ok "switched on, a batch of three new emails wakes the sender once, straight away" || bad "the event kick did not call the sender exactly once"
q "update platform_settings set value = '\"https://example.invalid/x\"'::jsonb where key = 'platform_emails_url'" > /dev/null
q "alter function public.zella_dispatch_platform_emails() rename to zella_dispatch_platform_emails_off" > /dev/null
q "insert into platform_emails (business_id, code, dedupe_key, to_email, subject, html, text_body, mandatory) values ('b0000000-0000-4000-8000-0000000000d1', 'N1', 'email:N1:kick:broken', 'o@example.com', 's', 'h', 't', false)" > /dev/null 2>&1 \
  && ok "a failing kick never stops the email being saved" || bad "a failing kick blocked the insert"
q "alter function public.zella_dispatch_platform_emails_off() rename to zella_dispatch_platform_emails" > /dev/null
q "alter table platform_emails disable trigger zella_kick_platform_emails" > /dev/null
q "update platform_settings set value = '\"\"'::jsonb where key = 'platform_emails_url'" > /dev/null
q "delete from platform_emails where dedupe_key like 'email:N1:kick:%'" > /dev/null; q "delete from net.http_requests" > /dev/null

if ! zown_now; then
# the rollback waits while notification emails are still in the outbox
q "insert into platform_emails (business_id, code, dedupe_key, to_email, subject, html, text_body, mandatory) values ('b0000000-0000-4000-8000-0000000000d1', 'N1', 'email:N1:pending:1', 'o@example.com', 's', 'h', 't', false)" > /dev/null
if out=$("${P[@]}" -d $DB -f "$REPO/sql/rollback/zella_email_delivery_rollback.sql" 2>&1); then bad "rollback ran with emails waiting"
elif grep -q HAS_PENDING <<< "$out"; then ok "the rollback refuses while notification emails are waiting"
else bad "rollback failed for another reason: $(echo "$out" | grep -m1 ERROR)"; fi
q "delete from platform_emails where code = 'N1' and status in ('queued', 'sending')" > /dev/null
for i in 1 2; do out=$("${P[@]}" -d $DB -f "$REPO/sql/rollback/zella_email_delivery_rollback.sql" 2>&1) || bad "rollback (run $i): $(echo "$out" | grep -m2 ERROR)"; done
[ "$(q "select md5(pg_get_functiondef('public.zella_claim_owner_emails(integer)'::regprocedure))")" = "$before_owner" ] \
  && [ "$(q "select md5(pg_get_functiondef('public.zella_dispatch_n8n()'::regprocedure))")" = "$before_dispatch" ] \
  && [ "$(q "select md5(pg_get_functiondef('public.zella_claim_platform_emails(integer)'::regprocedure))")" = "$before_claim" ] \
  && [ "$(q "select count(*) from platform_settings where key = 'platform_emails_url'")" = 1 ] \
  && [ "$(q "select to_regprocedure('public.zella_claim_notification_emails(integer)') is null and to_regprocedure('public.zella_kick_platform_emails()') is null and not exists (select 1 from pg_trigger where tgname = 'zella_kick_platform_emails') and not exists (select 1 from cron.job where jobname = 'zella_platform_emails') and not exists (select 1 from vault.secrets where name = 'zella_platform_emails_secret')")" = t ] \
  && ok "the rollback (run twice) restores all three functions exactly, keeps the setting that was already there and removes the job and the secret it made" || bad "rollback left a difference"
out=$("${P[@]}" -d $DB -f "$REPO/sql/zella_email_delivery.sql" 2>&1) && ok "applies again after the rollback" || bad "re-apply: $(echo "$out" | grep -m1 ERROR)"

# only the known original is replaced: a changed zella_claim_owner_emails stops the migration
"${P[@]}" -d $DB -f "$REPO/sql/rollback/zella_email_delivery_rollback.sql" > /dev/null 2>&1
q "create or replace function public.zella_claim_owner_emails(p_limit integer default 20) returns jsonb language sql as \$f\$ select '[1]'::jsonb \$f\$" > /dev/null
if out=$("${P[@]}" -d $DB -f "$REPO/sql/zella_email_delivery.sql" 2>&1); then bad "replaced an unknown version"
elif grep -q VERSION_MISMATCH <<< "$out"; then ok "an unknown version of the old function is never replaced"
else bad "failed for another reason: $(echo "$out" | grep -m1 ERROR)"; fi
fi

[ -n "${KEEP_DB:-}" ] || "${P[@]}" -d postgres -c "drop database if exists $DB" > /dev/null
[ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
