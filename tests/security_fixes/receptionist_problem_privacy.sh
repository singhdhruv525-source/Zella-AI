#!/usr/bin/env bash
# sql/zella_receptionist_problem_privacy.sql on an ISOLATED copy of production's schema (never production). Test data only.
# Owner decision 5 Dec 2026 (D-107): a business never receives the technical reason its AI receptionist couldn't be
# served or synced (agent_config_versions.sync_error, assistant_deliveries.problems; it can quote AI model settings,
# D-96). Members keep the status flag (sync_status, when the last problem happened); server code (the admin pages through
# owner-provision-business) keeps the reason.
# Checks: the member cases fail without the file (the gap); the file applies, and applies again; owner and manager can't
# read sync_error but still read every other column; staff likewise; another business's owner sees no row and is refused
# the status; the status gives members the flag without the reason, server code both; rollback (twice, through
# sql/rollback/run.sh) restores the function, its grants and the table's grants exactly; the file refuses a changed
# function, a changed column list and a non read committed transaction; the rollback refuses a changed function.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZTEST_DB:-zrecerr_t_$$}   # one database per run, created here and dropped at the end by this exact name
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "create database $DB" > /dev/null 2>&1 \
  || { echo "REFUSED: database $DB already exists (or could not be created); this test only uses a database it creates itself" >&2; exit 1; }
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
bash "$REPO/tests/lib/build_live.sh" "$DB" || { echo "FAIL build"; exit 1; }
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
apply() { "${P[@]}" -f "$REPO/sql/zella_receptionist_problem_privacy.sql" 2>&1; }
rollback() { "$REPO/sql/rollback/run.sh" "$REPO/sql/rollback/zella_receptionist_problem_privacy_rollback.sql" \
  -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
as() { local c
  case "$1" in
    service) c="set local request.jwt.claims = '{\"role\":\"service_role\"}'; set local role service_role;";;
    anon) c="set local request.jwt.claims = '{\"role\":\"anon\"}'; set local role anon;";;
    *) c="set local request.jwt.claims = '{\"role\":\"authenticated\",\"sub\":\"$1\",\"aal\":\"aal2\"}'; set local role authenticated;";;
  esac
  "${P[@]}" -c "begin; $c $2; commit;" 2>&1; }
FN="'public.zella_assistant_delivery_status(uuid)'::regprocedure"
state() { "${P[@]}" -c "select md5(pg_get_functiondef($FN)), proacl, proowner from pg_proc where oid = $FN" \
  -c "select relacl from pg_class where oid = 'public.agent_config_versions'::regclass" \
  -c "select string_agg(attname || '=' || coalesce(attacl::text, '-'), ',' order by attnum) from pg_attribute where attrelid = 'public.agent_config_versions'::regclass and attnum > 0 and not attisdropped"; }

O1=a7000000-0000-0000-0000-000000000001; M1=a7000000-0000-0000-0000-000000000002; S1=a7000000-0000-0000-0000-000000000003
O2=a7000000-0000-0000-0000-000000000004
B1=e7000000-0000-0000-0000-000000000001; B2=e7000000-0000-0000-0000-000000000002
TECH1='Test sync error: model setting test-model-a missing'; TECH2='Test sync error: business two'
"${P[@]}" > /dev/null <<SQL || { echo "FAIL fixtures"; exit 1; }
insert into auth.users (id, email, email_confirmed_at) values
  ('$O1', 'owner1@example.com', now()), ('$M1', 'manager1@example.com', now()), ('$S1', 'staff1@example.com', now()),
  ('$O2', 'owner2@example.com', now());
insert into public.businesses (id, name, industry_id, onboarding_status) values
  ('$B1', 'Test Business One', (select id from public.industries where slug = 'salon'), 'active'),
  ('$B2', 'Test Business Two', (select id from public.industries where slug = 'salon'), 'active');
insert into public.business_members (business_id, user_id, role, status) values
  ('$B1', '$O1', 'owner', 'active'), ('$B1', '$M1', 'manager', 'active'), ('$B1', '$S1', 'staff', 'active'),
  ('$B2', '$O2', 'owner', 'active');
insert into public.ai_agents (id, business_id, name, agent_type, status, is_default) values
  ('e8000000-0000-0000-0000-000000000001', '$B1', 'Receptionist', 'receptionist', 'active', true),
  ('e8000000-0000-0000-0000-000000000002', '$B2', 'Receptionist', 'receptionist', 'active', true);
insert into public.agent_config_versions (id, business_id, agent_id, version, config, status, sync_status, sync_error, published_at) values
  ('e9000000-0000-0000-0000-000000000001', '$B1', 'e8000000-0000-0000-0000-000000000001', 1, '{}', 'superseded', 'live', null, now() - interval '9 days'),
  ('e9000000-0000-0000-0000-000000000002', '$B1', 'e8000000-0000-0000-0000-000000000001', 2, '{}', 'published', 'failed', '$TECH1', now() - interval '1 day'),
  ('e9000000-0000-0000-0000-000000000003', '$B2', 'e8000000-0000-0000-0000-000000000002', 1, '{}', 'published', 'failed', '$TECH2', now() - interval '1 day');
insert into public.assistant_deliveries (business_id, version_id, provider_call_id, outcome, problems, created_at) values
  ('$B1', 'e9000000-0000-0000-0000-000000000002', 'test-call-1', 'not_ready', '["$TECH1"]', now() - interval '1 hour'),
  ('$B2', 'e9000000-0000-0000-0000-000000000003', 'test-call-2', 'not_ready', '["$TECH2"]', now() - interval '1 hour');
SQL

ST="select concat_ws('|', s -> 'version' ->> 'sync_status', coalesce(s -> 'version' ->> 'sync_error', '-'), (s -> 'last_problem' ->> 'at') is not null, coalesce(s -> 'last_problem' ->> 'problems', '-')) from public.zella_assistant_delivery_status('$B1') s"
# the member cases: each prints PASS or FAIL; $1 = "before" (the gap) or "after"
members() {
  local v
  for who in "owner:$O1" "manager:$M1" "staff:$S1"; do
    v=$(as "${who#*:}" "select sync_error from public.agent_config_versions where business_id = '$B1' and status = 'published'")
    [[ "$v" == *"permission denied"* ]] && ok "$1: ${who%%:*} can't read sync_error" || bad "$1: ${who%%:*} read sync_error: $v"
    v=$(as "${who#*:}" "select string_agg(concat_ws('|', version, status, sync_status, coalesce(validation_errors::text, 'none') <> '', published_at is not null), ',' order by version) from public.agent_config_versions where business_id = '$B1'")
    [ "$v" = '1|superseded|live|t|t,2|published|failed|t|t' ] && ok "$1: ${who%%:*} still reads every other column, sync_status included" || bad "$1: ${who%%:*} columns: $v"
  done
  v=$(as "$O1" "select count(*) from public.agent_config_versions where business_id = '$B2'")
  [ "$v" = 0 ] && ok "$1: business one's owner sees no row of business two" || bad "$1: cross business rows: $v"
  v=$(as "$O2" "select count(*) from public.agent_config_versions where business_id = '$B1'")
  [ "$v" = 0 ] && ok "$1: business two's owner sees no row of business one" || bad "$1: cross business rows: $v"
  for who in "owner:$O1" "manager:$M1"; do
    v=$(as "${who#*:}" "$ST")
    [ "$v" = 'failed|-|t|-' ] && ok "$1: ${who%%:*}'s status has the flag and when, never the reason" || bad "$1: ${who%%:*} status: $v"
  done
  v=$(as "$S1" "$ST"); [[ "$v" == *NOT_ALLOWED* ]] && ok "$1: staff are refused the status" || bad "$1: staff status: $v"
  v=$(as "$O2" "$ST"); [[ "$v" == *NOT_ALLOWED* ]] && ok "$1: another business's owner is refused the status" || bad "$1: other owner status: $v"
  v=$(as anon "$ST"); [[ "$v" == *"permission denied"* || "$v" == *NOT_ALLOWED* ]] && ok "$1: anonymous is refused" || bad "$1: anon: $v"
  v=$(as anon "select sync_error from public.agent_config_versions limit 1"); [[ "$v" == *"permission denied"* ]] && ok "$1: anonymous can't read the table" || bad "$1: anon table: $v"
  v=$(as service "$ST")
  [ "$v" = "failed|$TECH1|t|[\"$TECH1\"]" ] && ok "$1: server code (the admin pages) still gets the reason" || bad "$1: service status: $v"
}

echo "== before the file (the gap: these member cases must fail)"
BEFORE=$(state); red=$(members before); echo "$red"
n=$(echo "$red" | grep -c '^FAIL'); [ "$n" -ge 5 ] && ok "before: $n member cases fail without the file" || bad "before: only $n cases fail without the file"
fails=0   # the red run is expected to fail; count from here

out=$(PGOPTIONS='-c default_transaction_isolation=serializable' apply)
[[ "$out" == *ISOLATION_REQUIRED* ]] && [ "$(state)" = "$BEFORE" ] && ok "refuses outside read committed, nothing changed" || bad "isolation"
"${P[@]}" -c "alter table public.agent_config_versions add column zz_test text" > /dev/null
out=$(apply); [[ "$out" == *COLUMNS_CHANGED* ]] && ok "refuses when the table's columns changed (a new column would stay unreadable)" || bad "columns: $out"
"${P[@]}" -c "alter table public.agent_config_versions drop column zz_test" > /dev/null
"${P[@]}" -c "do \$\$ begin execute replace(pg_get_functiondef($FN), 'begin', 'begin perform 1;'); end \$\$" > /dev/null
DRIFTED=$(state); out=$(apply); [[ "$out" == *VERSION_MISMATCH* ]] && [ "$(state)" = "$DRIFTED" ] && ok "refuses a changed function, nothing changed" || bad "drift: $out"
"${P[@]}" -c "do \$\$ begin execute replace(pg_get_functiondef($FN), 'begin perform 1;', 'begin'); end \$\$" > /dev/null
[ "$(state | head -1)" = "$(echo "$BEFORE" | head -1)" ] || bad "could not restore the drifted function"

out=$(apply) && ok "applies" || { bad "applies: $out"; exit 1; }
AFTER=$(state); out=$(apply) && [ "$(state)" = "$AFTER" ] && ok "applies again, no change (DB-2)" || bad "second apply: $out"
echo "== after the file"; members after

"${P[@]}" -c "do \$\$ begin execute replace(pg_get_functiondef($FN), 'begin', 'begin perform 1;'); end \$\$" > /dev/null
out=$(rollback); [[ "$out" == *ROLLBACK_DRIFT* ]] && ok "rollback refuses a changed function" || bad "rollback drift: $out"
"${P[@]}" -c "do \$\$ begin execute replace(pg_get_functiondef($FN), 'begin perform 1;', 'begin'); end \$\$" > /dev/null
out=$(rollback) && ok "rollback runs" || bad "rollback: $out"
[ "$(state)" = "$BEFORE" ] && ok "rollback restores the function, its grants and the table's grants exactly" || { bad "rollback state"; diff <(echo "$BEFORE") <(state); }
# the table level revoke also cleared the file's column grants: no column of agent_config_versions keeps its own ACL
# (CodeAnt on #291; a table REVOKE removes the role's column privileges too)
[ "$("${P[@]}" -c "select count(*) from pg_attribute where attrelid = 'public.agent_config_versions'::regclass and attnum > 0 and attacl is not null")" = 0 ] \
  && ok "no column grant is left after the rollback" || bad "column grants left: $("${P[@]}" -c "select string_agg(attname || '=' || attacl::text, ',') from pg_attribute where attrelid = 'public.agent_config_versions'::regclass and attacl is not null")"
out=$(rollback) && [ "$(state)" = "$BEFORE" ] && ok "rollback again, no change" || bad "second rollback: $out"
[ "$("${P[@]}" -c "select count(*) from public.zella_function_archive where migration = 'zella_receptionist_problem_privacy'")" = 0 ] \
  && ok "rollback leaves no archive row" || bad "archive row left"
out=$(apply) && [ "$(state)" = "$AFTER" ] && ok "applies again after the rollback" || bad "reapply: $out"
[ "$("${P[@]}" -c "select count(*) from public.agent_config_versions")" = 3 ] && [ "$("${P[@]}" -c "select count(*) from public.assistant_deliveries where business_id in ('$B1', '$B2')")" = 2 ] \
  && ok "no row changed or removed" || bad "rows"

echo; [ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
