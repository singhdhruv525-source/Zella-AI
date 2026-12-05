#!/usr/bin/env bash
# Test the resend policy and exact rollback on an isolated copy of each supported schema version (never production):
# the cases fail without the file; the file applies twice; the rollback (twice, through sql/rollback/run.sh) restores the
# function and its grants exactly; the file and the rollback refuse a drifted function.
set -euo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZTEST_DB:-zpr_invitation_resend_$$}   # one database per run, dropped at the end, so overlapping runs never share one
. "$REPO/tests/lib/isolated_guard.sh"
zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
# only a database this run creates itself: creating it claims the name (an existing one, another test's or a template,
# is refused before anything is built), and only then is the clean up armed, so it never drops a database it didn't
# create (tests/security_fixes/invitation_resend_target_guard_test.sh)
psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "create database $DB" > /dev/null 2>&1 \
  || { echo "REFUSED: database $DB already exists (or could not be created); this test only uses a database it creates itself" >&2; exit 1; }
GATE=zgate_$$   # the race's gate session (below): ended on exit too, before this run's own database is dropped
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "select pg_terminate_backend(pid) from pg_stat_activity where application_name = '"'"'$GATE'"'"' and datname = '"'"'$DB'"'"'" > /dev/null 2>&1
      psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
bash "$REPO/tests/lib/build_live.sh" "$DB"   # replaces the empty database this run just created
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
apply() { "${P[@]}" -f "$REPO/sql/$1.sql"; }
rollback() { "$REPO/sql/rollback/run.sh" "$REPO/sql/rollback/zella_invitation_resend_authorization_rollback.sql" \
  -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q; }
state() {
  "${P[@]}" -c "select pg_get_functiondef(oid), proacl, proowner from pg_proc
                where oid = 'public.zella_resend_invitation(uuid)'::regprocedure"
}
FN="'public.zella_resend_invitation(uuid)'::regprocedure"
# drift: someone changed the function's body since (one extra statement); restore: put the saved definition back
drift() { "${P[@]}" -c "do \$\$ begin execute regexp_replace(pg_get_functiondef($FN), 'begin', 'begin perform 1;'); end \$\$" > /dev/null; }
pg_def() { "${P[@]}" -c "select pg_get_functiondef($FN)"; }
restore() { printf '%s;\n' "$1" | "${P[@]}" -f - > /dev/null; }

cases() {
  "${P[@]}" <<'SQL'
begin;
-- The schema-only fixture has no plan data. Keep the real role checks and rate limit functions.
create or replace function public.zella_entitlement_allows(p_business_id uuid, p_key text, p_add integer default 1)
returns boolean language sql as $$ select true $$;

do $$
declare
  biz uuid;
  own uuid := gen_random_uuid();
  adm uuid := gen_random_uuid();
  recipient uuid := gen_random_uuid();
  stf uuid := gen_random_uuid();
  other_owner uuid := gen_random_uuid();
  other_biz uuid;
  test record;
  invite_before public.business_invitations;
  invite_after public.business_invitations;
  outcome text;
begin
  insert into public.businesses (name) values ('Resend test') returning id into biz;
  insert into auth.users (id, email) values
    (own, 'owner@resend.test'), (adm, 'admin@resend.test'), (recipient, 'recipient@resend.test');
  insert into auth.users (id, email) values (stf, 'staff@example.com'), (other_owner, 'other-owner@example.com');
  insert into public.businesses (name) values ('Other resend test') returning id into other_biz;
  insert into public.business_members (business_id, user_id, role, status)
    values (biz, own, 'owner', 'active'), (biz, adm, 'admin', 'active'), (biz, stf, 'staff', 'active'),
           (other_biz, other_owner, 'owner', 'active');

  for test in select * from (values
    (adm, 'admin', 'ONLY_OWNER_CAN_INVITE_ADMIN'),
    (adm, 'owner', 'NOT_ALLOWED'),
    (own, 'owner', 'NOT_ALLOWED'),
    (own, 'admin', 'renewed'),
    (adm, 'staff', 'renewed'),
    (stf, 'staff', 'NOT_ALLOWED'),          -- wrong role
    (other_owner, 'staff', 'NOT_ALLOWED'),  -- another business's owner (TEN-7)
    (other_owner, 'admin', 'NOT_ALLOWED')
  ) as t(actor, invited_role, expected) loop
    insert into public.business_invitations
      (business_id, email, owner_name, invited_by, auth_user_id, role, status, invited_at, expires_at)
    values (biz, 'recipient@resend.test', 'Recipient', own, recipient, test.invited_role, 'expired',
            now() - interval '15 days', now() - interval '1 day') returning * into invite_before;

    perform set_config('request.jwt.claims',
      jsonb_build_object('sub', test.actor, 'role', 'authenticated', 'aal', 'aal1')::text, true);
    set local role authenticated;
    begin
      perform public.zella_resend_invitation(invite_before.id);
      outcome := 'renewed';
    exception when raise_exception then
      outcome := sqlerrm;
    end;
    reset role;

    assert outcome = test.expected, format('renewing %s: expected %s; got %s', test.invited_role, test.expected, outcome);
    select * into strict invite_after from public.business_invitations where id = invite_before.id;
    if outcome = 'renewed' then
      assert invite_after.status = 'pending' and invite_after.expires_at = now() + interval '14 days'
         and invite_after.role = invite_before.role and invite_after.auth_user_id = invite_before.auth_user_id,
         'authorized renewal must preserve role and recipient binding';
    else
      assert invite_after is not distinct from invite_before, 'denied renewal changed the invitation';
    end if;
    delete from public.business_invitations where id = invite_before.id;
  end loop;
end $$;
rollback;
SQL
}

check() {
  local before after def out
  before=$(state)
  if cases > /dev/null 2>&1; then echo "FAIL the cases passed without the migration"; exit 1; fi
  def=$(pg_def); drift
  if out=$(apply zella_invitation_resend_authorization 2>&1); then echo "FAIL the migration applied over a drifted function"; exit 1; fi
  [[ "$out" == *VERSION_MISMATCH* ]]
  restore "$def"; [[ "$(state)" == "$before" ]]
  apply zella_invitation_resend_authorization
  after=$(state)
  apply zella_invitation_resend_authorization
  [[ "$(state)" == "$after" ]]
  cases
  def=$(pg_def); drift
  if out=$(rollback 2>&1); then echo "FAIL the rollback ran over a drifted function"; exit 1; fi
  [[ "$out" == *ROLLBACK_DRIFT* ]]
  restore "$def"; [[ "$(state)" == "$after" ]]
  rollback
  rollback
  [[ "$(state)" == "$before" ]]
  echo "PASS resend permissions (fail without the file), idempotence, exact rollback and drift refused on $1"
}

check "production's schema"

# ---- this file and zella_date_cosmetics.sql both replace zella_resend_invitation: the project's schema change lock, one at a time
LOCK="hashtextextended('zella_schema_change', 0)"
FIX="$REPO/sql/zella_invitation_resend_authorization.sql"; DC="$REPO/sql/zella_date_cosmetics.sql"
FIX_RB="$REPO/sql/rollback/zella_invitation_resend_authorization_rollback.sql"; DC_RB="$REPO/sql/rollback/zella_date_cosmetics_rollback.sql"
for f in "$FIX" "$DC" "$FIX_RB" "$DC_RB"; do
  grep -qF "select pg_advisory_xact_lock($LOCK);" "$f" || { echo "FAIL $(basename "$f") does not take the schema change lock"; exit 1; }
done
echo "PASS this file, date cosmetics and both rollbacks take the same lock before their version checks"
md5fn() { "${P[@]}" -c "select md5(pg_get_functiondef($FN))"; }
# the recovery the refusals give: one transaction, under the lock, removing the row only while the function is an earlier version
RECOVER="begin; select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0)); delete from public.zella_function_archive where migration = 'zella_invitation_resend_authorization' and md5(pg_get_functiondef('public.zella_resend_invitation(uuid)'::regprocedure)) in ('bc0872cbffde6dc83f1bb89943aef9bf', 'a0c7a9e4e89dbbe930f0b1a1aa41781b'); commit;"
archived() { "${P[@]}" -c "select count(*) from public.zella_function_archive where migration = 'zella_invitation_resend_authorization'"; }
KEY=$("${P[@]}" -c "select $LOCK")
# waits up to 10 s for <n> sessions <granted / not granted> the schema change lock in this database; fails otherwise
waitlocks() { local k=0; until [ "$("${P[@]}" -c "select count(*) from pg_locks l join pg_database d on d.oid = l.database
  where l.locktype = 'advisory' and d.datname = '$DB' and ((l.classid::bigint << 32) | l.objid::bigint) = $KEY and $2")" -ge "$1" ]; do
  k=$((k + 1)); [ $k -gt 50 ] && return 1; sleep 0.2; done; }
# race <first file> <second file>: a gate session takes a gate lock and keeps it until it is ended (no time limit of
# its own); once the gate lock is seen granted to that session, a holder takes the schema change lock and then waits
# for the gate. The files start in turn. Once both are seen waiting (or after the 10 s timeout, which leaves
# QUEUED=no) the observer ends the gate session, which must still be holding the gate, so the holder commits and the
# files run. Sets RC, E2 and QUEUED; GATE_ENDED says the observer ended a live gate holding its lock.
GATE_SQL="select pg_advisory_lock(hashtextextended('$GATE', 0)); do \$\$ begin loop perform pg_sleep(1); end loop; end \$\$;"
gate_held() {   # the gate lock is granted to the gate session itself
  "${P[@]}" -c "select count(*) from pg_locks l join pg_stat_activity a on a.pid = l.pid
    where a.application_name = '$GATE' and a.datname = '$DB' and l.locktype = 'advisory' and l.granted
      and ((l.classid::bigint << 32) | l.objid::bigint) = hashtextextended('$GATE', 0)"
}
race() {
  local o1 o2 g h p1 p2 r1=0 r2=0 k=0; o1=$(mktemp); o2=$(mktemp); QUEUED=no; GATE_ENDED=no
  PGAPPNAME=$GATE "${P[@]}" -c "$GATE_SQL" > /dev/null 2>&1 & g=$!
  until [ "$(gate_held)" = 1 ]; do
    k=$((k + 1)); [ $k -gt 50 ] && { echo "FAIL the gate session did not take its lock"; exit 1; }; sleep 0.2; done
  "${P[@]}" -c "begin; select pg_advisory_xact_lock($LOCK); select pg_advisory_xact_lock(hashtextextended('$GATE', 0)); commit;" > /dev/null & h=$!
  waitlocks 1 granted || { echo "FAIL the holding session did not take the lock"; exit 1; }
  "${P[@]}" -f "$1" > "$o1" 2>&1 & p1=$!
  if waitlocks 1 "not granted"; then
    "${P[@]}" -f "$2" > "$o2" 2>&1 & p2=$!
    waitlocks 2 "not granted" && QUEUED=yes
  else
    wait $p1 || r1=$?; "${P[@]}" -f "$2" > "$o2" 2>&1 & p2=$!
  fi
  [ "$(gate_held)" = 1 ] && GATE_ENDED=yes
  "${P[@]}" -c "select pg_terminate_backend(pid) from pg_stat_activity where application_name = '$GATE' and datname = '$DB'" > /dev/null
  wait $g || true
  wait $h; wait $p1 || r1=$?; wait $p2 || r2=$?
  E2=$(sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p' "$o2" | head -1); rm -f "$o1" "$o2"; RC="$r1 $r2"
  [ "$GATE_ENDED" = yes ] || { echo "FAIL the gate was not still holding its lock when the observer released it"; exit 1; }
}
# every file that takes the lock runs only at read committed, so a statement after the lock sees the committed result
for f in "$FIX" "$DC" "$FIX_RB" "$DC_RB"; do
  if out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -f "$f" 2>&1); then echo "FAIL $(basename "$f") ran at repeatable read"; exit 1; fi
  [[ "$out" == *ISOLATION_REQUIRED* ]] || { echo "FAIL $(basename "$f") at repeatable read: $out"; exit 1; }
done
echo "PASS this file, date cosmetics and both rollbacks refuse to run unless the transaction is read committed"
# date cosmetics' prerequisites (as its own test suite applies them), not date cosmetics itself yet. Contact window
# stacks on live switches (messaging safety order, #237), so admin safety and live switches come first, as in
# tests/datetime and tests/business_clock
for migration in zella_customer_timezone zella_reminder_times zella_usage_month zella_admin_access_safety zella_live_switches zella_contact_window zella_business_clock zella_ai_dates; do
  apply "$migration"
done
PROD=$(md5fn)
race "$FIX" "$DC"
[ "$RC" = "0 3" ] && [ "$QUEUED" = yes ] && [ "$E2" = VERSION_MISMATCH ] && [ "$(md5fn)" = 9bac27f52a66cdc8211352dfad9d2396 ] && [ "$(archived)" = 1 ] \
  || { echo "FAIL race 1: rc $RC, queued $QUEUED, error $E2, md5 $(md5fn)"; exit 1; }
echo "PASS this fix, then date cosmetics, overlapping: both waited; date cosmetics saw the fix and refused (VERSION_MISMATCH); the fix stays"
rollback; [ "$(md5fn)" = "$PROD" ] && [ "$(archived)" = 0 ]

# the overwrite the lock now prevents: the function put back to an earlier version while this file's archive row stays
apply zella_invitation_resend_authorization
"${P[@]}" -c "do \$\$ begin execute (select definition from public.zella_function_archive
  where migration = 'zella_invitation_resend_authorization'); end \$\$" > /dev/null
if out=$(apply zella_invitation_resend_authorization 2>&1); then echo "FAIL the fix applied over a stale archive row"; exit 1; fi
[[ "$out" == *"was replaced after this file archived it"* && "$out" == *"$RECOVER"* ]] \
  || { echo "FAIL the refusal does not name the cause and the guarded recovery: $out"; exit 1; }
if out=$(rollback 2>&1); then echo "FAIL the rollback ran over a stale archive row"; exit 1; fi
[[ "$out" == *"was replaced after this migration"* && "$out" == *"$RECOVER"* ]] || { echo "FAIL the rollback refusal: $out"; exit 1; }
[ "$(md5fn)" = "$PROD" ] && [ "$(archived)" = 1 ]
"${P[@]}" -c "$RECOVER" > /dev/null; [ "$(archived)" = 0 ]
apply zella_invitation_resend_authorization; [ "$(md5fn)" = 9bac27f52a66cdc8211352dfad9d2396 ] && [ "$(archived)" = 1 ]
# the same recovery run late, after someone repaired it: it re-checks under the lock and removes nothing
"${P[@]}" -c "$RECOVER" > /dev/null; [ "$(archived)" = 1 ]
rollback; [ "$(md5fn)" = "$PROD" ] && [ "$(archived)" = 0 ]
echo "PASS archive row left but function replaced: the fix and its rollback refuse naming the cause and the guarded recovery, which works and removes nothing once repaired"


# zella_invitation_limits' rollback (it also replaces zella_resend_invitation) takes the same lock: started together with
# this fix, it waits, sees the fix and refuses (ROLLBACK_DRIFT); the check and its archive row stay
LIM_RB="$REPO/sql/rollback/zella_invitation_limits_rollback.sql"
grep -qF "select pg_advisory_xact_lock($LOCK);" "$LIM_RB" || { echo "FAIL $(basename "$LIM_RB") does not take the schema change lock"; exit 1; }
race "$FIX" "$LIM_RB"
[ "$RC" = "0 3" ] && [ "$QUEUED" = yes ] && [ "$E2" = ROLLBACK_DRIFT ] && [ "$(md5fn)" = 9bac27f52a66cdc8211352dfad9d2396 ] && [ "$(archived)" = 1 ] \
  || { echo "FAIL race with the invitation limits rollback: rc $RC, queued $QUEUED, error $E2, md5 $(md5fn)"; exit 1; }
if out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -f "$LIM_RB" 2>&1); then echo "FAIL the invitation limits rollback ran at repeatable read"; exit 1; fi
[[ "$out" == *ISOLATION_REQUIRED* ]] || { echo "FAIL the invitation limits rollback at repeatable read: $out"; exit 1; }
rollback; [ "$(md5fn)" = "$PROD" ] && [ "$(archived)" = 0 ]
echo "PASS this fix and the invitation limits rollback overlapping: both waited; the rollback saw the fix and refused (ROLLBACK_DRIFT); it also refuses other than read committed"

# date cosmetics' rollback decides from the database, never from a session setting: with the setting already on and
# no check installed it restores production's version and installs nothing
DCRB() { "${P[@]}" -c "set zella.keep_resend_check = on" -f "$DC_RB"; }
apply zella_date_cosmetics; [ "$(md5fn)" = a0c7a9e4e89dbbe930f0b1a1aa41781b ]
DCRB > /dev/null 2>&1 || { echo "FAIL date cosmetics' rollback with the session setting on: $(DCRB 2>&1 | grep -m1 ERROR)"; exit 1; }
[ "$(md5fn)" = "$PROD" ] && [ "$(archived)" = 0 ] || { echo "FAIL a session setting made date cosmetics' rollback install the check: md5 $(md5fn), archive rows $(archived)"; exit 1; }
# and with this fix's archive row left over an unguarded function, it refuses rather than guess
apply zella_date_cosmetics; apply zella_invitation_resend_authorization; [ "$(md5fn)" = 969860489ef3702d74d58988c103af75 ]
"${P[@]}" -c "do \$\$ begin execute (select definition from public.zella_function_archive
  where migration = 'zella_invitation_resend_authorization'); end \$\$" > /dev/null
if out=$("$REPO/sql/rollback/run.sh" "$DC_RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1); then echo "FAIL date cosmetics' rollback ran over a stale archive row"; exit 1; fi
[[ "$out" == *ROLLBACK_DRIFT* && "$out" == *"archive row"* ]] || { echo "FAIL date cosmetics' rollback over a stale archive row: $out"; exit 1; }
[ "$(md5fn)" = a0c7a9e4e89dbbe930f0b1a1aa41781b ] && [ "$(archived)" = 1 ]
"${P[@]}" -c "$RECOVER" > /dev/null; [ "$(archived)" = 0 ]
"$REPO/sql/rollback/run.sh" "$DC_RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q > /dev/null; [ "$(md5fn)" = "$PROD" ]
echo "PASS date cosmetics' rollback decides from the database: a session setting installs nothing, a left archive row is refused"

race "$DC" "$FIX"
[ "$RC" = "0 0" ] && [ "$QUEUED" = yes ] && [ "$(md5fn)" = 969860489ef3702d74d58988c103af75 ] \
  || { echo "FAIL race 2: rc $RC, queued $QUEUED, md5 $(md5fn)"; exit 1; }
echo "PASS date cosmetics, then this fix, overlapping: both waited; the fix saw date cosmetics' version and applied on top"
# date cosmetics' rollback with the fix on top restores its own changes and keeps the check (production's version plus it)
"$REPO/sql/rollback/run.sh" "$DC_RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q > /dev/null 2>&1 \
  || { echo "FAIL date cosmetics' rollback refused while the fix is on top: $("$REPO/sql/rollback/run.sh" "$DC_RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1 | grep -m1 ERROR)"; exit 1; }
[ "$(md5fn)" = 9bac27f52a66cdc8211352dfad9d2396 ] && [ "$(archived)" = 1 ] || { echo "FAIL after date cosmetics' rollback: md5 $(md5fn)"; exit 1; }
"$REPO/sql/rollback/run.sh" "$DC_RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q > /dev/null 2>&1 || { echo "FAIL date cosmetics' rollback did not run twice"; exit 1; }
[ "$(md5fn)" = 9bac27f52a66cdc8211352dfad9d2396 ] && [ "$(archived)" = 1 ] || { echo "FAIL after date cosmetics' rollback: md5 $(md5fn)"; exit 1; }
cases > /dev/null
rollback; [ "$(md5fn)" = "$PROD" ] && [ "$(archived)" = 0 ]
echo "PASS date cosmetics' rollback with the fix on top keeps the check (and runs twice); the fix's rollback then restores production's version"
apply zella_date_cosmetics; [ "$(md5fn)" = a0c7a9e4e89dbbe930f0b1a1aa41781b ]
check "the date cosmetics version"
