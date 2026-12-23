#!/usr/bin/env bash
# sql/zella_admin_mfa_enrollment.sql on an isolated copy of production's schema (tests/lib/build_live.sh): the guard
# test, then rollback (nothing left behind, twice), then the migration again (twice). Never point this at production.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec}; PORT=${ZPG_PORT:-55433}; export ZPG_HOST=$HOST ZPG_PORT=$PORT; DB=zpr_mfa_enrollment_$$
. "$REPO/tests/lib/own_state.sh" zella_admin_mfa_enrollment   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/isolated_guard.sh"
zella_require_isolated "$HOST" "$PORT" "$DB"
P=(psql -h "$HOST" -p "$PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
"${P[@]}" -d postgres -c "do \$\$ begin
  if not exists (select from pg_roles where rolname = 'supabase_auth_admin') then
    create role supabase_auth_admin nologin noinherit;
  end if;
end \$\$;"
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"}
trap '"${P[@]}" -d postgres -c "drop database if exists $DB" > /dev/null 2>&1' EXIT
if zown_now; then   # production now: the guard only, nothing applied or rolled back
  "${P[@]}" -d "$DB" -f "$HERE/guard_test.sql"; echo "PASS admin MFA enrollment guard on production now"; exit 0
fi
"${P[@]}" -d "$DB" -f "$REPO/sql/zella_admin_mfa_enrollment.sql"
"${P[@]}" -d "$DB" -f "$REPO/sql/zella_admin_mfa_enrollment.sql"
"${P[@]}" -d "$DB" -f "$HERE/guard_test.sql"
# undoing this security rule needs a Zella Voice owner's approval (owner decision D-119, sql/zella_rollback_approvals.sql;
# tested in tests/rollback_approvals/run.sh): an owner and one approval before each rollback that runs
[ "$("${P[@]}" -d "$DB" -c "select to_regprocedure('public.zella_rollback_approve(uuid,text,text)') is not null")" = t ] || { echo "FAIL: sql/zella_rollback_approvals.sql is not in the state before this file" >&2; exit 1; }
"${P[@]}" -d "$DB" -c "insert into auth.users (id, email, invited_at) values ('c1190000-0000-0000-0000-0000000000f1', 'mfa-owner@example.com', now());
  insert into public.platform_admins (user_id, role) values ('c1190000-0000-0000-0000-0000000000f1', 'zella_owner')" > /dev/null
approve() { "${P[@]}" -d "$DB" -c "select public.zella_rollback_approve('c1190000-0000-0000-0000-0000000000f1', 'zella_admin_mfa_enrollment', 'Test rollback')" > /dev/null; }
approve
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
# so do forced row security, an index changed under the same name, and an added policy
while IFS='|' read -r change undo what; do
  "${P[@]}" -d "$DB" -c "$change"
  out=$("${P[@]}" -d "$DB" -f "$REPO/sql/rollback/zella_admin_mfa_enrollment_rollback.sql" 2>&1) && { echo "FAIL: the rollback dropped a table with $what" >&2; exit 1; }
  [[ "$out" == *ROLLBACK_DRIFT* ]] || { echo "FAIL: $what: expected ROLLBACK_DRIFT, got: $out" >&2; exit 1; }
  [ "$("${P[@]}" -d "$DB" -c "select to_regclass('public.admin_mfa_permits') is not null")" = t ] || { echo "FAIL: $what: the table is gone" >&2; exit 1; }
  "${P[@]}" -d "$DB" -c "$undo"
done <<'CHANGES'
alter table public.admin_mfa_permits force row level security|alter table public.admin_mfa_permits no force row level security|forced row security
alter index public.admin_mfa_permits_pkey set (fillfactor = 50)|alter index public.admin_mfa_permits_pkey reset (fillfactor)|an index changed under the same name
create policy zt_added on public.admin_mfa_permits for select to authenticated using (true)|drop policy zt_added on public.admin_mfa_permits|an added policy
CHANGES
# and so does moving the index or the table to another tablespace (pg_get_indexdef doesn't show it)
TS="zpr_ts_$$"; TS_DIR=$(mktemp -d "${TMPDIR:-/tmp}/zella-ts.XXXX")
trap '"${P[@]}" -d postgres -c "drop database if exists $DB" > /dev/null 2>&1; "${P[@]}" -d postgres -c "drop tablespace if exists $TS" > /dev/null 2>&1; rm -rf "$TS_DIR"' EXIT
if { [ "$(id -u)" != 0 ] || chown postgres "$TS_DIR"; } && "${P[@]}" -d postgres -c "create tablespace $TS location '$TS_DIR'" > /dev/null 2>&1; then
  for move in "alter index public.admin_mfa_permits_pkey set tablespace $TS|alter index public.admin_mfa_permits_pkey set tablespace pg_default|the index in another tablespace" \
              "alter table public.admin_mfa_permits set tablespace $TS|alter table public.admin_mfa_permits set tablespace pg_default|the table in another tablespace"; do
    IFS='|' read -r change undo what <<< "$move"
    "${P[@]}" -d "$DB" -c "$change"
    out=$("${P[@]}" -d "$DB" -f "$REPO/sql/rollback/zella_admin_mfa_enrollment_rollback.sql" 2>&1) && { echo "FAIL: the rollback dropped $what" >&2; exit 1; }
    [[ "$out" == *ROLLBACK_DRIFT* ]] || { echo "FAIL: $what: expected ROLLBACK_DRIFT, got: $out" >&2; exit 1; }
    "${P[@]}" -d "$DB" -c "$undo"
    echo "PASS the rollback refuses $what (ROLLBACK_DRIFT, table kept)"
  done
  "${P[@]}" -d postgres -c "drop tablespace $TS" > /dev/null
elif [ "${ZELLA_TEST_ALLOW_NO_TABLESPACE:-}" = 1 ]; then
  # opted out explicitly: the check must at least read where the index and table live
  grep -q "reltablespace" "$REPO/sql/rollback/zella_admin_mfa_enrollment_rollback.sql" \
    || { echo "FAIL: the rollback's drift check ignores tablespaces" >&2; exit 1; }
  echo "NOTE: tablespace moves not run (ZELLA_TEST_ALLOW_NO_TABLESPACE=1); checked that the drift check reads reltablespace"
else
  echo "FAIL: no tablespace could be created, so the tablespace checks didn't run (set ZELLA_TEST_ALLOW_NO_TABLESPACE=1 to accept that)" >&2
  exit 1
fi
rm -rf "$TS_DIR"
approve
"${P[@]}" -d "$DB" -f "$REPO/sql/rollback/zella_admin_mfa_enrollment_rollback.sql"
"${P[@]}" -d "$DB" -f "$REPO/sql/zella_admin_mfa_enrollment.sql"
echo "PASS admin MFA enrollment guard, rollback and re-apply; a changed permits table (column, forced row security, index, policy, tablespace) stops the rollback"
