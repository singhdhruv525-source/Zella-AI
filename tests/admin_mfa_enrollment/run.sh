#!/usr/bin/env bash
# Exercise the Auth database boundary in the repository's isolated PostgreSQL cluster.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
HOST=/var/lib/postgresql/zella-sec; PORT=55433; DB=zq_mfa_enrollment
. "$REPO/tests/lib/isolated_guard.sh"
zella_require_isolated "$HOST" "$PORT" "$DB"
P=(psql -h "$HOST" -p "$PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
"${P[@]}" -d postgres -c "do \$\$ begin
  if not exists (select from pg_roles where rolname = 'supabase_auth_admin') then
    create role supabase_auth_admin nologin noinherit;
  end if;
end \$\$;"
"$REPO/tests/lib/build_full.sh" "$DB" "$REPO/sql/zella_admin_sessions.sql" "$REPO/sql/zella_admin_mfa_enrollment.sql"
"${P[@]}" -d "$DB" -f "$REPO/sql/zella_admin_mfa_enrollment.sql"
"${P[@]}" -d "$DB" -f "$HERE/guard_test.sql"
"${P[@]}" -d "$DB" -f "$REPO/sql/rollback/zella_admin_mfa_enrollment_rollback.sql"
"${P[@]}" -d "$DB" -f "$REPO/sql/zella_admin_mfa_enrollment.sql"
