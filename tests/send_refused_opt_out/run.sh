#!/usr/bin/env bash
# sql/zella_send_refused_opt_out.sql: the last check before a provider, for a number that is no customer: an opt-out wins a tie and an
# opt-in dated in the future doesn't count, a real later START does; another business's rows never count; a customer's answer unchanged.
# On an ISOLATED copy of production now (tests/lib/pending_cycle.sh), never production. Made up data only (SEC-4). BEFORE=1 leaves the file
# out: the checks marked "before" must then hold and the rest fail.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"; DB=${DB:-zsendref_$$}
export ZLIVE_BUSINESSES=1   # a business written as live goes live as a real one, with a fallback number (tests/lib/live_businesses.sql)
. "$REPO/tests/lib/pending_cycle.sh"; pcy_start zella_send_refused_opt_out
A=6a900000-0000-4000-8000-0000000000a1; B=6a900000-0000-4000-8000-0000000000b1
q "insert into public.businesses (id, name, timezone, onboarding_status) values ('$A', 'Opt Out A', 'UTC', 'active'), ('$B', 'Opt Out B', 'UTC', 'active')" > /dev/null
n=100; num() { n=$((n + 1)); N="+15555550$n"; }
say() { q "insert into public.contact_consents (business_id, phone_digits, channel, purpose, status, source, recorded_at) values ('${4:-$A}', public.zella_digits('$N'), '${3:-sms}', 'transactional', '$1', 'import', $2)" | grep -m1 ERROR; }
ask() { q "select coalesce(public.zella_send_refused('${2:-$A}', null, '${1:-sms}', 'transactional', '{}', '$N'), 'may be sent')"; }
T="'2026-12-20 10:00Z'::timestamptz"

if [ "${BEFORE:-0}" = 1 ]; then
  num; say opted_in "$T"; say opted_out "$T"; x=$(ask); num; say opted_out "$T"; say opted_in "$T"; y=$(ask)
  [ "$x$y" != opted_outopted_out ] && ok "before: at the same moment, which one counts is chance ($x, then $y)" || bad "before: the tie is not chance"
  num; say opted_out "$T"; say opted_in "now() + interval '30 days'"; is "before: an opt-in dated next month lets a text go to someone who said STOP" "$(ask)" "may be sent"
  pcy_end; exit
fi
pcy_cycle
num; say opted_in "$T"; say opted_out "$T"; is "at the same moment the opt-out wins, the opt-in written first" "$(ask)" opted_out
num; say opted_out "$T"; say opted_in "$T"; is "and the opt-out written first" "$(ask)" opted_out
num; say opted_out "$T"; say opted_in "now() + interval '30 days'"; is "an opt-in dated in the future doesn't count yet" "$(ask)" opted_out
num; say opted_in "now() - interval '1 hour'"; say opted_out "now() + interval '30 days'"; is "an opt-out counts whatever its date" "$(ask)" opted_out
num; say opted_out "$T"; say opted_in "$T + interval '1 minute'"; is "a real later START lets contact begin again" "$(ask)" "may be sent"
M='{"merged_at": "2026-12-21T10:00:00+00:00", "merge_of": "6a900000-0000-4000-8000-0000000000d1"}'
q "set session_replication_role = replica; insert into public.zella_customer_merges (business_id, dropped_id, kept_id, merged_at) values ('$A', '6a900000-0000-4000-8000-0000000000d1', '6a900000-0000-4000-8000-0000000000d2', '2026-12-21 10:00Z')" | grep -m1 ERROR
num; say opted_out "$T"; say opted_in "$T + interval '2 days'"
# a marker anyone else writes is taken off (zella_consent_customer_guard), so it is put there as the merge itself does
q "set session_replication_role = replica; update public.contact_consents set evidence = '$M' where phone_digits = public.zella_digits('$N') and status = 'opted_in'" | grep -m1 ERROR
is "an opt-in a merge brought in, dated after the merge, never counts" "$(ask)" opted_out
num; is "nobody asked anything: a number with no answer may be contacted" "$(ask)" "may be sent"
num; say opted_out "$T" sms "$B"; is "another business's STOP is not ours, and ours not theirs" "$(ask sms) $(ask sms "$B")" "may be sent opted_out"
num; say opted_out "$T" sms; is "a STOP to texts is not a no to calls" "$(ask call) $(ask sms)" "may be sent opted_out"
# through the step right before the phone company, as the calls workflow asks it
num; say opted_out "$T" call; say opted_in "$T" call
CB=$(q "insert into public.callbacks (business_id, contact_number, reason, due_at, status, auto_call, attempts, max_attempts, locked_at) values ('$A', '$N', 'requested', now(), 'in_progress', true, 1, 2, now()) returning id")
has "a callback to that number is refused right before dialing" "$(q "select public.zella_call_attempt_begin('callback', '$CB', 'as', 'pn')")" opted_out
# a customer's answer is zella_can_contact's, as before
C=$(q "insert into public.customers (business_id, first_name, phone) values ('$A', 'Ana', '+15555550199') returning id"); N=+15555550199
is "a customer who agreed to nothing and refused nothing, then said STOP" "$(q "select coalesce(public.zella_send_refused('$A', '$C', 'sms', 'transactional', '{}'), 'may be sent')") $(say opted_out "$T"; q "select public.zella_send_refused('$A', '$C', 'sms', 'transactional', '{}')")" "may be sent opted_out"
# an email to an address that is no customer: this check isn't asked about it, because such an email can't be written at all (the file's header)
mail() { q "select public.zella_log_outbound_email('$A', $1, '$2', 'a@example.com', 'Hello', 'Hello', '<p>Hello</p>', 'sro-mail-$3')::text"; }
q "insert into public.contact_consents (business_id, email_lower, channel, purpose, status, source, recorded_at) values ('$A', 'lead@example.com', 'email', 'transactional', 'opted_out', 'import', $T)" | grep -m1 ERROR
has "an email to an address that is no customer, which said no, is refused" "$(mail null lead@example.com 1)" DESTINATION_MISMATCH
has "and to one that said nothing" "$(mail null other@example.com 2)" DESTINATION_MISMATCH
L=$(q "insert into public.customers (business_id, first_name, email) values ('$A', 'Lee', 'Lead@Example.com') returning id")
has "once that person is a customer, the no given by address alone still counts" "$(mail "'$L'" lead@example.com 3)" opted_out
is "no such email was kept" "$(q "select count(*) from public.email_messages where business_id = '$A'")" 0
# a STOP being written while the last check runs: the check waits for it, then refuses
num; ("${PD[@]}" -c begin -c "insert into public.contact_consents (business_id, phone_digits, channel, purpose, status, source, recorded_at) values ('$A', public.zella_digits('$N'), 'sms', 'transactional', 'opted_out', 'import', now())" -c "select pg_sleep(2)" -c commit > /dev/null) & h=$!
for i in $(seq 60); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and wait_event = 'PgSleep'")" != 0 ] && break; sleep 0.05; done
s=$(date +%s%N); r=$(ask); t=$(( ($(date +%s%N) - s) / 1000000 )); wait $h; is "a STOP being saved at that moment is waited for, then wins" "$r $([ $t -gt 700 ] && echo waited)" "opted_out waited"
is "nobody signed in or out can ask" "$(q "select has_function_privilege('authenticated', 'public.zella_send_refused(uuid,uuid,text,text,jsonb,text)', 'execute') or has_function_privilege('anon', 'public.zella_send_refused(uuid,uuid,text,text,jsonb,text)', 'execute')")" f
pcy_drift "create or replace function public.zella_send_refused(p_business_id uuid, p_customer_id uuid, p_channel text, p_purpose text, p_meta jsonb, p_number text default null) returns text language sql as \$\$ select null::text \$\$"
pcy_end
