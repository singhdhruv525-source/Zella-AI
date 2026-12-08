#!/usr/bin/env bash
# Zella Voice: sql/zella_erase_customer_everything.sql (owner decision D-139) on the isolated build of production's
# schema (QA-1; never production). Each case applies PR #680's and PR #684's files first (on production's version and
# on main's pending #215, #223, both). The flow (flow.sql) fails before this file (QA-3) and passes after it: nothing
# about the target is left in any table the erasure covers, and every row of another customer and another business is
# unchanged. The rollback restores zella_erase_customer and zella_fulfil_data_rights_request exactly (definition,
# owner, grants) and drops the new functions and triggers. race.sh books an appointment while the erasure runs (two
# sessions; the booking's description proves the customer row is locked before the erasure's first write). late.sql
# (D-232) fails before the file and passes after: a late message or Meta reply on an erased customer's conversation, or
# a row linking the erased customer, is refused, with the customer's metadata cleared by a staff member (the mark is the
# server-only 'customer_erased' audit record); an inbound email replying to the erased conversation starts a new one.
# link_race.sh: a booking made while the erasure runs is refused once it commits. meta_race.sh: a Meta reply a worker
# claimed before the erasure gets no token after it (the workflow's own call, synchronized on pg_locks). With customers
# erased, the rollback refuses (ROLLBACK_BLOCKED), also after a staff member cleared their metadata. rollback_race.sh: a
# rollback during an erasure waits for it and then refuses. The cases "after #728" make zella_erase_customer and
# zella_receive_inbound_email what #728 makes of them (as_728.sql: #728's own text edits) and prove the file accepts and
# restores them. claim_test.sh: the run when its name claim session is lost.
# Run-unique database and template names, claimed for the whole run; only what the run made is dropped, by its OID.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZER_DB:-zer_erase_ev_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zer_erase_ev_tpl_$$_$RANDOM}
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
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
MIG="$REPO/sql/zella_erase_customer_everything.sql"
RB="$REPO/sql/rollback/zella_erase_customer_everything_rollback.sql"
FLOW="$REPO/tests/erase_customer_everything/flow.sql"
pass=0; fail=0
ok() { pass=$((pass + 1)); echo "ok   $*"; }
bad() { fail=$((fail + 1)); echo "FAIL $*"; }
q() { "${P[@]}" -d "$DB" "$@"; }
# a fingerprint that could not be read fails the run (never two empty reads compared as equal)
snapshot() { q -c "select pg_get_functiondef(oid), proowner, proacl from pg_proc where oid in ('public.zella_erase_customer(uuid,uuid)'::regprocedure, 'public.zella_fulfil_data_rights_request(uuid,text)'::regprocedure,
                     'public.zella_meta_record_send(uuid,boolean,text,text,boolean,boolean)'::regprocedure, 'public.zella_receive_inbound_email(text,jsonb)'::regprocedure) order by oid" \
  || zclaim_fail "the functions' fingerprint could not be read"; }
# any of the file's new objects present: the helper, the D-232 guards and their triggers, the Meta send token
helper() { q -c "select to_regprocedure('public.zella_erase_customer_records(uuid,uuid)') is not null or to_regprocedure('public.zella_conversation_erased(uuid)') is not null
                   or to_regprocedure('public.zella_erased_customer_guard()') is not null or to_regprocedure('public.zella_meta_send_token(uuid)') is not null
                   or to_regprocedure('public.zella_customer_erased(uuid)') is not null or to_regprocedure('public.zella_erased_customer_link_guard()') is not null
                   or exists (select 1 from pg_trigger where tgname in ('zella_erased_customer_guard', 'zella_erased_customer_link_guard'))"; }
# every customer_id column that references customers has the link guard, except the three the file names (NN-8, D-139)
unguarded() { q -c "select coalesce(string_agg(c.conrelid::regclass::text, ', ' order by 1), '') from pg_constraint c join pg_attribute a on a.attrelid = c.conrelid and a.attnum = c.conkey[1]
                     where c.contype = 'f' and c.confrelid = 'public.customers'::regclass and a.attname = 'customer_id'
                       and c.conrelid not in ('public.contact_consents'::regclass, 'public.email_unsubscribe_tokens'::regclass, 'public.data_rights_requests'::regclass)
                       and not exists (select 1 from pg_trigger t where t.tgrelid = c.conrelid and t.tgname = 'zella_erased_customer_link_guard' and t.tgenabled = 'O')"; }
emd5() { q -c "select md5(pg_get_functiondef('public.zella_receive_inbound_email(text,jsonb)'::regprocedure))"; }
LATE="$REPO/tests/erase_customer_everything/late.sql"
fmd5() { q -c "select md5(pg_get_functiondef('public.zella_erase_customer(uuid,uuid)'::regprocedure))"; }

# label, files applied first (main's pending versions, then PR #680's and #684's files; "+728" then makes the two
# functions #728's versions, as_728.sql), md5s expected after this file: zella_erase_customer, zella_receive_inbound_email
Q="sql/zella_erase_customer_qualification.sql sql/zella_erase_customer_lost_reason.sql"
S=sql/zella_inbound_email_sender.sql
cases=(
  "production|$Q                                                                                             |739c8cb28ece4783e2048bf53dc67b2b|d973c3497143a789fb12f26b3c9de270"
  "with #215|sql/zella_erase_customer_resolution_note.sql $Q                                                  |68810614a965fd3270d863e66170431f|d973c3497143a789fb12f26b3c9de270"
  "with #223|sql/zella_customer_erasure_hold.sql $Q                                                           |93b5948fd34fcdf9bb288c5038f629a3|d973c3497143a789fb12f26b3c9de270"
  "with #215, #223 and the email sender file|sql/zella_erase_customer_resolution_note.sql sql/zella_customer_erasure_hold.sql $S $Q |972a3f6cad165091985dcca399d6e217|d9ab498e48124d06b0f899c1959e1459"
  "production, after #728|$Q +728                                                                            |9dac5579d80c192714ec0284a8985207|e57768c05626257a21cc961a2cf7db2b"
  "with #215, after #728|sql/zella_erase_customer_resolution_note.sql $Q +728                                 |40f24df75c483ade4edc19b9d1e17b71|e57768c05626257a21cc961a2cf7db2b"
  "with #223, after #728|sql/zella_customer_erasure_hold.sql $Q +728                                          |dbbba4c11318d0391333a0b27d52ba75|e57768c05626257a21cc961a2cf7db2b"
  "with #215, #223 and the email sender file, after #728|sql/zella_erase_customer_resolution_note.sql sql/zella_customer_erasure_hold.sql $S $Q +728 |12710692940f06df240ac99b6936c802|a9e56fe215d8ddda76723dc4382a93c6"
)
for c in "${cases[@]}"; do
  IFS='|' read -r label pre want ewant <<< "$c"; want=${want// /}; ewant=${ewant// /}
  { zclaim_check; zclaim_build > /dev/null; } || { bad "$label: build"; continue; }
  for f in $pre; do
    if [ "$f" = +728 ]; then q -f "$REPO/tests/erase_customer_everything/as_728.sql" > /dev/null || bad "$label: #728's versions"
    else q -f "$REPO/$f" > /dev/null || bad "$label: setup $f"; fi
  done
  before=$(snapshot)
  out=$(q -f "$FLOW" 2>&1)
  [[ $? -ne 0 && "$out" == *'TEST_FAIL'* ]] && ok "$label: without the file the erasure leaves data behind" || bad "$label: flow before the file: $out"
  out=$(q -f "$LATE" 2>&1)
  [[ $? -ne 0 && "$out" == *'TEST_FAIL'* ]] && ok "$label: without the file a late message is written to an erased customer's conversation" || bad "$label: late writes before the file: $out"
  q -f "$MIG" > /dev/null && q -f "$MIG" > /dev/null && ok "$label: applies, and again" || bad "$label: apply"
  [ "$(fmd5)" = "$want" ] && ok "$label: new version $want" || bad "$label: md5 $(fmd5)"
  [ "$(emd5)" = "$ewant" ] && ok "$label: zella_receive_inbound_email at $ewant" || bad "$label: email md5 $(emd5)"
  u=$(unguarded); [ -z "$u" ] && ok "$label: every customer_id that links a customer has the link guard (but the three opt-out and request tables)" || bad "$label: no link guard on $u"
  [ "$(q -c "select md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure))")" = c63e4a461987dc90c41edd5f0e09f75f ] && ok "$label: zella_erase_customer_records at c63e4a46" || bad "$label: helper md5"
  [ "$(q -c "select bool_or(has_function_privilege(r, 'public.zella_erase_customer_records(uuid,uuid)', 'execute')) from unnest(array['anon', 'authenticated', 'service_role']) r")" = f ] && ok "$label: nobody but its owner can call zella_erase_customer_records" || bad "$label: helper grants"
  [ "$(q -c "select md5(pg_get_functiondef('public.zella_fulfil_data_rights_request(uuid,text)'::regprocedure))")" = 1c641c8d8181871e4cbf6755f1c378c0 ] && ok "$label: zella_fulfil_data_rights_request at 1c641c8d" || bad "$label: fulfil md5"
  out=$(q -f "$FLOW" 2>&1) && ok "$label: nothing about the customer left in any covered table, other customer and other business untouched, wrong roles refused" || bad "$label: flow: $out"
  out=$(q -f "$LATE" 2>&1) && ok "$label: a late message or Meta reply on the erased customer's conversation is refused (CUSTOMER_ERASED), another customer's still written" || bad "$label: late writes: $out"
  [ "$(q -c "select md5(pg_get_functiondef('public.zella_meta_record_send(uuid,boolean,text,text,boolean,boolean)'::regprocedure))")" = 80c578ebe51f115fe37042140eaf88fc ] && ok "$label: zella_meta_record_send at 80c578eb" || bad "$label: record_send md5"
  [ "$(q -c "select bool_or(has_function_privilege(r, 'public.zella_conversation_erased(uuid)', 'execute') or has_function_privilege(r, 'public.zella_erased_customer_guard()', 'execute')
                                or has_function_privilege(r, 'public.zella_customer_erased(uuid)', 'execute') or has_function_privilege(r, 'public.zella_erased_customer_link_guard()', 'execute')) from unnest(array['anon', 'authenticated', 'service_role']) r")|$(q -c "select has_function_privilege('anon', 'public.zella_meta_send_token(uuid)', 'execute') or has_function_privilege('authenticated', 'public.zella_meta_send_token(uuid)', 'execute')")|$(q -c "select has_function_privilege('service_role', 'public.zella_meta_send_token(uuid)', 'execute')")" = "f|f|t" ] \
    && ok "$label: the guard helpers have no grants; the Meta send token is the server's only" || bad "$label: new grants"
  q -f "$RB" > /dev/null && q -f "$RB" > /dev/null && ok "$label: rolls back, and again" || bad "$label: rollback"
  [ "$(snapshot)" = "$before" ] && [ "$(helper)" = f ] && ok "$label: rollback restores definition, owner and grants exactly and drops the new function" || bad "$label: rollback drift"
  [ "$(q -c "select md5(pg_get_functiondef('public.zella_fulfil_data_rights_request(uuid,text)'::regprocedure))")" = ba75daeee40c586aa63d36f6a0ed57a6 ] && ok "$label: rollback restores production's zella_fulfil_data_rights_request" || bad "$label: fulfil rollback"
  q -f "$MIG" > /dev/null && [ "$(fmd5)" = "$want" ] && ok "$label: applies again after the rollback" || bad "$label: reapply"
done

# an appointment booked while the erasure runs is erased too: the erasure waits for it (race.sh)
{ zclaim_check; zclaim_build > /dev/null; } && for f in $Q; do q -f "$REPO/$f" > /dev/null; done && q -f "$MIG" > /dev/null || bad "build for the race"
# the rollback never runs while an erasure that will mark its customer is in flight (rollback_race.sh): first, while no
# customer is erased under the file yet
out=$(bash "$REPO/tests/erase_customer_everything/rollback_race.sh" "$DB" 2>&1); [ "$out" = RB_RACE_OK ] && ok "a rollback that comes while an erasure holds its customer waits for it, then refuses (ROLLBACK_BLOCKED)" || bad "rollback race: $out"
out=$(bash "$REPO/tests/erase_customer_everything/race.sh" "$DB" 2>&1); [ "$out" = RACE_OK ] && ok "an appointment booked as the erasure starts is erased too, its description included (the customer row is locked before the first write)" || bad "race: $out"
# a booking made while the erasure runs waits for it and is then refused (link_race.sh, erasure first)
out=$(bash "$REPO/tests/erase_customer_everything/link_race.sh" "$DB" 2>&1); [ "$out" = LINK_RACE_OK ] && ok "a booking made while the erasure runs waits for it and is refused (CUSTOMER_ERASED), nothing kept" || bad "link race: $out"
# a Meta reply a worker claimed before the erasure is never sent after it (meta_race.sh: the workflow's own call, waiting on the locks)
out=$(bash "$REPO/tests/erase_customer_everything/meta_race.sh" "$DB" 2>&1); [ "$out" = META_RACE_OK ] && ok "a Meta reply claimed before the erasure gets no token after it and is cancelled, never queued again" || bad "meta race: $out"
# customers were erased: the rollback refuses (the file's guards keep late details out, D-232), nothing changes; the
# count is the server's own 'customer_erased' audit records, so a member clearing the customers' metadata changes nothing
q -c "update public.customers set metadata = '{}'::jsonb where status = 'archived' and first_name = 'Deleted'" > /dev/null
before=$(snapshot); n=$(q -c "select count(distinct entity_id) from public.audit_logs where entity_type = 'customer' and action = 'customer_erased'")
out=$(q -f "$RB" 2>&1); [[ "$out" == *"ROLLBACK_BLOCKED: $n customer(s) were erased"* && "$n" -gt 0 && "$(snapshot)" == "$before" && "$(helper)" == t ]] \
  && ok "with $n customer(s) erased (their metadata cleared, as a member can), the rollback refuses (ROLLBACK_BLOCKED, naming the count), nothing changes" || bad "rollback while erased: $out"

# without PR #680's and #684's files first (production's version as it is), this file refuses and changes nothing
{ zclaim_check; zclaim_build > /dev/null; } || bad "build for the order check"
before=$(snapshot)
out=$(q -f "$MIG" 2>&1); [[ "$out" == *VERSION_MISMATCH* && "$(snapshot)" == "$before" && "$(helper)" == f ]] && ok "refused on production's version without PR #680's and #684's files first (VERSION_MISMATCH), nothing changes" || bad "order guard: $out"
# guards: an unknown version and a wrong isolation level change nothing
q -c "create or replace function public.zella_erase_customer(p_business_id uuid, p_customer_id uuid) returns text language sql as \$f\$ select 'other version' \$f\$" > /dev/null
before=$(snapshot)
out=$(q -f "$MIG" 2>&1); [[ "$out" == *VERSION_MISMATCH* && "$(snapshot)" == "$before" ]] && ok "an unknown version is refused (VERSION_MISMATCH), nothing changes" || bad "guard: $out"
out=$(q -f "$RB" 2>&1); [[ "$out" == *ROLLBACK_DRIFT* && "$(snapshot)" == "$before" ]] && ok "the rollback refuses an unknown version (ROLLBACK_DRIFT), nothing changes" || bad "rollback guard: $out"
out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' q -f "$MIG" 2>&1); [[ "$out" == *ISOLATION_REQUIRED* ]] && ok "refused outside read committed" || bad "isolation: $out"
echo "erase_customer_everything: $pass passed, $fail failed"
[ "$fail" -eq 0 ]; ZCLAIM_STATUS=$?
exit "$ZCLAIM_STATUS"
