#!/usr/bin/env bash
# Tests sql/zella_plan_audit_member_reads.sql (CodeRabbit PR #211; owner decisions of 4 Dec 2026) on an ISOLATED copy of production's database, never
# production: the cases fail without the file; the file refuses anything but read committed and a drifted policy; it
# applies twice; the cases pass; the rollback (twice, through sql/rollback/run.sh) restores audit_logs' policies exactly
# and refuses drift; the file applies again after it.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# Test databases (as tests/resend_lock_order/run.sh, #740): run-unique names by default, the database and the template
# build_live keeps (never the shared zlive); a database that already exists is refused, never rebuilt; on exit this run
# drops only what it made, each checked by its OID: the database, and the template only when this run made it (a
# template passed in ZPG_TEMPLATE that already existed is used, never dropped).
ZSFX="$$_$RANDOM"; DB=${DB:-zpr_plan_audit_$ZSFX}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zpr_plan_audit_tpl_$ZSFX}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
PQ=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres)
dboid() { "${PQ[@]}" -c "select oid from pg_database where datname = '$1'"; }
# a lookup that fails (psql's exit status) refuses the run, before anything is dropped or made; its empty answer is never
# read as "no such database" (#740: build_live would then drop and rebuild a database that exists)
absent() { local o; o=$(dboid "$1") || { echo "REFUSED: could not check whether database $1 exists; nothing was dropped or made"; exit 1; }
  [ -z "$o" ]; }
for n in "$DB" "$ZPG_TEMPLATE"; do
  [[ "$n" =~ ^[a-z0-9_]+$ ]] || { echo "REFUSED: database name $n (lower case letters, digits and _ only)"; exit 1; }
done
[ "$DB" != "$ZPG_TEMPLATE" ] || { echo "REFUSED: the database and the template must differ"; exit 1; }
# The names are claimed before they are checked, and held for the whole run: a session advisory lock per name, in one
# psql session kept open beside this run. A second run with the same name refuses at once, so two runs can never both
# pass the "doesn't exist" check below and then rebuild, and so drop, each other's database. The session, and with it
# the locks, ends when this run does. Only an explicit "f" from the server means another run holds a name; no answer
# (the session could not be opened, or stopped) is reported as that, with psql's own message.
ZLKERR=$(mktemp)
coproc ZLK { exec "${PQ[@]}" 2> "$ZLKERR"; }
ZLK_PID=$ZLK_PID
trap 'kill "$ZLK_PID" 2> /dev/null; rm -f "$ZLKERR"' EXIT   # until the full cleanup below
zlock() {   # $1 a database name: 0 when this run now holds it; 1 when another run does; 2 when the server did not answer
  local got=""
  { echo "select pg_try_advisory_lock(hashtextextended('zella_test_db:' || '$1', 0));" >&"${ZLK[1]}"; } 2> /dev/null
  read -r -t 10 got <&"${ZLK[0]}" 2> /dev/null
  case "$got" in t) return 0;; f) return 1;; esac
  echo "REFUSED: could not open the lock session to the test server ($ZPG_HOST port $ZPG_PORT)$(kill -0 "$ZLK_PID" 2> /dev/null || echo '; it has stopped'): $(head -3 "$ZLKERR")"
  return 2; }
claimed() { case $1 in 0) return 0;; 1) echo "REFUSED: another run is using the name $2 (set $3 to a new name)";; esac; exit 1; }
rc=0; zlock "$DB" || rc=$?; claimed $rc "$DB" DB
absent "$DB" || { echo "REFUSED: database $DB already exists; this run uses only a database it makes (set DB to a new name)"; exit 1; }
# the template name is claimed whether or not it exists (CodeAnt nitpick on #257): a template another run has just made
# exists, and that run drops it at its end, so seeing it is no reason to skip the claim. While another run holds it,
# this run refuses. Only after the claim is "made by this run" decided, by whether it exists now.
rc=0; zlock "$ZPG_TEMPLATE" || rc=$?; claimed $rc "$ZPG_TEMPLATE" ZPG_TEMPLATE
TPL_NEW=0; absent "$ZPG_TEMPLATE" && TPL_NEW=1
# the names this run holds, the template always: tests/lib/build_live.sh (#740) refuses a name another run has claimed,
# never these
export ZELLA_NAME_CLAIMED="$DB $ZPG_TEMPLATE"
OWN_OID=""; TPL_OID=""
zdrop() {   # $1 a database this run made, $2 its OID as made ('' = not recorded: nothing is dropped)
  local o; o=$(dboid "$1") || { echo "cleanup: $1 could not be checked; it is kept" >&2; return 0; }
  [ -n "$o" ] || return 0
  [ -n "$2" ] || { echo "cleanup: $1 has no recorded OID from this run; it is kept" >&2; return 0; }
  if [ "$o" = "$2" ]; then "${PQ[@]}" -c "drop database \"$1\" with (force)" > /dev/null || echo "cleanup: could not drop $1" >&2
  else echo "cleanup: $1 is not the database this run made (OID $o, made $2); it is kept" >&2; fi
}
cleanup() { zdrop "$DB" "$OWN_OID"; [ "$TPL_NEW" = 1 ] && zdrop "$ZPG_TEMPLATE" "$TPL_OID"
  kill "$ZLK_PID" 2> /dev/null; rm -f "$ZLKERR"; return 0; }
trap cleanup EXIT
# right after build_live made the database (and the template, when this run made it), as the fixtures' hook does
# (a failed lookup records nothing, so nothing is dropped; the checks below then fail the run)
zella_after_build() { OWN_OID=$(dboid "$DB") || OWN_OID=""
  if [ "$TPL_NEW" = 1 ]; then TPL_OID=$(dboid "$ZPG_TEMPLATE") || TPL_OID=""; fi; return 0; }
# a build that fails may already have made the database or the template: they are recorded by OID before the run
# stops, so the cleanup drops them (CodeAnt nitpick on #257). Only names this run claimed and found absent are
# recorded (the template only when TPL_NEW), so nothing of another run's is ever dropped.
bash "$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || { zella_after_build; echo "FAIL build"; exit 1; }
zella_after_build
[ -n "$OWN_OID" ] || { echo "FAIL the database's OID was not recorded; $DB is kept"; exit 1; }
# a template this run made but couldn't record would be left behind by a passing run (#740)
[ "$TPL_NEW" = 0 ] || [ -n "$TPL_OID" ] || { echo "FAIL the template's OID was not recorded; $ZPG_TEMPLATE is kept (drop it by hand)"; exit 1; }
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1 -v ON_ERROR_ROLLBACK=off)
MIG="$REPO/sql/zella_plan_audit_member_reads.sql"
RB="$REPO/sql/rollback/zella_plan_audit_member_reads_rollback.sql"
SL='public.zella_security_log(uuid,integer,timestamp with time zone)'   # the team screen's security log (security definer)
state() { "${P[@]}" -c "select string_agg(polname || '|' || polcmd::text || '|' || polpermissive || '|' || polroles::text || '|' ||
  coalesce(pg_get_expr(polqual, polrelid), '') || '|' || coalesce(pg_get_expr(polwithcheck, polrelid), ''), E'\n' order by polname)
  || (select relrowsecurity::text || relforcerowsecurity::text || coalesce(relacl::text, '') from pg_class where oid = 'public.audit_logs'::regclass)
  || '|' || (select md5(pg_get_functiondef(p.oid)) || coalesce(p.proacl::text, '') || p.proowner::regrole::text from pg_proc p where p.oid = '$SL'::regprocedure)
  || '|' || (select count(*) || ':' || md5(coalesce(string_agg(signature || '|' || coalesce(definition_md5, '') || '|' || coalesce(md5(definition), ''), ',' order by signature), ''))
                from public.zella_function_archive where migration = 'zella_plan_audit_member_reads')   -- the rows' content too (CodeAnt nitpick on #257)
  from pg_policy where polrelid = 'public.audit_logs'::regclass"; }
# drift helper: the security log with one harmless change in its body, or back to a saved definition
sl_change() { "${P[@]}" -c "do \$\$ begin execute replace(pg_get_functiondef('$SL'::regprocedure), 'least(greatest(p_limit,1),200)', 'least(greatest(p_limit,1),199)'); end \$\$" > /dev/null; }
# every column of every audit row (CodeAnt nitpick on #257: business_id and entity_type too)
RQ="select count(*) || ':' || md5(coalesce(string_agg(row_to_json(a)::text, ',' order by a.id), '')) from public.audit_logs a"
rows() { "${P[@]}" -c "$RQ"; }
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q; }
pass=0; ok() { echo "PASS $1"; pass=$((pass + 1)); }
fail() { echo "FAIL $1"; exit 1; }
soft=0; sfail() { echo "FAIL $1"; soft=$((soft + 1)); }   # the archive pairing checks report every failure, then fail the run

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
# an archive row under this file's name for any other function: the file archives only the security log, so the rollback
# would delete a row it doesn't own (CodeAnt P3 on #257); refused before anything changes
"${P[@]}" -c "insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_plan_audit_member_reads', 'public.ztest_other()', 'x', md5('x'))" > /dev/null
drift=$(state)
if out=$("${P[@]}" -f "$MIG" 2>&1); then sfail "the file applied with another function's archive row under its name"
elif [[ "$out" == *VERSION_MISMATCH* && "$(state)" == "$drift" ]]; then ok "the file refuses an archive row under its name for another function, changing nothing (VERSION_MISMATCH)"
else sfail "other archive row: $out"; fi
[ "$(state)" = "$drift" ] || rollback > /dev/null 2>&1   # it applied (the gap): undo it so the next checks still run
"${P[@]}" -c "delete from public.zella_function_archive where migration = 'zella_plan_audit_member_reads'" > /dev/null
[ "$(state)" = "$before" ] || fail "could not clean up the other archive row"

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

# the checks' own fingerprints see what they guard (CodeAnt nitpicks on #257): state() changes when an archived
# definition changes with the row count the same, and rows() when any audit column changes (business_id, entity_type)
AWH="where migration = 'zella_plan_audit_member_reads'"
s0=$(state); "${P[@]}" -c "update public.zella_function_archive set definition = definition || ' ' $AWH" > /dev/null; s1=$(state)
"${P[@]}" -c "update public.zella_function_archive set definition = left(definition, length(definition) - 1) $AWH" > /dev/null
[ "$s1" != "$s0" ] && [ "$(state)" = "$s0" ] && ok "state() sees an archived definition changed with the same row count" || fail "state() missed a changed archived definition"
# rows()'s own query, in one transaction rolled back at the end, so the business and the row it adds leave nothing
hout=$("${P[@]}" -c "begin" \
  -c "insert into public.businesses (id, name) values ('cf257000-0000-0000-0000-000000000001', 'Test Helper Check')" \
  -c "insert into public.audit_logs (id, action, entity_type) values ('cf257000-0000-0000-0000-000000000002', 'ztest.helper_check', 'one')" \
  -c "$RQ" -c "update public.audit_logs set entity_type = 'two' where id = 'cf257000-0000-0000-0000-000000000002'" -c "$RQ" \
  -c "update public.audit_logs set entity_type = 'one', business_id = 'cf257000-0000-0000-0000-000000000001' where id = 'cf257000-0000-0000-0000-000000000002'" -c "$RQ" \
  -c "rollback" 2>&1) || fail "the rows() check could not run: $hout"
read -r r0 r1 r2 <<< "$(tr '\n' ' ' <<< "$hout")"
[ "$r1" != "$r0" ] && [ "$r2" != "$r0" ] && [ "$(rows)" = "$rows_before" ] && ok "rows() sees a changed entity_type and a changed business_id" || fail "rows() missed a changed audit column ($r0 / $r1 / $r2)"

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
# the rollback hardening (as #687's and #722's rollbacks; CodeAnt P3 on #257): the archived text runs only when its
# stored md5 and the md5 of its text are both production's; this file's version with no archive row is
# ROLLBACK_ARCHIVE_MISSING; a missing security log is ROLLBACK_DRIFT, never recreated; another function's archive row
# under this file's name is refused and kept. Each changes nothing.
AT=public.zella_function_archive; AW="where migration = 'zella_plan_audit_member_reads'"
refuses() {   # $1 the error expected, $2 what is checked
  local out
  if out=$(rollback 2>&1); then sfail "the rollback ran: $2"
  elif [[ "$out" == *"$1"* && "$(state)" == "$drift" ]]; then ok "the rollback refuses $2, changing nothing ($1)"
  else sfail "$2: $out"; fi; }
"${P[@]}" -c "update $AT set definition_md5 = md5('x') $AW" > /dev/null; drift=$(state)
refuses ROLLBACK_DRIFT "an archive row whose stored md5 isn't production's"
"${P[@]}" -c "update $AT set definition_md5 = md5(definition) $AW" > /dev/null
"${P[@]}" -c "update $AT set definition = definition || ' ' $AW" > /dev/null; drift=$(state)
refuses ROLLBACK_DRIFT "an archived text that isn't production's"
"${P[@]}" -c "update $AT set definition = left(definition, length(definition) - 1) $AW" > /dev/null
[ "$(state)" = "$after" ] || fail "could not restore the archive row"
"${P[@]}" -c "create table public.ztest_saved_archive as select * from $AT $AW; delete from $AT $AW" > /dev/null; drift=$(state)
refuses ROLLBACK_ARCHIVE_MISSING "this file's security log with no archive row"
"${P[@]}" -c "insert into $AT select * from public.ztest_saved_archive; drop table public.ztest_saved_archive" > /dev/null
[ "$(state)" = "$after" ] || fail "could not restore the archive row"
"${P[@]}" -c "insert into $AT (migration, signature, definition, definition_md5) values ('zella_plan_audit_member_reads', 'public.ztest_other()', 'x', md5('x'))" > /dev/null; drift=$(state)
refuses ROLLBACK_DRIFT "while another function's archive row is under this file's name"
[ "$("${P[@]}" -c "select count(*) from $AT $AW and signature = 'public.ztest_other()'")" = 1 ] && ok "that other row is kept" || sfail "the other archive row was deleted"
"${P[@]}" -c "delete from $AT $AW and signature = 'public.ztest_other()'" > /dev/null
[ "$(state)" = "$after" ] || fail "could not remove the other archive row"
"${P[@]}" -c "alter function $SL rename to ztest_hidden_log" > /dev/null
if out=$(rollback 2>&1); then sfail "the rollback ran with the security log gone"
elif [[ "$out" == *ROLLBACK_DRIFT* ]] && [ -z "$("${P[@]}" -c "select to_regprocedure('$SL')")" ]; then ok "the rollback refuses a missing security log and doesn't recreate it (ROLLBACK_DRIFT)"
else sfail "missing security log: $out"; fi
"${P[@]}" -c "drop function if exists $SL; alter function public.ztest_hidden_log(uuid,integer,timestamp with time zone) rename to zella_security_log" > /dev/null
[ "$(state)" = "$after" ] || fail "could not restore the security log after the missing function check"
# the security log already back to production's text (as after a half-done manual repair) while the policies and the
# archive row are still there: the archive row is checked all the same (CodeAnt nitpick on #257). One that isn't exactly
# the paired original (its stored md5 or its text not production's) is refused, nothing dropped or deleted
saved=$("${P[@]}" -c "select pg_get_functiondef('$SL'::regprocedure)")
"${P[@]}" -c "do \$\$ begin execute (select definition from $AT $AW); end \$\$" > /dev/null
[ "$("${P[@]}" -c "select md5(pg_get_functiondef('$SL'::regprocedure))")" = 7a694e75d6baed82cb8760f094db0419 ] || fail "could not put production's security log back"
"${P[@]}" -c "update $AT set definition = definition || ' ' $AW" > /dev/null; drift=$(state)
refuses ROLLBACK_DRIFT "an altered archived text while the security log is already production's"
"${P[@]}" -c "update $AT set definition = left(definition, length(definition) - 1), definition_md5 = md5('x') $AW" > /dev/null; drift=$(state)
refuses ROLLBACK_DRIFT "an archive row with another stored md5 while the security log is already production's"
"${P[@]}" -c "update $AT set definition_md5 = md5(definition) $AW" > /dev/null
"${P[@]}" -c "$saved" > /dev/null
[ "$(state)" = "$after" ] || fail "could not restore after the production's security log check"

rollback > /dev/null; rollback > /dev/null
[ "$(state)" = "$before" ] && [ "$(rows)" = "$rows_before" ] || fail "the rollback did not restore the policies exactly"
ok "the rollback (run twice) restores audit_logs' policies and the security log exactly (its grants and owner too, no archive row left); no audit row changed"

"${P[@]}" -f "$MIG" > /dev/null
[ "$(state)" = "$after" ] || fail "the file did not apply again after the rollback"
ok "the file applies again after the rollback"
[ "$soft" = 0 ] || { echo "$pass passed, $soft failed"; exit 1; }
echo "ALL PASSED ($pass checks)"
