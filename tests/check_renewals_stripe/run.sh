#!/usr/bin/env bash
# One rule stops service for a Stripe-billed plan (owner decisions D-63, D-123, D-137 of 4 and 5 Dec 2026;
# docs/PAYMENTS_ARCHITECTURE.md A17 G-02 and G-24; ARC-7, NN-6): sql/zella_check_renewals_stripe.sql takes Stripe
# subscriptions out of the old daily zella_check_renewals. Its second loop marked a Stripe subscription past due 2 days
# after its period ended, apart from Stripe and from the one payment stop check; its first loop moved a Stripe
# subscription to renewal_due 3 days ahead, so the renewal notice (B1, which reads active only) could be skipped.
# Non-Stripe subscriptions keep both loops exactly as before.
# Checks: before (the defect: both loops act on Stripe rows); refuses repeatable read; applies, twice; Stripe rows are
# left alone by both loops; non-Stripe rows: renewal_due 3 days ahead and past due 2 days after, as before; still only in
# the business's own 08:00 hour; server only; rollback restores zella_business_clock's version exactly, twice; applies
# again; drift refused both ways; zella_business_clock's rollback refuses while this file is applied.
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). Fake data only (SEC-4). Nothing is sent (NN-3).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433} ZPG_TEMPLATE=${ZPG_TEMPLATE:-zpb_live_tpl}
DB=${ZTEST_DB:-zpb_check_renewals}
# the base is production now plus the pending files before this one in the deploy order (tests/lib/pending_until.sh;
# deploy queue repair, 15 Dec 2026): the files this suite once applied itself after production just before #678 are in
# production since, or pending before this file (zella_business_clock, whose zella_check_renewals this file replaces)
"$REPO/tests/lib/build_live.sh" $DB || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Za-z_:]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\|SQL statement\|NOTICE\)' | tail -1; }
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
done_() { "${P[@]}" -d postgres -c "select pg_terminate_backend(pid) from pg_stat_activity where datname = '$DB' and pid <> pg_backend_pid()" > /dev/null
  psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists \"$DB\"" > /dev/null 2>&1; echo "$passes passed, $fails failed"; [ "$fails" = 0 ]; }
"$REPO/tests/lib/pending_until.sh" $DB zella_check_renewals_stripe || { bad "the pending files before sql/zella_check_renewals_stripe.sql"; done_; exit 1; }
F="$REPO/sql/zella_check_renewals_stripe.sql"; RB="$REPO/sql/rollback/zella_check_renewals_stripe_rollback.sql"
md() { q "select md5(pg_get_functiondef('public.zella_check_renewals()'::regprocedure)) || coalesce(array_to_string((select proacl from pg_proc where oid = 'public.zella_check_renewals()'::regprocedure), ','), '')"; }
# a zone whose local hour is 08 now (the job acts for a business only in its own 08:00 hour), and one where it isn't
TZ8=$(q "select name from pg_timezone_names where name like 'Etc/GMT%' and extract(hour from now() at time zone name) = 8 order by name limit 1")
TZX=$(q "select name from pg_timezone_names where name like 'Etc/GMT%' and extract(hour from now() at time zone name) = 14 order by name limit 1")
[ -n "$TZ8" ] && [ -n "$TZX" ] || { bad "no test zones"; done_; exit 1; }
n=0
biz() { # number, zone, provider ('' = none), period end from now -> prints the business id
  local n=$1; shift; local id; id=$(printf 'cb000000-0000-0000-0000-%012d' "$n")
  "${P[@]}" -c "insert into public.businesses (id, name, onboarding_status, timezone) values ('$id', 'Test Renewal Salon $n', 'active', '$1');
    insert into public.subscriptions (business_id, status, provider, current_period_start, current_period_end)
    values ('$id', 'active', nullif('$2', ''), now() + interval '$3' - interval '30 days', now() + interval '$3')" > /dev/null || bad "biz $n"
  echo "$id"; }
st() { q "select status from public.subscriptions where business_id = '$1'"; }
# the job, with each test business's zone chosen again in the SAME transaction (now() is fixed inside it), so crossing
# an hour between the setup and the job can't change which businesses are in their 08:00 hour
job() { q "begin;
  update public.businesses b set timezone = (select name from pg_timezone_names where name like 'Etc/GMT%'
      and extract(hour from now() at time zone name) = case when b.id in ('$XS', '$XP') then 14 else 8 end order by name limit 1)
   where b.id::text like 'cb000000-%';
  select public.zella_check_renewals();
  commit;" > /dev/null; }
fresh() { q "update public.subscriptions set status = 'active', past_due_since = null" > /dev/null; }
SS=$(biz 1 "$TZ8" stripe '2 days'); SP=$(biz 2 "$TZ8" stripe '-3 days')      # Stripe: renewal soon; period ended 3 days ago
MS=$(biz 3 "$TZ8" invoice '2 days'); MP=$(biz 4 "$TZ8" invoice '-3 days')    # another provider, the same two cases
NS=$(biz 5 "$TZ8" '' '2 days')                                             # no provider: renewal soon
XS=$(biz 6 "$TZX" invoice '2 days'); XP=$(biz 7 "$TZX" invoice '-3 days')    # another provider, not its 08:00 hour

# ---- before: the defect
job
[ "$(st "$SS")/$(st "$SP")" = "renewal_due/past_due" ] && ok "before: the daily job marks Stripe rows renewal_due and past due on its own (two rules)" || bad "before $(st "$SS")/$(st "$SP")"
fresh
[ -f "$F" ] || { bad "sql/zella_check_renewals_stripe.sql does not exist yet"; done_; exit 1; }
M0=$(md)
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(md)" = "$M0" ] \
  && ok "refuses to run at repeatable read, changing nothing" || bad "isolation"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)" != "$M0" ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; done_; exit 1; }
M1=$(md)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)" = "$M1" ] && ok "applies again, changing nothing (DB-2)" || bad "twice"
[ "$(q "select has_function_privilege('authenticated', 'public.zella_check_renewals()', 'execute')")/$(q "select has_function_privilege('service_role', 'public.zella_check_renewals()', 'execute')")" = "f/t" ] && ok "grants kept: server only" || bad "grants"

# ---- after
job
[ "$(st "$SS")/$(st "$SP")" = "active/active" ] && ok "Stripe rows: left alone by both loops (the one stop check decides, G-02; B1 still sees active, G-24)" || bad "stripe $(st "$SS")/$(st "$SP")"
[ "$(st "$MS")/$(st "$MP")/$(st "$NS")" = "renewal_due/past_due/renewal_due" ] && ok "non-Stripe rows: renewal_due 3 days ahead and past due 2 days after, as before" || bad "others $(st "$MS")/$(st "$MP")/$(st "$NS")"
[ "$(st "$XS")/$(st "$XP")" = "active/active" ] && ok "still only in the business's own 08:00 hour" || bad "hour $(st "$XS")/$(st "$XP")"
[[ "$("${P[@]}" -c "set role authenticated" -c "select public.zella_check_renewals()" 2>&1)" == *"permission denied"* ]] && ok "a signed in session can't run it (SEC-7)" || bad "auth"

# ---- order and rollback
# the refusal must name zella_check_renewals: the pending files applied after zella_business_clock could otherwise make
# its rollback refuse for another function
[[ "$("${P[@]}" -f "$REPO/sql/rollback/zella_business_clock_rollback.sql" 2>&1)" == *"ROLLBACK_DRIFT: public.zella_check_renewals() has changed"* ]] && [ "$(md)" = "$M1" ] \
  && ok "zella_business_clock's rollback refuses while this file is applied (roll this back first)" || bad "clock rollback order"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(md)" = "$M0" ] && ok "rollback restores zella_business_clock's version exactly (DB-4)" || bad "rollback $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(md)" = "$M0" ] && ok "rollback again changes nothing" || bad "rollback twice"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)" = "$M1" ] && ok "applies again after the rollback" || bad "reapply"
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_check_renewals()'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
MD=$(md)
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && [ "$(md)" = "$MD" ] && ok "apply refuses a changed function, changing nothing (DB-3)" || bad "drift apply"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(md)" = "$MD" ] && ok "rollback refuses a changed function, changing nothing" || bad "drift rollback"
done_
