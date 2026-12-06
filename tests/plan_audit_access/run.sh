#!/usr/bin/env bash
# Tests sql/zella_plan_audit_member_reads.sql (CodeRabbit PR #211; owner decisions of 4 Dec 2026) on an ISOLATED copy of production's database, never
# production: the cases fail without the file; the file refuses anything but read committed and a drifted policy; it
# applies twice; the cases pass; the rollback (twice, through sql/rollback/run.sh) restores audit_logs' policies exactly
# and refuses drift; the file applies again after it.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=zpr_plan_audit_$$   # one database per run, dropped at the end
. "$REPO/tests/lib/isolated_guard.sh"
zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
bash "$REPO/tests/lib/build_live.sh" "$DB" > /dev/null
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1 -v ON_ERROR_ROLLBACK=off)
MIG="$REPO/sql/zella_plan_audit_member_reads.sql"
RB="$REPO/sql/rollback/zella_plan_audit_member_reads_rollback.sql"
SL='public.zella_security_log(uuid,integer,timestamp with time zone)'   # the team screen's security log (security definer)
state() { "${P[@]}" -c "select string_agg(polname || '|' || polcmd::text || '|' || polpermissive || '|' || polroles::text || '|' ||
  coalesce(pg_get_expr(polqual, polrelid), '') || '|' || coalesce(pg_get_expr(polwithcheck, polrelid), ''), E'\n' order by polname)
  || (select relrowsecurity::text || relforcerowsecurity::text || coalesce(relacl::text, '') from pg_class where oid = 'public.audit_logs'::regclass)
  || '|' || (select md5(pg_get_functiondef(p.oid)) || coalesce(p.proacl::text, '') || p.proowner::regrole::text from pg_proc p where p.oid = '$SL'::regprocedure)
  || '|' || (select count(*) from public.zella_function_archive where migration = 'zella_plan_audit_member_reads')
  from pg_policy where polrelid = 'public.audit_logs'::regclass"; }
# drift helper: the security log with one harmless change in its body, or back to a saved definition
sl_change() { "${P[@]}" -c "do \$\$ begin execute replace(pg_get_functiondef('$SL'::regprocedure), 'least(greatest(p_limit,1),200)', 'least(greatest(p_limit,1),199)'); end \$\$" > /dev/null; }
rows() { "${P[@]}" -c "select count(*) || ':' || md5(coalesce(string_agg(id::text || action || coalesce(old_data::text, '') || coalesce(new_data::text, ''), ',' order by id), '')) from public.audit_logs"; }
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q; }
pass=0; ok() { echo "PASS $1"; pass=$((pass + 1)); }
fail() { echo "FAIL $1"; exit 1; }

before=$(state); rows_before=$(rows)
"${P[@]}" -f "$HERE/cases.sql" > /dev/null 2>&1 && fail "the cases passed without the file"
ok "the cases fail on production's policies (the finding is real: members read plan save rows)"

for f in "$MIG" "$RB"; do
  if out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -f "$f" 2>&1); then fail "$(basename "$f") ran at repeatable read"; fi
  [[ "$out" == *ISOLATION_REQUIRED* ]] || fail "$(basename "$f") at repeatable read: $out"
  grep -qF "select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));" "$f" || fail "$(basename "$f") has no schema change lock"
done
[ "$(state)" = "$before" ] || fail "a refused run changed the policies"
ok "the file and the rollback take the schema change lock and refuse anything but read committed"

# drift 1: the member policy is not production's; drift 2: a different policy already has this file's name
"${P[@]}" -c "alter policy \"business members can view audit logs\" on public.audit_logs using (business_id is not null)" > /dev/null
drift=$(state)
if out=$("${P[@]}" -f "$MIG" 2>&1); then fail "the file applied over a changed member policy"; fi
[[ "$out" == *VERSION_MISMATCH* && "$(state)" == "$drift" ]] || fail "member policy drift: $out"
"${P[@]}" -c "alter policy \"business members can view audit logs\" on public.audit_logs using ((business_id is not null) and is_business_member(business_id))" > /dev/null
[ "$(state)" = "$before" ] || fail "could not restore the member policy"
for pol in zella_audit_hide_plan_saves zella_audit_billing_roles; do
  "${P[@]}" -c "create policy $pol on public.audit_logs as restrictive for select to authenticated using (true)" > /dev/null
  drift=$(state)
  if out=$("${P[@]}" -f "$MIG" 2>&1); then fail "the file accepted a different policy named $pol"; fi
  [[ "$out" == *VERSION_MISMATCH* && "$(state)" == "$drift" ]] || fail "same name drift ($pol): $out"
  "${P[@]}" -c "drop policy $pol on public.audit_logs" > /dev/null
done
[ "$(state)" = "$before" ] || fail "could not restore after the name drift check"
saved=$("${P[@]}" -c "select pg_get_functiondef('$SL'::regprocedure)")
sl_change; drift=$(state)
if out=$("${P[@]}" -f "$MIG" 2>&1); then fail "the file applied over a changed security log"; fi
[[ "$out" == *VERSION_MISMATCH* && "$(state)" == "$drift" ]] || fail "security log drift: $out"
"${P[@]}" -c "$saved" > /dev/null
[ "$(state)" = "$before" ] || fail "could not restore the security log"
ok "the file refuses a changed member policy, a different policy under either of its names, or a changed security log, changing nothing (VERSION_MISMATCH)"

# the archive the rollback needs: a stale archive row before the file stops it, changing nothing (CodeAnt, PR #257)
"${P[@]}" -c "insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_plan_audit_member_reads', '$SL', 'stale', md5('stale'))" > /dev/null
drift=$(state)
if out=$("${P[@]}" -f "$MIG" 2>&1); then fail "the file applied over a stale archive row"; fi
[[ "$out" == *VERSION_MISMATCH* && "$(state)" == "$drift" ]] || fail "stale archive: $out"
"${P[@]}" -c "delete from public.zella_function_archive where migration = 'zella_plan_audit_member_reads'" > /dev/null
[ "$(state)" = "$before" ] || fail "could not clean up the stale archive row"
ok "the file refuses a stale archive row for the security log, changing nothing (VERSION_MISMATCH)"

"${P[@]}" -f "$MIG" > /dev/null; after=$(state)
# already applied but the archive row is gone: the rollback couldn't restore production's security log, so the file
# refuses instead of reporting success (CodeAnt, PR #257)
"${P[@]}" -c "create table public.ztest_saved_archive as select * from public.zella_function_archive where migration = 'zella_plan_audit_member_reads';
  delete from public.zella_function_archive where migration = 'zella_plan_audit_member_reads'" > /dev/null
if out=$("${P[@]}" -f "$MIG" 2>&1); then fail "the file accepted the patched security log without its archived original"; fi
[[ "$out" == *VERSION_MISMATCH* ]] || fail "missing archive: $out"
"${P[@]}" -c "insert into public.zella_function_archive select * from public.ztest_saved_archive; drop table public.ztest_saved_archive" > /dev/null
[ "$(state)" = "$after" ] || fail "could not restore the archive row"
ok "the file refuses an applied security log whose archived original is missing (VERSION_MISMATCH)"
"${P[@]}" -f "$MIG" > /dev/null
[ "$(state)" = "$after" ] && [ "$after" != "$before" ] || fail "the second run changed something"
ok "the file applies twice with the same result"

"${P[@]}" -f "$HERE/cases.sql" > /dev/null
[ "$(rows)" = "$rows_before" ] || fail "audit rows changed"
ok "cases: no member reads plan save rows; staff and viewers read no billing row, owners, admins and managers read their own business's; automation history still reads; the other business sees only its own; server code keeps every snapshot"

"${P[@]}" -c "alter policy zella_audit_hide_plan_saves on public.audit_logs using (true)" > /dev/null
drift=$(state)
if out=$(rollback 2>&1); then fail "the rollback dropped a changed policy"; fi
[[ "$out" == *ROLLBACK_DRIFT* && "$(state)" == "$drift" ]] || fail "rollback drift refusal: $out"
"${P[@]}" -c "alter policy zella_audit_hide_plan_saves on public.audit_logs using (action <> 'billing.plan_saved')" > /dev/null
"${P[@]}" -c "alter policy zella_audit_billing_roles on public.audit_logs using (true)" > /dev/null
drift=$(state)
if out=$(rollback 2>&1); then fail "the rollback dropped a changed billing policy"; fi
[[ "$out" == *ROLLBACK_DRIFT* && "$(state)" == "$drift" ]] || fail "rollback drift refusal (billing): $out"
"${P[@]}" -c "alter policy zella_audit_billing_roles on public.audit_logs using (not starts_with(action, 'billing.') or public.zella_has_role(business_id, array['owner', 'admin', 'manager']))" > /dev/null
[ "$(state)" = "$after" ] || fail "could not restore after the rollback drift check"
saved=$("${P[@]}" -c "select pg_get_functiondef('$SL'::regprocedure)")
sl_change; drift=$(state)
if out=$(rollback 2>&1); then fail "the rollback ran over a changed security log"; fi
[[ "$out" == *ROLLBACK_DRIFT* && "$(state)" == "$drift" ]] || fail "rollback security log drift: $out"
"${P[@]}" -c "$saved" > /dev/null
[ "$(state)" = "$after" ] || fail "could not restore the security log after the rollback drift check"
ok "the rollback refuses either changed policy or a changed security log and changes nothing (ROLLBACK_DRIFT)"

rollback > /dev/null; rollback > /dev/null
[ "$(state)" = "$before" ] && [ "$(rows)" = "$rows_before" ] || fail "the rollback did not restore the policies exactly"
ok "the rollback (run twice) restores audit_logs' policies and the security log exactly (its grants and owner too, no archive row left); no audit row changed"

"${P[@]}" -f "$MIG" > /dev/null
[ "$(state)" = "$after" ] || fail "the file did not apply again after the rollback"
ok "the file applies again after the rollback"
echo "ALL PASSED ($pass checks)"
