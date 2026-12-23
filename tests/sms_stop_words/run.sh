#!/usr/bin/env bash
# Every opt-out word, and a text Telnyx blocked because of one (sql/zella_sms_stop_words.sql; NN-8, COM-4), on an
# ISOLATED copy of production's database (tests/lib/build_live.sh). Never production; fake numbers; nothing is sent.
# It builds its own database (DB, default zstopw_<pid>) and drops it at the end. BEFORE=1 runs the behaviour checks
# without the file, to show what production does today.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zstopw_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists \"$DB\"" > /dev/null 2>&1' EXIT
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtA -v ON_ERROR_STOP=1 -d "$DB")
F="$REPO/sql/zella_sms_stop_words.sql"; R="$REPO/sql/rollback/zella_sms_stop_words_rollback.sql"
"$REPO/tests/lib/build_live.sh" "$DB" --until zella_sms_stop_words || exit 1
q() { "${P[@]}" -c "$1" 2>&1; }
n=0; fails=0
is() { n=$((n + 1)); if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: got [$2], wanted [$3]"; fails=$((fails + 1)); fi; }
has() { n=$((n + 1)); case "$2" in *"$3"*) echo "PASS $1" ;; *) echo "FAIL $1: got [$2], wanted $3"; fails=$((fails + 1)) ;; esac; }
rb() { "$REPO/sql/rollback/run.sh" "$R" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1; }
FNS="'zella_sms_stop_keyword','zella_handle_inbound_sms_keyword','zella_check_response_times','zella_update_outbound_sms'"
fp() { q "select md5(string_agg(p.oid::regprocedure::text || pg_get_functiondef(p.oid) || coalesce(array_to_string(p.proacl, ','), ''), '|' order by p.oid::regprocedure::text)) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ($FNS)"; }
before=$(fp)
if [ "${BEFORE:-}" != 1 ]; then
  is "the file applies" "$("${P[@]}" -f "$F" 2>&1)" ""; after=$(fp)
  is "a second run changes nothing" "$("${P[@]}" -f "$F" 2>&1)$(fp)" "$after"
fi

B=f8200000-0000-4000-8000-00000000000a; C=f8200000-0000-4000-8000-0000000000c1
is "test data" "$(q "insert into public.businesses (id, name, timezone) values ('$B', 'A Test Salon', 'America/New_York');
  insert into public.customers (id, business_id, first_name, phone) values ('$C', '$B', 'Test', '+15556670001')")" ""

# ---- every word of the list given to Telnyx, as people type it ----
mapfile -t WORDS < <(node --input-type=module -e "
  import { readFileSync } from 'node:fs';
  const s = readFileSync('$REPO/web/supabase/functions/_shared/stopWords.ts', 'utf8');
  for (const w of JSON.parse(s.match(/STOP_WORDS = (\[[^\]]*\])/)[1])) console.log(w);")
is "the shared list has 11 words" "${#WORDS[@]}" 11
i=0
for w in "${WORDS[@]}"; do
  low=${w,,}; mixed="${w:0:1}${low:1}"
  for t in "$w" "$low" "$mixed" " $mixed. " "\"$low\"!" "$w!!"; do
    key=$(echo "$w" | tr -cd 'A-Z')
    is "[$t] is a stop word" "$(q "select public.zella_sms_stop_keyword(\$t\$$t\$t\$)")" "$key"
    i=$((i + 1)); from=$(printf '+1555668%04d' "$i")
    is "[$t] opts out, both kinds" "$(q "select public.zella_handle_inbound_sms_keyword('$B', '$from', \$t\$$t\$t\$) ->> 'action'; select string_agg(purpose || ':' || status || ':' || keyword, ',' order by purpose) from public.contact_consents where phone_digits = public.zella_digits('$from')" | tr '\n' ' ')" "opted_out marketing:opted_out:$key,transactional:opted_out:$key "
  done
done
# the database's words are exactly the shared list's, compared the way the database compares them
is "the database list equals the list given to Telnyx" \
  "$(q "select string_agg(m[1], ',' order by m[1]) from regexp_matches((select prosrc from pg_proc where proname = 'zella_sms_stop_keyword'), '''([A-Z]+)''', 'g') m")" \
  "$(printf '%s\n' "${WORDS[@]}" | tr -cd 'A-Z\n' | LC_ALL=C sort -u | paste -sd,)"
is "no other function has its own copy of the list" "$(q "select string_agg(proname, ',') from pg_proc where pronamespace = 'public'::regnamespace and prosrc ~ '''STOPALL'''")" "zella_sms_stop_keyword"

# ---- ordinary texts that only contain a word are ordinary, exactly as before ----
for t in "cancel my appointment" "Can I cancel?" "at the end of the week" "I quit my job" "please stop by at 5" "opt out of the color add on" "can you revoke my discount code?" "the end" "STOP it" "optional" ""; do
  is "[$t] is not a stop word" "$(q "select coalesce(public.zella_sms_stop_keyword(\$t\$$t\$t\$), '-')")" "-"
done
is "cancel my appointment goes to the business as a text, no opt out" "$(q "select public.zella_handle_inbound_sms_keyword('$B', '+15556670001', 'cancel my appointment') ->> 'action'; select count(*) from public.contact_consents where phone_digits = public.zella_digits('+15556670001')" | tr '\n' ' ')" "reply_received 0 "
is "UNSTOP still opts back in" "$(q "select public.zella_handle_inbound_sms_keyword('$B', '+15556670001', 'Opt out') ->> 'action'; select do_not_sms from public.customers where id = '$C'; select public.zella_handle_inbound_sms_keyword('$B', '+15556670001', 'unstop') ->> 'action'; select do_not_sms from public.customers where id = '$C'" | tr '\n' ' ')" "opted_out t opted_in f "

# ---- the unanswered-text check never asks about a stop word ----
q "delete from public.sms_messages; delete from public.notifications where business_id = '$B'" > /dev/null
q "create or replace function public.zella_business_open(p_business_id uuid, p_at timestamptz default now()) returns jsonb language sql stable as \$\$ select '{\"open\": true}'::jsonb \$\$" > /dev/null
slow() { q "insert into public.sms_messages (business_id, direction, status, from_number, message_body, created_at) values ('$B', 'inbound', 'received', '+15556679$2', \$t\$$1\$t\$, now() - interval '3 hours')" > /dev/null; q "select public.zella_check_response_times()"; }
is "an unanswered REVOKE isn't a waiting text" "$(slow 'Revoke' 001)" 0
is "nor OPT-OUT" "$(slow 'opt-out' 002)" 0
is "nor STOP" "$(slow 'Stop.' 003)" 0
is "a real question still is" "$(slow 'please end my wait' 004)" 1

# ---- Telnyx blocked the text (40300): kept as blocked, and an opt out here ----
C2=f8200000-0000-4000-8000-0000000000c2; M=f8200000-0000-4000-8000-0000000000d1
q "insert into public.customers (id, business_id, first_name, phone) values ('$C2', '$B', 'Test', '+15556670002')" > /dev/null
q "insert into public.sms_messages (id, business_id, customer_id, direction, status, from_number, to_number, message_body) values ('$M', '$B', '$C2', 'outbound', 'queued', '+15555550101', '+15556670002', 'x')" > /dev/null
is "a blocked text is blocked, not failed" "$(q "select public.zella_update_outbound_sms('$M', 'blocked', null, 'The person opted out (code 40300).'); select status from public.sms_messages where id = '$M'" | tr '\n' ' ')" "blocked blocked "
is "the person is opted out of that business's texts, both kinds, once" "$(q "select string_agg(purpose || ':' || status || ':' || source, ',' order by purpose) from public.contact_consents where evidence ->> 'sms_message_id' = '$M'; select do_not_sms from public.customers where id = '$C2'" | tr '\n' ' ')" "marketing:opted_out:system,transactional:opted_out:system t "
has "a blocked text can't be updated or tried again" "$(q "select public.zella_update_outbound_sms('$M', 'sent')")" NOT_FOUND
q "insert into public.sms_messages (id, business_id, customer_id, direction, status, to_number, message_body) values ('${M%1}2', '$B', '$C2', 'outbound', 'queued', '+15556670002', 'x')" > /dev/null
is "a second blocked text adds no second record" "$(q "select public.zella_update_outbound_sms('${M%1}2', 'blocked'); select count(*) from public.contact_consents where evidence ->> 'via' = 'carrier_block'" | tr '\n' ' ')" "blocked 2 "
is "START after that opts them in" "$(q "select public.zella_handle_inbound_sms_keyword('$B', '+15556670002', 'START') ->> 'action'; select do_not_sms from public.customers where id = '$C2'" | tr '\n' ' ')" "opted_in f "
has "any other status is still refused" "$(q "select public.zella_update_outbound_sms('$M', 'delivered')")" INVALID_STATUS

if [ "${BEFORE:-}" != 1 ]; then
  # ---- grants, guard, rollback ----
  is "server only" "$(q "select bool_or(has_function_privilege(r, p.oid, 'execute')) from pg_proc p, unnest(array['anon','authenticated']) r where p.pronamespace = 'public'::regnamespace and p.proname in ($FNS)")" f
  def=$(q "select pg_get_functiondef('public.zella_check_response_times()'::regprocedure)")
  q "create or replace function public.zella_check_response_times() returns integer language sql security definer set search_path = public as 'select 1'" > /dev/null
  has "apply refuses a changed function" "$("${P[@]}" -f "$F" 2>&1)" VERSION_MISMATCH
  drift=$(fp); has "rollback refuses it too" "$(rb)" ROLLBACK_DRIFT; is "and changes nothing" "$(fp)" "$drift"
  q "$def" > /dev/null
  q "create table keep as select * from public.zella_function_archive where migration = 'zella_sms_stop_words'; delete from public.zella_function_archive where migration = 'zella_sms_stop_words'" > /dev/null
  has "rollback refuses without the archived originals" "$(rb)" ROLLBACK_ARCHIVE; is "and changes nothing then either" "$(fp)" "$after"
  q "insert into public.zella_function_archive select * from keep; drop table keep" > /dev/null
  rows=$(q "select count(*) from public.contact_consents")
  rb > /dev/null; is "rollback brings production's versions back exactly" "$(fp)" "$before"
  is "recorded opt outs stay" "$(q "select count(*) from public.contact_consents")" "$rows"
  is "the archive is empty again" "$(q "select count(*) from public.zella_function_archive where migration = 'zella_sms_stop_words'")" 0
  rb > /dev/null; is "a second rollback changes nothing" "$(fp)" "$before"
  is "it applies again" "$("${P[@]}" -f "$F" 2>&1)$(fp)" "$after"
fi
echo "sms_stop_words: $((n - fails)) passed, $fails failed"; [ "$fails" = 0 ]
