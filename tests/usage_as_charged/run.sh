#!/usr/bin/env bash
# sql/zella_usage_as_charged.sql (REQ-BIL-14; audit R5-1): every call minute a person sees is the minute that was charged. On an
# isolated copy of production now, never production. BEFORE=1 runs the same checks without the file: the failing run.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"; DB=${DB:-zusagechg_$$}
. "$REPO/tests/owner_plan_change/lib.sh" > /dev/null; . "$REPO/tests/lib/pending_cycle.sh"
pcy_start zella_usage_as_charged; pcy_cycle
read -r A _ <<< "$(opc_biz "Usage Salon" U1)"; O=$(owner_of "$A"); C=$(zf_business "No Plan Salon")
[[ "$A" =~ ^[0-9a-f-]{36}$ && "$C" =~ ^[0-9a-f-]{36}$ ]] || { bad "fixture: $A $C"; exit 1; }
ADM=f8500000-0000-4000-8000-000000000001; zf_person "$ADM" adm@usage.test; q "insert into public.platform_admins (user_id, role) values ('$ADM', 'zella_owner')" > /dev/null
call() { q "insert into public.calls (business_id, direction, status, external_call_id, from_number, started_at, answered_at, ended_at, duration_seconds, ai_handled, outcome)
  values ('$1', 'inbound', '${4:-completed}', '$2', '+15550001111', now() - interval '1 hour', now() - interval '1 hour', now() - interval '1 hour' + interval '$3 seconds', $3, true, ${5:-null}); select public.zella_process_call_usage(id) ->> 'result' from public.calls where external_call_id = '$2'" | tail -1; }
RANGE="now() - interval '1 day', now() + interval '1 day'"
tot() { q "select public.zella_call_usage_totals('$1', $RANGE) ->> '$2'"; }
bal() { q "select (public.zella_billing_balance('$A', 'minutes') ->> 'used')::numeric::int"; }
rowmin() { q "select string_agg((x ->> 'minutes')::numeric::int::text, ',' order by x ->> 'kind' desc) from jsonb_array_elements(public.zella_call_usage_records('$A', $RANGE, 100) -> 'rows') x where x ->> 'id' in (select u.id::text from public.usage_records u join public.calls c on c.id = u.call_id where c.external_call_id = '$1')"; }
same() { local b; b=$(bal); is "$1: the balance says $2" "$b" "$2"; is "$1: so does the Calling usage total" "$(q "select (public.zella_call_usage_totals('$A', $RANGE) ->> 'usage_minutes')::numeric")" "$2"
  is "$1: and the rows add up to it" "$(q "select sum((x ->> 'minutes')::numeric) from jsonb_array_elements(public.zella_call_usage_records('$A', $RANGE, 100) -> 'rows') x")" "$2"
  is "$1: and the admin's list" "$(asq "$ADM" "select sum((x ->> 'minutes')::numeric) from jsonb_array_elements(public.zella_admin_call_usage('$A', $RANGE, 100) -> 'records') x")" "$2"
  is "$1: and the plan facts" "$(q "select (public.zella_usage_counts('$A', $RANGE) ->> 'voice_minutes')::numeric")" "$2"; }
call "$A" use-61 61 > /dev/null; same "a call of 1 minute 1 second" 2
call "$A" use-10 10 > /dev/null; same "then one of 10 seconds" 2
call "$A" use-spam 125 completed "'spam'" > /dev/null; same "then a spam call" 2
call "$A" use-fail 300 failed > /dev/null; same "then one that failed on our side" 2
call "$A" use-95 95 > /dev/null; same "then one of 95 seconds" 4
q "update public.calls set duration_seconds = 130 where external_call_id = 'use-95'; select public.zella_process_call_usage(id) from public.calls where external_call_id = 'use-95'" > /dev/null
same "corrected to 130 seconds" 5; is "the call shows 2 and its correction 1" "$(rowmin use-95)" "2,1"
q "update public.calls set outcome = 'spam' where external_call_id = 'use-61'" > /dev/null; same "the first call marked spam later" 3; is "that call shows 0" "$(rowmin use-61)" 0
q "update public.calls set outcome = 'spam' where external_call_id = 'use-95'" > /dev/null; same "the corrected one marked spam too" 0; is "both its rows show 0" "$(rowmin use-95)" "0,0"
q "update public.calls set outcome = null where external_call_id = 'use-95'" > /dev/null; same "and unmarked again" 3
is "the seconds of the records are what the provider said" "$(q "select string_agg(duration_seconds::text, ',' order by occurred_at, idempotency_key) from (select u.duration_seconds, date_trunc('day', u.occurred_at) occurred_at, u.idempotency_key from public.usage_records u where business_id = '$A') z")" "10,61,95,35,300,125"
is "the total call time too" "$(tot "$A" duration_seconds)" 626
is "4 of the 5 calls are not counted" "$(tot "$A" calls)/$(tot "$A" calls_not_counted)" "5/4"
is "the kinds add up" "$(q "select (public.zella_call_usage_totals('$A', $RANGE) #>> '{by_category,inbound_ai,minutes}')::numeric")" 3
# a charge that failed: the balance is right about what was taken, so the page says the same
q "alter table public.usage_charges disable trigger user; delete from public.usage_charges where source_id = (select id from public.calls where external_call_id = 'use-95'); alter table public.usage_charges enable trigger user" > /dev/null
is "a call whose charge isn't there shows what was taken: nothing" "$(rowmin use-95)" "0,0"
# no plan: nothing is charged, so the rule itself gives the minutes
call "$C" use-c1 61 > /dev/null; call "$C" use-c2 14 > /dev/null; call "$C" use-c3 15 > /dev/null; call "$C" use-c4 90 completed "'spam'" > /dev/null
is "a business without a plan: 61 s, 14 s, 15 s and a spam call are 2 + 0 + 1 + 0" "$(q "select (public.zella_call_usage_totals('$C', $RANGE) ->> 'usage_minutes')::numeric")" 3
# the display's rule and the charging step agree on every length and mark
q "insert into public.calls (business_id, direction, status, external_call_id, started_at, ended_at, duration_seconds, ai_handled, outcome, metadata)
  select '$A', 'inbound', case when n % 7 = 0 then 'failed' else 'completed' end, 'grid-' || n, now() - interval '2 hours', now() - interval '1 hour', n * 5, true, case when n % 5 = 0 then 'spam' end,
         case when n % 11 = 0 then '{\"spam\": \"yes\"}'::jsonb else '{}'::jsonb end from generate_series(0, 60) n;
  select count(public.zella_process_call_usage(id)) from public.calls where external_call_id like 'grid-%'" > /dev/null
is "61 calls of 0 to 300 seconds, some spam or failed: each shows what it was charged" "$(q "select count(*) || '/' || count(*) filter (where (x ->> 'minutes')::numeric is distinct from coalesce((select sum(g.quantity) from public.usage_charges g where g.source_id = u.call_id), 0))
  from (select r from generate_series(0, 1) p, lateral jsonb_array_elements(public.zella_call_usage_records('$A', $RANGE, 100, 100 * p) -> 'rows') r) y(x) join public.usage_records u on u.id = (x ->> 'id')::uuid join public.calls c on c.id = u.call_id where c.external_call_id like 'grid-%'")" "61/0"
is "the policy shown is the charging rule" "$(q "select p ->> 'increment_seconds' || ' ' || (p ->> 'rounding') || ' ' || (p ->> 'ignore_under_seconds') from public.zella_usage_policy() p")" "60 up 15"
is "it follows the owner's own setting" "$(q "begin; alter table public.platform_settings disable trigger user; insert into public.platform_settings (key, value) values ('billing_rules', '{\"min_call_seconds\": 20}') on conflict (key) do update set value = excluded.value; select public.zella_usage_policy() ->> 'ignore_under_seconds'; rollback")" 20
is "the owner's page gets the rule" "$(asq "$O" "select public.zella_call_usage_summary('$A') #>> '{counting,ignore_under_seconds}'")" 15
is "the notices read the balance" "$(q "select ((public.zella_call_allowance('$A') ->> 'consumed_minutes')::numeric = (public.zella_billing_balance('$A', 'minutes') ->> 'used')::numeric)::text")" true
has "another business's owner can't read it" "$(asq "$(owner_of "$C")" "select public.zella_call_usage_summary('$A')")" NOT_ALLOWED
[ "${BEFORE:-0}" = 1 ] || has "nobody signed in reaches the new function" "$(asq "$O" "select * from public.zella_call_minutes('{}')")" "permission denied"
# a period of its own: three calls of 61 seconds and one of 10 are 6 minutes everywhere
read -r D _ <<< "$(opc_biz "Six Minutes" S6)"; L=$(zf_business "Old Plan Salon")
q "with p as (insert into public.plans (name, slug, limits) values ('Old shared plan', 'old-shared-test', '{\"voice_minutes\": 6}') returning id)
  insert into public.subscriptions (business_id, plan_id, status, current_period_start, current_period_end) select '$L', id, 'active', now() - interval '5 days', now() + interval '25 days' from p" | sed 's/^/fixture: /'
for b in "$D" "$L"; do for n in 1 2 3; do call "$b" "six-${b:0:8}-$n" 61 > /dev/null; done; call "$b" "six-${b:0:8}-4" 10 > /dev/null; done
is "6 minutes from the balance" "$(q "select (public.zella_billing_balance('$D', 'minutes') ->> 'used')::numeric::int")" 6
for b in "a saved plan $D" "an old shared plan $L"; do i=${b##* }; w=${b% *}
  is "$w: the allowance" "$(q "select (public.zella_call_allowance('$i') ->> 'consumed_minutes')::numeric::int")" 6
  is "$w: the entitlements, both functions" "$(q "select (public.zella_business_entitlements_internal('$i') #>> '{usage,voice_minutes}')::numeric::int")/$(asq "$(owner_of "$i")" "select (public.zella_business_entitlements('$i') #>> '{usage,voice_minutes}')::numeric::int")" "6/6"
  is "$w: the usage screen" "$(asq "$(owner_of "$i")" "select (public.zella_call_usage_summary('$i') #>> '{totals,usage_minutes}')::numeric::int")" 6; done
is "the platform's numbers grow by the same 12" "$(q "select (public.zella_platform_metrics(now() - interval '1 day', now() + interval '1 minute') #>> '{usage,ai_call}')::numeric = (select sum(g.quantity) from public.usage_charges g where g.source_kind = 'call') + 6 + 3 as x")" t
# the call gate: whole minutes never close a phone sooner than the real call time (193 seconds of 6 minutes here)
is "6 of 6 whole minutes, 3 minutes of real time: the phone still answers" "$(q "select (public.zella_call_allowance('$L') ->> 'exhausted') || ' ' || (public.zella_call_entitlement_check('$L') ->> 'status')")" "false active"
call "$L" six-long 400 > /dev/null; is "past the real time too: used up, as before" "$(q "select public.zella_call_allowance('$L') ->> 'exhausted'")" true
is "the usage status still says it reads the ledger" "$(q "select public.zella_call_usage_status() ->> 'usage_counts_from_ledger'")" true
pcy_drift "create or replace function public.zella_usage_policy() returns jsonb language sql stable security definer set search_path to 'public' as 'select ''{}''::jsonb'"
pcy_end
