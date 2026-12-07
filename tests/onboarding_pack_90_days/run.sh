#!/bin/bash
# Add-on packs granted with the first (onboarding) payment last 90 days from purchase and never roll over (owner
# decision P9 on D-42; sql/zella_onboarding_pack_90_days.sql), like every other pack path (sql/zella_pack_90_days.sql).
# Before the fix, zella_billing_checkout_addons_grant (sql/zella_stripe_owner_pay.sql) ended them with the first period.
# Builds production's state (tests/lib/build_live.sh), then the owner-pay chain it needs (zella_stripe_embedded_checkout,
# zella_stripe_owner_pay) and zella_pack_90_days (the carry into the next month), on the isolated server only
# (tests/lib/isolated_guard.sh); never production (QA-1). Fake businesses only (SEC-4). No Stripe call.
# Each run builds and drops its own database (a new name per run; never an existing database or the template).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZT_DB:-zonbpack90_$$_${RANDOM}}; TPL=${ZPG_TEMPLATE:-zlive}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
[ "$DB" != "$TPL" ] || { echo "REFUSED: $DB is the template database; this test needs a database of its own" >&2; exit 1; }
[ "$(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "select count(*) from pg_database where datname = '$DB'")" = 0 ] \
  || { echo "REFUSED: $DB already exists; this test only uses a database it creates itself" >&2; exit 1; }
# #729: the base is production just before #678 (--until), the state this suite was written for, now that sql/MANIFEST lists #678, #725 and #727 as applied (7 Dec 2026)
"$REPO/tests/lib/build_live.sh" $DB --until zella_message_caller_match || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1"; }
code() { "${P[@]}" -f "$1" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p' | head -1; }
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
TMP=$(mktemp -d)
finish() { wait; "${P[@]}" -d postgres -c "drop database if exists $DB" > /dev/null; rm -rf "$TMP"; echo "$passes passed, $fails failed"; [ $fails -eq 0 ]; exit $?; }
F="$REPO/sql/zella_onboarding_pack_90_days.sql"; RB="$REPO/sql/rollback/zella_onboarding_pack_90_days_rollback.sql"
OPRB="$REPO/sql/rollback/zella_stripe_owner_pay_rollback.sql"
SIG="public.zella_billing_checkout_addons_grant(billing_checkouts,billing_periods)"

# the billing chain before owner-pay (owner decisions, 4 Dec 2026; docs/admin/DEPLOY_ORDER.md): email_fixes on its prerequisites
for f in zella_admin_plans_page zella_pricing_v11 zella_admin_access_safety zella_live_switches zella_platform_approvers zella_locations \
         zella_location_reservations zella_location_pilot zella_location_lifecycle zella_location_go_live zella_location_book_anyway \
         zella_location_time_zone zella_location_screens zella_location_close_choices zella_location_numbers zella_location_emails \
         zella_location_number_billing zella_email_intents_one_queue zella_billing_email_fixes zella_stripe_embedded_checkout zella_stripe_owner_pay; do
  "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || { bad "prerequisite $f: $("${P[@]}" -f "$REPO/sql/$f.sql" 2>&1 | grep -m1 ERROR)"; finish; }
done
# the grant's fingerprint: body, owner and privileges; and every public function, so nothing else changes
fp() { q "select md5(pg_get_functiondef(p.oid)) || '|' || p.proowner::regrole::text || '|' || coalesce(p.proacl::text, '') from pg_proc p where p.oid = '$SIG'::regprocedure"; }
fnsum() { q "select md5(string_agg(md5(pg_get_functiondef(p.oid)) || coalesce(p.proacl::text, ''), ',' order by p.oid::regprocedure::text)) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.prokind = 'f'"; }
[ "$(q "select md5(pg_get_functiondef('$SIG'::regprocedure))")" = c66d31d7939007d7cf37bcce11241b60 ] && ok "the owner-pay grant is the version this file was written against" || bad "prerequisite grant version"
OLD=c66d31d7939007d7cf37bcce11241b60; NEW=ebaee4efe0d85cc0473368e1b5564c83
arch() { q "select count(*) from public.zella_function_archive where migration = 'zella_onboarding_pack_90_days'"; }
# the invariant: the new grant is never active without a valid saved original (md5 of the saved text is the original's)
state() { q "select case md5(pg_get_functiondef('$SIG'::regprocedure)) when '$NEW' then 'new:' || (select count(*) from public.zella_function_archive
               where migration = 'zella_onboarding_pack_90_days' and signature = '$SIG' and definition_md5 = '$OLD' and md5(definition) = '$OLD')
             when '$OLD' then 'old:' || (select count(*) from public.zella_function_archive where migration = 'zella_onboarding_pack_90_days') else 'other' end"; }

# ---- refuses until zella_pack_90_days.sql is applied (a 90-day end is never recorded without the carry-over)
OUT=$("${P[@]}" -f "$F" 2>&1)
grep -q "VERSION_MISMATCH: .*zella_pack_90_days.sql" <<< "$OUT" && [ "$(state)" = "old:0" ] \
  && ok "refuses before sql/zella_pack_90_days.sql is applied, changes and archives nothing" || bad "pack 90 days order guard: $(grep -m1 ERROR <<< "$OUT")"

# a fake business with a plan (200 minutes), a monthly subscription whose first period started a day ago (opened by
# zella_billing_open_period, as billing does) and a paid onboarding checkout with the add ons $2 (pack codes); prints
# the business id
T1=$(q "select now() - interval '1 day'")
biz() { local id; id=$(q "with b as (insert into public.businesses (name, onboarding_status) values ('Test Onboard Pack $1', 'active') returning id),
  p as (insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats, phone_numbers,
        locations, languages, idempotency_key, values_hash, effective_from)
        select id, 1, 'base', 'monthly', 100, 200, 400, 1000, 2, 1, 1, array['en'], 'onbpack-$1-1', 'h', '$T1'::timestamptz - interval '1 day' from b returning id, business_id),
  s as (insert into public.subscriptions (business_id, status, billing_interval, current_period_start, current_period_end)
        select id, 'active', 'monthly', '$T1', '$T1'::timestamptz + interval '1 month' from b),
  c as (insert into public.billing_checkouts (business_id, business_plan_id, mode, status, first_amount_minor, setup_fee_minor, idempotency_key)
        select business_id, id, 'pay', 'paid', 100, 0, 'onbpack-checkout-$1' from p returning id, business_id),
  a as (insert into public.billing_checkout_addons (checkout_id, business_id, pack_code, resource, quantity, price_cents)
        select c.id, c.business_id, k.code, k.resource, k.quantity, k.price_cents from c, public.billing_pack_catalog k where k.code = any ('$2'::text[]))
  select id from b" | head -1)
  q "select public.zella_billing_open_period('$id', '$T1'::timestamptz + interval '1 hour')" > /dev/null; echo "$id"; }
# the grant, as billing's invoice.paid path calls it (server only; run here as the database owner)
grant() { q "select public.zella_billing_checkout_addons_grant(c, per) from public.billing_checkouts c join public.billing_periods per on per.business_id = c.business_id and per.period_start = '$T1' where c.business_id = '$1'" > /dev/null; }
# every add-on bucket of a business ends: 90 = purchase + 90 days, period = the first period's end, other
ends() { q "select coalesce(string_agg(k.resource || '=' || case when k.expires_at = pp.purchased_at + interval '90 days' then '90' when k.expires_at = per.period_end then 'period' else 'other' end, ',' order by k.resource), 'none')
            from public.allowance_buckets k join public.pack_purchases pp on pp.id = k.pack_purchase_id join public.billing_periods per on per.id = k.period_id
           where k.business_id = '$1' and pp.source = 'checkout_addon'"; }
rows() { q "select md5(coalesce(string_agg(x::text, ',' order by x::text), '')) from (select k.id, k.period_id, k.kind, k.granted, k.used, k.expires_at, k.pack_purchase_id
              from public.allowance_buckets k where k.business_id = '$1' union all select p.id, p.period_id, p.status, p.quantity, p.price_cents, p.purchased_at, null
              from public.pack_purchases p where p.business_id = '$1') x"; }

# ---- before the fix: the defect (an onboarding add on ends with the first period)
X=$(biz Before "{minutes_100}")
grant "$X"
[ "$(ends "$X")" = "minutes=period" ] && ok "before the fix, an onboarding add on ends with the first period (the defect)" || bad "before: $(ends "$X")"
# another business's pack, granted before the fix, for the cross-tenant check later
B=$(biz Other "{minutes_250,emails_10000}")
grant "$B"; B_ROWS=$(rows "$B")

# ---- sql/zella_pack_90_days.sql on top of owner-pay. Until the owner-pay / pack-90-days clash on
# zella_stripe_on_payment_intent_succeeded is fixed (separate pull request, owner approved: owner-pay first), the real
# file refuses here; then a stand-in is used: that file exactly, minus its change to that one function (the paid pack
# path, which this test does not use). Once the fix is merged the real file applies and is used.
"${P[@]}" -f "$REPO/sql/zella_rollover_minutes_cap.sql" > /dev/null 2>&1 || { bad "zella_rollover_minutes_cap: $("${P[@]}" -f "$REPO/sql/zella_rollover_minutes_cap.sql" 2>&1 | grep -m1 ERROR)"; finish; }
if "${P[@]}" -f "$REPO/sql/zella_pack_90_days.sql" > /dev/null 2>&1; then echo "NOTE sql/zella_pack_90_days.sql applied as it is"
else
  sed '/zella_stripe_on_payment_intent_succeeded/{/perform/{N;d};d}' "$REPO/sql/zella_pack_90_days.sql" > "$TMP/pack_90_standin.sql"
  "${P[@]}" -f "$TMP/pack_90_standin.sql" > /dev/null 2>&1 || { bad "pack 90 days stand-in: $("${P[@]}" -f "$TMP/pack_90_standin.sql" 2>&1 | grep -m1 ERROR)"; finish; }
  echo "NOTE sql/zella_pack_90_days.sql refused on top of owner-pay (the known clash); its stand-in without the paid pack path is applied"
fi

# ---- a wrong prior version is refused and nothing changes
ORIG=$(q "select pg_get_functiondef('$SIG'::regprocedure)")
BEFORE=$(fp); BEFORE_ALL=$(fnsum)
q "do \$\$ begin execute replace(pg_get_functiondef('$SIG'::regprocedure), 'Added with the first payment', 'Added with the first payment.'); end \$\$" > /dev/null
DRIFT=$(fp)
[ "$(code "$F")" = VERSION_MISMATCH ] && [ "$(fp)" = "$DRIFT" ] && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_onboarding_pack_90_days'")" = 0 ] \
  && ok "refuses a grant that is not the version it was written against (VERSION_MISMATCH), changes and archives nothing" || bad "wrong prior version: $(code "$F")"
q "do \$\$ begin execute replace(pg_get_functiondef('$SIG'::regprocedure), 'Added with the first payment.', 'Added with the first payment'); end \$\$" > /dev/null
[ "$(fp)" = "$BEFORE" ] || { bad "could not put the original grant back"; finish; }

# ---- apply, apply again
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; }
AFTER=$(fp); AFTER_ALL=$(fnsum)
[ "${AFTER%%|*}" != "${BEFORE%%|*}" ] && [ "${AFTER#*|}" = "${BEFORE#*|}" ] && ok "the grant changed; its owner and privileges did not" || bad "privileges: $BEFORE / $AFTER"
[ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_onboarding_pack_90_days' and signature = '$SIG' and definition_md5 = 'c66d31d7939007d7cf37bcce11241b60'")" = 1 ] \
  && ok "the original is archived in zella_function_archive" || bad "archive"
NEWDEF=$(q "select pg_get_functiondef('$SIG'::regprocedure)")
EXPR="((select pp.purchased_at from public.pack_purchases pp where pp.id = v) + interval '90 days') /* zella_onboarding_pack_90_days: P9 */"
[ "${NEWDEF/"$EXPR"/per.period_end}" = "$ORIG" ] && [ "${NEWDEF//"$EXPR"/}" != "$NEWDEF" ] && [ "$(grep -c 'period_end' <<< "$NEWDEF")" = 0 ] \
  && ok "only the expiry expression changed (exact text replacement)" || bad "more than the expiry changed"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$AFTER" ] && [ "$(fnsum)" = "$AFTER_ALL" ] && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_onboarding_pack_90_days'")" = 1 ] \
  && ok "applies again with no change (idempotent)" || bad "second apply"

# ---- after the fix: purchase + 90 days, no rollover, still once
A=$(biz Alpha "{minutes_100,texts_500}")
grant "$A"
[ "$(ends "$A")" = "minutes=90,texts=90" ] && ok "an onboarding add on ends 90 days after its purchase (minutes and texts)" || bad "after: $(ends "$A")"
[ "$(q "select count(*) from public.allowance_buckets k join public.billing_periods per on per.id = k.period_id where k.business_id = '$A' and k.kind = 'pack' and k.expires_at > per.period_end")" = 2 ] \
  && ok "it outlives the first period (period end is 29 days away, the pack's end 90)" || bad "not past the period"
[ "$(q "select count(*) from public.allowance_buckets where business_id = '$A' and kind = 'rollover'")" = 0 ] && [ "$(q "select string_agg(distinct kind, ',') from public.allowance_buckets where business_id = '$A' and pack_purchase_id is not null")" = pack ] \
  && ok "it is granted as a pack, never as a rollover" || bad "rollover rows"
[ "$(q "select count(*) from public.pack_purchases where business_id = '$A' and source = 'checkout_addon' and status = 'granted'")" = 2 ] && [ "$(q "select count(*) from public.audit_logs where business_id = '$A' and action = 'billing.checkout_addons_granted'")" = 1 ] \
  && ok "two purchases recorded and audited once" || bad "purchases or audit"
A_ROWS=$(rows "$A"); grant "$A"
[ "$(rows "$A")" = "$A_ROWS" ] && [ "$(q "select count(*) from public.audit_logs where business_id = '$A' and action = 'billing.checkout_addons_granted'")" = 1 ] \
  && ok "a replayed grant adds nothing and changes no end (BIL-3)" || bad "replay"

# ---- cross-tenant: another business is untouched
[ "$(rows "$B")" = "$B_ROWS" ] && [ "$(ends "$B")" = "emails=period,minutes=period" ] && ok "another business's packs are unchanged by the file and by this business's grant (TEN-1)" || bad "other business: $(ends "$B")"
[ "$(q "select count(*) from public.allowance_buckets k join public.pack_purchases pp on pp.id = k.pack_purchase_id where pp.business_id <> k.business_id")" = 0 ] \
  && [ "$(q "select count(*) from public.pack_purchases where business_id = '$B' and idempotency_key in (select 'addon-' || id from public.billing_checkout_addons where business_id = '$A')")" = 0 ] \
  && ok "no grant crosses businesses" || bad "cross-business rows"
[ "$(q "select has_function_privilege('authenticated', '$SIG', 'execute')::text || has_function_privilege('anon', '$SIG', 'execute')::text")" = falsefalse ] \
  && ok "still server only: signed-in users and the public cannot call the grant (SEC-7)" || bad "grant callable"

# ---- the owner-pay files respect this one: its rollback (newest first) and a re-run both refuse
[ "$(code "$OPRB")" = ROLLBACK_DRIFT ] && ok "the owner-pay rollback refuses until this file is rolled back first" || bad "owner-pay rollback order: $(code "$OPRB")"
[ "$(code "$REPO/sql/zella_stripe_owner_pay.sql")" = VERSION_MISMATCH ] && [ "$(fp)" = "$AFTER" ] \
  && ok "re-running the owner-pay file refuses and can't put the period-end grant back" || bad "owner-pay re-run"

# ---- rollback: exact, twice, data kept, re-apply
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fp)" = "$BEFORE" ] && [ "$(fnsum)" = "$BEFORE_ALL" ] && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_onboarding_pack_90_days'")" = 0 ] \
  && [ "$(q "select pg_get_functiondef('$SIG'::regprocedure)")" = "$ORIG" ] \
  && ok "rollback restores the grant byte for byte (same fingerprint, owner and privileges) and clears its archive" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
[ "$(rows "$A")" = "$A_ROWS" ] && ok "rollback keeps the packs granted meanwhile, with their 90-day end (DB-4)" || bad "rollback touched data"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fp)" = "$BEFORE" ] && ok "rollback runs twice" || bad "second rollback"
C=$(biz Gamma "{emails_10000}"); grant "$C"
[ "$(ends "$C")" = "emails=period" ] && ok "after the rollback a new grant ends with the first period again" || bad "after rollback: $(ends "$C")"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$AFTER" ] && ok "applies again after the rollback" || bad "re-apply"

# ---- the saved original: required whenever the new grant is active; apply repairs it, rollback never trusts a bad one
q "delete from public.zella_function_archive where migration = 'zella_onboarding_pack_90_days'" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "new:1" ] && [ "$(fp)" = "$AFTER" ] && ok "apply puts back a missing saved original (rebuilt exactly, md5 checked)" || bad "archive repair: $(state)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fp)" = "$BEFORE" ] && [ "$(state)" = "old:0" ] && ok "after that repair the rollback still restores byte for byte" || bad "rollback after repair"
"${P[@]}" -f "$F" > /dev/null 2>&1
q "update public.zella_function_archive set definition = definition || ' ' where migration = 'zella_onboarding_pack_90_days'" > /dev/null
[ "$(code "$RB")" = ROLLBACK_DRIFT ] && [ "$(fp)" = "$AFTER" ] && ok "rollback refuses a saved original whose text is not the original (ROLLBACK_DRIFT), changes nothing" || bad "rollback trusted a bad archive: $(code "$RB")"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "new:1" ] && ok "apply repairs a saved original whose text was changed" || bad "bad archive repair: $(state)"

# ---- apply and rollback are serialized (one advisory lock): neither sees the other's half-done work
slow() { sed 's/^commit;$/select pg_sleep(3);\ncommit;/' "$1" > "$TMP/slow_$(basename "$1")"; echo "$TMP/slow_$(basename "$1")"; }
waiting() { q "select count(*) from pg_stat_activity where datname = '$DB' and wait_event_type = 'Lock' and wait_event = 'advisory'"; }
SR=$(slow "$RB"); SF=$(slow "$F")
"${P[@]}" -f "$SR" > /dev/null 2>&1 & j1=$!; sleep 1
"${P[@]}" -f "$F" > /dev/null 2>&1 & j2=$!; sleep 1
W=$(waiting); wait $j1; r1=$?; wait $j2; r2=$?
[ "$W" = 1 ] && [ $r1 = 0 ] && [ $r2 = 0 ] && [ "$(state)" = "new:1" ] && [ "$(fp)" = "$AFTER" ] \
  && ok "an apply started during a rollback waits for it, then applies with its saved original" || bad "rollback then apply: waiting $W, exits $r1 $r2, $(state)"
"${P[@]}" -f "$RB" > /dev/null 2>&1
"${P[@]}" -f "$SF" > /dev/null 2>&1 & j1=$!; sleep 1
"${P[@]}" -f "$RB" > /dev/null 2>&1 & j2=$!; sleep 1
W=$(waiting); wait $j1; r1=$?; wait $j2; r2=$?
[ "$W" = 1 ] && [ $r1 = 0 ] && [ $r2 = 0 ] && [ "$(state)" = "old:0" ] && [ "$(fp)" = "$BEFORE" ] \
  && ok "a rollback started during an apply waits for it, then restores the original (never the new grant without its saved original)" || bad "apply then rollback: waiting $W, exits $r1 $r2, $(state)"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "new:1" ] || bad "re-apply after the race"
# ---- the one lock of the whole billing chain (review of #233): this file waits for any other file of the chain
CHAIN="select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));"
grep -qF "$CHAIN" "$F" && grep -qF "$CHAIN" "$RB" && ! grep -q "hashtextextended('zella_onboarding_pack_90_days'" "$F" "$RB" \
  && ok "apply and rollback take the billing chain's shared lock (zella_billing_chain), not a lock of their own" || bad "chain lock statement"
"${P[@]}" -c "begin; $CHAIN select pg_sleep(3); commit;" > /dev/null 2>&1 & j1=$!; sleep 1   # another file of the chain, mid-change
"${P[@]}" -f "$RB" > /dev/null 2>&1 & j2=$!; sleep 1
W=$(waiting); wait $j1; wait $j2; r2=$?
[ "$W" = 1 ] && [ $r2 = 0 ] && [ "$(state)" = "old:0" ] && [ "$(fp)" = "$BEFORE" ] \
  && ok "a rollback started while another billing chain file holds the lock waits for it, then restores the original" || bad "chain lock wait: waiting $W, exit $r2, $(state)"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "new:1" ] || bad "re-apply after the chain lock check"

# ---- across the period boundary: the onboarding pack is carried into the next month with its 90-day end and is used
D=$(biz Delta "{minutes_100}"); grant "$D"
q "update public.subscriptions set current_period_start = '$T1'::timestamptz + interval '1 month', current_period_end = '$T1'::timestamptz + interval '2 months' where business_id = '$D';
   select public.zella_billing_open_period('$D', '$T1'::timestamptz + interval '1 month 1 hour')" > /dev/null
[ "$(q "select count(*) from public.allowance_buckets k join public.pack_purchases pp on pp.id = k.pack_purchase_id join public.billing_periods per on per.id = k.period_id
        where k.business_id = '$D' and pp.source = 'checkout_addon' and per.period_start = '$T1'::timestamptz + interval '1 month' and k.kind = 'pack'
          and k.granted = 100 and k.expires_at = pp.purchased_at + interval '90 days'")" = 1 ] \
  && ok "next month the onboarding pack continues whole as the same pack, with its 90-day end" || bad "carry: $(q "select string_agg(kind || '=' || granted::int, ',') from public.allowance_buckets where business_id = '$D'")"
[ "$(q "select count(*) from public.allowance_buckets where business_id = '$D' and kind = 'rollover' and pack_purchase_id is not null")" = 0 ] && ok "the pack adds nothing to the rollover (P9)" || bad "pack rollover"
OV=$(q "select (public.zella_usage_consume('$D', 'minutes', 250, 'onbpack-use-1', 'admin', null, null, '$T1'::timestamptz + interval '1 month 2 days')) ->> 'over'")
[ "$(printf '%.0f' "${OV:-x}" 2>/dev/null)" = 0 ] && [ "$(q "select k.used::int from public.allowance_buckets k join public.billing_periods per on per.id = k.period_id where k.business_id = '$D' and k.kind = 'pack' and per.period_start = '$T1'::timestamptz + interval '1 month'")" = 10 ] \
  && ok "in the next month 250 minutes use the 40 carried, the plan's 200, then 10 of the onboarding pack, none over" || bad "use across the boundary: over $OV, $(q "select string_agg(kind || '=' || granted::int || ':' || used::int, ',') from public.allowance_buckets k join public.billing_periods per on per.id = k.period_id where k.business_id = '$D' and per.period_start = '$T1'::timestamptz + interval '1 month' and resource = 'minutes'")"

# ---- drift after apply: both directions refuse
q "do \$\$ begin execute replace(pg_get_functiondef('$SIG'::regprocedure), 'Added with the first payment', 'Added with the first payment.'); end \$\$" > /dev/null
[ "$(code "$RB")" = ROLLBACK_DRIFT ] && ok "rollback refuses a changed grant (ROLLBACK_DRIFT)" || bad "rollback drift: $(code "$RB")"
[ "$(code "$F")" = VERSION_MISMATCH ] && ok "apply refuses a changed grant (VERSION_MISMATCH)" || bad "apply drift: $(code "$F")"

finish
