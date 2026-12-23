#!/usr/bin/env bash
# sql/zella_rollback_approvals.sql (owner decision D-119, 5 Dec 2026) on an isolated copy of production's schema
# (tests/lib/build_live.sh), with sql/zella_admin_mfa_enrollment.sql as the guarded file. Never production.
#   - the file and its rollback: read committed only, apply twice, roll back twice to production exactly, drift refused;
#   - the MFA enrollment rollback refuses without a Zella Voice owner's approval (ROLLBACK_NOT_APPROVED, nothing
#     changes); an admin who isn't an owner can't approve; only guarded rollbacks can be approved; an approval expires,
#     is used once, and counts only while its giver is still an owner; with one it runs, and both the approval and the
#     run are audited; run again with nothing left to undo, it needs no approval (safe to run twice);
#   - under the D-80 rule (the owner or the partner), where it exists, the partner approves too;
#   - the approvals file's own rollback refuses while a guarded file is still installed.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec}; PORT=${ZPG_PORT:-55433}; export ZPG_HOST=$HOST ZPG_PORT=$PORT; DB=${ZTEST_DB:-zpr_rollback_appr_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$HOST" "$PORT" "$DB"
P=(psql -X -h "$HOST" -p "$PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
"${P[@]}" -d postgres -c "do \$\$ begin
  if not exists (select from pg_roles where rolname = 'supabase_auth_admin') then create role supabase_auth_admin nologin noinherit; end if;
end \$\$;" > /dev/null
"${P[@]}" -d postgres -c "create database $DB" > /dev/null 2>&1 || { echo "REFUSED: database $DB already exists or could not be created" >&2; exit 1; }
cleanup() {
  local rc=$? err
  if ! err=$(psql -X -h "$HOST" -p "$PORT" -U postgres -d postgres -qc "drop database if exists $DB with (force)" 2>&1); then
    echo "CLEANUP FAILED: test database $DB was not dropped: $err" >&2; rc=1
  fi
  exit $rc
}
trap cleanup EXIT
"$REPO/tests/lib/build_live.sh" "$DB" --until zella_rollback_approvals > /dev/null
Q=("${P[@]}" -d "$DB")
q() { "${Q[@]}" -c "$1" 2>&1; }
# Supabase gives every new public table to anon, authenticated and service_role by default (service_role also bypasses
# row security); the isolated build doesn't, so this database does it here, as production would
q "alter default privileges for role postgres in schema public grant all on tables to anon, authenticated, service_role" > /dev/null
code() { local c; c=$(sed -E 's/^.*ERROR: +([A-Z_]+).*$/\1/' <<< "$1"); grep -m1 -E '^[A-Z_]+$' <<< "$c" || echo "$1"; }
F="$REPO/sql/zella_rollback_approvals.sql"; RB="$REPO/sql/rollback/zella_rollback_approvals_rollback.sql"
MF="$REPO/sql/zella_admin_mfa_enrollment.sql"; MRB="$REPO/sql/rollback/zella_admin_mfa_enrollment_rollback.sql"
fp() { "${Q[@]}" -f "$REPO/sql/live/fingerprint.sql" | md5sum | cut -c1-32; }
FAILS=0; ok() { echo "PASS $1"; }; bad() { echo "FAIL $1"; FAILS=$((FAILS + 1)); }
mfa_installed() { q "select (to_regclass('public.admin_mfa_permits') is not null)::int + (to_regprocedure('public.zella_admin_mfa_guard_trg()') is not null)::int"; }

# 1. the file: read committed only; twice; rolled back twice to production exactly; drift refused
out=$({ echo "set default_transaction_isolation = 'repeatable read';"; cat "$F"; } | "${Q[@]}" -f - 2>&1) && bad "the file ran at repeatable read" \
  || { [[ "$out" == *ISOLATION_REQUIRED* ]] && ok "the file refuses at any isolation but read committed (ISOLATION_REQUIRED)" || bad "isolation: $out"; }
before=$(fp)
"${Q[@]}" -f "$F" > /dev/null; "${Q[@]}" -f "$F" > /dev/null; applied=$(fp)
"${Q[@]}" -f "$RB" > /dev/null; "${Q[@]}" -f "$RB" > /dev/null
[ "$(fp)" = "$before" ] && ok "applies twice, rolls back twice to production's structure exactly" || bad "rollback not exact"
"${Q[@]}" -f "$F" > /dev/null; [ "$(fp)" = "$applied" ] && ok "applies again to the same state" || bad "re-apply differs"
q "do \$\$ begin execute regexp_replace(pg_get_functiondef('public.zella_rollback_approval_use(text)'::regprocedure), 'begin', 'begin perform 1;'); end \$\$" > /dev/null
drifted=$(fp); out=$("${Q[@]}" -f "$F" 2>&1) && bad "the file ran over a changed function" \
  || { [[ "$out" == *VERSION_MISMATCH* ]] && [ "$(fp)" = "$drifted" ] && ok "a changed function stops the file (VERSION_MISMATCH), changing nothing" || bad "drift: $out"; }
out=$("${Q[@]}" -f "$RB" 2>&1) && bad "the rollback ran over a changed function" \
  || { [[ "$out" == *ROLLBACK_DRIFT* ]] && ok "a changed function stops the rollback (ROLLBACK_DRIFT)" || bad "rollback drift: $out"; }
"${Q[@]}" -f "$RB" > /dev/null 2>&1 || true
q "drop function if exists public.zella_rollback_approval_use(text)" > /dev/null
"${Q[@]}" -f "$F" > /dev/null
[ "$(q "select has_function_privilege('authenticated', 'public.zella_rollback_approve(uuid,text,text)', 'execute')
         or has_function_privilege('anon', 'public.zella_rollback_approve(uuid,text,text)', 'execute')
         or has_function_privilege('service_role', 'public.zella_rollback_approval_use(text)', 'execute')
         or has_function_privilege('authenticated', 'public.zella_rollback_approval_use(text)', 'execute')
         or has_table_privilege('service_role', 'public.rollback_approvals', 'select,insert,update,delete,truncate,references,trigger')
         or has_table_privilege('authenticated', 'public.rollback_approvals', 'select,insert,update,delete,truncate,references,trigger')
         or has_table_privilege('anon', 'public.rollback_approvals', 'select,insert,update,delete,truncate,references,trigger')")" = f ] \
  && [ "$(q "select has_function_privilege('service_role', 'public.zella_rollback_approve(uuid,text,text)', 'execute')")" = t ] \
  && ok "approving is server only (the service role, from owner-provision-business); using an approval is for the rollback scripts only; nobody, the service role included, reads or writes the table directly" || bad "grants"

# people: an owner, a second owner account, an admin who isn't an owner, a partner (for the D-80 rule below)
O=c1190000-0000-0000-0000-000000000001 O2=c1190000-0000-0000-0000-000000000002 A=c1190000-0000-0000-0000-000000000003 PT=c1190000-0000-0000-0000-000000000004
q "insert into auth.users (id, email, invited_at) values ('$O', 'owner@example.com', now()), ('$O2', 'owner2@example.com', now()),
     ('$A', 'admin@example.com', now()), ('$PT', 'partner@example.com', now());
   insert into public.platform_admins (user_id, role) values ('$O', 'zella_owner'), ('$O2', 'zella_owner'), ('$A', 'security_admin'), ('$PT', 'security_admin')" > /dev/null
approve() { q "select public.zella_rollback_approve('$1', '${2:-zella_admin_mfa_enrollment}', '${3:-Counsel agreed to undo it}') ->> 'id'"; }

# 2. the guarded rollback without an approval: refused, nothing changes
"${Q[@]}" -f "$MF" > /dev/null; mfa=$(fp)
out=$("${Q[@]}" -f "$MRB" 2>&1) && bad "the MFA rollback ran without an owner's approval" \
  || { [[ "$out" == *ROLLBACK_NOT_APPROVED* ]] && [ "$(fp)" = "$mfa" ] && ok "without a Zella Voice owner's approval the MFA rollback refuses (ROLLBACK_NOT_APPROVED), changing nothing" || bad "no approval: $out"; }

# 3. who and what may be approved
[ "$(code "$(approve "$A")")" = OWNER_REQUIRED ] && ok "an admin who isn't an owner can't approve (OWNER_REQUIRED)" || bad "non-owner approve: $(approve "$A")"
[ "$(code "$(approve "$O" zella_money)")" = ROLLBACK_NOT_GUARDED ] && ok "only a guarded rollback can be approved (ROLLBACK_NOT_GUARDED)" || bad "unguarded: $(approve "$O" zella_money)"
[ "$(code "$(approve "$O" zella_admin_mfa_enrollment "x")")" = REASON_REQUIRED ] && ok "an approval needs a reason (REASON_REQUIRED)" || bad "reason"
[ "$(q "select count(*) from public.rollback_approvals")" = 0 ] && ok "refused approvals record nothing" || bad "refused approvals recorded"

# 4. an expired approval doesn't count; a new one replaces it
id=$(approve "$O")
[ "$(code "$(approve "$O")")" = ROLLBACK_ALREADY_APPROVED ] && ok "one open approval per rollback (ROLLBACK_ALREADY_APPROVED)" || bad "second approval"
q "update public.rollback_approvals set approved_at = now() - interval '2 days', expires_at = now() - interval '1 day' where id = '$id'" > /dev/null
out=$("${Q[@]}" -f "$MRB" 2>&1) && bad "an expired approval let the rollback run" \
  || { [[ "$out" == *ROLLBACK_NOT_APPROVED* ]] && [ "$(fp)" = "$mfa" ] && ok "an expired approval doesn't count (ROLLBACK_NOT_APPROVED), nothing changes" || bad "expired: $out"; }

# 5. an approval from someone who is no longer an owner doesn't count
id=$(approve "$O2")
[ -n "$id" ] && [ "$(q "select used_by from public.rollback_approvals where id <> '$id' order by approved_at limit 1")" = expired ] \
  && ok "a new approval closes the expired one (used_by expired)" || bad "expired not closed"
q "update public.platform_admins set role = 'security_admin' where user_id = '$O2'" > /dev/null
out=$("${Q[@]}" -f "$MRB" 2>&1) && bad "an approval from a former owner let the rollback run" \
  || { [[ "$out" == *ROLLBACK_NOT_APPROVED* ]] && [ "$(fp)" = "$mfa" ] && ok "an approval from someone no longer an owner doesn't count, nothing changes" || bad "former owner: $out"; }
# a former owner's open approval never blocks a current owner: approving closes it (used_by approver_not_owner)
old=$id; id=$(approve "$O" || true)
[ -n "$id" ] && [ "$(q "select used_by from public.rollback_approvals where id = '$old'")" = approver_not_owner ] \
  && [[ "$id" =~ ^[0-9a-f-]{36}$ ]] && ok "a current owner's approval closes the open one of someone no longer an owner (used_by approver_not_owner)" || bad "former owner's approval blocks: $id"

# an approval that expires while the rollback waits for its locks doesn't count: expiry is checked at the moment of use
out=$("${Q[@]}" -c "begin; select now();
  update public.rollback_approvals set expires_at = clock_timestamp() + interval '2 seconds' where id = '$id';
  select pg_sleep(3); select public.zella_rollback_approval_use('zella_admin_mfa_enrollment'); rollback;" 2>&1) \
  && bad "an approval that expired during the wait was used" \
  || { [[ "$out" == *ROLLBACK_NOT_APPROVED* ]] && ok "an approval that expired while the rollback waited doesn't count (ROLLBACK_NOT_APPROVED)" || bad "expiry at use: $out"; }

# a replaced approval check (same name, does nothing) never lets the MFA rollback run without an approval
q "update public.rollback_approvals set used_at = now(), used_by = 'test' where id = '$id'" > /dev/null
saved=$(q "select pg_get_functiondef('public.zella_rollback_approval_use(text)'::regprocedure)")
q "create or replace function public.zella_rollback_approval_use(p_migration text) returns uuid language sql as \$\$ select null::uuid \$\$" > /dev/null
out=$("${Q[@]}" -f "$MRB" 2>&1) && bad "the MFA rollback ran through a replaced approval check" \
  || { [[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(fp)" != "" ] && [ "$(mfa_installed)" = 2 ] && ok "a replaced approval check stops the MFA rollback (ROLLBACK_DRIFT), nothing changes" || bad "replaced check: $out"; }
"${Q[@]}" -c "$saved" > /dev/null

# 6. with an owner's approval it runs; the approval is used once; both are audited
id=$(approve "$O")
[ "$(q "select count(*) from public.audit_logs where action = 'platform.rollback_approved' and entity_id = '$id' and user_id = '$O'
         and new_data ->> 'migration' = 'zella_admin_mfa_enrollment' and new_data ->> 'reason' = 'Counsel agreed to undo it'")" = 1 ] \
  && ok "the approval is audited (platform.rollback_approved: who, which rollback, why)" || bad "approval audit"
"${Q[@]}" -f "$MRB" > /dev/null 2>&1 && [ "$(mfa_installed)" = 0 ] && ok "with a Zella Voice owner's approval the MFA rollback runs" || bad "approved rollback did not run"
[ "$(q "select (used_at is not null)::text || '/' || used_by from public.rollback_approvals where id = '$id'")" = "true/postgres" ] \
  && [ "$(q "select count(*) from public.audit_logs where action = 'platform.rollback_run' and entity_id = '$id' and user_id = '$O'
              and new_data ->> 'migration' = 'zella_admin_mfa_enrollment' and new_data ->> 'run_by' = 'postgres'")" = 1 ] \
  && ok "the approval is used (who ran it) and the run is audited (platform.rollback_run, with the approving owner)" || bad "use or run audit"
"${Q[@]}" -f "$MRB" > /dev/null 2>&1 && ok "run again with nothing left to undo, it needs no approval (safe to run twice)" || bad "second run"
"${Q[@]}" -f "$MF" > /dev/null
out=$("${Q[@]}" -f "$MRB" 2>&1) && bad "a used approval counted twice" \
  || { [[ "$out" == *ROLLBACK_NOT_APPROVED* ]] && ok "an approval is used once: after re-applying, the rollback needs a new one" || bad "used twice: $out"; }

# 7. the D-80 rule (sql/zella_platform_approvers.sql: the owner or the partner), where it exists: the partner approves
q "create function public.zella_platform_is_approver(p_user uuid) returns boolean language sql stable as \$\$ select p_user in ('$O', '$PT') \$\$" > /dev/null
[ "$(code "$(approve "$A")")" = OWNER_REQUIRED ] || bad "an admin approved under the D-80 rule"
id=$(approve "$PT")
"${Q[@]}" -f "$MRB" > /dev/null 2>&1 && [ "$(mfa_installed)" = 0 ] && [ "$(q "select user_id from public.audit_logs where action = 'platform.rollback_run' and entity_id = '$id'")" = "$PT" ] \
  && ok "under the D-80 rule the partner approves; an admin who is neither still can't" || bad "partner"
q "drop function public.zella_platform_is_approver(uuid)" > /dev/null

# 8. the approvals file's own rollback refuses while a guarded file is installed (that undo would be lost, NN-10)
"${Q[@]}" -f "$MF" > /dev/null
out=$("${Q[@]}" -f "$RB" 2>&1) && bad "the approvals rollback ran while the MFA guard is installed" \
  || { [[ "$out" == *ROLLBACK_BLOCKED* ]] && ok "the approvals file's rollback refuses while a guarded file is installed (ROLLBACK_BLOCKED)" || bad "blocked: $out"; }
out=$({ echo "set default_transaction_isolation = 'repeatable read';"; cat "$MRB"; } | "${Q[@]}" -f - 2>&1) && bad "the MFA rollback ran at repeatable read" \
  || { [[ "$out" == *ISOLATION_REQUIRED* ]] && ok "the MFA rollback refuses at any isolation but read committed (ISOLATION_REQUIRED)" || bad "MFA rollback isolation: $out"; }

# 9. an approving owner who loses the role while the MFA rollback runs: the rollback waits for that change, then refuses
#    (the owner and partner places are locked while the approval is used; CodeAnt, PR #358)
q "update public.platform_admins set role = 'zella_owner' where user_id = '$O2'" > /dev/null
id=$(approve "$O2")
TMPD=$(mktemp -d)
( PGAPPNAME=zdem "${Q[@]}" -c "begin" -c "update public.platform_admins set role = 'security_admin' where user_id = '$O2'" -c "select pg_sleep(2)" -c "commit" > "$TMPD/dem" 2>&1 ) &
UP=no; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zdem' and query like 'select pg_sleep%'")" = 1 ] && { UP=yes; break; }; sleep 0.1; done
out=$("${Q[@]}" -f "$MRB" 2>&1) || true; wait
[ "$UP" = yes ] && [ "$(q "select role from public.platform_admins where user_id = '$O2'")" = security_admin ] && [[ "$out" == *ROLLBACK_NOT_APPROVED* ]] && [ "$(mfa_installed)" = 2 ] \
  && ok "an approving owner demoted while the MFA rollback runs: it waits, then refuses (ROLLBACK_NOT_APPROVED) and changes nothing" \
  || bad "approver race: up=$UP role=$(q "select role from public.platform_admins where user_id = '$O2'") mfa=$(mfa_installed) $(echo "$out" | grep -m1 ERROR) $(cat "$TMPD/dem")"
rm -rf "$TMPD"

# 10. any part of sql/zella_platform_approvers.sql still installed blocks the approvals file's rollback, not only one
#     function (its rollback would lose the approval it needs; CodeAnt, PR #358)
approve "$O" > /dev/null; "${Q[@]}" -f "$MRB" > /dev/null 2>&1; [ "$(mfa_installed)" = 0 ] || bad "could not remove the MFA guard for the partial install case"
q "insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_platform_approvers', 'public.zella_live_switches(uuid)', 'x', md5('x'))" > /dev/null
out=$("${Q[@]}" -f "$RB" 2>&1) && bad "the approvals rollback ran while a replaced function wasn't restored" \
  || { [[ "$out" == *ROLLBACK_BLOCKED* ]] && ok "a function the approvers file replaced and hasn't restored blocks the approvals rollback (ROLLBACK_BLOCKED)" || bad "partial (archive): $out"; }
q "delete from public.zella_function_archive where migration = 'zella_platform_approvers'" > /dev/null
q "create function public.zella_platform_partner_named() returns uuid language sql as 'select null::uuid'" > /dev/null
out=$("${Q[@]}" -f "$RB" 2>&1) && bad "the approvals rollback ran while a function of the approvers file remained" \
  || { [[ "$out" == *ROLLBACK_BLOCKED* ]] && ok "any function of the approvers file left blocks the approvals rollback (ROLLBACK_BLOCKED)" || bad "partial (function): $out"; }
q "drop function public.zella_platform_partner_named()" > /dev/null

[ $FAILS = 0 ] && echo "ALL PASSED" || { echo "$FAILS FAILED"; exit 1; }
