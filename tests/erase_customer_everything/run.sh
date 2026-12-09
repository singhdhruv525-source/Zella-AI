#!/usr/bin/env bash
# Zella Voice: sql/zella_erase_customer_everything.sql (owner decision D-139) on the isolated build of production's
# schema (QA-1; never production). Each case applies PR #680's and PR #684's files first (on production's version and
# on main's pending #215, #223, both). The flow (flow.sql) fails before this file (QA-3) and passes after it: nothing
# about the target is left in any table the erasure covers, and every row of another customer and another business is
# unchanged. The rollback restores zella_erase_customer and zella_fulfil_data_rights_request exactly (definition,
# owner, grants) and drops the new functions and triggers. race.sh books an appointment while the erasure runs (two
# sessions; the booking's description proves the customer row is locked before the erasure's first write). late.sql
# (D-232) fails before the file and passes after: a late message or Meta reply on an erased customer's conversation, or
# a row linking the erased customer, is refused, with the customer's metadata cleared by a staff member (the mark is the
# server-only 'customer_erased' audit record); an inbound email replying to the erased conversation starts a new one.
# link_race.sh: a booking made while the erasure runs is refused once it commits. meta_race.sh: a Meta reply a worker
# claimed before the erasure gets no token after it (the workflow's own call, synchronized on pg_locks). With customers
# erased, the rollback refuses (ROLLBACK_BLOCKED), also after a staff member cleared their metadata. rollback_race.sh: a
# rollback during an erasure waits for it and then refuses. The cases "after #728" make zella_erase_customer and
# zella_receive_inbound_email what #728 makes of them (as_728.sql: #728's own text edits) and prove the file accepts and
# restores them. claim_test.sh: the run when its name claim session is lost.
# Run-unique database and template names, claimed for the whole run; only what the run made is dropped, by its OID.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZER_DB:-zer_erase_ev_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zer_erase_ev_tpl_$$_$RANDOM}
# Test database names claimed for the whole run: tests/lib/name_claim.sh (#740, on main; this suite's inline copy is
# gone). The isolation check first; a name another run holds is refused; only what this run made is dropped, by its OID.
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
MIG="$REPO/sql/zella_erase_customer_everything.sql"
RB="$REPO/sql/rollback/zella_erase_customer_everything_rollback.sql"
FLOW="$REPO/tests/erase_customer_everything/flow.sql"
pass=0; fail=0
ok() { pass=$((pass + 1)); echo "ok   $*"; }
bad() { fail=$((fail + 1)); echo "FAIL $*"; }
q() { "${P[@]}" -d "$DB" "$@"; }
# a fingerprint that could not be read fails the run (never two empty reads compared as equal)
snapshot() { q -c "select pg_get_functiondef(oid), proowner, proacl from pg_proc where oid in ('public.zella_erase_customer(uuid,uuid)'::regprocedure, 'public.zella_fulfil_data_rights_request(uuid,text)'::regprocedure,
                     'public.zella_meta_record_send(uuid,boolean,text,text,boolean,boolean)'::regprocedure, 'public.zella_receive_inbound_email(text,jsonb)'::regprocedure) order by oid" \
  || zclaim_fail "the functions' fingerprint could not be read"; }
# any of the file's new objects present: the helper, the D-232 guards and their triggers, the Meta send token
helper() { q -c "select to_regprocedure('public.zella_erase_customer_records(uuid,uuid)') is not null or to_regprocedure('public.zella_conversation_erased(uuid)') is not null
                   or to_regprocedure('public.zella_erased_customer_guard()') is not null or to_regprocedure('public.zella_meta_send_token(uuid)') is not null
                   or to_regprocedure('public.zella_customer_erased(uuid)') is not null or to_regprocedure('public.zella_erased_customer_link_guard()') is not null
                   or exists (select 1 from pg_trigger where tgname in ('zella_erased_customer_guard', 'zella_erased_customer_link_guard'))"; }
# every customer_id column that references customers has the link guard, except the three the file names (NN-8, D-139)
unguarded() { q -c "select coalesce(string_agg(c.conrelid::regclass::text, ', ' order by 1), '') from pg_constraint c join pg_attribute a on a.attrelid = c.conrelid and a.attnum = c.conkey[1]
                     where c.contype = 'f' and c.confrelid = 'public.customers'::regclass and a.attname = 'customer_id'
                       and c.conrelid not in ('public.contact_consents'::regclass, 'public.email_unsubscribe_tokens'::regclass, 'public.data_rights_requests'::regclass)
                       and not exists (select 1 from pg_trigger t where t.tgrelid = c.conrelid and t.tgname = 'zella_erased_customer_link_guard' and t.tgenabled = 'O')"; }
emd5() { q -c "select md5(pg_get_functiondef('public.zella_receive_inbound_email(text,jsonb)'::regprocedure))"; }
LATE="$REPO/tests/erase_customer_everything/late.sql"
fmd5() { q -c "select md5(pg_get_functiondef('public.zella_erase_customer(uuid,uuid)'::regprocedure))"; }

# label, files applied first (main's pending versions, then PR #680's and #684's files; "+728" then makes the two
# functions #728's versions, as_728.sql), md5s expected after this file: zella_erase_customer, zella_receive_inbound_email
Q="sql/zella_erase_customer_qualification.sql sql/zella_erase_customer_lost_reason.sql"
S=sql/zella_inbound_email_sender.sql
cases=(
  "production|$Q                                                                                             |739c8cb28ece4783e2048bf53dc67b2b|d973c3497143a789fb12f26b3c9de270"
  "with #215|sql/zella_erase_customer_resolution_note.sql $Q                                                  |68810614a965fd3270d863e66170431f|d973c3497143a789fb12f26b3c9de270"
  "with #223|sql/zella_customer_erasure_hold.sql $Q                                                           |93b5948fd34fcdf9bb288c5038f629a3|d973c3497143a789fb12f26b3c9de270"
  "with #215, #223 and the email sender file|sql/zella_erase_customer_resolution_note.sql sql/zella_customer_erasure_hold.sql $S $Q |972a3f6cad165091985dcca399d6e217|d9ab498e48124d06b0f899c1959e1459"
  "production, after #728|$Q +728                                                                            |9dac5579d80c192714ec0284a8985207|e57768c05626257a21cc961a2cf7db2b"
  "with #215, after #728|sql/zella_erase_customer_resolution_note.sql $Q +728                                 |40f24df75c483ade4edc19b9d1e17b71|e57768c05626257a21cc961a2cf7db2b"
  "with #223, after #728|sql/zella_customer_erasure_hold.sql $Q +728                                          |dbbba4c11318d0391333a0b27d52ba75|e57768c05626257a21cc961a2cf7db2b"
  "with #215, #223 and the email sender file, after #728|sql/zella_erase_customer_resolution_note.sql sql/zella_customer_erasure_hold.sql $S $Q +728 |12710692940f06df240ac99b6936c802|a9e56fe215d8ddda76723dc4382a93c6"
)
for c in "${cases[@]}"; do
  IFS='|' read -r label pre want ewant <<< "$c"; want=${want// /}; ewant=${ewant// /}
  { zclaim_check; zclaim_build > /dev/null; } || { bad "$label: build"; continue; }
  for f in $pre; do
    if [ "$f" = +728 ]; then q -f "$REPO/tests/erase_customer_everything/as_728.sql" > /dev/null || bad "$label: #728's versions"
    else q -f "$REPO/$f" > /dev/null || bad "$label: setup $f"; fi
  done
  before=$(snapshot)
  out=$(q -f "$FLOW" 2>&1)
  [[ $? -ne 0 && "$out" == *'TEST_FAIL'* ]] && ok "$label: without the file the erasure leaves data behind" || bad "$label: flow before the file: $out"
  out=$(q -f "$LATE" 2>&1)
  [[ $? -ne 0 && "$out" == *'TEST_FAIL'* ]] && ok "$label: without the file a late message is written to an erased customer's conversation" || bad "$label: late writes before the file: $out"
  q -f "$MIG" > /dev/null && q -f "$MIG" > /dev/null && ok "$label: applies, and again" || bad "$label: apply"
  [ "$(fmd5)" = "$want" ] && ok "$label: new version $want" || bad "$label: md5 $(fmd5)"
  [ "$(emd5)" = "$ewant" ] && ok "$label: zella_receive_inbound_email at $ewant" || bad "$label: email md5 $(emd5)"
  u=$(unguarded); [ -z "$u" ] && ok "$label: every customer_id that links a customer has the link guard (but the three opt-out and request tables)" || bad "$label: no link guard on $u"
  [ "$(q -c "select md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure))")" = c63e4a461987dc90c41edd5f0e09f75f ] && ok "$label: zella_erase_customer_records at c63e4a46" || bad "$label: helper md5"
  [ "$(q -c "select bool_or(has_function_privilege(r, 'public.zella_erase_customer_records(uuid,uuid)', 'execute')) from unnest(array['anon', 'authenticated', 'service_role']) r")" = f ] && ok "$label: nobody but its owner can call zella_erase_customer_records" || bad "$label: helper grants"
  [ "$(q -c "select md5(pg_get_functiondef('public.zella_fulfil_data_rights_request(uuid,text)'::regprocedure))")" = 1c641c8d8181871e4cbf6755f1c378c0 ] && ok "$label: zella_fulfil_data_rights_request at 1c641c8d" || bad "$label: fulfil md5"
  out=$(q -f "$FLOW" 2>&1) && ok "$label: nothing about the customer left in any covered table, other customer and other business untouched, wrong roles refused" || bad "$label: flow: $out"
  out=$(q -f "$LATE" 2>&1) && ok "$label: a late message or Meta reply on the erased customer's conversation is refused (CUSTOMER_ERASED), another customer's still written" || bad "$label: late writes: $out"
  [ "$(q -c "select md5(pg_get_functiondef('public.zella_meta_record_send(uuid,boolean,text,text,boolean,boolean)'::regprocedure))")" = 80c578ebe51f115fe37042140eaf88fc ] && ok "$label: zella_meta_record_send at 80c578eb" || bad "$label: record_send md5"
  [ "$(q -c "select bool_or(has_function_privilege(r, 'public.zella_conversation_erased(uuid)', 'execute') or has_function_privilege(r, 'public.zella_erased_customer_guard()', 'execute')
                                or has_function_privilege(r, 'public.zella_customer_erased(uuid)', 'execute') or has_function_privilege(r, 'public.zella_erased_customer_link_guard()', 'execute')) from unnest(array['anon', 'authenticated', 'service_role']) r")|$(q -c "select has_function_privilege('anon', 'public.zella_meta_send_token(uuid)', 'execute') or has_function_privilege('authenticated', 'public.zella_meta_send_token(uuid)', 'execute')")|$(q -c "select has_function_privilege('service_role', 'public.zella_meta_send_token(uuid)', 'execute')")" = "f|f|t" ] \
    && ok "$label: the guard helpers have no grants; the Meta send token is the server's only" || bad "$label: new grants"
  q -f "$RB" > /dev/null && q -f "$RB" > /dev/null && ok "$label: rolls back, and again" || bad "$label: rollback"
  [ "$(snapshot)" = "$before" ] && [ "$(helper)" = f ] && ok "$label: rollback restores definition, owner and grants exactly and drops the new function" || bad "$label: rollback drift"
  [ "$(q -c "select md5(pg_get_functiondef('public.zella_fulfil_data_rights_request(uuid,text)'::regprocedure))")" = ba75daeee40c586aa63d36f6a0ed57a6 ] && ok "$label: rollback restores production's zella_fulfil_data_rights_request" || bad "$label: fulfil rollback"
  q -f "$MIG" > /dev/null && [ "$(fmd5)" = "$want" ] && ok "$label: applies again after the rollback" || bad "$label: reapply"
done

# an appointment booked while the erasure runs is erased too: the erasure waits for it (race.sh)
{ zclaim_check; zclaim_build > /dev/null; } && for f in $Q; do q -f "$REPO/$f" > /dev/null; done && q -f "$MIG" > /dev/null || bad "build for the race"
# the rollback never runs while an erasure that will mark its customer is in flight (rollback_race.sh): first, while no
# customer is erased under the file yet
out=$(bash "$REPO/tests/erase_customer_everything/rollback_race.sh" "$DB" 2>&1); [ "$out" = RB_RACE_OK ] && ok "a rollback that comes while an erasure holds its customer waits for it, then refuses (ROLLBACK_BLOCKED)" || bad "rollback race: $out"
out=$(bash "$REPO/tests/erase_customer_everything/race.sh" "$DB" 2>&1); [ "$out" = RACE_OK ] && ok "an appointment booked as the erasure starts is erased too, its description included (the customer row is locked before the first write)" || bad "race: $out"
# a booking made while the erasure runs waits for it and is then refused (link_race.sh, erasure first)
out=$(bash "$REPO/tests/erase_customer_everything/link_race.sh" "$DB" 2>&1); [ "$out" = LINK_RACE_OK ] && ok "a booking made while the erasure runs waits for it and is refused (CUSTOMER_ERASED), nothing kept" || bad "link race: $out"
# a Meta reply a worker claimed before the erasure is never sent after it (meta_race.sh: the workflow's own call, waiting on the locks)
out=$(bash "$REPO/tests/erase_customer_everything/meta_race.sh" "$DB" 2>&1); [ "$out" = META_RACE_OK ] && ok "a Meta reply claimed before the erasure gets no token after it and is cancelled, never queued again" || bad "meta race: $out"
# customers were erased: the rollback refuses (the file's guards keep late details out, D-232), nothing changes; the
# count is the server's own 'customer_erased' audit records, so a member clearing the customers' metadata changes nothing
q -c "update public.customers set metadata = '{}'::jsonb where status = 'archived' and first_name = 'Deleted'" > /dev/null
before=$(snapshot); n=$(q -c "select count(distinct entity_id) from public.audit_logs where entity_type = 'customer' and action = 'customer_erased'")
out=$(q -f "$RB" 2>&1); [[ "$out" == *"ROLLBACK_BLOCKED: $n customer(s) were erased"* && "$n" -gt 0 && "$(snapshot)" == "$before" && "$(helper)" == t ]] \
  && ok "with $n customer(s) erased (their metadata cleared, as a member can), the rollback refuses (ROLLBACK_BLOCKED, naming the count), nothing changes" || bad "rollback while erased: $out"

# without PR #680's and #684's files first (production's version as it is), this file refuses and changes nothing
{ zclaim_check; zclaim_build > /dev/null; } || bad "build for the order check"
before=$(snapshot)
out=$(q -f "$MIG" 2>&1); [[ "$out" == *VERSION_MISMATCH* && "$(snapshot)" == "$before" && "$(helper)" == f ]] && ok "refused on production's version without PR #680's and #684's files first (VERSION_MISMATCH), nothing changes" || bad "order guard: $out"
# guards: an unknown version and a wrong isolation level change nothing
q -c "create or replace function public.zella_erase_customer(p_business_id uuid, p_customer_id uuid) returns text language sql as \$f\$ select 'other version' \$f\$" > /dev/null
before=$(snapshot)
out=$(q -f "$MIG" 2>&1); [[ "$out" == *VERSION_MISMATCH* && "$(snapshot)" == "$before" ]] && ok "an unknown version is refused (VERSION_MISMATCH), nothing changes" || bad "guard: $out"
out=$(q -f "$RB" 2>&1); [[ "$out" == *ROLLBACK_DRIFT* && "$(snapshot)" == "$before" ]] && ok "the rollback refuses an unknown version (ROLLBACK_DRIFT), nothing changes" || bad "rollback guard: $out"
out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' q -f "$MIG" 2>&1); [[ "$out" == *ISOLATION_REQUIRED* ]] && ok "refused outside read committed" || bad "isolation: $out"
echo "erase_customer_everything: $pass passed, $fail failed"
[ "$fail" -eq 0 ]; ZCLAIM_STATUS=$?
exit "$ZCLAIM_STATUS"
