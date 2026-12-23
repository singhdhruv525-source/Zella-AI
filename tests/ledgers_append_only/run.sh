#!/usr/bin/env bash
# sql/zella_ledgers_append_only.sql (BIL-2; audit R5-3): usage_records and money_ledger refuse changes. On an isolated copy of
# production now, never production. BEFORE=1 runs the same checks without the file.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; DB=${DB:-zledgers_$$}
. "$REPO/tests/owner_plan_change/lib.sh" > /dev/null; . "$REPO/tests/lib/pending_cycle.sh"
pcy_start zella_ledgers_append_only; pcy_cycle
A=$(zf_business "Ledger Salon"); X=$(zf_business "Leaving Salon"); C=ed600000-0000-4000-8000-0000000000c1; ADM=ed600000-0000-4000-8000-000000000001
zf_person "$ADM" adm@ledger.test
q "insert into public.customers (id, business_id, first_name, last_name, phone) values ('$C', '$A', 'Pat', 'Lee', '+15555550177')" > /dev/null
call() { q "insert into public.calls (business_id, customer_id, direction, status, external_call_id, from_number, started_at, ended_at, duration_seconds, ai_handled) values ('$1', $4, 'inbound', 'completed', '$2', '+15555550177', now() - interval '1 hour', now() - interval '50 minutes', $3, true); select public.zella_process_call_usage(id) from public.calls where external_call_id = '$2'" > /dev/null; }
call "$A" led-1 61 "'$C'"; call "$X" led-x 61 null
o=$(q "insert into public.ledger_operation_keys (business_id, operation_key) values ('$A', 'ledger-test-1'); insert into public.money_ledger (business_id, operation_key, account, amount_minor) values ('$A', 'ledger-test-1', 'cash', 1000), ('$A', 'ledger-test-1', 'revenue', -1000)")
is "two usage records and two ledger rows" "$(q "select (select count(*) from public.usage_records) || '/' || (select count(*) from public.money_ledger)")" "2/2"
R="where business_id = '$A'"
for c in "quantity = 9" "duration_seconds = 9" "billable_seconds = 9" "business_id = '$X'" "source_id = gen_random_uuid()" "call_id = null" "occurred_at = now()" "policy = '{}'" "metadata = '{\"a\": 1}'" "status = 'reversed'" "entry_kind = 'reversal'" "idempotency_key = 'other-key'"; do
  has "a usage record's ${c%% =*} can't change" "$(q "update public.usage_records set $c $R")" IMMUTABLE; done
has "nor can one be deleted" "$(q "begin; delete from public.usage_records $R; rollback")" IMMUTABLE; has "nor the table emptied" "$(q "begin; truncate public.usage_records cascade; rollback")" IMMUTABLE
has "by the server either" "$(q "begin; set local role service_role; delete from public.usage_records $R; rollback")" IMMUTABLE
for c in "amount_minor = 1" "business_id = '$X'" "account = 'fees'" "created_at = now()"; do has "a ledger row's ${c%% =*} can't change" "$(q "begin; update public.money_ledger set $c $R; rollback")" IMMUTABLE; done
has "nor can one be deleted" "$(q "begin; delete from public.money_ledger; rollback")" IMMUTABLE; has "nor that table emptied" "$(q "begin; truncate public.money_ledger cascade; rollback")" IMMUTABLE
# what the code does today still works
q "update public.calls set duration_seconds = 130 where external_call_id = 'led-1'" > /dev/null; q "select public.zella_process_call_usage(id) from public.calls where external_call_id = 'led-1'" > /dev/null
is "a later length adds a correction and marks the record" "$(q "select string_agg(entry_kind || ':' || duration_seconds || ':' || reconciliation_status, ' ' order by entry_kind desc) from public.usage_records $R")" "usage:61:adjusted adjustment:69:adjusted"
S0=$(q "select md5(string_agg(u::text, ',' order by id)) from public.usage_records u $R")
q "update public.calls set outcome_note = 'Pat Lee wants a call back' where external_call_id = 'led-1'" > /dev/null; o=$(q "select public.zella_erase_customer_records('$A', '$C')"); is "erasing the customer works" "$(grep -m1 ERROR <<< "$o")" ""; is "the words about them are gone from the call" "$(q "select coalesce(outcome_note, 'gone') from public.calls where external_call_id = 'led-1'")" gone
is "and the records are as they were" "$(q "select md5(string_agg(u::text, ',' order by id)) from public.usage_records u $R")" "$S0"
is "a call that is deleted leaves its record, without the link" "$(q "begin; delete from public.calls where external_call_id = 'led-x'; select count(*) || ':' || count(call_id) from public.usage_records where business_id = '$X'; rollback")" "1:0"
is "a business that is deleted takes its usage records with it" "$(q "begin; delete from public.businesses where id = '$X'; select 'left ' || count(*) from public.usage_records where business_id = '$X'; rollback")" "left 0"
# with the deletion file of claude/business-purge-complete, where this tree has it: its own daily job removes a business with usage
# (applied here first when it isn't in this copy yet)
if [ -f "$REPO/sql/zella_business_purge_complete.sql" ]; then
  [ "$(q "select to_regprocedure('public.zella_business_purge_rows(uuid)') is null")" = f ] || run "$REPO/sql/zella_business_purge_complete.sql" > /dev/null || bad "that file doesn't apply here"
  is "that file's purge removes the rows of a business" "$(q "begin; select 'x' from (select public.zella_business_purge_rows('$X')) z; delete from public.businesses where id = '$X'; select 'left ' || count(*) from public.usage_records where business_id = '$X'; rollback" | tail -1)" "left 0"; fi
[ "${BEFORE:-0}" = 1 ] || is "nobody signed in or anonymous can call the trigger's function" "$(q "select has_function_privilege('authenticated', oid, 'execute') or has_function_privilege('anon', oid, 'execute') from pg_proc where proname = 'zella_append_only_trg'")" f
pcy_drift "create or replace function public.zella_append_only_trg() returns trigger language plpgsql as 'begin return new; end'"
pcy_end
