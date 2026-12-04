#!/bin/bash
# Add-on packs granted with the first (onboarding) payment last 90 days from purchase and never roll over (owner
# decision P9 on D-42; sql/zella_onboarding_pack_90_days.sql), like every other pack path (sql/zella_pack_90_days.sql).
# Before the fix, zella_billing_checkout_addons_grant (sql/zella_stripe_owner_pay.sql) ended them with the first period.
# Builds production's state (tests/lib/build_live.sh), then the owner-pay chain it needs (zella_stripe_embedded_checkout,
# zella_stripe_owner_pay), on the isolated server only (tests/lib/isolated_guard.sh); never production (QA-1). Fake
# businesses only (SEC-4). No Stripe call. Drops its database at the end.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZT_DB:-zonboard_pack_90}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
"$REPO/tests/lib/build_live.sh" $DB || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1"; }
code() { "${P[@]}" -f "$1" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p' | head -1; }
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
finish() { "${P[@]}" -d postgres -c "drop database if exists $DB" > /dev/null; echo "$passes passed, $fails failed"; [ $fails -eq 0 ]; exit $?; }
F="$REPO/sql/zella_onboarding_pack_90_days.sql"; RB="$REPO/sql/rollback/zella_onboarding_pack_90_days_rollback.sql"
OPRB="$REPO/sql/rollback/zella_stripe_owner_pay_rollback.sql"
SIG="public.zella_billing_checkout_addons_grant(billing_checkouts,billing_periods)"

for f in zella_stripe_embedded_checkout zella_stripe_owner_pay; do
  "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || { bad "prerequisite $f: $("${P[@]}" -f "$REPO/sql/$f.sql" 2>&1 | grep -m1 ERROR)"; finish; }
done
# the grant's fingerprint: body, owner and privileges; and every public function, so nothing else changes
fp() { q "select md5(pg_get_functiondef(p.oid)) || '|' || p.proowner::regrole::text || '|' || coalesce(p.proacl::text, '') from pg_proc p where p.oid = '$SIG'::regprocedure"; }
fnsum() { q "select md5(string_agg(md5(pg_get_functiondef(p.oid)) || coalesce(p.proacl::text, ''), ',' order by p.oid::regprocedure::text)) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.prokind = 'f'"; }
[ "$(q "select md5(pg_get_functiondef('$SIG'::regprocedure))")" = c66d31d7939007d7cf37bcce11241b60 ] && ok "the owner-pay grant is the version this file was written against" || bad "prerequisite grant version"

# a fake business with a plan, its first period (started a day ago, 30 days long) and a paid onboarding checkout with
# the add ons $2 (pack codes); prints the business id
biz() { q "with b as (insert into public.businesses (name, onboarding_status) values ('Test Onboard Pack $1', 'active') returning id),
  p as (insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats, phone_numbers,
        locations, languages, idempotency_key, values_hash, effective_from)
        select id, 1, 'base', 'monthly', 100, 200, 400, 1000, 2, 1, 1, array['en'], 'onbpack-$1-1', 'h', now() - interval '2 days' from b returning id, business_id),
  per as (insert into public.billing_periods (business_id, business_plan_id, period_start, period_end)
        select business_id, id, now() - interval '1 day', now() + interval '29 days' from p),
  c as (insert into public.billing_checkouts (business_id, business_plan_id, mode, status, first_amount_minor, setup_fee_minor, idempotency_key)
        select business_id, id, 'pay', 'paid', 100, 0, 'onbpack-checkout-$1' from p returning id, business_id),
  a as (insert into public.billing_checkout_addons (checkout_id, business_id, pack_code, resource, quantity, price_cents)
        select c.id, c.business_id, k.code, k.resource, k.quantity, k.price_cents from c, public.billing_pack_catalog k where k.code = any ('$2'::text[]))
  select id from b" | head -1; }
# the grant, as billing's invoice.paid path calls it (server only; run here as the database owner)
grant() { q "select public.zella_billing_checkout_addons_grant(c, per) from public.billing_checkouts c join public.billing_periods per on per.business_id = c.business_id where c.business_id = '$1'" > /dev/null; }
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
[ "$(q "select count(*) from public.allowance_buckets where business_id = '$A' and kind = 'rollover'")" = 0 ] && [ "$(q "select string_agg(distinct kind, ',') from public.allowance_buckets where business_id = '$A'")" = pack ] \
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

# ---- drift after apply: both directions refuse
q "do \$\$ begin execute replace(pg_get_functiondef('$SIG'::regprocedure), 'Added with the first payment', 'Added with the first payment.'); end \$\$" > /dev/null
[ "$(code "$RB")" = ROLLBACK_DRIFT ] && ok "rollback refuses a changed grant (ROLLBACK_DRIFT)" || bad "rollback drift: $(code "$RB")"
[ "$(code "$F")" = VERSION_MISMATCH ] && ok "apply refuses a changed grant (VERSION_MISMATCH)" || bad "apply drift: $(code "$F")"

finish
