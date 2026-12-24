#!/usr/bin/env bash
# sql/zella_merge_keeps_opt_out.sql (owner decision D-247) on ISOLATED copies of production's database
# (tests/lib/build_live.sh) with sql/zella_consent_tie_opt_out.sql applied (it needs zella_consent_latest), never
# production (QA-1). Made up data (SEC-4). Checks: the behavior fails on production and
# passes after the file; read committed only; applies twice; grants and owner unchanged; drift stops the file and the
# rollback; the rollback refuses a missing archived original; the rollback is exact, twice; the finding is back; the
# file applies again.
set -u
export ZLIVE_BUSINESSES=1   # a business written as live gets its fallback number first, as a real one (tests/lib/live_businesses.sql)
# Two runs, one after the other (23 Dec 2026): on the state #728 was written for (before sql/zella_message_caller_match.sql,
# with the messaging safety order applied here), and on production just before #728's files, where that order is already applied. A check
# about a file production already has belongs to the first run only (ZBASE=past). ZBASE=past or now runs one of them.
if [ -z "${ZBASE:-}" ]; then
  rc=0; for z in past now; do echo "---- base: $z"; ZBASE=$z "$0" "$@" || rc=1; done
  HERE_="$(cd "$(dirname "$0")" && pwd)"; "$HERE_/../lib/behavior_now.sh" "$HERE_/behavior.sql" || rc=1; exit $rc
fi
# "now" is production just before #728's own files (applied 23 Dec 2026), the first of which is the tie file
UNTIL=(--until zella_consent_tie_opt_out); [ "$ZBASE" = past ] && UNTIL=(--until zella_message_caller_match)
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; HERE="$REPO/tests/merge_keeps_opt_out"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
RID=$(printf '%s' "$$:$RANDOM:$(date +%s%N)" | md5sum | cut -c1-8)   # run-unique default names
# ZTEST_DB names this run's databases. Leave it unset for a run-unique name. Two runs given the same ZTEST_DB at once:
# the second is refused before it builds anything (the whole-run name claim below; CodeAnt on #728,
# tests/merge_keeps_opt_out/blive_test.sh)
DB=${ZTEST_DB:-zmko_$RID}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zmko_tpl_$RID}
# Test database names claimed for the whole run (handoff rule 8): tests/lib/name_claim.sh (#740, on main), the
# shared library, replaces this suite's inline copy (byte-identical to it as of 7fc94bd1). It owns the EXIT trap; this
# script sets ZCLAIM_STATUS and defines zclaim_on_exit for the names it derives from DB.
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
# every database this run makes is checked up front, before any is built: ZTEST_DB plus the longest suffix below must
# still be a name the isolation guard accepts (z + at most 40 characters), else the run stops here, never half way
# (CodeAnt on #728, as tests/security/run.sh does)
for sfx in _snd _mcm _cw _ec _er _cc _lt; do
  [[ "$DB$sfx" =~ ^z[a-z0-9_]{1,40}$ ]] \
    || { echo "REFUSED: '$DB$sfx' is not a test database name (z + at most 40 characters); use a ZTEST_DB of at most $((41 - 4)) characters" >&2; exit 1; }
done
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
M="$REPO/sql/zella_merge_keeps_opt_out.sql"; R="$REPO/sql/rollback/zella_merge_keeps_opt_out_rollback.sql"
# every file this run applies is noted with its real result (STEPS); a failure prints the ones since the last check that passed,
# from the run that failed, and what that copy holds. Nothing is applied again to describe a failure (23 Dec 2026)
STEPS=$(mktemp); WHY=""
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); : > "$STEPS"; }
bad() { local d; d=$(tail -1 "$STEPS" | cut -d' ' -f1)
  echo "FAIL $*"; fails=$((fails + 1)); [ -s "$STEPS" ] && { sed 's/^/     step: /' "$STEPS"; echo "     $d now holds: $(holds "$d")"; }; : > "$STEPS"; }
# this run's own databases (handoff rule 8; CodeAnt-prep review on #728): DB and the template are claimed for the whole
# run above (zclaim_init), and every name derived from DB is claimed on the same session before anything is built
# (zclaim_more), so a second run given the same ZTEST_DB is refused before it builds anything. Each claimed name must
# be absent (this run makes every database it uses); its OID is recorded after every build, a failed one included, and
# only a database with its recorded OID is ever dropped, after its test or at exit (zclaim_drop); a failed lookup, a
# failed drop or a database left under a claimed name without a recorded OID fails the run (QA-1)
declare -A MADE=() CLAIMED=()
zclaim_more() { # name...: claimed on this run's claim session, and absent
  local n o
  for n in "$@"; do
    o=$(zclaim_ask "select pg_try_advisory_lock(hashtextextended('zella_test_db:' || '$n', 0));") \
      || { echo "REFUSED: the claim session stopped answering while claiming $n"; exit 1; }
    [ "$o" = t ] || { echo "REFUSED: another run is using the name $n (use another ZTEST_DB)"; exit 1; }
    o=$(zclaim_oid "$n") || { echo "REFUSED: could not check whether database $n exists; nothing was dropped or made"; exit 1; }
    [ -z "$o" ] || { echo "REFUSED: database $n already exists; this run uses only databases it makes (use another ZTEST_DB)"; exit 1; }
    CLAIMED[$n]=1
    # listed with the run's claimed names, so main's tests/lib/build_live.sh (#740) builds it only under this live claim
    export ZELLA_NAME_CLAIMED="$ZELLA_NAME_CLAIMED $n"
  done; }
dboid() { "${P[@]}" -d postgres -c "select oid from pg_database where datname = '$1'"; }
. "$REPO/tests/lib/messaging_safety_base.sh"
# which files a copy holds, by the originals they archived: all of them (blive compares copies with it), and the ones named here in words
archived() { "${P[@]}" -d "$1" -c "select string_agg(distinct migration, ' ' order by migration) from public.zella_function_archive" 2>&1 | tail -1; }
holds() { local a f o=""; a=$(archived "$1"); for f in zella_message_caller_match zella_merge_ledger zella_live_switches zella_contact_window zella_consent_tie_opt_out zella_merge_keeps_opt_out; do
    [[ " $a " == *" $f "* ]] && o="$o, $f"; done; case "$a" in *rror*|*FATAL*) echo "$a";; *) [ -n "$o" ] && echo "${o#, }" || echo "none of the files this suite is about";; esac; }
# the files production got from zella_message_caller_match on: a copy of the past base holds none of them
LATE=$(sed -e 's/#.*//' -e 's/[[:space:]]//g' "$REPO/sql/MANIFEST" | sed -n '/^zella_message_caller_match$/,$p')
[ "$(wc -l <<< "$LATE")" -gt 100 ] || { echo "REFUSED: sql/MANIFEST doesn't list zella_message_caller_match and what came after it"; exit 1; }
ASKED=""   # what the first copy holds; every later copy must hold the same
in_state() { # db: the copy just built is in the state asked for (tests/lib/build_live.sh once built production now for the past base, without a word)
  local a f; a=$(archived "$1")
  [[ "$a" == zella_* ]] || { WHY="what $1 holds could not be read: $a"; return 1; }
  if [ "$ZBASE" = past ]; then
    f=$(tr ' ' '\n' <<< "$a" | grep -Fx -f <(echo "$LATE") | tr '\n' ' '); [ -z "$f" ] || { WHY="$1 was asked for as production before zella_message_caller_match, but it holds $(wc -w <<< "$f") files that came with it or after, such as ${f%% *}"; return 1; }
  else
    for f in zella_message_caller_match zella_contact_window; do [[ " $a " == *" $f "* ]] || { WHY="$1 was asked for as production now, but it lacks $f"; return 1; }; done
  fi
  [ "${ASKED:=$a}" = "$a" ] || { WHY="$1 doesn't hold what this run's first copy holds: $(diff <(tr ' ' '\n' <<< "$ASKED") <(tr ' ' '\n' <<< "$a") | grep '^[<>]' | head -3 | tr '\n' ' ')"; return 1; }; }
# every copy is built on the messaging safety base (live switches #730 and contact window #731 first; ruling on #728,
# CodeAnt 4835721674), unless "production" is given as the second argument
blive() { # db [production]: tests/lib/build_live.sh onto a name this run claimed, from its own template; the OID recorded either way; WHY says why not
  local rc o log
  WHY=""; log=$(mktemp)
  if [ "$1" = "$DB" ]; then zclaim_build "${UNTIL[@]}" > "$log" 2>&1; rc=$?
  else
    [ -n "${CLAIMED[$1]:-}" ] || { WHY="$1 is not a name this run claimed"; echo "FAIL $WHY" >&2; rm -f "$log"; return 1; }
    zclaim_check
    ZPG_TEMPLATE=$ZCLAIM_TPL "$REPO/tests/lib/build_live.sh" "$1" "${UNTIL[@]}" > "$log" 2>&1; rc=$?
    zclaim_record   # the template, when this build made it
    o=$(zclaim_oid "$1") && [[ "$o" =~ ^[0-9]+$ ]] && MADE[$1]=$o
  fi
  if [ $rc != 0 ]; then WHY="the build of $1 failed (exit $rc): $(tail -2 "$log" | tr '\n' ' ')"
  elif ! in_state "$1"; then rc=1
  elif [ "${2:-}" != production ]; then o=$(zella_messaging_safety_base "$1" 2>&1) || { rc=1; WHY="$o"; }; fi
  rm -f "$log"; return $rc
}
ready() { # db file...: a copy in the state asked for, with these files of sql/ applied; WHY says which step failed, and what is there
  local db=$1 f e; shift
  blive "$db" > /dev/null || return 1
  for f in "$@"; do e=$(err "$db" "$REPO/sql/$f.sql"); [ -z "$e" ] || { WHY="sql/$f.sql on $db: $e"; return 1; }; done; }
dropmade() { # db (a derived name): dropped only while it is the very database this run made (its recorded OID)
  zclaim_drop "$1" "${MADE[$1]:-}" 0; unset "MADE[$1]"; }
zclaim_on_exit() { # the derived names, after the claim's own cleanup of DB and the template (KEEP=1 keeps them)
  local d; rm -f "$STEPS"; [ "${KEEP:-}" = 1 ] && return 0
  for d in "${!CLAIMED[@]}"; do dropmade "$d"; done; }
zclaim_more $(for sfx in _snd _mcm _cw _ec _er _cc _lt; do echo "$DB$sfx"; done)
# err: "" only when the whole file really ran (psql said so); else its error code (ERROR when it has none), or NO_RESULT with
# psql's own words when there was no answer from the file at all: a lost connection, a missing database. errline: the whole message
errline() { local out rc m; out=$("${P[@]}" -d "$1" "${@:3}" -f "$2" 2>&1); rc=$?
  m=$(sed -nE 's/^.*ERROR: +//p' <<< "$out" | sed -n 1p)
  [ -n "$m" ] || [ $rc = 0 ] || m="NO_RESULT: psql exit $rc: $(tail -1 <<< "$out")"
  echo "$1 $(basename "$2"): ${m:-applied}" >> "$STEPS"; printf '%s' "$m"; }
err() { local m; m=$(errline "$@"); [ -z "$m" ] && return 0; if [[ "$m" =~ ^([A-Z_]+): ]]; then echo "${BASH_REMATCH[1]}"; else echo ERROR; fi; }
q() { "${P[@]}" -d "$1" -c "$2" 2>&1 | tail -1; }
# a fingerprint that can't be read fails the run (#292's run.sh; CodeAnt-prep review on #728): piped straight into
# md5sum, two failed reads hashed alike and an "unchanged" check passed vacuously. The failure is recorded (zclaim_fail,
# so the run fails), and the value given back is unique, so it matches nothing
fp() { local out; if out=$("${P[@]}" -d "$1" -f "$REPO/sql/live/fingerprint.sql" 2> /dev/null) && [ -n "$out" ]; then
    printf '%s\n' "$out" | md5sum | cut -c1-32
  else zclaim_fail "the structure fingerprint of $1 could not be read; every check comparing it is void" >&2; echo "FP_FAILED_${RANDOM}_${RANDOM}_$(date +%s%N)"; fi; }
# waits until the session named $2 (a run-unique application_name) holds a granted lock on public.customers in database
# $1, read from pg_locks after pg_stat_clear_snapshot(), so a lock check starts only once its holder has the lock (no
# sleeps; backend review on #728); prints 1 once held, 0 if not within 600 reads
held_on_customers() { local i n
  for i in $(seq 1 600); do
    n=$(q "$1" "select pg_stat_clear_snapshot(); select count(*) from pg_locks l join pg_stat_activity a on a.pid = l.pid where a.application_name = '$2' and l.granted and l.relation = 'public.customers'::regclass")
    [ "$n" -ge 1 ] 2> /dev/null && { echo 1; return 0; }
  done; echo 0; }
behavior() { "${P[@]}" -d "$1" -f "$HERE/behavior.sql" 2>&1 | grep -E '^ALL PASSED$|FAILED|ERROR' | head -1; }
F="'public.zella_merge_customers(uuid,uuid,uuid)'::regprocedure"
# every existing function this file edits: grants, owner, security definer and settings must stay as they were
EDITED="'public.zella_merge_customers(uuid,uuid,uuid)', 'public.zella_unsubscribe_email(text)', 'public.zella_record_consent(uuid,text,text,text,uuid,text,text,text,text,jsonb)', 'public.zella_handle_inbound_sms_keyword(uuid,text,text)', 'public.zella_set_contact_preferences(uuid,uuid,text,boolean,boolean,boolean)', 'public.zella_receive_inbound_email(text,jsonb)', 'public.zella_record_email_event(text,jsonb,text)', 'public.zella_move_open_work(uuid,uuid,uuid)', 'public.zella_offboard_member(uuid,uuid,uuid)', 'public.zella_recover_orphaned_work()', 'public.zella_rebalance_assignments()', 'public.zella_queue_lead_reactivation(integer)', 'public.zella_erase_customer(uuid,uuid)', 'public.zella_resolve_duplicate(uuid,text)'"
acl="select count(*) || ' ' || string_agg(p || '=' || coalesce(x.proacl::text, '') || ':' || x.proowner::regrole::text || ':' || x.prosecdef || ':' || coalesce(array_to_string(x.proconfig, ','), ''), ' ' order by p) from unnest(array[$EDITED]) p join pg_proc x on x.oid = p::regprocedure"
ready "$DB" zella_merge_ledger || { echo "FAIL build: $WHY"; exit 1; }
# it uses zella_consent_latest, from sql/zella_consent_tie_opt_out.sql: before that, it refuses and changes nothing
p0=$(fp "$DB")
[ "$(errline "$DB" "$M")" = "VERSION_MISMATCH: apply sql/zella_consent_tie_opt_out.sql first (zella_consent_latest is missing)" ] \
  && [ "$(fp "$DB")" = "$p0" ] && ok "before sql/zella_consent_tie_opt_out.sql it refuses, naming that file, changing nothing" || bad "dependency guard"
[ "$(err "$DB" "$REPO/sql/zella_consent_tie_opt_out.sql")" = "" ] || { bad "apply sql/zella_consent_tie_opt_out.sql"; exit 1; }
before=$(fp "$DB"); before_acl=$(q "$DB" "$acl")
case "$(behavior "$DB")" in *FAILED*) ok "the behavior fails on the messaging safety base as it is, with the tie rule (a merge undoes an opt-out)";; *) bad "the behavior didn't fail without the file";; esac
[ "$(err "$DB" "$M" -c 'set default_transaction_isolation = serializable')" = "ISOLATION_REQUIRED" ] \
  && [ "$(fp "$DB")" = "$before" ] && ok "refuses outside read committed, changing nothing" || bad "isolation guard"
# merges made before this file go into the merge ledger from their customer.merged audit records only (ruling on #728):
# one real merge in business A; a record naming another business's customer, and one with no valid merged_from, add
# nothing; a second run adds nothing (DB-2)
q "$DB" "insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('0e5b0000-0000-0000-0000-0000000000a1', 'Backfill A', 'UTC', true, 'active'), ('0e5b0000-0000-0000-0000-0000000000a2', 'Backfill B', 'UTC', true, 'active');
  insert into public.customers (id, business_id, first_name, status) values ('0e5b0000-0000-0000-0000-000000000001', '0e5b0000-0000-0000-0000-0000000000a1', 'Kept', 'active'),
    ('0e5b0000-0000-0000-0000-000000000002', '0e5b0000-0000-0000-0000-0000000000a1', 'Dropped', 'archived'), ('0e5b0000-0000-0000-0000-000000000003', '0e5b0000-0000-0000-0000-0000000000a2', 'Other', 'active');
  insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data, created_at) values
    ('0e5b0000-0000-0000-0000-0000000000a1', 'customer.merged', 'customer', '0e5b0000-0000-0000-0000-000000000001', '{\"merged_from\": \"0e5b0000-0000-0000-0000-000000000002\"}', '2026-11-20 10:00:00+00'),
    ('0e5b0000-0000-0000-0000-0000000000a1', 'customer.merged', 'customer', '0e5b0000-0000-0000-0000-000000000001', '{\"merged_from\": \"0e5b0000-0000-0000-0000-000000000003\"}', '2026-11-21 10:00:00+00'),
    ('0e5b0000-0000-0000-0000-0000000000a1', 'customer.merged', 'customer', '0e5b0000-0000-0000-0000-000000000001', '{\"merged_from\": \"x\"}', '2026-11-22 10:00:00+00')" > /dev/null
# the dropped record as production's merge left it: archived, its metadata naming the kept record (merged_into)
q "$DB" "update public.customers set metadata = coalesce(metadata, '{}'::jsonb) || '{\"merged_into\": \"0e5b0000-0000-0000-0000-000000000001\"}' where id = '0e5b0000-0000-0000-0000-000000000002'" > /dev/null
# merges made by production's own merge before this file, one of whose dropped records a member later un-archived and
# gave a phone again (update_customer; the backend specialist's probe bf.sh on #728; NN-8): only a dropped record still
# archived, whose merged_into is the audit's kept record, goes into the ledger, so a do-not-text on the un-archived
# record stays on it and never reaches the kept customer
BF=0e5b0000-0000-0000-0000-0000000000b1; BO=0e5b0000-0000-0000-0000-0000000000e1
BK1=0e5b0000-0000-0000-0000-000000000011; BD1=0e5b0000-0000-0000-0000-000000000012; BK2=0e5b0000-0000-0000-0000-000000000021; BD2=0e5b0000-0000-0000-0000-000000000022
BAS="select set_config('request.jwt.claims', '{\"sub\": \"$BO\", \"role\": \"authenticated\", \"aal\": \"aal2\"}', true); set local role authenticated;"
"${P[@]}" -d "$DB" > /dev/null <<SQL || bad "legacy merge fixtures"
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('$BF', 'Backfill legacy', 'UTC', true, 'active');
insert into auth.users (id, email, email_confirmed_at) values ('$BO', 'owner@backfill.test', now());
insert into public.profiles (id) values ('$BO') on conflict do nothing;
insert into public.business_members (business_id, user_id, role, status) values ('$BF', '$BO', 'owner', 'active');
insert into public.customers (id, business_id, first_name, phone) values ('$BK1', '$BF', 'K1', '+15555559001'), ('$BD1', '$BF', 'D1', '+15555559002'),
  ('$BK2', '$BF', 'K2', '+15555559003'), ('$BD2', '$BF', 'D2', '+15555559004');
begin; $BAS select public.zella_merge_customers('$BF', '$BK1', '$BD1'); commit;
begin; $BAS select public.zella_merge_customers('$BF', '$BK2', '$BD2'); commit;
begin; $BAS select public.update_customer('$BF', '$BD2', p_status => 'active', p_phone => '+15555559004'); commit;
SQL
[ "$(err "$DB" "$M")" = "" ] && ok "applies on production's state" || bad "apply"
bf=$(q "$DB" "select coalesce(string_agg(business_id || ':' || dropped_id || '>' || kept_id || '@' || merged_at, ' '), '') from public.zella_customer_merges where business_id = '0e5b0000-0000-0000-0000-0000000000a1'")
[ "$bf" = "0e5b0000-0000-0000-0000-0000000000a1:0e5b0000-0000-0000-0000-000000000002>0e5b0000-0000-0000-0000-000000000001@2026-11-20 10:00:00+00" ] \
  && ok "the merge ledger is filled from the customer.merged audit records only (another business's customer and a bad id add nothing)" || bad "ledger backfill: [$bf]"
bl=$(q "$DB" "select coalesce(string_agg(right(dropped_id::text, 2) || '>' || right(kept_id::text, 2), ' ' order by dropped_id), '') from public.zella_customer_merges where business_id = '$BF'")
"${P[@]}" -d "$DB" > /dev/null 2>&1 <<SQL
begin; $BAS select public.zella_set_contact_preferences('$BF', '$BD2', null, true, null, null); commit;
SQL
[ "$bl" = "12>11" ] && [ "$(q "$DB" "select do_not_sms from public.customers where id = '$BD2'")" = t ] && [ "$(q "$DB" "select coalesce(do_not_sms, false) from public.customers where id = '$BK2'")" = f ] \
  && ok "a legacy merge whose dropped record was un-archived stays out of the ledger: a do-not-text on that record stays on it, never the kept customer" \
  || bad "legacy backfill with an un-archived record: ledger [$bl] D2 dnt=$(q "$DB" "select do_not_sms from public.customers where id = '$BD2'") K2 dnt=$(q "$DB" "select do_not_sms from public.customers where id = '$BK2'")"
# the customer key trigger decides "merged away" from the ledger only (backend review on #728): that un-archived record
# (its metadata still says merged_into) can be archived and un-archived again; a record the ledger holds as merged away
# still can't (CUSTOMER_MERGED), and its metadata keys stay
ar=$("${P[@]}" -d "$DB" 2>&1 <<SQL
begin; $BAS select public.update_customer('$BF', '$BD2', p_status => 'archived'); commit;
begin; $BAS select public.update_customer('$BF', '$BD2', p_status => 'active'); commit;
SQL
)
rd=$("${P[@]}" -d "$DB" 2>&1 <<SQL
begin; $BAS select public.update_customer('$BF', '$BD1', p_status => 'active'); commit;
SQL
)
! grep -q ERROR <<< "$ar" && [ "$(q "$DB" "select status || ':' || (metadata ? 'merged_into') from public.customers where id = '$BD2'")" = "active:true" ] \
  && grep -q "CUSTOMER_MERGED" <<< "$rd" && [ "$(q "$DB" "select status || ':' || (metadata ? 'merged_into') from public.customers where id = '$BD1'")" = "archived:true" ] \
  && ok "the key trigger follows the ledger: an un-archived record outside it can be archived and un-archived again; a ledger-merged record still can't (CUSTOMER_MERGED)" \
  || bad "key trigger and the ledger: archive/unarchive [$(grep -m1 ERROR <<< "$ar")] D2 $(q "$DB" "select status from public.customers where id = '$BD2'"); merged [$(grep -m1 ERROR <<< "$rd")]"
after=$(fp "$DB")
[ "$(err "$DB" "$M")" = "" ] && [ "$(fp "$DB")" = "$after" ] && ok "applies twice; the second run changes nothing (DB-2)" || bad "second apply"
[ "$(err "$DB" "$REPO/sql/zella_consent_tie_opt_out.sql")" = "" ] && [ "$(fp "$DB")" = "$after" ] \
  && ok "sql/zella_consent_tie_opt_out.sql runs again after this file (which edits its zella_unsubscribe_email) and changes nothing (DB-2)" || bad "tie file again after this file"
[ "$(q "$DB" "select count(*) from public.zella_customer_merges where business_id = '0e5b0000-0000-0000-0000-0000000000a1'")" = 1 ] && ok "a second run adds nothing to the merge ledger" || bad "ledger backfill twice"
[ "$(q "$DB" "$acl")" = "$before_acl" ] && [ "${before_acl%% *}" = 14 ] && ok "grants, owner, security definer and settings of all 14 functions this file edits unchanged" \
  || bad "grants changed: $(diff <(tr ' ' '\n' <<< "$before_acl") <(tr ' ' '\n' <<< "$(q "$DB" "$acl")") | grep '^[<>]' | head -2)"
[ "$(q "$DB" "select bool_or(has_function_privilege(r, p, 'execute')) from unnest(array['anon', 'authenticated', 'service_role']) r, unnest(array['public.zella_consent_customer_guard()', 'public.zella_merged_flag_carry()', 'public.zella_customer_resolve_merged(uuid,uuid)', 'public.zella_customer_lock_final(uuid,uuid)', 'public.zella_customer_merged_away(uuid,uuid)', 'public.zella_customer_merge_keys()']) p")" = f ] \
  && ok "the consent write guard, the flag carry and the merge helpers are callable by nobody (server only)" || bad "trigger function grants"
# the customer-structure lock (backend review on #728): every function that writes more than one customer row in one
# transaction takes the business's merge lock in shared mode before its first customer write, and
# zella_resolve_duplicate takes it exclusive before it locks its review row
# a definition's code only (CodeAnt on #728): /* ... */ and -- comments are blanked before any text search below, so a
# comment that names a call or a lock never stands in for it
# literal-aware (review of fec5eaa4): a quoted string is kept whole (group 1, its doubled quotes included), and only
# what is outside one is a comment
nc() { printf '%s' "regexp_replace($1, '(''(?:[^'']|'''')*'')|/[*][^*]*[*]+(?:[^/*][^*]*[*]+)*/|--[^' || chr(10) || ']*', '\\1', 'g')"; }
NCDB=$DB
# the stripping keeps string literals (review of fec5eaa4): '--' or '/*' inside a quoted string is code, not a comment,
# and a quote inside a comment opens no string
ncin="'v := ''-- kept /* kept */''; -- gone' || chr(10) || 'w /* gone '' */ := ''it''''s'''"
ncwant="'v := ''-- kept /* kept */''; ' || chr(10) || 'w  := ''it''''s'''"
[ "$(q "$NCDB" "select $(nc "$ncin") = $ncwant")" = t ] && ok "the comment stripping keeps string literals ('--' and '/*' inside quotes) and drops only comments" \
  || bad "the comment stripping is not literal-aware: [$(q "$NCDB" "select $(nc "$ncin")")]"
writers="'public.zella_record_email_event(text,jsonb,text)', 'public.zella_move_open_work(uuid,uuid,uuid)', 'public.zella_offboard_member(uuid,uuid,uuid)', 'public.zella_recover_orphaned_work()', 'public.zella_rebalance_assignments()', 'public.zella_queue_lead_reactivation(integer)'"
lockpos="position('pg_advisory_xact_lock_shared(pg_catalog.hashtextextended(''zella_merge|''' in d)"
# the first write of any kind, on any table (an insert, update or delete, or a performed function call)
firstwrite="regexp_instr(d, '(update|insert[[:space:]]+into|delete[[:space:]]+from)[[:space:]]+public[.]|perform[[:space:]]+public[.]', 1, 1, 0, 'i')"
missingq="select coalesce(string_agg(p, ', ' order by p), '') from unnest(array[$writers]) p, lateral (select $(nc "pg_get_functiondef(p::regprocedure)") d) x where not ($lockpos between 1 and $firstwrite) or position('public.zella_customer_merged_away(' in d) = 0"
missing=$(q "$DB" "$missingq")
ed=$(q "$DB" "select $lockpos between 1 and least(position('zella_approval_ok(' in d), $firstwrite) from (select $(nc "pg_get_functiondef('public.zella_erase_customer(uuid,uuid)'::regprocedure)") d) x")
rd=$(q "$DB" "select position('pg_advisory_xact_lock(pg_catalog.hashtextextended(''zella_merge|''' in d) between 1 and position('from public.duplicate_reviews where id = p_review_id for update' in d) from (select $(nc "pg_get_functiondef('public.zella_resolve_duplicate(uuid,text)'::regprocedure)") d) x")
# and in every function that takes the business lock, shared or exclusive, it comes before the first row lock (FOR
# UPDATE, NO KEY UPDATE, SHARE or KEY SHARE), so none holds a customer while it waits for the lock (CodeAnt P1 on #728)
locked="$writers, 'public.zella_merge_customers(uuid,uuid,uuid)', 'public.zella_resolve_duplicate(uuid,text)', 'public.zella_erase_customer(uuid,uuid)'"
# every consent write that finds its customer by phone or email (CodeAnt P1 on #728): the business's customer-structure
# lock, shared, comes before it finds the customer (zella_match_customer, a phone or email lookup) and before any row
# lock, customer lock or write, so it waits for a merge in progress holding nothing
idw="'public.zella_record_consent(uuid,text,text,text,uuid,text,text,text,text,jsonb)', 'public.zella_handle_inbound_sms_keyword(uuid,text,text)', 'public.zella_receive_inbound_email(text,jsonb)', 'public.zella_set_contact_preferences(uuid,uuid,text,boolean,boolean,boolean)'"
idfirst=$(q "$DB" "select coalesce(string_agg(p, ', ' order by p), '') from unnest(array[$idw]) p, lateral (select $(nc "pg_get_functiondef(p::regprocedure)") d) x,
  lateral (select position('pg_advisory_xact_lock_shared(pg_catalog.hashtextextended(''zella_merge|''' in d) lk,
                  regexp_instr(d, 'zella_match_customer\\(|zella_digits\\(phone\\) = v_digits|lower\\((c\\.)?email\\) = |zella_customer_lock_final\\(|insert[[:space:]]+into[[:space:]]+public[.]|update[[:space:]]+public[.]|[[:<:]]for[[:space:]]+(update|no[[:space:]]+key[[:space:]]+update|share|key[[:space:]]+share)[[:>:]]', 1, 1, 0, 'i') fw) y
  where y.lk = 0 or (y.fw > 0 and y.fw < y.lk)")
[ -z "$idfirst" ] && ok "every consent write that finds its customer by phone or email takes the customer-structure lock (shared) before it finds the customer and before any lock or write" \
  || bad "the customer-structure lock comes after a customer lookup, lock or write in: $idfirst"
rowfirst=$(q "$DB" "select coalesce(string_agg(p, ', ' order by p), '') from unnest(array[$locked]) p, lateral (select $(nc "pg_get_functiondef(p::regprocedure)") d) x,
  lateral (select regexp_instr(d, 'pg_advisory_xact_lock(_shared)?\\(pg_catalog\\.hashtextextended\\(''zella_merge\\|', 1, 1, 0, 'i') lk,
                  regexp_instr(d, '[[:<:]]for[[:space:]]+(update|no[[:space:]]+key[[:space:]]+update|share|key[[:space:]]+share)[[:>:]]', 1, 1, 0, 'i') rl) y
  where y.lk = 0 or (y.rl > 0 and y.rl < y.lk)")
[ -z "$rowfirst" ] && ok "in every function that takes the business lock, it comes before the first row lock" || bad "a row lock before the business lock in: $rowfirst"
[ -z "$missing" ] && [ "$rd" = t ] && [ "$ed" = t ] \
  && ok "every multi-row customer writer takes the customer-structure lock shared before its first write of any kind and skips merged-away records (zella_customer_merged_away); an erase takes it shared before its first write; resolving a duplicate takes it exclusive before its review row" \
  || bad "customer-structure lock missing in: [$missing] resolve_duplicate: $rd erase: $ed"
# the check reads code, not comments (CodeAnt on #728): zella_move_open_work with its merged-away filter and its
# customer-structure lock renamed away, both named only in comments at the top, must be reported (rolled back: the
# result comes out in the error that ends the block)
mut=$("${P[@]}" -d "$DB" -c "do \$m\$ declare r text; begin
  execute replace(replace(replace(pg_get_functiondef('public.zella_move_open_work(uuid,uuid,uuid)'::regprocedure),
    'public.zella_customer_merged_away(', 'public.zella_customer_merged_gone('),
    \$o\$pg_advisory_xact_lock_shared(pg_catalog.hashtextextended('zella_merge|'\$o\$, \$o\$pg_advisory_xact_lock_shared(pg_catalog.hashtextextended('zella_gone|'\$o\$),
    'AS \$function\$', 'AS \$function\$' || chr(10) || \$o\$-- public.zella_customer_merged_away( after pg_advisory_xact_lock_shared(pg_catalog.hashtextextended('zella_merge|'\$o\$
      || chr(10) || '/* public.zella_customer_merged_away( */');
  execute \$q\$ $missingq \$q\$ into r;
  raise exception 'RESULT:%', r; end \$m\$" 2>&1 | sed -n 's/^.*RESULT:\(.*\)$/\1/p' | head -1)
[ "$mut" = "public.zella_move_open_work(uuid,uuid,uuid)" ] \
  && ok "a writer whose merged-away filter and customer-structure lock appear only in comments is reported (the checks read code, not comments)" \
  || bad "a comment-only filter and lock passed the writer check: got [$mut]"
q "$DB" "alter table public.contact_consents disable trigger zella_consent_customer_guard" > /dev/null
d=$(fp "$DB")
[ "$(err "$DB" "$R")" = "ROLLBACK_DRIFT" ] && [ "$(fp "$DB")" = "$d" ] && ok "the rollback refuses a disabled consent write guard (ROLLBACK_DRIFT), changing nothing" || bad "rollback with the guard disabled"
q "$DB" "alter table public.contact_consents enable trigger zella_consent_customer_guard" > /dev/null
[ "$(err "$DB" "$REPO/sql/rollback/zella_consent_tie_opt_out_rollback.sql")" = "ROLLBACK_DRIFT" ] && [ "$(fp "$DB")" = "$after" ] \
  && ok "the tie rule's rollback refuses while this file is applied (roll this back first), changing nothing" || bad "rollback order"
case "$(behavior "$DB")" in "ALL PASSED") ok "behavior: $("${P[@]}" -d "$DB" -f "$HERE/behavior.sql" 2>&1 | grep -c '^PASS ') checks pass";; *) bad "behavior: $(behavior "$DB")";; esac
# a changed zella_consent_latest (the reading the merge relies on) stops the file, changing nothing (CodeAnt P2 on #728)
CL="'public.zella_consent_latest(uuid,uuid,text,text,text,text)'::regprocedure"
cldef=$("${P[@]}" -d "$DB" -c "select pg_get_functiondef($CL)")
q "$DB" "do \$\$ begin execute regexp_replace(pg_get_functiondef($CL), 'select', 'select /* drift */', ''); end \$\$" > /dev/null
d=$(fp "$DB")
[ "$(errline "$DB" "$M")" = "VERSION_MISMATCH: zella_consent_latest is not sql/zella_consent_tie_opt_out.sql's version" ] && [ "$(fp "$DB")" = "$d" ] \
  && ok "a changed zella_consent_latest stops the file (VERSION_MISMATCH), changing nothing" || bad "consent_latest drift: $("${P[@]}" -d "$DB" -f "$M" 2>&1 | grep -m1 ERROR)"
printf '%s;\n' "$cldef" | "${P[@]}" -d "$DB" -f - > /dev/null
[ "$(fp "$DB")" = "$after" ] || bad "could not restore zella_consent_latest"
def=$("${P[@]}" -d "$DB" -c "select pg_get_functiondef($F)")
q "$DB" "do \$\$ begin execute regexp_replace(pg_get_functiondef($F), 'begin', 'begin perform 1;'); end \$\$" > /dev/null
drift=$(fp "$DB")
[ "$(err "$DB" "$M")" = "VERSION_MISMATCH" ] && [ "$(err "$DB" "$R")" = "ROLLBACK_DRIFT" ] && [ "$(fp "$DB")" = "$drift" ] \
  && ok "a changed zella_merge_customers stops the file (VERSION_MISMATCH) and the rollback (ROLLBACK_DRIFT), changing nothing" || bad "drift"
printf '%s;\n' "$def" | "${P[@]}" -d "$DB" -f - > /dev/null
[ "$(fp "$DB")" = "$after" ] || bad "could not restore after the drift check"
q "$DB" "create table public.zz_mko as select * from public.zella_function_archive where migration = 'zella_merge_keeps_opt_out'; delete from public.zella_function_archive where migration = 'zella_merge_keeps_opt_out'" > /dev/null
d=$(fp "$DB")
[ "$(err "$DB" "$R")" = "ROLLBACK_DRIFT" ] && [ "$(fp "$DB")" = "$d" ] && ok "the rollback refuses a missing archived original (ROLLBACK_DRIFT), changing nothing" || bad "missing archive"
q "$DB" "insert into public.zella_function_archive select * from public.zz_mko; drop table public.zz_mko" > /dev/null
[ "$(fp "$DB")" = "$after" ] || bad "could not undo the archive case"
[ "$(err "$DB" "$R")" = "" ] && [ "$(err "$DB" "$R")" = "" ] && [ "$(fp "$DB")" = "$before" ] && [ "$(q "$DB" "$acl")" = "$before_acl" ] \
  && ok "the rollback, run twice, restores the structure it found exactly" || bad "rollback not exact"
case "$(behavior "$DB")" in *FAILED*) ok "after the rollback the finding is back";; *) bad "after rollback: $(behavior "$DB")";; esac
[ "$(err "$DB" "$M")" = "" ] && [ "$(fp "$DB")" = "$after" ] && ok "applies again after the rollback" || bad "reapply"
# the documented rollback order (this file's, the callbacks file's, the tie file's; DEPLOY_ORDER), then this rollback
# again, twice: it changes nothing (DB-2, NN-10; backend review on #728). zella_unsubscribe_email is then production's
# version (90e42430) with no archive row of either file
TR="$REPO/sql/rollback/zella_consent_tie_opt_out_rollback.sql"; CR="$REPO/sql/rollback/zella_consent_tie_callbacks_rollback.sql"
[ "$(err "$DB" "$R")" = "" ] && [ "$(err "$DB" "$CR")" = "" ] && [ "$(err "$DB" "$TR")" = "" ] && z1=$(fp "$DB") \
  && [ "$(q "$DB" "select md5(pg_get_functiondef('public.zella_unsubscribe_email(text)'::regprocedure))")" = 90e424307e1e33acfe9b83c478531325 ] \
  && [ "$(err "$DB" "$R")" = "" ] && [ "$(err "$DB" "$R")" = "" ] && [ "$(fp "$DB")" = "$z1" ] \
  && ok "after the documented rollback order, this rollback runs again, twice, and changes nothing" \
  || bad "rollback again after the documented order"
if [ "$ZBASE" = past ]; then   # files production already has: only on the state before them
# with main's sql/zella_inbound_email_sender.sql (built, it edits zella_receive_inbound_email's From parse): applied
# first, this file accepts its version and edits it; the rollback puts that version back exactly. The other way round,
# that file refuses (VERSION_MISMATCH), changing nothing, so it goes first (docs/admin/DEPLOY_ORDER.md)
IE="'public.zella_receive_inbound_email(text,jsonb)'::regprocedure"; SND="$REPO/sql/zella_inbound_email_sender.sql"
SD="${DB}_snd"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$SD" || exit 1
dropmade "$SD"
if ready "$SD" zella_merge_ledger zella_consent_tie_opt_out; then
  [ "$(err "$SD" "$SND")" = "" ] || bad "apply sql/zella_inbound_email_sender.sql"
  s0=$(fp "$SD")
  [ "$(err "$SD" "$M")" = "" ] && [ "$(q "$SD" "select md5(pg_get_functiondef($IE))")" = 505906fa318aae24495f2aecf0b0ad89 ] && [ "$(err "$SD" "$M")" = "" ] \
    && [ "$(err "$SD" "$R")" = "" ] && [ "$(fp "$SD")" = "$s0" ] && [ "$(q "$SD" "select md5(pg_get_functiondef($IE))")" = 6a50df0218c690b415494d843fbacdcc ] \
    && ok "after sql/zella_inbound_email_sender.sql: applies (twice) on its version, and the rollback puts that version back exactly" || bad "with the sender file first"
  dropmade "$SD"
  if ready "$SD" zella_merge_ledger zella_consent_tie_opt_out zella_merge_keeps_opt_out; then
    s1=$(fp "$SD")
    [ "$(err "$SD" "$SND")" = "VERSION_MISMATCH" ] && [ "$(fp "$SD")" = "$s1" ] \
      && ok "the other way round, sql/zella_inbound_email_sender.sql refuses (VERSION_MISMATCH), changing nothing" || bad "sender file after this file"
  else bad "sender copy (this file first): $WHY"; fi
else bad "sender copy: $WHY"; fi
dropmade "$SD"
# with #678's sql/zella_message_caller_match.sql (built, it edits zella_resolve_duplicate): applied first, this file
# accepts its version and edits it; the rollback puts that version back exactly. The other way round, that file refuses
# (VERSION_MISMATCH), changing nothing, so it goes first (docs/admin/DEPLOY_ORDER.md)
RDF="'public.zella_resolve_duplicate(uuid,text)'::regprocedure"; MCM="$REPO/sql/zella_message_caller_match.sql"
MD="${DB}_mcm"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$MD" || exit 1
dropmade "$MD"
if ready "$MD" zella_merge_ledger zella_consent_tie_opt_out; then
  [ "$(err "$MD" "$MCM")" = "" ] || bad "apply sql/zella_message_caller_match.sql"
  m0=$(fp "$MD")
  [ "$(err "$MD" "$M")" = "" ] && [ "$(q "$MD" "select md5(pg_get_functiondef($RDF))")" = 28b330c6463828d23e237c28ce739145 ] && [ "$(err "$MD" "$M")" = "" ] \
    && [ "$(err "$MD" "$R")" = "" ] && [ "$(fp "$MD")" = "$m0" ] && [ "$(q "$MD" "select md5(pg_get_functiondef($RDF))")" = da85e9e8c0192121b255377403b98609 ] \
    && ok "after sql/zella_message_caller_match.sql (#678): applies (twice) on its zella_resolve_duplicate, and the rollback puts that version back exactly" || bad "with #678 first"
  dropmade "$MD"
  if ready "$MD" zella_merge_ledger zella_consent_tie_opt_out zella_merge_keeps_opt_out; then
    m1=$(fp "$MD")
    [ "$(err "$MD" "$MCM")" = "VERSION_MISMATCH" ] && [ "$(fp "$MD")" = "$m1" ] \
      && ok "the other way round, sql/zella_message_caller_match.sql refuses (VERSION_MISMATCH), changing nothing" || bad "#678 after this file"
  else bad "#678 copy (this file first): $WHY"; fi
else bad "#678 copy: $WHY"; fi
dropmade "$MD"
# with sql/zella_contact_window.sql (#731, in the messaging safety base; it edits zella_queue_lead_reactivation): this
# file accepts its version and edits it, and the rollback puts that version back exactly. The other way round can't be
# reached: on production's state the tie file this file needs refuses, naming live switches and contact window, so this
# file refuses too, changing nothing (ruling on #728, CodeAnt 4835721674)
QLR="'public.zella_queue_lead_reactivation(integer)'::regprocedure"
WD="${DB}_cw"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$WD" || exit 1
dropmade "$WD"
if ready "$WD" zella_merge_ledger zella_consent_tie_opt_out; then
  w0=$(fp "$WD")
  [ "$(q "$WD" "select md5(pg_get_functiondef($QLR))")" = 055ed70e25443b1030e3546885cbbaef ] && [ "$(err "$WD" "$M")" = "" ] && [ "$(q "$WD" "select md5(pg_get_functiondef($QLR))")" = cee83c4c1587b4f3e1908af558bd3cc4 ] && [ "$(err "$WD" "$M")" = "" ] \
    && [ "$(err "$WD" "$R")" = "" ] && [ "$(fp "$WD")" = "$w0" ] && [ "$(q "$WD" "select md5(pg_get_functiondef($QLR))")" = 055ed70e25443b1030e3546885cbbaef ] \
    && ok "after sql/zella_contact_window.sql: applies (twice) on its zella_queue_lead_reactivation, and the rollback puts that version back exactly" || bad "with contact window first"
  dropmade "$WD"
  if blive "$WD" production > /dev/null && { e=$(err "$WD" "$REPO/sql/zella_merge_ledger.sql"); [ "$e" = "" ] || { WHY="sql/zella_merge_ledger.sql on $WD: $e"; false; }; }; then
    w1=$(fp "$WD")
    [ "$(errline "$WD" "$REPO/sql/zella_consent_tie_opt_out.sql")" = "VERSION_MISMATCH: apply sql/zella_live_switches.sql (#730), then sql/zella_contact_window.sql (#731) first (zella_claim_callbacks is production's or live switches' version)" ] \
      && [ "$(err "$WD" "$M")" = "VERSION_MISMATCH" ] && [ "$(fp "$WD")" = "$w1" ] \
      && ok "on production's state the tie file refuses, naming live switches and contact window, and so does this file, changing nothing" || bad "on production's state"
  else bad "production copy: $WHY"; fi
else bad "contact window copy: $WHY"; fi
dropmade "$WD"
# main's erase chain (owner ruling on #728): the resolution note, notes cleanup, erasure hold, qualification and lost
# reason files, applied in their DEPLOY_ORDER order. On every state that chain can make, this file applies (twice) and
# its rollback puts that state's zella_erase_customer back exactly; each of the three chain files that apply on
# production's state refuses (VERSION_MISMATCH) after this file, changing nothing, so the chain goes first
EF="'public.zella_erase_customer(uuid,uuid)'::regprocedure"
CH=(zella_erase_customer_resolution_note zella_erased_notes_cleanup zella_customer_erasure_hold zella_erase_customer_qualification zella_erase_customer_lost_reason)
XD="${DB}_ec"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$XD" || exit 1
states=0; good=0; seen=""
for m in $(seq 0 31); do
  dropmade "$XD"
  ready "$XD" zella_merge_ledger || { bad "erase chain copy: $WHY"; break; }
  # a set the chain itself refuses (VERSION_MISMATCH) is no state of it; anything else that stops a file is a failure, never a skip
  okc=1; for i in 0 1 2 3 4; do (( (m >> i) & 1 )) || continue; e=$(err "$XD" "$REPO/sql/${CH[$i]}.sql"); [ "$e" = "" ] && continue; okc=0
    [ "$e" = VERSION_MISMATCH ] || bad "erase chain set $m: sql/${CH[$i]}.sql: $e"; break; done
  [ $okc = 1 ] || continue
  [ "$(err "$XD" "$REPO/sql/zella_consent_tie_opt_out.sql")" = "" ] || { bad "tie file on erase chain state $m"; continue; }
  e0=$(q "$XD" "select md5(pg_get_functiondef($EF))"); states=$((states + 1)); seen="$seen $e0"
  x0=$(fp "$XD")
  [ "$(err "$XD" "$M")" = "" ] && [ "$(err "$XD" "$M")" = "" ] && [ "$(q "$XD" "select md5(pg_get_functiondef($EF))")" != "$e0" ] \
    && [ "$(err "$XD" "$R")" = "" ] && [ "$(fp "$XD")" = "$x0" ] && [ "$(q "$XD" "select md5(pg_get_functiondef($EF))")" = "$e0" ] && good=$((good + 1)) \
    || bad "erase chain state $m ($e0)"
done
nv=$(tr ' ' '\n' <<< "$seen" | sort -u | grep -c .)
[ "$good" = "$states" ] && [ "$nv" = 12 ] \
  && ok "on every state main's erase chain makes ($states states, $nv erase versions) this file applies twice, and the rollback puts that version back exactly" \
  || bad "erase chain: $good of $states states, $nv versions"
for f in zella_erase_customer_resolution_note zella_customer_erasure_hold zella_erase_customer_qualification; do
  dropmade "$XD"
  if ready "$XD" zella_merge_ledger zella_consent_tie_opt_out zella_merge_keeps_opt_out; then
    x1=$(fp "$XD"); e1=$(q "$XD" "select md5(pg_get_functiondef($EF))")
    [ "$(err "$XD" "$REPO/sql/$f.sql")" = "VERSION_MISMATCH" ] && [ "$(fp "$XD")" = "$x1" ] && [ "$(q "$XD" "select md5(pg_get_functiondef($EF))")" = "$e1" ] \
      && ok "sql/$f.sql applied after this file refuses (VERSION_MISMATCH), changing nothing" || bad "$f after this file"
  else bad "erase copy for $f: $WHY"; fi
done
dropmade "$XD"
fi   # ZBASE=past
# with sql/zella_quarantined_events.sql (pending, earlier in the deploy order; it edits the inbound email and erase functions this
# file edits): applied first, as the order has it, this file takes its versions and the rollback puts them back exactly
if [ "$ZBASE" = now ]; then
  QD="${DB}_snd"; dropmade "$QD"
  if ready "$QD" zella_quarantined_events zella_consent_tie_opt_out; then
    k0=$(fp "$QD")
    [ "$(err "$QD" "$M")" = "" ] && [ "$(err "$QD" "$M")" = "" ] && [ "$(behavior "$QD")" = "ALL PASSED" ] && [ "$(err "$QD" "$R")" = "" ] && [ "$(fp "$QD")" = "$k0" ] \
      && ok "after sql/zella_quarantined_events.sql: applies (twice), the behavior passes, and the rollback puts its versions back exactly" || bad "with quarantined events first"
  else bad "quarantined events copy: $WHY"; fi
  dropmade "$QD"
fi
# an erase against a merge (owner ruling on #728): on a copy with the main erase chain's qualification and lost-reason
# files (production's erase can't erase), then the tie file and this file
ED="${DB}_er"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$ED" || exit 1
dropmade "$ED"
EF_FILES=(); [ "$ZBASE" = past ] && EF_FILES=(zella_erase_customer_qualification zella_erase_customer_lost_reason)
if ready "$ED" zella_merge_ledger "${EF_FILES[@]}" zella_consent_tie_opt_out zella_merge_keeps_opt_out; then
  while IFS= read -r line; do case "$line" in PASS*) ok "${line#PASS }";; *) bad "${line#FAIL }";; esac; done < <("$HERE/erase.sh" "$ED")
else bad "erase copy: $WHY"; fi
dropmade "$ED"
# two sessions at once (CodeAnt P1 on #728): on a fresh copy with the tie file and this file applied
CC="${DB}_cc"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$CC" || exit 1
dropmade "$CC"
if ready "$CC" zella_merge_ledger zella_consent_tie_opt_out zella_merge_keeps_opt_out; then
  while IFS= read -r line; do case "$line" in PASS*) ok "${line#PASS }";; *) bad "${line#FAIL }";; esac; done < <("$HERE/concurrency.sh" "$CC")
else bad "concurrency copy: $WHY"; fi
dropmade "$CC"

# the file creates triggers on customers, the voice path (AI-12, REL-1): while a session holds customers, it stops after
# its 2 second lock timeout, changing nothing
LV="${DB}_lt"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$LV" || exit 1
dropmade "$LV"
if ready "$LV" zella_merge_ledger zella_consent_tie_opt_out; then
  ld=$(fp "$LV")
  LAPP=zlk_m_$RID
  ( PGAPPNAME=$LAPP "${P[@]}" -d "$LV" -c "begin" -c "lock table public.customers in row exclusive mode" -c "select pg_sleep(8)" -c "commit" > /dev/null 2>&1 ) & lh=$!
  lheld=$(held_on_customers "$LV" "$LAPP")
  l0=$(date +%s%N); lo=$("${P[@]}" -d "$LV" -f "$M" 2>&1); lt=$(( ($(date +%s%N) - l0) / 1000000 ))
  lalive=0; kill -0 "$lh" 2> /dev/null && lalive=1
  # wait for that holder only: a bare wait would also wait for the name claim's session (a coprocess) and never return
  wait "$lh"
  [ "$lheld" = 1 ] && [ "$lalive" = 1 ] && grep -q "lock timeout" <<< "$lo" && [ "$lt" -le 3500 ] && [ "$(fp "$LV")" = "$ld" ] \
    && ok "while a session holds customers (seen in pg_locks first), the file stops after its 2 second lock timeout ($lt ms), changing nothing" || bad "merge file lock timeout: held $lheld, holder alive $lalive, ${lt} ms $(grep -m1 ERROR <<< "$lo")"
  # a reader of customers and contact_consents (every call reads customers) never holds the file up (review of
  # fec5eaa4, AI-12): its triggers are made with CREATE OR REPLACE TRIGGER (share row exclusive, which a reader's access
  # share doesn't block), never DROP and CREATE (access exclusive), on the first apply and on a re-run
  for pass in "first apply" "re-run"; do
    RAPP="zlk_r_${RID}_$RANDOM"
    ( PGAPPNAME=$RAPP "${P[@]}" -d "$LV" -c "begin" -c "select count(*) from public.customers" -c "select count(*) from public.contact_consents" -c "select pg_sleep(8)" -c "commit" > /dev/null 2>&1 ) & rh=$!
    rheld=$(held_on_customers "$LV" "$RAPP")
    r0=$(date +%s%N); ro=$("${P[@]}" -d "$LV" -f "$M" 2>&1); rrc=$?; rt=$(( ($(date +%s%N) - r0) / 1000000 ))
    ralive=0; kill -0 "$rh" 2> /dev/null && ralive=1
    wait "$rh"   # that reader only (a bare wait would also wait for the name claim's session)
    [ "$rheld" = 1 ] && [ "$ralive" = 1 ] && [ "$rrc" = 0 ] && ! grep -q ERROR <<< "$ro" && [ "$rt" -le 1500 ] \
      && ok "$pass while a session reads customers and contact_consents (seen in pg_locks first): the file never waits for it ($rt ms)" \
      || bad "$pass behind a reader: held $rheld, reader alive $ralive, exit $rrc, ${rt} ms $(grep -m1 ERROR <<< "$ro")"
  done
else bad "build of the lock timeout copy: $WHY"; fi
dropmade "$LV"
# failures outside the checks (an unreadable fingerprint, a failed drop) are counted here too, as #292's finish() does
[ -s "$ZCLAIM_FAILS" ] && bad "$(wc -l < "$ZCLAIM_FAILS") failure(s) outside the checks: $(head -3 "$ZCLAIM_FAILS" | tr '\n' ' ')"
echo "$passes passed, $fails failed"; [ "$fails" = 0 ]; ZCLAIM_STATUS=$?; exit "$ZCLAIM_STATUS"
