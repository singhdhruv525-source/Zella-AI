#!/usr/bin/env bash
# sql/zella_assistant_sync_wake.sql (event based wake of assistant-sync, owner direction 9 Dec 2026; D-276) on an
# ISOLATED copy of production's structure (never production; QA-1). The copy's net.http_post is the test server's stub:
# it only records each request in net.http_requests, nothing is sent; its Vault and pg_cron are the test stubs too.
# Applies the dedicated receptionist files first (built, not applied).
# Run-unique names, claimed for the whole run (tests/lib/name_claim.sh); ZPG_TEMPLATE=<existing template> skips the
# template build (use a production-equal one). Never a shared template.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
ZSFX="$$_$RANDOM"; DB=${DB:-zdrk_$ZSFX}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zdrk_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
zclaim_build > /dev/null || { echo "FAIL build"; ZCLAIM_STATUS=1; exit 1; }
# production has files applied that the records still list as pending: the suite runs on what production really is
"$REPO/tests/lib/applied_unrecorded.sh" "$DB" > /dev/null || { echo "FAIL build: production's applied, unrecorded files"; ZCLAIM_STATUS=1; exit 1; }
for f in sql/zella_provider_deletions_assistant.sql sql/zella_dedicated_receptionist.sql sql/zella_assistant_sync_queue.sql \
         sql/zella_dedicated_receptionist_calls.sql sql/zella_assistant_sync_worker.sql sql/zella_dedicated_receptionist_outbound.sql \
         tests/tenant_isolation/suite/fixture.sql tests/dedicated_receptionist/fixtures.sql tests/assistant_sync_queue/fixtures.sql; do
  "${P[@]}" -d "$DB" -f "$REPO/$f" > /dev/null 2>&1 || { echo "FAIL setup $f"; ZCLAIM_STATUS=1; exit 1; }
done
[ "$("${P[@]}" -d "$DB" -c "select count(*) from pg_proc where oid = to_regprocedure('net.http_post(text,jsonb,jsonb,jsonb,integer)') and prosrc like '%insert into net.http_requests%'")" = 1 ] \
  || { echo "FAIL this copy's net.http_post is not the recording stub; refusing to run"; ZCLAIM_STATUS=1; exit 1; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d "$DB" -c "$1" 2>&1; }
SVC="set local request.jwt.claims = '{\"role\":\"service_role\"}'; set local role service_role;"
srv() { "${P[@]}" -d "$DB" -c "begin; $SVC $1; commit;" 2>&1; }
as() { local c; case "$1" in anon) c="set local request.jwt.claims = '{\"role\":\"anon\"}'; set local role anon;";;
  *) c="set local request.jwt.claims = '{\"role\":\"authenticated\",\"sub\":\"$1\",\"aal\":\"aal2\"}'; set local role authenticated;";; esac
  "${P[@]}" -d "$DB" -c "begin; $c $2; commit;" 2>&1; }
A=7e000000-0000-4000-8000-00000000000a; B=7e000000-0000-4000-8000-00000000000b
FILE="$REPO/sql/zella_assistant_sync_wake.sql"; RB="$REPO/sql/rollback/zella_assistant_sync_wake_rollback.sql"
W0=1e0d7b7de888af6b721dc5fa263ab16e; D0=0e63d89c5a849d46a6d08adf404a0d3f
m5() { q "select md5(pg_get_functiondef('public.$1'::regprocedure))"; }
reqs() { q "select count(*) from net.http_requests"; }
clear() { q "delete from net.http_requests; delete from public.assistant_sync_wakes" > /dev/null 2>&1; q "delete from net.http_requests" > /dev/null; }
insync() { q "update public.business_assistants set sync = 'in_sync', next_attempt_at = now() + interval '1 day', verify_due_at = now() + interval '1 day', claim_token = null, sent_at = null, claimed_at = null where business_id in ('$A', '$B')" > /dev/null; }
dirty() { srv "select public.zella_assistant_mark_dirty('$1', '${2:-test}')"; }
q "update public.platform_settings set value = 'true' where key = 'dedicated_receptionist_live';
   update public.platform_settings set value = '{\"mode\":\"pilot\",\"business_ids\":[\"$A\",\"$B\"]}' where key = 'dedicated_receptionist_scope';
   insert into public.business_assistants (business_id, lifecycle, sync, vapi_assistant_id, synced_hash, synced_generation, desired_generation)
   select b, 'active', 'in_sync', 'wake-' || right(b::text, 1), public.zella_assistant_desired(b) ->> 'hash', 1, 1 from unnest(array['$A', '$B']::uuid[]) b;
   delete from net.http_requests" > /dev/null

# before (red): marking work wakes nothing; the worker would only find it on a timer
insync; v=$(dirty $A); [ "$v" = t ] && [ "$(reqs)" = 0 ] && [ "$(m5 'zella_assistant_mark_dirty(uuid,text)')" = "$D0" ] && ok "before (red): marking A dirty makes no call at all (only a timer would find it)" || bad "red $v $(reqs)"

for f in "$FILE" "$RB"; do
  v=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -d "$DB" -f "$f" 2>&1); [[ "$v" == *ISOLATION_REQUIRED* ]] || bad "isolation $f: $v"
done; ok "the file and its rollback refuse outside read committed"
grep -q "pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0))" "$FILE" && grep -q "pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0))" "$RB" \
  && grep -q "lock_timeout" "$FILE" && grep -q "lock_timeout" "$RB" && [ "$(cat "$FILE" "$RB" | grep -c "__MD5_")" = 0 ] && ok "schema change lock, lock wait limit, every md5 pin filled" || bad "locks or pins"
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && ok "applies" || { bad "applies: $("${P[@]}" -d "$DB" -f "$FILE" 2>&1 | grep -m2 ERROR)"; ZCLAIM_STATUS=1; exit 1; }
W1=$(m5 'zella_assistant_mark_wanted(uuid)'); D1=$(m5 'zella_assistant_mark_dirty(uuid,text)')
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && [ "$(m5 'zella_assistant_mark_wanted(uuid)')|$(m5 'zella_assistant_mark_dirty(uuid,text)')" = "$W1|$D1" ] && [ "$W1" != "$W0" ] && [ "$D1" != "$D0" ] && ok "applies again (the same versions)" || bad "second apply"
[ "$(q "select string_agg(signature, ',' order by signature) from public.zella_function_archive where migration = 'zella_assistant_sync_wake'")" = "created: cron zella_assistant_sync_orphans,created: cron zella_assistant_sync_safety,created: vault zella_assistant_sync_secret,public.zella_assistant_mark_dirty(uuid,text),public.zella_assistant_mark_wanted(uuid)" ] && ok "both mark functions archived once; the Vault secret and both jobs recorded as made here" || bad "archive"
[ "$(q "select string_agg(jobname || ':' || schedule || ':' || active, ',' order by jobname) from cron.job where jobname like 'zella_assistant_sync%'")" = "zella_assistant_sync_orphans:17 3 * * *:false,zella_assistant_sync_safety:*/15 * * * *:false" ] && ok "the safety net: every 15 minutes and a daily orphan sweep, both created switched off" || bad "cron $(q "select string_agg(jobname || active, ',') from cron.job")"
[ "$(q "select length(decrypted_secret) >= 32 from vault.decrypted_secrets where name = 'zella_assistant_sync_secret'")|$(q "select value from public.platform_settings where key = 'assistant_sync_url'")" = 't|""' ] && ok "a call secret made inside Vault; the address left empty" || bad "secret or url"

# not set up: nothing is called, and the save still succeeds
insync; clear; v=$(dirty $A); [ "$v" = t ] && [ "$(reqs)" = 0 ] && ok "no address yet: marking still works and calls nothing" || bad "not set up $v"
q "update public.platform_settings set value = '\"http://plain.example\"' where key = 'assistant_sync_url'" > /dev/null
insync; clear; dirty $A > /dev/null; [ "$(reqs)" = 0 ] && ok "an address that isn't https: nothing is called" || bad "http"
q "update public.platform_settings set value = '\"https://zella.test/functions/v1/assistant-sync\"' where key = 'assistant_sync_url'" > /dev/null

# green: one wake per debounced moment
insync; clear; dirty $A > /dev/null
v=$(q "select count(*) || '|' || max(url) || '|' || bool_and(headers ->> 'X-Zella-Secret' = (select decrypted_secret from vault.decrypted_secrets where name = 'zella_assistant_sync_secret')) || '|' || max(body ->> 'task') from net.http_requests")
[ "$v" = "1|https://zella.test/functions/v1/assistant-sync|true|sync" ] && ok "green: marking A dirty wakes assistant-sync exactly once, with the Vault secret and no business data" || bad "green $v"
v=$(q "select abs(extract(epoch from (r.body ->> 'not_before')::timestamptz - a.next_attempt_at)) < 0.01 and a.next_attempt_at between now() + interval '55 seconds' and now() + interval '61 seconds'
       from net.http_requests r, public.business_assistants a where a.business_id = '$A'")
[ "$v" = t ] && ok "the wake asks for the run after the 60 second debounce (not_before = the row's time), kept in the database" || bad "not_before $v"
[ "$(q "select body::text from net.http_requests")" != "" ] && [[ "$(q "select body::text from net.http_requests")" != *"$A"* ]] && ok "the call carries no business id" || bad "body"
insync; clear; for i in 1 2 3 4 5; do dirty $A > /dev/null; done
[ "$(reqs)" = 1 ] && ok "a burst of 5 edits: one wake" || bad "burst $(reqs)"
insync; clear; dirty $A publish > /dev/null
v=$(q "select (body ->> 'not_before')::timestamptz between now() + interval '5 seconds' and now() + interval '11 seconds' from net.http_requests"); [ "$(reqs)" = 1 ] && [ "$v" = t ] && ok "a publish: one wake after 10 seconds" || bad "publish $v"
insync; clear; dirty $A > /dev/null; sleep 1; dirty $B > /dev/null
[ "$(reqs)" = 2 ] && ok "another business marked a moment later gets its own wake" || bad "two biz $(reqs)"
q "update public.business_assistants set lifecycle = 'deleted', vapi_assistant_id = null, sync = 'pending' where business_id = '$B'" > /dev/null 2>&1
clear; v=$(srv "select public.zella_assistant_mark_wanted('$B') ->> 'ok'")
w=$(q "select (body ->> 'not_before')::timestamptz < now() + interval '5 seconds' from net.http_requests")
[ "$v" = true ] && [ "$(reqs)" = 1 ] && [ "$w" = t ] && ok "a business wanted again: one wake at once" || bad "wanted $v $(reqs) $w"
# a wake can never fail the save that asked for it
q "update public.business_assistants set lifecycle = 'active', vapi_assistant_id = 'wake-b', sync = 'in_sync' where business_id = '$B'" > /dev/null
insync; clear; q "alter table net.http_requests rename to http_requests_parked" > /dev/null
v=$(dirty $A 2>&1); q "alter table net.http_requests_parked rename to http_requests" > /dev/null
[ "$(echo "$v" | tail -1)" = t ] && [[ "$v" == *"WARNING:  zella_assistant_sync_kick: 42P01"* ]] && [ "$(q "select sync from public.business_assistants where business_id = '$A'")" = pending ] && ok "pg_net failing: the mark is still saved (a warning with the SQLSTATE only)" || bad "net down $v"

# the safety net counts first and calls nothing when nothing is due
insync; clear; v=$(srv "select public.zella_dispatch_assistant_sync('sync')"); [ "$v" = nothing_due ] && [ "$(reqs)" = 0 ] && ok "safety net, nothing due: zero HTTP calls" || bad "nothing due $v $(reqs)"
v=$(q "set enable_seqscan = off; explain (costs off)
       select (select count(*) from public.business_assistants a where a.lifecycle in ('wanted', 'active') and a.sync in ('pending', 'failed', 'unknown', 'drifted', 'dry_run') and a.next_attempt_at <= now())
            + (select count(*) from public.business_assistants a where a.lifecycle = 'active' and a.sync = 'in_sync' and a.verify_due_at <= now())
            + (select count(*) from public.business_assistants a where a.sync in ('claimed', 'sending') and (a.sent_at < now() - interval '10 minutes' or a.claimed_at < now() - interval '10 minutes'))")
[[ "$v" != *"Seq Scan"* && "$(echo "$v" | grep -c 'Index')" -ge 3 ]] && ok "each part of the count is served by an index" || bad "index $v"
q "update public.business_assistants set sync = 'failed', next_attempt_at = now() - interval '1 second' where business_id = '$A'" > /dev/null; clear
v=$(srv "select public.zella_dispatch_assistant_sync('sync')"); w=$(srv "select public.zella_dispatch_assistant_sync('sync')")
[ "$v|$w|$(reqs)" = "called|already_woken|1" ] && ok "a retry due: one call; the next tick finds that wake already sent" || bad "retry $v $w $(reqs)"
insync; q "update public.business_assistants set verify_due_at = now() - interval '1 second' where business_id = '$A'" > /dev/null; clear
[ "$(srv "select public.zella_dispatch_assistant_sync('sync')")" = called ] && ok "a verify due: called" || bad "verify due"
insync; q "update public.business_assistants set sync = 'sending', claim_token = gen_random_uuid(), sent_at = now() - interval '11 minutes' where business_id = '$A'" > /dev/null; clear
[ "$(srv "select public.zella_dispatch_assistant_sync('sync')")" = called ] && ok "a send stuck 10 minutes: called" || bad "stuck"
insync; clear; q "update public.platform_settings set value = 'false' where key = 'dedicated_receptionist_live'" > /dev/null
v=$(srv "select public.zella_dispatch_assistant_sync('orphans')"); [ "$v" = switch_off ] && [ "$(reqs)" = 0 ] && ok "orphan sweep with the switch off: no call" || bad "orphans off $v"
q "update public.platform_settings set value = 'true' where key = 'dedicated_receptionist_live'" > /dev/null
v=$(srv "select public.zella_dispatch_assistant_sync('orphans')"); [ "$v" = called ] && [ "$(q "select body::text from net.http_requests")" = '{"task": "orphans"}' ] && ok "orphan sweep: one call with task orphans" || bad "orphans $v"

# who can do what
for who in 7e000000-0000-4000-8000-0000000000a1 7e000000-0000-4000-8000-0000000000b1 7e000000-0000-4000-8000-0000000000f1 anon; do
  for f in "zella_assistant_sync_wake(now(), 'x')" "zella_assistant_sync_kick(now())" "zella_assistant_sync_check('x')" "zella_dispatch_assistant_sync('sync')"; do
    v=$(as "$who" "select public.$f"); [[ "$v" == *"permission denied"* ]] || bad "$who calls $f: $v"
  done
  v=$(as "$who" "select count(*) from public.assistant_sync_wakes"); [[ "$v" == *"permission denied"* ]] || bad "$who reads wakes: $v"
done; ok "every new function and the wake log are server only: A's and B's members, a Zella Voice owner and anonymous are refused"
SECRET=$(q "select decrypted_secret from vault.decrypted_secrets where name = 'zella_assistant_sync_secret'")   # never printed
v=$(srv "select public.zella_assistant_sync_check('$SECRET') || '|' || public.zella_assistant_sync_check('wrong') || '|' || coalesce(public.zella_assistant_sync_check(null)::text, 'null')"); unset SECRET
[ "$v" = "true|false|false" ] && ok "the secret check: the Vault value only" || bad "check $v"

# rollback
q "update public.zella_function_archive set definition = definition || ' ' where migration = 'zella_assistant_sync_wake' and signature like '%dirty%'" > /dev/null
v=$("${P[@]}" -d "$DB" -f "$RB" 2>&1); [[ "$v" == *ROLLBACK_DRIFT* ]] && [ "$(m5 'zella_assistant_mark_wanted(uuid)')" = "$W1" ] && ok "rollback refuses an archive that isn't the original; nothing rolled back" || bad "rb drift $v"
q "update public.zella_function_archive set definition = rtrim(definition, ' ') where migration = 'zella_assistant_sync_wake'" > /dev/null
"${P[@]}" -d "$DB" -f "$RB" > /dev/null 2>&1 && [ "$(m5 'zella_assistant_mark_wanted(uuid)')|$(m5 'zella_assistant_mark_dirty(uuid,text)')" = "$W0|$D0" ] \
  && [ "$(q "select count(*) from cron.job where jobname like 'zella_assistant_sync%'")|$(q "select count(*) from vault.secrets where name = 'zella_assistant_sync_secret'")|$(q "select to_regclass('public.assistant_sync_wakes') is null")" = "0|0|t" ] \
  && ok "rolls back: both mark functions exactly part 2's; the jobs, the secret and the wake log gone" || bad "rollback"
[ "$(q "select count(*) from public.platform_settings where key = 'assistant_sync_url'")" = 0 ] && ok "the address setting this file made is removed (nothing can call the worker)" || bad "url removed"
"${P[@]}" -d "$DB" -f "$RB" > /dev/null 2>&1 && ok "rolls back twice" || bad "rollback twice"
insync; clear; dirty $A > /dev/null; [ "$(reqs)" = 0 ] && ok "after the rollback marking calls nothing again" || bad "after rb $(reqs)"
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && [ "$(m5 'zella_assistant_mark_dirty(uuid,text)')" = "$D1" ] && ok "applies again after the rollback" || bad "reapply"

# the rollback removes only the jobs this file made, and never deletes from cron.job (Supabase refuses that; the other
# rollbacks use cron.unschedule): a job of the same name that was there before the file stays (CodeAnt on #772)
grep -qi "delete from cron.job" "$RB" && bad "the rollback deletes from cron.job directly" || ok "the rollback uses cron.unschedule, never a delete from cron.job"
"${P[@]}" -d "$DB" -f "$RB" > /dev/null 2>&1
q "select cron.schedule('zella_assistant_sync_orphans', '5 4 * * *', 'select 1')" > /dev/null
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && "${P[@]}" -d "$DB" -f "$RB" > /dev/null 2>&1 \
  && [ "$(q "select string_agg(jobname || ':' || schedule, ',' order by jobname) from cron.job where jobname like 'zella_assistant_sync%'")" = "zella_assistant_sync_orphans:5 4 * * *" ] \
  && ok "a job of that name made before the file is kept by its rollback; only the file's own job is removed" || bad "foreign job $(q "select string_agg(jobname || ':' || schedule, ',') from cron.job")"
q "select cron.unschedule('zella_assistant_sync_orphans')" > /dev/null

echo; [ $fails = 0 ] && echo "ALL PASSED" || echo "$fails FAILED"
ZCLAIM_STATUS=$fails; exit $fails
