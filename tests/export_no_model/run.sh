#!/usr/bin/env bash
# sql/zella_export_no_model.sql on an ISOLATED copy of production's schema (tests/lib/build_live.sh), never production
# (QA-1). Made up businesses and a made up model value only (SEC-4, AI-19: test-model-x; never a real model name).
# Owner decision D-96: the AI model name never reaches a business's export.
# Checks: before, a whole business export carries the model value (the gap: call_insights.model, and the platform
# diagnostics in assistant_deliveries.problems and agent_config_versions.sync_error); applies, and applies again; after,
# no exported table carries it; secret columns and recording links stay out; every other table's rows are exactly what they were before (same columns, same values),
# and the three tables lose only those columns; another business's export is unaffected and never mixes in; a column a
# future table adds with an AI model or provider name (llm_provider) is withheld by the same rule, while a business's
# own column such as car_model stays; a tripwire over today's exported tables: any of their columns whose name mentions
# model or llm must be withheld by the exact patterns of zella_export_platform_only (today none is a business's own, so
# a new one fails this check until someone decides); only the server may call the new function; the file
# refuses another isolation level, a running export (EXPORT_RUNNING), a ready export the old exporter made that can
# still be downloaded (EXPORT_READY) and a changed exporter; the rollback refuses a running export and a missing
# exporter, keeping the archived original; the rollback runs twice, restores the exporter exactly (and the model comes
# back into the export, as before), refuses drift; the archive pairing (a stored md5 or text that isn't production's,
# a missing row) stops the rollback and a re-run; the file applies again after it. The template name is claimed whether
# or not it exists; a failed build's databases are recorded and dropped; a database this run made but could not drop
# fails the run (tests/export_no_model/claim_test.sh checks all three, CodeAnt nitpick on #283).
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# Test databases (handoff rule 8): run-unique names by default, the database and the template build_live keeps (never
# the shared zlive). Both names are claimed for the whole run by the inline claim below (a second run with the same name
# refuses at once); a database that already exists is refused, never rebuilt; this run drops only what it made, each
# checked by the OID it recorded, normally while it still holds the claim (if the claim session has ended, the run fails
# and only databases with their recorded OID are dropped). CodeAnt on #283, run.sh:75: the old cleanup checked the OID
# and then dropped by name, and kept a replaced database without failing. PostgreSQL drops a database only by name, so
# the claim held through the drop is what keeps a run that claims names first from replacing it in between. A template passed in ZPG_TEMPLATE that
# already exists is used, never dropped, and refused when it is stale (as #292), as build_live would rebuild it.
# tests/export_no_model/claim_test.sh checks all of this.
DB=${DB:-zenm_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zenm_tpl_$$_$RANDOM}
# Test database names claimed for the whole run (handoff rule 8). Inline copy of #740's tests/lib/name_claim.sh (not
# merged yet; switch to ". tests/lib/name_claim.sh" once it is): the isolation check first; the database and template
# names claimed with a session advisory lock whether or not they exist; a failed lookup refuses; the OIDs recorded
# after every build, a failed one included; only what this run made is dropped, by its OID; a failed drop or fingerprint
# fails the run. ZELLA_NAME_CLAIMED and ZELLA_NAME_CLAIM_PID are exported for tests/lib/build_live.sh.
ZCLAIM_REPO=$REPO
. "$ZCLAIM_REPO/tests/lib/isolated_guard.sh"
ZCLAIM_READY=0; ZCLAIM_DB=""; ZCLAIM_TPL=""; ZCLAIM_TPL_NEW=0; ZCLAIM_DB_OID=""; ZCLAIM_TPL_OID=""; ZCLAIM_BACKEND=""; ZCLAIM_STATUS=""
ZCLAIM_FAILS=""; ZCLAIM_ERR=/dev/null   # made by zclaim_init
# the claims a session (pid) holds among the given quoted names: one row per name held, as tests/lib/build_live.sh checks
zclaim_held_sql() { local pid=$1; shift; local IFS=,
  echo "select v.n from (values ($(printf '%s' "$*" | sed 's/,/), (/g'))) v(n) cross join lateral (select hashtextextended('zella_test_db:' || v.n, 0) k) x
    join pg_locks l on l.locktype = 'advisory' and l.granted and l.pid = $pid and l.objsubid = 1
     and l.classid = ((x.k >> 32) & 4294967295)::oid and l.objid = (x.k & 4294967295)::oid"; }
zclaim_psql() { psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres "$@"; }
zclaim_fail() { [ -z "$ZCLAIM_FAILS" ] || echo "$*" >> "$ZCLAIM_FAILS"; echo "FAIL $*"; }
zclaim_oid() { zclaim_psql -c "select oid from pg_database where datname = '$1'"; }   # fails when the lookup failed
zclaim_ask() {   # one statement on the claim session; prints its one-line answer, or fails when the session didn't answer
  local got=""
  { echo "$1" >&"${ZCLAIM_LK[1]}"; } 2> /dev/null || return 1
  read -r -t 10 got <&"${ZCLAIM_LK[0]}" 2> /dev/null || return 1
  printf '%s' "$got"; }
zclaim_alive() {   # the claim session answers and still holds both names
  [ -n "$ZCLAIM_BACKEND" ] && kill -0 "$ZCLAIM_LK_PID" 2> /dev/null || return 1
  [ "$(zclaim_ask "select count(*) from ($(zclaim_held_sql "pg_backend_pid()" "'$ZCLAIM_DB'" "'$ZCLAIM_TPL'")) h;")" = 2 ]
}
zclaim_check() {
  zclaim_alive && return 0
  unset ZELLA_NAME_CLAIMED ZELLA_NAME_CLAIM_PID
  zclaim_fail "the session holding this run's name claims has ended; nothing more is built (another run may now own $ZCLAIM_DB)"
  exit 1; }
zclaim_init() {   # database, template
  ZCLAIM_DB=$1; ZCLAIM_TPL=$2
  local n o
  for n in "$ZCLAIM_DB" "$ZCLAIM_TPL"; do
    [[ "$n" =~ ^z[a-z0-9_]{1,40}$ ]] || { echo "REFUSED: database name '$n' (z, then lower case letters, digits and _)"; exit 1; }
  done
  [ "$ZCLAIM_DB" != "$ZCLAIM_TPL" ] || { echo "REFUSED: the database and the template must differ"; exit 1; }
  # the isolated test server only, before any connection of this run (CodeAnt on #740)
  for n in "$ZCLAIM_DB" "$ZCLAIM_TPL"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1; done
  ZCLAIM_FAILS=$(mktemp); ZCLAIM_ERR=$(mktemp)
  trap zclaim_cleanup EXIT
  coproc ZCLAIM_LK { exec psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres 2> "$ZCLAIM_ERR"; }
  ZCLAIM_LK_PID=$ZCLAIM_LK_PID
  ZCLAIM_BACKEND=$(zclaim_ask "select pg_backend_pid();") && [[ "$ZCLAIM_BACKEND" =~ ^[0-9]+$ ]] \
    || { ZCLAIM_BACKEND=""; echo "REFUSED: could not open the claim session to the test server ($ZPG_HOST port $ZPG_PORT): $(head -3 "$ZCLAIM_ERR")"; exit 1; }
  for n in "$ZCLAIM_DB" "$ZCLAIM_TPL"; do
    o=$(zclaim_ask "select pg_try_advisory_lock(hashtextextended('zella_test_db:' || '$n', 0));") \
      || { echo "REFUSED: the claim session stopped answering while claiming $n: $(head -3 "$ZCLAIM_ERR")"; exit 1; }
    [ "$o" = t ] || { echo "REFUSED: another run is using the name $n (choose another name)"; exit 1; }
  done
  o=$(zclaim_oid "$ZCLAIM_DB") || { echo "REFUSED: could not check whether database $ZCLAIM_DB exists; nothing was dropped or made"; exit 1; }
  [ -z "$o" ] || { echo "REFUSED: database $ZCLAIM_DB already exists; this run uses only a database it makes (choose another name)"; exit 1; }
  o=$(zclaim_oid "$ZCLAIM_TPL") || { echo "REFUSED: could not check whether database $ZCLAIM_TPL exists; nothing was dropped or made"; exit 1; }
  ZCLAIM_TPL_NEW=0; [ -z "$o" ] && ZCLAIM_TPL_NEW=1
  export ZELLA_NAME_CLAIMED="$ZCLAIM_DB $ZCLAIM_TPL" ZELLA_NAME_CLAIM_PID=$ZCLAIM_BACKEND
  ZCLAIM_READY=1   # both names held and checked: from here on, cleanup drops what this run makes
}
zclaim_record() {   # the OIDs of what this run made, as they are now (a failed lookup records nothing)
  local o
  o=$(zclaim_oid "$ZCLAIM_DB") && ZCLAIM_DB_OID=$o
  if [ "$ZCLAIM_TPL_NEW" = 1 ]; then o=$(zclaim_oid "$ZCLAIM_TPL") && ZCLAIM_TPL_OID=$o; fi
  return 0; }
zclaim_build() {   # build_live.sh for this run's database; its result, with the OIDs recorded either way
  zclaim_check
  ZPG_TEMPLATE=$ZCLAIM_TPL "$ZCLAIM_REPO/tests/lib/build_live.sh" "$ZCLAIM_DB" "$@"; local rc=$?
  zclaim_record
  return $rc; }
zclaim_drop() {   # name, recorded OID, may look up by name (1 when this run claimed it before it existed)
  local o; o=$(zclaim_oid "$1") || { zclaim_fail "cleanup: $1 could not be checked; it is kept"; return; }
  [ -n "$o" ] || return 0
  if [ -z "$2" ]; then
    [ "$3" = 1 ] || { zclaim_fail "cleanup: $1 has no recorded OID from this run; it is kept"; return; }
  elif [ "$o" != "$2" ]; then
    zclaim_fail "cleanup: $1 is not the database this run made (OID $o, made $2); it is kept"; return
  fi
  zclaim_psql -c "drop database \"$1\" with (force)" > /dev/null 2>&1 \
    || { zclaim_fail "cleanup: $1 could not be dropped; drop it by this exact name"; return; }
  # gone only when the lookup itself succeeded and found nothing: a failed lookup never reads as "dropped"
  o=$(zclaim_oid "$1") || { zclaim_fail "cleanup: $1 could not be checked after the drop; check it by this exact name"; return; }
  [ -z "$o" ] || zclaim_fail "cleanup: $1 is still there after the drop; drop it by this exact name"; }
zclaim_cleanup() {
  local rc=${ZCLAIM_STATUS:-$?} alive=0
  [ "$ZCLAIM_READY" = 1 ] && zclaim_alive && alive=1
  if [ "$ZCLAIM_READY" = 1 ] && [ "${KEEP:-}" != 1 ]; then
    [ "$alive" = 1 ] || zclaim_fail "the session holding this run's name claims ended before cleanup; only databases with a recorded OID are dropped"
    zclaim_drop "$ZCLAIM_DB" "$ZCLAIM_DB_OID" "$alive"
    [ "$ZCLAIM_TPL_NEW" = 1 ] && zclaim_drop "$ZCLAIM_TPL" "$ZCLAIM_TPL_OID" "$alive"
  fi
  declare -F zclaim_on_exit > /dev/null && { zclaim_on_exit || zclaim_fail "the run's own cleanup failed"; }
  kill "${ZCLAIM_LK_PID:-}" 2> /dev/null
  [ -n "$ZCLAIM_FAILS" ] && [ -s "$ZCLAIM_FAILS" ] && rc=1
  [ -n "$ZCLAIM_FAILS" ] && rm -f "$ZCLAIM_FAILS" "$ZCLAIM_ERR"
  exit "$rc"; }
zclaim_init "$DB" "$ZPG_TEMPLATE"; export ZPG_TEMPLATE
# a passed-in template that exists is used, never rebuilt (CodeAnt nitpick on #285 and #292): build_live drops and
# rebuilds a template whose fingerprint (its comment: the md5 of the baseline, sql/MANIFEST and every file it lists, as
# build_live computes it) is not the current inputs', so a stale one is refused here, before any build, and left as it is
if [ "$ZCLAIM_TPL_NEW" = 0 ]; then
  ZIN=("$REPO"/sql/baseline/*.sql "$REPO/sql/MANIFEST")
  while read -r f; do ZIN+=("$REPO/sql/$f.sql"); done < <(sed -e 's/#.*//' -e 's/[[:space:]]//g' "$REPO/sql/MANIFEST" | grep -v '^$')
  want=$(cat "${ZIN[@]}" | md5sum | cut -c1-12) || { echo "REFUSED: could not compute the build inputs' fingerprint"; exit 1; }
  have=$(zclaim_psql -c "select shobj_description(oid, 'pg_database') from pg_database where datname = '$ZPG_TEMPLATE'") \
    || { echo "REFUSED: could not read the template's fingerprint; nothing was dropped or made"; exit 1; }
  [ "$have" = "$want" ] || { echo "REFUSED: the template $ZPG_TEMPLATE is stale (fingerprint '$have', the inputs are $want); build_live would rebuild it, so it is left as it is (set ZPG_TEMPLATE to a new name)"; exit 1; }
fi
# a build that fails may already have made the database or the template: zclaim_build records them by OID either way,
# so the cleanup drops them (CodeAnt nitpick on #283)
zclaim_build || { echo "FAIL build"; exit 1; }
[ -n "$ZCLAIM_DB_OID" ] || { echo "FAIL the database's OID was not recorded; $DB is kept"; exit 1; }
# a template this run made but couldn't record would be left behind by a passing run (CodeAnt nitpick on #740)
[ "$ZCLAIM_TPL_NEW" = 0 ] || [ -n "$ZCLAIM_TPL_OID" ] || { echo "FAIL the template's OID was not recorded; $ZPG_TEMPLATE is kept (drop it by hand)"; exit 1; }
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
F="$REPO/sql/zella_export_no_model.sql"; RB="$REPO/sql/rollback/zella_export_no_model_rollback.sql"
RBRUN=("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q)
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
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
# the export made before (ready, 7 days to download) came from the old exporter: while it can still be downloaded the
# file refuses (EXPORT_READY, CodeAnt P1 on #283), changing nothing; once it has expired, it applies
NOW_STATE="select md5(pg_get_functiondef('public.zella_export_rows(uuid,uuid,text,text,integer)'::regprocedure)) || '/' || coalesce(to_regprocedure('public.zella_export_platform_only(text)')::text, '-') || '/' || (select count(*) from public.zella_function_archive where migration = 'zella_export_no_model')"
expire_ready() { q "update public.business_export_jobs set expires_at = now() - interval '1 minute' where status = 'ready' and expires_at > now()" > /dev/null; }   # their 7 days are over (test data only)
[ "$(q "select count(*) from public.business_export_jobs where status = 'ready' and expires_at > now()")" -ge 1 ] || bad "fixture: a ready export from before"
out=$("${P[@]}" -f "$F" 2>&1); [[ "$out" == *EXPORT_READY* ]] && [ "$(q "$NOW_STATE")" = "$ORIG_ROWS/-/0" ] \
  && ok "the file refuses while an export the old exporter made can still be downloaded (EXPORT_READY), and changes nothing" || bad "ready export: $(grep -m1 ERROR <<< "$out")"
expire_ready
apply && ok "applies" || { bad "applies"; "${P[@]}" -f "$F" 2>&1 | grep ERROR | head -3; }
apply && ok "applies again (idempotent)" || bad "second apply"
q "update public.business_export_jobs set status = 'failed' where id = '$AJ'" > /dev/null   # the approved export that copied nothing: ended (test data only)
A1=$(q "select md5(pg_get_functiondef('public.zella_export_rows(uuid,uuid,text,text,integer)'::regprocedure))")

n2=$(export_run after "$B")
[ "$(has_model after)" = "0" ] && [ "$n2" -gt 0 ] && ok "after: no exported table carries the model value ($n2 rows exported)" || bad "after: $(has_model after) rows carry it"
apply && [ "$(q "$NOW_STATE")" = "$A1/zella_export_platform_only(text)/1" ] && ok "a re-run doesn't wait for a ready export made under the new rule" || bad "re-run with a new rule export: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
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
# tripwire for later changes, over today's exported tables only (zella_export_tables()): each column whose name mentions
# model or llm must be one zella_export_platform_only withholds by its exact patterns. A business's own column such as
# car_model is kept by those patterns (the future table case above), so one added to an exported table fails this check
# until someone decides whether it is the business's own
left=$(q "select string_agg(c.table_name || '.' || c.column_name, ', ') from information_schema.columns c
          where c.table_schema = 'public' and c.table_name = any (public.zella_export_tables()) and c.column_name ~* '(model|llm)'
            and not (c.column_name = any (public.zella_export_platform_only(c.table_name)))" 2>&1 || echo "QUERY_FAILED")
[ -z "$left" ] && ok "tripwire: no column of today's exported tables that mentions model or llm escapes zella_export_platform_only" || bad "not withheld: $left"
g=$(q "select (has_function_privilege('authenticated', 'public.zella_export_platform_only(text)', 'execute') or has_function_privilege('anon', 'public.zella_export_platform_only(text)', 'execute') or has_function_privilege('public', 'public.zella_export_platform_only(text)', 'execute'))::text")
[ "$g" = "false" ] && ok "only the server may call the new function" || bad "grants: $g"
[ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_export_no_model' and definition_md5 = '$ORIG_ROWS'")" = "1" ] && ok "the exporter's production version is archived" || bad "archive"

# the rollback refuses while an export is running (it reads tables one at a time, so a changed exporter mid-export would
# mix the two rules in one export; CodeAnt P2 on #283), changing nothing
RJ2=$(q "select public.zella_export_request('$O', '${U}1', 'Test export running at rollback')"); q "select public.zella_export_decide('$RJ2', '${U}2', true, null)" > /dev/null
[ "$(q "select public.zella_export_claim() ->> 'id'")" = "$RJ2" ] || bad "fixture: the running export at rollback"
out=$("${RBRUN[@]}" 2>&1); [[ "$out" == *EXPORT_RUNNING* ]] && [ "$(q "$NOW_STATE")" = "$A1/zella_export_platform_only(text)/1" ] \
  && ok "the rollback refuses while an export is running (EXPORT_RUNNING), and changes nothing" || bad "rollback with a running export: $out"
q "update public.business_export_jobs set status = 'failed', claim_token = null where id = '$RJ2'; delete from public.business_export_tables where job_id = '$RJ2'" > /dev/null   # ended (test data only)
# rollback: twice, exactly production's exporter again (the model comes back into the export, as before)
"${RBRUN[@]}" > /dev/null 2>&1 && "${RBRUN[@]}" > /dev/null 2>&1 && ok "rollback runs twice" || bad "rollback: $("${RBRUN[@]}" 2>&1 | grep ERROR | head -1)"
[ "$(q "select md5(pg_get_functiondef('public.zella_export_rows(uuid,uuid,text,text,integer)'::regprocedure))")" = "$ORIG_ROWS" ] \
  && [ -z "$(q "select to_regprocedure('public.zella_export_platform_only(text)')")" ] && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_export_no_model'")" = "0" ] \
  && [ "$(q "select (has_function_privilege('service_role', 'public.zella_export_rows(uuid,uuid,text,text,integer)', 'execute') and not has_function_privilege('authenticated', 'public.zella_export_rows(uuid,uuid,text,text,integer)', 'execute'))::text")" = "true" ] \
  && ok "the rollback restores the exporter exactly (definition and grants) and removes the new function and archive row" || bad "after rollback"
export_run rolledback "$B" > /dev/null
[ "$(has_model rolledback)" -ge 3 ] && ok "after the rollback the export is as before (the model is back)" || bad "rolled back export: $(has_model rolledback)"
out=$("${P[@]}" -f "$F" 2>&1); [[ "$out" == *EXPORT_READY* ]] && [ "$(q "$NOW_STATE")" = "$ORIG_ROWS/-/0" ] \
  && ok "after the rollback, the ready export the old exporter made stops a re-apply too (EXPORT_READY)" || bad "ready after rollback: $(grep -m1 ERROR <<< "$out")"
expire_ready
apply && [ "$(q "select md5(pg_get_functiondef('public.zella_export_rows(uuid,uuid,text,text,integer)'::regprocedure))")" = "$A1" ] && ok "applies again after the rollback, to the same version" || bad "reapply"
# the archive pairing (the rollback hardening, as #291's and #740's): the archived exporter is run only when its stored
# md5 and the md5 of its text are both production's; a missing row is ROLLBACK_ARCHIVE_MISSING; a re-run of the file
# checks the same pair. Nothing changes.
AW="where migration = 'zella_export_no_model'"; APPLIED="$A1/zella_export_platform_only(text)/1"
q "update public.zella_function_archive set definition_md5 = md5('x') $AW" > /dev/null
out=$("${RBRUN[@]}" 2>&1); [[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(q "$NOW_STATE")" = "$APPLIED" ] && ok "the rollback refuses an archive row whose stored md5 isn't production's, changing nothing" || bad "archive md5: $out"
out=$("${P[@]}" -f "$F" 2>&1); [[ "$out" == *VERSION_MISMATCH* ]] && [ "$(q "$NOW_STATE")" = "$APPLIED" ] && ok "a re-run refuses it too, changing nothing" || bad "re-run archive md5: $out"
q "update public.zella_function_archive set definition_md5 = '$ORIG_ROWS', definition = definition || ' ' $AW" > /dev/null
out=$("${RBRUN[@]}" 2>&1); [[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(q "$NOW_STATE")" = "$APPLIED" ] && ok "the rollback refuses an archived text that isn't production's, changing nothing" || bad "archive text: $out"
out=$("${P[@]}" -f "$F" 2>&1); [[ "$out" == *VERSION_MISMATCH* ]] && [ "$(q "$NOW_STATE")" = "$APPLIED" ] && ok "a re-run refuses it too, changing nothing" || bad "re-run archive text: $out"
q "update public.zella_function_archive set definition = left(definition, length(definition) - 1) $AW" > /dev/null
q "create table znm_test.arch as select * from public.zella_function_archive $AW; delete from public.zella_function_archive $AW" > /dev/null
out=$("${RBRUN[@]}" 2>&1); [[ "$out" == *ROLLBACK_ARCHIVE_MISSING* ]] && [ "$(q "$NOW_STATE")" = "$A1/zella_export_platform_only(text)/0" ] && ok "the rollback with no archive row: ROLLBACK_ARCHIVE_MISSING, changing nothing" || bad "archive missing: $out"
out=$("${P[@]}" -f "$F" 2>&1); [[ "$out" == *VERSION_MISMATCH* ]] && [ "$(q "$NOW_STATE")" = "$A1/zella_export_platform_only(text)/0" ] && ok "a re-run with no archive row refuses, changing nothing" || bad "re-run archive missing: $out"
q "insert into public.zella_function_archive select * from znm_test.arch; drop table znm_test.arch" > /dev/null
[ "$(q "$NOW_STATE")" = "$APPLIED" ] && apply && [ "$(q "$NOW_STATE")" = "$APPLIED" ] && ok "with the paired archive back, a re-run passes and changes nothing" || bad "archive restored: $(q "$NOW_STATE")"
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
# the run's own databases are dropped before the summary, under the claim, so a drop that fails, or a database replaced
# under the name and kept, is counted (the exit cleanup then finds nothing left to drop)
ZALIVE=0; zclaim_alive && ZALIVE=1
[ "$ZALIVE" = 1 ] || zclaim_fail "the session holding this run's name claims ended before cleanup; only databases with a recorded OID are dropped"
zclaim_drop "$DB" "$ZCLAIM_DB_OID" "$ZALIVE"
[ "$ZCLAIM_TPL_NEW" = 1 ] && zclaim_drop "$ZPG_TEMPLATE" "$ZCLAIM_TPL_OID" "$ZALIVE"
[ -s "$ZCLAIM_FAILS" ] && bad "cleanup: a database this run made could not be dropped, or its name was kept"
echo; echo "$passes passed, $fails failed"
[ $fails -eq 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
