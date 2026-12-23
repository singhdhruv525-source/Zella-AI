#!/bin/bash
# Minutes rollover (owner decision P7, final): monthly and yearly plans carry up to 20% of a month's unused plan minutes
# into the next month (Core 40, Nova 120, Apex 350), used first, lasting one month; texts and emails never roll over;
# a downgrade uses the lower plan's cap (sql/zella_rollover_minutes_cap.sql); a cancellation loses it.
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). Fake businesses only (SEC-4).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZT_DB:-zroll_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "${ZPG_HOST:-/var/lib/postgresql/zella-sec}" "${ZPG_PORT:-55433}" "$DB" || exit 1   # its own database: never another server's, never the shared template
. "$REPO/tests/lib/own_state.sh" zella_rollover_minutes_cap   # applied (sql/MANIFEST): the state before it, then production now
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists \"$DB\" with (force)" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1"; }
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_rollover_minutes_cap.sql"; RB="$REPO/sql/rollback/zella_rollover_minutes_cap_rollback.sql"
T0="2026-01-01 00:00+00"

# a fake business with plan version 1 (plan name for the test's words, interval, minutes; stored as tier base so this
# runs without sql/zella_pricing_v11.sql: the cap follows the minutes, never the tier) and an active subscription from T0; prints its id
biz() { q "with b as (insert into public.businesses (name, onboarding_status) values ('Test Rollover $1', 'active') returning id),
  p as (insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats, phone_numbers,
        locations, languages, idempotency_key, values_hash, effective_from)
        select id, 1, case when '$2' in ('core','nova','apex') then 'base' else '$2' end, '$3', 100, $4, 400, 1000, 2, 1, 1, array['en'], 'roll-$1-1', 'h', '$T0'::timestamptz - interval '1 day' from b),
  s as (insert into public.subscriptions (business_id, status, billing_interval, current_period_start, current_period_end)
        select id, 'active', '$3', '$T0', '$T0'::timestamptz + case when '$3' = 'yearly' then interval '1 year' else interval '1 month' end from b)
  select id from b" | head -1; }
use() { q "select public.zella_usage_consume('$1', '$2', $3, 'roll-' || md5(random()::text), case when '$2' = 'texts' then 'sms' else 'admin' end, null,
            case when '$2' = 'texts' then 'routine' end, $4)" > /dev/null; }
next_month() { q "update public.subscriptions set current_period_start = '$T0'::timestamptz + interval '$2 month', current_period_end = '$T0'::timestamptz + interval '$(( $2 + 1 )) month' where business_id = '$1'" > /dev/null; }
open_at() { q "select public.zella_billing_open_period('$1', '$T0'::timestamptz + interval '$2 month' + interval '2 days')" > /dev/null; }
# rollover buckets of month n (0 = the first): resource=granted, plan buckets only
roll() { q "select coalesce(string_agg(k.resource || '=' || k.granted::int, ',' order by k.resource), 'none') from public.allowance_buckets k join public.billing_periods p on p.id = k.period_id
            where p.business_id = '$1' and p.period_start = '$T0'::timestamptz + interval '$2 month' and k.kind = 'rollover' and k.pack_purchase_id is null"; }

if ! zown_now; then
# ---- what already holds before the change (P7 is mostly today's behavior), and the one gap: a downgrade
DG=$(biz Downgrade nova yearly 600)
use "$DG" minutes 100 "'$T0'::timestamptz"
q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, idempotency_key, values_hash, effective_from)
   values ('$DG', 2, 'base', 'yearly', 100, 200, 400, 1000, 2, 1, 1, array['en'], 'roll-dg-2', 'h', '$T0'::timestamptz + interval '20 days')" > /dev/null
open_at "$DG" 1
[ "$(roll "$DG" 1)" = "minutes=120" ] && ok "before the change: a downgrade from Nova to Core carried Nova's 120 (the gap P7 closes)" || bad "before: $(roll "$DG" 1)"

BEFORE=$(q "select string_agg(md5(pg_get_functiondef(p.oid)), ',' order by p.oid::regprocedure::text) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'")
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
AFTER=$(q "select string_agg(md5(pg_get_functiondef(p.oid)), ',' order by p.oid::regprocedure::text) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'")
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(q "select string_agg(md5(pg_get_functiondef(p.oid)), ',' order by p.oid::regprocedure::text) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'")" = "$AFTER" ] && ok "applies again with no change" || bad "second apply"
[ "$(roll "$DG" 1)" = "minutes=120" ] && ok "an existing month's rollover is not rewritten (DB-5)" || bad "rewritten: $(roll "$DG" 1)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(q "select string_agg(md5(pg_get_functiondef(p.oid)), ',' order by p.oid::regprocedure::text) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'")" = "$BEFORE" ] \
  && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_rollover_minutes_cap'")" = 0 ] && ok "rollback restores every function exactly" || bad "rollback not exact"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again after the rollback" || bad "re-apply"
fi

# ---- monthly: up to 20% of unused minutes, more than the cap expires; texts and emails never roll over
CM=$(biz MonthlyCore core monthly 200)
use "$CM" minutes 100 "'$T0'::timestamptz"; use "$CM" texts 10 "'$T0'::timestamptz"
next_month "$CM" 1; open_at "$CM" 1
[ "$(roll "$CM" 1)" = "minutes=40" ] && ok "monthly Core: 100 unused, 40 carried (the cap), 60 expire; no texts or emails carried" || bad "monthly core: $(roll "$CM" 1)"
CU=$(biz MonthlyUnder core monthly 200)
use "$CU" minutes 180 "'$T0'::timestamptz"; next_month "$CU" 1; open_at "$CU" 1
[ "$(roll "$CU" 1)" = "minutes=20" ] && ok "monthly Core: 20 unused, all 20 carried (under the cap)" || bad "under cap: $(roll "$CU" 1)"
NM=$(biz MonthlyNova nova monthly 600)
use "$NM" minutes 1 "'$T0'::timestamptz"; next_month "$NM" 1; open_at "$NM" 1
[ "$(roll "$NM" 1)" = "minutes=120" ] && ok "monthly Nova: cap 120" || bad "monthly nova: $(roll "$NM" 1)"

# ---- yearly
YN=$(biz YearlyNova nova yearly 600)
use "$YN" minutes 100 "'$T0'::timestamptz"; open_at "$YN" 1
[ "$(roll "$YN" 1)" = "minutes=120" ] && ok "yearly Nova: 500 unused, 120 carried, 380 expire" || bad "yearly nova: $(roll "$YN" 1)"
YA=$(biz YearlyApex apex yearly 1750)
use "$YA" minutes 1 "'$T0'::timestamptz"; open_at "$YA" 1
[ "$(roll "$YA" 1)" = "minutes=350" ] && ok "yearly Apex: 1,750 minutes, cap 350 (20%)" || bad "yearly apex: $(roll "$YA" 1)"

# ---- used first, and lasts one month
use "$YN" minutes 10 "'$T0'::timestamptz + interval '1 month 3 days'"
[ "$(q "select string_agg(k.kind || '=' || k.used::int, ',' order by public.zella_billing_bucket_rank(k.kind, false)) from public.allowance_buckets k join public.billing_periods p on p.id = k.period_id
         where p.business_id = '$YN' and p.period_start = '$T0'::timestamptz + interval '1 month' and k.resource = 'minutes'")" = "rollover=10,plan=0" ] \
  && ok "carried minutes are used first" || bad "order of use"
[ "$(q "select (k.expires_at = p.period_end)::text from public.allowance_buckets k join public.billing_periods p on p.id = k.period_id where p.business_id = '$YN' and p.period_start = '$T0'::timestamptz + interval '1 month' and k.kind = 'rollover'")" = true ] \
  && ok "carried minutes expire at the end of the month they were carried into" || bad "expiry"
open_at "$YN" 2
[ "$(roll "$YN" 2)" = "minutes=120" ] && [ "$(q "select count(*) from public.allowance_buckets k join public.billing_periods p on p.id = k.period_id where p.business_id = '$YN' and p.period_start = '$T0'::timestamptz + interval '2 month' and k.kind = 'rollover'")" = 1 ] \
  && ok "the next month carries only from its plan minutes (the 110 unused carried minutes are not carried again)" || bad "carried twice: $(roll "$YN" 2)"

# ---- downgrade uses the lower plan's cap
DN=$(biz Downgrade2 nova yearly 600)
use "$DN" minutes 100 "'$T0'::timestamptz"
q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, idempotency_key, values_hash, effective_from)
   values ('$DN', 2, 'base', 'yearly', 100, 200, 400, 1000, 2, 1, 1, array['en'], 'roll-dn-2', 'h', '$T0'::timestamptz + interval '20 days')" > /dev/null
open_at "$DN" 1
[ "$(roll "$DN" 1)" = "minutes=40" ] && ok "a downgrade from Nova to Core carries Core's 40, not Nova's 120" || bad "downgrade: $(roll "$DN" 1)"
# late usage in the earlier month reconciles with the same lower cap
SRC=c8000000-0000-0000-0000-000000000001
q "select public.zella_usage_consume('$DN', 'minutes', 470, 'roll-late-470', 'call', '$SRC', null, '$T0'::timestamptz + interval '5 days')" > /dev/null
[ "$(roll "$DN" 1)" = "minutes=30" ] && ok "late usage last month lowers the carry (30 unused) and the lower cap still holds" || bad "reconcile: $(roll "$DN" 1)"
q "select public.zella_usage_release('$DN', 'minutes', 400, 'roll-release-1', 'call', '$SRC')" > /dev/null
[ "$(roll "$DN" 1)" = "minutes=40" ] && ok "a give-back raises it again, only up to the lower cap (40)" || bad "give-back: $(roll "$DN" 1)"
UP=$(biz Upgrade core yearly 200)
use "$UP" minutes 1 "'$T0'::timestamptz"
q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, idempotency_key, values_hash, effective_from)
   values ('$UP', 2, 'pro', 'yearly', 100, 600, 800, 2500, 5, 1, 1, array['en'], 'roll-up-2', 'h', '$T0'::timestamptz + interval '20 days')" > /dev/null
open_at "$UP" 1
[ "$(roll "$UP" 1)" = "minutes=40" ] && ok "an upgrade from Core carries Core's 40 (20% of what that month held)" || bad "upgrade: $(roll "$UP" 1)"

# ---- canceling loses it
CX=$(biz Cancel core monthly 200)
use "$CX" minutes 10 "'$T0'::timestamptz"
q "update public.subscriptions set status = 'cancelled' where business_id = '$CX'" > /dev/null
[ "$(q "select (public.zella_billing_open_period('$CX', '$T0'::timestamptz + interval '1 month 2 days')).id is null")" = t ] && [ "$(roll "$CX" 1)" = none ] \
  && ok "after canceling no next month opens, so nothing is carried" || bad "cancel"
q "update public.subscriptions set status = 'active', current_period_start = '$T0'::timestamptz + interval '1 month 10 days', current_period_end = '$T0'::timestamptz + interval '2 month 10 days' where business_id = '$CX'" > /dev/null
q "select public.zella_billing_open_period('$CX', '$T0'::timestamptz + interval '1 month 12 days')" > /dev/null
[ "$(q "select count(*) from public.allowance_buckets k join public.billing_periods p on p.id = k.period_id where p.business_id = '$CX' and k.kind = 'rollover'")" = 0 ] \
  && ok "subscribing again after a gap starts with no carried minutes" || bad "resubscribe carried"

if ! zown_now; then
# ---- drift
q "create or replace function public.zella_billing_rollover_reconcile(p_period_id uuid) returns integer language sql as \$\$ select 0 \$\$" > /dev/null
[ "$("${P[@]}" -f "$F" 2>&1 | grep -c VERSION_MISMATCH)" -ge 1 ] && ok "apply refuses a changed function" || bad "apply drift"
[ "$("${P[@]}" -f "$RB" 2>&1 | grep -c ROLLBACK_DRIFT)" -ge 1 ] && ok "rollback refuses a changed function" || bad "rollback drift"
fi

echo "$passes passed, $fails failed"; [ $fails -eq 0 ]
