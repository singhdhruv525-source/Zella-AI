#!/usr/bin/env bash
# The failed payment stop, part R12e (#169 rebuild, docs/admin/PR169_REBUILD_PLAN.md section 5; D-63, D-112, D-123,
# D-125; #169 Q1), sql/zella_payment_stop_notice.sql: when a business is stopped for a failed plan payment and
# payment_stop_live is on, each of its active owners and admins gets one urgent notification (in the app, and by the
# existing email and text alerts), once per stop. While the switch is off only a dry run is recorded (ARC-8).
# Checks: before (nothing); refuses repeatable read; applies, twice; two runs at the same moment send one notice; the job is created switched off and a re-run keeps
# the owner's choice; server only (signed in, signed out); while off: a dry run, no notification; while on: one
# notification for each active owner and admin, none for staff, a suspended owner or the whole business, the owner's
# says Pay now and the admin's says an owner pays, no amounts, the urgent text alert follows the person's setting, a
# staff member can't read them; never twice; batch limit; another business untouched; a new failure is a new notice;
# rollback (keeps the records), twice, applies again, without pg_cron; drift refused both ways. Lock waits (AI-12):
# every call reads subscriptions and businesses, so with a payment update held open on subscriptions the file, and with
# a call's read held open the rollback (its index and table drops), each give up with a lock timeout within seconds,
# changing nothing; lock waits read pg_locks, no sleeps.
# Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). No provider is called. Made up data only.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# Run-unique database and template names, claimed for the whole run; only what the run made is dropped, by its OID.
DB=${DB:-zr13_paynotice_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zr13_paynotice_tpl_$$_$RANDOM}
# The names, the isolation check, the claim held for the whole run, the OIDs and the cleanup are tests/lib/name_claim.sh's
# (#740): a database that already exists is refused, a name another run holds is refused (tests/lib/build_live.sh
# refuses any other build of a claimed name), and only what this run made is dropped, by its OID, in the library's
# rename-then-drop step; a lost claim session, a failed drop or a failed fingerprint fails the run (CodeAnt on #679:
# no harness keeps its own drop)
. "$REPO/tests/lib/own_state.sh" zella_payment_stop_notice   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"; export ZPG_TEMPLATE
zclaim_check
zella_after_build() { zclaim_record; }   # tests/lib/aiphone_fixtures.sh builds it; its OIDs are recorded at once
. "$REPO/tests/lib/aiphone_fixtures.sh" zella_payment_stop zella_payment_stop_automations
[ -n "$ZCLAIM_DB_OID" ] || { zclaim_fail "the database's OID was not recorded"; exit 1; }
[ "$ZCLAIM_TPL_NEW" = 0 ] || [ -n "$ZCLAIM_TPL_OID" ] || zclaim_absent "$ZPG_TEMPLATE" || { zclaim_fail "the template's OID was not recorded"; exit 1; }
F="$REPO/sql/zella_payment_stop_notice.sql"; RB="$REPO/sql/rollback/zella_payment_stop_notice_rollback.sql"
# BEFORE=1 (rebuild on production's state, 20 Dec 2026): run the same checks with a file that changes nothing, to show
# they fail without sql/zella_payment_stop_notice.sql (tests that fail first)
if [ "${BEFORE:-0}" = 1 ]; then F=$(mktemp); printf 'begin;\ncommit;\n' > "$F"; fi
FN='zella_payment_stop_notify_due(integer)'
fn() { q "select count(*) from pg_proc where oid = to_regprocedure('public.$FN')"; }
md() { q "select md5(pg_get_functiondef('public.$FN'::regprocedure))"; }
job() { q "select coalesce((select active::text || '|' || schedule || '|' || command from cron.job where jobname = 'zella_payment_stop_notify'), 'none')"; }
due() { srv "select public.zella_payment_stop_notify_due(${1:-50})"; }
switch() { q "update public.platform_settings set value = '$1'::jsonb where key = 'payment_stop_live'" > /dev/null; }
notices() { q "select coalesce(string_agg(mode || ':' || recipients, ',' order by mode), 'none') from public.payment_stop_notices where business_id = '$1'"; }
notes() { q "select count(*) from public.staff_notifications where business_id = '$1' and kind = 'payment_stopped'${2:+ and $2}"; }
# Lock proofs (AI-12, as #679's): a session with a run-unique application name holds its locks in an open transaction,
# fed through a FIFO so it stays open without any sleep; every wait reads pg_locks after pg_stat_clear_snapshot(),
# only for this run's own application names, for 20 seconds at most
. "$REPO/tests/lib/lock_proof.sh"   # lk_begin, lk_end, lk_seen, the cleanup, and the switch checks (#682)
lk_kill() {   # this run's own sessions of the given application names
  q "select count(pg_terminate_backend(pid)) from pg_stat_activity where application_name in ($(printf "'%s'," "$@" | sed 's/,$//'))" > /dev/null; }
lk_try() {   # file: its output, run with a 20 second cap, then the seconds it took
  local t0=$SECONDS out; out=$(PGAPPNAME=$LK_RUN timeout 20 "${P[@]}" -f "$1" 2>&1); echo "$out"; echo "took $((SECONDS - t0))"; }
lk_quick() { [[ "$(tail -1 <<< "$1")" =~ ^took\ [2-4]$ ]]; }   # gave up after the 2 second wait, within 4 seconds (as #679's)
LK_HOLD=zpn_hold_$ZCLAIM_DB; LK_RUN=zpn_ddl_$ZCLAIM_DB
IDX() { q "select to_regclass('public.subscriptions_payment_stop_idx') is not null"; }
TBL() { q "select to_regclass('public.payment_stop_notices') is not null"; }
lk_report() { echo "held $1; $(grep -m1 -E 'ERROR' <<< "$2") $(tail -1 <<< "$2"); function $(fn), index $(IDX), table $(TBL), job $(job)"; }
OWN=${U}8; ADM=${U}9; STF=ca000000-0000-0000-0000-000000000010; OLD=ca000000-0000-0000-0000-000000000011; BOWN=ca000000-0000-0000-0000-000000000012
q "insert into auth.users (id, email, invited_at) values ('$OWN', 'own@aiphone.test', now()), ('$ADM', 'adm@aiphone.test', now()),
     ('$STF', 'stf@aiphone.test', now()), ('$OLD', 'old@aiphone.test', now()), ('$BOWN', 'bown@aiphone.test', now());
   insert into public.business_members (business_id, user_id, role, status, sms_alerts) values ('$A', '$OWN', 'owner', 'active', true),
     ('$A', '$ADM', 'admin', 'active', false), ('$A', '$STF', 'staff', 'active', true), ('$A', '$OLD', 'owner', 'suspended', true),
     ('$B', '$BOWN', 'owner', 'active', true), ('$C', '$BOWN', 'owner', 'active', false);
   insert into public.subscriptions (business_id, status, past_due_since) values ('$A', 'past_due', now() - interval '1 hour'),
     ('$B', 'active', null), ('$C', 'paused_nonpayment', now() - interval '6 days')" > /dev/null || { bad fixtures; finish; exit 1; }
switch false

if ! zown_now; then
[ "$(fn)" = 0 ] && [ "$(q "select to_regclass('public.payment_stop_notices') is null")" = t ] && ok "before: nothing tells the business its service stopped" || bad "before"
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fn)" = 0 ] \
  && ok "refuses repeatable read, changing nothing" || bad "isolation"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fn)" = 1 ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
M1=$(md)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)" = "$M1" ] && [ "$(q "select count(*) from cron.job where jobname = 'zella_payment_stop_notify'")" = 1 ] \
  && ok "applies again (one job)" || bad "twice"
[ "$(job)" = "false|* * * * *|select public.zella_payment_stop_notify_due(50)" ] && ok "the job is created switched off, every minute, batch 50" || bad "job $(job)"
q "select cron.alter_job(jobid, active := true) from cron.job where jobname = 'zella_payment_stop_notify'" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && [[ "$(job)" == true\|* ]] && ok "a re-run keeps the owner's choice for the job" || bad "rerun job $(job)"
q "select cron.alter_job(jobid, active := false) from cron.job where jobname = 'zella_payment_stop_notify'" > /dev/null
fi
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
# the text follows the existing urgent rules: queued for whoever turned text alerts on, or recorded as a dry run while
# texting is off for Zella Voice (production since #683: sms_status dry_run, sms_reason sms_live_off); none for the rest
[ "$(notes "$A" "user_id = '$OWN' and sms_status in ('pending', 'dry_run')")/$(notes "$A" "user_id = '$ADM' and sms_status is null")/$(notes "$A" "delivery_status = 'pending'")" = "1/1/2" ] \
  && ok "the existing urgent channels: email for each, a text only for who turned text alerts on" || bad "channels $(q "select string_agg(coalesce(sms_status,'null') || '/' || coalesce(sms_reason,'null') || '/' || coalesce(delivery_status,'null'), ', ' order by user_id) from public.staff_notifications where business_id = '$A' and kind = 'payment_stopped'")"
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
# Reviewer P3 on #683: two runs at the same moment can't both send (the primary key of payment_stop_notices, AUT-3).
# The first run stays open in its transaction (tests/lib/lock_proof.sh) after recording the business's notice; the
# second is seen in pg_locks waiting on that run's transaction for the same key; the first commits; the second then
# finds the notice recorded and tells nobody. Exactly one notice and one notification, never a sleep.
R=ca000000-0000-0000-0000-0000000000f7; LK_R1=zpn_race1_$ZCLAIM_DB; LK_R2=zpn_race2_$ZCLAIM_DB
q "insert into public.businesses (id, name, industry_id, onboarding_status, phone, timezone) values
     ('$R', 'Race Test Salon', (select id from public.industries where slug = 'beauty-salon'), 'active', '+15125550197', 'America/Chicago');
   insert into public.business_members (business_id, user_id, role, status) values ('$R', '$BOWN', 'owner', 'active');
   insert into public.subscriptions (business_id, status, past_due_since) values ('$R', 'past_due', now() - interval '5 minutes')" > /dev/null || bad "race seed"
lk_begin "$LK_R1" "set role service_role; select public.zella_payment_stop_notify_due(50);"
R1OUT=$LK_FIFO.out
RH=$(lk_seen "$LK_R1" "l.granted and l.relation = 'public.payment_stop_notices'::regclass and l.mode = 'RowExclusiveLock'")
PGAPPNAME=$LK_R2 timeout 30 "${P[@]}" -c "set role service_role" -c "select public.zella_payment_stop_notify_due(50)" > "$LK_DIR/race2.out" 2>&1 & RPID=$!
RW=$(lk_seen "$LK_R2" "not l.granted and l.locktype = 'transactionid'")
lk_end commit; RRC=0; wait "$RPID" || RRC=$?
[ "$RH/$RW/$RRC" = "t/t/0" ] && [ "$(tail -1 "$R1OUT")/$(tail -1 "$LK_DIR/race2.out")" = "1/0" ] \
  && [ "$(notices "$R")" = "sent:1" ] && [ "$(notes "$R")" = 1 ] \
  && ok "two runs at the same moment: the second waits for the first's notice, then tells nobody (exactly one notice, AUT-3)" \
  || bad "race: held $RH, waited $RW, exit $RRC, runs $(tail -1 "$R1OUT")/$(tail -1 "$LK_DIR/race2.out"), notices $(notices "$R"), notifications $(notes "$R")"
lk_kill "$LK_R1" "$LK_R2"

if zown_now; then finish; ZCLAIM_STATUS=$?; exit "$ZCLAIM_STATUS"; fi   # production now: only what the file does is checked
# rollback
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$RB" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fn)" = 1 ] && ok "rollback refuses repeatable read" || bad "rb iso"
# CodeAnt on #676, the same rule for every part: never rolled back while the stop is switched on (the switch would
# report enforcement this part no longer gives); under the switch's own lock
SW0=$(fn); switch true
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_SWITCH_ON* ]] && [ "$(fn)" = "$SW0" ] && ok "rollback refuses while the stop is switched on, changing nothing" || bad "rollback while on"
switch false
# the race found in #682 (CodeAnt on #679, the same in every part's rollback): tests/lib/lock_proof.sh's two checks.
# This rollback takes subscriptions after its switch check (the index drop), so a call's read of it holds it there
fpn() { echo "$(fn)|$(IDX)|$(job)"; }
FPN1=$(fpn)
RQ=$(ps_expired_request "$RB" "zpn_$ZCLAIM_DB" fpn "0|f|none")
[ "$RQ" = ok ] && ok "a request that expires while the rollback waits for its locks no longer blocks it (clock_timestamp, not the transaction's start)" \
  || bad "expired while waiting: $RQ"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fpn)" = "$FPN1" ] || bad "(set up) apply again after the expired-request check: $(fpn)"
SR=$(ps_switch_row "$RB" "zpn_$ZCLAIM_DB" fpn "$FPN1" public.subscriptions "select 1 from public.subscriptions where business_id = '$B' for share;")
[ "$SR" = ok ] && ok "while the rollback runs, an update of the switch's row waits for it (the row is read FOR SHARE); it gives up after 2 seconds, changing nothing" \
  || bad "switch row during the rollback: $SR"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fn)" = 0 ] && [ "$(job)" = none ] && [ "$(q "select to_regclass('public.subscriptions_payment_stop_idx') is null")" = t ] \
  && [ "$(q "select count(*) from public.payment_stop_notices")" -ge 4 ] && [ "$(notes "$A")" = 4 ] \
  && ok "rollback removes the job, function and index, keeps the records and the notifications" || bad "rb"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fn)" = 0 ] && ok "rollback twice" || bad "rb twice"
# CodeAnt nitpick on #683 (rollback:51-54): a job of the same name that runs something else is not this file's (the
# apply leaves it as it is), so the rollback leaves it too; only the job this file schedules is removed
q "select cron.schedule('zella_payment_stop_notify', '0 3 * * *', 'select 1')" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(job)" = "true|0 3 * * *|select 1" ] && ok "the apply leaves a same-named job that runs something else as it is" || bad "foreign job on apply: $(job)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fn)" = 0 ] && [ "$(job)" = "true|0 3 * * *|select 1" ] && ok "the rollback leaves that job too (not this file's)" || bad "foreign job on rollback: $(job)"
q "select cron.unschedule('zella_payment_stop_notify')" > /dev/null
# AI-12: the file's index build takes SHARE on subscriptions, waiting for every payment update in flight; with one held
# open it gives up with a lock timeout within seconds (never queued, holding up later writes behind it), changing nothing
lk_begin "$LK_HOLD" "update public.subscriptions set status = status where business_id = '$B';"
HELD=$(lk_seen "$LK_HOLD" "l.granted and l.relation = 'public.subscriptions'::regclass and l.mode = 'RowExclusiveLock'")
OUT=$(lk_try "$F"); lk_end rollback; lk_kill "$LK_HOLD" "$LK_RUN"
[ "$HELD" = t ] && [[ "$OUT" == *"lock timeout"* ]] && lk_quick "$OUT" && [ "$(fn)|$(IDX)|$(job)" = "0|f|none" ] \
  && ok "with a payment update held open on subscriptions, the file gives up with a lock timeout within seconds, changing nothing (AI-12)" \
  || bad "file lock wait: $(lk_report "$HELD" "$OUT")"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)" = "$M1" ] && [[ "$(job)" == false\|* ]] && ok "applies again" || bad "reapply"
# AI-12: the rollback's index drop takes ACCESS EXCLUSIVE on subscriptions, which every call reads (zella_payment_stop,
# R12c); with a call's read held open it gives up with a lock timeout within seconds, never queued in front of every
# later call, changing nothing
lk_begin "$LK_HOLD" "select 1 from public.subscriptions where business_id = '$B' for share;"
HELD=$(lk_seen "$LK_HOLD" "l.granted and l.relation = 'public.subscriptions'::regclass and l.mode = 'RowShareLock'")
OUT=$(lk_try "$RB"); lk_end rollback; lk_kill "$LK_HOLD" "$LK_RUN"
[ "$HELD" = t ] && [[ "$OUT" == *"lock timeout"* ]] && lk_quick "$OUT" && [ "$(fn)|$(md)|$(IDX)|$(TBL)" = "1|$M1|t|t" ] && [[ "$(job)" == false\|* ]] \
  && ok "with a call's read held open on subscriptions, the rollback gives up with a lock timeout within seconds, changing nothing (AI-12)" \
  || bad "rollback lock wait (subscriptions): $(lk_report "$HELD" "$OUT")"
q "delete from public.payment_stop_notices" > /dev/null
# AI-12: dropping the empty record drops its foreign key to businesses, which every call reads; with a call's read of
# its business held open the rollback gives up with a lock timeout within seconds, changing nothing
lk_begin "$LK_HOLD" "select count(*) from public.businesses where id = '$B';"
HELD=$(lk_seen "$LK_HOLD" "l.granted and l.relation = 'public.businesses'::regclass and l.mode = 'AccessShareLock'")
OUT=$(lk_try "$RB"); lk_end rollback; lk_kill "$LK_HOLD" "$LK_RUN"
[ "$HELD" = t ] && [[ "$OUT" == *"lock timeout"* ]] && lk_quick "$OUT" && [ "$(fn)|$(md)|$(IDX)|$(TBL)" = "1|$M1|t|t" ] && [[ "$(job)" == false\|* ]] \
  && ok "with a call's read of its business held open, the rollback (dropping the empty record) gives up with a lock timeout within seconds, changing nothing (AI-12)" \
  || bad "rollback lock wait (businesses): $(lk_report "$HELD" "$OUT")"
nocron_cycle "$F" "$RB" && [ "$(fn)" = 0 ] && [ "$(q "select to_regclass('public.payment_stop_notices') is null")" = t ] && ok "applies and rolls back without pg_cron; an empty record is dropped" || bad "nocron"
# the release rehearsal on #894 (QA-5): run again once the empty record is dropped, the rollback still changes nothing
# and succeeds (safe to run twice), never "relation payment_stop_notices does not exist"
RB2=$("${P[@]}" -f "$RB" 2>&1); [ $? = 0 ] && [ "$(fn)" = 0 ] && ok "rollback again after the record was dropped: succeeds, changing nothing" || bad "rb after drop: $(grep -m1 ERROR <<< "$RB2")"
"${P[@]}" -f "$F" > /dev/null 2>&1
q "do \$\$ begin execute replace(pg_get_functiondef('public.$FN'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "apply refuses a changed function" || bad "drift apply"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(fn)" = 1 ] && ok "rollback refuses a changed function, changing nothing" || bad "drift rb"
finish; ZCLAIM_STATUS=$?
exit "$ZCLAIM_STATUS"
