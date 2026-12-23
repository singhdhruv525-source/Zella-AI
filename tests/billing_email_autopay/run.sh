#!/bin/bash
# Billing emails say what Stripe will really do (owner decision D-136, 5 Dec 2026; NN-11, BIZ-5, ARC-7):
# sql/zella_billing_email_autopay.sql gives every billing email autoPayOn from the Stripe subscription's own
# collection_method (send_invoice = automatic payment off), so C1 (the invoice), B1 (renewal soon) and A3 (trial ending)
# never promise a card charge to a business that pays its invoices itself.
# Checks: before the file, an auto-pay-off business with a card on file gets C1 with no autoPayOn (the defect: it says
# "Automatic payment is on ... We'll charge your card"); refuses repeatable read; applies, twice; C1, B1 and A3 carry
# autoPayOn false for auto-pay off and true for auto-pay on (and for a subscription Stripe has not reported a mode for,
# which Checkout always charges automatically); no Stripe subscription: no autoPayOn at all; an email's own autoPayOn
# (H1, the owner's switch) still wins; a reused row's mode is only ever its current subscription's (the old one's is taken
# off when the id changes; an applied update that recorded none is not known); drift of the function or its trigger
# function refused; rollback restores the state before exactly, twice, dropping the trigger; applies again.
# Rendering of the wordings: _shared/billingEmails_test.ts. Isolated server only (QA-1); fake businesses and cards (SEC-4).
# No Stripe call; nothing is sent (email_live is never switched on, NN-3).
set -u
# Test databases (handoff rule 8, tenant review on #687): run-unique names by default. The target database must not
# exist (build_live would rebuild it): an existing one is refused. A template given in ZPG_TEMPLATE that already
# existed is used, never dropped.
# Both names, the database and the template, are claimed before they are checked and held for the whole run, whether
# or not they exist (CodeAnt on #687, as on #278 and #740): a session advisory lock on 'zella_test_db:<name>' in one
# psql session kept open beside this run (a coproc), so a second run with the same names refuses at once
# (tests/billing_email_autopay/claim_test.sh). At the end, each database this run made is dropped only by the OID it
# recorded under a live claim (CodeAnt nitpick on #687, run.sh:50: a check and a later drop by name could otherwise
# drop a database that replaced it): in one transaction with the name's claim and the OID check it is renamed to a
# tombstone name, then that is dropped, and a lookup that itself succeeded must find the OID gone. A drop that fails, a
# name it had to keep, or a lost claim session fails the run, whatever its checks said.
# The claim and the drop are the shared library tests/lib/name_claim.sh (#740, on main); it never expands the coprocess
# variables bare, so set -u can't stop the cleanup once the coprocess has ended.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
. "$REPO/tests/lib/own_state.sh" zella_billing_email_autopay   # applied (sql/MANIFEST): the state before it, then production now
ZSFX="$$_$RANDOM"
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zpb_bill_tpl_$ZSFX}; ZT_DB=${ZT_DB:-zpb_email_autopay_$ZSFX}
. "$(dirname "$0")/../locations/lib.sh"
. "$REPO/tests/lib/name_claim.sh"
zclaim_on_exit() { rm -rf "$ZLOG"; }   # the locations library's own cleanup (the claim library owns the EXIT trap)
zclaim_init "$ZT_DB" "$ZPG_TEMPLATE"
zella_after_build() { zclaim_record; }   # called by loc_build right after build_live made the database (and the template, when new)
zclaim_check
. "$REPO/tests/locations/own_now.sh"
loc_build "$ZT_DB"
[ -n "$ZCLAIM_DB_OID" ] || { echo "FAIL the database's OID was not recorded"; exit 1; }
loc_people
BA=$(mkbiz 'Test Invoice Salon' 'America/Los_Angeles'); BB=$(mkbiz 'Test Card Salon' 'America/Denver')
BC=$(mkbiz 'Test Unreported Salon' 'America/Chicago'); BN=$(mkbiz 'Test No Stripe Salon' 'America/Chicago')
for b in "$BA" "$BB" "$BC" "$BN"; do industry "$b" beauty-salon; plan "$b" apex 3 > /dev/null; done
for f in "${LOC_FILES[@]}" zella_location_number_billing zella_email_intents_one_queue zella_billing_email_fixes; do
  apply $f || { bad "needs $f: $(apply_err $f)"; loc_done; exit 1; }
done
# payments are stubbed on in this isolated copy only; the payments_live flag itself is never switched on (NN-3)
q "create or replace function public.zella_payments_live() returns boolean language sql stable security definer set search_path = public as \$\$ select true \$\$" > /dev/null
# Stripe reported a subscription's mode: its customer.subscription.updated was applied (processed, no error), which is
# what writes metadata.collection_method (sql/zella_extra_line_money_rules.sql R4)
reported() { # Stripe subscription id
  q "insert into public.billing_events (provider, external_event_id, type, status, pipeline, ordering_key, object_type, object_id, event_created_at, processed_at)
     values ('stripe', 'evt_' || md5(random()::text), 'customer.subscription.updated', 'processed', 'stripe_v2', '$1', 'subscription', '$1', now(), now())" > /dev/null
}
sub() { # business, status, collection_method ('' = not reported), period end (interval from now)
  local cm=''; [ -n "$3" ] && cm=",\"collection_method\":\"$3\""
  q "insert into public.subscriptions (business_id, status, billing_interval, provider, external_subscription_id, current_period_start, current_period_end, trial_end_at, metadata)
     values ('$1', '$2', 'monthly', 'stripe', 'sub_$1', now() - interval '28 days', now() + interval '$4', case when '$2' = 'trial' then now() + interval '$4' end,
             '{\"card_last4\":\"4242\",\"card_brand\":\"visa\"$cm}')" > /dev/null
  [ -z "$3" ] || reported "sub_$1"
}
sub "$BA" active send_invoice '2 days'; sub "$BB" active charge_automatically '2 days'; sub "$BC" active '' '2 days'
# a subscription whose customer.subscription.updated was applied but recorded no mode (an update processed before
# owner-pay's handler recorded collection_method): the mode is unknown, so the emails take neutral wording
BU=$(mkbiz 'Test Unknown Mode Salon' 'America/Chicago'); industry "$BU" beauty-salon; plan "$BU" apex 3 > /dev/null
sub "$BU" active '' '2 days'; reported "sub_$BU"
invoice() { # business, invoice id: an issued plan invoice (C1 is queued when it is recorded open)
  q "insert into public.billing_invoices (business_id, stripe_invoice_id, kind, status, number, total_minor, amount_due_minor, period_start, period_end, livemode, lines)
     values ('$1', '$2', 'renewal', 'open', 'ZV $2', 109900, 109900, now(), now() + interval '30 days', false, '[{\"description\":\"Apex plan\",\"amount\":109900}]')" > /dev/null
}
fact() { q "select coalesce(data ->> '$2', 'absent') from public.billing_email_intents where code = '$1' and business_id = '$3' order by created_at desc limit 1"; }
F=$REPO/sql/zella_billing_email_autopay.sql; RB=$REPO/sql/rollback/zella_billing_email_autopay_rollback.sql
md() { q "select md5(pg_get_functiondef('public.zella_billing_email_common(uuid)'::regprocedure))"; }

if ! zown_now; then
# ---- before: the defect
invoice "$BA" in_before
[ "$(fact C1 hasCard "$BA")|$(fact C1 autoPayOn "$BA")" = "true|absent" ] \
  && ok "before: an auto-pay-off business with a card gets C1 without autoPayOn (it would promise a card charge)" || bad "before: $(fact C1 autoPayOn "$BA")"
[ -f "$F" ] || { bad "sql/zella_billing_email_autopay.sql does not exist yet"; loc_done; exit 1; }
# ---- the handler that records collection_method must be in place first (CodeAnt on #687): without owner-pay's
# customer.subscription.updated (sql/zella_stripe_owner_pay.sql, or sql/zella_extra_line_money_rules.sql's on it), an
# applied update records no mode, so send_invoice businesses would read as "on" and be promised a card charge
HSIG="'public.zella_stripe_on_customer_subscription_updated(billing_events,jsonb)'::regprocedure"
hmd() { q "select md5(pg_get_functiondef($HSIG))"; }
M00=$(md); H0=$(hmd)
OUT=$("${P[@]}" -f "$F" 2>&1)
[[ "$OUT" == *VERSION_MISMATCH*zella_stripe_owner_pay* ]] && [ "$(md)" = "$M00" ] \
  && ok "before owner-pay's handler (records no collection_method, $H0): the file refuses (VERSION_MISMATCH), nothing changed" || bad "applied before owner-pay: $(grep -m1 ERROR <<< "$OUT") $(md)"
for f in zella_stripe_embedded_checkout zella_stripe_owner_pay; do apply $f || { bad "needs $f: $(apply_err $f)"; loc_done; exit 1; }; done
[ "$(hmd)" = 9042c946437586ef1d83865854cb3221 ] && "${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)" != "$M00" ] \
  && ok "on owner-pay's handler (9042c946, records collection_method) it applies" || bad "on owner-pay: $(hmd) $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(md)" = "$M00" ] || bad "(set up) rollback after the owner-pay check: $(md)"
apply zella_extra_line_money_rules || { bad "needs zella_extra_line_money_rules: $(apply_err zella_extra_line_money_rules)"; loc_done; exit 1; }
[ "$(hmd)" = e64306267ea6a37c57961973e2575d95 ] && ok "(set up) extra-line money rules' handler, e6430626, records collection_method validated" || bad "handler $(hmd)"
fi
zown_now || { BEFORE=$(snapshot); M0=$(md); }
ACL0=$(q "select coalesce(array_to_string(proacl, ','), 'none') from pg_proc where oid = 'public.zella_billing_email_common(uuid)'::regprocedure")

if ! zown_now; then
# ---- apply
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(md)" = "$M0" ] \
  && ok "refuses to run at repeatable read, changing nothing" || bad "isolation"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)" != "$M0" ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; loc_done; exit 1; }
M1=$(md); AFTER=$(snapshot)
fi
TRG="select count(*) from pg_trigger where tgrelid = 'public.subscriptions'::regclass and tgname = 'zella_billing_mode_new_subscription' and not tgisinternal"
[ "$(q "$TRG")" = 1 ] && ok "the trigger that takes a replaced subscription's mode off the row is in place" || bad "trigger after apply: $(q "$TRG")"
zown_now || { "${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)" = "$M1" ] && [ "$(snapshot)" = "$AFTER" ] && ok "applies again, changing nothing (DB-2)" || bad "second apply"; }
# the "reported" lookup every billing email makes reads an index of applied customer.subscription.updated events, not
# the whole of billing_events (CodeAnt on #687): with sequential scans off, the plan uses it
IDX=billing_events_subscription_reported_idx
PLAN="set enable_seqscan = off; explain (costs off) select exists (select 1 from public.billing_events ev where ev.ordering_key = 'sub_x' and ev.pipeline = 'stripe_v2'
      and ev.type = 'customer.subscription.updated' and ev.status = 'processed' and ev.error is null)"
[[ "$(q "$PLAN")" == *"$IDX"* ]] && ok "the reported lookup reads its own index ($IDX), never the whole events table" || bad "plan: $(q "$PLAN" | tr '\n' ' ')"
# building the index blocks writes to billing_events (the webhook's inserts) for the whole build, and lock_timeout bounds
# only the wait for the lock (CodeAnt nitpick on #687): the build runs under a statement_timeout of at most 5 seconds set
# in the file's transaction right before it, so a build that runs longer fails the file, changing nothing
IDXTO=$(python3 - "$F" <<'PY'
import re, sys
sql = re.sub(r'--[^\n]*', '', open(sys.argv[1]).read())
i = sql.find('create index if not exists billing_events_subscription_reported_idx')
sets = re.findall(r"set\s+local\s+statement_timeout\s*=\s*'(\d+)(ms|s)'", sql[:i])
print('none' if i < 0 or not sets else int(sets[-1][0]) * (1000 if sets[-1][1] == 's' else 1))
PY
)
[[ "$IDXTO" =~ ^[0-9]+$ ]] && [ "$IDXTO" -gt 0 ] && [ "$IDXTO" -le 5000 ] && ok "the index build runs under a statement_timeout of ${IDXTO} ms (at most 5 s), so webhook writes wait at most that long" \
  || bad "index build statement_timeout: $IDXTO"

# ---- server only (TEN-7): grants exactly as before; a signed-in person, even the business's own owner, is refused
ACL="select coalesce(array_to_string(proacl, ','), 'none') from pg_proc where oid = 'public.zella_billing_email_common(uuid)'::regprocedure"
[ "$(q "$ACL")" = "$ACL0" ] && [ "$ACL0" = "postgres=X/postgres,service_role=X/postgres" ] \
  && ok "grants exactly as before: service_role only, no anon, public or authenticated ($ACL0)" || bad "grants: before $ACL0, after $(q "$ACL")"
member "$BA" "${U}01" owner > /dev/null
OUT=$(as "${U}01" "select public.zella_billing_email_common('$BA')"); OUTB=$(as "${U}01" "select public.zella_billing_email_common('$BB')")
[[ "$OUT" == *"permission denied"* ]] && [[ "$OUTB" == *"permission denied"* ]] \
  && ok "a signed-in person can't call it, for their own business or another's" || bad "authenticated: $OUT / $OUTB"

# ---- C1: the invoice
invoice "$BA" in_a1; invoice "$BB" in_b1; invoice "$BC" in_c1; invoice "$BN" in_n1
[ "$(fact C1 autoPayOn "$BA")" = false ] && ok "C1: automatic payment off (send_invoice) says autoPayOn false" || bad "C1 A $(fact C1 autoPayOn "$BA")"
[ "$(fact C1 autoPayOn "$BB")" = true ] && ok "C1: automatic payment on (charge_automatically) says autoPayOn true" || bad "C1 B $(fact C1 autoPayOn "$BB")"
[ "$(fact C1 autoPayOn "$BC")" = true ] && ok "C1: a mode Stripe hasn't reported yet is on (Checkout charges automatically)" || bad "C1 C $(fact C1 autoPayOn "$BC")"
[ "$(fact C1 autoPayOn "$BN")" = absent ] && ok "C1: no Stripe subscription, no autoPayOn (never a guess)" || bad "C1 N $(fact C1 autoPayOn "$BN")"
invoice "$BU" in_u1
[ "$(fact C1 autoPayOn "$BU")|$(fact C1 autoPayUnknown "$BU")|$(fact C1 autoPayUnknown "$BB")" = "absent|true|absent" ] \
  && ok "C1: an applied update that recorded no mode: no autoPayOn, autoPayUnknown true (neutral wording, never a card charge)" \
  || bad "C1 U $(fact C1 autoPayOn "$BU")|$(fact C1 autoPayUnknown "$BU")|$(fact C1 autoPayUnknown "$BB")"
[ "$(fact C1 hasCard "$BA")|$(fact C1 card "$BA")" = "true|4242" ] && ok "C1 keeps the card facts (brand and last 4 only)" || bad "C1 card"

# ---- a reused subscription row (CodeAnt on #687, thread 4839467556): Checkout puts a new Stripe subscription on a
# cancelled business's row (zella_stripe_on_checkout_session_completed sets only external_subscription_id), so the
# old subscription's collection_method stays in metadata until the new one's customer.subscription.updated is applied.
# Until then the mode is the new subscription's, not reported yet: on (Checkout always charges automatically), never
# the old subscription's send_invoice
BR=$(mkbiz 'Test Returning Salon' 'America/Chicago'); industry "$BR" beauty-salon; plan "$BR" apex 3 > /dev/null
sub "$BR" cancelled send_invoice '2 days'
q "update public.subscriptions set external_subscription_id = 'sub_new_$BR', status = 'active', updated_at = now() where business_id = '$BR'" > /dev/null
invoice "$BR" in_r1
# the old subscription's send_invoice is taken off the row when the new subscription replaces it (the trigger
# zella_billing_mode_new_subscription, CodeAnt nitpick on #687), so no later read can take it for the new one's
[ "$(q "select coalesce(metadata ->> 'collection_method', 'removed') from public.subscriptions where business_id = '$BR'")|$(fact C1 autoPayOn "$BR")" = "removed|true" ] \
  && ok "a reused row: the old subscription's send_invoice is taken off the row, not the new one's mode; until Stripe reports it, autoPayOn is true" \
  || bad "reused row: $(q "select metadata ->> 'collection_method' from public.subscriptions where business_id = '$BR'")|$(fact C1 autoPayOn "$BR")"
# then Stripe reports the new subscription's own mode, charge_automatically, unlike the old one's send_invoice: its
# update writes the new mode and is applied, and the emails follow the new subscription (CodeAnt nitpick on #687: with
# the same mode on both, reading the old one would have passed)
q "update public.subscriptions set metadata = metadata || '{\"collection_method\":\"charge_automatically\"}' where business_id = '$BR'" > /dev/null
reported "sub_new_$BR"; invoice "$BR" in_r2
[ "$(fact C1 autoPayOn "$BR")" = true ] && ok "once the new subscription's update is applied, its own mode counts (charge_automatically, autoPayOn true; the old one was send_invoice)" || bad "reported new: $(fact C1 autoPayOn "$BR")"
# and a third subscription on the same row, reported as send_invoice after the second's charge_automatically: until its
# update is applied it is on (not the second's mode by chance: the same as before), then off
q "update public.subscriptions set external_subscription_id = 'sub_third_$BR', updated_at = now() where business_id = '$BR'" > /dev/null
q "update public.subscriptions set metadata = metadata || '{\"collection_method\":\"send_invoice\"}' where business_id = '$BR'" > /dev/null
invoice "$BR" in_r3
[ "$(fact C1 autoPayOn "$BR")" = true ] && ok "a third subscription whose send_invoice is recorded but whose update isn't applied yet: still on (not reported)" || bad "third, unreported: $(fact C1 autoPayOn "$BR")"
reported "sub_third_$BR"; invoice "$BR" in_r4
[ "$(fact C1 autoPayOn "$BR")" = false ] && ok "once the third subscription's update is applied, its send_invoice counts (autoPayOn false)" || bad "third, reported: $(fact C1 autoPayOn "$BR")"
# a fourth subscription on the same row whose customer.subscription.updated is applied by a handler that records no
# mode (one before owner-pay's, CodeAnt nitpick on #687): the update leaves metadata as it was, so the third
# subscription's send_invoice would be read as the fourth's. The mode is the fourth's only if it was recorded for it:
# here it was not, so the mode is not known (no autoPayOn, autoPayUnknown true: neutral words), never the third's "off"
q "update public.subscriptions set external_subscription_id = 'sub_fourth_$BR', updated_at = now() where business_id = '$BR'" > /dev/null
reported "sub_fourth_$BR"; invoice "$BR" in_r5
[ "$(fact C1 autoPayOn "$BR")|$(fact C1 autoPayUnknown "$BR")" = "absent|true" ] \
  && ok "a fourth subscription whose applied update recorded no mode: not known (neutral wording), never the third's send_invoice" \
  || bad "fourth, applied without a mode: $(fact C1 autoPayOn "$BR")|$(fact C1 autoPayUnknown "$BR")"
# and when Stripe then reports the fourth subscription's own mode with the same value the third had (send_invoice),
# it counts: the mode recorded for the fourth subscription, not a value left behind
q "update public.subscriptions set metadata = metadata || '{\"collection_method\":\"send_invoice\"}' where business_id = '$BR'" > /dev/null
reported "sub_fourth_$BR"; invoice "$BR" in_r6
[ "$(fact C1 autoPayOn "$BR")|$(fact C1 autoPayUnknown "$BR")" = "false|absent" ] \
  && ok "once the fourth subscription's own mode is recorded (send_invoice, the same as the third's), it counts: autoPayOn false" \
  || bad "fourth, recorded: $(fact C1 autoPayOn "$BR")|$(fact C1 autoPayUnknown "$BR")"

# the trigger's exact rule (backend review on #687): in an update that changes the subscription id, a mode left at the
# value it had is removed, written again unchanged included (a BEFORE trigger can't tell the two apart); a different
# value written in the same statement is kept
BS=$(mkbiz 'Test Switch Salon' 'America/Chicago'); industry "$BS" beauty-salon; plan "$BS" apex 3 > /dev/null
sub "$BS" cancelled charge_automatically '2 days'
cmode() { q "select coalesce(metadata ->> 'collection_method', 'removed') from public.subscriptions where business_id = '$BS'"; }
q "update public.subscriptions set external_subscription_id = 'sub_s2_$BS', metadata = metadata || '{\"collection_method\":\"charge_automatically\"}' where business_id = '$BS'" > /dev/null
M_SAME=$(cmode)
q "update public.subscriptions set metadata = metadata || '{\"collection_method\":\"charge_automatically\"}' where business_id = '$BS'" > /dev/null
q "update public.subscriptions set external_subscription_id = 'sub_s3_$BS', metadata = metadata || '{\"collection_method\":\"send_invoice\"}' where business_id = '$BS'" > /dev/null
M_DIFF=$(cmode)
q "update public.subscriptions set metadata = metadata || '{\"collection_method\":\"send_invoice\"}', updated_at = now() where business_id = '$BS'" > /dev/null
M_KEEP=$(cmode)
[ "$M_SAME|$M_DIFF|$M_KEEP" = "removed|send_invoice|send_invoice" ] \
  && ok "the trigger's rule: a new id with the mode written again unchanged removes it; with a different mode keeps it; no new id, no change" \
  || bad "trigger rule: same $M_SAME, different $M_DIFF, no id change $M_KEEP"

# ---- B1: renewal soon (the sweep, 3 days before)
q "select public.zella_billing_email_sweep()" > /dev/null
[ "$(fact B1 autoPayOn "$BA")|$(fact B1 autoPayOn "$BB")" = "false|true" ] && ok "B1: renewal notice carries autoPayOn from the subscription (off, on)" \
  || bad "B1 $(fact B1 autoPayOn "$BA")|$(fact B1 autoPayOn "$BB")"

# ---- each email's autoPayOn is its own business's (TEN-7): every C1 and B1 of the three Stripe businesses matches its
# own subscription, the two values both occur (no business's mode leaks into another's email), and EVERY business has
# both codes (CodeAnt nitpick on #687: three distinct businesses alone passed with one business's B1 missing)
XB="select count(*) filter (where (i.data ->> 'autoPayOn')::boolean is distinct from (coalesce(s.metadata ->> 'collection_method', 'charge_automatically') <> 'send_invoice'))
            || '|' || count(distinct i.business_id) || '|' || count(distinct i.data ->> 'autoPayOn') || '|' || count(distinct (i.business_id, i.code))
       from public.billing_email_intents i join public.subscriptions s on s.business_id = i.business_id and s.provider = 'stripe'
      where i.code in ('C1', 'B1') and i.business_id in ('$BA', '$BB', '$BC') and i.created_at >= (select min(created_at) from public.billing_email_intents where data ? 'autoPayOn')"
[ "$(q "$XB")" = "0|3|2|6" ] \
  && ok "every C1 and B1 carries its own business's mode, and each of the 3 businesses (different modes) has both" || bad "cross business: $(q "$XB"); $(q "select business_id, code, data ->> 'autoPayOn' from public.billing_email_intents where code in ('C1','B1')")"
# the check itself: with one business's B1 gone (in a transaction rolled back) it no longer passes
[ "$(q "begin; delete from public.billing_email_intents where business_id = '$BC' and code = 'B1'; $XB; rollback;" | grep -E '^[0-9]+\|' | head -1)" = "0|3|2|5" ] \
  && ok "the check fails when one business lacks one of the two codes" || bad "the every-business check did not see a missing B1: $(q "begin; delete from public.billing_email_intents where business_id = '$BC' and code = 'B1'; $XB; rollback;")"

# ---- A2: trial started (made from Stripe's event: the subscription becomes trial after pending_payment)
q "update public.subscriptions set status = 'pending_payment' where business_id in ('$BA', '$BB')" > /dev/null
q "update public.subscriptions set status = 'trial', trial_end_at = now() + interval '14 days' where business_id in ('$BA', '$BB')" > /dev/null
[ "$(fact A2 autoPayOn "$BA")|$(fact A2 autoPayOn "$BB")" = "false|true" ] && ok "A2: trial started carries autoPayOn from the subscription (off, on)" \
  || bad "A2 $(fact A2 autoPayOn "$BA")|$(fact A2 autoPayOn "$BB")"

# ---- A3: trial ending
q "update public.subscriptions set status = 'trial' , trial_end_at = now() + interval '2 days' where business_id in ('$BA', '$BB')" > /dev/null
q "select public.zella_billing_email_sweep()" > /dev/null
[ "$(fact A3 autoPayOn "$BA")|$(fact A3 autoPayOn "$BB")" = "false|true" ] && ok "A3: trial ending carries autoPayOn from the subscription (off, on)" \
  || bad "A3 $(fact A3 autoPayOn "$BA")|$(fact A3 autoPayOn "$BB")"

# ---- an email's own value wins (H1 reports the owner's switch as it was asked)
q "select public.zella_billing_email('$BA', 'H1', 'probe', '1', '{\"autoPayOn\": true}')" > /dev/null
[ "$(fact H1 autoPayOn "$BA")" = true ] && ok "an email's own autoPayOn still wins over the subscription's (H1)" || bad "H1 $(fact H1 autoPayOn "$BA")"

if ! zown_now; then
# ---- drift and rollback
q "begin; create or replace function public.zella_billing_email_common(p_business_id uuid) returns jsonb language sql stable as \$\$ select '{}'::jsonb \$\$; commit" > /dev/null
D1=$(md)
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && [ "$(md)" = "$D1" ] && ok "a drifted version is refused, nothing changed (DB-3)" || bad "drift apply"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(md)" = "$D1" ] && ok "rollback refuses a drifted version, nothing changed" || bad "drift rollback"
# put the version before back from this file's archive, then this file's version over it
q "$(q "select definition from public.zella_function_archive where migration = 'zella_billing_email_autopay' and signature = 'public.zella_billing_email_common(uuid)'")" > /dev/null
[ "$(md)" = "$M0" ] && "${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)" = "$M1" ] && ok "(set up) the archived version and then this file's version back" || bad "restore setup $(md)"
# a missing archive row is refused with a stable code, changing nothing (backend review on #687)
q "update public.zella_function_archive set migration = 'zella_billing_email_autopay_hidden' where migration = 'zella_billing_email_autopay'" > /dev/null
OUT=$("${P[@]}" -f "$RB" 2>&1)
[[ "$OUT" == *ROLLBACK_ARCHIVE_MISSING* ]] && [ "$(md)" = "$M1" ] && ok "rollback with no archived version: ROLLBACK_ARCHIVE_MISSING, nothing changed" || bad "missing archive: $(grep -m1 ERROR <<< "$OUT")"
q "update public.zella_function_archive set migration = 'zella_billing_email_autopay' where migration = 'zella_billing_email_autopay_hidden'" > /dev/null
# a tampered archive row is refused before anything runs (tenant review on #687): an extra statement after the definition
# would leave the function itself exactly right, so only a check of the archived text before it runs catches it
AW="where migration = 'zella_billing_email_autopay' and signature = 'public.zella_billing_email_common(uuid)'"
q "update public.zella_function_archive set definition = definition || '; grant execute on function public.zella_billing_email_common(uuid) to authenticated' $AW" > /dev/null
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(md)" = "$M1" ] && [ "$(q "$ACL")" = "$ACL0" ] \
  && ok "rollback refuses an archived text that isn't email fixes' version, running none of it" || bad "tampered archive: $(md) $(q "$ACL")"
q "update public.zella_function_archive set definition = replace(definition, '; grant execute on function public.zella_billing_email_common(uuid) to authenticated', '') $AW" > /dev/null
q "revoke execute on function public.zella_billing_email_common(uuid) from authenticated" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(md)" = "$M0" ] && [ "$(snapshot)" = "$BEFORE" ] && ok "rollback restores the state before exactly (DB-4)" || bad "rollback $(rollback_err zella_billing_email_autopay)"
[ -z "$(q "select to_regclass('public.$IDX')")" ] && ok "rollback drops the index" || bad "index left after the rollback"
[ "$(q "$TRG")|$(q "select count(*) from pg_proc where proname = 'zella_billing_mode_new_subscription'")" = "0|0" ] \
  && ok "rollback drops the trigger and its function" || bad "after rollback: trigger $(q "$TRG"), function $(q "select count(*) from pg_proc where proname = 'zella_billing_mode_new_subscription'")"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(snapshot)" = "$BEFORE" ] && ok "rollback again changes nothing" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)" = "$M1" ] && ok "applies again after the rollback" || bad "reapply"
# the trigger function is this file's own (DB-3): a changed one is refused by the file and by the rollback, changing nothing
TF="'public.zella_billing_mode_new_subscription()'::regprocedure"
TDEF=$(q "select pg_get_functiondef($TF)"); T1=$(q "select md5(pg_get_functiondef($TF))")
q "create or replace function public.zella_billing_mode_new_subscription() returns trigger language plpgsql as \$\$ begin return new; end \$\$" > /dev/null
TD=$(q "select md5(pg_get_functiondef($TF))")
OUT=$("${P[@]}" -f "$F" 2>&1); OUTR=$("${P[@]}" -f "$RB" 2>&1)
[[ "$OUT" == *VERSION_MISMATCH*zella_billing_mode_new_subscription* ]] && [[ "$OUTR" == *ROLLBACK_DRIFT*zella_billing_mode_new_subscription* ]] \
  && [ "$(q "select md5(pg_get_functiondef($TF))")|$(md)|$(q "$TRG")" = "$TD|$M1|1" ] \
  && ok "a changed trigger function is refused by the file and by the rollback, nothing changed" || bad "trigger drift: $(grep -m1 ERROR <<< "$OUT") / $(grep -m1 ERROR <<< "$OUTR")"
q "$TDEF" > /dev/null
[ "$(q "select md5(pg_get_functiondef($TF))")" = "$T1" ] && "${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(snapshot)" = "$BEFORE" ] \
  && ok "(set up) this file's trigger function back; the rollback then restores the state before exactly" || bad "restore after trigger drift"

"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)" = "$M1" ] || bad "(set up) apply before the lock check: $(md)"
# ---- lock tests, synchronized on the locks themselves and never on time: no sleep anywhere. A controller session (fed
# through a FIFO) holds an advisory lock; the session under test is blocked on it with no timer; each wait is one SQL loop
# over pg_locks (pg_stat_clear_snapshot on every look; run-unique application names), at most 10 seconds
LK_K=$(( (RANDOM << 15) | RANDOM )); CTL_APP=zab_ctl_$ZSFX; LK_APP=zab_hold_$ZSFX; LK_RUN=zab_ddl_$ZSFX; RD_APP=zab_read_$ZSFX
LOCKS_OF() { echo "select 1 from pg_locks l join pg_stat_activity a on a.pid = l.pid where a.datname = current_database() and a.application_name = '$1' and $2"; }
waitfor() {   # SQL condition, what is awaited: one statement that loops, no sleep, at most 10 seconds
  q "do \$w\$ declare t0 timestamptz := clock_timestamp(); begin loop perform pg_stat_clear_snapshot(); exit when exists ($1);
       if clock_timestamp() > t0 + interval '10 seconds' then raise exception 'WAIT_TIMEOUT'; end if; end loop; end \$w\$" > /dev/null 2>&1; }
ms() { date +%s%3N; }
ctl_start() { LK_FIFO=$(mktemp -u); mkfifo "$LK_FIFO"; PGAPPNAME=$CTL_APP "${P[@]}" < "$LK_FIFO" > /dev/null 2>&1 & CTL_PID=$!; exec {LK_FD}> "$LK_FIFO"; }
ctl() { echo "$1" >&"$LK_FD"; }
ctl_stop() { exec {LK_FD}>&-; wait "$CTL_PID" 2> /dev/null; rm -f "$LK_FIFO"; }

# ---- one lock order (PR #742): the file and its rollback take zella_schema_change first, then zella_billing_chain. With
# the schema change lock held elsewhere, each of them waits for it before taking anything else, then goes on
order() { grep -o "pg_advisory_xact_lock(hashtextextended('zella_[a-z_]*'" "$1" | grep -o "zella_[a-z_]*" | tr '\n' ' '; }
[ "$(order "$F")" = "zella_schema_change zella_billing_chain " ] && [ "$(order "$RB")" = "zella_schema_change zella_billing_chain " ] \
  && python3 "$REPO/sql/rollback/validate.py" --lock "$F" && python3 "$REPO/sql/rollback/validate.py" --lock "$RB" \
  && ok "the file and its rollback take zella_schema_change, then zella_billing_chain (one lock order)" || bad "lock order: file '$(order "$F")', rollback '$(order "$RB")'"
ctl_start; ctl "select pg_advisory_lock(hashtextextended('zella_schema_change', 0));"
waitfor "$(LOCKS_OF "$CTL_APP" "l.locktype = 'advisory' and l.granted")"; SC_HELD=$?
sc_try() {   # file, expected md5 after it: it must wait on the schema change lock, holding no lock of its own, then finish
  local out=$(mktemp) w held
  ( PGAPPNAME=$LK_RUN timeout 60 "${P[@]}" -f "$1" > "$out" 2>&1; echo "rc $?" >> "$out" ) & local pid=$!
  waitfor "$(LOCKS_OF "$LK_RUN" "l.locktype = 'advisory' and not l.granted")"; w=$?
  held=$(q "select pg_stat_clear_snapshot(); select count(*) from pg_locks l join pg_stat_activity a on a.pid = l.pid where a.application_name = '$LK_RUN' and l.locktype = 'advisory' and l.granted" | tail -1)
  ctl "select pg_advisory_unlock(hashtextextended('zella_schema_change', 0));"; wait "$pid"
  ctl "select pg_advisory_lock(hashtextextended('zella_schema_change', 0));"
  [ "$w" = 0 ] && [ "$held" = 0 ] && grep -qx 'rc 0' "$out" && [ "$(md)" = "$2" ]; local r=$?
  [ $r = 0 ] || echo "waited $w, held $held, $(grep -m1 -E 'ERROR|rc' "$out"), $(md)"; rm -f "$out"; return $r; }
OUT=""; OUT2=""; OUT=$(sc_try "$RB" "$M0") && OUT2=$(sc_try "$F" "$M1") && [ "$SC_HELD" = 0 ] \
  && ok "with the schema change lock held elsewhere, the rollback and the file each wait for it first, then run" || bad "schema change lock: held $SC_HELD; $OUT $OUT2"
ctl "select pg_advisory_unlock_all();"; ctl_stop

# ---- the trigger DDL waits at most 2 seconds for subscriptions (AI-12, backend review on #687; the value of the other
# call-path files): the call gate reads subscriptions on every call (sql/zella_call_limits.sql). The file uses CREATE OR
# REPLACE TRIGGER (SHARE ROW EXCLUSIVE, never ACCESS EXCLUSIVE), so while it waits behind a webhook's open update the
# call gate's reads go on; the rollback's DROP TRIGGER takes ACCESS EXCLUSIVE, at most 2 seconds. With a session holding
# an update on a subscriptions row: the file and the rollback each fail with a lock timeout after 2 to 4 seconds,
# changing nothing, and a read of subscriptions during the file's wait goes through at once
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)|$(q "$TRG")" = "$M1|1" ] || bad "(set up) the file applied before the lock wait: $(md) $(q "$TRG")"
SL=$(snapshot)
ctl_start; ctl "select pg_advisory_lock($LK_K);"
waitfor "$(LOCKS_OF "$CTL_APP" "l.locktype = 'advisory' and l.granted")"
PGAPPNAME=$LK_APP "${P[@]}" -c "begin; update public.subscriptions set updated_at = updated_at where business_id = '$BA'; select pg_advisory_xact_lock_shared($LK_K); commit" > /dev/null 2>&1 & LK_PID=$!
waitfor "$(LOCKS_OF "$LK_APP" "l.locktype = 'advisory' and not l.granted")" \
  && waitfor "$(LOCKS_OF "$LK_APP" "l.relation = 'public.subscriptions'::regclass and l.mode = 'RowExclusiveLock' and l.granted")"; HELD=$?
lk_try() {   # file: its output, then "took <ms>" (a 20 second cap; the holder waits for the controller, not a timer)
  local t0 out; t0=$(ms); out=$(PGAPPNAME=$LK_RUN timeout 20 "${P[@]}" -f "$1" 2>&1); echo "$out"; echo "took $(( $(ms) - t0 ))"; }
in_window() { local t; t=$(tail -1 <<< "$1" | grep -o '[0-9]*$'); [ -n "$t" ] && [ "$t" -ge 1900 ] && [ "$t" -le 4000 ]; }
OUTR=$(lk_try "$RB")
# the file, in the background: while it waits on subscriptions, a read of subscriptions (as the call gate makes) must not
# wait behind it
AO=$(mktemp); ( lk_try "$F" > "$AO" ) & APID=$!
waitfor "$(LOCKS_OF "$LK_RUN" "l.relation = 'public.subscriptions'::regclass and not l.granted")"; AW=$?
RD=$(PGAPPNAME=$RD_APP "${P[@]}" -c "set lock_timeout = '1s'" -c "select count(*) from public.subscriptions" 2>&1)
wait "$APID"; OUTA=$(cat "$AO"); rm -f "$AO"
HOLDING=$(q "select pg_stat_clear_snapshot(); select count(*) from pg_stat_activity where application_name = '$LK_APP'" | tail -1)
[ "$HELD" = 0 ] && [ "$HOLDING" = 1 ] && [[ "$OUTR" == *"lock timeout"* ]] && [[ "$OUTA" == *"lock timeout"* ]] && in_window "$OUTR" && in_window "$OUTA" \
  && [ "$(md)|$(q "$TRG")" = "$M1|1" ] && [ "$(snapshot)" = "$SL" ] \
  && ok "with an update held on subscriptions, the rollback and the file each fail with a lock timeout after 2 to 4 seconds, changing nothing (AI-12)" \
  || bad "lock wait: held $HELD, holder there $HOLDING; rollback: $(grep -m1 ERROR <<< "$OUTR") $(tail -1 <<< "$OUTR"); file: $(grep -m1 ERROR <<< "$OUTA") $(tail -1 <<< "$OUTA"); $(md) $(q "$TRG")"
[ "$AW" = 0 ] && [[ "$RD" =~ ^[0-9]+$ ]] && ok "while the file waits behind that update, a read of subscriptions goes through (the call gate never waits for it)" \
  || bad "read during the file's wait: file seen waiting $AW; read: $RD"
ctl "select pg_advisory_unlock($LK_K);"; wait "$LK_PID" 2> /dev/null; ctl_stop
q "select count(pg_terminate_backend(pid)) from pg_stat_activity where application_name in ('$LK_APP', '$LK_RUN', '$RD_APP')" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(snapshot)" = "$BEFORE" ] && "${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)|$(q "$TRG")" = "$M1|1" ] \
  && ok "once the update ends, the rollback restores the state before exactly and the file applies again" || bad "after the lock check: $(md) $(q "$TRG")"
fi
loc_done
