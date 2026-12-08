#!/usr/bin/env bash
# sql/zella_receptionist_problem_privacy.sql on an ISOLATED copy of production's schema (never production). Test data only.
# Owner decision 5 Dec 2026 (D-107): a business never receives the technical reason its AI receptionist couldn't be
# served or synced (agent_config_versions.sync_error, assistant_deliveries.problems; it can quote AI model settings,
# D-96). Members keep the table's status flag (sync_status), and owners, admins and managers keep the status function's
# (sync_status, when the last problem happened; staff and viewers are refused it, unchanged); server code (the admin pages through
# owner-provision-business) keeps the reason.
# Checks: the member cases fail without the file (the gap); the file applies, and applies again; owner and manager can't
# read sync_error but still read every other column; staff likewise; another business's owner sees no row and is refused
# the status; the status gives owners, admins and managers the flag without the reason, server code both; rollback (twice, through
# sql/rollback/run.sh) restores the function, its grants and the table's grants exactly; the file refuses a changed
# function, a changed column list and a non read committed transaction; the rollback refuses a changed function; the
# archive pairing: the rollback and a re-run refuse an archive row whose stored md5 or text isn't production's, the
# rollback refuses a missing archive row (ROLLBACK_ARCHIVE_MISSING) and a missing function (never recreating it); one
# unexpected privilege planted alone (a write on the table or one column, any grant to anon or PUBLIC) stops the file;
# the rollback refuses a table whose grants are neither state (only sync_error granted, with the old function and no
# archive). Every column is checked from the catalog, never a hard-coded list: members read every column but sync_error,
# anon reads none, and a check with one grant taken away (members) or added (anon) fails. A test database this run made
# but could not drop fails the run (tests/security_fixes/receptionist_problem_privacy_harness.sh checks it).
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# Test databases (as tests/resend_lock_order/run.sh, #740): run-unique names by default, the database and the template
# build_live keeps (never the shared zlive); a database that already exists is refused, never rebuilt; on exit this run
# drops only what it made, each checked by its OID: the database, and the template only when this run made it (a
# template passed in ZPG_TEMPLATE that already existed is used, never dropped).
ZSFX="$$_$RANDOM"; DB=${ZTEST_DB:-zrecerr_t_$ZSFX}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zrecerr_tpl_$ZSFX}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
PQ=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres)
# $1 a database name: prints its OID, or nothing when there is no such database; fails when the lookup itself failed
# (CodeAnt on #740: an empty answer from a failed query read as "doesn't exist", and build_live then dropped the database
# that did)
dboid() { "${PQ[@]}" -c "select oid from pg_database where datname = '$1'"; }
lookup() {   # $1 a name, $2 the variable to set: its OID or ''; a failed lookup refuses the run, nothing dropped or made
  local o; o=$(dboid "$1") || { echo "REFUSED: could not check whether database $1 exists ($ZPG_HOST port $ZPG_PORT); nothing was dropped or made"; exit 1; }
  printf -v "$2" '%s' "$o"; }
for n in "$DB" "$ZPG_TEMPLATE"; do
  [[ "$n" =~ ^[a-z0-9_]+$ ]] || { echo "REFUSED: database name $n (lower case letters, digits and _ only)"; exit 1; }
done
[ "$DB" != "$ZPG_TEMPLATE" ] || { echo "REFUSED: the database and the template must differ"; exit 1; }
# The names are claimed before they are checked, and held for the whole run: a session advisory lock per name, in one
# psql session kept open beside this run. A second run with the same name refuses at once, so two runs can never both
# pass the "doesn't exist" check below and then rebuild, and so drop, each other's database. The session, and with it
# the locks, ends when this run does. Only an explicit "f" from the server means another run holds a name; no answer
# (the session could not be opened, or stopped) is reported as that, with psql's own message.
ZLKERR=$(mktemp)
coproc ZLK { exec "${PQ[@]}" 2> "$ZLKERR"; }
ZLK_PID=$ZLK_PID
trap 'kill "$ZLK_PID" 2> /dev/null; rm -f "$ZLKERR"' EXIT   # until the full cleanup below
zlock() {   # $1 a database name: 0 when this run now holds it; 1 when another run does; 2 when the server did not answer
  local got=""
  { echo "select pg_try_advisory_lock(hashtextextended('zella_test_db:' || '$1', 0));" >&"${ZLK[1]}"; } 2> /dev/null
  read -r -t 10 got <&"${ZLK[0]}" 2> /dev/null
  case "$got" in t) return 0;; f) return 1;; esac
  echo "REFUSED: could not open the lock session to the test server ($ZPG_HOST port $ZPG_PORT)$(kill -0 "$ZLK_PID" 2> /dev/null || echo '; it has stopped'): $(head -3 "$ZLKERR")"
  return 2; }
claimed() { case $1 in 0) return 0;; 1) echo "REFUSED: another run is using the name $2 (set $3 to a new name)";; esac; exit 1; }
zlock "$DB"; claimed $? "$DB" ZTEST_DB
lookup "$DB" have; [ -z "$have" ] || { echo "REFUSED: database $DB already exists; this test only uses a database it makes (set ZTEST_DB to a new name)"; exit 1; }
TPL_NEW=0
lookup "$ZPG_TEMPLATE" have
if [ -z "$have" ]; then
  zlock "$ZPG_TEMPLATE"; claimed $? "$ZPG_TEMPLATE" ZPG_TEMPLATE
  lookup "$ZPG_TEMPLATE" have; [ -z "$have" ] && TPL_NEW=1
fi
# the names this run holds: build_live refuses a name another run has claimed, never these
export ZELLA_NAME_CLAIMED="$DB$([ "$TPL_NEW" = 1 ] && echo " $ZPG_TEMPLATE")"
OWN_OID=""; TPL_OID=""
# $1 a database this run made, $2 its OID as made ('' = not recorded: nothing is dropped). Returns 1 when a database
# this run made is left behind: it could not be checked, or the drop failed (CodeAnt nitpick on #291: a failed drop only
# warned, and the run still passed). A template is unmarked first, as a marked one can't be dropped.
zdrop() {
  local o; o=$(dboid "$1") || { echo "FAIL cleanup: $1 could not be checked; drop it by this exact name if this run made it"; return 1; }
  [ -n "$o" ] || return 0
  [ -n "$2" ] || { echo "cleanup: $1 has no recorded OID from this run; it is kept" >&2; return 0; }
  [ "$o" = "$2" ] || { echo "cleanup: $1 is not the database this run made (OID $o, made $2); it is kept" >&2; return 0; }
  "${PQ[@]}" -c "alter database \"$1\" is_template false" -c "drop database \"$1\" with (force)" > /dev/null 2>&1 \
    || { echo "FAIL cleanup: could not drop $1 (made by this run, OID $2); drop it by this exact name"; return 1; }
  # the check after the drop goes by psql's exit status: a lookup that failed answers nothing, which must never read as
  # "gone" (CodeAnt nitpick on #291)
  o=$(dboid "$1") || { echo "FAIL cleanup: could not check that $1 was dropped; drop it by this exact name if it is still there"; return 1; }
  [ -z "$o" ] || { echo "FAIL cleanup: $1 is still there after its drop (OID $o); drop it by this exact name"; return 1; }
}
dropall() { local r=0; zdrop "$DB" "$OWN_OID" || r=1; OWN_OID=""
  if [ "$TPL_NEW" = 1 ]; then zdrop "$ZPG_TEMPLATE" "$TPL_OID" || r=1; TPL_OID=""; fi; return $r; }
# on any exit: what is left is dropped, and a database of this run's left behind turns the exit status into a failure
cleanup() { local rc=$?; dropall || rc=1; kill "$ZLK_PID" 2> /dev/null; rm -f "$ZLKERR"; exit $rc; }
trap cleanup EXIT
# right after build_live made the database (and the template, when this run made it), as the fixtures' hook does (a
# failed lookup records nothing, so nothing is dropped; the checks below then fail the run)
zella_after_build() { OWN_OID=$(dboid "$DB") || OWN_OID=""
  if [ "$TPL_NEW" = 1 ]; then TPL_OID=$(dboid "$ZPG_TEMPLATE") || TPL_OID=""; fi; return 0; }
# a build that fails may already have made the database or the template: they are recorded by OID before the run stops,
# so the cleanup drops them (only names this run claimed and found absent)
bash "$REPO/tests/lib/build_live.sh" "$DB" || { zella_after_build; echo "FAIL build"; exit 1; }
zella_after_build
[ -n "$OWN_OID" ] || { echo "FAIL the database's OID was not recorded; $DB is kept"; exit 1; }
# a template this run made but couldn't record would be left behind by a passing run (CodeAnt nitpick on #740)
[ "$TPL_NEW" = 0 ] || [ -n "$TPL_OID" ] || { echo "FAIL the template's OID was not recorded; $ZPG_TEMPLATE is kept (drop it by hand)"; exit 1; }
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
apply() { "${P[@]}" -f "$REPO/sql/zella_receptionist_problem_privacy.sql" 2>&1; }
rollback() { "$REPO/sql/rollback/run.sh" "$REPO/sql/rollback/zella_receptionist_problem_privacy_rollback.sql" \
  -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1; }
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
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
# Every column of agent_config_versions, from the catalog (never a hard-coded list, CodeAnt nitpick on #291)
ACV="attrelid = 'public.agent_config_versions'::regclass and attnum > 0 and not attisdropped"
# $1 who (a user's id, or anon): "column:r" (read), "column:d" (permission denied) or "column:?" (any other answer) for
# every column, each read alone, in column order
colsee() { local c out r=() cols
  cols=$("${P[@]}" -c "select string_agg(attname, ' ' order by attnum) from pg_attribute where $ACV") || { echo "catalog:?"; return; }
  for c in $cols; do
    if out=$(as "$1" "select \"$c\" from public.agent_config_versions limit 1"); then r+=("$c:r")
    elif [[ "$out" == *"permission denied"* ]]; then r+=("$c:d"); else r+=("$c:?"); fi
  done; echo "${r[*]}"; }
# what $2 should see: "members" read every column but sync_error, "anon" none
colwant() { "${P[@]}" -c "select string_agg(attname || case when '$1' = 'members' and attname <> 'sync_error' then ':r' else ':d' end, ' ' order by attnum) from pg_attribute where $ACV"; }
# $1 = label; checks every member role and anon against the catalog
colcheck() { local v want who
  want=$(colwant members)
  [[ " $want " == *" sync_error:d "* ]] && [ "$(wc -w <<< "$want")" -ge 13 ] || { bad "$1: the column list could not be read from the catalog: $want"; return; }
  for who in "owner:$O1" "manager:$M1" "staff:$S1"; do
    v=$(colsee "${who#*:}")
    [ "$v" = "$want" ] && ok "$1: ${who%%:*} reads every column but sync_error, each from the catalog ($(wc -w <<< "$want") columns)" || bad "$1: ${who%%:*} columns: $v (want $want)"
  done
  want=$(colwant anon); v=$(colsee anon)
  [ "$v" = "$want" ] && ok "$1: anonymous can read no column at all ($(wc -w <<< "$want") columns, from the catalog)" || bad "$1: anon columns: $v (want $want)"
}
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
  colcheck "$1"
}

echo "== before the file (the gap: these member cases must fail)"
# the gap's failures print as EXPECTED, never FAIL, so a search of a passing run's log for ^FAIL finds nothing; the
# count below is taken from the raw results, as before
BEFORE=$(state); red=$(members before); echo "$red" | sed -e 's/^FAIL /EXPECTED (before the file): /' -e 's/^PASS /PASS (before the file): /'
n=$(echo "$red" | grep -c '^FAIL'); [ "$n" -ge 5 ] && ok "before: $n member cases fail without the file" || bad "before: only $n cases fail without the file"
fails=0; passes=0   # the red run is expected to fail; count from here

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
# the column checks catch one column taken away from members, or one given to anon (CodeAnt nitpicks on #291: members
# were checked on five columns, anon on sync_error only); each grant is put back, and the state is exactly as before
mutant() {   # $1 the change, $2 its undo, $3 the role whose check must fail, $4 what it is
  local out; zq "$1"; out=$(colcheck mutant)
  grep -q "^FAIL mutant: $3" <<< "$out" && ok "the column check fails with $4" || bad "the column check missed $4: $(grep -m1 "$3" <<< "$out")"
  zq "$2"; }
zq() { "${P[@]}" -c "$1" > /dev/null || bad "test step failed: $1"; }
mutant "revoke select (created_by) on public.agent_config_versions from authenticated" "grant select (created_by) on public.agent_config_versions to authenticated" owner "SELECT on created_by taken from members"
mutant "revoke select (published_by) on public.agent_config_versions from authenticated" "grant select (published_by) on public.agent_config_versions to authenticated" staff "SELECT on published_by taken from members"
mutant "grant select (id) on public.agent_config_versions to anon" "revoke select (id) on public.agent_config_versions from anon" anon "SELECT on id given to anon"
mutant "grant select (agent_id) on public.agent_config_versions to anon" "revoke select (agent_id) on public.agent_config_versions from anon" anon "SELECT on agent_id given to anon"
[ "$(state)" = "$AFTER" ] && ok "after the column mutations the applied state is exactly as before" || { bad "state after the column mutations"; diff <(echo "$AFTER") <(state); }
[ "$("${P[@]}" -c "select count(*) from public.agent_config_versions")" = 3 ] && [ "$("${P[@]}" -c "select count(*) from public.assistant_deliveries where business_id in ('$B1', '$B2')")" = 2 ] \
  && ok "no row changed or removed" || bad "rows"


# The archive pairing (CodeAnt nitpick and the rollback hardening, as #687's and #722's rollbacks): the rollback runs an
# archived definition only when its stored md5 and the md5 of its text are both production's version; a missing archive
# row is ROLLBACK_ARCHIVE_MISSING; a missing function is ROLLBACK_DRIFT (it never recreates the function, which would
# come back with the default PUBLIC EXECUTE grant). A re-run of the file checks the same pairing. Nothing changes.
AT=public.zella_function_archive; AW="where migration = 'zella_receptionist_problem_privacy'"; AR="$AT $AW"
zq "update $AT set definition_md5 = md5('x') $AW"
out=$(rollback); [[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(state)" = "$AFTER" ] && ok "rollback refuses an archive row whose stored md5 isn't production's, nothing changed" || bad "archive md5: $out"
out=$(apply); [[ "$out" == *VERSION_MISMATCH* ]] && [ "$(state)" = "$AFTER" ] && ok "a re-run refuses an archive row whose stored md5 isn't production's, nothing changed" || bad "re-run archive md5: $out"
zq "update $AT set definition_md5 = md5(definition) $AW"
zq "update $AT set definition = definition || ' ' $AW"
out=$(rollback); [[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(state)" = "$AFTER" ] && ok "rollback refuses an archived text that isn't production's, nothing changed" || bad "archive text: $out"
out=$(apply); [[ "$out" == *VERSION_MISMATCH* ]] && [ "$(state)" = "$AFTER" ] && ok "a re-run refuses an archived text that isn't production's, nothing changed" || bad "re-run archive text: $out"
zq "update $AT set definition = left(definition, length(definition) - 1) $AW"
SAVED=$("${P[@]}" -c "select count(*) from $AR"); "${P[@]}" -c "create table zz_arch as select * from $AR; delete from $AR" > /dev/null
out=$(rollback); [[ "$out" == *ROLLBACK_ARCHIVE_MISSING* ]] && [ "$(state)" = "$AFTER" ] && ok "rollback with this file's version but no archive row: ROLLBACK_ARCHIVE_MISSING, nothing changed" || bad "archive missing: $out"
"${P[@]}" -c "insert into public.zella_function_archive select * from zz_arch; drop table zz_arch" > /dev/null
[ "$SAVED" = 1 ] && [ "$(state)" = "$AFTER" ] || bad "could not restore the archive row"
"${P[@]}" -c "alter function public.zella_assistant_delivery_status(uuid) rename to zz_hidden_status" > /dev/null
out=$(rollback)
[[ "$out" == *ROLLBACK_DRIFT* ]] && [ -z "$("${P[@]}" -c "select to_regprocedure('public.zella_assistant_delivery_status(uuid)')")" ] \
  && ok "rollback refuses when the function is gone, and doesn't recreate it" || bad "function gone: $out"
"${P[@]}" -c "drop function if exists public.zella_assistant_delivery_status(uuid); alter function public.zz_hidden_status(uuid) rename to zella_assistant_delivery_status" > /dev/null
[ "$(state)" = "$AFTER" ] && ok "after the refusals the applied state is exactly as before" || { bad "state after refusals"; diff <(echo "$AFTER") <(state); }
out=$(rollback) && [ "$(state)" = "$BEFORE" ] && ok "the paired archive still rolls back exactly" || bad "final rollback: $out"
# no archive and production's function, but the table's grants are neither state: only sync_error granted (CodeAnt on
# #291: the rollback took a grant on sync_error alone for the table wide grant and exited, the other columns unreadable),
# or the file's column grants without its function. The rollback refuses, changing nothing.
grantdrift() {   # $1 the grants to plant over production's, $2 what it is
  local S out; zq "revoke select on public.agent_config_versions from authenticated"; zq "$1"; S=$(state); out=$(rollback)
  [[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(state)" = "$S" ] && ok "rollback refuses $2 with production's function and no archive, nothing changed" || bad "rollback with $2: ${out:-ran}"
  zq "revoke select on public.agent_config_versions from authenticated"; zq "grant select on public.agent_config_versions to authenticated"; }
grantdrift "grant select (sync_error) on public.agent_config_versions to authenticated" "a SELECT on sync_error alone"
grantdrift "grant select (id, business_id, agent_id, version, config, status, validation_errors, sync_status, created_by, published_by, published_at, created_at) on public.agent_config_versions to authenticated" "the file's column grants"
grantdrift "grant select on public.agent_config_versions to authenticated; grant select (sync_error) on public.agent_config_versions to authenticated" "the table wide SELECT with a column grant beside it"
[ "$(state)" = "$BEFORE" ] && ok "after the grant drift cases production's state is exactly as before" || { bad "state after the grant drift cases"; diff <(echo "$BEFORE") <(state); }

# One unexpected privilege is enough to stop the file (CodeAnt nitpick on #291): a single write grant, on the table or on
# one column, to authenticated, and any grant to anon or PUBLIC. Each is planted alone on production's state, the file
# must refuse with VERSION_MISMATCH and change nothing, and the grant is then taken back. has_table_privilege, which the
# file used before, doesn't see column grants, so the column cases applied over them.
plant() {   # $1 a grant, $2 its revoke, $3 what it is
  local S; zq "$1"; S=$(state); out=$(apply)
  [[ "$out" == *VERSION_MISMATCH* ]] && [ "$(state)" = "$S" ] && ok "refuses with $3 planted, nothing changed" || bad "$3 planted: ${out:-applied}"
  zq "$2"; }
plant "grant insert (config) on public.agent_config_versions to authenticated" "revoke insert (config) on public.agent_config_versions from authenticated" "one column INSERT for authenticated"
plant "grant update (sync_error) on public.agent_config_versions to authenticated" "revoke update (sync_error) on public.agent_config_versions from authenticated" "one column UPDATE for authenticated"
plant "grant update on public.agent_config_versions to authenticated" "revoke update on public.agent_config_versions from authenticated" "a table UPDATE for authenticated alone"
plant "grant select (id) on public.agent_config_versions to anon" "revoke select (id) on public.agent_config_versions from anon" "one column SELECT for anon"
plant "grant trigger on public.agent_config_versions to public" "revoke trigger on public.agent_config_versions from public" "a TRIGGER grant to PUBLIC"

# the run's own databases are dropped before the summary, so a drop that fails is counted (CodeAnt nitpick on #291)
dropall || bad "cleanup: a database this run made could not be dropped"
echo; echo "$passes passed, $fails failed"
[ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
