#!/bin/bash
# Packs last 90 days from purchase and never roll over (owner decision P9 on D-42; sql/zella_pack_90_days.sql); only
# the plan's own minutes roll over, up to 20% of the lower plan's minutes (P7, sql/zella_rollover_minutes_cap.sql).
# Applied after sql/zella_stripe_owner_pay.sql (owner decision, 4 Dec 2026; tests/billing_migration_order/run.sh covers the
# whole billing chain). Isolated server only (tests/lib/build_live.sh); never production (QA-1). Fake businesses only (SEC-4).
# No Stripe call.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZT_DB:-zella_price_pack_$$}   # one per run: concurrent runs never drop each other's database (CodeAnt on #838)
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "${ZPG_HOST:-/var/lib/postgresql/zella-sec}" "${ZPG_PORT:-55433}" "$DB" || exit 1   # its own database: never another server's, never the shared template
[[ "$DB" =~ ^[a-z0-9_]+$ ]] || { echo "REFUSED: ZT_DB must be lowercase letters, digits and underscores (CodeAnt on #853)" >&2; exit 1; }
# only a database this run creates: a name that already exists is refused, never dropped (CodeAnt on #838)
[ "$(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "select count(*) from pg_database where datname = '$DB'")" = 0 ] \
  || { echo "REFUSED: $DB already exists; this test only uses a database it creates itself" >&2; exit 1; }
# the database this run builds is dropped when it ends, however it ends
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists $DB" > /dev/null 2>&1' EXIT
# the base is production now (owner-pay, the rollover cap and the billing tab reads are in sql/MANIFEST) plus the
# pending files before this one in the deploy order (tests/lib/pending_until.sh; deploy queue repair, 15 Dec 2026)
# applied since (batch 3, 16 Dec 2026): tests/lib/state_before.sh builds production as it was just before it
"$REPO/tests/lib/state_before.sh" "$DB" zella_pack_90_days || { echo "FAIL the state before sql/zella_pack_90_days.sql"; exit 1; }
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1"; }
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_pack_90_days.sql"; RB="$REPO/sql/rollback/zella_pack_90_days_rollback.sql"; CAP="$REPO/sql/zella_rollover_minutes_cap.sql"
T0="2026-01-01 00:00+00"
fnsum() { q "select md5(string_agg(md5(pg_get_functiondef(p.oid)), ',' order by p.oid::regprocedure::text)) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'"; }

# the order guards: sql/zella_stripe_owner_pay.sql and sql/zella_rollover_minutes_cap.sql are in production now
# (sql/MANIFEST), so "before owner-pay" can't occur there any more. What can is a drifted function: the guard still
# names the file it was written after, and nothing changes (DB-3)
drift() { # signature, a stand-in definition, the expected message
  local keep; keep=$(q "select pg_get_functiondef('$1'::regprocedure)"); local before; before=$(fnsum)
  "${P[@]}" -c "$2" > /dev/null || { bad "drift set-up $1"; return; }
  local mid; mid=$(fnsum)
  [ "$("${P[@]}" -f "$F" 2>&1 | grep -c "$3")" -ge 1 ] && [ "$(fnsum)" = "$mid" ] && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_pack_90_days'")" = 0 ] \
    && ok "a drifted $1 is refused ($3), nothing changed" || bad "drift guard $1"
  "${P[@]}" -c "$keep" > /dev/null; [ "$(fnsum)" = "$before" ] || bad "drift restore $1"; }
drift 'public.zella_stripe_on_payment_intent_succeeded(billing_events,jsonb)' \
  "create or replace function public.zella_stripe_on_payment_intent_succeeded(e billing_events, o jsonb) returns text language sql as 'select null::text'" \
  'VERSION_MISMATCH: public.zella_stripe_on_payment_intent_succeeded(billing_events,jsonb) is not a version this file was written for (apply sql/zella_stripe_owner_pay.sql first)'
drift 'public.zella_billing_overview_v1(uuid)' \
  "create or replace function public.zella_billing_overview_v1(p_business_id uuid) returns jsonb language sql as 'select null::jsonb'" \
  'apply sql/zella_rollover_minutes_cap.sql first'
BEFORE=$(fnsum)
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
AFTER=$(fnsum)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fnsum)" = "$AFTER" ] && ok "applies again with no change" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fnsum)" = "$BEFORE" ] && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_pack_90_days'")" = 0 ] && ok "rollback restores all seven functions exactly" || bad "rollback not exact"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fnsum)" = "$AFTER" ] && ok "applies again after the rollback" || bad "re-apply"

# a fake business on plan version 1 (minutes) with a monthly subscription from T0; prints its id
biz() { q "with b as (insert into public.businesses (name, onboarding_status) values ('Test Pack $1', 'active') returning id),
  p as (insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats, phone_numbers,
        locations, languages, idempotency_key, values_hash, effective_from)
        select id, 1, 'base', 'monthly', 100, $2, 400, 1000, 2, 1, 1, array['en'], 'pack-$1-1', 'h', '$T0'::timestamptz - interval '1 day' from b),
  s as (insert into public.subscriptions (business_id, status, billing_interval, current_period_start, current_period_end)
        select id, 'active', 'monthly', '$T0', '$T0'::timestamptz + interval '1 month' from b)
  select id from b" | head -1; }
use() { q "select ((public.zella_usage_consume('$1', 'minutes', $2, 'pack-' || md5(random()::text), 'admin', null, null, $3)) ->> 'over')::numeric::int"; }
month() { q "update public.subscriptions set current_period_start = '$T0'::timestamptz + interval '$2 month', current_period_end = '$T0'::timestamptz + interval '$(( $2 + 1 )) month' where business_id = '$1';
             select public.zella_billing_open_period('$1', '$T0'::timestamptz + interval '$2 month' + interval '12 hours')" > /dev/null; }
# a pack bought at T0 + 2 days, ending as recorded ($3: 90 days after purchase, or the month's end as before P9)
pack() { q "with pp as (insert into public.pack_purchases (business_id, pack_code, resource, quantity, price_cents, status, source, reason, period_id, idempotency_key, purchased_at)
              select '$1', 'minutes_100', 'minutes', 100, 3000, 'granted', 'admin_grant', 'Test grant', id, 'pack-key-$2', '$T0'::timestamptz + interval '2 days'
                from public.billing_periods where business_id = '$1' and period_start = '$T0' returning id, period_id, purchased_at)
            insert into public.allowance_buckets (business_id, period_id, resource, kind, pack_purchase_id, granted, expires_at)
            select '$1', period_id, 'minutes', 'pack', id, 100, $3 from pp" > /dev/null; }
# month n's minutes buckets: kind[/pack]=granted:used
bk() { q "select coalesce(string_agg(k.kind || case when k.pack_purchase_id is not null then '/pack' else '' end || '=' || k.granted::int || ':' || k.used::int, ',' order by public.zella_billing_bucket_rank(k.kind, k.pack_purchase_id is not null)), 'none')
          from public.allowance_buckets k join public.billing_periods p on p.id = k.period_id where p.business_id = '$1' and p.period_start = '$T0'::timestamptz + interval '$2 month' and k.resource = 'minutes'"; }

# ---- an unused pack lasts 90 days, adds nothing to the carry, and the carry never passes the plan's cap
A=$(biz Alpha 200)
use "$A" 10 "'$T0'::timestamptz" > /dev/null
pack "$A" a1 "'$T0'::timestamptz + interval '92 days'"
month "$A" 1
[ "$(bk "$A" 1)" = "rollover=40:0,plan=200:0,pack/pack=100:0" ] && ok "next month: the plan carries its cap (40 of 190 unused), the unused pack continues whole as a pack, no pack rollover" || bad "month 1: $(bk "$A" 1)"
[ "$(q "select count(*) from public.allowance_buckets where business_id = '$A' and kind = 'rollover' and pack_purchase_id is not null")" = 0 ] && ok "a pack never adds to the rollover" || bad "pack rollover exists"
[ "$(q "select (expires_at = '$T0'::timestamptz + interval '92 days')::text from public.allowance_buckets k join public.billing_periods p on p.id = k.period_id where p.business_id = '$A' and p.period_start = '$T0'::timestamptz + interval '1 month' and k.kind = 'pack'")" = true ] && ok "the continued pack keeps its 90-day end" || bad "pack end"
use "$A" 50 "'$T0'::timestamptz + interval '1 month 3 days'" > /dev/null
[ "$(bk "$A" 1)" = "rollover=40:40,plan=200:10,pack/pack=100:0" ] && ok "carried minutes are used first, then the plan, then the pack" || bad "order: $(bk "$A" 1)"
month "$A" 2; month "$A" 3
[ "$(bk "$A" 3)" = "rollover=40:0,plan=200:0,pack/pack=100:0" ] && ok "three months on the pack is still there (it ends on day 92); the carry is still only the plan's 40" || bad "month 3: $(bk "$A" 3)"
OVER=$(use "$A" 250 "'$T0'::timestamptz + interval '3 months 5 days'")
[ "$OVER" = 10 ] && [ "$(bk "$A" 3)" = "rollover=40:40,plan=200:200,pack/pack=100:0" ] && ok "after day 90 the pack is never used: 250 minutes take the 240 carried and plan minutes, 10 are over" || bad "expired pack used: over $OVER, $(bk "$A" 3)"
[ "$(q "select (public.zella_billing_balance('$A', 'minutes', '$T0'::timestamptz + interval '3 months 6 days')) ->> 'included'")" = 240 ] && ok "the balance stops counting the ended pack (240 included, not 340)" || bad "balance: $(q "select public.zella_billing_balance('$A', 'minutes', '$T0'::timestamptz + interval '3 months 6 days')")"
month "$A" 4
[ "$(bk "$A" 4)" = "plan=200:0" ] && ok "the month after it ends: no pack and no rollover from it (the plan was used up, so nothing carries)" || bad "month 4: $(bk "$A" 4)"
[ "$(q "select coalesce(max(t), 0)::int from (select sum(k.granted) t from public.allowance_buckets k where k.business_id = '$A' and k.kind = 'rollover' group by k.period_id) x")" -le 40 ] && ok "in no month does the total carried pass the plan's cap (40)" || bad "carry over cap"

# ---- a pack recorded before this file (ending with its month) keeps that end: not rewritten, not continued (DB-5)
B=$(biz Beta 200)
use "$B" 200 "'$T0'::timestamptz" > /dev/null
pack "$B" b1 "'$T0'::timestamptz + interval '1 month'"
month "$B" 1
[ "$(bk "$B" 1)" = "plan=200:0" ] && [ "$(q "select expires_at = '$T0'::timestamptz + interval '1 month' from public.allowance_buckets where business_id = '$B' and kind = 'pack'")" = t ] \
  && ok "an earlier pack keeps its recorded end and adds nothing next month (no rollover either)" || bad "old pack: $(bk "$B" 1)"

# ---- late usage in the earlier month moves the continued pack and the carry together
L=$(biz Late 200)
use "$L" 190 "'$T0'::timestamptz" > /dev/null
pack "$L" l1 "'$T0'::timestamptz + interval '92 days'"
month "$L" 1
[ "$(bk "$L" 1)" = "rollover=10:0,plan=200:0,pack/pack=100:0" ] || bad "late setup: $(bk "$L" 1)"
use "$L" 40 "'$T0'::timestamptz + interval '5 days'" > /dev/null
[ "$(bk "$L" 1)" = "plan=200:0,pack/pack=70:0" ] && ok "40 late minutes last month: the plan's 10 then 30 of the pack; next month carries 0 and the pack continues with 70" || bad "late: $(bk "$L" 1)"

# ---- a downgrade still uses the lower cap (P7 unchanged)
D=$(biz Down 600)
use "$D" 100 "'$T0'::timestamptz" > /dev/null
q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, idempotency_key, values_hash, effective_from)
   values ('$D', 2, 'base', 'monthly', 100, 200, 400, 1000, 2, 1, 1, array['en'], 'pack-down-2', 'h', '$T0'::timestamptz + interval '20 days')" > /dev/null
month "$D" 1
[ "$(bk "$D" 1)" = "rollover=40:0,plan=200:0" ] && ok "a downgrade from 600 to 200 minutes carries 40 (the lower plan's 20%)" || bad "downgrade: $(bk "$D" 1)"

# ---- a new grant ends 90 days after purchase, and says so (answer, bucket, audit)
G=$(q "with b as (insert into public.businesses (name, onboarding_status) values ('Test Pack Grant', 'active') returning id),
  p as (insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, idempotency_key, values_hash, effective_from)
        select id, 1, 'base', 'monthly', 100, 200, 400, 1000, 2, 1, 1, array['en'], 'pack-grant-1', 'h', now() - interval '10 days' from b),
  s as (insert into public.subscriptions (business_id, status, billing_interval, current_period_start, current_period_end)
        select id, 'active', 'monthly', now() - interval '1 day', now() + interval '29 days' from b)
  select id from b" | head -1)
U=c9000000-0000-0000-0000-000000000001
q "insert into auth.users (id, email, invited_at) values ('$U', 'billing@pack.test', now()); insert into public.platform_admins (user_id, role) values ('$U', 'zella_owner')" > /dev/null
R=$("${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '$U', 'role', 'authenticated', 'aal', 'aal2')::text, true); set local role authenticated;
     select public.zella_admin_pack_grant('$G', 'minutes_100', 'Test grant for P9', 'pack-grant-key-1'); commit;" | grep '^{"result')
[ "$(q "select (('$(echo "$R" | jq -r .expires_at)')::timestamptz = pp.purchased_at + interval '90 days' and k.expires_at = pp.purchased_at + interval '90 days'
          and (a.new_data ->> 'expires_at')::timestamptz = pp.purchased_at + interval '90 days')::text
          from public.pack_purchases pp join public.allowance_buckets k on k.pack_purchase_id = pp.id
          join public.audit_logs a on a.entity_id = pp.id and a.action = 'billing.pack_granted' where pp.business_id = '$G'")" = true ] \
  && ok "a granted pack ends 90 days after purchase: the answer, the balance and the audit row say the same date" || bad "grant: $R"
OV=$("${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '$U', 'role', 'authenticated', 'aal', 'aal2')::text, true); set local role authenticated;
     select public.zella_billing_overview('$G') -> 'packs' -> 0; commit;" | grep '^{"code')
[ "$(echo "$OV" | jq -c '[.rollover_if_unused, .valid_days]')" = "[0,90]" ] && ok "the billing overview says packs last 90 days and roll over 0" || bad "overview: $OV"
[ "$(q "select pg_get_functiondef('public.zella_stripe_on_payment_intent_succeeded(billing_events,jsonb)'::regprocedure) like '%available until '' || to_char((p.purchased_at + interval ''90 days'')%'")" = t ] \
  && ok "a paid pack (Stripe path) ends 90 days after purchase and its owner notice says that date" || bad "stripe path"

# ---- drift
q "create or replace function public.zella_billing_rollover_reconcile(p_period_id uuid) returns integer language sql as \$\$ select 0 \$\$" > /dev/null
[ "$("${P[@]}" -f "$F" 2>&1 | grep -c VERSION_MISMATCH)" -ge 1 ] && ok "apply refuses a changed function" || bad "apply drift"
[ "$("${P[@]}" -f "$RB" 2>&1 | grep -c ROLLBACK_DRIFT)" -ge 1 ] && ok "rollback refuses a changed function" || bad "rollback drift"

echo "$passes passed, $fails failed"; [ $fails -eq 0 ]
