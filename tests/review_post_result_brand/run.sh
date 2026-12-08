#!/usr/bin/env bash
# sql/zella_review_post_result_brand.sql on an ISOLATED copy of production's schema (tests/lib/build_live.sh; never
# production). Test data only. The owners' alert after 5 failed posts names "Zella Voice" in full (NN-12, BRD-1); nothing
# else in zella_review_post_result changes. Checks: runs only at read committed; a changed function stops it; applies
# twice; the alert's words; only that text differs from production's version; the rollback (twice) restores production's
# version byte for byte and refuses a function changed since.
#   tests/review_post_result_brand/run.sh      (env DB / ZT_DB and ZPG_TEMPLATE: run-unique names by default)
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
ZSFX="$$_$RANDOM"; DB=${DB:-${ZT_DB:-zgbrand_$ZSFX}}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zgbrand_tpl_$ZSFX}
F="$REPO/sql/zella_review_post_result_brand.sql"; RB="$REPO/sql/rollback/zella_review_post_result_brand_rollback.sql"
PS=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
PQ=("${PS[@]}" -d postgres)
# Test database names claimed for the whole run (handoff rule 8). Inline copy of #740's tests/lib/name_claim.sh as of
# 7fc94bd1 (not merged yet; switch to ". tests/lib/name_claim.sh" once it is): the isolation check first; the database
# and template names claimed with a session advisory lock, by a claim session with a run-unique application_name,
# whether or not they exist; a failed lookup refuses; a passed-in template that exists is never rebuilt (a stale one is
# refused); OIDs recorded only under a live claim, and as soon as tests/lib/build_live.sh makes them once #740's
# build_live.sh is on main; only what this run made is dropped, by a rename to a tombstone name in one transaction with
# the name's claim and the OID check, then a drop of the tombstone; a database another run claimed or made again under
# the name is kept; a failed rename, drop or lookup, a lost claim session or a failed fingerprint fails the run; set -u
# never aborts the cleanup when Bash has unset the coprocess variables (#686). ZELLA_NAME_CLAIMED, ZELLA_NAME_CLAIM_PID,
# ZELLA_NAME_CLAIM_APP, ZELLA_NAME_CLAIM_OIDS and ZELLA_NAME_KEEP_TEMPLATE are exported for tests/lib/build_live.sh.
ZCLAIM_REPO=$REPO
. "$ZCLAIM_REPO/tests/lib/isolated_guard.sh"
ZCLAIM_READY=0; ZCLAIM_DB=""; ZCLAIM_TPL=""; ZCLAIM_TPL_NEW=0; ZCLAIM_DB_OID=""; ZCLAIM_TPL_OID=""; ZCLAIM_BACKEND=""; ZCLAIM_STATUS=""
ZCLAIM_APP=""; ZCLAIM_ASK_TIMEOUT=${ZCLAIM_ASK_TIMEOUT:-60}   # seconds the claim session may take to answer (a loaded server)
ZCLAIM_FAILS=""; ZCLAIM_ERR=/dev/null; ZCLAIM_OIDS=""   # made by zclaim_init (sourcing alone, as build_live.sh does, makes nothing)
# the claims a live session holds among the given quoted names, the session named by its process ID and its run-unique
# application_name (a reused process ID alone never matches): one row per name held, as tests/lib/build_live.sh checks
zclaim_held_sql() { local pid=$1 app=$2; shift 2; local IFS=,
  echo "select v.n from (values ($(printf '%s' "$*" | sed 's/,/), (/g'))) v(n) cross join lateral (select hashtextextended('zella_test_db:' || v.n, 0) k) x
    join pg_locks l on l.locktype = 'advisory' and l.granted and l.pid = $pid and l.objsubid = 1
     and l.classid = ((x.k >> 32) & 4294967295)::oid and l.objid = (x.k & 4294967295)::oid
     and exists (select 1 from pg_stat_activity a where a.pid = l.pid and a.application_name = '$app')"; }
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
  read -r -t "$ZCLAIM_ASK_TIMEOUT" got <&"$out" 2> /dev/null || return 1
  printf '%s' "$got"; }
zclaim_alive() {   # the claim session answers and still holds both names
  [ -n "$ZCLAIM_BACKEND" ] && [ -n "${ZCLAIM_LK_PID:-}" ] && kill -0 "$ZCLAIM_LK_PID" 2> /dev/null || return 1
  [ "$(zclaim_ask "select count(*) from ($(zclaim_held_sql "pg_backend_pid()" "$ZCLAIM_APP" "'$ZCLAIM_DB'" "'$ZCLAIM_TPL'")) h;")" = 2 ]
}
zclaim_check() {
  zclaim_alive && return 0
  unset ZELLA_NAME_CLAIMED ZELLA_NAME_CLAIM_PID ZELLA_NAME_CLAIM_APP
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
  ZCLAIM_APP="zclaim_$$_${RANDOM}_${RANDOM}_$(date +%s%N)"   # run-unique: names the claim session with its process ID
  coproc ZCLAIM_LK { PGAPPNAME=$ZCLAIM_APP exec psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres 2> "$ZCLAIM_ERR"; }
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
  export ZELLA_NAME_CLAIMED="$ZCLAIM_DB $ZCLAIM_TPL" ZELLA_NAME_CLAIM_PID=$ZCLAIM_BACKEND ZELLA_NAME_CLAIM_APP=$ZCLAIM_APP ZELLA_NAME_CLAIM_OIDS=$ZCLAIM_OIDS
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
  # only under a live claim: the claim session is seen holding both names before and after the lookups (a session-level
  # lock is never given back while its session lives, so it held them all along). Otherwise another run may have
  # claimed and made the name since this run's session died: nothing is recorded, and the run fails (tenant review)
  local o d="" t=""
  zclaim_alive || { zclaim_fail "the session holding this run's name claims has ended; nothing is recorded as this run's"; return 0; }
  o=$(zclaim_oid "$ZCLAIM_DB") && [ -n "$o" ] && d="$ZCLAIM_DB $o"
  if [ "$ZCLAIM_TPL_NEW" = 1 ]; then o=$(zclaim_oid "$ZCLAIM_TPL") && [ -n "$o" ] && t="$ZCLAIM_TPL $o"; fi
  zclaim_alive || { zclaim_fail "the session holding this run's name claims ended during the lookup; nothing is recorded as this run's"; return 0; }
  [ -z "$d" ] || echo "$d" >> "$ZCLAIM_OIDS"
  [ -z "$t" ] || echo "$t" >> "$ZCLAIM_OIDS"
  zclaim_note; }
zclaim_build() {   # build_live.sh for this run's database; its result, with the OIDs recorded either way
  zclaim_check
  ZPG_TEMPLATE=$ZCLAIM_TPL "$ZCLAIM_REPO/tests/lib/build_live.sh" "$ZCLAIM_DB" "$@"; local rc=$?
  zclaim_record
  return $rc; }
zclaim_drop() {   # name, recorded OID, may look up by name (1 when this run claimed it before it existed)
  local o want tomb out try renamed=0
  o=$(zclaim_oid "$1") || { zclaim_fail "cleanup: $1 could not be checked; it is kept"; return; }
  [ -n "$o" ] || return 0
  if [ -z "$2" ]; then
    [ "$3" = 1 ] || { zclaim_fail "cleanup: $1 has no recorded OID from this run; it is kept"; return; }
  elif [ "$o" != "$2" ]; then
    zclaim_fail "cleanup: $1 is not the database this run made (OID $o, made $2); it is kept"; return
  fi
  want=${2:-$o}   # the recorded OID, or (claim live, name new before the claim) the one under the name now
  [[ "$want" =~ ^[0-9]+$ ]] || { zclaim_fail "cleanup: $1 has no usable OID ('$want'); it is kept"; return; }
  # a tombstone name only this run uses (the claimed name, the OID, the claim session's process; at most 63 characters)
  tomb="${1}_zd${want}_${ZCLAIM_BACKEND:-$$}"
  # In one transaction, in this order: the name's claim; the OID under the name; only then the sessions in the database
  # ended; the rename by name; the OID now under the tombstone name. A claim another session holds (not this run's own
  # live claim session, matched by process ID and application_name) raises ZCLAIM_NAME_HELD before anything else is
  # done: another run has the name now, so the database is kept, even with this run's OID (a template that run is
  # using), and that run's sessions in it are never ended (the tenant review of fabcdf5f). Another OID under the name
  # (the database was dropped and made again under it) raises ZCLAIM_NOT_OURS, also before any session is ended. Either
  # way the rename rolls back and that database is kept. A rename needs no other session in the database ("being
  # accessed by other users"; it waits up to 5 seconds for them to go): once the claim and the OID are confirmed as this
  # run's, the sessions in it, found by the OID, never by the name, are ended, and a busy rename is tried again, five
  # times at most
  for try in 1 2 3 4 5; do
    out=$(zclaim_psql -c "do \$z\$ begin
        if not pg_try_advisory_xact_lock(hashtextextended('zella_test_db:' || '$1', 0))
           and not exists ($(zclaim_held_sql "${ZCLAIM_BACKEND:-0}" "$ZCLAIM_APP" "'$1'")) then
          raise exception 'ZCLAIM_NAME_HELD';
        end if;
        if not exists (select 1 from pg_database where datname = '$1') then raise exception 'ZCLAIM_GONE'; end if;
        if (select oid from pg_database where datname = '$1') is distinct from $want::oid then
          raise exception 'ZCLAIM_NOT_OURS';
        end if;
        perform pg_terminate_backend(pid) from pg_stat_activity where datid = $want::oid and pid <> pg_backend_pid();
        execute format('alter database %I rename to %I', '$1', '$tomb');
        if (select oid from pg_database where datname = '$tomb') is distinct from $want::oid then
          raise exception 'ZCLAIM_NOT_OURS';
        end if;
        execute format('alter database %I is_template false', '$tomb');
      end \$z\$" 2>&1) && { renamed=1; break; }
    [[ "$out" == *ZCLAIM_NAME_HELD* ]] && { zclaim_fail "cleanup: $1 is claimed by another run now (this run's claim session ended); it is kept"; return; }
    [[ "$out" == *ZCLAIM_NOT_OURS* ]] && { zclaim_fail "cleanup: $1 is not the database this run made (made $want; it was made again under the name); it is kept"; return; }
    if [[ "$out" == *ZCLAIM_GONE* || "$out" == *"does not exist"* ]]; then   # gone meanwhile: fine only when a lookup that succeeded says so
      o=$(zclaim_oid "$1") || { zclaim_fail "cleanup: $1 could not be checked; it is kept"; return; }
      [ -n "$o" ] || return 0
      [ "$o" = "$want" ] || { zclaim_fail "cleanup: $1 is not the database this run made (OID $o, made $want); it is kept"; return; }
    fi
    [[ "$out" == *"being accessed by other users"* ]] && sleep 0.2
  done
  [ "$renamed" = 1 ] || { zclaim_fail "cleanup: $1 (OID $want) could not be renamed for its drop: $(echo "$out" | head -1); drop it by this exact name"; return; }
  zclaim_psql -c "drop database \"$tomb\" with (force)" > /dev/null 2>&1 \
    || { zclaim_fail "cleanup: $1 (OID $want, now named $tomb) could not be dropped; drop it by that name"; return; }
  # gone only when the lookup itself succeeded and found no database with that OID: a failed lookup is never "dropped"
  o=$(zclaim_psql -c "select count(*) from pg_database where oid = $want") \
    || { zclaim_fail "cleanup: $1 (OID $want, now named $tomb) could not be checked after the drop; check it by that name"; return; }
  [ "$o" = 0 ] || zclaim_fail "cleanup: $1 (OID $want, now named $tomb) is still there after the drop; drop it by that name"; }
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
zclaim_init "$DB" "$ZPG_TEMPLATE"
n=0; fails=0; ok() { n=$((n + 1)); echo "PASS $*"; }; bad() { fails=$((fails + 1)); echo "FAIL $*"; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1: wanted [$3], got [$2]"; fi; }
q() { "${PS[@]}" -d $DB -c "$1"; }
SIG="public.zella_review_post_result(uuid,integer)"; PROD=1d925f2bb1c774a3fd2989c576e0484e
md5() { q "select md5(pg_get_functiondef('$SIG'::regprocedure))"; }
# a fresh copy of production under the claim: the last copy (if any) is dropped by the OID recorded at its build, then
# built again and its OID recorded (also after a failed build)
build() {
  zclaim_check
  zclaim_drop "$ZCLAIM_DB" "$ZCLAIM_DB_OID" 0
  local o; o=$(zclaim_oid "$ZCLAIM_DB") && [ -z "$o" ] || { echo "FAIL the last copy of $ZCLAIM_DB is still there; nothing more is built"; exit 1; }
  ZCLAIM_DB_OID=""
  zclaim_build > /dev/null || { echo "could not build $DB"; exit 1; }
  [ -n "$ZCLAIM_DB_OID" ] || { echo "FAIL the database's OID was not recorded; $DB is kept"; exit 1; }
  [ "$ZCLAIM_TPL_NEW" = 0 ] || [ -n "$ZCLAIM_TPL_OID" ] || { echo "FAIL the template's OID was not recorded; $ZPG_TEMPLATE is kept"; exit 1; }; }

build
check "the copy has production's version" "$(md5)" "$PROD"
out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${PS[@]}" -d $DB -f "$F" 2>&1); [[ "$out" == *ISOLATION_REQUIRED* ]] && ok "runs only at read committed" || bad "isolation: $out"
"${PS[@]}" -d $DB -f "$F" > /dev/null 2>&1 && ok "applies" || { bad "apply: $("${PS[@]}" -d $DB -f "$F" 2>&1 | grep -m1 ERROR)"; exit 1; }
AFTER=$(md5); "${PS[@]}" -d $DB -f "$F" > /dev/null 2>&1 && ok "applies again" || bad "second apply"
check "the second apply changes nothing" "$(md5)" "$AFTER"
# a re-run accepts only the exact pair: this file's version and its archived original whole (as #267 and #291); a changed
# archive text or stored md5 is refused, nothing changed (owner review of #270). Each change is undone
AW="migration = 'zella_review_post_result_brand' and signature = '$SIG'"
q "update public.zella_function_archive set definition = definition || ' ' where $AW" > /dev/null
out=$("${PS[@]}" -d $DB -f "$F" 2>&1); [[ "$out" == *VERSION_MISMATCH* ]] && [ "$(md5)" = "$AFTER" ] && ok "a re-run refuses an archived original whose text changed" || bad "re-run, archive text: $out"
q "update public.zella_function_archive set definition = left(definition, length(definition) - 1) where $AW" > /dev/null
q "update public.zella_function_archive set definition_md5 = md5('other') where $AW" > /dev/null
out=$("${PS[@]}" -d $DB -f "$F" 2>&1); [[ "$out" == *VERSION_MISMATCH* ]] && [ "$(md5)" = "$AFTER" ] && ok "a re-run refuses an archived original whose stored md5 changed" || bad "re-run, archive md5: $out"
q "update public.zella_function_archive set definition_md5 = md5(definition) where $AW" > /dev/null
check "only the alert's words differ from production's version" \
  "$(q "select md5(replace(pg_get_functiondef('$SIG'::regprocedure), 'Zella Voice tried 5 times', 'Zella tried 5 times'))")" "$PROD"

B=$(q "insert into public.businesses (name, industry_id) select 'Brand Test', id from public.industries limit 1 returning id" | head -1)
q "insert into auth.users (id, email) values ('f9000000-0000-4000-8000-000000000001', 'owner.brand@example.com')" > /dev/null
q "insert into public.business_members (business_id, user_id, role, status) values ('$B', 'f9000000-0000-4000-8000-000000000001', 'owner', 'active')" > /dev/null
R=$(q "insert into public.reviews (business_id, provider, external_id, rating, status, reply, post_attempts) values ('$B', 'google', 'gb1', 5, 'posting', 'Thanks', 5) returning id" | head -1)
check "the fifth failure fails the reply" "$(q "select public.zella_review_post_result('$R', 500)")" "failed"
check "and the owners' alert says Zella Voice in full" \
  "$(q "select body from public.staff_notifications where business_id = '$B' and kind = 'review_reply_failed'")" \
  "Zella Voice tried 5 times to post your approved reply on Google. Open Reviews to try again or post it yourself."

# the archived original is run only when its stored md5 and the md5 of its text are both production's (rollback
# hardening): a changed archive text, an archive row of another original, or a missing one is refused, nothing changed
rbo() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d $DB -q 2>&1; }
q "update public.zella_function_archive set definition = definition || ' ' where $AW" > /dev/null
out=$(rbo); [[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(md5)" = "$AFTER" ] && ok "a changed archive text is refused, nothing changed" || bad "archive text: $out"
q "update public.zella_function_archive set definition_md5 = md5(definition) where $AW" > /dev/null
out=$(rbo); [[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(md5)" = "$AFTER" ] && ok "an archive row of another original is refused, nothing changed" || bad "archive pair: $out"
q "update public.zella_function_archive set definition = left(definition, length(definition) - 1), definition_md5 = '$PROD' where $AW" > /dev/null
q "alter table public.zella_function_archive rename to zella_function_archive_held" > /dev/null
q "create table public.zella_function_archive as select * from public.zella_function_archive_held where not ($AW)" > /dev/null
out=$(rbo); [[ "$out" == *ROLLBACK_ARCHIVE_MISSING* ]] && [ "$(md5)" = "$AFTER" ] && ok "a missing archived original is refused, nothing changed" || bad "archive missing: $out"
q "drop table public.zella_function_archive" > /dev/null; q "alter table public.zella_function_archive_held rename to zella_function_archive" > /dev/null
"$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d $DB -q > /dev/null 2>&1 && ok "rolls back" || bad "rollback"
"$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d $DB -q > /dev/null 2>&1 && ok "rolls back again (nothing to do)" || bad "second rollback"
check "production's version, byte for byte" "$(md5)" "$PROD"
# a drifted archive row is refused even when the function is already the original
q "insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_review_post_result_brand', '$SIG', 'select 1', md5('select 1'))" > /dev/null
out=$(rbo); [[ "$out" == *ROLLBACK_DRIFT* ]] && ok "a drifted archive row is refused when the function is already the original" || bad "drift at original: $out"
q "delete from public.zella_function_archive where $AW" > /dev/null
"${PS[@]}" -d $DB -f "$F" > /dev/null 2>&1 && ok "applies again after the rollback" || bad "reapply"
q "do \$\$ begin execute replace(pg_get_functiondef('$SIG'::regprocedure), 'Open Reviews', 'Open the Reviews page'); end \$\$" > /dev/null
out=$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d $DB -q 2>&1); [[ "$out" == *ROLLBACK_DRIFT* ]] && ok "the rollback refuses a function changed since" || bad "drift: $out"
build
# an archive row of this file already there that isn't production's version is refused at the first apply, never kept
# by "on conflict do nothing" (owner review of #270, as #267)
q "insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_review_post_result_brand', '$SIG', 'stale', md5('stale'))" > /dev/null
out=$("${PS[@]}" -d $DB -f "$F" 2>&1); [[ "$out" == *VERSION_MISMATCH* ]] && [ "$(md5)" = "$PROD" ] && ok "a stale archive row is refused at the first apply, nothing changed" || bad "stale archive: $out"
q "delete from public.zella_function_archive where $AW" > /dev/null
q "do \$\$ begin execute replace(pg_get_functiondef('$SIG'::regprocedure), 'Open Reviews', 'Open the Reviews page'); end \$\$" > /dev/null
out=$("${PS[@]}" -d $DB -f "$F" 2>&1); [[ "$out" == *VERSION_MISMATCH* ]] && ok "a changed function stops the file" || bad "mismatch: $out"

echo; echo "$n passed, $fails failed"; [ $fails -eq 0 ]
