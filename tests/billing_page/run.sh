#!/usr/bin/env bash
# The Billing page's reads (sql/zella_billing_page.sql, D-379) on an ISOLATED copy of production now (tests/lib/pending_cycle.sh), never production (QA-1). Made up
# people, businesses, usage, invoices and charges only (SEC-4: fixture.sql, scale.sql). BEFORE=1 runs the same checks without the file: they must fail (QA-3).
# Checks: who reads each (every role, another business, signed out, without the second step), two businesses that never mix, days and months cut on each
# business's own clock, a business with nothing, part paid and refunded charges, the days adding up to the overview's figures, 20,000 charges answered fast;
# twice, exact rollback, drift.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"; DB=${DB:-zbillpg_$$}
. "$REPO/tests/lib/pending_cycle.sh"; pcy_start zella_billing_page; pcy_cycle
Z=6dc00000-0000-4000-8000-0000000000; U=6dc00000-0000-4000-8000-0000000001; A=${Z}a1; B=${Z}b1; C=${Z}c1; S=${Z}d1
# A (Los Angeles): 01 owner, 02 Admin, 03 manager, 04 staff, 05 viewer, 06 left. B (Kolkata): 09 owner. C (nothing at all): 08 owner. S (many charges): 11 owner.
# 07 a Zella Voice admin who reads billing, 10 one who doesn't. 02 and 09 have a second step set up
o=$("${PD[@]}" -v Z="$Z" -v U="$U" -f "$HERE/fixture.sql" 2>&1) || { echo "FAIL fixtures: $(grep -m1 ERROR <<< "$o")"; exit 1; }
said() { local o; o=$(cat); if [[ "$o" == *ERROR* ]]; then sed -nE 's/.*ERROR: +([A-Z_]+|permission denied).*/\1/p' <<< "$o" | head -1; else echo "$o"; fi; }
ask() { asq "$U$1" "select $2" | said; }                                       # signed in, the second step done
ask1() { q "begin; $(as "$U$1" aal1) select $2; commit" | sed '1d' | said; }   # signed in, without it
may() { local o; o=$("${3:-ask}" "$1" "public.$2"); [[ "$o" == [\{\[]* ]] && echo yes || echo "${o:-nothing}"; }   # yes, or why not
all() { local n; for n in 01 02 03 04 05 06 07 08 09 10; do may "$n" "$1"; done | xargs; }
out() { q "begin; $1 select public.$2; commit" | said; }                       # not signed in
ANON="set local role anon;"; NOSUB="select set_config('request.jwt.claims', '{\"role\":\"authenticated\"}', true); set local role authenticated;"; SRV="set local role service_role;"
TA=$(q "select (now() at time zone 'America/Los_Angeles')::date"); TB=$(q "select (now() at time zone 'Asia/Kolkata')::date")
da() { q "select '$TA'::date - ($1)"; }; db() { q "select '$TB'::date - ($1)"; }
mo() { q "select to_char(date_trunc('month', '$1'::date) - interval '$2 months', 'YYYY-MM')"; }

echo "-- who reads the usage by day and what was billed: exactly who reads the overview"
OV=$(all "zella_billing_overview('$A')")
is "the owner and a Zella Voice admin who reads billing; no Admin, manager, staff, viewer, nobody who left, no other business" "$(all "zella_billing_usage_days('$A')")" "yes NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED yes NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED"
is "person for person what the overview answers" "$(all "zella_billing_usage_days('$A')")" "$OV"
is "what was billed too" "$(all "zella_billing_period_charges('$A')")" "$OV"
is "not signed in: refused, and server code has no use for them" "$(for f in "zella_billing_usage_days('$A')" "zella_billing_period_charges('$A')"; do out "$ANON" "$f"; out "$NOSUB" "$f"; out "$SRV" "$f"; done | xargs)" "permission denied NOT_ALLOWED permission denied permission denied NOT_ALLOWED permission denied"
is "without the second step the days answer as the overview does" "$(may 09 "zella_billing_usage_days('$B')" ask1)" "$(may 09 "zella_billing_overview('$B')" ask1)"
is "the invoices ask for it, as the owner's invoice list does" "$(may 09 "zella_billing_period_charges('$B')" ask1) $(may 07 "zella_billing_period_charges('$A')" ask1) $(may 09 "zella_billing_period_charges('$B')")" "$(may 09 "zella_owner_invoices('$B')" ask1) MFA_REQUIRED yes"

echo "-- usage by day"
days() { ask "$1" "(select string_agg(concat_ws(':', x ->> 'day', x ->> 'minutes', x ->> 'texts', x ->> 'emails'), ' ' order by x ->> 'day') from jsonb_array_elements(public.zella_billing_usage_days('$2') -> 'days') x where $3)"; }
sums() { ask "$1" "(select concat_ws(' ', sum((x ->> 'minutes')::numeric), sum((x ->> 'texts')::numeric), sum((x ->> 'emails')::numeric)) from jsonb_array_elements(public.zella_billing_usage_days('$2') -> 'days') x)"; }
used() { ask "$1" "(select concat_ws(' ', (o #>> '{usage,minutes,used}')::numeric, (o #>> '{usage,texts,used}')::numeric, (o #>> '{usage,emails,used}')::numeric) from public.zella_billing_overview('$2') o)"; }
apart() { ask "$1" "(select concat_ws(' ', r #>> '{not_dated,minutes}', r #>> '{not_dated,texts}', r #>> '{not_dated,emails}') from public.zella_billing_usage_days('$2') r)"; }
NONE="(x ->> 'minutes')::numeric <> 0 or (x ->> 'texts')::numeric <> 0 or (x ->> 'emails')::numeric <> 0"
is "each on the day it happened in Los Angeles: 11:45 PM on the first evening, 11:30 PM, half past midnight; minutes given back come off the call's own day" "$(days 01 "$A" "$NONE")" "$(da 9):12.5:0:0 $(da 3):0:40:0 $(da 2):10:0:0 $(da 1):18:70:31"
is "every day of the period up to today, the empty ones too, and the period's own first and last day" "$(ask 01 "(select concat_ws(' ', jsonb_array_length(r -> 'days'), r #>> '{days,0,day}', r #>> '{days,9,day}', r #>> '{period,from}', r #>> '{period,to}', r ->> 'time_zone') from public.zella_billing_usage_days('$A') r)")" "10 $(da 9) $TA $(da 9) $(da -21) America/Los_Angeles"
is "the days add up to what the overview says was used" "$(sums 01 "$A")" "$(used 01 "$A")"
is "40.5 minutes (two given back), 110 texts, 31 emails, and nothing apart" "$(sums 01 "$A") | $(apart 01 "$A")" "40.5 110 31 | 0 0 0"
is "a Zella Voice admin who reads billing sees the same" "$(sums 07 "$A")" "$(used 07 "$A")"
want=""; for i in 4 3 2 1 0; do d=$(db $i); [ "$d" = "$(da 1)" ] && want+="$d:7:0:0 " || want+="$d:0:0:0 "; done
is "the same moment is the next day in Kolkata; B's days are its own, A's minutes are not among them" "$(days 09 "$B" true)" "${want% }"
is "B adds up too" "$(sums 09 "$B") | $(ask 09 "(select concat_ws(' ', r #>> '{period,from}', r #>> '{period,to}', r ->> 'time_zone') from public.zella_billing_usage_days('$B') r)")" "$(used 09 "$B") | $(db 4) $(db -26) Asia/Kolkata"
is "a business with no plan and no period: no days" "$(ask 08 "public.zella_billing_usage_days('$C')")" '{"days": [], "period": null}'
# a pack: its minutes count on their day; then it is refunded, and what was left of it is marked used (zella_stripe_on_refund_created does exactly this)
q "insert into public.allowance_buckets (business_id, period_id, resource, kind, pack_purchase_id, granted, expires_at) select business_id, period_id, resource, 'pack', id, quantity, now() + interval '80 days' from public.pack_purchases where idempotency_key = 'bp-pack-a-0001';
   select public.zella_usage_consume('$A', 'minutes', 5, 'bp-call-a-0004', 'call', '${Z}f8', null, now())" > /dev/null
is "minutes from a pack count on their day, and the days still add up" "$(days 01 "$A" "x ->> 'day' = '$TA'") | $(sums 01 "$A")" "$TA:5:0:0 | $(used 01 "$A")"
q "update public.allowance_buckets set used = granted where pack_purchase_id = (select id from public.pack_purchases where idempotency_key = 'bp-pack-a-0001')" > /dev/null
is "what was left of a refunded pack is on no day: it is given apart, and with it the figures still agree" "$(sums 01 "$A") | $(apart 01 "$A") | $(ask 01 "(select (select sum((x ->> 'minutes')::numeric) from jsonb_array_elements(r -> 'days') x) + (r #>> '{not_dated,minutes}')::numeric from public.zella_billing_usage_days('$A') r)")" "45.5 110 31 | 95 0 0 | $(ask 01 "(public.zella_billing_overview('$A') #>> '{usage,minutes,used}')::numeric")"

echo "-- what was billed in this period"
pc() { ask "$1" "(select $3 from public.zella_billing_period_charges('$2') r)"; }
ITEMS="(select string_agg(concat_ws(':', i ->> 'kind', i ->> 'label', i ->> 'minor'), ' | ' order by n) from jsonb_array_elements(r -> 'items') with ordinality t(i, n))"
TOTALS="concat_ws(' ', r ->> 'currency', r ->> 'total_minor', r ->> 'paid_minor', r ->> 'due_minor', r #>> '{packs_on_card,minor}', r #>> '{packs_on_card,count}')"
INVS="(select string_agg((i ->> 'description') || case when (i ->> 'in_period')::boolean then ' *' else '' end, ' | ' order by n) from jsonb_array_elements(r -> 'invoices') with ordinality t(i, n))"
is "by plan, add ons and packs; a line whose price is another business's, or nobody's, is \"other\"; void and draft invoices, last month's pack, a pack given and one not paid yet are left out" "$(pc 01 "$A" "$ITEMS")" "plan:Nova plan:49900 | addons:Add ons:4900 | packs:Packs:3000 | other:Other:1500"
is "the total, what of it is paid and what is due, and the pack charged to the card with no invoice" "$(pc 01 "$A" "$TOTALS")" "usd 59300 57800 1500 3000 1"
is "the parts add up to the total, for the period the overview shows" "$(pc 01 "$A" "concat_ws(' ', (select sum((i ->> 'minor')::bigint) from jsonb_array_elements(r -> 'items') i) = (r ->> 'total_minor')::bigint, (r #>> '{period,from}')::timestamptz = (public.zella_billing_overview('$A') #>> '{period,from}')::timestamptz)")" "t t"
is "each invoice said plainly, from its lines (* in this period)" "$(pc 01 "$A" "$INVS")" "Invoice * | Extra number for Main Street * | Nova plan * | Nova plan and add ons * | Nova plan, setup fee and 100 minutes pack | Final bill"
is "the same invoices as the owner's list, in its order" "$(ask 01 "(select concat_ws(' ', (select jsonb_agg(i -> 'id') from jsonb_array_elements(public.zella_billing_period_charges('$A') -> 'invoices') i) = (select jsonb_agg(i -> 'id') from jsonb_array_elements(public.zella_owner_invoices('$A')) i), jsonb_array_length(public.zella_owner_invoices('$A'))))")" "t 6"
q "set session_replication_role = replica; insert into public.billing_invoices (business_id, stripe_invoice_id, kind, status, number, total_minor, amount_due_minor, amount_paid_minor, lines, livemode, stripe_created_at)
   values ('$A', 'in_bpA_6', 'upgrade', 'paid', 'ZV-0006', 9000, 0, 9000, '[{\"amount\": -20000, \"price\": \"price_bpA_plan\"}, {\"amount\": 30000, \"price\": \"price_bpA_apex\"}]', false, now())" > /dev/null
is "a plan change: both plans' lines are the plan's, what the lines don't add up to (a discount) is \"other\", and no one plan is named" "$(pc 01 "$A" "$ITEMS") | $(pc 01 "$A" "$TOTALS") | $(pc 01 "$A" "r #>> '{invoices,0,description}'")" "plan:Plan:59900 | addons:Add ons:4900 | packs:Packs:3000 | other:Other:500 | usd 68300 66800 1500 3000 1 | Plan change"
is "B has its own, in its own period" "$(pc 09 "$B" "$ITEMS") | $(pc 09 "$B" "$TOTALS") | $(pc 09 "$B" "$INVS")" "plan:Core plan:29900 | addons:Add ons:0 | packs:Packs:1800 | usd 31700 31700 0 1800 1 | Core plan *"
is "a business with nothing: zeros, no period, no invoices" "$(pc 08 "$C" "$ITEMS") | $(pc 08 "$C" "$TOTALS") | $(pc 08 "$C" "concat_ws(' ', coalesce(r ->> 'period', 'no period'), r ->> 'invoices')")" "plan:Plan:0 | addons:Add ons:0 | packs:Packs:0 | usd 0 0 0 0 0 | no period []"

echo "-- the business's own customer charges"
cs() { ask "$1" "(select $3 from public.zella_charges_summary('$2') r)"; }
reads() { local n o; for n in 01 02 03 04 05 06 07 08 09 10; do o=$("$1" "$n" "$2"); [[ "$o" == [\{t]* ]] && echo yes || echo no; done | xargs; }
is "owner, Admin, manager and staff; no viewer, nobody who left, no Zella Voice admin, no other business" "$(all "zella_charges_summary('$A')")" "yes yes yes yes NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED"
is "person for person who reads the charges themselves" "$(reads ask "public.zella_charges_summary('$A')")" "$(reads ask "(select count(*) > 0 from public.customer_charges where business_id = '$A')")"
is "without the second step: not the summary, as not the charges" "$(may 02 "zella_charges_summary('$A')" ask1) $(reads ask1 "public.zella_charges_summary('$A')")" "MFA_REQUIRED $(reads ask1 "(select count(*) > 0 from public.customer_charges where business_id = '$A')")"
is "not signed in: refused, and server code has no use for it" "$(out "$ANON" "zella_charges_summary('$A')") $(out "$NOSUB" "zella_charges_summary('$A')") $(out "$SRV" "zella_charges_summary('$A')")" "permission denied NOT_ALLOWED permission denied"
AGING="(select string_agg(concat_ws(':', a ->> 'bucket', a ->> 'minor', a ->> 'count'), ' ' order by n) from jsonb_array_elements(r -> 'aging') with ordinality t(a, n))"
MONTHS="(select string_agg(concat_ws(':', m ->> 'month', m ->> 'minor'), ' ' order by n) from jsonb_array_elements(r -> 'received_months') with ordinality t(m, n))"
METHODS="coalesce((select string_agg(concat_ws(':', m ->> 'method', m ->> 'minor'), ' ' order by n) from jsonb_array_elements(r -> 'methods') with ordinality t(m, n)), 'none')"
OWED="concat_ws(' ', r #>> '{unpaid,minor}', r #>> '{unpaid,count}')"; REC="concat_ws(' ', r #>> '{received,this_month_minor}', r #>> '{received,last_month_minor}')"
OVERDUE="concat_ws(' ', r #>> '{overdue,minor}', r #>> '{overdue,count}', coalesce(r #>> '{overdue,oldest,number}', 'none'), r #>> '{overdue,oldest,days}', r #>> '{overdue,oldest,charge_id}')"
is "still to pay: invoices, a deposit and a fee, part paid and part refunded ones by their balance; never a gift card, an estimate, a void or a refunded one, or another currency" "$(cs 04 "$A" "concat_ws(' ', r ->> 'currency', $OWED, r ->> 'other_currency_count')")" "USD 26800 9 1"
is "it is the balance zella_charge_balance gives, charge by charge" "$(cs 01 "$A" "(r #>> '{unpaid,minor}')::bigint = (select sum((public.zella_charge_balance(c.id) ->> 'balance_minor')::bigint) from public.customer_charges c where c.business_id = '$A' and c.currency = 'USD' and c.kind in ('invoice', 'deposit', 'no_show_fee') and c.status in ('open', 'partially_paid'))")" t
is "overdue: due before today on the business's clock (due today is not), and the oldest" "$(cs 03 "$A" "$OVERDUE")" "20600 7 INV-1001 40 ${Z}11"
is "by how late: not due, 1 to 7 days, 8 to 30, over 30" "$(cs 02 "$A" "$AGING")" "not_due:6200:2 1_7:5700:2 8_30:4800:3 over_30:10100:2"
is "open estimates: the ones still proposed" "$(cs 01 "$A" "concat_ws(' ', r #>> '{estimates_open,minor}', r #>> '{estimates_open,count}')")" "34100 2"
is "received: payments less refunds; 11:30 PM on the last day of last month in Los Angeles is last month's; using up a gift card, or paying an invoice with one, is not money in again" "$(cs 01 "$A" "$REC")" "3200 15000"
is "the last six months on the business's clock, the empty ones too, and nothing older" "$(cs 01 "$A" "$MONTHS")" "$(mo "$TA" 5):0 $(mo "$TA" 4):6000 $(mo "$TA" 3):0 $(mo "$TA" 2):0 $(mo "$TA" 1):15000 $(mo "$TA" 0):3200"
is "this month by method, less refunds; one that comes to nothing is left out" "$(cs 01 "$A" "$METHODS")" "other:2200 cash:1000"
is "today is the business's own day" "$(cs 01 "$A" "concat_ws(' ', r ->> 'today', r ->> 'time_zone')") | $(cs 09 "$B" "concat_ws(' ', r ->> 'today', r ->> 'time_zone')")" "$TA America/Los_Angeles | $TB Asia/Kolkata"
is "no customer's name, phone or email, and no field that could hold one" "$(cs 01 "$A" "concat_ws(' ', (r::text ~ 'Ana|Example|5555|@')::text, (select string_agg(k, ' ' order by k) from jsonb_object_keys(r) k))")" "false aging currency estimates_open methods other_currency_count overdue received received_months time_zone today unpaid"
is "B's own, in its own currency: half past midnight on the first in Kolkata is this month's" "$(cs 09 "$B" "concat_ws(' | ', r ->> 'currency', $OWED, $OVERDUE, $REC, $METHODS)")" "INR | 110000 1 | 110000 1 INV-1001 2 ${Z}41 | 1100 0 | other:1100"
is "a business with nothing: zeros, the four buckets and six months all the same" "$(cs 08 "$C" "concat_ws(' | ', r ->> 'currency', $OWED, $OVERDUE, $REC, $METHODS, $AGING, (select count(*) from jsonb_array_elements(r -> 'received_months') m where (m ->> 'minor')::bigint = 0), concat_ws(' ', r #>> '{estimates_open,minor}', r #>> '{estimates_open,count}'))")" "USD | 0 0 | 0 0 none | 0 0 | none | not_due:0:0 1_7:0:0 8_30:0:0 over_30:0:0 | 6 | 0 0"
# a payment and then a refund, through the one function that writes them
q "select public.zella_charge_payment_write(null, 'manual', '${Z}11', 'payment', 4000, 'cash', null, null, null)" > /dev/null; one=$(cs 01 "$A" "concat_ws(' ', $OWED, $REC)")
q "select public.zella_charge_payment_write(null, 'manual', '${Z}11', 'refund', 1000, 'cash', null, null, null)" > /dev/null
is "a payment lowers what is owed and is received; a refund puts it back and takes it off" "$one | $(cs 01 "$A" "concat_ws(' ', $OWED, $REC)")" "22800 9 7200 15000 | 23800 9 6200 15000"

echo "-- many charges"
o=$("${PD[@]}" -v S="$S" -f "$HERE/scale.sql" 2>&1) || bad "scale data: $(grep -m1 ERROR <<< "$o")"
is "20,000 charges and 30,000 payments of one business" "$(tail -1 <<< "$o") | $(cs 11 "$S" "$OWED")" "20000 charges, 30000 payments | 102000000 12000"
ms=$({ echo "begin; $(as "${U}11")"; for i in 1 2 3 4 5; do echo "select clock_timestamp() as t0 \\gset"; echo "select public.zella_charges_summary('$S') is not null as answered \\gset"
       echo "select 'ms ' || round(extract(epoch from clock_timestamp() - :'t0'::timestamptz) * 1000);"; done; echo "commit;"; } | "${PD[@]}" 2>&1 | awk '$1 == "ms" && (m == "" || $2 < m) {m = $2} END {print m}')
[ -n "$ms" ] && [ "$ms" -lt 300 ] && ok "answered in $ms ms when warm (the best of five, under 300)" || bad "20,000 charges took '${ms:-no answer}' ms, more than 300"
is "the other businesses' figures are still their own" "$(cs 01 "$A" "$OWED") | $(cs 09 "$B" "$OWED")" "23800 9 | 110000 1"

pcy_drift "do \$\$ begin execute replace(pg_get_functiondef('public.zella_charges_summary(uuid)'::regprocedure), 'over_30', 'over_31'); end \$\$"
pcy_end
