#!/usr/bin/env bash
# Cancel an approved number order that was never claimed (owner decision, 3 Dec 2026, PR #169 review; #169 rebuild R2,
# docs/admin/PR169_REBUILD_PLAN.md), sql/zella_number_order_cancel_approved.sql. If ordering is switched off between an
# approval and its claim, or the edge stops in between, the order stays approved and zella_number_order_cancel (requested
# orders only) can't close it. Now the owner or the partner (zella_platform_is_approver, D-80) cancels it with a reason
# of 10 to 300 characters, audited; refused once claimed or sent; the claim afterwards is refused.
# Checks: before (no way out); refuses repeatable read; applies, twice; who may (the owner and the partner, not the
# approver only; not operations, a read only admin or a business's owner; not a signed in or signed out session); the
# reason; only approved orders; claimed or sent refused; the claim afterwards refused; the number free again; audit;
# rollback exact and twice, keeping every row; drift refused both ways. Isolated server only
# (tests/lib/aiphone_fixtures.sh); never production (QA-1). No provider is called. Made up data only (SEC-4).
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# Test databases: run-unique names by default, for the database and the template build_live keeps (never the shared
# zlive). The names, the isolation check, the claim held for the whole run, the OIDs and the cleanup are
# tests/lib/name_claim.sh's (#740; this suite's own copy of the claim is gone): a database that already exists is
# refused; a name another run holds is refused; only what this run made is dropped, by its OID; a template passed in
# ZPG_TEMPLATE that already existed is used, never rebuilt or dropped.
ZSFX="$$_$RANDOM"; DB=${DB:-zr169_cancelapproved_$ZSFX}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zr169_cancelapproved_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
zella_after_build() { zclaim_record; }   # called by the fixtures right after build_live made the database
zclaim_check   # the claim session still holds the names, right before the fixtures build
. "$REPO/tests/lib/aiphone_fixtures.sh" zella_number_order_approvers zella_number_order_requests_off
[ -n "$ZCLAIM_DB_OID" ] || { echo "FAIL the database's OID was not recorded; $DB is kept"; exit 1; }
[ "$ZCLAIM_TPL_NEW" = 0 ] || [ -n "$ZCLAIM_TPL_OID" ] || { echo "FAIL the template's OID was not recorded; $ZPG_TEMPLATE is kept (drop it by hand)"; exit 1; }
F="$REPO/sql/zella_number_order_cancel_approved.sql"; RB="$REPO/sql/rollback/zella_number_order_cancel_approved_rollback.sql"
FN='zella_number_order_cancel_approved(uuid,uuid,text)'
fn() { q "select count(*) from pg_proc where oid = to_regprocedure('public.$FN')"; }
md() { q "select md5(pg_get_functiondef('public.$FN'::regprocedure))"; }
MEM=${U}8
q "insert into auth.users (id, email, invited_at) values ('$MEM', 'member@aiphone.test', now());
   insert into public.business_members (business_id, user_id, role, status) values ('$A', '$MEM', 'owner', 'active');
   update public.platform_settings set value = 'true' where key = 'number_orders_enabled'" > /dev/null
key() { cat /proc/sys/kernel/random/uuid; }
approved() { # e164 [approver] -> id of an order U3 asked for and the approver approved
  local id; id=$(srv "select public.zella_number_order_request('${U}3', 'purchase', '$1', '$A', null, 'Second line for the front desk', '$(key)') ->> 'id'")
  srv "select public.zella_number_order_decide('${2:-${U}1}', '$id', true, 'Approved for the test')" > /dev/null; echo "$id"; }
st() { q "select status from public.number_orders where id = '$1'"; }
REASON='Ordering was switched off after approval'
cancel() { srv "select public.zella_number_order_cancel_approved('$1', '$2', '${3:-$REASON}') ->> 'status'"; }
session() { "${P[@]}" -c "set role $1" -c "$2" 2>&1 | head -1; }

O1=$(approved +15125550801)
[ "$(srv "select public.zella_number_order_cancel('${U}1', '$O1', 'Cancel it')")" = NOT_PENDING ] && [ "$(fn)" = 0 ] \
  && ok "before: an approved order can't be canceled (only a claim moves it)" || bad "before"

[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fn)" = 0 ] \
  && ok "refuses to run at repeatable read, changing nothing" || bad "isolation"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fn)" = 1 ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
M1=$(md)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)" = "$M1" ] && ok "applies again (idempotent)" || bad "second apply"

[ "$(cancel "${U}3" "$O1")" = OWNER_REQUIRED ] && ok "operations with telephony.manage can't (an owner only)" || bad "ops"
[ "$(cancel "${U}5" "$O1")" = OWNER_REQUIRED ] && ok "a read only admin can't" || bad "read only"
[ "$(cancel "$MEM" "$O1")" = OWNER_REQUIRED ] && ok "a business's own owner can't (no platform role)" || bad "member"
[ "$(cancel ca000000-0000-0000-0000-0000000000ee "$O1")" = OWNER_REQUIRED ] && ok "an unknown person can't" || bad "unknown actor"
[[ "$(session authenticated "select public.zella_number_order_cancel_approved('${U}1', '$O1', '$REASON')")" == *"permission denied"* ]] && ok "a signed in session can't run it (server only, SEC-7)" || bad "authenticated"
[[ "$(session anon "select public.zella_number_order_cancel_approved('${U}1', '$O1', '$REASON')")" == *"permission denied"* ]] && ok "signed out callers can't run it" || bad "anon"
[ "$(cancel "${U}2" "$O1" "too short")" = REASON_LENGTH ] && ok "a reason under 10 characters is refused" || bad "short reason"
[ "$(cancel "${U}2" "$O1" "$(printf 'x%.0s' $(seq 301))")" = REASON_LENGTH ] && ok "a reason over 300 characters is refused" || bad "long reason"
[ "$(cancel "${U}2" ca000000-0000-0000-0000-0000000000ff)" = NOT_FOUND ] && ok "an unknown order is NOT_FOUND" || bad "unknown order"
[ "$(st "$O1")" = approved ] && [ "$(q "select count(*) from public.audit_logs where action = 'telephony.number_order_approved_cancelled'")" = 0 ] \
  && ok "nothing refused changed or was recorded" || bad "refusal side effects"

[ "$(cancel "${U}2" "$O1")" = cancelled ] && [ "$(st "$O1")" = cancelled ] && ok "the partner cancels an order the owner approved (D-80)" || bad "cancel"
[ "$(q "select count(*) from public.audit_logs where action = 'telephony.number_order_approved_cancelled' and entity_id = '$O1' and user_id = '${U}2' and business_id = '$A'
       and old_data ->> 'status' = 'approved' and old_data ->> 'decided_by' = '${U}1' and new_data ->> 'status' = 'cancelled' and new_data ->> 'reason' = '$REASON'")" = 1 ] \
  && ok "audited once, with the approval it undid and the reason" || bad "audit"
[ "$(srv "select public.zella_number_order_claim('${U}1', '$O1')")" = NOT_APPROVED ] && ok "the approver's claim afterwards is refused: nothing reaches a provider" || bad "claim after"
[ "$(cancel "${U}2" "$O1")" = NOT_APPROVED ] && ok "canceling again is refused" || bad "twice"
N=$(srv "select public.zella_number_order_request('${U}3', 'purchase', '+15125550801', '$A', null, 'Asked again', '$(key)') ->> 'id'")
[ "$(st "$N")" = requested ] && ok "the number is free for a new request" || bad "still open: $N"
O2=$(approved +15125550802 "${U}2")
[ "$(cancel "${U}1" "$O2")" = cancelled ] && ok "the owner cancels an order the partner approved" || bad "owner cancels"

# real overlapping runs (no fixed sleeps): one session holds its step open in a transaction; the other, run with a
# run-unique application name, is seen waiting on a lock in pg_locks (after pg_stat_clear_snapshot(), in this database)
# before the first commits. $1 the held step, $2 the waiting step; prints the waiting step's answer or error code.
APPN="zr169cc_$$_$RANDOM"
overlap() {
  local out d l n=0 waiting=0 hold bg; out=$(mktemp); d=$(mktemp -d); mkfifo "$d/in" "$d/out"
  "${P[@]}" < "$d/in" > "$d/out" 2>&1 & hold=$!
  exec 7> "$d/in" 8< "$d/out"   # the held session's input and output (fifos, beside the claim's coproc)
  printf '%s\n' "set client_min_messages = warning;" "set role service_role;" "begin;" "$1;" "select 'held';" >&7
  while read -r -t 30 l <&8; do [ "$l" = held ] && break; done
  PGAPPNAME=$APPN "${P[@]}" -c "set client_min_messages = warning" -c "set role service_role" -c "$2" > "$out" 2>&1 & bg=$!
  while [ $n -lt 3000 ]; do n=$((n + 1))
    [ "$("${P[@]}" -c "select pg_stat_clear_snapshot()" -c "select count(*) from pg_locks l join pg_stat_activity a on a.pid = l.pid
       where a.application_name = '$APPN' and a.datname = current_database() and not l.granted" | tail -1)" -ge 1 ] && { waiting=1; break; }
  done
  printf '%s\n' "commit;" >&7; exec 7>&- 8<&-; wait "$hold"; wait "$bg"
  [ "$waiting" = 1 ] && sed -E 's/^ERROR: +([A-Z_]+).*/\1/' "$out" | head -1; rm -rf "$out" "$d"; }
O4=$(approved +15125550804)
[ "$(overlap "select public.zella_number_order_cancel_approved('${U}2', '$O4', '$REASON')" "select public.zella_number_order_claim('${U}1', '$O4') ->> 'status'")" = NOT_APPROVED ] \
  && [ "$(st "$O4")" = cancelled ] && ok "a claim at the same moment as the cancel waits for it, then is refused (NOT_APPROVED): nothing placed" || bad "overlap cancel then claim: $(st "$O4")"
O5=$(approved +15125550805)
[ "$(overlap "select public.zella_number_order_claim('${U}1', '$O5')" "select public.zella_number_order_cancel_approved('${U}2', '$O5', '$REASON') ->> 'status'")" = ORDER_CLAIMED ] \
  && [ "$(st "$O5")" = placing ] && ok "a cancel at the same moment as a claim waits for it, then is refused (ORDER_CLAIMED)" || bad "overlap claim then cancel: $(st "$O5")"
srv "select public.zella_number_order_finish('${U}1', '$O5', 'failed', null, null, null, 'test only')" > /dev/null
# the partner loses their place while their cancel is in flight (CodeAnt on #602): the cancel takes the partner table and
# its actor's platform_admins row before it checks, so it waits for the change, then is refused (OWNER_REQUIRED) and
# the order stays approved
O6=$(approved +15125550806)
[ "$(overlap "reset role; update public.platform_admins set is_active = false where user_id = '${U}2'" "select public.zella_number_order_cancel_approved('${U}2', '$O6', '$REASON') ->> 'status'")" = OWNER_REQUIRED ] \
  && [ "$(st "$O6")" = approved ] && ok "a cancel by someone losing their role at that moment waits for the change, then is refused (OWNER_REQUIRED)" || bad "overlap role change then cancel: $(st "$O6")"
q "update public.platform_admins set is_active = true where user_id = '${U}2'" > /dev/null

O3=$(approved +15125550803); srv "select public.zella_number_order_claim('${U}1', '$O3')" > /dev/null
[ "$(cancel "${U}2" "$O3")" = ORDER_CLAIMED ] && [ "$(st "$O3")" = placing ] && ok "a claimed order (being placed) is refused" || bad "placing: $(st "$O3")"
n=10
for out in completed failed needs_check; do
  n=$((n + 1)); C=$(approved "+151255508$n"); srv "select public.zella_number_order_claim('${U}1', '$C')" > /dev/null
  srv "select public.zella_number_order_finish('${U}1', '$C', '$out', null, null, null, null)" > /dev/null
  [ "$(cancel "${U}2" "$C")" = ORDER_CLAIMED ] && [ "$(st "$C")" = "$out" ] && ok "a sent order ($out) is refused" || bad "$out: $(st "$C")"
done
[ "$(cancel "${U}2" "$N")" = NOT_APPROVED ] && ok "a requested order uses the ordinary cancel (NOT_APPROVED here)" || bad "requested"

ROWS=$(q "select count(*) || '/' || count(*) filter (where status = 'cancelled') from public.number_orders")
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fn)" = 0 ] && ok "rollback removes the function" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fn)" = 0 ] && ok "rollback runs twice" || bad "second rollback"
[ "$(q "select count(*) || '/' || count(*) filter (where status = 'cancelled') from public.number_orders")" = "$ROWS" ] \
  && [ "$(q "select count(*) from public.audit_logs where action = 'telephony.number_order_approved_cancelled'")" = 3 ] && ok "rollback keeps every order and audit row (3 cancels: the two above and the overlap's)" || bad "rollback rows"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)" = "$M1" ] && ok "applies again after the rollback" || bad "re-apply"
q "do \$\$ begin execute replace(pg_get_functiondef('public.$FN'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a changed function stops the migration" || bad "migration drift"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(fn)" = 1 ] && ok "a changed function stops the rollback, changing nothing" || bad "rollback drift"
finish
