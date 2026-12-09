#!/usr/bin/env bash
# Release requests expire on their own while number ordering is off (owner decisions of 3 Dec 2026 and D-114, 5 Dec 2026;
# #169 rebuild R3, docs/admin/PR169_REBUILD_PLAN.md), sql/zella_number_release_expiry.sql. A release request that no one
# decided holds its number (zella_number_assign_guard refuses NUMBER_RELEASE_OPEN), and while ordering is off nobody can
# approve it. zella_number_release_expire_due(limit) closes release requests still waiting 7 days after they were made,
# only while number_orders_enabled isn't true, as cancelled with a fixed reason and one telephony.number_order_expired
# audit row each, on the order's own business. While ordering is on, a person decides; nothing expires (D-114).
# Checks: before (the hold never ends); refuses repeatable read; applies, twice (one job); the job is created switched
# off and a re-run keeps the owner's switch; server only (an owner's session, a business's owner, signed out); nothing
# expires while ordering is on; a missing switch counts as off; only old waiting releases expire (not purchases, newer
# ones or decided ones); batch limit, oldest first; never twice; audit on its own business only; the number is free
# again; rollback twice keeps every row; works without pg_cron; drift refused both ways.
# Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). No provider is called. Made up data only.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# Test databases: run-unique names by default, for the database and the template build_live keeps (never the shared
# zlive). The names, the isolation check, the claim held for the whole run, the OIDs and the cleanup are
# tests/lib/name_claim.sh's (#740; this suite's own copy of the claim is gone, and main's build_live refuses it): a
# database that already exists is refused; a name another run holds is refused; only what this run made is dropped, by
# its OID; a template passed in ZPG_TEMPLATE that already existed is used, never rebuilt or dropped.
ZSFX="$$_$RANDOM"; DB=${DB:-zr169_releaseexpiry_$ZSFX}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zr169_releaseexpiry_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
zella_after_build() { zclaim_record; }   # called by the fixtures right after build_live made the database
zclaim_check   # the claim session still holds the names, right before the fixtures build
. "$REPO/tests/lib/aiphone_fixtures.sh" zella_number_order_approvers zella_number_order_requests_off
[ -n "$ZCLAIM_DB_OID" ] || { echo "FAIL the database's OID was not recorded; $DB is kept"; exit 1; }
[ "$ZCLAIM_TPL_NEW" = 0 ] || [ -n "$ZCLAIM_TPL_OID" ] || { echo "FAIL the template's OID was not recorded; $ZPG_TEMPLATE is kept (drop it by hand)"; exit 1; }
F="$REPO/sql/zella_number_release_expiry.sql"; RB="$REPO/sql/rollback/zella_number_release_expiry_rollback.sql"
FN='zella_number_release_expire_due(integer)'
fn() { q "select count(*) from pg_proc where oid = to_regprocedure('public.$FN')"; }
md() { q "select md5(pg_get_functiondef('public.$FN'::regprocedure))"; }
job() { q "select coalesce((select active::text || '|' || schedule || '|' || command from cron.job where jobname = 'zella_number_release_expiry'), 'none')"; }
MEM=${U}8
q "insert into auth.users (id, email, invited_at) values ('$MEM', 'member@aiphone.test', now());
   insert into public.business_members (business_id, user_id, role, status) values ('$A', '$MEM', 'owner', 'active')" > /dev/null
switch() { q "update public.platform_settings set value = '$1' where key = 'number_orders_enabled'" > /dev/null; }
key() { cat /proc/sys/kernel/random/uuid; }
order() { # kind e164 business-or-null age-days -> id
  local id; id=$(srv "select public.zella_number_order_request('${U}3', '$1', '$2', $3, null, 'Owner asked by email', '$(key)') ->> 'id'")
  q "update public.number_orders set created_at = now() - interval '$4 days', updated_at = now() - interval '$4 days' where id = '$id'" > /dev/null
  echo "$id"; }
st() { q "select status from public.number_orders where id = '$1'"; }
session() { "${P[@]}" -c "set role $1" -c "$2" 2>&1 | head -1; }
switch false
R_OLD=$(order release +15125550701 null 8)          # waiting 8 days: expires
R_OLD_B=$(order release +15125550702 "'$B'" 10)     # for business B, 10 days: expires first (on B's activity)
R_NEW=$(order release +15125550703 null 6)          # 6 days: stays
P_OLD=$(order purchase +15125550704 "'$A'" 9)       # a purchase: never expires here
R_DEC=$(order release +15125550705 null 9)          # decided: stays approved
srv "select public.zella_number_order_decide('${U}1', '$R_DEC', true, 'Approved for the test')" > /dev/null

[ "$(fn)" = 0 ] && [ "$(srv "insert into public.business_phone_numbers (business_id, e164, status) values ('$A', '+15125550701', 'active')")" = NUMBER_RELEASE_OPEN ] \
  && ok "before: the held number can't be assigned, and nothing ends the hold" || bad "before"
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fn)" = 0 ] \
  && ok "refuses to run at repeatable read, changing nothing" || bad "isolation"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fn)" = 1 ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
M1=$(md)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)" = "$M1" ] && [ "$(q "select count(*) from cron.job where jobname = 'zella_number_release_expiry'")" = 1 ] \
  && ok "applies again (idempotent, one job)" || bad "second apply"
[[ "$(job)" == "false|41 * * * *|select public.zella_number_release_expire_due(100)" ]] && ok "the job exists hourly, switched off (the owner switches it on)" || bad "job: $(job)"

[[ "$(session authenticated "select public.zella_number_release_expire_due(10)")" == *"permission denied"* ]] && ok "a signed in session can't run it (server only, SEC-7)" || bad "authenticated"
[[ "$(session anon "select public.zella_number_release_expire_due(10)")" == *"permission denied"* ]] && ok "signed out callers can't run it" || bad "anon"

# the read only count docs/admin/DEPLOY_ORDER.md gives before the job is switched on counts what a run would close:
# nothing while ordering is on (CodeAnt round 5 on #603), the requests due while it is off
VQ=$(python3 -I -c "import re,sys; t=open(sys.argv[1]).read(); m=re.search(r'Before it, count what it would close, read only: \x60([^\x60]*)\x60', t); print(' '.join(m.group(1).split()) if m else '')" "$REPO/docs/admin/DEPLOY_ORDER.md")
switch true
[ "$(srv "select public.zella_number_release_expire_due(100)")" = 0 ] && [ "$(st "$R_OLD")" = requested ] && ok "while ordering is on, nothing expires: a person decides (D-114)" || bad "expired while on"
[ -n "$VQ" ] && [ "$(q "${VQ%;}")" = 0 ] && ok "the deploy doc's count says 0 while ordering is on, as the run closes nothing" || bad "deploy doc count while on: $(q "${VQ%;}") [$VQ]"
switch false
[ -n "$VQ" ] && [ "$(q "${VQ%;}")" = 2 ] && ok "and the two requests due while it is off" || bad "deploy doc count while off: $(q "${VQ%;}")"
# read committed only, also when it runs (CodeAnt P2 on #603): at repeatable read a switch-on committed after the
# snapshot (the row was missing) can't be seen, so the run is refused and nothing expires
RRX=$("${P[@]}" -c "set client_min_messages = warning" -c "begin isolation level repeatable read" -c "set local role service_role" -c "select public.zella_number_release_expire_due(100)" -c "commit" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+).*/\1/p' | head -1)
[ "$RRX" = ISOLATION_REQUIRED ] && [ "$(st "$R_OLD")" = requested ] && ok "a run at repeatable read is refused (ISOLATION_REQUIRED) and closes nothing" || bad "repeatable read run: ${RRX:-no error} $(st "$R_OLD")"
[ "$(srv "select public.zella_number_release_expire_due(0)")" = 0 ] && [ "$(srv "select public.zella_number_release_expire_due(null)")" = 0 ] && ok "a limit under 1 does nothing" || bad "zero limit"
[ "$(srv "select public.zella_number_release_expire_due(1)")" = 1 ] && [ "$(st "$R_OLD_B")" = cancelled ] && [ "$(st "$R_OLD")" = requested ] \
  && ok "while ordering is off, one batch closes at most its limit, oldest first" || bad "batch limit: $(st "$R_OLD_B") $(st "$R_OLD")"
q "delete from public.platform_settings where key = 'number_orders_enabled'" > /dev/null
[ "$(srv "select public.zella_number_release_expire_due(100)")" = 1 ] && [ "$(st "$R_OLD")" = cancelled ] && ok "a missing switch counts as off: the next batch closes the rest" || bad "second batch"
q "insert into public.platform_settings (key, value) values ('number_orders_enabled', 'false')" > /dev/null
[ "$(st "$R_NEW")/$(st "$P_OLD")/$(st "$R_DEC")" = "requested/requested/approved" ] && ok "newer releases, purchases and decided orders are untouched" || bad "others"
[ "$(srv "select public.zella_number_release_expire_due(100)")" = 0 ] && ok "a second run finds nothing (never twice)" || bad "rerun"
[ "$(q "select decision_reason || '|' || (decided_by is null)::text from public.number_orders where id = '$R_OLD'")" = "Expired: not decided within 7 days while number ordering was off.|true" ] \
  && ok "the order says why, and no person decided it" || bad "reason"
[ "$(q "select count(*) from public.audit_logs where action = 'telephony.number_order_expired' and user_id is null
       and old_data ->> 'status' = 'requested' and new_data ->> 'status' = 'cancelled' and (new_data ->> 'after_days')::int = 7")" = 2 ] \
  && ok "each expiry is audited once" || bad "audit"
[ "$(q "select count(*) from public.audit_logs where action = 'telephony.number_order_expired' and entity_id = '$R_OLD_B' and business_id = '$B'")" = 1 ] \
  && [ "$(q "select count(*) from public.audit_logs where action = 'telephony.number_order_expired' and business_id = '$A'")" = 0 ] \
  && ok "an expiry shows only on its own business's activity (TEN-1)" || bad "audit business"
[ "$(srv "insert into public.business_phone_numbers (business_id, e164, status) values ('$A', '+15125550701', 'active') returning e164")" = +15125550701 ] \
  && ok "the freed number can be assigned again" || bad "still held"

# Concurrency (D-114, CodeAnt #603 P2): the expiry holds the number_orders_enabled row FOR SHARE, so it never cancels
# while a switch-on is committing. A second session turns ordering on and holds its write for 3 seconds; the expiry run
# started meanwhile waits for it and then sees ordering on: nothing expires.
R_RACE=$(order release +15125550706 null 9)
bg_on() { "${P[@]}" -c "set client_min_messages = warning" -c "begin" -c "$1" -c "select pg_sleep(3)" -c "commit" > /dev/null 2>&1 & BGP=$!; sleep 1; }
bg_on "update public.platform_settings set value = 'true' where key = 'number_orders_enabled'"
T0=$(date +%s); RC=$(srv "select public.zella_number_release_expire_due(100)"); T1=$(date +%s); wait "$BGP"
[ "$RC" = 0 ] && [ "$(st "$R_RACE")" = requested ] && [ $((T1 - T0)) -ge 1 ] \
  && ok "a switch-on committing while the expiry runs: the expiry waits for it, sees ordering on, and closes nothing" || bad "race on: $RC $(st "$R_RACE") waited $((T1 - T0))s"
switch false
# the switch row missing (counts as off) while a switch-on inserts it: the expiry waits for the insert too
q "delete from public.platform_settings where key = 'number_orders_enabled'" > /dev/null
bg_on "insert into public.platform_settings (key, value) values ('number_orders_enabled', 'true')"
RC=$(srv "select public.zella_number_release_expire_due(100)"); wait "$BGP"
[ "$RC" = 0 ] && [ "$(st "$R_RACE")" = requested ] && ok "a switch-on inserting the missing row while the expiry runs: it waits and closes nothing" || bad "race insert: $RC $(st "$R_RACE")"
switch false
# the other way round: an expiry run holding the row makes a switch-on wait until it has finished
"${P[@]}" -c "set client_min_messages = warning" -c "begin" -c "set role service_role" -c "select public.zella_number_release_expire_due(100)" -c "select pg_sleep(3)" -c "commit" > /dev/null 2>&1 & BGP=$!; sleep 1
T0=$(date +%s); q "update public.platform_settings set value = 'true' where key = 'number_orders_enabled'" > /dev/null; T1=$(date +%s); wait "$BGP"
[ $((T1 - T0)) -ge 1 ] && [ "$(st "$R_RACE")" = cancelled ] && ok "a switch-on during an expiry run waits until the run has finished (it expired while ordering was off)" || bad "race expiry first: waited $((T1 - T0))s $(st "$R_RACE")"
switch false
q "update cron.job set active = true where jobname = 'zella_number_release_expiry'" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && [[ "$(job)" == true\|* ]] && ok "a re-run never switches the owner's job off" || bad "re-run reset the job"
ROWS=$(q "select count(*) from public.number_orders"); AUD=$(q "select count(*) from public.audit_logs where action = 'telephony.number_order_expired'")
# the list names the decider (decided_by): none on a request this job closed, the person on a cancel with the same words
# (CodeAnt on #603: "no decider" must come from the database, not from a missing email)
LMD() { q "select md5(pg_get_functiondef('public.zella_number_orders_list(uuid,integer)'::regprocedure))"; }
L1=$(LMD)
H=$(order release +15125550799 null 1)
srv "select public.zella_number_order_cancel('${U}1', '$H', 'Expired: not decided within 7 days while number ordering was off.')" > /dev/null
q "update auth.users set email = null where id = '${U}1'" > /dev/null 2>&1
dec() { srv "select coalesce(e ->> 'decided_by', 'none') || '|' || (e ? 'decided_by')::text from jsonb_array_elements(public.zella_number_orders_list('${U}1', 200)) e where e ->> 'id' = '$1'"; }
[ "$(st "$R_OLD")" = cancelled ] && [ "$(dec "$R_OLD")" = "none|true" ] && ok "the list says an expired request has no decider (decided_by null)" || bad "list expired: $(dec "$R_OLD")"
[ "$(st "$H")" = cancelled ] && [ "$(dec "$H")" = "${U}1|true" ] && ok "a person's cancel with the same words, by someone with no email, still names the decider" || bad "list human: $(dec "$H")"
q "update auth.users set email = 'owner@aiphone.test' where id = '${U}1'" > /dev/null
# the archived original of the list: a forward re-run and the rollback check the pair, and never trust a missing or
# changed row
ARCW="migration = 'zella_number_release_expiry' and signature = 'public.zella_number_orders_list(uuid,integer)'"
q "create table public.zt_arc as select * from public.zella_function_archive where $ARCW; delete from public.zella_function_archive where $ARCW" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a re-run refuses when the list's archived original is missing" || bad "re-run, archive missing"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_ARCHIVE_MISSING* ]] && [ "$(LMD)" = "$L1" ] && [ "$(fn)" = 1 ] \
  && ok "the rollback refuses a missing archive row (ROLLBACK_ARCHIVE_MISSING), changing nothing" || bad "rollback, archive missing"
q "insert into public.zella_function_archive select * from public.zt_arc; update public.zella_function_archive set definition = definition || ' ' where $ARCW" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a re-run refuses a changed archived text" || bad "re-run, archive text"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(LMD)" = "$L1" ] && [ "$(fn)" = 1 ] \
  && ok "the rollback never runs a changed archived text (ROLLBACK_DRIFT), changing nothing" || bad "rollback, archive text"
q "delete from public.zella_function_archive where $ARCW; insert into public.zella_function_archive select * from public.zt_arc; drop table public.zt_arc" > /dev/null
ROWS=$(q "select count(*) from public.number_orders")   # with the cancelled request above
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fn)" = 0 ] && [ "$(job)" = none ] && ok "rollback removes the function and the job" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fn)" = 0 ] && ok "rollback runs twice" || bad "second rollback"
[ "$(LMD)" = c25a1977dc4dad1a8457a033e24baa96 ] && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_number_release_expiry'")" = 0 ] \
  && ok "the rollback restores sql/zella_number_order_approvers.sql's list exactly and clears its archive row" || bad "list after rollback: $(LMD)"
[ "$(q "select count(*) from public.number_orders")" = "$ROWS" ] && [ "$(q "select count(*) from public.audit_logs where action = 'telephony.number_order_expired'")" = "$AUD" ] \
  && ok "rollback keeps every order and audit row" || bad "rollback rows"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)" = "$M1" ] && ok "applies again after the rollback" || bad "re-apply"
"${P[@]}" -f "$RB" > /dev/null 2>&1
nocron_cycle "$F" "$RB" && [ "$(fn)" = 0 ] && ok "applies and rolls back on a database without pg_cron (no job)" || bad "without pg_cron"
"${P[@]}" -f "$F" > /dev/null 2>&1
q "do \$\$ begin execute replace(pg_get_functiondef('public.$FN'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a changed function stops the migration" || bad "migration drift"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(fn)" = 1 ] && ok "a changed function stops the rollback, changing nothing" || bad "rollback drift"
finish
