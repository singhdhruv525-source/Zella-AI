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
# archive), or the table wide SELECT with an UPDATE, another role's grant or another grantor beside it; with the
# archive, it refuses anything beside the file's own grants. The file refuses a grant to any role but the owner and
# service_role (a made-up role stands for them) and authenticated's SELECT from a second grantor, and keeps
# service_role's own grants as they are. Every column is checked from the catalog, never a hard-coded list: members
# read every column but sync_error, anon reads none, and a check with one grant taken away (members) or added (anon)
# fails. A test database this run made but could not drop fails the run (tests/security_fixes/
# receptionist_problem_privacy_harness.sh checks it); the names are claimed for the whole run and a stale or claimed
# template passed in is refused (tests/security_fixes/receptionist_problem_privacy_claim.sh checks it).
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# Test databases: run-unique names by default, the database and the template build_live keeps (never the shared
# zlive). Both names are claimed for the whole run (below); a database that already exists is refused, never rebuilt; a
# template passed in ZPG_TEMPLATE that already exists is used only when it is current (its build fingerprint matches
# today's inputs) and is never dropped; on exit this run drops only what it made, each by its recorded OID.
ZSFX="$$_$RANDOM"; DB=${ZTEST_DB:-zrecerr_t_$ZSFX}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zrecerr_tpl_$ZSFX}
ZROLE=zrecerr_g_$ZSFX; ZROLE_MADE=0   # a made-up role for the grantor and other role cases (cluster wide: dropped at exit)

# ---- The name claim (CodeAnt on #291): the copy of #740's tests/lib/name_claim.sh below is kept as it is, to be
# replaced by `. "$REPO/tests/lib/name_claim.sh"` once #740 merges. The template's build fingerprint comes from the
# shared zclaim_inputs, which #740's build_live.sh uses too, so it can't drift from build_live.sh's rule.
# Test database names claimed for the whole run (handoff rule 8). Inline copy of #740's tests/lib/name_claim.sh as of
# efdd987f (not merged yet; switch to ". tests/lib/name_claim.sh" once it is): the isolation check first; the database
# and template names claimed with a session advisory lock whether or not they exist; a failed lookup refuses; a passed-in
# template that exists is never rebuilt (a stale one is refused); the OIDs recorded after every build, a failed one
# included, and as soon as tests/lib/build_live.sh makes them once #740's build_live.sh is on main; only what this run
# made is dropped, by its OID, and a drop counts only when a successful lookup finds the name gone; a failed drop, a
# lost claim session or a failed fingerprint fails the run; set -u never aborts the cleanup when Bash has unset the
# coprocess variables (#686). ZELLA_NAME_CLAIMED, ZELLA_NAME_CLAIM_PID, ZELLA_NAME_CLAIM_OIDS and
# ZELLA_NAME_KEEP_TEMPLATE are exported for tests/lib/build_live.sh.
ZCLAIM_REPO=$REPO
. "$ZCLAIM_REPO/tests/lib/isolated_guard.sh"
ZCLAIM_READY=0; ZCLAIM_DB=""; ZCLAIM_TPL=""; ZCLAIM_TPL_NEW=0; ZCLAIM_DB_OID=""; ZCLAIM_TPL_OID=""; ZCLAIM_BACKEND=""; ZCLAIM_STATUS=""
ZCLAIM_FAILS=""; ZCLAIM_ERR=/dev/null; ZCLAIM_OIDS=""   # made by zclaim_init (sourcing alone, as build_live.sh does, makes nothing)
# the claims a live session (pid) holds among the given quoted names: one row per name held, as tests/lib/build_live.sh
# checks (a granted lock of a session that is still in pg_stat_activity)
zclaim_held_sql() { local pid=$1; shift; local IFS=,
  echo "select v.n from (values ($(printf '%s' "$*" | sed 's/,/), (/g'))) v(n) cross join lateral (select hashtextextended('zella_test_db:' || v.n, 0) k) x
    join pg_locks l on l.locktype = 'advisory' and l.granted and l.pid = $pid and l.objsubid = 1
     and l.classid = ((x.k >> 32) & 4294967295)::oid and l.objid = (x.k & 4294967295)::oid
     and exists (select 1 from pg_stat_activity a where a.pid = l.pid)"; }
# the build fingerprint tests/lib/build_live.sh stamps on a template (its comment): the md5 of the schema baseline,
# sql/MANIFEST and every file it lists, first 12 characters; fails when an input can't be read. build_live.sh uses it too
zclaim_inputs() {
  local - f files=("$ZCLAIM_REPO"/sql/baseline/*.sql "$ZCLAIM_REPO/sql/MANIFEST"); set -o pipefail
  while read -r f; do files+=("$ZCLAIM_REPO/sql/$f.sql"); done < <(sed -e 's/#.*//' -e 's/[[:space:]]//g' "$ZCLAIM_REPO/sql/MANIFEST" | grep -v '^$')
  cat "${files[@]}" | md5sum | cut -c1-12; }
zclaim_psql() { psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres "$@"; }
zclaim_fail() { [ -z "$ZCLAIM_FAILS" ] || echo "$*" >> "$ZCLAIM_FAILS"; echo "FAIL $*"; }
zclaim_oid() { zclaim_psql -c "select oid from pg_database where datname = '$1'"; }   # fails when the lookup failed
zclaim_ask() {   # one statement on the claim session; prints its one-line answer, or fails when the session didn't answer
  # Bash unsets ZCLAIM_LK (and ZCLAIM_LK_PID) once the coprocess has exited: never expanded bare, so set -u can't abort
  # here (#686). Always called inside $(...): a pipe closed by a dead psql (SIGPIPE) ends only that command
  # substitution, never the run (Bash closes a coprocess's descriptors in a ( ) subshell, so the write can't go there)
  local got="" in=${ZCLAIM_LK[1]:-} out=${ZCLAIM_LK[0]:-}
  [ -n "$in" ] && [ -n "$out" ] || return 1
  { printf '%s\n' "$1" >&"$in"; } 2> /dev/null || return 1
  read -r -t 10 got <&"$out" 2> /dev/null || return 1
  printf '%s' "$got"; }
zclaim_alive() {   # the claim session answers and still holds both names
  [ -n "$ZCLAIM_BACKEND" ] && [ -n "${ZCLAIM_LK_PID:-}" ] && kill -0 "$ZCLAIM_LK_PID" 2> /dev/null || return 1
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
  ZCLAIM_FAILS=$(mktemp); ZCLAIM_ERR=$(mktemp); ZCLAIM_OIDS=$(mktemp)
  trap zclaim_cleanup EXIT
  coproc ZCLAIM_LK { exec psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres 2> "$ZCLAIM_ERR"; }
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
  if [ "$ZCLAIM_TPL_NEW" = 0 ]; then
    # a template passed in that exists is used as it is, never rebuilt (#292's check; CodeAnt on #740): build_live.sh
    # drops and rebuilds a template whose fingerprint isn't the current inputs', so a stale one is refused here, before
    # any build, and left as it is; ZELLA_NAME_KEEP_TEMPLATE makes build_live.sh refuse to rebuild it as well
    local want have
    want=$(zclaim_inputs) || { echo "REFUSED: could not compute the build inputs' fingerprint; nothing was dropped or made"; exit 1; }
    have=$(zclaim_psql -c "select shobj_description(oid, 'pg_database') from pg_database where datname = '$ZCLAIM_TPL'") \
      || { echo "REFUSED: could not read the fingerprint of the template $ZCLAIM_TPL; nothing was dropped or made"; exit 1; }
    [ "$have" = "$want" ] || { echo "REFUSED: the template $ZCLAIM_TPL is stale (fingerprint '$have', the inputs are $want); it was passed in, so it is used as it is, never rebuilt: choose a new template name, or drop it yourself"; exit 1; }
    export ZELLA_NAME_KEEP_TEMPLATE=$ZCLAIM_TPL
  fi
  export ZELLA_NAME_CLAIMED="$ZCLAIM_DB $ZCLAIM_TPL" ZELLA_NAME_CLAIM_PID=$ZCLAIM_BACKEND ZELLA_NAME_CLAIM_OIDS=$ZCLAIM_OIDS
  ZCLAIM_READY=1   # both names held and checked: from here on, cleanup drops what this run makes
}
zclaim_note() {   # the OIDs in this run's record (ZCLAIM_OIDS: "<name> <oid>" lines, written by build_live.sh as it makes
  # each database and by zclaim_record): the last one of each name counts
  local n o
  [ -n "$ZCLAIM_OIDS" ] && [ -f "$ZCLAIM_OIDS" ] || return 0
  while read -r n o; do
    [[ "$o" =~ ^[0-9]+$ ]] || continue
    [ "$n" = "$ZCLAIM_DB" ] && ZCLAIM_DB_OID=$o
    [ "$n" = "$ZCLAIM_TPL" ] && [ "$ZCLAIM_TPL_NEW" = 1 ] && ZCLAIM_TPL_OID=$o
  done < "$ZCLAIM_OIDS"
  return 0; }
zclaim_record() {   # the OIDs of what this run made, as they are now (a failed lookup records nothing new)
  local o
  o=$(zclaim_oid "$ZCLAIM_DB") && [ -n "$o" ] && echo "$ZCLAIM_DB $o" >> "$ZCLAIM_OIDS"
  if [ "$ZCLAIM_TPL_NEW" = 1 ]; then o=$(zclaim_oid "$ZCLAIM_TPL") && [ -n "$o" ] && echo "$ZCLAIM_TPL $o" >> "$ZCLAIM_OIDS"; fi
  zclaim_note; }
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
  zclaim_note   # what build_live.sh made, though the script never got to record it (a build that stopped, an exit)
  if [ "$ZCLAIM_READY" = 1 ] && [ "${KEEP:-}" != 1 ]; then
    [ "$alive" = 1 ] || zclaim_fail "the session holding this run's name claims ended before cleanup; only databases with a recorded OID are dropped"
    zclaim_drop "$ZCLAIM_DB" "$ZCLAIM_DB_OID" "$alive"
    [ "$ZCLAIM_TPL_NEW" = 1 ] && zclaim_drop "$ZCLAIM_TPL" "$ZCLAIM_TPL_OID" "$alive"
  fi
  declare -F zclaim_on_exit > /dev/null && { zclaim_on_exit || zclaim_fail "the run's own cleanup failed"; }
  [ -n "${ZCLAIM_LK_PID:-}" ] && kill "$ZCLAIM_LK_PID" 2> /dev/null
  [ -n "$ZCLAIM_FAILS" ] && [ -s "$ZCLAIM_FAILS" ] && rc=1
  [ -n "$ZCLAIM_FAILS" ] && rm -f "$ZCLAIM_FAILS" "$ZCLAIM_ERR" "$ZCLAIM_OIDS"
  exit "$rc"; }
# ---- end of the copy

# Until #740's build_live.sh (which checks the claims) is on main, build_live.sh checks only its own file locks, so
# this run also holds them on both names for the whole run: a build of either name elsewhere waits for this run instead
# of dropping it. This run's own build takes its file locks in a private directory, so it doesn't wait on these.
ZBUILD_LOCKS=""
zhold_build_locks() { local n fd
  mkdir -p "${ZPG_LOCK_DIR:-/tmp/zella-build-live-locks}" || { echo "REFUSED: no lock directory"; exit 1; }
  for n in $(printf '%s\n' "$ZCLAIM_DB" "$ZCLAIM_TPL" | sort -u); do
    exec {fd}> "${ZPG_LOCK_DIR:-/tmp/zella-build-live-locks}/$n.lock" && flock -w 600 "$fd" \
      || { echo "REFUSED: could not take build_live's lock on $n within 10 minutes (another build holds it)"; exit 1; }
  done
  ZBUILD_LOCKS=$(mktemp -d); }
# The run's databases are dropped before its summary, so a drop that fails is counted and the run never says ALL PASSED
# (receptionist_problem_privacy_harness.sh). Here only by recorded OID, never looked up by name; the exit cleanup then
# has nothing left to drop.
zclaim_drops() { local before
  [ "$ZCLAIM_READY" = 1 ] || return 0
  before=$(wc -l < "$ZCLAIM_FAILS"); zclaim_note
  zclaim_alive || zclaim_fail "the session holding this run's name claims ended before cleanup; only databases with a recorded OID are dropped"
  zclaim_drop "$ZCLAIM_DB" "$ZCLAIM_DB_OID" 0
  [ "$ZCLAIM_TPL_NEW" = 1 ] && zclaim_drop "$ZCLAIM_TPL" "$ZCLAIM_TPL_OID" 0
  ZCLAIM_READY=0
  [ "$(wc -l < "$ZCLAIM_FAILS")" = "$before" ]; }
# ---- end of the name claim

# this run's own cleanup, after its databases are dropped: the build's private lock directory, and the made-up role,
# only when this run made it
zclaim_on_exit() { [ -n "$ZBUILD_LOCKS" ] && rm -rf "$ZBUILD_LOCKS"
  [ "$ZROLE_MADE" = 1 ] || return 0
  local o; o=$(zclaim_psql -c "select 1 from pg_roles where rolname = '$ZROLE'") || { echo "FAIL cleanup: could not check role $ZROLE"; return 1; }
  [ -z "$o" ] || zclaim_psql -c "drop role \"$ZROLE\"" > /dev/null || { echo "FAIL cleanup: could not drop role $ZROLE; drop it by this exact name"; return 1; }
  ZROLE_MADE=0; }
zclaim_init "$DB" "$ZPG_TEMPLATE"
zhold_build_locks
ZPG_LOCK_DIR=$ZBUILD_LOCKS zclaim_build || { echo "FAIL build"; exit 1; }
[ -n "$ZCLAIM_DB_OID" ] || { echo "FAIL the database's OID was not recorded; $DB is kept"; exit 1; }
# a template this run made but couldn't record would be left behind by a passing run (CodeAnt nitpick on #740)
[ "$ZCLAIM_TPL_NEW" = 0 ] || [ -n "$ZCLAIM_TPL_OID" ] || { echo "FAIL the template's OID was not recorded; $ZPG_TEMPLATE is kept (drop it by hand)"; exit 1; }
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
[[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$("${P[@]}" -c "select to_regprocedure('public.zella_assistant_delivery_status(uuid)') is null")" = t ] \
  && ok "rollback refuses when the function is gone, and doesn't recreate it" || bad "function gone: $out"
"${P[@]}" -c "drop function if exists public.zella_assistant_delivery_status(uuid); alter function public.zz_hidden_status(uuid) rename to zella_assistant_delivery_status" > /dev/null
[ "$(state)" = "$AFTER" ] && ok "after the refusals the applied state is exactly as before" || { bad "state after refusals"; diff <(echo "$AFTER") <(state); }
out=$(rollback) && [ "$(state)" = "$BEFORE" ] && ok "the paired archive still rolls back exactly" || bad "final rollback: $out"
# no archive and production's function, but the table's grants are neither state: only sync_error granted (CodeAnt on
# #291: the rollback took a grant on sync_error alone for the table wide grant and exited, the other columns unreadable),
# or the file's column grants without its function. The rollback refuses, changing nothing.
# The made-up role stands for any role but the owner and service_role, and grants as a second grantor (CodeAnt
# nitpicks on #291: the file's guard looked only at authenticated, anon and PUBLIC, and the rollback not at grantors).
T=public.agent_config_versions; R="\"$ZROLE\""
"${P[@]}" -c "create role $R nologin" > /dev/null && ZROLE_MADE=1 || bad "could not make the test role $ZROLE"
grantdrift() {   # $1 the grants to plant over production's, $2 what it is
  local S out; zq "revoke select on public.agent_config_versions from authenticated"; zq "$1"; S=$(state); out=$(rollback)
  [[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(state)" = "$S" ] && ok "rollback refuses $2 with production's function and no archive, nothing changed" || bad "rollback with $2: ${out:-ran}"
  # the reset takes back everything a case can plant, table and column grants alike, by name (CodeAnt nitpick on #291:
  # don't rely on a table REVOKE also clearing column grants), then checks production's grants are exactly back
  zq "revoke all on $T from $R cascade"; zq "revoke all ($COLS) on $T from $R cascade"
  zq "revoke all on public.agent_config_versions from authenticated cascade"; zq "revoke all ($COLS) on $T from authenticated cascade"
  zq "grant select on public.agent_config_versions to authenticated"
  [ "$(state)" = "$BEFORE" ] && ok "after $2, the reset leaves production's grants exactly as before" || { bad "the reset after $2"; diff <(echo "$BEFORE") <(state); }; }
COLS=$("${P[@]}" -c "select string_agg(quote_ident(attname), ', ' order by attnum) from pg_attribute where attrelid = '$T'::regclass and attnum > 0 and not attisdropped")
grantdrift "grant select (sync_error) on public.agent_config_versions to authenticated" "a SELECT on sync_error alone"
grantdrift "grant select (id, business_id, agent_id, version, config, status, validation_errors, sync_status, created_by, published_by, published_at, created_at) on public.agent_config_versions to authenticated" "the file's column grants"
grantdrift "grant select on public.agent_config_versions to authenticated; grant select (sync_error) on public.agent_config_versions to authenticated" "the table wide SELECT with a column grant beside it"
# CodeAnt nitpick on #291: with nothing archived, the table wide SELECT with an extra grant beside it still passed for
# production's state, and the rollback said nothing. Production's grants are required exactly, grantor included.
grantdrift "grant select on $T to authenticated; grant update on $T to authenticated" "the table wide SELECT with an UPDATE beside it"
grantdrift "grant select on $T to authenticated; grant select (id) on $T to $R" "the table wide SELECT with a column grant to another role beside it"
grantdrift "grant select on $T to $R with grant option; set role $R; grant select on $T to authenticated; reset role" "the table wide SELECT from a grantor other than the owner"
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
# authenticated's SELECT given again by a second grantor: the file's revoke, run as the owner, would leave it, and
# sync_error readable with it
plant "grant select on $T to $R with grant option; set role $R; grant select on $T to authenticated; reset role" \
  "revoke all on $T from $R cascade" "authenticated's SELECT also granted by another role"
plant "grant select on $T to $R" "revoke select on $T from $R" "a table SELECT for another role"
plant "grant update (config) on $T to $R" "revoke update (config) on $T from $R" "one column UPDATE for another role"
# authenticated's SELECT WITH GRANT OPTION (backend review on #291): the file's revoke takes the option away and the
# rollback can't give it back, so the restore wouldn't be exact; the file refuses it
plant "revoke select on $T from authenticated; grant select on $T to authenticated with grant option" \
  "revoke all on $T from authenticated cascade; grant select on $T to authenticated" "authenticated's SELECT with grant option"
[ "$(state)" = "$BEFORE" ] && ok "after the other role cases production's state is exactly as before" || { bad "state after the other role cases"; diff <(echo "$BEFORE") <(state); }

# service_role (Supabase's server role) is never checked or narrowed: a grant of its own doesn't stop the file or the
# rollback, and both keep it as it is
srv() { "${P[@]}" -c "select string_agg(e, ',' order by e) from (select 'table ' || a.privilege_type e from pg_class c, aclexplode(c.relacl) a where c.oid = '$T'::regclass and a.grantee = 'service_role'::regrole union all select t.attname || ' ' || x.privilege_type from pg_attribute t, aclexplode(t.attacl) x where t.attrelid = '$T'::regclass and x.grantee = 'service_role'::regrole) s"; }
SRV0=$(srv); zq "grant select (sync_error) on $T to service_role"; SRV1=$(srv)
out=$(apply) && [ "$(srv)" = "$SRV1" ] && [ "$SRV1" != "$SRV0" ] && ok "a grant of service_role's own doesn't stop the file, and is kept" || bad "service_role's grant and the file: $out"
out=$(rollback) && [ "$(srv)" = "$SRV1" ] && ok "nor the rollback, which keeps it too" || bad "service_role's grant and the rollback: $out"
zq "revoke select (sync_error) on $T from service_role"
[ "$(state)" = "$BEFORE" ] && ok "after the service_role case production's state is exactly as before" || { bad "state after the service_role case"; diff <(echo "$BEFORE") <(state); }

# Applied, with anything beside the file's grants: the rollback's revoke would leave it (an UPDATE, a grant to another
# role), so it refuses, changing nothing; with exactly the file's grants it rolls back (CodeAnt nitpick on #291)
out=$(apply) && [ "$(state)" = "$AFTER" ] || bad "apply before the applied state drift cases: $out"
for g in "grant update on $T to authenticated|revoke update on $T from authenticated|a table UPDATE for authenticated" \
         "grant select (sync_error) on $T to authenticated|revoke select (sync_error) on $T from authenticated|a SELECT on sync_error" \
         "grant select (id) on $T to $R|revoke select (id) on $T from $R|a column SELECT for another role"; do
  IFS='|' read -r g1 g2 g3 <<< "$g"; zq "$g1"; S=$(state); out=$(rollback)
  [[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(state)" = "$S" ] && ok "applied: rollback refuses $g3 beside the file's grants, nothing changed" || bad "applied, rollback with $g3: ${out:-ran}"
  zq "$g2"
done
[ "$(state)" = "$AFTER" ] && out=$(rollback) && [ "$(state)" = "$BEFORE" ] && ok "applied with exactly the file's grants: the rollback restores production exactly" || bad "rollback after the applied drift cases: $out"
"${P[@]}" -c "drop role $R" > /dev/null && ZROLE_MADE=0 || bad "could not drop the test role $ZROLE"

# the run's own databases are dropped before the summary, so a drop that fails is counted (CodeAnt nitpick on #291)
zclaim_drops || bad "cleanup: a database this run made could not be dropped"
echo; echo "$passes passed, $fails failed"
[ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
