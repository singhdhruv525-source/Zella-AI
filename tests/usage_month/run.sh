#!/usr/bin/env bash
# Usage months of a business without a subscription follow the business's own calendar month in its own time zone
# (owner decision T5, 1 Dec 2026; DB-10), not the UTC month: sql/zella_usage_month.sql.
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). Fake data only (SEC-4).
#   tests/usage_month/run.sh           apply, roll back, apply again, then the behavior checks
#   BEFORE=1 tests/usage_month/run.sh  the behavior checks against production's current state (they should fail)
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
. "$REPO/tests/lib/own_state.sh" zella_usage_month   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZTEST_DB:-zum_$$_$RANDOM}   # a name of its own per run, so parallel runs never share one
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "${ZPG_HOST:-/var/lib/postgresql/zella-sec}" "${ZPG_PORT:-55433}" "$DB" || exit 1   # its own database: never another server's, never the shared template
# the file is applied to production since 9 Dec 2026 (sql/MANIFEST, the max deploy set), so the copy is built as just
# before it (--until; no template is built, but the name is checked, so a run-unique one)
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-${DB}_tpl}
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists \"$DB\" with (force)" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" $DB ${zown_until:+--until "$zown_until"} || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Za-z_:]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\|SQL statement\)' | head -1; }
fails=0; passes=0
ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
t() { local got; got=$(q "$2"); [ "$got" = "$3" ] && ok "$1" || bad "$1: got [$got] want [$3]"; }
run() { "${P[@]}" -f "$1" > /dev/null 2>&1; }
M="$REPO/sql/zella_usage_month.sql"; RB="$REPO/sql/rollback/zella_usage_month_rollback.sql"
FNS="select string_agg(p.proname || '=' || md5(pg_get_functiondef(p.oid)) || coalesce(p.proacl::text, ''), ',' order by p.proname) from pg_proc p
  where p.pronamespace = 'public'::regnamespace and p.proname in ('zella_business_entitlements', 'zella_business_entitlements_internal', 'zella_entitlement_allows')"
NEW="select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = 'zella_business_month'"

if [ "${BEFORE:-}" != 1 ] && ! zown_now; then
  before=$(q "$FNS")
  run "$M" && [ "$(q "$NEW")" = 1 ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$M" 2>&1 | grep -m1 ERROR)"; echo "$passes passed, $fails failed"; exit 1; }
  after=$(q "$FNS")
  [ "$after" != "$before" ] && ok "replaces the three entitlement functions" || bad "nothing replaced"
  run "$M" && [ "$(q "$FNS")" = "$after" ] && ok "applies a second time, unchanged (DB-2)" || bad "second apply"
  run "$RB" && [ "$(q "$NEW")" = 0 ] && [ "$(q "$FNS")" = "$before" ] && ok "rollback restores the three functions and their grants exactly (DB-4)" || bad "rollback"
  run "$RB" && [ "$(q "$FNS")" = "$before" ] && ok "rollback runs twice" || bad "second rollback"
  "${P[@]}" -c "create or replace function public.zella_entitlement_allows(p_business_id uuid, p_key text, p_add numeric default 1) returns boolean language sql as 'select true'" > /dev/null
  ! run "$M" && [ "$(q "$NEW")" = 0 ] && ok "a drifted function stops it (VERSION_MISMATCH), nothing changed (DB-3)" || bad "drift not refused"
  "$REPO/tests/lib/build_live.sh" $DB --until zella_usage_month || exit 1
  run "$M" && [ "$(q "$FNS")" = "$after" ] && ok "applies again after the rollback" || bad "re-apply"
fi

B=f5000000-0000-0000-0000-00000000000
ZONE3=Not/AZone; zown_now && ZONE3=UTC   # today a zone that isn't one is refused when it is saved; one saved before that stays
q "insert into public.businesses (id, name, industry_id, timezone, is_active, onboarding_status)
   select v.id::uuid, v.n, i.id, v.tz, true, 'active' from (values ('${B}1', 'Month New York', 'America/New_York'), ('${B}2', 'Month Los Angeles', 'America/Los_Angeles'),
   ('${B}3', 'Month Broken Zone', '$ZONE3'), ('${B}4', 'Month Havana', 'America/Havana')) v(id, n, tz), public.industries i where i.slug = 'beauty-salon'" > /dev/null
if zown_now; then
  [ "$(q "update public.businesses set timezone = 'Not/AZone' where id = '${B}3'")" = BAD_TIMEZONE ] && ok "a zone that isn't real can't be saved any more (BAD_TIMEZONE)" || bad "bad zone saved"
  "${P[@]}" -c "set session_replication_role = replica; update public.businesses set timezone = 'Not/AZone' where id = '${B}3'" > /dev/null
fi
# month <business digit> <instant (UTC)>: "from|to" in UTC
month() { q "select to_char(month_start at time zone 'UTC', 'YYYY-MM-DD HH24:MI') || '|' || to_char(month_end at time zone 'UTC', 'YYYY-MM-DD HH24:MI') from public.zella_business_month('${B}$1', timestamptz '$2')"; }
[ "$(month 1 '2027-02-01 04:30Z')" = "2027-01-01 05:00|2027-02-01 05:00" ] && ok "New York, 23:30 on 31 Jan local (already February in UTC): still January" || bad "NY end of Jan: $(month 1 '2027-02-01 04:30Z')"
[ "$(month 1 '2027-02-01 05:30Z')" = "2027-02-01 05:00|2027-03-01 05:00" ] && ok "New York, 00:30 on 1 Feb local: February" || bad "NY Feb: $(month 1 '2027-02-01 05:30Z')"
[ "$(month 2 '2027-02-01 05:30Z')" = "2027-01-01 08:00|2027-02-01 08:00" ] && ok "Los Angeles at that same instant (21:30 on 31 Jan): still January" || bad "LA Jan: $(month 2 '2027-02-01 05:30Z')"
[ "$(month 2 '2027-02-01 08:00Z')" = "2027-02-01 08:00|2027-03-01 08:00" ] && ok "Los Angeles at midnight local: February" || bad "LA Feb: $(month 2 '2027-02-01 08:00Z')"
[ "$(month 1 '2027-03-15 12:00Z')" = "2027-03-01 05:00|2027-04-01 04:00" ] && ok "March in New York starts on EST and ends on EDT (one hour shorter)" || bad "NY March: $(month 1 '2027-03-15 12:00Z')"
[ "$(month 2 '2027-11-15 12:00Z')" = "2027-11-01 07:00|2027-12-01 08:00" ] && ok "November in Los Angeles starts on PDT and ends on PST" || bad "LA Nov: $(month 2 '2027-11-15 12:00Z')"
[ "$(month 3 '2027-02-01 04:30Z')" = "2027-01-01 05:00|2027-02-01 05:00" ] && ok "a business whose stored zone isn't real uses America/New_York, never fails" || bad "broken zone: $(month 3 '2027-02-01 04:30Z')"
# Havana's clocks fall back from 01:00 to 00:00 on 1 Nov 2037, so its midnight happens twice (04:00Z and 05:00Z): the
# month starts at the first one, so nothing in the first 00:00 to 01:00 is left out of November or counted in October
[ "$(month 4 '2037-11-15 12:00Z')" = "2037-11-01 04:00|2037-12-01 05:00" ] && ok "Havana, November 2037 starts at the first of its two midnights (04:00Z)" || bad "Havana Nov: $(month 4 '2037-11-15 12:00Z')"
[ "$(month 4 '2037-11-01 04:30Z')" = "2037-11-01 04:00|2037-12-01 05:00" ] && ok "Havana, the first 00:30 on 1 Nov (04:30Z) is in November, inside its month" || bad "Havana first 00:30: $(month 4 '2037-11-01 04:30Z')"
[ "$(month 4 '2037-10-15 12:00Z')" = "2037-10-01 04:00|2037-11-01 04:00" ] && ok "Havana, October 2037 ends at that first midnight, so the months meet with no gap" || bad "Havana Oct: $(month 4 '2037-10-15 12:00Z')"
[ "$(month 1 '2027-11-15 12:00Z')" = "2027-11-01 04:00|2027-12-01 05:00" ] && ok "New York, an ordinary midnight: unchanged" || bad "NY Nov: $(month 1 '2027-11-15 12:00Z')"

# the entitlements of a business without a subscription count its own month (now)
# a run that starts within 5 minutes of a business's month end waits for the new month first, so the rows below and the
# entitlements read land in the same month (CodeAnt on #769)
while [ "$(q "select bool_or(date_trunc('month', (now() + interval '5 minutes') at time zone b.timezone) <> date_trunc('month', now() at time zone b.timezone)) from public.businesses b where b.id in ('${B}1', '${B}2')")" = t ]; do sleep 10; done
for n in 1 2; do
  S=$(q "select date_trunc('month', now() at time zone b.timezone) at time zone b.timezone from public.businesses b where b.id = '${B}$n'")
  # to the business's own customer (the dispatch destination rule, applied 8 Dec 2026)
  q "with c as (insert into public.customers (business_id, first_name, phone) values ('${B}$n', 'Casey', '+155505502$n' || '0') returning id, business_id, phone)
     insert into public.sms_messages (business_id, customer_id, to_number, direction, status, created_at)
     select c.business_id, c.id, c.phone, 'outbound', 'sent', timestamptz '$S' + v.d from c, (values (interval '1 hour'), (interval '-1 hour')) v(d)" > /dev/null
  t "business $n: the period is its own month" "select (public.zella_business_entitlements_internal('${B}$n') #>> '{period,from}')::timestamptz = timestamptz '$S'" t
  t "business $n: a text an hour after its month began counts, one an hour before doesn't" "select public.zella_business_entitlements_internal('${B}$n') #>> '{usage,sms_messages}'" 1
done
echo "$passes passed, $fails failed"
[ $fails -eq 0 ]
