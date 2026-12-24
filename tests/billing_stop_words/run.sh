#!/bin/bash
# Billing words and steps follow "everything stops at once" (owner decisions D-63, D-123, D-136, D-142 of 4 and 5 Dec
# 2026; docs/PAYMENTS_ARCHITECTURE.md A17 G-05 and G-07; NN-11, BIL-6, ARC-7): sql/zella_billing_stop_words.sql.
#   - zella_billing_nonpayment_sweep: the 5-day pause (past_due -> paused_nonpayment, pause_after_days) is retired; the
#     stop is at once through the one check (zella_payment_stop). The 30-day alert for a person stays, for any unpaid
#     Stripe subscription (past_due or an older paused_nonpayment).
#   - zella_billing_email_subscription_trg: D5 ("paused 5 days after") is retired; D6 and A2 unchanged.
#   - zella_stripe_payment_problem: the in-app notice never says "so your receptionist is not paused" or "Your service
#     stays on meanwhile"; it says service is stopped only while the stop is really enforced, "we will try your card
#     again" only with automatic payment on (D-136), and D1 gets the same stopped fact.
# Checks: before (the defects); refuses repeatable read; applies, twice; behavior; rollback exact, twice; drift.
# Isolated server only (QA-1); fake businesses and cards (SEC-4). No Stripe call; nothing is sent (NN-3).
# Rebuilt on production's state (20 Dec 2026, #699 v2): the base is production now (LOC_BASE=now, tests/lib/build_live.sh),
# where every file below is applied; one that sql/MANIFEST lists is not applied again. Run-unique names claimed for the
# whole run (tests/lib/name_claim.sh): only what this run made is dropped. BEFORE=1 runs the same checks with a file that
# changes nothing, to show they fail without sql/zella_billing_stop_words.sql.
set -u
export ZLIVE_BUSINESSES=1   # a business written as live gets its fallback number first, as a real one (tests/lib/live_businesses.sql)
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZT_DB:-zbsw_$$_$RANDOM}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zbsw_tpl_$$_$RANDOM}
export LOC_BASE=now
# the locations helpers first: they set an EXIT trap of their own (their log folder), which name_claim.sh's must replace
. "$REPO/tests/locations/lib.sh"
. "$REPO/tests/lib/name_claim.sh"
zclaim_on_exit() { rm -rf "$ZLOG"; }   # the helpers' log folder, which their own trap would have removed
zclaim_init "$DB" "$ZPG_TEMPLATE"; export ZPG_TEMPLATE
zclaim_check
zella_after_build() { zclaim_record; }
loc_build "$DB"
[ -n "$ZCLAIM_DB_OID" ] || { zclaim_fail "the database's OID was not recorded"; exit 1; }
finish() { ZCLAIM_STATUS=1; loc_done && ZCLAIM_STATUS=0; return $ZCLAIM_STATUS; }
loc_people
BA=$(mkbiz 'Test Card Salon' 'America/Los_Angeles'); BB=$(mkbiz 'Test Invoice Salon' 'America/Denver'); BZ=$(mkbiz 'Test Old Salon' 'America/Chicago')
for b in "$BA" "$BB" "$BZ"; do industry "$b" beauty-salon; plan "$b" apex 3 > /dev/null; done
member "$BA" "${U}01" owner > /dev/null; member "$BB" "${U}06" owner > /dev/null
for f in "${LOC_FILES[@]}" zella_location_number_billing zella_email_intents_one_queue zella_billing_email_fixes; do
  in_production "$f" && continue   # already in the production copy
  apply $f || { bad "needs $f: $(apply_err $f)"; finish; exit 1; }
done
q "create or replace function public.zella_payments_live() returns boolean language sql stable security definer set search_path = public as \$\$ select true \$\$" > /dev/null
stripe_setup() { # business n
  local plan_id; plan_id=$(q "select id from public.business_plans where business_id = '$1' order by version desc limit 1")
  q "select public.zella_stripe_link_add('cus_$2', 'customer', '$1', false); select public.zella_stripe_link_add('sub_$2', 'subscription', '$1', false, 'checkout', null, null);
     select public.zella_stripe_link_add('price_$2', 'price', '$1', false, 'plan_price', '$plan_id', 109900);
     insert into public.subscriptions (business_id, status, billing_interval, provider, external_subscription_id, current_period_start, current_period_end, metadata)
     values ('$1', 'active', 'monthly', 'stripe', 'sub_$2', now() - interval '10 days', now() + interval '20 days', '{\"stripe_item\":\"si_$2\",\"stripe_price\":\"price_$2\"}');
     select public.zella_billing_open_period('$1', now())" > /dev/null
}
for b in "$BA:A" "$BB:B" "$BZ:Z"; do stripe_setup "${b%%:*}" "${b#*:}" || { bad "stripe setup ${b#*:}"; finish; exit 1; }; done
evt() { # event id, type, object json
  local oid otype id
  oid=$(echo "$3" | python3 -c "import json,sys; print(json.load(sys.stdin)['id'])"); otype=$(echo "$3" | python3 -c "import json,sys; print(json.load(sys.stdin)['object'])")
  q "select public.zella_stripe_event_store(jsonb_build_object('id', '$1', 'type', '$2', 'livemode', false, 'created', extract(epoch from now())::bigint, 'data', jsonb_build_object('object', jsonb_build_object('id', '$oid', 'object', '$otype'))), false)" > /dev/null
  id=$(q "select id from public.billing_events where external_event_id = '$1'")
  q "update public.billing_events set next_attempt_at = now() where id = '$id'" > /dev/null
  q "select public.zella_stripe_apply_event('$id', \$j\$$3\$j\$::jsonb, false)"
}
inv() { # id status reason total paid sub [decline] [next attempt]
  python3 - "$@" <<'PY'
import json, sys, time
i, st, reason, total, paid, sub = sys.argv[1:7]; decline = sys.argv[7] if len(sys.argv) > 7 else ""; nxt = sys.argv[8] if len(sys.argv) > 8 else ""
start = int(time.time()) - 86400 if reason == "subscription_cycle" and st == "paid" else int(time.time()) + 20 * 86400
o = {"id": i, "object": "invoice", "status": st, "currency": "usd", "amount_paid": int(paid), "amount_due": int(total), "total": int(total), "number": "ZV " + i,
  "customer": "cus_" + sub, "billing_reason": reason, "livemode": False, "payment_intent": "pi_" + i, "next_payment_attempt": int(nxt) if nxt else None,
  "period_start": start, "period_end": start + 2592000,
  "parent": {"subscription_details": {"subscription": "sub_" + sub}},
  "lines": {"data": [{"amount": int(total), "quantity": 1, "description": "Apex plan", "pricing": {"price_details": {"price": "price_" + sub}}, "period": {"start": start, "end": start + 2592000}}], "has_more": False}}
if decline: o["zella_last_payment_error"] = {"code": "card_declined", "decline_code": decline}
import os
if os.environ.get("PDF"): o["invoice_pdf"] = os.environ["PDF"]
print(json.dumps(o))
PY
}
q "update public.subscriptions set metadata = metadata || '{\"collection_method\":\"send_invoice\"}' where business_id = '$BB'" > /dev/null
F=$REPO/sql/zella_billing_stop_words.sql; RB=$REPO/sql/rollback/zella_billing_stop_words_rollback.sql
if [ "${BEFORE:-0}" = 1 ]; then F=$(mktemp); printf 'begin;\ncommit;\n' > "$F"; fi
NEXT=$(( $(date +%s) + 3 * 86400 ))
pd() { q "update public.subscriptions set status = '$2' where business_id = '$1'; update public.subscriptions set past_due_since = now() - interval '$3' where business_id = '$1'" > /dev/null; }  # status, then its start (a trigger stamps the start on a status change)
st() { q "select status from public.subscriptions where business_id = '$1'"; }
# every notice of that kind for the business, joined (the subscription's own status trigger also writes one)
note() { q "select coalesce((select string_agg(title || ' ' || body, ' || ' order by title, body) from public.staff_notifications where business_id = '$1' and kind = '$2'), 'none')"; }
nd() { q "select count(*) from public.billing_email_intents where code = '$1' and business_id = '$2'"; }
alerts() { q "select count(*) from public.platform_alerts where kind = 'billing_unpaid_30_days' and business_id = '$1'"; }
reset() { q "update public.subscriptions set status = 'active', past_due_since = null; delete from public.staff_notifications; delete from public.billing_email_intents;
             delete from public.platform_alerts where kind in ('billing_nonpayment', 'billing_unpaid_30_days')" > /dev/null; }
fp() { q "select md5(string_agg(md5(pg_get_functiondef(p.oid)) || coalesce(array_to_string(p.proacl, ','), ''), '|' order by p.oid::regprocedure::text))
          || (select count(*) from public.zella_function_archive where migration = 'zella_billing_stop_words')
          from pg_proc p where p.oid in (to_regprocedure('public.zella_billing_nonpayment_sweep()'), to_regprocedure('public.zella_billing_email_subscription_trg()'),
                                         to_regprocedure('public.zella_stripe_payment_problem(billing_events,jsonb,text)'),
                                         to_regprocedure('public.zella_admin_platform_email_release(uuid,text)'))"; }

# ---- before: the defects
pd "$BA" past_due '6 days'
q "select public.zella_billing_nonpayment_sweep()" > /dev/null
[ "$(st "$BA")/$(nd D5 "$BA")" = "paused_nonpayment/1" ] && ok "before: 5 days past due moves to paused_nonpayment and queues D5 (D-63 says at once)" || bad "before sweep $(st "$BA")"
reset
evt evt_b1 invoice.payment_failed "$(inv in_Ab1 open subscription_cycle 109900 0 A insufficient_funds $NEXT)" > /dev/null
[[ "$(note "$BA" payment_failed)" == *"is not paused"* ]] && ok "before: the failed payment notice says the receptionist is not paused" || bad "before notice $(note "$BA" payment_failed)"
reset
[ -f "$F" ] || { bad "sql/zella_billing_stop_words.sql does not exist yet"; finish; exit 1; }
# Backend review on #699 (P2): the D5_IN_FLIGHT check must not be check-then-act. The email sender's claim
# (zella_claim_platform_emails) in a transaction still open when the file runs: the file waits for it (2 seconds at most,
# AI-12) and then refuses D5_IN_FLIGHT, or gives up with a lock timeout, changing nothing; it never holds a D5 the sender
# claimed after its check. While the file holds its lock, a new claim waits and then goes through cleanly. Lock waits are
# read from pg_locks after pg_stat_clear_snapshot(), for this run's own application names only; no sleeps.
LK_DIR=$(mktemp -d); LK_FD=""; LK_PID=""; LK_N=0; LK_FIFO=""
lk_begin() {   # application name, statements: a transaction that stays open until lk_end (output in $LK_FIFO.out)
  LK_N=$((LK_N + 1)); LK_FIFO="$LK_DIR/$LK_N"; mkfifo "$LK_FIFO" || { bad "no FIFO for $1"; return 1; }
  PGAPPNAME=$1 "${P[@]}" -f "$LK_FIFO" > "$LK_FIFO.out" 2>&1 & LK_PID=$!
  exec {LK_FD}> "$LK_FIFO"; ( printf '%s\n' "$2" >&"$LK_FD" ) 2> /dev/null; }
lk_end() {   # commit or rollback the open transaction; its session's exit status
  local rc=0; [ -n "$LK_FD" ] || return 0
  ( printf '%s;\n' "${1:-commit}" >&"$LK_FD" ) 2> /dev/null; exec {LK_FD}>&-; LK_FD=""
  wait "$LK_PID" 2> /dev/null || rc=$?; LK_PID=""; return $rc; }
lk_seen() {   # application name, a condition on pg_locks l: t once a session of that name has such a lock (20 s at most)
  local w="select 1 from pg_locks l join pg_stat_activity a on a.pid = l.pid where a.application_name = '$1' and ($2)"
  "${P[@]}" -c "do \$\$ declare t0 timestamptz := clock_timestamp(); begin
      loop perform pg_stat_clear_snapshot(); exit when exists ($w) or clock_timestamp() > t0 + interval '20 seconds'; end loop; end \$\$" \
    -c "select pg_stat_clear_snapshot()" -c "select exists ($w)" | tail -1; }
lk_kill() { q "select count(pg_terminate_backend(pid)) from pg_stat_activity where application_name in ($(printf "'%s'," "$@" | sed 's/,$//'))" > /dev/null; }
RC_APP=zbsw_claim_$DB; RF_APP=zbsw_file_$DB; RN_APP=zbsw_next_$DB; PEREL="l.relation = 'public.platform_emails'::regclass"
ESET() { q "select coalesce((select value::text from public.platform_settings where key = 'email_live'), 'none') || '|' || coalesce((select value::text from public.platform_settings where key = 'email_live_on_at'), 'none')"; }
ELIVE0=$(ESET)
q "insert into public.platform_settings (key, value) values ('email_live', 'true') on conflict (key) do update set value = excluded.value" > /dev/null
q "insert into public.platform_emails (business_id, code, dedupe_key, to_email, subject, html, text_body, mandatory, status, next_attempt_at)
   values ('$BA', 'D5', 'email:D5:race1:20261201:u1', 'owner@example.com', 'Subject', '<p>x</p>', 'x', true, 'queued', now() - interval '1 minute')" > /dev/null
RST() { q "select status || '/' || attempts || '/' || coalesce(claim_token::text, 'none') from public.platform_emails where dedupe_key = 'email:D5:race1:20261201:u1'"; }
FPR=$(fp)
# 1. the sender claims the D5 (open); the file waits for it; the claim commits; the file refuses D5_IN_FLIGHT
lk_begin "$RC_APP" "begin; select count(*) from public.zella_claim_platform_emails(20);"
CLAIMED=$(lk_seen "$RC_APP" "l.granted and $PEREL and l.mode = 'RowExclusiveLock'")
PGAPPNAME=$RF_APP timeout 20 "${P[@]}" -f "$F" > "$LK_DIR/file1.out" 2>&1 & FP_PID=$!
WAITED=$(lk_seen "$RF_APP" "not l.granted")
CRC=0; lk_end commit || CRC=$?; FRC=0; wait "$FP_PID" || FRC=$?
R1=$(RST)
[ "$CLAIMED/$WAITED/$CRC" = "t/t/0" ] && grep -q D5_IN_FLIGHT "$LK_DIR/file1.out" && [ "$FRC" != 0 ] && [ "$(fp)" = "$FPR" ] && [[ "$R1" == sending/1/* ]] && [ "$R1" != "sending/1/none" ] \
  && ok "the sender claims a D5 while the file runs: the file waits for the claim, then refuses D5_IN_FLIGHT; the claimed D5 is not held (review P2)" \
  || bad "race 1: claim held $CLAIMED, file waited $WAITED, claim exit $CRC, file exit $FRC: $(grep -m1 -E 'ERROR|D5_' "$LK_DIR/file1.out"); row $R1"
# 2. the claim stays open: the file gives up with a lock timeout within about 2 seconds, changing nothing (AI-12)
q "update public.platform_emails set status = 'queued', attempts = 0, claimed_at = null, claim_token = null, next_attempt_at = now() - interval '1 minute' where dedupe_key = 'email:D5:race1:20261201:u1'" > /dev/null
lk_begin "$RC_APP" "begin; select count(*) from public.zella_claim_platform_emails(20);"
CLAIMED=$(lk_seen "$RC_APP" "l.granted and $PEREL and l.mode = 'RowExclusiveLock'")
T0=$SECONDS; FRC=0; PGAPPNAME=$RF_APP timeout 20 "${P[@]}" -f "$F" > "$LK_DIR/file2.out" 2>&1 || FRC=$?; T2=$((SECONDS - T0))
lk_kill "$RF_APP"; CRC=0; lk_end rollback || CRC=$?
[ "$CLAIMED" = t ] && grep -q "lock timeout" "$LK_DIR/file2.out" && [ "$T2" -le 4 ] && [ "$(fp)" = "$FPR" ] && [ "$(RST)" = "queued/0/none" ] \
  && ok "a claim left open: the file gives up with a lock timeout within 4 seconds, changing nothing (AI-12)" \
  || bad "race 2: claim held $CLAIMED, file exit $FRC after ${T2}s: $(grep -m1 ERROR "$LK_DIR/file2.out"); row $(RST)"
# 3. while the file holds its lock (its transaction left open here), a new claim waits on the table, then goes through
# once the file's transaction ends (rolled back here, so nothing changes)
lk_begin "$RF_APP" "$(sed '/^commit;$/d' "$F")"
HELD=$(lk_seen "$RF_APP" "l.granted and $PEREL and l.mode = 'ShareRowExclusiveLock'")
PGAPPNAME=$RN_APP "${P[@]}" -c "select count(*) from public.zella_claim_platform_emails(20)" > "$LK_DIR/next.out" 2>&1 & NP=$!
NWAIT=$(lk_seen "$RN_APP" "not l.granted and $PEREL")
FRC=0; lk_end rollback || FRC=$?; NRC=0; wait "$NP" || NRC=$?
[ "$HELD/$NWAIT/$NRC" = "t/t/0" ] && [ "$(fp)" = "$FPR" ] && [[ "$(RST)" == sending/1/* ]] \
  && ok "while the file holds platform_emails, a new claim waits for it and then goes through cleanly" \
  || bad "race 3: file holds $HELD, claim waited $NWAIT, claim exit $NRC: $(head -2 "$LK_DIR/next.out"); row $(RST)"
lk_kill "$RC_APP" "$RF_APP" "$RN_APP"
q "delete from public.platform_emails where dedupe_key = 'email:D5:race1:20261201:u1'" > /dev/null
q "delete from public.platform_settings where key in ('email_live', 'email_live_on_at')" > /dev/null
for kv in "email_live:${ELIVE0%%|*}" "email_live_on_at:${ELIVE0#*|}"; do
  [ "${kv#*:}" = none ] || q "insert into public.platform_settings (key, value) values ('${kv%%:*}', \$v\$${kv#*:}\$v\$::jsonb)" > /dev/null
done
[ "$(ESET)" = "$ELIVE0" ] || bad "the email switch settings were not put back: $(ESET), was $ELIVE0"
rm -rf "${LK_DIR:?}"
# CodeAnt on #699 (round 6): a D5 queued before the change (pending, or claimed) must not be sent after it
q "insert into public.billing_email_intents (business_id, code, dedupe_key, data) values ('$BA', 'D5', 'email:D5:old1:20261201', '{}'::jsonb), ('$BB', 'D6', 'email:D6:keep1:20261201', '{}'::jsonb)" > /dev/null
q "insert into public.billing_email_intents (business_id, code, dedupe_key, data, status, claimed_at) values ('$BA', 'D5', 'email:D5:old2:20261201', '{}'::jsonb, 'claimed', now() - interval '1 hour')" > /dev/null
# CodeAnt round 13 on #699: a claim left by the worker's last run (recent, not yet stale) is held too; the worker is off
# while this file is applied, so no claim is in flight, and a recent one would otherwise be reclaimed and sent later
q "insert into public.billing_email_intents (business_id, code, dedupe_key, data, status, claimed_at) values ('$BA', 'D5', 'email:D5:old5:20261201', '{}'::jsonb, 'claimed', now() - interval '1 minute')" > /dev/null
# CodeAnt on #699 (22ce45ac): a D5 copy already handed to the platform outbox (queued, or sending) is held too
PE() { q "insert into public.platform_emails (business_id, code, dedupe_key, to_email, subject, html, text_body, mandatory, status) values ('$BA', '$1', '$2', 'owner@example.com', 'Subject', '<p>x</p>', 'x', true, '$3')" > /dev/null; }
PE D5 email:D5:pe1:20261201:u1 queued; PE D5 email:D5:pe2:20261201:u1 sending; PE D6 email:D6:pe3:20261201:u1 queued; PE D5 email:D5:pe4:20261201:u1 sent
# tenant pass on #699 (DB-4): an earlier error on a held row is kept in the marker, so the rollback restores it exactly
PE D5 email:D5:pe5:20261201:u1 sending; q "update public.platform_emails set last_error = 'provider timeout' where dedupe_key = 'email:D5:pe5:20261201:u1'" > /dev/null
q "insert into public.billing_email_intents (business_id, code, dedupe_key, data, error) values ('$BA', 'D5', 'email:D5:old4:20261201', '{}'::jsonb, 'RETRY: timeout')" > /dev/null
# CodeAnt P1 on #699 (6 Dec 12:16): a D5 the platform email sender claimed moments ago may be on its way to the provider,
# outside the database; holding its row can't call that send back. So the file refuses D5_IN_FLIGHT while any D5 copy
# was claimed in the last 10 minutes, changing nothing (DEPLOY_ORDER: turn the sender job off first, then apply once
# its last sends have finished). A claim older than that is held as before.
PE D5 email:D5:pe7:20261201:u1 sending
q "update public.platform_emails set claimed_at = now() - interval '1 minute', claim_token = gen_random_uuid(), attempts = 1 where dedupe_key = 'email:D5:pe7:20261201:u1'" > /dev/null
FPF=$(fp)
[[ "$("${P[@]}" -f "$F" 2>&1)" == *D5_IN_FLIGHT* ]] && [ "$(fp)" = "$FPF" ] \
  && ok "a D5 claimed by the email sender a minute ago: the file refuses D5_IN_FLIGHT, changing nothing (CodeAnt P1)" || bad "in flight: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
q "update public.platform_emails set claimed_at = now() - interval '11 minutes' where dedupe_key = 'email:D5:pe7:20261201:u1'" > /dev/null
FP0=$(fp)
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fp)" = "$FP0" ] \
  && ok "refuses to run at repeatable read, changing nothing" || bad "isolation"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" != "$FP0" ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
FP1=$(fp)
TRG=$(q "select pg_get_functiondef('public.zella_billing_email_subscription_trg()'::regprocedure)")
[[ "$TRG" == *"zella_when_words(new.trial_end_at, public.zella_subject_time_zone(new.business_id, null))"* && "$TRG" != *"'D5'"* ]] \
  && ok "the trigger keeps production's A2 trial end words (zella_money_dates) and no longer queues D5" || bad "trigger A2 or D5"
IST() { q "select status || '/' || coalesce(error, '') from public.billing_email_intents where dedupe_key = '$1'"; }
[ "$(IST email:D5:old1:20261201)|$(IST email:D5:old2:20261201)|$(IST email:D5:old5:20261201)|$(IST email:D6:keep1:20261201)" = "held/RETIRED:D5|held/RETIRED:D5|held/RETIRED:D5|pending/" ] \
  && ok "a D5 already queued (pending, or claimed, stale or recent) is held as retired, never sent; other codes untouched (CodeAnt on #699)" || bad "queued D5 $(IST email:D5:old1:20261201)|$(IST email:D5:old2:20261201)|$(IST email:D5:old5:20261201)|$(IST email:D6:keep1:20261201)"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$FP1" ] && ok "applies again, changing nothing (DB-2)" || bad "twice"
PST() { q "select status || '/' || coalesce(last_error, '') from public.platform_emails where dedupe_key = '$1'"; }
[ "$(PST email:D5:pe1:20261201:u1)|$(PST email:D5:pe2:20261201:u1)|$(PST email:D6:pe3:20261201:u1)|$(PST email:D5:pe4:20261201:u1)" = "held/RETIRED:D5 was queued|held/RETIRED:D5 was sending|queued/|sent/" ] \
  && ok "a D5 already in the platform outbox (queued or sending) is held; other codes and sent ones untouched (CodeAnt on #699)" || bad "outbox D5 $(PST email:D5:pe1:20261201:u1)|$(PST email:D5:pe2:20261201:u1)|$(PST email:D6:pe3:20261201:u1)|$(PST email:D5:pe4:20261201:u1)"
[ "$(IST email:D5:old4:20261201)|$(PST email:D5:pe5:20261201:u1)" = "held/RETIRED:D5|RETRY: timeout|held/RETIRED:D5 was sending|provider timeout" ] \
  && ok "a held D5 keeps its earlier error inside the marker (DB-4)" || bad "marker keeps error $(IST email:D5:old4:20261201)|$(PST email:D5:pe5:20261201:u1)"
# CodeAnt on #699 (P2): a held D5 can't be released by a messaging admin (zella_admin_platform_email_release), so its
# old "service is paused" words are never sent; a held email of another code still can be
PE1=$(q "select id from public.platform_emails where dedupe_key = 'email:D5:pe1:20261201:u1'")
[ "$(as "${U}07" "select public.zella_admin_platform_email_release('$PE1', 'Checked, send it')" aal2)" = RETIRED_EMAIL ] && [ "$(PST email:D5:pe1:20261201:u1)" = "held/RETIRED:D5 was queued" ] \
  && ok "a held D5 can't be released: refused RETIRED_EMAIL, it stays held (CodeAnt on #699)" || bad "D5 released: $(PST email:D5:pe1:20261201:u1)"
PE D6 email:D6:pe6:20261201:u1 held
PE6=$(q "select id from public.platform_emails where dedupe_key = 'email:D6:pe6:20261201:u1'")
[[ "$(as "${U}07" "select public.zella_admin_platform_email_release('$PE6', 'Checked, send it')" aal2)" == *queued* ]] && [ "$(PST email:D6:pe6:20261201:u1)" = "queued/" ] \
  && ok "a held email of another code is still released as before" || bad "D6 release: $(PST email:D6:pe6:20261201:u1)"
q "delete from public.platform_emails where dedupe_key = 'email:D6:pe6:20261201:u1'" > /dev/null
q "delete from public.billing_email_intents where dedupe_key in ('email:D5:old1:20261201', 'email:D5:old2:20261201', 'email:D5:old5:20261201', 'email:D6:keep1:20261201', 'email:D5:old4:20261201')" > /dev/null

# ---- the sweep (G-07)
pd "$BA" past_due '6 days'; pd "$BB" past_due '31 days'; pd "$BZ" paused_nonpayment '40 days'
R=$(q "select public.zella_billing_nonpayment_sweep()")
[ "$(st "$BA")/$(nd D5 "$BA")/$(note "$BA" payment_overdue)" = "past_due/0/none" ] && ok "no 5-day pause: past due stays past due (stopped at once by the one check), no D5, no pause notice" || bad "sweep A $(st "$BA") $R"
[ "$(alerts "$BB")/$(alerts "$BZ")/$(alerts "$BA")" = "1/1/0" ] && ok "the 30-day alert for a person stays: past due 31 days and an older paused one; not at 6 days" || bad "alerts $(alerts "$BB")/$(alerts "$BZ")/$(alerts "$BA") $R"
q "select public.zella_billing_nonpayment_sweep()" > /dev/null
[ "$(q "select occurrences from public.platform_alerts where kind = 'billing_unpaid_30_days' and business_id = '$BB'")" -ge 1 ] && [ "$(alerts "$BB")" = 1 ] && ok "one alert per subscription (deduplicated)" || bad "alert dedupe"
reset

# ---- D5 retired, D6 kept
q "update public.subscriptions set status = 'past_due', past_due_since = now() where business_id = '$BA'" > /dev/null
q "update public.subscriptions set status = 'paused_nonpayment' where business_id = '$BA'" > /dev/null
[ "$(nd D5 "$BA")" = 0 ] && ok "D5 is retired: nothing is queued (D-63: service stops at the first failed payment, D1 says so)" || bad "D5 $(nd D5 "$BA")"
q "update public.subscriptions set status = 'active' where business_id = '$BA'" > /dev/null
[ "$(nd D6 "$BA")" = 1 ] && ok "D6 (payment recovered) still queued" || bad "D6"
reset

# ---- the failed payment notice and D1 (G-05)
evt evt_a1 invoice.payment_failed "$(inv in_A1 open subscription_cycle 109900 0 A insufficient_funds $NEXT)" > /dev/null
N=$(note "$BA" payment_failed)
[[ "$N" != *"not paused"* && "$N" != *"stays on"* && "$N" == *"try your card again"* ]] && ok "auto pay on: the notice says Stripe tries the card again, never that service stays on" || bad "on: $N"
[[ "$N" != *"stopped"* ]] && ok "the payment stop isn't installed or enforced here: no claim that service stopped (NN-11)" || bad "claims stop: $N"
[ "$(q "select coalesce(data ->> 'stopped', 'absent') from public.billing_email_intents where code = 'D1' and business_id = '$BA'")" = false ] && ok "D1 carries stopped false when the stop isn't enforced" || bad "D1 stopped fact"
reset
# CodeAnt on #699 (P1): auto pay on, but Stripe has no further attempt scheduled (its last retry failed:
# next_payment_attempt null): never "we will try your card again"; pay in Settings, Billing instead (NN-11)
evt evt_a8n invoice.payment_failed "$(inv in_A8N open subscription_cycle 109900 0 A insufficient_funds)" > /dev/null
N=$(note "$BA" payment_failed)
[[ "$N" != *"try your card again"* && "$N" == *"Pay the bill in Settings, Billing."* ]] && ok "auto pay on, no retry scheduled by Stripe: no retry promised, pay in Settings, Billing" || bad "no next attempt: $N"
reset
# CodeAnt on #699 (round of 16:40): no subscription row, so automatic payment is unknown: no retry is promised and D1
# carries no autoPayOn (the renderer reads only autoPayOn === true as on)
BN=$(mkbiz 'Test Nosub Salon' 'America/Chicago'); industry "$BN" beauty-salon; plan "$BN" apex 3 > /dev/null; member "$BN" "${U}01" owner > /dev/null
q "select public.zella_stripe_link_add('cus_N', 'customer', '$BN', false); select public.zella_stripe_link_add('sub_N', 'subscription', '$BN', false, 'checkout', null, null)" > /dev/null
R=$(evt evt_n1 invoice.payment_failed "$(inv in_N1 open subscription_cycle 109900 0 N insufficient_funds $NEXT)")
N=$(note "$BN" payment_failed)
[ "$R" = applied ] && [[ "$N" != *"try your card"* && "$N" == *"Pay the bill in Settings, Billing"* ]] \
  && [ "$(q "select coalesce(data ->> 'autoPayOn', 'absent') from public.billing_email_intents where code = 'D1' and business_id = '$BN'")" = absent ] \
  && ok "no subscription row: automatic payment unknown, so no retry is promised and D1 carries no autoPayOn" || bad "no sub: $R / $N / $(q "select data ->> 'autoPayOn' from public.billing_email_intents where code = 'D1' and business_id = '$BN'")"
reset
# CodeAnt Major on #699 (9 Dec): an old invoice of a subscription the business has since replaced is read with ITS
# setting, never the replacement's. B (auto pay off, send_invoice) replaces its subscription with one on automatic
# payment; a late failure of the old one's invoice (no collection_method in it) must not promise a retry: unknown, so
# no autoPayOn. An invoice that names its own collection_method is read by it, whatever the row says
q "select public.zella_stripe_link_add('sub_B2', 'subscription', '$BB', false, 'checkout', null, null);
   update public.subscriptions set external_subscription_id = 'sub_B2', metadata = metadata - 'collection_method' where business_id = '$BB'" > /dev/null
R=$(evt evt_b9 invoice.payment_failed "$(inv in_B9 open subscription_cycle 109900 0 B insufficient_funds $NEXT)")
N=$(note "$BB" payment_failed)
[ "$R" = applied ] && [[ "$N" != *"try your card"* ]] \
  && [ "$(q "select coalesce(data ->> 'autoPayOn', 'absent') from public.billing_email_intents where code = 'D1' and business_id = '$BB' and dedupe_key like '%in_B9%'")" = absent ] \
  && ok "an old subscription's invoice after the business replaced it: the replacement's auto pay is never read (no retry promised, no autoPayOn)" \
  || bad "replaced sub: $R / $N / $(q "select data ->> 'autoPayOn' from public.billing_email_intents where code = 'D1' and business_id = '$BB' and dedupe_key like '%in_B9%'")"
q "update public.subscriptions set external_subscription_id = 'sub_B', metadata = metadata || '{\"collection_method\":\"send_invoice\"}' where business_id = '$BB'" > /dev/null
reset
R=$(evt evt_a10 invoice.payment_failed "$(inv in_A10 open subscription_cycle 109900 0 A insufficient_funds $NEXT | python3 -c 'import json,sys; o=json.load(sys.stdin); o["collection_method"]="send_invoice"; print(json.dumps(o))')")
N=$(note "$BA" payment_failed)
[ "$R" = applied ] && [[ "$N" != *"try your card"* ]] \
  && [ "$(q "select coalesce(data ->> 'autoPayOn', 'absent') from public.billing_email_intents where code = 'D1' and business_id = '$BA' and dedupe_key like '%in_A10%'")" = false ] \
  && ok "an invoice that says it is sent for payment by hand (send_invoice) promises no retry, whatever the subscription row says" \
  || bad "invoice collection_method: $R / $N / $(q "select data ->> 'autoPayOn' from public.billing_email_intents where code = 'D1' and business_id = '$BA' and dedupe_key like '%in_A10%'")"
reset
# CodeAnt on #699 (P1): the switch on but this business not stopped (stubbed) is never called a stop
q "create or replace function public.zella_payment_stop(p_business uuid) returns jsonb language sql stable as \$\$ select jsonb_build_object('stopped', false, 'enforced', true) \$\$" > /dev/null
evt evt_a0 invoice.payment_failed "$(inv in_A0 open subscription_cycle 109900 0 A insufficient_funds $NEXT)" > /dev/null
N=$(note "$BA" payment_failed)
[[ "$N" != *"stopped"* ]] && [ "$(q "select coalesce(data ->> 'stopped', 'absent') from public.billing_email_intents where code = 'D1' and business_id = '$BA'")" = false ] \
  && ok "enforcement on but the business not stopped: no stop words, D1 stopped false (only an actual, enforced stop)" || bad "P1: $N"
reset
# CodeAnt round 11 on #699 (P2): the one check is read once. A stub whose answer changes between calls (stopped but not
# enforced, then enforced but not stopped) never adds up to a stop that no single answer reported
q "create sequence if not exists public.zpay_stop_flip; select setval('public.zpay_stop_flip', 1, false);
   create or replace function public.zella_payment_stop(p_business uuid) returns jsonb language sql volatile as \$\$ select case when nextval('public.zpay_stop_flip') % 2 = 1 then jsonb_build_object('stopped', true, 'enforced', false) else jsonb_build_object('stopped', false, 'enforced', true) end \$\$" > /dev/null
evt evt_a9 invoice.payment_failed "$(inv in_A9 open subscription_cycle 109900 0 A insufficient_funds $NEXT)" > /dev/null
N=$(note "$BA" payment_failed)
[[ "$N" != *"stopped"* ]] && [ "$(q "select coalesce(data ->> 'stopped', 'absent') from public.billing_email_intents where code = 'D1' and business_id = '$BA'")" = false ] \
  && ok "the one check is read once: answers that change between calls never combine into a stop (CodeAnt round 11)" || bad "read once: $N / $(q "select data ->> 'stopped' from public.billing_email_intents where code = 'D1' and business_id = '$BA'")"
q "drop sequence public.zpay_stop_flip cascade" > /dev/null
reset
# the stop enforced (the one check stubbed to answer enforced for this isolated copy only)
q "create or replace function public.zella_payment_stop(p_business uuid) returns jsonb language sql stable as \$\$ select jsonb_build_object('stopped', true, 'enforced', true, 'reason', 'past_due') \$\$" > /dev/null
# the call gate stubbed too: calls to A are forwarded to its own number; B has a number but the gate answers its calls
# (call enforcement off), so they are not forwarded (D-76, D-126, G-37; CodeAnt on #699)
GATE_DEF=$(q "select pg_get_functiondef('public.zella_call_gate(uuid)'::regprocedure)")   # put back after
q "create or replace function public.zella_call_gate(p_business_id uuid) returns jsonb language sql stable as \$\$ select case when p_business_id = '$BA' then jsonb_build_object('action', 'forward', 'number', '+15125550999') else jsonb_build_object('action', 'answer', 'number', '+15125550998') end \$\$" > /dev/null
evt evt_a2 invoice.payment_failed "$(inv in_A2 open subscription_cycle 109900 0 A insufficient_funds $NEXT)" > /dev/null
N=$(note "$BA" payment_failed)
[[ "$N" == *"stopped"* && "$N" == *"until the bill is paid"* && "$N" == *"try your card again"* ]] && ok "stop enforced, auto pay on: service is stopped until the bill is paid, and Stripe retries (D-63, D-142)" || bad "enforced on: $N"
[ "$(q "select data ->> 'stopped' from public.billing_email_intents where code = 'D1' and business_id = '$BA'")" = true ] && ok "D1 carries stopped true" || bad "D1 true"
evt evt_b2 invoice.payment_failed "$(inv in_B2 open subscription_cycle 109900 0 B)" > /dev/null
N=$(note "$BB" payment_failed)
[[ "$N" == *"stopped"* && "$N" != *"try your card"* ]] && ok "auto pay off: no promise to retry a card (D-136)" || bad "off: $N"
D1F() { q "select coalesce(data ->> '$2', 'absent') from public.billing_email_intents where code = 'D1' and business_id = '$1' and dedupe_key like '%$3%'"; }
[ "$(D1F "$BA" autoPayOn in_A2)/$(D1F "$BB" autoPayOn in_B2)" = "true/false" ] && ok "D1 carries autoPayOn from the same subscription, so a retry date is never promised with auto pay off (D-136)" || bad "D1 autoPayOn $(D1F "$BA" autoPayOn in_A2)/$(D1F "$BB" autoPayOn in_B2)"
[ "$(D1F "$BA" callsForwarded in_A2)/$(D1F "$BB" callsForwarded in_B2)" = "true/false" ] && ok "D1 says calls are forwarded only when the call gate forwards them (D-126, G-37)" || bad "D1 callsForwarded $(D1F "$BA" callsForwarded in_A2)/$(D1F "$BB" callsForwarded in_B2)"
# CodeAnt on #699 (round 6): when the gate forwards, D1 names the number the gate forwards to, so the email can say
# where calls go; a business whose calls are not forwarded never gets the gate's number as its fallback
[[ "$(D1F "$BA" fallbackPhone in_A2 | tr -dc 0-9)" == *5125550999 && "$(D1F "$BB" fallbackPhone in_B2 | tr -dc 0-9)" != *5125550998 ]] \
  && ok "D1 carries the call gate's forwarding number only when the gate forwards (D-76, G-37)" || bad "D1 fallbackPhone $(D1F "$BA" fallbackPhone in_A2)/$(D1F "$BB" fallbackPhone in_B2)"
evt evt_a3 invoice.payment_action_required "$(inv in_A3 open subscription_cycle 109900 0 A)" > /dev/null
N=$(q "select title || ' ' || body from public.staff_notifications where business_id = '$BA' and kind = 'payment_failed' and title like '%confirm%' limit 1")
[[ "$N" != *"stays on"* && "$N" == *"stopped"* ]] && ok "a bank check: never says service stays on" || bad "action: $N"
# CodeAnt thread on #699 (sql/zella_billing_stop_words.sql:185): the stop belongs to the subscription, so an invoice
# that isn't its current or next period's bill (an extra line's proration here) never says paying it turns service back
# on, or that service is stopped until it is paid; its D1 carries stopped false
q "delete from public.staff_notifications where business_id = '$BA'" > /dev/null
evt evt_a4 invoice.payment_failed "$(inv in_A4 open subscription_update 5000 0 A insufficient_funds $NEXT)" > /dev/null
N=$(note "$BA" payment_failed)
[[ "$N" != *"Paying turns everything back on"* && "$N" != *"until the bill is paid"* && "$N" != none && "$(D1F "$BA" stopped in_A4)" != true ]] \
  && ok "another invoice of a stopped business (an extra line's proration) never promises that paying it turns service back on" \
  || bad "other invoice: $N / D1 stopped $(D1F "$BA" stopped in_A4)"
q "drop function public.zella_payment_stop(uuid)" > /dev/null
q "$GATE_DEF" > /dev/null || bad "gate put back"
reset

# ---- rollback and drift
q "insert into public.billing_email_intents (business_id, code, dedupe_key, data, status, error) values ('$BA', 'D5', 'email:D5:old3:20261201', '{}'::jsonb, 'held', 'RETIRED:D5'), ('$BA', 'D5', 'email:D5:other:20261201', '{}'::jsonb, 'held', 'NO_RECIPIENT'), ('$BA', 'D5', 'email:D5:old5:20261201', '{}'::jsonb, 'held', 'RETIRED:D5|RETRY: timeout')" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fp)" = "$FP0" ] && ok "rollback restores the 5-day step, D5 and the old notice exactly (DB-4)" || bad "rollback $(grep -m1 ERROR <("${P[@]}" -f "$RB" 2>&1))"
[ "$(PST email:D5:pe1:20261201:u1)|$(PST email:D5:pe2:20261201:u1)|$(PST email:D6:pe3:20261201:u1)" = "queued/|sending/|queued/" ] \
  && ok "rollback puts the outbox D5s back exactly as they were (queued, sending)" || bad "rollback outbox $(PST email:D5:pe1:20261201:u1)|$(PST email:D5:pe2:20261201:u1)"
[ "$(IST email:D5:old3:20261201)|$(IST email:D5:other:20261201)" = "pending/|held/NO_RECIPIENT" ] \
  && ok "rollback puts back only the D5s this file held (pending again); a D5 held for another reason stays held" || bad "rollback intents $(IST email:D5:old3:20261201)|$(IST email:D5:other:20261201)"
[ "$(IST email:D5:old5:20261201)|$(PST email:D5:pe5:20261201:u1)" = "pending/RETRY: timeout|sending/provider timeout" ] \
  && ok "rollback restores the earlier error of a held D5 exactly (DB-4, tenant pass on #699)" || bad "rollback error $(IST email:D5:old5:20261201)|$(PST email:D5:pe5:20261201:u1)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fp)" = "$FP0" ] && ok "rollback again changes nothing" || bad "rollback twice"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$FP1" ] && ok "applies again after the rollback" || bad "reapply"
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_billing_nonpayment_sweep()'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
FPD=$(fp)
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && [ "$(fp)" = "$FPD" ] && ok "apply refuses a changed function, changing nothing (DB-3)" || bad "drift apply"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(fp)" = "$FPD" ] && ok "rollback refuses a changed function, changing nothing" || bad "drift rollback"
finish
