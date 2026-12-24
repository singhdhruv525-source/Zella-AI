#!/usr/bin/env bash
# Send again and Cancel for a staff invitation from the admin business page (#169 rebuild R8,
# docs/admin/PR169_REBUILD_PLAN.md item 7; D-113, D-115; TEN-3, TEN-7, SEC-7, SEC-18, DB-8, DB-13, NN-3),
# sql/zella_admin_staff_invite_manage.sql on top of sql/zella_admin_staff_invite.sql.
# Checks: before (no functions); needs the invite file; refuses repeatable read; applies, twice; who may (businesses.manage
# only; support, read only, a business's own owner, signed in and signed out refused); the invitation must belong to the
# business named (TEN-3, TEN-7); never an owner invitation (D-115); a reason; only an open one (pending, sent, failed,
# expired); Send again: reopened for 14 days with its error and reminders cleared, not within 10 minutes of an email that
# went out, never next to another open invitation for that email, the shared 20 an hour and 60 a day counters; Cancel:
# revoked, so its link stops working; each audited once with the status before (no email address); rollback exact and
# twice, keeping every row; drift refused.
# Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). Nothing is emailed. Made up data only.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; DB=${DB:-zr8_staffmanage}
. "$REPO/tests/lib/own_state.sh" zella_admin_staff_invite_manage zella_admin_staff_invite   # applied: production just before the invite file, which this suite applies too, then production now
. "$REPO/tests/lib/aiphone_fixtures.sh"
F="$REPO/sql/zella_admin_staff_invite_manage.sql"; RB="$REPO/sql/rollback/zella_admin_staff_invite_manage_rollback.sql"
SIG_R='zella_admin_staff_invite_resend(uuid,uuid,uuid,text,jsonb)'; SIG_C='zella_admin_staff_invite_cancel(uuid,uuid,uuid,text)'
fns() { q "select count(*) from pg_proc where proname in ('zella_admin_staff_invite_resend', 'zella_admin_staff_invite_cancel')"; }
md() { q "select md5(pg_get_functiondef('public.$1'::regprocedure))"; }
O=${U}a
q "insert into auth.users (id, email, invited_at) values ('$O','o@staffmanage.test',now());
   insert into public.business_members (business_id, user_id, role, status) values ('$A','$O','owner','active')" > /dev/null || { bad "fixtures"; finish; exit 1; }
REASON='The owner asked us on the phone'
mk() { # business email status role [invited_at] [app: made in the business app, no admin page audit row]
  q "with n as (insert into public.business_invitations (business_id, email, owner_name, invited_by, status, role, invited_at, expires_at, reminder_count, last_error)
       values ('$1', '$2', 'Test Person', '$O', '$3', '$4', ${5:-now() - interval '1 hour'}, now() + interval '3 days', 2, case when '$3' = 'failed' then 'smtp said no' end) returning id, business_id),
     a as (insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
       select business_id, '${U}3', 'staff_invited', 'business_invitation', id, '{\"role\": \"$4\", \"by\": \"platform_admin\"}'::jsonb from n where '${6:-}' <> 'app')
     select id from n" | head -1; }
resend() { srv "select public.zella_admin_staff_invite_resend('$1', '$2', '$3', '${4:-$REASON}') ->> 'status'"; }
cancel() { srv "select public.zella_admin_staff_invite_cancel('$1', '$2', '$3', '${4:-$REASON}') ->> 'status'"; }
st() { q "select status from public.business_invitations where id = '$1'"; }

if ! zown_now; then   # production now has the file: nothing is applied there
[ "$(fns)" = 0 ] && ok "before: an admin can't send a staff invitation again or cancel it" || bad "before"
q "alter function public.zella_payment_stop_note(uuid, text) rename to zr_note_hidden" > /dev/null   # production has it: hidden for this check
[[ "$("${P[@]}" -f "$F" 2>&1)" == *PAYMENT_STOP_MISSING* ]] && [ "$(fns)" = 0 ] && ok "refuses until the failed payment stop check (#671) exists, changing nothing (D-150)" || bad "payment stop gate"
q "alter function public.zr_note_hidden(uuid, text) rename to zella_payment_stop_note" > /dev/null
fi
"${P[@]}" -f "$REPO/tests/admin_staff_invite/payment_stop_stub.sql" > /dev/null || { bad "payment stop stand-in"; finish; exit 1; }
if ! zown_now; then   # production now has the file: nothing is applied there
[[ "$("${P[@]}" -f "$F" 2>&1)" == *"VERSION_MISMATCH: apply sql/zella_admin_staff_invite.sql first"* ]] && [ "$(fns)" = 0 ] && ok "needs sql/zella_admin_staff_invite.sql first" || bad "dependency"
"${P[@]}" -f "$REPO/sql/zella_admin_staff_invite.sql" > /dev/null 2>&1 || { bad "invite file"; finish; exit 1; }
# Send again holds the subscription through the invite file's helper (CodeAnt on #705): needed, and it keeps that
# file's rollback from running while Send again is here
q "alter function public.zella_admin_staff_invite_hold_subscription(uuid) rename to zr_hold_hidden" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *"VERSION_MISMATCH: apply sql/zella_admin_staff_invite.sql first"* ]] && [ "$(fns)" = 0 ] && ok "needs the invite file's subscription hold first" || bad "hold dependency"
q "alter function public.zr_hold_hidden(uuid) rename to zella_admin_staff_invite_hold_subscription" > /dev/null
GK=$(q "select value from public.platform_settings where key = 'auth_invite_emails_live'"); q "delete from public.platform_settings where key = 'auth_invite_emails_live'" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *"VERSION_MISMATCH: apply sql/zella_invite_email_gate.sql first"* ]] && [ "$(fns)" = 0 ] && ok "needs the invitation emails switch first (Send again checks it, D-187)" || bad "gate dependency"
q "insert into public.platform_settings (key, value) values ('auth_invite_emails_live', '$GK'::jsonb)" > /dev/null
fi
emails() { q "update public.platform_settings set value = '$1'::jsonb where key = 'auth_invite_emails_live'" > /dev/null; }
emails true
if ! zown_now; then   # production now has the file: nothing is applied there
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fns)" = 0 ] \
  && ok "refuses to run at repeatable read, changing nothing" || bad "isolation"
# the business app's Send again must count hour then day, as this file does (#722, sql/zella_resend_lock_order.sql):
# the file refuses until it does, so the two can never run with opposite counter orders (CodeAnt on #705)
q "alter function public.zella_staff_invite_resend(uuid, uuid, jsonb) rename to zr_resend_hidden" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *"RESEND_ORDER_MISSING"* ]] && [ "$(fns)" = 0 ] && ok "refuses without the business app's Send again that counts hour then day (#722), changing nothing" || bad "order dependency: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
q "alter function public.zr_resend_hidden(uuid, uuid, jsonb) rename to zella_staff_invite_resend" > /dev/null
# a leftover 4 argument zella_admin_staff_invite_resend (an earlier draft) would be a second callable overload: the
# file refuses it, changing nothing (tenant isolation review on #705)
q "create function public.zella_admin_staff_invite_resend(p_actor uuid, p_business uuid, p_invitation uuid, p_reason text) returns jsonb language sql as \$\$ select null::jsonb \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *"OLD_RESEND_SIGNATURE"* ]] && [ "$(fns)" = 1 ] && ok "refuses while a 4 argument Send again function exists, changing nothing" || bad "old signature: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
q "drop function public.zella_admin_staff_invite_resend(uuid, uuid, uuid, text)" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fns)" = 2 ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
M1=$(md "$SIG_R"); M2=$(md "$SIG_C")
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md "$SIG_R")/$(md "$SIG_C")" = "$M1/$M2" ] && ok "applies again with no change" || bad "second apply"
fi

SENT=$(mk "$A" sent@staffmanage.test sent staff)
# who may
for a in "${U}4" "${U}5" "$O"; do
  [ "$(resend "$a" "$A" "$SENT")/$(cancel "$a" "$A" "$SENT")" = "NOT_ALLOWED/NOT_ALLOWED" ] || bad "who may: $a"
done
[ "$(st "$SENT")" = sent ] && ok "support, a read only admin and the business's own owner can't use the admin path" || bad "who may changed"
for r in authenticated anon; do
  [[ "$("${P[@]}" -c "set role $r" -c "select public.zella_admin_staff_invite_cancel('${U}3', '$A', '$SENT', '$REASON')" 2>&1)" == *"permission denied"* ]] \
    && [[ "$("${P[@]}" -c "set role $r" -c "select public.zella_admin_staff_invite_resend('${U}3', '$A', '$SENT', '$REASON')" 2>&1)" == *"permission denied"* ]] \
    && ok "$r callers can't run either function (server only, SEC-7)" || bad "$r"
done
[ "$(resend "${U}3" "$B" "$SENT")/$(cancel "${U}3" "$B" "$SENT")" = "NOT_FOUND/NOT_FOUND" ] && [ "$(st "$SENT")" = sent ] \
  && ok "another business's invitation is NOT_FOUND and unchanged (TEN-3, TEN-7)" || bad "cross business"
[ "$(resend "${U}3" "$A" ca000000-0000-0000-0000-0000000009ff)" = NOT_FOUND ] && ok "an unknown invitation is NOT_FOUND" || bad "unknown"
OWN=$(mk "$A" owner.a@staffmanage.test pending owner)
[ "$(resend "${U}3" "$A" "$OWN")/$(cancel "${U}3" "$A" "$OWN")" = "OWNER_NOT_HERE/OWNER_NOT_HERE" ] && [ "$(st "$OWN")" = pending ] \
  && ok "the owner's invitation isn't changed here (it has its own Resend and Cancel, D-115)" || bad "owner"
# D-173: an Admin invitation the business app made is never sent again from the admin path; nothing changes (CodeAnt on #705)
ADM=$(mk "$A" admin.inv@staffmanage.test failed admin "now() - interval '1 hour'" app)
ADMB=$(q "select status || '/' || reminder_count || '/' || coalesce(last_error, '-') || '/' || expires_at || '/' || updated_at from public.business_invitations where id = '$ADM'")
[ "$(resend "${U}3" "$A" "$ADM")/$(q "select status || '/' || reminder_count || '/' || coalesce(last_error, '-') || '/' || expires_at || '/' || updated_at from public.business_invitations where id = '$ADM'")/$(q "select count(*) from public.audit_logs where entity_id = '$ADM'")" = "ADMIN_OWNER_ONLY/$ADMB/0" ] \
  && ok "an Admin invitation isn't sent again from the admin path: refused, the row and the audit log unchanged (D-173)" || bad "admin resend: $(resend "${U}3" "$A" "$ADM")"
[ "$(resend "${U}3" "$A" "$SENT" short)/$(cancel "${U}3" "$A" "$SENT" short)" = "REASON_REQUIRED/REASON_REQUIRED" ] && ok "a reason of 10 to 300 characters is needed" || bad "reason"

# D-187: while invitation emails are off, Send again changes nothing: no row change, no audit row, no limit counted
# (CodeAnt on #705, P2)
emails false
OFFF=$(mk "$A" off.failed@staffmanage.test failed staff "now() - interval '1 hour'"); OFFS=$(mk "$A" off.sent@staffmanage.test sent viewer)
ROW() { q "select status || '/' || reminder_count || '/' || coalesce(last_error, '-') || '/' || invited_at || '/' || expires_at || '/' || updated_at from public.business_invitations where id = '$1'"; }
BF=$(ROW "$OFFF"); BS=$(ROW "$OFFS"); BA=$(q "select count(*) from public.audit_logs where entity_id in ('$OFFF', '$OFFS')"); BL=$(q "select coalesce(sum(hits), 0) from public.rate_limits where key like 'invite:business:$A:%'")
[ "$(resend "${U}3" "$A" "$OFFF")/$(resend "${U}3" "$A" "$OFFS")" = "INVITE_EMAILS_OFF/INVITE_EMAILS_OFF" ] \
  && [ "$(ROW "$OFFF")/$(ROW "$OFFS")" = "$BF/$BS" ] && [ "$(q "select count(*) from public.audit_logs where entity_id in ('$OFFF', '$OFFS')")" = "$BA" ] \
  && [ "$(q "select coalesce(sum(hits), 0) from public.rate_limits where key like 'invite:business:$A:%'")" = "$BL" ] \
  && ok "emails off: Send again is refused (INVITE_EMAILS_OFF) and changes nothing: the row, the audit log and the limits stay (D-187)" || bad "emails off: $(resend "${U}3" "$A" "$OFFF")"
[ "$(cancel "${U}3" "$A" "$OFFS")" = revoked ] && ok "emails off: an invitation can still be cancelled" || bad "cancel while off"
emails true

# D-150: Send again on a business paused for payment is refused and changes nothing; Cancel still works (it frees a seat)
q "insert into public.subscriptions (business_id, status, current_period_start, current_period_end) values ('$B', 'paused_nonpayment', now() - interval '1 day', now() + interval '29 days');
   insert into public.platform_settings (key, value) values ('payment_stop_live', 'true'::jsonb) on conflict (key) do update set value = 'true'::jsonb" > /dev/null
PB=$(mk "$B" paused.b@staffmanage.test failed staff); PB2=$(mk "$B" paused.b2@staffmanage.test sent viewer)
BEF=$(ROW "$PB"); BAU=$(q "select count(*) from public.audit_logs where entity_id = '$PB'")
[ "$(resend "${U}3" "$B" "$PB")/$(ROW "$PB")/$(q "select count(*) from public.audit_logs where entity_id = '$PB'")/$(q "select count(*) from public.rate_limits where key like 'invite:business:$B:%'")" = "PAUSED_FOR_PAYMENT/$BEF/$BAU/0" ] \
  && ok "Send again on a business paused for payment is refused and changes nothing (D-150)" || bad "paused resend: $(resend "${U}3" "$B" "$PB")"
[ "$(cancel "${U}3" "$B" "$PB2")" = revoked ] && ok "a paused business's invitation can still be cancelled" || bad "paused cancel"
q "update public.platform_settings set value = 'false'::jsonb where key = 'payment_stop_live'; delete from public.subscriptions where business_id = '$B'" > /dev/null
# a payment stop answer that can't be read refuses Send again (fails closed); nothing changes (CodeAnt on #705)
PU=$(mk "$A" unknown.stop@staffmanage.test failed staff); PUB=$(ROW "$PU")
q "create or replace function public.zella_payment_stop_note(p_business uuid, p_area text) returns jsonb language sql as \$\$ select '{\"enforced\": null}'::jsonb \$\$" > /dev/null
[ "$(resend "${U}3" "$A" "$PU")/$(ROW "$PU")" = "PAYMENT_STOP_UNKNOWN/$PUB" ] && ok "a payment stop answer that can't be read refuses Send again; nothing changes" || bad "unreadable stop resend: $(resend "${U}3" "$A" "$PU")"
"${P[@]}" -f "$REPO/tests/admin_staff_invite/payment_stop_stub.sql" > /dev/null

# Send again
JUST=$(mk "$A" just@staffmanage.test sent viewer "now() - interval '2 minutes'")
[ "$(resend "${U}3" "$A" "$JUST")" = RESEND_TOO_SOON ] && [ "$(st "$JUST")" = sent ] && ok "not within 10 minutes of an email that went out (RESEND_TOO_SOON)" || bad "too soon"
FAILED=$(mk "$A" failed@staffmanage.test failed staff "now() - interval '1 minute'")
[ "$(resend "${U}3" "$A" "$FAILED")" = pending ] && [ "$(q "select status || '/' || reminder_count || '/' || coalesce(last_error, 'none') || '/' || (expires_at > now() + interval '13 days')
     from public.business_invitations where id = '$FAILED'")" = "pending/0/none/true" ] \
  && ok "a failed one is reopened at once: pending, error and reminders cleared, 14 days again" || bad "resend failed"
[ "$(q "select count(*) from public.audit_logs where action = 'staff_invitation.resend_requested' and entity_id = '$FAILED' and business_id = '$A' and user_id = '${U}3'
        and old_data ->> 'status' = 'failed' and new_data ->> 'status' = 'pending' and new_data ->> 'reason_given' = 'true' and not (new_data ? 'reason')
        and (select count(*) from public.staff_invitation_admin_reasons r where r.audit_log_id = audit_logs.id and r.reason = '$REASON' and r.action = 'staff_invitation.resend_requested') = 1 and new_data ->> 'by' = 'platform_admin'
        and new_data::text not ilike '%staffmanage.test%'")" = 1 ] && ok "audited once with the status before, the reason, no email address (DB-13)" || bad "resend audit"
EXPD=$(mk "$A" twice@staffmanage.test expired staff); mk "$A" twice@staffmanage.test pending manager > /dev/null
[ "$(resend "${U}3" "$A" "$EXPD")" = ALREADY_INVITED ] && [ "$(st "$EXPD")" = expired ] && ok "never reopened next to another open invitation for that email (ALREADY_INVITED)" || bad "already invited"
W=$(q "select to_timestamp(floor(extract(epoch from now()) / 3600) * 3600)")
q "insert into public.rate_limits (key, window_start, hits) values ('invite:business:$A:h', '$W', 20) on conflict (key, window_start) do update set hits = 20" > /dev/null
[ "$(resend "${U}3" "$A" "$SENT")" = TOO_MANY_INVITES ] && [ "$(st "$SENT")" = sent ] && ok "the business's shared 20 an hour counter refuses, changing nothing" || bad "hour limit"
q "delete from public.rate_limits where key like 'invite:business:$A:%'" > /dev/null
[ "$(resend "${U}3" "$A" "$SENT")" = pending ] && ok "a sent one over 10 minutes old is sent again" || bad "resend sent"

# the plan's seats: reopening a failed or expired invitation takes a seat again, so it is checked like a new one
# (zella_team_capacity_trg checks inserts only); an open one already holds its seat
CM=${U}c
q "insert into auth.users (id, email, invited_at) values ('$CM','cm@staffmanage.test',now());
   insert into public.business_members (business_id, user_id, role, status) values ('$C','$CM','owner','active')" > /dev/null
CSENT=$(mk "$C" seat.sent@staffmanage.test sent staff); CEXP=$(mk "$C" seat.expired@staffmanage.test expired staff); CFAIL=$(mk "$C" seat.failed@staffmanage.test failed viewer)
PL=$(q "insert into public.plans (name, slug, limits) values ('Seats test', 'seats-test-r8m', '{\"team_members\": 2}') returning id" | head -1)
q "insert into public.subscriptions (business_id, plan_id, status, current_period_start, current_period_end) values ('$C', '$PL', 'active', now() - interval '1 day', now() + interval '29 days')" > /dev/null
[ "$(resend "${U}3" "$C" "$CEXP")/$(resend "${U}3" "$C" "$CFAIL")/$(st "$CEXP")/$(st "$CFAIL")" = "TEAM_LIMIT_REACHED/TEAM_LIMIT_REACHED/expired/failed" ] \
  && ok "every seat taken: an expired or failed invitation isn't reopened past the plan's seats, nothing changes" || bad "seats: $(resend "${U}3" "$C" "$CEXP")/$(st "$CEXP")"
[ "$(resend "${U}3" "$C" "$CSENT")" = pending ] && ok "every seat taken: an open invitation, which already holds its seat, is sent again" || bad "seat held"
q "update public.business_invitations set status = 'revoked' where id = '$CSENT'" > /dev/null
# two reopenings at the same moment can't both take the last seat: with a seat free, Send again holds the business row
# before taking it (CodeAnt on #705). While another transaction holds that row, Send again waits (here, until its lock
# timeout) and changes nothing
"${P[@]}" -c "begin" -c "select 1 from public.businesses where id = '$C' for update" -c "select pg_sleep(4)" -c "commit" > /dev/null 2>&1 &
HOLDER=$!; sleep 1
[[ "$("${P[@]}" -c "set lock_timeout = '1s'" -c "set role service_role" -c "select public.zella_admin_staff_invite_resend('${U}3', '$C', '$CEXP', '$REASON')" 2>&1)" == *"lock timeout"* ]] \
  && ok "Send again takes the business row lock before the seat check, so parallel reopenings run one at a time" || bad "seat lock"
wait "$HOLDER"
[ "$(resend "${U}3" "$C" "$CEXP")" = pending ] && ok "a seat freed: the expired invitation is reopened" || bad "seat freed"

# every invitation writer takes the business's seats one at a time, the business app's included (CodeAnt on #705): while
# Send again reopens an expired invitation (and holds the business row), a business app invitation for the last seat
# waits, then sees that seat taken
SM=${U}d
q "insert into auth.users (id, email, invited_at) values ('$SM','sm@staffmanage.test',now());
   insert into public.business_members (business_id, user_id, role, status) values ('$S','$SM','owner','active')" > /dev/null
SEXP=$(mk "$S" race.expired@staffmanage.test expired staff)
PLR=$(q "insert into public.plans (name, slug, limits) values ('Seats race', 'seats-race-r8m', '{\"team_members\": 2}') returning id" | head -1)
q "insert into public.subscriptions (business_id, plan_id, status, current_period_start, current_period_end) values ('$S', '$PLR', 'active', now() - interval '1 day', now() + interval '29 days')" > /dev/null
"${P[@]}" -c "begin" -c "set local role service_role" -c "select public.zella_admin_staff_invite_resend('${U}3', '$S', '$SEXP', '$REASON')" -c "select pg_sleep(3)" -c "commit" > /dev/null 2>&1 &
HOLDER=$!; sleep 1
RACE=$("${P[@]}" -c "insert into public.business_invitations (business_id, email, owner_name, invited_by, status, role, expires_at) values ('$S', 'race.app@staffmanage.test', 'Race', '$SM', 'pending', 'staff', now() + interval '14 days')" 2>&1)
wait "$HOLDER"
[[ "$RACE" == *TEAM_LIMIT_REACHED* ]] && [ "$(st "$SEXP")/$(q "select count(*) from public.business_invitations where business_id = '$S' and email = 'race.app@staffmanage.test'")" = "pending/0" ] \
  && ok "a business app invitation racing Send again for the last seat waits and is refused: the plan's seats hold" || bad "seat race: $RACE / $(st "$SEXP")"

# the payment stop switch turned on, and the business stopped, by a transaction holding the switch's own lock (as the
# switch change takes it): a check made meanwhile must wait for it and see the stop (CodeAnt P1 on #705)
stop_race() {   # business, then the call to make while it is held
  local prior; prior=$(q "select status from public.subscriptions where business_id = '$1'")
  # the business is behind on payment already (a dry run while the switch is off); only the switch changes under its lock
  q "do \$\$ begin if exists (select 1 from public.subscriptions where business_id = '$1') then update public.subscriptions set status = 'past_due' where business_id = '$1';
       else insert into public.subscriptions (business_id, status, current_period_start, current_period_end) values ('$1', 'past_due', now() - interval '1 day', now() + interval '29 days'); end if; end \$\$" > /dev/null
  "${P[@]}" -c "begin" -c "select pg_advisory_xact_lock(hashtextextended('zella_live_switch:payment_stop_live:', 0))" \
    -c "insert into public.platform_settings (key, value) values ('payment_stop_live', 'true'::jsonb) on conflict (key) do update set value = 'true'::jsonb" \
    -c "select pg_sleep(3)" -c "commit" > /dev/null 2>&1 &
  local holder=$!; sleep 1
  RACE=$(eval "$2")
  wait "$holder"
  q "update public.platform_settings set value = 'false'::jsonb where key = 'payment_stop_live'" > /dev/null
  if [ -z "$prior" ]; then q "delete from public.subscriptions where business_id = '$1'" > /dev/null
  else q "update public.subscriptions set status = '$prior' where business_id = '$1'" > /dev/null; fi
}
SRI=$(mk "$A" race.stop@staffmanage.test expired staff)
stop_race "$A" "srv \"select public.zella_admin_staff_invite_resend('${U}3', '$A', '$SRI', '$REASON')\""
[ "$RACE/$(st "$SRI")" = "PAUSED_FOR_PAYMENT/expired" ] && ok "Send again with the payment stop switched on meanwhile waits and reopens nothing" || bad "resend stop race: $RACE / $(st "$SRI")"
. "$REPO/tests/admin_staff_invite/sub_race.sh"
sub_races "$A" "Send again" "srv \"select public.zella_admin_staff_invite_resend('${U}3', '$A', '$SRI', '$REASON')\"" "st $SRI"

LOI=$(mk "$A" lockorder@staffmanage.test failed staff)
BIZ=$A; WHAT="Send again"; CALL="select public.zella_admin_staff_invite_resend('${U}3', '$A', '$LOI', '$REASON')"
# lock order (CodeAnt on #705): the business app counts the shared invitation counters first and then the seat check
# holds the business row, so the admin path does the same: while it waits for a counter another request holds, it
# doesn't hold the business row (no deadlock between the two paths)
"${P[@]}" -c "begin" -c "select public.zella_rate_limit('invite:business:$BIZ:h', 20, 3600)" -c "select pg_sleep(4)" -c "commit" > /dev/null 2>&1 &
CNT=$!; sleep 1
"${P[@]}" -c "set role service_role" -c "$CALL" > /dev/null 2>&1 &
ADM=$!; sleep 1
[[ "$("${P[@]}" -c "select 1 from public.businesses where id = '$BIZ' for update nowait" 2>&1)" != *"could not obtain lock"* ]] \
  && ok "$WHAT waits for a held counter without holding the business row (the business app's lock order)" || bad "lock order: $WHAT holds the business row while waiting for a counter"
wait "$CNT" "$ADM"
[ "$(st "$LOI")" = pending ] && ok "Send again then finishes once the counter is free" || bad "lock order resend: $(st "$LOI")"

# a business cancelled while Send again waits for its lock: checked again under the lock, so nothing is reopened
# (tenant isolation review on #705; the same recheck as the admin invite)
CXL=$(mk "$B" cancel.race@staffmanage.test failed staff)
"${P[@]}" -c "begin" -c "update public.businesses set cancelled_at = now() where id = '$B'" -c "select pg_sleep(3)" -c "commit" > /dev/null 2>&1 &
HOLDER=$!; sleep 1
CR=$(resend "${U}3" "$B" "$CXL"); wait "$HOLDER"
[ "$CR/$(st "$CXL")" = "BUSINESS_CLOSED/failed" ] && ok "a business cancelled while Send again waits is refused under the lock; nothing reopened" || bad "cancel race: $CR/$(st "$CXL")"
q "update public.businesses set cancelled_at = null where id = '$B'" > /dev/null

# lock order with the business app's Send again (zella_staff_invite_resend: the invitation, then the counters; CodeAnt on
# #705): while another request holds the invitation, the admin Send again waits for it before taking any counter, so a
# third request can still count
INV2=$(mk "$A" lockorder2@staffmanage.test failed staff)
"${P[@]}" -c "begin" -c "select 1 from public.business_invitations where id = '$INV2' for update" -c "select pg_sleep(4)" -c "commit" > /dev/null 2>&1 &
H1=$!; sleep 1
"${P[@]}" -c "set role service_role" -c "select public.zella_admin_staff_invite_resend('${U}3', '$A', '$INV2', '$REASON')" > /dev/null 2>&1 &
H2=$!; sleep 1
[[ "$("${P[@]}" -c "set lock_timeout = '1s'" -c "select public.zella_rate_limit_day('invite:business:$A:d', 1000, '$A')" 2>&1)" != *"lock timeout"* ]] \
  && ok "Send again takes the invitation before any counter, the business app's order, so the two can't deadlock" || bad "resend lock order: it holds a counter while waiting for the invitation"
wait "$H1" "$H2"
[ "$(st "$INV2")" = pending ] && ok "Send again then finishes once the invitation is free" || bad "resend after wait: $(st "$INV2")"

# the counters in one order for every invitation writer, hour then day (zella_invite_staff, and zella_staff_invite_resend
# after #722): while another request holds the hour counter, Send again waits for it without holding the day counter
INV3=$(mk "$A" lockorder3@staffmanage.test failed staff)
"${P[@]}" -c "begin" -c "select public.zella_rate_limit('invite:business:$A:h', 1000, 3600)" -c "select pg_sleep(4)" -c "commit" > /dev/null 2>&1 &
H1=$!; sleep 1
"${P[@]}" -c "set role service_role" -c "select public.zella_admin_staff_invite_resend('${U}3', '$A', '$INV3', '$REASON')" > /dev/null 2>&1 &
H2=$!; sleep 1
[[ "$("${P[@]}" -c "set lock_timeout = '1s'" -c "select public.zella_rate_limit_day('invite:business:$A:d', 1000, '$A')" 2>&1)" != *"lock timeout"* ]] \
  && ok "Send again counts the hour before the day, as every invitation writer does, so none can deadlock on the counters" || bad "counter order: Send again holds the day counter while waiting for the hour"
wait "$H1" "$H2"
[ "$(st "$INV3")" = pending ] && ok "Send again then finishes once the hour counter is free" || bad "after counter wait: $(st "$INV3")"

# Send again only for an invitation made on the admin page (its staff_invited audit row by platform_admin): one the
# business app made is refused before any change, limit or audit row (CodeAnt on #705)
APPI=$(mk "$A" app.made@staffmanage.test failed staff "now() - interval '1 hour'" app); APPB=$(ROW "$APPI")
[ "$(resend "${U}3" "$A" "$APPI")/$(ROW "$APPI")/$(q "select count(*) from public.audit_logs where entity_id = '$APPI'")" = "NOT_ADMIN_INVITATION/$APPB/0" ] \
  && ok "a business app invitation isn't sent again from the admin path; nothing changes" || bad "app made resend: $(resend "${U}3" "$A" "$APPI")"

# D-199 and D-187 on the admin path: Send again is the server step right before the email, so it counts the email
# limits staff-invite hands it too; one that is reached refuses, and nothing changes or is counted (all or nothing)
EL=$(mk "$A" email.limit@staffmanage.test failed staff); ELB=$(ROW "$EL")
q "select public.zella_rate_limit('invite-email:invitation:$EL:60', 1, 60)" > /dev/null
HB=$(q "select coalesce(sum(hits), 0) from public.rate_limits where key like 'invite:business:$A:%'")
[ "$(srv "select public.zella_admin_staff_invite_resend('${U}3', '$A', '$EL', '$REASON', '[[\"invite-email:invitation:$EL:60\", 1, 60]]'::jsonb) ->> 'status'")/$(ROW "$EL")/$(q "select coalesce(sum(hits), 0) from public.rate_limits where key like 'invite:business:$A:%'")" = "TOO_MANY_EMAILS/$ELB/$HB" ] \
  && ok "an email limit reached in the step refuses Send again: the invitation and the invitation counters unchanged" || bad "email limit step: $(srv "select public.zella_admin_staff_invite_resend('${U}3', '$A', '$EL', '$REASON', '[[\"invite-email:invitation:$EL:60\", 1, 60]]'::jsonb) ->> 'status'")"

# against the business app's own Send again as #722 leaves it (sql/zella_resend_lock_order.sql): while another request
# holds the hour counter, both Send agains wait for it and neither holds the day counter, so the two can't deadlock.
AI=$(mk "$A" order.admin@staffmanage.test failed staff); BI=$(mk "$A" order.app@staffmanage.test failed staff "now() - interval '1 hour'" app)
"${P[@]}" -c "begin" -c "select public.zella_rate_limit('invite:business:$A:h', 1000, 3600)" -c "select pg_sleep(4)" -c "commit" > /dev/null 2>&1 &
H0=$!; sleep 1
"${P[@]}" -c "set role service_role" -c "select public.zella_staff_invite_resend('$BI', '$O', '[]'::jsonb)" > /dev/null 2>&1 &
H1=$!
"${P[@]}" -c "set role service_role" -c "select public.zella_admin_staff_invite_resend('${U}3', '$A', '$AI', '$REASON')" > /dev/null 2>&1 &
H2=$!; sleep 1
[[ "$("${P[@]}" -c "set lock_timeout = '1s'" -c "select public.zella_rate_limit_day('invite:business:$A:d', 1000, '$A')" 2>&1)" != *"lock timeout"* ]] \
  && ok "with #722, the business app's Send again and the admin one both take the hour before the day (no deadlock)" || bad "cross path order: a Send again holds the day counter while waiting for the hour"
wait "$H0" "$H1" "$H2"
[ "$(st "$AI")/$(st "$BI")" = "pending/pending" ] && ok "both Send agains then finish" || bad "cross path finish: $(st "$AI")/$(st "$BI")"

# D-150 once more after the locks (CodeAnt on #705): a payment stop that begins while Send again waits for the business row
# is honored under the lock; nothing is saved or counted
q "insert into public.subscriptions (business_id, status, current_period_start, current_period_end) values ('$B', 'active', now() - interval '1 day', now() + interval '29 days')" > /dev/null
# the invitation is made first: its insert waits for the business row too (the seat check)
PW=$(mk "$B" paused.wait@staffmanage.test failed staff); PWB=$(ROW "$PW"); HB=$(q "select coalesce(sum(hits), 0) from public.rate_limits where key like 'invite:business:$B:%'")
"${P[@]}" -c "begin" -c "select 1 from public.businesses where id = '$B' for update" \
  -c "update public.subscriptions set status = 'past_due' where business_id = '$B'" \
  -c "insert into public.platform_settings (key, value) values ('payment_stop_live', 'true'::jsonb) on conflict (key) do update set value = 'true'::jsonb" \
  -c "select pg_sleep(3)" -c "commit" > /dev/null 2>&1 &
HOLDER=$!; sleep 1
PR=$(resend "${U}3" "$B" "$PW"); wait "$HOLDER"
[ "$PR/$(ROW "$PW")/$(q "select coalesce(sum(hits), 0) from public.rate_limits where key like 'invite:business:$B:%'")" = "PAUSED_FOR_PAYMENT/$PWB/$HB" ] \
  && ok "a payment stop that begins while Send again waits is refused under the lock: nothing reopened or counted" || bad "stop during wait: $PR/$(ROW "$PW")"
q "update public.platform_settings set value = 'false'::jsonb where key = 'payment_stop_live'; delete from public.subscriptions where business_id = '$B'" > /dev/null

# lock order with the business app's Send again for the switch lock too (CodeAnt on #705): the invitation first, then
# the switch's shared lock. While another request holds the invitation, Send again waits for it without holding the
# switch lock, so turning the switch off isn't blocked by it
INV4=$(mk "$A" switchorder@staffmanage.test failed staff)
"${P[@]}" -c "begin" -c "select 1 from public.business_invitations where id = '$INV4' for update" -c "select pg_sleep(4)" -c "commit" > /dev/null 2>&1 &
H1=$!; sleep 1
"${P[@]}" -c "set role service_role" -c "select public.zella_admin_staff_invite_resend('${U}3', '$A', '$INV4', '$REASON')" > /dev/null 2>&1 &
H2=$!; sleep 1
[[ "$("${P[@]}" -c "set lock_timeout = '1s'" -c "begin" -c "select pg_advisory_xact_lock(hashtextextended('zella_live_switch:auth_invite_emails_live:', 0))" -c "commit" 2>&1)" != *"lock timeout"* ]] \
  && ok "Send again takes the invitation before the switch's lock, the business app's order (no deadlock with a switch change)" || bad "switch lock order: Send again holds the switch lock while waiting for the invitation"
wait "$H1" "$H2"
[ "$(st "$INV4")" = pending ] && ok "Send again then finishes once the invitation is free" || bad "switch order finish: $(st "$INV4")"

# Cancel
[ "$(cancel "${U}3" "$A" "$SENT")" = revoked ] && [ "$(st "$SENT")" = revoked ] && ok "cancel: revoked, so its link stops working" || bad "cancel"
[ "$(q "select count(*) from public.audit_logs where action = 'invitation_revoked' and entity_id = '$SENT' and business_id = '$A' and user_id = '${U}3'
        and old_data ->> 'status' = 'pending' and new_data ->> 'reason_given' = 'true' and not (new_data ? 'reason')
        and (select count(*) from public.staff_invitation_admin_reasons r where r.audit_log_id = audit_logs.id and r.reason = '$REASON' and r.action = 'invitation_revoked') = 1 and new_data ->> 'by' = 'platform_admin' and new_data::text not ilike '%staffmanage.test%'")" = 1 ] \
  && ok "cancel: audited once with the status before and the reason, no email address" || bad "cancel audit"
[ "$(cancel "${U}3" "$A" "$SENT")/$(resend "${U}3" "$A" "$SENT")" = "CLOSED/CLOSED" ] && ok "a cancelled invitation is CLOSED for both" || bad "closed"
ACC=$(mk "$A" accepted@staffmanage.test accepted staff)
[ "$(cancel "${U}3" "$A" "$ACC")" = CLOSED ] && [ "$(st "$ACC")" = accepted ] && ok "an accepted invitation can't be cancelled here (remove the member instead)" || bad "accepted"
[ "$(cancel "${U}3" "$A" "$EXPD")" = revoked ] && ok "an expired one can be cancelled" || bad "cancel expired"
q "update public.businesses set cancelled_at = now() where id = '$A'" > /dev/null
[ "$(resend "${U}3" "$A" "$FAILED")" = BUSINESS_CLOSED ] && ok "a closed business's invitations aren't sent again" || bad "business closed"
[ "$(cancel "${U}3" "$A" "$FAILED")" = BUSINESS_CLOSED ] && [ "$(st "$FAILED")" = pending ] && ok "a closed business's invitations aren't changed by cancel either (BUSINESS_CLOSED, as documented)" || bad "cancel business closed: $(cancel "${U}3" "$A" "$FAILED")"
q "update public.businesses set cancelled_at = null where id = '$A'" > /dev/null

if ! zown_now; then   # production now has the file: nothing is applied there
ROWS=$(q "select count(*) || '/' || string_agg(status, ',' order by id) from public.business_invitations"); AUD=$(q "select count(*) from public.audit_logs where action in ('staff_invitation.resend_requested', 'invitation_revoked')")
[[ "$("${P[@]}" -f "$REPO/sql/rollback/zella_admin_staff_invite_rollback.sql" 2>&1)" == *ROLLBACK_IN_USE* ]] && [ "$(fns)" = 2 ] \
  && [ "$(q "select count(*) from pg_proc where proname = 'zella_admin_staff_invite_hold_subscription'")" = 1 ] \
  && ok "the invite file's rollback waits until Send again is rolled back, changing nothing" || bad "invite rollback while manage applied"
# the rollback removes a 4 argument draft too
q "create function public.zella_admin_staff_invite_resend(p_actor uuid, p_business uuid, p_invitation uuid, p_reason text) returns jsonb language sql as \$\$ select null::jsonb \$\$" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fns)" = 0 ] && ok "rollback removes both functions" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fns)" = 0 ] && ok "rollback runs twice" || bad "second rollback"
[ "$(q "select count(*) || '/' || string_agg(status, ',' order by id) from public.business_invitations")" = "$ROWS" ] \
  && [ "$(q "select count(*) from public.audit_logs where action in ('staff_invitation.resend_requested', 'invitation_revoked')")" = "$AUD" ] \
  && ok "rollback keeps every invitation and audit row" || bad "rollback rows"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md "$SIG_R")/$(md "$SIG_C")" = "$M1/$M2" ] && ok "applies again after the rollback" || bad "re-apply"
q "do \$\$ begin execute replace(pg_get_functiondef('public.$SIG_C'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a changed function stops the migration" || bad "migration drift"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(fns)" = 2 ] && ok "a changed function stops the rollback, changing nothing" || bad "rollback drift"
fi
finish
