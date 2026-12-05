#!/usr/bin/env bash
# sql/zella_export_no_model.sql on an ISOLATED copy of production's schema (tests/lib/build_live.sh), never production
# (QA-1). Made up businesses and a made up model value only (SEC-4, AI-19: test-model-x; never a real model name).
# Owner decision D-96: the AI model name never reaches a business's export.
# Checks: before, a whole business export carries the model value (the gap: call_insights.model, and the platform
# diagnostics in assistant_deliveries.problems and agent_config_versions.sync_error); applies, and applies again; after,
# no exported table carries it; secret columns and recording links stay out; every other table's rows are exactly what they were before (same columns, same values),
# and the three tables lose only those columns; another business's export is unaffected and never mixes in; a column a
# future table adds with an AI model or provider name (llm_provider) is withheld by the same rule; every column of an
# exported table whose name mentions model or llm is withheld; only the server may call the new function; the file
# refuses another isolation level, a running export (EXPORT_RUNNING) and a changed exporter; the rollback refuses a
# missing exporter, keeping the archived original; the rollback runs twice, restores the exporter exactly (and
# the model comes back into the export, as before), refuses drift; the file applies again after it.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zella_export_no_model}
"$REPO/tests/lib/build_live.sh" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
F="$REPO/sql/zella_export_no_model.sql"; RB="$REPO/sql/rollback/zella_export_no_model_rollback.sql"
RBRUN=("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q)
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1"; }
apply() { "${P[@]}" -c "set client_min_messages = warning" -f "$F" > /dev/null 2>&1; }
M=test-model-x
ORIG_ROWS=4adac74824a52691f0c50d87b4109dbb   # zella_export_rows as sql/zella_business_export.sql left it (production)
U=e7000000-0000-0000-0000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1', 'support@model-export.test', now()), ('${U}2', 'owner@model-export.test', now());
   insert into public.platform_admins (user_id, role, is_active) values ('${U}1', 'support_admin', true), ('${U}2', 'zella_owner', true)" > /dev/null || exit 1
PLAIN=$(q "select id from public.industries where slug not in ('dental','healthcare','pet-care-veterinary','legal','financial-services','insurance','childcare') order by name limit 1")
B=$(q "insert into public.businesses (name, industry_id) values ('Model Export Studio', '$PLAIN') returning id" | head -1)
O=$(q "insert into public.businesses (name, industry_id) values ('Other Model Studio', '$PLAIN') returning id" | head -1)
# per business: a call with its insight (the model value the claim writes from call_intel_model), a published receptionist
# version that could not be served (sync_error) and its delivery record (problems), both naming the model as
# zella_assistant_for_call writes them; plus a customer, so the rest of the export has rows to compare
for x in "$B:B" "$O:O"; do id=${x%%:*}; tag=${x##*:}
  q "with c as (insert into public.calls (business_id, direction, transcript, summary) values ('$id', 'inbound', 'Hello from $tag', 'Summary $tag') returning id)
     insert into public.call_insights (business_id, call_id, status, intent, summary, model) select '$id', c.id, 'done', 'booking', 'Insight $tag', '$M' from c;
     with a as (insert into public.ai_agents (business_id, name, agent_type) values ('$id', 'Front desk $tag', 'receptionist') returning id),
          v as (insert into public.agent_config_versions (business_id, agent_id, version, config, status, sync_status, sync_error)
                select '$id', a.id, 1, '{\"tone\": \"warm\"}', 'published', 'failed', 'voice_llm_model $M is not in the provider model list' from a returning id)
     insert into public.assistant_deliveries (business_id, version_id, provider_call_id, outcome, problems)
     select '$id', v.id, 'test-call-$tag', 'not_ready', '[\"voice_llm_model $M is not in the provider model list\"]' from v;
     insert into public.customers (business_id, first_name) values ('$id', 'Customer $tag');
     insert into public.calls (business_id, direction, recording_url) values ('$id', 'outbound', 'https://rec.example/$tag');
     insert into public.integrations (business_id, provider, integration_type, credentials) values ('$id', 'test', 'calendar', '{\"k\": \"secret-value\"}')" > /dev/null || { echo "FAIL fixture $tag"; exit 1; }
done

# the test's own reader (schema znm_test, never public, so the exporter never sees it): one whole export of a business,
# every table, every page, through the export functions exactly as the worker calls them, into znm_test.out
q "create schema if not exists znm_test;
   create table if not exists znm_test.out (run text, tbl text, r jsonb);
   create or replace function znm_test.export(p_run text, p_business uuid) returns integer language plpgsql as \$f\$
   declare j uuid; c jsonb; t text; pg jsonb; nxt text; n integer := 0;
   begin
     j := public.zella_export_request(p_business, '${U}1', 'Test export ' || p_run);
     perform public.zella_export_decide(j, '${U}2', true, null);
     c := public.zella_export_claim();
     if (c ->> 'id')::uuid is distinct from j then raise exception 'claimed another export'; end if;
     foreach t in array public.zella_export_tables() loop
       nxt := null;
       loop
         pg := public.zella_export_rows(j, (c ->> 'token')::uuid, t, nxt, 1000);
         insert into znm_test.out select p_run, t, x from jsonb_array_elements(pg -> 'rows') x;
         n := n + jsonb_array_length(pg -> 'rows');
         nxt := pg ->> 'next';
         exit when nxt is null;
       end loop;
     end loop;
     perform public.zella_export_finish(j, (c ->> 'token')::uuid, true, j || '/manifest.json', null);
     return n;
   end \$f\$" > /dev/null || { echo "FAIL test reader"; exit 1; }
export_run() { q "select znm_test.export('$1', '$2')"; }
has_model() { q "select count(*) from znm_test.out where run = '$1' and r::text like '%$M%'"; }

# before: the gap
[ "$(q "select md5(pg_get_functiondef('public.zella_export_rows(uuid,uuid,text,text,integer)'::regprocedure))")" = "$ORIG_ROWS" ] || { echo "FAIL the exporter is not production's version"; exit 1; }
n=$(export_run before "$B")
[ "$(has_model before)" -ge 3 ] && ok "before: the export carries the model value ($(has_model before) rows, $n rows exported) (the gap)" || bad "before: $(has_model before)"

# the file refuses another isolation level, changing nothing
out=$("${P[@]}" -c "set default_transaction_isolation = 'serializable'" -f "$F" 2>&1); [[ "$out" == *ISOLATION_REQUIRED* ]] && [ -z "$(q "select to_regprocedure('public.zella_export_platform_only(text)')")" ] && ok "the file refuses serializable and changes nothing" || bad "isolation: $out"
# an export already running keeps the tables it copied under the old rule, so the file refuses while one runs (CodeAnt,
# PR #283), changing nothing; it applies once that export ended
RJ=$(q "select public.zella_export_request('$O', '${U}1', 'Test export running')"); q "select public.zella_export_decide('$RJ', '${U}2', true, null)" > /dev/null
RC=$(q "select public.zella_export_claim()::text")
out=$("${P[@]}" -f "$F" 2>&1); [[ "$out" == *EXPORT_RUNNING* ]] && [ -z "$(q "select to_regprocedure('public.zella_export_platform_only(text)')")" ] \
  && [ "$(q "select md5(pg_get_functiondef('public.zella_export_rows(uuid,uuid,text,text,integer)'::regprocedure))")" = "$ORIG_ROWS" ] \
  && ok "the file refuses while an export is running (EXPORT_RUNNING) and changes nothing" || bad "running export: $(grep -m1 ERROR <<< "$out")"
q "update public.business_export_jobs set status = 'failed', claim_token = null where id = '$RJ'" > /dev/null   # ended (test data only)
[ "$(jq -r .id <<< "$RC")" = "$RJ" ] || bad "fixture: the running export"
# a paused export (out of time: back to approved with its progress) keeps the tables it copied under the old rule, and
# its next claim reads those copies, so the file refuses it too (CodeAnt, PR #283); an approved export that copied
# nothing yet doesn't stop it
PJ=$(q "select public.zella_export_request('$O', '${U}1', 'Test export paused')"); q "select public.zella_export_decide('$PJ', '${U}2', true, null)" > /dev/null
PC=$(q "select public.zella_export_claim()::text"); PT=$(jq -r .token <<< "$PC")
q "select public.zella_export_rows('$PJ', '$PT', 'call_insights', null, 10)" > /dev/null
q "select public.zella_export_pause('$PJ', '$PT', '{\"done\": [\"call_insights\"]}'::jsonb)" > /dev/null
[ "$(q "select status from public.business_export_jobs where id = '$PJ'")" = approved ] || bad "fixture: the paused export"
out=$("${P[@]}" -f "$F" 2>&1); [[ "$out" == *EXPORT_RUNNING* ]] && [ -z "$(q "select to_regprocedure('public.zella_export_platform_only(text)')")" ] \
  && ok "the file refuses while a paused export holds copies taken under the old rule, and changes nothing" || bad "paused export: $(grep -m1 ERROR <<< "$out")"
q "update public.business_export_jobs set status = 'failed', claim_token = null where id = '$PJ'; delete from public.business_export_tables where job_id = '$PJ'" > /dev/null   # ended (test data only)
AJ=$(q "select public.zella_export_request('$O', '${U}1', 'Test export approved, not started')"); q "select public.zella_export_decide('$AJ', '${U}2', true, null)" > /dev/null
apply && ok "applies" || { bad "applies"; "${P[@]}" -f "$F" 2>&1 | grep ERROR | head -3; }
apply && ok "applies again (idempotent)" || bad "second apply"
q "update public.business_export_jobs set status = 'failed' where id = '$AJ'" > /dev/null   # the approved export that copied nothing: ended (test data only)
A1=$(q "select md5(pg_get_functiondef('public.zella_export_rows(uuid,uuid,text,text,integer)'::regprocedure))")

n2=$(export_run after "$B")
[ "$(has_model after)" = "0" ] && [ "$n2" -gt 0 ] && ok "after: no exported table carries the model value ($n2 rows exported)" || bad "after: $(has_model after) rows carry it"
[ "$(q "select count(*) from znm_test.out where run = 'after' and (r::text like '%secret-value%' or r::text like '%rec.example%' or r ? 'credentials' or r ? 'recording_url')")" = "0" ] \
  && [ "$(q "select count(*) from znm_test.out where run = 'after' and tbl = 'integrations' and r ->> 'provider' = 'test'")" = "1" ] && ok "secret columns and recording links stay out, as before (the integration row itself is there, with its provider)" || bad "existing exclusions"
# the three tables lose only those columns; every other table's rows are exactly as before
diff=$(q "with w(tbl, col) as (values ('call_insights', 'model'), ('assistant_deliveries', 'problems'), ('agent_config_versions', 'sync_error')),
          b as (select tbl, r - coalesce((select array_agg(col) from w where w.tbl = o.tbl), '{}') r from znm_test.out o where run = 'before' and tbl <> 'audit_logs'),
          a as (select tbl, r from znm_test.out where run = 'after' and tbl <> 'audit_logs')
          select count(*) from ((select * from b except all select * from a) union all (select * from a except all select * from b)) x")
[ "$diff" = "0" ] && ok "every other column and row of the export is unchanged ($(q "select count(*) from znm_test.out where run = 'after' and tbl <> 'audit_logs'") rows compared)" || bad "export changed: $diff rows differ"
[ "$(q "select count(*) from (select r from znm_test.out where run = 'before' and tbl = 'audit_logs' except all select r from znm_test.out where run = 'after' and tbl = 'audit_logs') x")" = "0" ] && ok "audit rows: everything exported before is exported after" || bad "audit rows"
keys=$(q "select string_agg(distinct tbl || ':' || (select string_agg(k, ',' order by k) from jsonb_object_keys(r) k), ' ') from znm_test.out where run = 'after' and tbl in ('call_insights', 'assistant_deliveries', 'agent_config_versions')")
want=$(q "select string_agg(table_name || ':' || cols, ' ' order by table_name) from (select table_name, string_agg(column_name, ',' order by column_name) cols from information_schema.columns
          where table_schema = 'public' and table_name in ('call_insights', 'assistant_deliveries', 'agent_config_versions') and (table_name, column_name) not in (('call_insights', 'model'), ('assistant_deliveries', 'problems'), ('agent_config_versions', 'sync_error'))
          group by table_name) x")
[ "$keys" = "$want" ] && ok "the three tables keep every other column" || bad "columns: $keys | want $want"
[ "$(q "select count(*) from znm_test.out o join public.call_insights i on i.id = (o.r ->> 'id')::uuid where o.run = 'after' and o.tbl = 'call_insights' and o.r = to_jsonb(i) - 'model'")" = "1" ] && ok "a call insight is exported whole, less the model" || bad "insight row"
[ "$(q "select count(*) from znm_test.out o join public.assistant_deliveries d on d.id = (o.r ->> 'id')::bigint where o.run = 'after' and o.tbl = 'assistant_deliveries' and o.r = to_jsonb(d) - 'problems'")" = "1" ] && ok "a delivery record is exported whole, less its platform diagnostics" || bad "delivery row"
[ "$(q "select count(*) from znm_test.out o join public.agent_config_versions v on v.id = (o.r ->> 'id')::uuid where o.run = 'after' and o.tbl = 'agent_config_versions' and o.r = to_jsonb(v) - 'sync_error' and o.r ->> 'sync_status' = 'failed'")" = "1" ] && ok "a receptionist version is exported whole (its sync status too), less the error text" || bad "version row"

# another business: its own rows, the same rule, nothing of B's; B's export has nothing of O's
export_run other "$O" > /dev/null
[ "$(has_model other)" = "0" ] && [ "$(q "select count(*) from znm_test.out where run = 'other' and tbl = 'call_insights' and r ->> 'summary' = 'Insight O'")" = "1" ] \
  && [ "$(q "select count(*) from znm_test.out where run = 'other' and (r::text like '%Insight B%' or r::text like '%Model Export Studio%' or r::text like '%Customer B%')")" = "0" ] \
  && [ "$(q "select count(*) from znm_test.out where run = 'after' and (r::text like '%Insight O%' or r::text like '%Other Model Studio%' or r::text like '%Customer O%')")" = "0" ] \
  && ok "another business's export has its own rows under the same rule, and the two never mix" || bad "other business"
[ "$(q "select count(*) from public.call_insights where model = '$M'")" = "2" ] && ok "the stored rows keep their model value (only the export leaves it out)" || bad "stored rows changed"

# the rule holds for a table added later: a column named for an AI model or provider is withheld without a new list entry
q "create table public.znm_future_notes (id uuid primary key default gen_random_uuid(), business_id uuid not null references public.businesses(id), note text, llm_provider text, ai_model text, voice_model text, stt_model text, tts_model text, car_model text);
   insert into public.znm_future_notes (business_id, note, llm_provider, ai_model, voice_model, stt_model, tts_model, car_model) values ('$B', 'Future note', 'test-provider-x', '$M', '$M', '$M', '$M', 'Test Coupe')" > /dev/null
export_run future "$B" > /dev/null
# voice_model, stt_model and tts_model too (CodeAnt, PR #283); a business's own model column (a car's) stays
[ "$(q "select count(*) from znm_test.out where run = 'future' and tbl = 'znm_future_notes' and r ->> 'note' = 'Future note' and r ->> 'car_model' = 'Test Coupe' and not (r ?| array['llm_provider', 'ai_model', 'voice_model', 'stt_model', 'tts_model'])")" = "1" ] && [ "$(has_model future)" = "0" ] \
  && ok "a future table's llm_provider, ai_model, voice_model, stt_model and tts_model columns are withheld; car_model stays" || bad "future table: $(q "select r::text from znm_test.out where run = 'future' and tbl = 'znm_future_notes'")"
q "drop table public.znm_future_notes" > /dev/null
# guard for later changes: every column of an exported table whose name mentions model or llm is withheld (none allowed)
left=$(q "select string_agg(c.table_name || '.' || c.column_name, ', ') from information_schema.columns c
          where c.table_schema = 'public' and c.table_name = any (public.zella_export_tables()) and c.column_name ~* '(model|llm)'
            and not (c.column_name = any (public.zella_export_platform_only(c.table_name)))" 2>&1 || echo "QUERY_FAILED")
[ -z "$left" ] && ok "every exported column named for a model or llm is withheld" || bad "not withheld: $left"
g=$(q "select (has_function_privilege('authenticated', 'public.zella_export_platform_only(text)', 'execute') or has_function_privilege('anon', 'public.zella_export_platform_only(text)', 'execute') or has_function_privilege('public', 'public.zella_export_platform_only(text)', 'execute'))::text")
[ "$g" = "false" ] && ok "only the server may call the new function" || bad "grants: $g"
[ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_export_no_model' and definition_md5 = '$ORIG_ROWS'")" = "1" ] && ok "the exporter's production version is archived" || bad "archive"

# rollback: twice, exactly production's exporter again (the model comes back into the export, as before)
"${RBRUN[@]}" > /dev/null 2>&1 && "${RBRUN[@]}" > /dev/null 2>&1 && ok "rollback runs twice" || bad "rollback: $("${RBRUN[@]}" 2>&1 | grep ERROR | head -1)"
[ "$(q "select md5(pg_get_functiondef('public.zella_export_rows(uuid,uuid,text,text,integer)'::regprocedure))")" = "$ORIG_ROWS" ] \
  && [ -z "$(q "select to_regprocedure('public.zella_export_platform_only(text)')")" ] && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_export_no_model'")" = "0" ] \
  && [ "$(q "select (has_function_privilege('service_role', 'public.zella_export_rows(uuid,uuid,text,text,integer)', 'execute') and not has_function_privilege('authenticated', 'public.zella_export_rows(uuid,uuid,text,text,integer)', 'execute'))::text")" = "true" ] \
  && ok "the rollback restores the exporter exactly (definition and grants) and removes the new function and archive row" || bad "after rollback"
export_run rolledback "$B" > /dev/null
[ "$(has_model rolledback)" -ge 3 ] && ok "after the rollback the export is as before (the model is back)" || bad "rolled back export: $(has_model rolledback)"
apply && [ "$(q "select md5(pg_get_functiondef('public.zella_export_rows(uuid,uuid,text,text,integer)'::regprocedure))")" = "$A1" ] && ok "applies again after the rollback, to the same version" || bad "reapply"
# the rollback with the exporter missing refuses and keeps the archived original (CodeAnt, PR #283): nothing is dropped
# or deleted, so the exporter can still be restored
q "begin; alter function public.zella_export_rows(uuid,uuid,text,text,integer) rename to zella_export_rows_aside; commit;" > /dev/null
out=$("${RBRUN[@]}" 2>&1); [[ "$out" == *ROLLBACK_DRIFT* ]] && [ -n "$(q "select to_regprocedure('public.zella_export_platform_only(text)')")" ] \
  && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_export_no_model'")" = 1 ] \
  && ok "the rollback refuses when the exporter is missing, and keeps the archived original and the new function" || bad "missing exporter: $out"
q "alter function public.zella_export_rows_aside(uuid,uuid,text,text,integer) rename to zella_export_rows" > /dev/null
# drift: a changed exporter stops the file and the rollback, and nothing changes
q "create or replace function public.zella_export_rows(p_id uuid, p_token uuid, p_table text, p_after text, p_limit integer) returns jsonb language sql security definer set search_path = public as \$f\$ select null::jsonb \$f\$" > /dev/null
out=$("${P[@]}" -f "$F" 2>&1); [[ "$out" == *VERSION_MISMATCH* ]] && ok "a changed exporter stops the file" || bad "drift: $out"
out=$("${RBRUN[@]}" 2>&1); [[ "$out" == *ROLLBACK_DRIFT* ]] && [ -n "$(q "select to_regprocedure('public.zella_export_platform_only(text)')")" ] && ok "and stops the rollback, changing nothing" || bad "rollback drift: $out"
echo
[ $fails -eq 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
