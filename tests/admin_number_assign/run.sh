#!/usr/bin/env bash
# Assigning a number is a database rule, and nothing but an approved number move changes a number's business (#169
# rebuild R4, docs/admin/PR169_REBUILD_PLAN.md; ARC-2, NN-6, TEN-5, COM-11, DB-13), sql/zella_admin_number_assign.sql.
# Checks: before (a direct write moves a number silently; two adds at once both pass the plan limit); refuses repeatable
# read; applies, twice; the assign (wrong roles, signed in and signed out refused; bad number; unknown or cancelled
# business; a new number added active and audited on its business; an edit in its own business; another business's
# number refused as a number move, by id or by number; already assigned; the plan limit; an open release); the guard (a
# direct move refused; an approved number move after its hold still completes); the per-business lock (a second add
# waits for the first and then sees the limit); rollback exact and twice, keeping every row; drift refused.
# Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). Made up data only (SEC-4).
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; DB=${DB:-zr169_numberassign}
. "$REPO/tests/lib/aiphone_fixtures.sh" zella_number_moves
F="$REPO/sql/zella_admin_number_assign.sql"; RB="$REPO/sql/rollback/zella_admin_number_assign_rollback.sql"
SIG='zella_admin_number_assign(uuid,uuid,text,text,text,uuid,text)'
mine() { q "select (to_regprocedure('public.$SIG') is not null)::text || '/' || (select count(*) from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass and tgname in ('zella_number_move_guard', 'zella_number_capacity_lock'))"; }
fp() { q "select md5(string_agg(md5(pg_get_functiondef(p.oid)), ',' order by p.proname)) from pg_proc p where proname in ('zella_admin_number_assign', 'zella_number_move_guard_trg', 'zella_number_capacity_lock_trg')"; }
assign() { srv "select public.zella_admin_number_assign('$1', '$2', '$3', ${4:-null}, ${5:-null}, ${6:-null}, ${7:-"'The business asked'"})${8:-->> 'id'}"; }
MEM=${U}8
q "insert into auth.users (id, email, invited_at) values ('$MEM', 'member@aiphone.test', now());
   insert into public.business_members (business_id, user_id, role, status) values ('$A', '$MEM', 'owner', 'active')" > /dev/null
session() { "${P[@]}" -c "set role $1" -c "$2" 2>&1 | head -1; }

# the gap: a direct write moves a number to another business with nothing recorded
q "update public.business_phone_numbers set business_id = '$B' where id = '$NS'" > /dev/null && [ "$(q "select business_id from public.business_phone_numbers where id = '$NS'")" = "$B" ] \
  && ok "before: a direct write moves a number to another business silently" || bad "before"
q "update public.business_phone_numbers set business_id = '$S' where id = '$NS'" > /dev/null

[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(mine)" = "false/0" ] \
  && ok "refuses to run at repeatable read, changing nothing" || bad "isolation"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(mine)" = "true/2" ] && ok "applies (the function and two triggers)" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
M1=$(fp)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$M1" ] && [ "$(mine)" = "true/2" ] && ok "applies again (idempotent)" || bad "second apply"

# who may assign
[ "$(assign "${U}4" "$A" +15125550601)" = NOT_ALLOWED ] && ok "support (no telephony.manage) can't" || bad "support"
[ "$(assign "${U}5" "$A" +15125550601)" = NOT_ALLOWED ] && ok "a read only admin can't" || bad "read only"
[ "$(assign "$MEM" "$A" +15125550601)" = NOT_ALLOWED ] && ok "a business's own owner can't (no platform role)" || bad "member"
[[ "$(session authenticated "select public.zella_admin_number_assign('${U}3', '$A', '+15125550601', null, null, null, 'x')")" == *"permission denied"* ]] && ok "a signed in session can't run it (server only, SEC-7)" || bad "authenticated"
[[ "$(session anon "select public.zella_admin_number_assign('${U}3', '$A', '+15125550601', null, null, null, 'x')")" == *"permission denied"* ]] && ok "signed out callers can't run it" || bad "anon"
[ "$(assign "${U}3" "$A" 5550601)" = INVALID_NUMBER ] && ok "a number without its country code is refused" || bad "invalid"
[ "$(assign "${U}3" ca000000-0000-0000-0000-0000000000ff +15125550601)" = NOT_FOUND ] && ok "an unknown business is NOT_FOUND" || bad "unknown business"
[ "$(assign "${U}3" "$A" +15125550601 null null null "'$(printf 'x%.0s' $(seq 301))'")" = REASON_TOO_LONG ] && ok "a reason over 300 characters is refused" || bad "long reason"

N1=$(assign "${U}3" "$A" "+1 (512) 555-0601" "'vapi-new'" "'Front desk'")
[[ "$N1" =~ ^[0-9a-f-]{36}$ ]] && [ "$(q "select business_id || '/' || e164 || '/' || status || '/' || label from public.business_phone_numbers where id = '$N1'")" = "$A/+15125550601/active/Front desk" ] \
  && ok "a new number is added active to the business, written as +E.164" || bad "new: $N1"
[ "$(q "select count(*) from public.audit_logs where action = 'telephony.number_assigned' and entity_id = '$N1' and business_id = '$A' and user_id = '${U}3'
       and old_data is null and new_data ->> 'e164' = '+15125550601' and new_data ->> 'reason' = 'The business asked'")" = 1 ] && ok "audited once on that business, in the same transaction" || bad "audit new"
[ "$(assign "${U}3" "$A" +15125550601)" = ALREADY_ASSIGNED ] && ok "a number the business already has is ALREADY_ASSIGNED" || bad "already"
[ "$(assign "${U}3" "$B" +15125550601)" = NUMBER_MOVE_REQUIRED ] && ok "another business's number (by number) needs a number move" || bad "move by e164"
[ "$(assign "${U}3" "$B" +15125550601 null null "'$N1'")" = NUMBER_MOVE_REQUIRED ] && [ "$(q "select business_id from public.business_phone_numbers where id = '$N1'")" = "$A" ] \
  && ok "another business's number (by id) needs a number move, and stays where it is" || bad "move by id"
[ "$(assign "${U}3" "$A" +15125550601 "'vapi-new'" "'Main line'" "'$N1'")" = "$N1" ] && [ "$(q "select label from public.business_phone_numbers where id = '$N1'")" = "Main line" ] \
  && [ "$(q "select old_data ->> 'label' from public.audit_logs where action = 'telephony.number_assigned' and entity_id = '$N1' order by created_at desc, id desc limit 1")" = "Front desk" ] \
  && ok "an edit in its own business is saved and audited with the value before" || bad "edit"
[ "$(assign "${U}3" "$A" +15125550601 null null "'ca000000-0000-0000-0000-0000000001ff'")" = NOT_FOUND ] && ok "an unknown number id is NOT_FOUND" || bad "unknown number"
# an edit never changes a number's routing identity (owner decision for #263; CodeAnt on #607: changing e164 while a move
# is prepared or approved made it fail STALE): another number, or a different saved voice id, is refused, nothing changes
[ "$(assign "${U}3" "$A" +15125550699 "'vapi-new'" "'Main line'" "'$N1'")" = PHONE_ROUTING_ID_IMMUTABLE ] \
  && [ "$(q "select e164 from public.business_phone_numbers where id = '$N1'")" = "+15125550601" ] && ok "an edit can't change the number itself" || bad "e164 edit"
[ "$(assign "${U}3" "$A" +15125550601 "'vapi-other'" "'Main line'" "'$N1'")" = PHONE_ROUTING_ID_IMMUTABLE ] \
  && [ "$(q "select vapi_phone_number_id from public.business_phone_numbers where id = '$N1'")" = "vapi-new" ] && ok "an edit can't change a saved voice provider ID" || bad "vapi edit"
q "update public.businesses set cancelled_at = now() where id = '$C'" > /dev/null
[ "$(assign "${U}3" "$C" +15125550602)" = BUSINESS_CLOSED ] && ok "a cancelled business gets no number" || bad "closed"
q "update public.businesses set cancelled_at = null where id = '$C'" > /dev/null
REL=$(srv "select public.zella_number_order_request('${U}3', 'release', '+15125550603', null, null, 'Release test', '$(cat /proc/sys/kernel/random/uuid)') ->> 'id'")
[ "$(assign "${U}3" "$A" +15125550603)" = NUMBER_RELEASE_OPEN ] && ok "a number with an open release order is refused" || bad "release open"

# the guard: a direct write can't move a number any more
[[ "$(q "update public.business_phone_numbers set business_id = '$B' where id = '$NS'" 2>&1)" == *NUMBER_MOVE_REQUIRED* ]] && [ "$(q "select business_id from public.business_phone_numbers where id = '$NS'")" = "$S" ] \
  && ok "a direct write that moves a number is refused (NUMBER_MOVE_REQUIRED)" || bad "guard"
[[ "$(srv "update public.business_phone_numbers set business_id = '$B' where id = '$NS'")" == NUMBER_MOVE_REQUIRED ]] && ok "also with the server key" || bad "guard service"
q "update public.business_phone_numbers set label = 'Renamed' where id = '$NS'" > /dev/null && ok "other edits are unaffected" || bad "other edit"
# an approved number move still completes after its hold
MV=$(srv "select public.zella_number_move_prepare('${U}3', '$NS', '$B', 'Owner agreed on the phone', now() - interval '1 hour', 'Moving the line') ->> 'id'")
srv "select public.zella_number_move_decide('${U}1', '$MV', true, 'Checked consent')" > /dev/null
[ "$(srv "select public.zella_number_move_complete('${U}1', '$MV')")" = ON_HOLD ] && ok "during its hold, a number move can't complete" || bad "hold"
q "update public.number_moves set hold_until = now() - interval '1 minute' where id = '$MV'" > /dev/null
[ "$(srv "select public.zella_number_move_complete('${U}1', '$MV') ->> 'status'")" = completed ] && [ "$(q "select business_id || '/' || status from public.business_phone_numbers where id = '$NS'")" = "$B/paused" ] \
  && ok "an approved number move after its hold still moves the number (paused at the new business)" || bad "move completes"
[[ "$(q "update public.business_phone_numbers set business_id = '$S' where id = '$NS'" 2>&1)" == *NUMBER_MOVE_REQUIRED* ]] && ok "a completed move doesn't open the door for another direct move" || bad "after move"

# the per-business lock: A gets a plan with room for exactly one more active number; while one transaction adds it, a
# second add for A waits, then sees the first and is refused at the limit (CodeAnt on #607: the check, not only the wait)
q "with p as (insert into public.plans (name, slug, limits) values ('Test one more line', 'test-one-more-$$',
       jsonb_build_object('phone_numbers', (select count(*) + 1 from public.business_phone_numbers where business_id = '$A' and status = 'active'))) returning id)
   insert into public.subscriptions (business_id, plan_id, status, current_period_start, current_period_end)
   select '$A', id, 'active', now() - interval '1 day', now() + interval '29 days' from p" > /dev/null
"${P[@]}" -c "begin" -c "insert into public.business_phone_numbers (business_id, e164, status) values ('$A', '+15125550610', 'active')" -c "select pg_sleep(2)" -c "commit" > /dev/null 2>&1 &
sleep 0.7
t0=$(date +%s%N); SECOND=$(q "insert into public.business_phone_numbers (business_id, e164, status) values ('$A', '+15125550611', 'active')" 2>&1); t1=$(date +%s%N); wait
[ $(( (t1 - t0) / 1000000 )) -ge 900 ] && [[ "$SECOND" == *PHONE_NUMBER_LIMIT_REACHED* ]] \
  && [ "$(q "select count(*) from public.business_phone_numbers where business_id = '$A' and e164 in ('+15125550610', '+15125550611')")" = 1 ] \
  && ok "a second active number for the same business waits for the first, then is refused at the plan limit (one added)" || bad "lock: $(( (t1 - t0) / 1000000 )) ms, $SECOND"
t0=$(date +%s%N)
"${P[@]}" -c "begin" -c "insert into public.business_phone_numbers (business_id, e164, status) values ('$A', '+15125550612', 'active')" -c "select pg_sleep(2)" -c "commit" > /dev/null 2>&1 &
sleep 0.7; t0=$(date +%s%N); q "insert into public.business_phone_numbers (business_id, e164, status) values ('$C', '+15125550613', 'active')" > /dev/null 2>&1; t1=$(date +%s%N); wait
[ $(( (t1 - t0) / 1000000 )) -lt 900 ] && ok "another business never waits (the lock is per business)" || bad "lock other: $(( (t1 - t0) / 1000000 )) ms"

ROWS=$(q "select count(*) from public.business_phone_numbers"); AUD=$(q "select count(*) from public.audit_logs where action = 'telephony.number_assigned'")
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(mine)" = "false/0" ] && ok "rollback removes the function and both triggers" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(mine)" = "false/0" ] && ok "rollback runs twice" || bad "second rollback"
[ "$(q "select count(*) from public.business_phone_numbers")" = "$ROWS" ] && [ "$(q "select count(*) from public.audit_logs where action = 'telephony.number_assigned'")" = "$AUD" ] \
  && ok "rollback keeps every number and audit row" || bad "rollback rows"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$M1" ] && ok "applies again after the rollback" || bad "re-apply"
q "do \$\$ begin execute replace(pg_get_functiondef('public.$SIG'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a changed function stops the migration" || bad "migration drift"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(mine)" = "true/2" ] && ok "a changed function stops the rollback, changing nothing" || bad "rollback drift"
finish
