#!/usr/bin/env bash
# Zella Voice: zella_erase_customer_unkeyed_copies on the isolated build of production's schema (QA-1; never production). Each case applies the
# files it stacks on first (PR #680, #684, #686 and the earlier follow ups), on production's version of
# zella_erase_customer and on main's pending #215, #223 and both. The flow (flow.sql) fails before this file (QA-3) and
# passes after it; #686's flow (tests/erase_customer_everything/flow.sql) still passes. The rollback restores every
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
STACK="sql/zella_erase_customer_qualification.sql sql/zella_erase_customer_lost_reason.sql sql/zella_erase_customer_everything.sql sql/zella_erase_customer_call_metadata.sql sql/zella_erase_customer_export_copies.sql"
pass=0; fail=0
ok() { pass=$((pass + 1)); echo "ok   $*"; }
bad() { fail=$((fail + 1)); echo "FAIL $*"; }
q() { "${P[@]}" -d "$DB" "$@"; }
snapshot() { q -c "select pg_get_functiondef(p.oid), p.proowner, p.proacl from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('zella_erase_customer', 'zella_erase_customer_records', 'zella_erase_redact_json') order by p.proname" \
  || zclaim_fail "the functions' fingerprint could not be read"; }
md5s() { q -c "select string_agg(md5(pg_get_functiondef(p.oid)), ' ' order by p.proname) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('zella_erase_customer', 'zella_erase_customer_records', 'zella_erase_redact_json')" \
  || zclaim_fail "the functions' md5s could not be read"; }

# label | files of main's pending versions | md5 of zella_erase_customer and zella_erase_customer_records after this file
cases=(
  "production||4897a9642fe7f31498602ce9081ae84f 20a118e65431ef3fc750ccf5ffe7052f 5bf727ffb572621d3dcbab4b80dea26f"
  "with #215|sql/zella_erase_customer_resolution_note.sql|68d8430c5ae02ca854091747063ee719 20a118e65431ef3fc750ccf5ffe7052f 5bf727ffb572621d3dcbab4b80dea26f"
  "with #223|sql/zella_customer_erasure_hold.sql|7a979a8562de6629cb51330a63f7e58a 20a118e65431ef3fc750ccf5ffe7052f 5bf727ffb572621d3dcbab4b80dea26f"
  "with #215 and #223|sql/zella_erase_customer_resolution_note.sql sql/zella_customer_erasure_hold.sql|0bb61f0be7e5e1dd13023d36e9647336 20a118e65431ef3fc750ccf5ffe7052f 5bf727ffb572621d3dcbab4b80dea26f"
)
for c in "${cases[@]}"; do
  IFS='|' read -r label pre want <<< "$c"; want=$(echo $want)
  zclaim_build > /dev/null || { bad "$label: build"; continue; }
  for f in $pre $STACK; do q -f "$REPO/$f" > /dev/null || bad "$label: setup $f"; done
  before=$(snapshot)
  out=$(q -f "$FLOW" 2>&1)
  [[ $? -ne 0 && "$out" == *'TEST_FAIL'* ]] && ok "$label: without the file the flow fails" || bad "$label: flow before the file: $out"
  q -f "$MIG" > /dev/null && q -f "$MIG" > /dev/null && ok "$label: applies, and again" || bad "$label: apply"
  [ "$(md5s)" = "$want" ] && ok "$label: new versions $want" || bad "$label: md5 $(md5s)"
  # the uuid columns are compared as uuids, so their indexes can be used (staff_notifications and audit_logs entity_id)
  [ "$(q -c "select pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure) ~ 'entity_id::text'")" = f ] \
    && ok "$label: entity_id is compared as a uuid, never cast to text" || bad "$label: an entity_id is cast to text"
  [ "$(q -c "select bool_or(has_function_privilege(r, 'public.zella_erase_redact_json(jsonb)', 'execute')) from unnest(array['anon', 'authenticated', 'service_role']) r")" = f ] && ok "$label: nobody but its owner can call zella_erase_redact_json" || bad "$label: redact grants"
  out=$(q -f "$FLOW" 2>&1) && ok "$label: rows carrying the customer's ids are redacted (alerts, notifications, events, workflow runs, Meta events, usage problems, audit values); pending ones stopped; untied rows, other customer and business untouched; staff refused" || bad "$label: flow: $out"
  out=$(q -f "$EVERYTHING" 2>&1) && ok "$label: #686's erasure flow still passes" || bad "$label: #686 flow: $out"
  q -f "$RB" > /dev/null && q -f "$RB" > /dev/null && ok "$label: rolls back, and again" || bad "$label: rollback"
  [ "$(snapshot)" = "$before" ] && ok "$label: rollback restores definitions, owner and grants exactly and drops zella_erase_redact_json" || bad "$label: rollback drift"
  q -f "$MIG" > /dev/null && [ "$(md5s)" = "$want" ] && ok "$label: applies again after the rollback" || bad "$label: reapply"
done

# a workflow run finishing late never writes the erased customer's details back (race.sh, D-232)
zclaim_build > /dev/null && for f in $STACK; do q -f "$REPO/$f" > /dev/null; done && q -f "$MIG" > /dev/null || bad "build for the race"
out=$(bash "$REPO/tests/erase_customer_unkeyed_copies/race.sh" "$DB" 2>&1); [ "$out" = RACE_OK ] && ok "a workflow run finishing during or after the erasure is ignored (the erasure ends it under its row lock); one finishing before is redacted" || bad "race: $out"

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
