#!/usr/bin/env bash
# The two billing migrations on main, applied in the owner's order (owner decision, 4 Dec 2026): first
# sql/zella_stripe_owner_pay.sql (card payment at sign-up), then sql/zella_pack_90_days.sql (packs last 90 days). Both
# change zella_stripe_on_payment_intent_succeeded; zella_pack_90_days.sql builds on owner-pay's version of it.
#   - production's state (tests/lib/build_live.sh), then the chain: zella_stripe_embedded_checkout (owner-pay needs it),
#     zella_stripe_owner_pay, zella_rollover_minutes_cap, zella_pack_90_days; each applied twice, the second changes
#     nothing (DB-2)
#   - the wrong order is refused with nothing changed: zella_pack_90_days.sql before owner-pay (DB-3)
#   - re-running owner-pay over pack_90_days, and owner-pay's rollback while pack_90_days is applied, are refused
#   - rollback, newest first: pack_90_days restores owner-pay's function byte for byte (md5 checked), then the cap,
#     owner-pay and the embedded checkout rollbacks bring back production's state exactly (DB-4, NN-10)
#   - drift in the shared function is refused by both the file and its rollback
#   - behavior: a sign-up payment with an add on pack grants exactly what owner-pay alone grants; a pack bought with the
#     saved card is carried across billing-period boundaries until 90 days after purchase, used until then, and gone after
# Isolated server only (tests/lib/isolated_guard.sh); never production (QA-1). Fake businesses only (SEC-4). No Stripe
# call. Every database it creates has this run's name and is dropped at the end.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
. "$REPO/tests/stripe_pipeline/lib.sh"            # q, as_user, zf_* helpers, the isolated guard
. "$REPO/tests/billing_migration_order/flows.sh"
BASE=${ZT_DB:-zbmo_$$}
for d in "$BASE" "${BASE}_w" "${BASE}_r" "${BASE}_d" "${BASE}_op"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$d" || exit 1; done
passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }
dropdb_() { "${P[@]}" -d postgres -c "select pg_terminate_backend(pid) from pg_stat_activity where datname = '$1' and pid <> pg_backend_pid()" > /dev/null; "${P[@]}" -d postgres -c "drop database if exists \"$1\"" > /dev/null 2>&1; }
finish() { for d in "$BASE" "${BASE}_w" "${BASE}_r" "${BASE}_d" "${BASE}_op"; do dropdb_ "$d"; done; }
trap finish EXIT
clone() { dropdb_ "$1"; "${P[@]}" -d postgres -c "create database \"$1\" template \"$2\"" > /dev/null || { echo "FAIL copy $2 to $1"; exit 1; }; }

S=$REPO/sql; R=$REPO/sql/rollback
EMB=$S/zella_stripe_embedded_checkout.sql; OP=$S/zella_stripe_owner_pay.sql; CAP=$S/zella_rollover_minutes_cap.sql; PK=$S/zella_pack_90_days.sql
EMB_RB=$R/zella_stripe_embedded_checkout_rollback.sql; OP_RB=$R/zella_stripe_owner_pay_rollback.sql; CAP_RB=$R/zella_rollover_minutes_cap_rollback.sql; PK_RB=$R/zella_pack_90_days_rollback.sql
PIS='public.zella_stripe_on_payment_intent_succeeded(billing_events,jsonb)'
PIS_PROD=e7a39b17547fe5eefda25aa12c7fc0d2    # production's
PIS_OP=aa9d3e91554cb0a8286017c849a982c1      # after sql/zella_stripe_owner_pay.sql
PIS_BOTH=ae20513290c73158f4bf1f822edcc29f    # after sql/zella_pack_90_days.sql on top of it

run() { "${P[@]}" -d "$DB" -f "$1" 2>&1; }                                     # psql's output and errors
errof() { run "$1" | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p' | head -1; }     # the code a file refuses with
pisdef() { q "select md5(pg_get_functiondef('$PIS'::regprocedure))"; }
# the database's structure, exactly: sql/live/fingerprint.sql (functions, columns, triggers, policies, indexes), every
# public function's exact text, owner and privileges (as a set: a rollback may grant them back in another order), trigger and constraint definitions, and the function archive
fp() {
  { "${P[@]}" -d "$DB" -f "$REPO/sql/live/fingerprint.sql"
    q "select p.oid::regprocedure::text || md5(pg_get_functiondef(p.oid)) || p.proowner::regrole::text || coalesce((select string_agg(a::text, ',' order by a::text) from unnest(p.proacl) a), '')
         from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' order by 1"
    q "select pg_get_triggerdef(t.oid) from pg_trigger t join pg_class c on c.oid = t.tgrelid join pg_namespace n on n.oid = c.relnamespace
        where not t.tgisinternal and n.nspname = 'public' order by 1"
    q "select conrelid::regclass::text || conname || pg_get_constraintdef(oid) from pg_constraint where connamespace = 'public'::regnamespace order by 1"
    q "select migration || signature || definition_md5 from public.zella_function_archive order by 1"; } | md5sum | cut -c1-32
}

# ---------------------------------------------------------------- production, and the wrong order on a copy
DB=$BASE
"$REPO/tests/lib/build_live.sh" "$BASE" || { bad "build production's state"; exit 1; }
[ "$(pisdef)" = $PIS_PROD ] && ok "production's state: zella_stripe_on_payment_intent_succeeded is the version both files were written against" || bad "production's function: $(pisdef)"
PROD=$(fp)

clone "${BASE}_w" "$BASE"; DB=${BASE}_w
[ "$(errof "$PK")" = VERSION_MISMATCH ] && [[ "$(run "$PK")" == *'apply sql/zella_stripe_owner_pay.sql first'* ]] && [ "$(fp)" = "$PROD" ] \
  && ok "pack_90_days on production's state is refused (VERSION_MISMATCH: apply sql/zella_stripe_owner_pay.sql first); nothing changed" || bad "pack_90_days on production: $(run "$PK" | grep -m1 ERROR)"
run "$EMB" > /dev/null; run "$CAP" > /dev/null; W=$(fp)
[ "$(errof "$PK")" = VERSION_MISMATCH ] && [[ "$(run "$PK")" == *'apply sql/zella_stripe_owner_pay.sql first'* ]] && [ "$(fp)" = "$W" ] && [ "$(pisdef)" = $PIS_PROD ] \
  && ok "pack_90_days before owner-pay (the rollover cap already applied) is refused with the same clear message; nothing changed" || bad "wrong order: $(run "$PK" | grep -m1 ERROR)"
run "$OP" > /dev/null && run "$PK" > /dev/null && [ "$(pisdef)" = $PIS_BOTH ] && ok "on that same copy, once owner-pay is applied, pack_90_days applies" || bad "after the refusal: $(run "$PK" | grep -m1 ERROR)"
dropdb_ "${BASE}_w"

# ---------------------------------------------------------------- the owner's order, each file twice
DB=$BASE
run "$EMB" > /dev/null && ok "zella_stripe_embedded_checkout.sql applies (owner-pay needs it)" || bad "embedded checkout: $(run "$EMB" | grep -m1 ERROR)"
S_EMB=$(fp)
run "$OP" > /dev/null && [ "$(pisdef)" = $PIS_OP ] && ok "1. zella_stripe_owner_pay.sql applies" || bad "owner-pay: $(run "$OP" | grep -m1 ERROR)"
S_OP=$(fp)
run "$OP" > /dev/null && [ "$(fp)" = "$S_OP" ] && ok "owner-pay applied twice changes nothing" || bad "owner-pay twice"
clone "${BASE}_op" "$BASE"   # owner-pay alone, for the behavior comparison below
run "$CAP" > /dev/null && ok "zella_rollover_minutes_cap.sql applies (pack_90_days needs it)" || bad "cap: $(run "$CAP" | grep -m1 ERROR)"
S_CAP=$(fp)
run "$PK" > /dev/null && ok "2. zella_pack_90_days.sql applies after owner-pay" || bad "pack_90_days after owner-pay: $(run "$PK" | grep -m1 ERROR)"
S_PK=$(fp)
run "$PK" > /dev/null && [ "$(fp)" = "$S_PK" ] && ok "pack_90_days applied twice changes nothing" || bad "pack_90_days twice"
D=$(q "select pg_get_functiondef('$PIS'::regprocedure)")
[ "$(pisdef)" = $PIS_BOTH ] && [[ "$D" == *"BINDING: pack payment % has no link to its purchase"* ]] && [[ "$D" == *"p.quantity, (p.purchased_at + interval '90 days') /* P9 */);"* ]] && [[ "$D" == *"available until ' || to_char((p.purchased_at + interval '90 days') /* P9 */ at time zone"* ]] \
  && [ "$(grep -o "per.period_end" <<< "$D" | wc -l)" = 0 ] \
  && ok "the shared function keeps owner-pay's change (a pack payment with no link is held) and has the 90-day end in both places" || bad "combined function: $(pisdef)"
[ "$(q "select definition_md5 from public.zella_function_archive where migration = 'zella_pack_90_days' and signature = '$PIS'")" = $PIS_OP ] \
  && ok "pack_90_days archived owner-pay's version of it (what its rollback restores)" || bad "archive"
[ "$(errof "$OP")" = VERSION_MISMATCH ] && [ "$(fp)" = "$S_PK" ] && ok "re-running owner-pay over pack_90_days is refused (VERSION_MISMATCH); nothing changed" || bad "owner-pay rerun: $(run "$OP" | grep -m1 ERROR)"
[ "$(errof "$OP_RB")" = ROLLBACK_DRIFT ] && [ "$(fp)" = "$S_PK" ] && ok "owner-pay's rollback while pack_90_days is applied is refused (ROLLBACK_DRIFT); nothing changed" || bad "owner-pay rollback early: $(run "$OP_RB" | grep -m1 ERROR)"

# ---------------------------------------------------------------- rollback, newest first (on a copy without business data)
clone "${BASE}_r" "$BASE"; DB=${BASE}_r
OPDEF=$("${P[@]}" -d "${BASE}_op" -c "select pg_get_functiondef('$PIS'::regprocedure)")
run "$PK_RB" > /dev/null && [ "$(pisdef)" = $PIS_OP ] && [ "$(q "select pg_get_functiondef('$PIS'::regprocedure)")" = "$OPDEF" ] && [ "$(fp)" = "$S_CAP" ] \
  && ok "pack_90_days' rollback restores owner-pay's function byte for byte (md5 $PIS_OP) and the state before it exactly" || bad "pack_90_days rollback: $(run "$PK_RB" | grep -m1 ERROR)"
run "$PK_RB" > /dev/null && [ "$(fp)" = "$S_CAP" ] && ok "pack_90_days' rollback runs twice" || bad "pack_90_days rollback twice"
run "$PK" > /dev/null && [ "$(fp)" = "$S_PK" ] && run "$PK_RB" > /dev/null && [ "$(fp)" = "$S_CAP" ] && ok "pack_90_days applies again after its rollback, and rolls back again, to the same states" || bad "re-apply cycle"
run "$CAP_RB" > /dev/null && [ "$(fp)" = "$S_OP" ] && ok "the cap's rollback brings back owner-pay alone exactly" || bad "cap rollback: $(run "$CAP_RB" | grep -m1 ERROR)"
run "$OP_RB" > /dev/null && [ "$(pisdef)" = $PIS_PROD ] && [ "$(fp)" = "$S_EMB" ] && ok "then owner-pay's rollback restores production's function and the state before owner-pay exactly" || bad "owner-pay rollback: $(run "$OP_RB" | grep -m1 ERROR)"
run "$OP_RB" > /dev/null && [ "$(fp)" = "$S_EMB" ] && ok "owner-pay's rollback runs twice" || bad "owner-pay rollback twice"
run "$EMB_RB" > /dev/null && [ "$(fp)" = "$PROD" ] && ok "and the embedded checkout's rollback brings back production's state exactly" || bad "embedded rollback: $(run "$EMB_RB" | grep -m1 ERROR)"
dropdb_ "${BASE}_r"

# ---------------------------------------------------------------- drift in the shared function (on a copy)
clone "${BASE}_d" "$BASE"; DB=${BASE}_d
q "do \$\$ begin execute replace(pg_get_functiondef('$PIS'::regprocedure), 'AS \$function\$', 'AS \$function\$ '); end \$\$" > /dev/null
DR=$(fp)
[ "$(errof "$PK")" = VERSION_MISMATCH ] && [ "$(errof "$PK_RB")" = ROLLBACK_DRIFT ] && [ "$(fp)" = "$DR" ] && ok "a changed payment_intent_succeeded: pack_90_days refuses (VERSION_MISMATCH), its rollback refuses (ROLLBACK_DRIFT), nothing changed" || bad "drift"
dropdb_ "${BASE}_d"

# ---------------------------------------------------------------- behavior: a sign-up payment grants what owner-pay grants
DB=${BASE}_op; bo=$(bmo_signup op minutes_100); WANT=$(bmo_signup_summary "$bo")
DB=$BASE; bb=$(bmo_signup both minutes_100); GOT=$(bmo_signup_summary "$bb")
[ "$WANT" = "active | paid | emails:buffer:10:0:period_end,emails:plan:200:0:period_end,minutes:pack:100:0:period_end,minutes:plan:500:0:period_end,texts:buffer:10:0:period_end,texts:plan:200:0:period_end | checkout_addon:granted:minutes:100:2900 | 1:27800 | 4:0" ] \
  && ok "owner-pay alone: the sign-up payment activates the plan, grants its balances and the add on pack, one bound payment, a balanced ledger" || bad "owner-pay sign-up: $WANT"
[ "$GOT" = "$WANT" ] && ok "with pack_90_days applied after it, the same sign-up payment grants exactly the same" || bad "sign-up differs: $GOT"
# owner-pay's own change to the shared function still holds: a pack payment with no link is held for a person
pi() { echo "{\"id\": \"$1\", \"object\": \"payment_intent\", \"status\": \"succeeded\", \"amount\": 2900, \"currency\": \"usd\", \"customer\": \"cus_both\", \"livemode\": false$2}"; }
[ "$(zf_apply evt_nolink payment_intent.succeeded "$(pi pi_nolink ", \"metadata\": {\"purchase_id\": \"$(q "select gen_random_uuid()")\"}")")" = quarantined ] \
  && [ "$(q "select error from public.billing_events where external_event_id = 'evt_nolink'")" = "quarantined: pack payment pi_nolink has no link to its purchase" ] \
  && ok "a pack payment with no link to its purchase is still held (BINDING), as owner-pay made it" || bad "no link: $(q "select status || ' ' || coalesce(error, '') from public.billing_events where external_event_id = 'evt_nolink'")"
[ "$(zf_apply evt_plainpi payment_intent.succeeded "$(pi pi_plain "")")" = ignored ] && ok "a plan invoice's payment is still left to invoice.paid" || bad "plain payment"

# ---------------------------------------------------------------- behavior: a pack bought, across billing periods, 90 days
pid=$(bmo_pack_buy "$bb" pk minutes_100)
[ "$(q "select status from public.pack_purchases where id = '$pid'")" = granted ] && ok "a pack bought with the saved card is granted by payment_intent.succeeded" || bad "pack buy: $(q "select status || ' ' || coalesce(error, '') from public.billing_events where external_event_id = 'evt_pi_pk'")"
END90=$(q "select purchased_at + interval '90 days' from public.pack_purchases where id = '$pid'")
[ "$(q "select count(*) filter (where expires_at = '$END90') || '/' || count(*) from public.allowance_buckets where pack_purchase_id = '$pid'")" = 1/1 ] \
  && [ "$(q "select count(*) from public.staff_notifications where business_id = '$bb' and body = '100 minutes added, available until ' || to_char(timestamptz '$END90' at time zone 'UTC', 'FMMonth FMDD') || '.'")" -ge 1 ] \
  && ok "it ends 90 days after purchase, and the owner's notice says that date" || bad "pack end: $(q "select expires_at from public.allowance_buckets where pack_purchase_id = '$pid'")"
# opens the business's billing periods one month at a time until one starts after the pack's end
n=0
while [ "$(q "select max(period_start) <= '$END90' from public.billing_periods where business_id = '$bb'")" = t ]; do
  n=$((n + 1)); [ $n -gt 6 ] && break
  q "update public.subscriptions s set current_period_start = x.e, current_period_end = x.e + interval '1 month'
       from (select max(period_end) e from public.billing_periods where business_id = '$bb') x where s.business_id = '$bb';
     select public.zella_billing_open_period('$bb', (select current_period_start + interval '12 hours' from public.subscriptions where business_id = '$bb'))" > /dev/null
done
# every period of the business: start, and the pack's bucket there (granted:used:end is the 90-day end)
per() { q "select string_agg(case when k.id is null then 'none' else k.granted::int || ':' || k.used::int || ':' || (k.expires_at = '$END90') end, ',' order by p.period_start)
             from public.billing_periods p left join public.allowance_buckets k on k.period_id = p.id and k.pack_purchase_id = '$pid' where p.business_id = '$bb'"; }
CROSS=$(q "select count(*) from public.billing_periods where business_id = '$bb' and period_start > (select purchased_at from public.pack_purchases where id = '$pid') and period_start < '$END90'")
[ "$CROSS" -ge 2 ] && [ "$(per)" = "$(printf '100:0:true%.0s,' $(seq $((CROSS + 1))) )none" ] \
  && ok "the unused pack is carried whole, with its 90-day end, into each of the $CROSS billing periods that start before that end, and into none after" || bad "carried: $(per) (periods starting before the end: $CROSS)"
# uses <minutes> at <time>: what no balance covered
use() { q "select ((public.zella_usage_consume('$bb', 'minutes', $1, 'bmo-' || md5(random()::text), 'admin', null, null, '$2'::timestamptz)) ->> 'over')::numeric::int"; }
# everything but the pack left in the period holding <time>
rest() { q "select coalesce(sum(k.granted - k.used), 0)::int from public.allowance_buckets k join public.billing_periods p on p.id = k.period_id
             where p.business_id = '$bb' and p.period_start <= '$1' and '$1' < p.period_end and k.resource = 'minutes' and k.kind <> 'pack'"; }
packused() { q "select k.used::int from public.allowance_buckets k join public.billing_periods p on p.id = k.period_id where k.pack_purchase_id = '$pid' and p.period_start <= '$1' and '$1' < p.period_end"; }
T1=$(q "select timestamptz '$END90' - interval '1 day'"); T2=$(q "select timestamptz '$END90' + interval '1 hour'")
use "$(rest "$T1")" "$T1" > /dev/null
[ "$(use 30 "$T1")" = 0 ] && [ "$(packused "$T1")" = 30 ] && ok "a day before its 90-day end (a later billing period than the purchase), the pack is used once the other minutes are" || bad "before the end: used $(packused "$T1")"
R2=$(rest "$T2"); [ "$R2" -gt 0 ] && use "$R2" "$T2" > /dev/null
O=$(use 30 "$T2")
[ "$O" = 30 ] && [ "$(packused "$T1")" = 30 ] && ok "an hour after its 90-day end the pack is never used: 30 more minutes are all over the allowance" || bad "after the end: over $O, pack used $(packused "$T1")"
echo "$passes passed, $fails failed"; [ "$fails" -eq 0 ]
