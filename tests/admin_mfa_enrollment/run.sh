#!/usr/bin/env bash
# sql/zella_admin_mfa_enrollment.sql on an isolated copy of production's schema (tests/lib/build_live.sh): the guard
# test, then rollback (nothing left behind, twice), then the migration again (twice). Never point this at production.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
HOST=/var/lib/postgresql/zella-sec; PORT=55433; DB=zpr_mfa_enrollment
. "$REPO/tests/lib/isolated_guard.sh"
zella_require_isolated "$HOST" "$PORT" "$DB"
P=(psql -h "$HOST" -p "$PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
"${P[@]}" -d postgres -c "do \$\$ begin
  if not exists (select from pg_roles where rolname = 'supabase_auth_admin') then
    create role supabase_auth_admin nologin noinherit;
  end if;
end \$\$;"
"$REPO/tests/lib/build_live.sh" "$DB"
trap '"${P[@]}" -d postgres -c "drop database if exists $DB" > /dev/null 2>&1' EXIT
"${P[@]}" -d "$DB" -f "$REPO/sql/zella_admin_mfa_enrollment.sql"
"${P[@]}" -d "$DB" -f "$REPO/sql/zella_admin_mfa_enrollment.sql"
"${P[@]}" -d "$DB" -f "$HERE/guard_test.sql"
"${P[@]}" -d "$DB" -f "$REPO/sql/rollback/zella_admin_mfa_enrollment_rollback.sql"
"${P[@]}" -d "$DB" -f "$REPO/sql/rollback/zella_admin_mfa_enrollment_rollback.sql"
left=$("${P[@]}" -d "$DB" -c "select (select count(*) from pg_trigger where tgname in ('zella_admin_mfa_verify', 'zella_admin_mfa_remove'))
  + (to_regclass('public.admin_mfa_permits') is not null)::int + (to_regprocedure('public.zella_admin_mfa_guard_trg()') is not null)::int
  + (to_regprocedure('public.zella_authorize_admin_mfa_add(uuid,uuid,timestamptz)') is not null)::int")
[ "$left" = 0 ] || { echo "FAIL: the rollback left $left objects behind" >&2; exit 1; }
"${P[@]}" -d "$DB" -f "$REPO/sql/zella_admin_mfa_enrollment.sql"
# a changed permits table (here a column added later) makes the rollback refuse and keep it (DB-4)
"${P[@]}" -d "$DB" -c "alter table public.admin_mfa_permits add column proof_method text"
out=$("${P[@]}" -d "$DB" -f "$REPO/sql/rollback/zella_admin_mfa_enrollment_rollback.sql" 2>&1) && { echo "FAIL: the rollback dropped a changed permits table" >&2; exit 1; }
[[ "$out" == *ROLLBACK_DRIFT* ]] || { echo "FAIL: expected ROLLBACK_DRIFT, got: $out" >&2; exit 1; }
[ "$("${P[@]}" -d "$DB" -c "select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'admin_mfa_permits' and column_name = 'proof_method'")" = 1 ] \
  || { echo "FAIL: the refused rollback changed the table" >&2; exit 1; }
"${P[@]}" -d "$DB" -c "alter table public.admin_mfa_permits drop column proof_method"
"${P[@]}" -d "$DB" -f "$REPO/sql/rollback/zella_admin_mfa_enrollment_rollback.sql"
"${P[@]}" -d "$DB" -f "$REPO/sql/zella_admin_mfa_enrollment.sql"
echo "PASS admin MFA enrollment guard, rollback and re-apply; a changed permits table stops the rollback"
