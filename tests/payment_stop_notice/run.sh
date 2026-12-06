#!/usr/bin/env bash
# The failed payment stop, part R12e (#169 rebuild, docs/admin/PR169_REBUILD_PLAN.md section 5; D-63, D-112, D-123,
# D-125; #169 Q1), sql/zella_payment_stop_notice.sql: when a business is stopped for a failed plan payment and
# payment_stop_live is on, each of its active owners and admins gets one urgent notification (in the app, and by the
# existing email and text alerts), once per stop. While the switch is off only a dry run is recorded (ARC-8).
# Checks: before (nothing); refuses repeatable read; applies, twice; the job is created switched off and a re-run keeps
# the owner's choice; server only (signed in, signed out); while off: a dry run, no notification; while on: one
# notification for each active owner and admin, none for staff, a suspended owner or the whole business, the owner's
# says Pay now and the admin's says an owner pays, no amounts, the urgent text alert follows the person's setting, a
# staff member can't read them; never twice; batch limit; another business untouched; a new failure is a new notice;
# rollback (keeps the records), twice, applies again, without pg_cron; drift refused both ways.
# Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). No provider is called. Made up data only.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; DB=${DB:-zr13_paynotice}
. "$REPO/tests/lib/aiphone_fixtures.sh" zella_payment_stop zella_payment_stop_automations
F="$REPO/sql/zella_payment_stop_notice.sql"; RB="$REPO/sql/rollback/zella_payment_stop_notice_rollback.sql"
FN='zella_payment_stop_notify_due(integer)'
fn() { q "select count(*) from pg_proc where oid = to_regprocedure('public.$FN')"; }
md() { q "select md5(pg_get_functiondef('public.$FN'::regprocedure))"; }
job() { q "select coalesce((select active::text || '|' || schedule || '|' || command from cron.job where jobname = 'zella_payment_stop_notify'), 'none')"; }
due() { srv "select public.zella_payment_stop_notify_due(${1:-50})"; }
switch() { q "update public.platform_settings set value = '$1'::jsonb where key = 'payment_stop_live'" > /dev/null; }
notices() { q "select coalesce(string_agg(mode || ':' || recipients, ',' order by mode), 'none') from public.payment_stop_notices where business_id = '$1'"; }
notes() { q "select count(*) from public.staff_notifications where business_id = '$1' and kind = 'payment_stopped'${2:+ and $2}"; }
OWN=${U}8; ADM=${U}9; STF=ca000000-0000-0000-0000-000000000010; OLD=ca000000-0000-0000-0000-000000000011; BOWN=ca000000-0000-0000-0000-000000000012
q "insert into auth.users (id, email, invited_at) values ('$OWN', 'own@aiphone.test', now()), ('$ADM', 'adm@aiphone.test', now()),
     ('$STF', 'stf@aiphone.test', now()), ('$OLD', 'old@aiphone.test', now()), ('$BOWN', 'bown@aiphone.test', now());
   insert into public.business_members (business_id, user_id, role, status, sms_alerts) values ('$A', '$OWN', 'owner', 'active', true),
     ('$A', '$ADM', 'admin', 'active', false), ('$A', '$STF', 'staff', 'active', true), ('$A', '$OLD', 'owner', 'suspended', true),
     ('$B', '$BOWN', 'owner', 'active', true), ('$C', '$BOWN', 'owner', 'active', false);
   insert into public.subscriptions (business_id, status, past_due_since) values ('$A', 'past_due', now() - interval '1 hour'),
     ('$B', 'active', null), ('$C', 'paused_nonpayment', now() - interval '6 days')" > /dev/null || { bad fixtures; finish; exit 1; }
switch false

[ "$(fn)" = 0 ] && [ "$(q "select to_regclass('public.payment_stop_notices') is null")" = t ] && ok "before: nothing tells the business its service stopped" || bad "before"
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fn)" = 0 ] \
  && ok "refuses repeatable read, changing nothing" || bad "isolation"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fn)" = 1 ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
M1=$(md)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)" = "$M1" ] && [ "$(q "select count(*) from cron.job where jobname = 'zella_payment_stop_notify'")" = 1 ] \
  && ok "applies again (one job)" || bad "twice"
[ "$(job)" = "false|* * * * *|select public.zella_payment_stop_notify_due(50)" ] && ok "the job is created switched off, every minute, batch 50" || bad "job $(job)"
q "update cron.job set active = true where jobname = 'zella_payment_stop_notify'" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && [[ "$(job)" == true\|* ]] && ok "a re-run keeps the owner's choice for the job" || bad "rerun job $(job)"
q "update cron.job set active = false where jobname = 'zella_payment_stop_notify'" > /dev/null
[[ "$("${P[@]}" -c "set role authenticated" -c "select public.zella_payment_stop_notify_due(50)" 2>&1)" == *"permission denied"* ]] \
  && [[ "$("${P[@]}" -c "set role anon" -c "select public.zella_payment_stop_notify_due(50)" 2>&1)" == *"permission denied"* ]] \
  && [[ "$("${P[@]}" -c "set role authenticated" -c "select count(*) from public.payment_stop_notices" 2>&1)" == *"permission denied"* ]] \
  && ok "server only: signed in and signed out can't run it or read the record (SEC-7)" || bad "grants"

# off: a dry run only (D-125)
due > /dev/null
[ "$(notices "$A")" = "dry_run:0" ] && [ "$(notices "$C")" = "dry_run:0" ] && [ "$(notes "$A")" = 0 ] && [ "$(notes "$C")" = 0 ] \
  && ok "while off: a dry run is recorded, no notification" || bad "off $(notices "$A") $(notes "$A")"
due > /dev/null
[ "$(notices "$A")" = "dry_run:0" ] && ok "while off: one dry run per stop" || bad "off twice $(notices "$A")"
[ "$(notices "$B")" = none ] && ok "a business that isn't stopped gets nothing" || bad "B"

# on
switch true
[ "$(due 1)" = 1 ] && [ "$(notes "$C")" = 1 ] && [ "$(notes "$A")" = 0 ] && ok "batch limit: one business a run, the oldest stop first" || bad "limit $(notes "$C") $(notes "$A")"
due > /dev/null
[ "$(notices "$A")" = "dry_run:0,sent:2" ] && [ "$(notes "$A")" = 2 ] && ok "while on: one notification for each active owner and admin" || bad "on $(notices "$A") $(notes "$A")"
[ "$(notes "$A" "user_id = '$OWN'")/$(notes "$A" "user_id = '$ADM'")/$(notes "$A" "user_id = '$STF'")/$(notes "$A" "user_id = '$OLD'")/$(notes "$A" "user_id is null")" = "1/1/0/0/0" ] \
  && ok "none for staff, a suspended owner or the whole business (TEN-9)" || bad "recipients"
[ "$(notes "$A" "severity = 'urgent' and page_key = 'settings/billing/invoices' and user_id = '$OWN' and body like '%Pay now%'")" = 1 ] \
  && ok "the owner's is urgent, opens Billing and subscription, and says Pay now" || bad "owner note $(q "select page_key || ' ' || body from public.staff_notifications where user_id = '$OWN'")"
[ "$(notes "$A" "user_id = '$ADM' and body like '%An owner can pay%' and body not like '%Pay now%'")" = 1 ] && ok "the admin's says an owner can pay (the pay page is the owner's)" || bad "admin note"
[ "$(notes "$A" "(title || body) ~ '[[:digit:]\$]'")" = 0 ] && [ "$(notes "$A" "title like '%forwarded to your own phone%' and body like '%automations are paused%'")" = 2 ] \
  && ok "says calls are forwarded and automations paused; no amounts, numbers or personal data (UX-24)" || bad "words $(q "select title || ' / ' || body from public.staff_notifications where business_id = '$A' limit 1")"
[ "$(notes "$A" "user_id = '$OWN' and sms_status = 'pending'")/$(notes "$A" "user_id = '$ADM' and sms_status is null")/$(notes "$A" "delivery_status = 'pending'")" = "1/1/2" ] \
  && ok "the existing urgent channels: email for each, a text only for who turned text alerts on" || bad "channels"
[ "$("${P[@]}" -c "set request.jwt.claims to '{\"sub\": \"$STF\", \"role\": \"authenticated\"}'" -c "set role authenticated" -c "select count(*) from public.staff_notifications where kind = 'payment_stopped'")" = 0 ] \
  && [ "$("${P[@]}" -c "set request.jwt.claims to '{\"sub\": \"$OWN\", \"role\": \"authenticated\"}'" -c "set role authenticated" -c "select count(*) from public.staff_notifications where kind = 'payment_stopped'")" = 1 ] \
  && ok "in the app the owner sees one, a staff member none" || bad "rls"
due > /dev/null; due > /dev/null
[ "$(notes "$A")" = 2 ] && [ "$(notices "$A")" = "dry_run:0,sent:2" ] && ok "never twice for the same stop" || bad "dup $(notes "$A")"
[ "$(notes "$B")" = 0 ] && [ "$(notes "$C" "user_id = '$BOWN'")" = 1 ] && ok "another business untouched; each business only tells its own people (TEN-8)" || bad "cross"
# CodeAnt on #671 (P1), the same here: a past_due subscription the old daily policy job moved to grace_period, still
# unpaid, is still stopped (R12a), so the notice job finds it too
G=ca000000-0000-0000-0000-0000000000f6
q "insert into public.businesses (id, name, industry_id, onboarding_status, phone, timezone) values
     ('$G', 'Grace Test Salon', (select id from public.industries where slug = 'beauty-salon'), 'active', '+15125550196', 'America/Chicago');
   insert into public.business_members (business_id, user_id, role, status) values ('$G', '$BOWN', 'owner', 'active');
   insert into public.subscriptions (business_id, status, past_due_since) values ('$G', 'grace_period', now() - interval '8 days')" > /dev/null || bad "grace seed"
due > /dev/null
[ "$(notes "$G" "user_id = '$BOWN'")" = 1 ] && [ "$(notices "$G")" = "sent:1" ] && ok "a grace_period stop (still unpaid) gets its notice" || bad "grace $(notices "$G") $(notes "$G")"
# paid, then a new failure: a new notice
q "update public.subscriptions set status = 'active', past_due_since = null where business_id = '$A'" > /dev/null
due > /dev/null; [ "$(notes "$A")" = 2 ] && ok "paid: nothing new" || bad "paid"
q "update public.subscriptions set status = 'past_due', past_due_since = now() where business_id = '$A'" > /dev/null
due > /dev/null; [ "$(notes "$A")" = 4 ] && ok "a new failed payment is told again" || bad "new stop $(notes "$A")"

# rollback
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$RB" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fn)" = 1 ] && ok "rollback refuses repeatable read" || bad "rb iso"
# CodeAnt on #676, the same rule for every part: never rolled back while the stop is switched on (the switch would
# report enforcement this part no longer gives); under the switch's own lock
SW0=$(fn); switch true
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_SWITCH_ON* ]] && [ "$(fn)" = "$SW0" ] && ok "rollback refuses while the stop is switched on, changing nothing" || bad "rollback while on"
switch false
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fn)" = 0 ] && [ "$(job)" = none ] && [ "$(q "select to_regclass('public.subscriptions_payment_stop_idx') is null")" = t ] \
  && [ "$(q "select count(*) from public.payment_stop_notices")" -ge 4 ] && [ "$(notes "$A")" = 4 ] \
  && ok "rollback removes the job, function and index, keeps the records and the notifications" || bad "rb"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fn)" = 0 ] && ok "rollback twice" || bad "rb twice"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)" = "$M1" ] && [[ "$(job)" == false\|* ]] && ok "applies again" || bad "reapply"
q "delete from public.payment_stop_notices" > /dev/null
nocron_cycle "$F" "$RB" && [ "$(fn)" = 0 ] && [ "$(q "select to_regclass('public.payment_stop_notices') is null")" = t ] && ok "applies and rolls back without pg_cron; an empty record is dropped" || bad "nocron"
"${P[@]}" -f "$F" > /dev/null 2>&1
q "do \$\$ begin execute replace(pg_get_functiondef('public.$FN'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "apply refuses a changed function" || bad "drift apply"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(fn)" = 1 ] && ok "rollback refuses a changed function, changing nothing" || bad "drift rb"
finish
