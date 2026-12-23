#!/usr/bin/env bash
# Tests sql/zella_plan_audit_member_reads.sql (CodeRabbit PR #211; owner decisions of 4 Dec 2026) on an ISOLATED copy of production's database, never
# production: the cases fail without the file; the file refuses anything but read committed and a drifted policy; it
# applies twice; the cases pass; the rollback (twice, through sql/rollback/run.sh) restores audit_logs' policies exactly
# and refuses drift; the file applies again after it.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# Test databases: the shared name claim (tests/lib/name_claim.sh, #740), which owns the EXIT trap: run-unique names by
# default, the isolation check before anything connects, a claim on both names held for the whole run by one session
# that tests/lib/build_live.sh checks (ZELLA_NAME_CLAIM_PID and ZELLA_NAME_CLAIM_APP), the template claimed whether or
# not it exists, a database that already exists refused (never rebuilt), and on exit only what this run made is
# dropped, each by the OID recorded at the build (also after a failed build; a template passed in that already existed
# is used, never dropped). This suite's own copy of the claim is gone: it set no claim session, so build_live.sh
# refused it on main.
. "$REPO/tests/lib/own_state.sh" zella_plan_audit_member_reads   # applied (sql/MANIFEST): the state before it, then production now
ZSFX="$$_$RANDOM"; DB=${ZPAM_DB:-zpr_plan_audit_$ZSFX}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zpr_plan_audit_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
zclaim_build ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; exit 1; }
[ -n "$ZCLAIM_DB_OID" ] || { echo "FAIL the database's OID was not recorded; $DB is kept"; exit 1; }
# a template this run made but couldn't record would be left behind by a passing run (#740)
# a build --until an applied file makes no template, so there is none to record
[ "$ZCLAIM_TPL_NEW" = 0 ] || [ -n "$ZCLAIM_TPL_OID" ] || zclaim_absent "$ZPG_TEMPLATE" || { echo "FAIL the template's OID was not recorded (or its lookup failed); $ZPG_TEMPLATE is kept (drop it by hand)"; exit 1; }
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

# a lock held elsewhere stops the file or the rollback after 2 seconds (lock_timeout; reviewer P3 on #257): CREATE and
# DROP POLICY on audit_logs take ACCESS EXCLUSIVE, which would otherwise queue every read of audit_logs behind them. A
# second session (a run-unique application name) holds an ACCESS SHARE lock on audit_logs; the run is bounded so a
# missing lock_timeout fails the check instead of hanging; the holder is ended after
held_run() { local app="zpr_plan_audit_hold_${ZSFX}_$1" out i
  PGAPPNAME=$app "${P[@]}" -c "begin" -c "lock table public.audit_logs in access share mode" -c "select pg_sleep(60)" -c "commit" > /dev/null 2>&1 &
  local hp=$!
  for i in $(seq 1 200); do [ "$("${P[@]}" -c "select count(*) from pg_locks l join pg_stat_activity a using (pid) where a.application_name = '$app' and l.relation = 'public.audit_logs'::regclass and l.granted")" -ge 1 ] && break; sleep 0.05; done
  out=$(timeout 30 "${@:2}" 2>&1)
  "${P[@]}" -c "select pg_terminate_backend(pid) from pg_stat_activity where application_name = '$app'" > /dev/null; wait "$hp" 2> /dev/null
  printf '%s' "$out"; }
if zown_now; then   # what a member may read of the audit log today
  if out=$("${P[@]}" -f "$HERE/cases.sql" 2>&1); then ok "the cases pass on production now"; else fail "the cases on production now: $(grep -m2 -E 'ERROR|CONTEXT' <<< "$out")"; fi
  ZCLAIM_STATUS=0; exit 0
fi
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
out=$(held_run f "${P[@]}" -f "$MIG")
[[ "$out" == *"lock timeout"* ]] && [ "$(state)" = "$before" ] && ok "a lock held on audit_logs stops the file after 2 seconds, changing nothing" || fail "file lock_timeout: $out"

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
out=$(held_run r "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q)
[[ "$out" == *"lock timeout"* ]] && [ "$(state)" = "$after" ] && ok "a lock held on audit_logs stops the rollback after 2 seconds, changing nothing" || fail "rollback lock_timeout: $out"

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
[ "$soft" = 0 ] || { echo "$pass passed, $soft failed"; ZCLAIM_STATUS=1; exit 1; }
echo "ALL PASSED ($pass checks)"; ZCLAIM_STATUS=0; exit 0
