#!/usr/bin/env bash
# Zella Voice: zella_erase_customer_unkeyed_copies on the isolated build of production's schema (QA-1; never production). Each case applies the
# files it stacks on first (the earlier follow ups). The flow (flow.sql) fails before this file (QA-3) and
# passes after it; #686's flow (tests/erase_customer_everything/flow.sql) still passes. retry.sql: no event of an
# erased customer is ever run again, by any of the three ways back. The rollback restores every
# changed function exactly (definition, owner, grants). Run-unique database and template names, claimed for the whole
# run; only what the run made is dropped, by its OID.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZER_DB:-zer_erase_uk_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zer_erase_uk_tpl_$$_$RANDOM}
# Test database names claimed for the whole run: tests/lib/name_claim.sh (#740, on main; this suite's inline copy is
# gone). The isolation check first; a name another run holds is refused; only what this run made is dropped, by its OID.
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
MIG="$REPO/sql/zella_erase_customer_unkeyed_copies.sql"
RB="$REPO/sql/rollback/zella_erase_customer_unkeyed_copies_rollback.sql"
FLOW="$REPO/tests/erase_customer_unkeyed_copies/flow.sql"
EVERYTHING="$REPO/tests/erase_customer_everything/flow.sql"
# production already has #680, #684, #686, #215, #223 and #283 (sql/MANIFEST): only the earlier follow ups go first (23 Dec 2026)
STACK="sql/zella_erase_customer_call_metadata.sql sql/zella_erase_customer_export_copies.sql"
pass=0; fail=0
ok() { pass=$((pass + 1)); echo "ok   $*"; }
bad() { fail=$((fail + 1)); echo "FAIL $*"; }
q() { "${P[@]}" -d "$DB" "$@"; }
snapshot() { q -c "select pg_get_functiondef(p.oid), p.proowner, p.proacl from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('zella_erase_customer', 'zella_erase_customer_records', 'zella_erase_key_is_name', 'zella_erase_name_words', 'zella_erase_redact_json', 'zella_erased_event_final') order by p.proname, p.pronargs" \
  || zclaim_fail "the functions' fingerprint could not be read"; }
md5s() { q -c "select string_agg(md5(pg_get_functiondef(p.oid)), ' ' order by p.proname, p.pronargs) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('zella_erase_customer', 'zella_erase_customer_records', 'zella_erase_key_is_name', 'zella_erase_name_words', 'zella_erase_redact_json', 'zella_erased_event_final')" \
  || zclaim_fail "the functions' md5s could not be read"; }

# label | the applied file whose state just before it is built (empty: production now) | md5 of zella_erase_customer,
# zella_erase_customer_records and this file's new functions after this file
# The two earlier states: zella_erase_customer before #728 (sql/zella_merge_keeps_opt_out.sql; a278daab), and production
# before #255 (sql/zella_staff_own_work.sql), which came before #728, so it has a278daab too. Until 25 Dec 2026 they
# were made by running those files' rollbacks on production now; the files applied on 25 Dec 2026 replaced
# zella_merge_customers and zella_complete_task, which those rollbacks check, so both refuse now (ROLLBACK_DRIFT).
# Each case is built as production just before the file instead (tests/lib/build_live.sh --until).
cases=(
  "production||e41f3d8ba1385e7e376ba2392f088f36 c163796f071d51cfebe9b034f095f7ed 0f8262f27cba5629a1f96d84f8cce922 c990eefc633d811fa435c2b36749bf33 7a7e7efc28dda49c2f20de1bf10bbf70 2d0876fe91b0ee190ee0c9529fa74105 bc2863bd3b701c8e495c0a1b21342cae"
  "before #728|zella_merge_keeps_opt_out|a278daabcdd89449c3eacaff4f68accf c163796f071d51cfebe9b034f095f7ed 0f8262f27cba5629a1f96d84f8cce922 c990eefc633d811fa435c2b36749bf33 7a7e7efc28dda49c2f20de1bf10bbf70 2d0876fe91b0ee190ee0c9529fa74105 bc2863bd3b701c8e495c0a1b21342cae"
  "before zella_staff_own_work|zella_staff_own_work|a278daabcdd89449c3eacaff4f68accf c163796f071d51cfebe9b034f095f7ed 0f8262f27cba5629a1f96d84f8cce922 c990eefc633d811fa435c2b36749bf33 7a7e7efc28dda49c2f20de1bf10bbf70 2d0876fe91b0ee190ee0c9529fa74105 bc2863bd3b701c8e495c0a1b21342cae"
)
for c in "${cases[@]}"; do
  IFS='|' read -r label state want <<< "$c"; want=$(echo $want)
  zclaim_build ${state:+--until "$state"} > /dev/null || { bad "$label: build"; continue; }
  for f in $STACK; do q -f "$REPO/$f" > /dev/null || bad "$label: setup $f"; done
  before=$(snapshot)
  out=$(q -f "$FLOW" 2>&1)
  [[ $? -ne 0 && "$out" == *'TEST_FAIL'* ]] && ok "$label: without the file the flow fails" || bad "$label: flow before the file: $out"
  for t in names unlinked_copies retry; do
    out=$(q -f "$REPO/tests/erase_customer_unkeyed_copies/$t.sql" 2>&1)
    [[ $? -ne 0 && "$out" == *'TEST_FAIL'* ]] && ok "$label: without the file $t.sql fails" || bad "$label: $t before the file: $out"
  done
  q -f "$MIG" > /dev/null && q -f "$MIG" > /dev/null && ok "$label: applies, and again" || bad "$label: apply"
  [ "$(md5s)" = "$want" ] && ok "$label: new versions $want" || bad "$label: md5 $(md5s)"
  # the uuid columns are compared as uuids, so their indexes can be used (staff_notifications and audit_logs entity_id)
  [ "$(q -c "select pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure) ~ 'entity_id::text'")" = f ] \
    && ok "$label: entity_id is compared as a uuid, never cast to text" || bad "$label: an entity_id is cast to text"
  [ "$(q -c "select bool_or(has_function_privilege(r, p.oid, 'execute')) from unnest(array['anon', 'authenticated', 'service_role']) r, pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('zella_erase_key_is_name', 'zella_erase_name_words', 'zella_erase_redact_json', 'zella_erased_event_final')")" = f ] && ok "$label: nobody but its owner can call zella_erase_redact_json or the trigger function" || bad "$label: redact grants"
  out=$(q -f "$FLOW" 2>&1) && ok "$label: rows carrying the customer's ids are redacted (alerts, notifications, events, workflow runs, Meta events, usage problems, audit values); pending ones stopped; untied rows, other customer and business untouched; staff refused" || bad "$label: flow: $out"
  out=$(q -f "$REPO/tests/erase_customer_unkeyed_copies/names.sql" 2>&1) && ok "$label: the person's own name as a JSON key goes (any case, accents, spacing, inside a longer key); ordinary words and our own keys stay" || bad "$label: names: $out"
  out=$(q -f "$REPO/tests/erase_customer_unkeyed_copies/unlinked_copies.sql" 2>&1) && ok "$label: the copies made from a call not linked to anyone yet go too" || bad "$label: unlinked copies: $out"
  # no event of the erased customer is ever run again, by any of the three ways back (review of 25 Dec 2026): retry.sql
  out=$(q -f "$REPO/tests/erase_customer_unkeyed_copies/retry.sql" 2>&1) && ok "$label: an erased customer's failed or waiting event is refused by zella_retry_event, zella_admin_run_retry and zella_retry_dead_letter and never claimed, its status and attempts unchanged; a customer who was not erased is retried as before" || bad "$label: retry: $(grep -A8 -m1 'TEST_FAIL' <<< "$out" | cut -c1-200 | tr '\n' ' ')"
  out=$(q -f "$EVERYTHING" 2>&1) && ok "$label: #686's erasure flow still passes" || bad "$label: #686 flow: $out"
  q -f "$RB" > /dev/null && q -f "$RB" > /dev/null && ok "$label: rolls back, and again" || bad "$label: rollback"
  [ "$(snapshot)" = "$before" ] && ok "$label: rollback restores definitions, owner and grants exactly and drops the new functions" || bad "$label: rollback drift"
  [ "$(q -c "select (to_regprocedure('public.zella_erased_event_final()') is null and not exists (select 1 from pg_trigger where tgname = 'zella_erased_event_final'))::text")" = true ] \
    && ok "$label: rollback drops the trigger zella_erased_event_final and its function" || bad "$label: trigger left after rollback"
  q -f "$MIG" > /dev/null && [ "$(md5s)" = "$want" ] && ok "$label: applies again after the rollback" || bad "$label: reapply"
done

# a workflow run finishing late never writes the erased customer's details back (race.sh, D-232)
zclaim_build > /dev/null && for f in $STACK; do q -f "$REPO/$f" > /dev/null; done && q -f "$MIG" > /dev/null || bad "build for the race"
out=$(bash "$REPO/tests/erase_customer_unkeyed_copies/race.sh" "$DB" 2>&1); [ "$out" = RACE_OK ] && ok "a workflow run finishing during or after the erasure is ignored (the erasure ends it under its row lock); one finishing before is redacted; a retry of the customer's failed event during the erasure is refused, each of the three ways" || bad "race: $out"

# CodeAnt Majors on #696 (9 Dec): a person's id under a longer key (sender_customer_id, from_contact_id, to_id) is
# removed too, and only a full date and time is kept under a *_at key: a date alone (a birth date) is removed
U1=ca000000-0000-0000-0000-000000000696
got=$(q -c "select public.zella_erase_redact_json(jsonb_build_object('sender_customer_id', '$U1', 'from_contact_id', '$U1', 'recipient_person_id', '$U1',
              'account_id', '$U1', 'id', '$U1', 'birth_at', '2000-01-01', 'created_at', '2026-12-01T10:00:00Z', 'seen_at', '2026-12-01 10:00:00+00'))")
want="{\"id\": \"$U1\", \"seen_at\": \"2026-12-01 10:00:00+00\", \"birth_at\": \"[removed]\", \"account_id\": \"$U1\", \"created_at\": \"2026-12-01T10:00:00Z\", \"from_contact_id\": \"[removed]\", \"sender_customer_id\": \"[removed]\", \"recipient_person_id\": \"[removed]\"}"
[ "$got" = "$want" ] && ok "a sender's, recipient's or contact's id under a longer key, and a date alone under a *_at key, are removed; ids and full times kept" || bad "redact keys: $got"

# reviewer P3s on #696 (9 Dec): the plural and related words too (senders, recipients, contacts, caller(s),
# participant(s), author(s)), whole words only; and a *_at key naming a birth (birth, dob) is removed whatever its time
got=$(q -c "select public.zella_erase_redact_json(jsonb_build_object('senders_id', '$U1', 'recipients_id', '$U1', 'contacts_id', '$U1', 'caller_id', '$U1',
              'callers_id', '$U1', 'participant_id', '$U1', 'participants_id', '$U1', 'author_id', '$U1', 'authors_id', '$U1', 'recaller_id', '$U1',
              'birth_at', '2000-01-01T00:00:00Z', 'dob_at', '2000-01-01 08:00:00+00', 'date_of_birth_at', '2000-01-01T00:00:00Z', 'rebirth_at', '2026-12-01T10:00:00Z'))")
want="{\"dob_at\": \"[removed]\", \"birth_at\": \"[removed]\", \"caller_id\": \"[removed]\", \"author_id\": \"[removed]\", \"authors_id\": \"[removed]\", \"callers_id\": \"[removed]\", \"rebirth_at\": \"2026-12-01T10:00:00Z\", \"senders_id\": \"[removed]\", \"contacts_id\": \"[removed]\", \"recaller_id\": \"$U1\", \"recipients_id\": \"[removed]\", \"participant_id\": \"[removed]\", \"participants_id\": \"[removed]\", \"date_of_birth_at\": \"[removed]\"}"
[ "$(q -c "select '$got'::jsonb = '$want'::jsonb")" = t ] && ok "ids under plural and related person words (callers, participants, authors) and times under a birth or dob key are removed; whole words only" || bad "redact P3s: $got"

# reviewer (9 Dec, round 2): birthday and birthdate are birth words too (birthday_at, birthdate_at), whole words only
got=$(q -c "select public.zella_erase_redact_json(jsonb_build_object('birthday_at', '2000-01-01T00:00:00Z', 'birthdate_at', '2000-01-01T00:00:00Z',
              'next_birthday_at', '2027-01-01T00:00:00Z', 'birthdays_at', '2026-12-01T10:00:00Z'))")
[ "$(q -c "select '$got'::jsonb = '{\"birthday_at\": \"[removed]\", \"birthdate_at\": \"[removed]\", \"next_birthday_at\": \"[removed]\", \"birthdays_at\": \"[removed]\"}'::jsonb")" = t ] \
  && ok "times under a birthday or birthdate key are removed" || bad "redact birthday: $got"

# reviewer (9 Dec, round 3): the birth word is matched as a stem (birth..., born, dob), so birthdays_at and born_at are
# removed too; rebirth_at and created_at keep their times
got=$(q -c "select public.zella_erase_redact_json(jsonb_build_object('birthdays_at', '2026-12-01T10:00:00Z', 'born_at', '2000-01-01T00:00:00Z',
              'birthplace_updated_at', '2026-12-01T10:00:00Z', 'rebirth_at', '2026-12-01T10:00:00Z', 'created_at', '2026-12-01T10:00:00Z', 'reborn_at', '2026-12-01T10:00:00Z'))")
[ "$(q -c "select '$got'::jsonb = '{\"birthdays_at\": \"[removed]\", \"born_at\": \"[removed]\", \"birthplace_updated_at\": \"[removed]\", \"rebirth_at\": \"2026-12-01T10:00:00Z\", \"created_at\": \"2026-12-01T10:00:00Z\", \"reborn_at\": \"2026-12-01T10:00:00Z\"}'::jsonb")" = t ] \
  && ok "the birth word is a stem: birthdays_at, born_at and birthplace_updated_at are removed; rebirth_at, reborn_at and created_at kept" || bad "redact birth stem: $got"

# CodeAnt on #696 (23 Dec): the person can be named only by a key around the id. What a key names counts for everything
# inside it, at any depth, through lists and in any spelling; a neutral key around it keeps its ids and times
redact() { # redact <what> <json> <the wanted json>
  local g; g=$(q -c "select public.zella_erase_redact_json(\$j\$$2\$j\$::jsonb)" 2>&1)
  [ "$(q -c "select \$j\$$g\$j\$::jsonb = \$j\$$3\$j\$::jsonb" 2>/dev/null)" = t ] && ok "redaction: $1" || bad "redaction, $1: $g"; }
T1=2026-12-01T10:00:00Z R='"[removed]"'
redact "an id inside a sender" "{\"sender\": {\"id\": \"$U1\"}}" "{\"sender\": {\"id\": $R}}"
redact "deeper, and other ids of that person" "{\"from\": {\"user\": {\"id\": \"$U1\", \"account_id\": \"$U1\", \"seen_at\": \"$T1\"}}}" "{\"from\": {\"user\": {\"id\": $R, \"account_id\": $R, \"seen_at\": \"$T1\"}}}"
redact "in a list, and a list in a list" "{\"participants\": [{\"id\": \"$U1\"}, [{\"x\": {\"id\": \"$U1\"}}], \"$U1\"]}" "{\"participants\": [{\"id\": $R}, [{\"x\": {\"id\": $R}}], $R]}"
redact "any spelling of the key around it" "{\"messageSender\": {\"id\": \"$U1\"}, \"Sender\": {\"id\": \"$U1\"}, \"CONTACT-INFO\": {\"id\": \"$U1\"}, \"recipient1\": {\"id\": \"$U1\"}}" "{\"messageSender\": {\"id\": $R}, \"Sender\": {\"id\": $R}, \"CONTACT-INFO\": {\"id\": $R}, \"recipient1\": {\"id\": $R}}"
redact "an object that says it is a person" "[{\"role\": \"caller\", \"id\": \"$U1\"}, {\"type\": \"Sender\", \"data\": {\"id\": \"$U1\"}}]" "[{\"role\": $R, \"id\": $R}, {\"type\": $R, \"data\": {\"id\": $R}}]"
redact "a time inside a birth" "{\"birth\": {\"recorded_at\": \"2000-01-01T00:00:00Z\"}, \"dateOfBirth\": {\"x\": [{\"set_at\": \"2000-01-01T00:00:00Z\"}]}}" "{\"birth\": {\"recorded_at\": $R}, \"dateOfBirth\": {\"x\": [{\"set_at\": $R}]}}"
redact "a detail used as a key" "{\"ana@example.com\": {\"id\": \"$U1\"}, \"+15555550100\": \"x\", \"$U1\": 1, \"Ana Lopez\": true}" "{\"[removed 1]\": $R, \"[removed 2]\": $R, \"[removed 3]\": {\"id\": \"$U1\"}, \"[removed 4]\": $R}"
redact "neutral keys around keep ids and times" "{\"call\": {\"id\": \"$U1\", \"steps\": [{\"message_id\": \"$U1\", \"ended_at\": \"$T1\"}]}, \"history\": {\"id\": \"$U1\"}, \"type\": \"sms.received\", \"total\": {\"id\": \"$U1\"}}" "{\"call\": {\"id\": \"$U1\", \"steps\": [{\"message_id\": \"$U1\", \"ended_at\": \"$T1\"}]}, \"history\": {\"id\": \"$U1\"}, \"type\": $R, \"total\": {\"id\": \"$U1\"}}"

# guards: without the files it stacks on, on an unknown version and outside read committed, nothing changes
zclaim_build > /dev/null || bad "build for the order check"
before=$(snapshot)
out=$(q -f "$MIG" 2>&1); [[ "$out" == *VERSION_MISMATCH* && "$(snapshot)" == "$before" ]] && ok "refused on production's version without the files it stacks on (VERSION_MISMATCH), nothing changes" || bad "order guard: $out"
q -c "create or replace function public.zella_erase_customer(p_business_id uuid, p_customer_id uuid) returns text language sql as \$f\$ select 'other version' \$f\$" > /dev/null
before=$(snapshot)
out=$(q -f "$MIG" 2>&1); [[ "$out" == *VERSION_MISMATCH* && "$(snapshot)" == "$before" ]] && ok "an unknown version is refused (VERSION_MISMATCH), nothing changes" || bad "guard: $out"
out=$(q -f "$RB" 2>&1); [[ "$out" == *ROLLBACK_DRIFT* && "$(snapshot)" == "$before" ]] && ok "the rollback refuses an unknown version (ROLLBACK_DRIFT), nothing changes" || bad "rollback guard: $out"
out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' q -f "$MIG" 2>&1); [[ "$out" == *ISOLATION_REQUIRED* ]] && ok "refused outside read committed" || bad "isolation: $out"
echo "erase_customer_unkeyed_copies: $pass passed, $fail failed"
[ "$fail" -eq 0 ]; ZCLAIM_STATUS=$?
exit "$ZCLAIM_STATUS"
