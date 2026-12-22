#!/usr/bin/env bash
# sql/zella_owner_invitation_acceptance.sql on an ISOLATED copy of production's structure (tests/lib/build_live.sh),
# never production. Test people only. Checks:
#   - before the migration the behavior test fails (the former recipient of a moved owner invitation becomes owner);
#   - the migration refuses any isolation level but read committed, applies, and applies again;
#   - the behavior test passes (tests/security/owner_invitation_acceptance_test.sql);
#   - grants and owner of the function are unchanged;
#   - a cancellation that holds the invitation wins over an acceptance that arrives meanwhile (no seat, no audit row);
#   - the rollback, run twice through sql/rollback/run.sh, restores production's definition exactly and empties its
#     archive rows; the behavior test then fails again;
#   - the migration (VERSION_MISMATCH) and the rollback (ROLLBACK_DRIFT) refuse a drifted function;
#   - the migration applies again after the rollback.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# run-unique names claimed for the whole run; only what this run made is dropped, by its OID (tests/lib/name_claim.sh:
# the fixed-per-process name was dropped and rebuilt without checking it was this run's, CodeAnt on #777)
. "$REPO/tests/lib/own_state.sh" zella_owner_invitation_acceptance   # applied (sql/MANIFEST): the state just before it, then production now
DB="zoia_$$_$RANDOM"; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zoia_tpl_$$_$RANDOM}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"; export ZPG_TEMPLATE
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
MIG="$REPO/sql/zella_owner_invitation_acceptance.sql"; RB="$REPO/sql/rollback/zella_owner_invitation_acceptance_rollback.sql"
zclaim_build ${zown_until:+--until "$zown_until"} || { echo "FAIL build"; exit 1; }
if ! zown_now; then
# production held zella_accept_my_invitations without its comments (13e7b4a7) when 04c was applied: its exact text
# (a past-state build doesn't apply sql/live/production_text.sql, a full build does)
"${P[@]}" -d "$DB" -f "$REPO/sql/live/production_text.sql" > /dev/null || { echo "FAIL production text"; exit 1; }
fi
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d "$DB" -c "$1"; }
fp() { q "select md5(pg_get_functiondef('public.zella_accept_my_invitations()'::regprocedure))"; }
acl() { q "select p.proowner::regrole || ' ' || coalesce(p.proacl::text, '') from pg_proc p where p.oid = 'public.zella_accept_my_invitations()'::regprocedure"; }
behavior() { "${P[@]}" -d "$DB" -f "$REPO/tests/security/owner_invitation_acceptance_test.sql" 2>&1; }
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q > /dev/null 2>&1; }
if ! zown_now; then
before=$(fp); before_acl=$(acl)
# production's version is zella_invitation_hardening.sql's text without its comments (13e7b4a7, read 12 Dec 2026);
# build_live gives the copy that exact text (sql/live/production_text.sql)
[ "$before" = "13e7b4a7af6cadb5b897d7bb74ac297b" ] && ok "the copy runs production's version" || bad "unexpected starting version $before"

out=$(behavior); [ $? -ne 0 ] && grep -q "FAILED: former recipient activates nothing" <<< "$out" \
  && ok "before: the former recipient of a moved owner invitation becomes owner (the finding)" || bad "before: behavior test did not fail as expected"

out=$({ echo "set default_transaction_isolation = 'repeatable read';"; cat "$MIG"; } | "${P[@]}" -d "$DB" -f - 2>&1)
[[ "$out" == *ISOLATION_REQUIRED* ]] && [ "$(fp)" = "$before" ] && ok "refuses repeatable read (ISOLATION_REQUIRED), nothing changed" || bad "isolation check: $out"
"${P[@]}" -d "$DB" -f "$MIG" > /dev/null 2>&1 && ok "applies" || { bad "applies"; "${P[@]}" -d "$DB" -f "$MIG" 2>&1 | tail -3; exit 1; }
after=$(fp)
"${P[@]}" -d "$DB" -f "$MIG" > /dev/null 2>&1 && [ "$(fp)" = "$after" ] && ok "applies again (idempotent)" || bad "second apply"
[ "$(acl)" = "$before_acl" ] && ok "grants and owner unchanged ($before_acl)" || bad "grants changed: $(acl)"
fi
out=$(behavior); code=$?
echo "$out" | grep -o 'PASS .*' | sed 's/^/  /'
n=$(echo "$out" | grep -c '^PASS ')
[ $code -eq 0 ] && [ "$n" = "18" ] && ok "after: behavior test passes ($n checks)" || { bad "after: behavior ($n checks)"; echo "$out" | grep -m2 -E 'ERROR|FAILED'; }

# a cancellation holding the invitation wins over an acceptance that arrives meanwhile
q "insert into auth.users (id, email, email_confirmed_at) values ('0b000000-0000-0000-0000-000000000001', 'race@oia-race.test', now()), ('0b000000-0000-0000-0000-000000000002', 'admin@oia-race.test', now());
   insert into auth.identities (user_id, provider, email, identity_data) values ('0b000000-0000-0000-0000-000000000001', 'email', 'race@oia-race.test', '{\"email\":\"race@oia-race.test\",\"email_verified\":true}');
   insert into auth.sessions (id, user_id) values ('0b000000-0000-0000-0000-000000000001', '0b000000-0000-0000-0000-000000000001');
   insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('0b000000-0000-0000-0000-0000000000a1', 'Race', 'UTC', true, 'active');
   insert into public.business_members (business_id, user_id, role, status) values ('0b000000-0000-0000-0000-0000000000a1', '0b000000-0000-0000-0000-000000000001', 'owner', 'invited');
   insert into public.business_invitations (id, business_id, email, owner_name, invited_by, status, auth_user_id, expires_at, role) values
     ('0b000000-0000-0000-0000-0000000000b1', '0b000000-0000-0000-0000-0000000000a1', 'race@oia-race.test', 'Race', '0b000000-0000-0000-0000-000000000002', 'sent', '0b000000-0000-0000-0000-000000000001', now() + interval '7 days', 'owner')" > /dev/null
"${P[@]}" -d "$DB" -c "begin; select public.zella_admin_invitation_cancel('0b000000-0000-0000-0000-0000000000a1', '0b000000-0000-0000-0000-0000000000b1'); select pg_sleep(2); commit;" > /dev/null 2>&1 &
cancel_pid=$!
holding() { for _ in $(seq 1 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and state = 'active' and query like '%pg_sleep%' and pid <> pg_backend_pid()")" = "1" ] && return 0; sleep 0.05; done; return 1; }
holding || bad "the cancellation never started"   # it holds the invitation from here until its commit
accepted=$("${P[@]}" -d "$DB" -f - 2>&1 <<'SQL' | tail -1
begin;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"0b000000-0000-0000-0000-000000000001","role":"authenticated","session_id":"0b000000-0000-0000-0000-000000000001","email":"race@oia-race.test","amr":[{"method":"otp"}]}', true) is null;
select public.zella_accept_my_invitations();
commit;
SQL
)
wait $cancel_pid
seats=$(q "select count(*) from public.business_members where business_id = '0b000000-0000-0000-0000-0000000000a1'")
audits=$(q "select count(*) from public.audit_logs where business_id = '0b000000-0000-0000-0000-0000000000a1' and action = 'invitation.accepted'")
[ "$accepted" = "0" ] && [ "$seats" = "0" ] && [ "$audits" = "0" ] \
  && ok "a cancellation in progress wins: the acceptance waits, then activates nothing (no seat, no audit row)" || bad "race: accepted=$accepted seats=$seats audits=$audits"

# an invitation that expires while the acceptance waits for its lock activates nothing: expiry is checked again
# after the lock, at the time it is taken (clock_timestamp), not at the start of the transaction
q "insert into auth.users (id, email, email_confirmed_at) values ('0c000000-0000-0000-0000-000000000001', 'late@oia-race.test', now());
   insert into auth.identities (user_id, provider, email, identity_data) values ('0c000000-0000-0000-0000-000000000001', 'email', 'late@oia-race.test', '{\"email\":\"late@oia-race.test\",\"email_verified\":true}');
   insert into auth.sessions (id, user_id) values ('0c000000-0000-0000-0000-000000000001', '0c000000-0000-0000-0000-000000000001');
   insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('0c000000-0000-0000-0000-0000000000a1', 'Late', 'UTC', true, 'active');
   insert into public.business_members (business_id, user_id, role, status) values ('0c000000-0000-0000-0000-0000000000a1', '0c000000-0000-0000-0000-000000000001', 'owner', 'invited');
   insert into public.business_invitations (id, business_id, email, owner_name, invited_by, status, auth_user_id, expires_at, role) values
     ('0c000000-0000-0000-0000-0000000000b1', '0c000000-0000-0000-0000-0000000000a1', 'late@oia-race.test', 'Late', '0b000000-0000-0000-0000-000000000002', 'sent', '0c000000-0000-0000-0000-000000000001', clock_timestamp() + interval '2 seconds', 'owner')" > /dev/null
"${P[@]}" -d "$DB" -c "begin; select 1 from public.business_invitations where id = '0c000000-0000-0000-0000-0000000000b1' for update; select pg_sleep(4); commit;" > /dev/null 2>&1 &
lock_pid=$!
holding || bad "the lock holder never started"
late=$("${P[@]}" -d "$DB" -f - 2>&1 <<'SQL' | tail -1
begin;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"0c000000-0000-0000-0000-000000000001","role":"authenticated","session_id":"0c000000-0000-0000-0000-000000000001","email":"late@oia-race.test","amr":[{"method":"otp"}]}', true) is null;
select public.zella_accept_my_invitations();
commit;
SQL
)
wait $lock_pid
seat=$(q "select status from public.business_members where business_id = '0c000000-0000-0000-0000-0000000000a1'")
inv=$(q "select status from public.business_invitations where id = '0c000000-0000-0000-0000-0000000000b1'")
[ "$late" = "0" ] && [ "$seat" = "invited" ] && [ "$inv" = "sent" ] \
  && ok "an invitation that expires while the acceptance waits for its lock activates nothing" || bad "expiry after the wait: accepted=$late seat=$seat invitation=$inv"

if ! zown_now; then
# the migration refuses a drifted function, and so does the rollback
q "begin; create or replace function public.zella_accept_my_invitations() returns integer language sql security definer set search_path = public as 'select -1';
   commit;" > /dev/null
drift=$(fp)
out=$("${P[@]}" -d "$DB" -f "$MIG" 2>&1); [[ "$out" == *VERSION_MISMATCH* ]] && [ "$(fp)" = "$drift" ] && ok "the migration refuses a drifted function (VERSION_MISMATCH)" || bad "migration drift: $out"
out=$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1); [[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(fp)" = "$drift" ] && ok "the rollback refuses a drifted function (ROLLBACK_DRIFT)" || bad "rollback drift: $out"
q "do \$\$ begin execute (select definition from public.zella_function_archive where migration = 'zella_owner_invitation_acceptance'); end \$\$" > /dev/null
"${P[@]}" -d "$DB" -f "$MIG" > /dev/null 2>&1 && [ "$(fp)" = "$after" ] && ok "applies over production's version again" || bad "reapply after drift"

rollback && rollback && ok "the rollback runs twice" || bad "rollback"
[ "$(fp)" = "$before" ] && ok "the rollback restores production's definition exactly" || bad "fingerprint after rollback: $(fp)"
[ "$(acl)" = "$before_acl" ] && ok "grants and owner unchanged after the rollback" || bad "grants after rollback: $(acl)"
[ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_owner_invitation_acceptance'")" = "0" ] && ok "the rollback leaves no archive rows" || bad "archive rows left"
out=$(behavior); [ $? -ne 0 ] && grep -q "FAILED: former recipient activates nothing" <<< "$out" && ok "after the rollback the finding is back (behavior test fails)" || { bad "after rollback: behavior test did not fail"; echo "$out" | tail -3; }
"${P[@]}" -d "$DB" -f "$MIG" > /dev/null 2>&1 && [ "$(fp)" = "$after" ] && ok "applies again after the rollback" || bad "reapply"
fi
echo; [ $fails = 0 ] && echo "ALL PASSED" || echo "$fails FAILED"
[ $fails = 0 ]; ZCLAIM_STATUS=$?; exit "$ZCLAIM_STATUS"
