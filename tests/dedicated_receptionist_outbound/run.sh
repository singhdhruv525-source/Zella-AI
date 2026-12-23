#!/usr/bin/env bash
# sql/zella_dedicated_receptionist_outbound.sql (D-276 spec §5.3, §5.4, §8.2 "Outgoing") on an ISOLATED copy of
# production's structure (never production; QA-1). Applies the dedicated receptionist files first (built, not applied).
# On this test copy only, the contact window and consent checks are stubbed to "now, allowed" (zella_contact_next,
# zella_can_contact) so the claims don't depend on the clock; nothing is dialled: the claims only hand out items.
# Run-unique names, claimed for the whole run (tests/lib/name_claim.sh); ZPG_TEMPLATE=<existing template> skips the
# template build (use a production-equal one). Never a shared template.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
ZSFX="$$_$RANDOM"; DB=${DB:-zdro_$ZSFX}
. "$REPO/tests/lib/own_state.sh" zella_dedicated_receptionist_outbound   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zdro_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
zclaim_build ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; ZCLAIM_STATUS=1; exit 1; }
# production has files applied that the records still list as pending: the suite runs on what production really is
"$REPO/tests/lib/applied_unrecorded.sh" "$DB" > /dev/null || { echo "FAIL build: production's applied, unrecorded files"; ZCLAIM_STATUS=1; exit 1; }
for f in tests/tenant_isolation/suite/fixture.sql tests/dedicated_receptionist/fixtures.sql \
         tests/assistant_sync_queue/fixtures.sql; do
  "${P[@]}" -d "$DB" -f "$REPO/$f" > /dev/null 2>&1 || { echo "FAIL setup $f"; ZCLAIM_STATUS=1; exit 1; }
done
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d "$DB" -c "$1" 2>&1; }
SVC="set local request.jwt.claims = '{\"role\":\"service_role\"}'; set local role service_role;"
srv() { "${P[@]}" -d "$DB" -c "begin; $SVC $1; commit;" 2>&1; }
peek() { "${P[@]}" -d "$DB" -c "begin; $SVC $1; rollback;" 2>&1; }   # look, then undo
as() { "${P[@]}" -d "$DB" -c "begin; set local request.jwt.claims = '{\"role\":\"authenticated\",\"sub\":\"$1\",\"aal\":\"aal2\"}'; set local role authenticated; $2; commit;" 2>&1; }
A=7e000000-0000-4000-8000-00000000000a; B=7e000000-0000-4000-8000-00000000000b
FILE="$REPO/sql/zella_dedicated_receptionist_outbound.sql"; RB="$REPO/sql/rollback/zella_dedicated_receptionist_outbound_rollback.sql"
CB0=6389cceb9df0407cb59462280ec42762; FU0=b5cfa7ee6972b2509adf7ea56565327d
m5() { q "select md5(pg_get_functiondef('public.$1'::regprocedure))"; }
fx() { echo "$1" | python3 -c "import json,sys; d=json.load(sys.stdin); print(json.dumps($2))"; }

# the test copy's clock and consent stubs, the platform's shared outbound settings, and one callback and one task each
q "create or replace function public.zella_contact_next(p_class text, p_business uuid, p_customer uuid, p_at timestamptz, p_location uuid default null, p_start time default null, p_end time default null) returns timestamptz language sql as \$s\$ select p_at \$s\$;
   create or replace function public.zella_can_contact(p_business_id uuid, p_customer_id uuid, p_channel text, p_purpose text default 'transactional') returns boolean language sql as \$s\$ select true \$s\$;
   insert into public.platform_settings (key, value) values ('calls_live', 'true'), ('vapi_assistant_id', '\"shared-outbound-asst\"'), ('vapi_phone_number_id', '\"shared-outbound-number\"')
     on conflict (key) do update set value = excluded.value;
   insert into public.business_phone_numbers (business_id, e164, vapi_phone_number_id, status, created_at) values
     ('$A', '+15555550121', 'zti-vapi-a-second', 'active', now() + interval '1 day'),
     ('$A', '+15555550131', 'zti-vapi-a-paused', 'paused', now() - interval '1 day');
   insert into public.calls (id, business_id, direction, to_number) values
     ('7e000000-0000-4000-8000-0000000001c1', '$A', 'inbound', '+15555550121'),
     ('7e000000-0000-4000-8000-0000000001c2', '$A', 'inbound', '+15555550131'),
     ('7e000000-0000-4000-8000-0000000001c3', '$B', 'inbound', '+15555550112');
   insert into public.callbacks (id, business_id, customer_id, call_id, reason, status, contact_number, due_at, auto_call) values
     ('7e000000-0000-4000-8000-0000000002a1', '$A', '7e000000-0000-4000-8000-0000000000ca', '7e000000-0000-4000-8000-0000000001c1', 'new_lead', 'scheduled', '+15555550101', now() - interval '1 minute', true),
     ('7e000000-0000-4000-8000-0000000002b1', '$B', '7e000000-0000-4000-8000-0000000000cb', '7e000000-0000-4000-8000-0000000001c3', 'new_lead', 'scheduled', '+15555550102', now() - interval '1 minute', true);
   insert into public.followup_tasks (id, business_id, customer_id, call_id, kind, channel, due_at) values
     ('7e000000-0000-4000-8000-0000000003a1', '$A', '7e000000-0000-4000-8000-0000000000ca', '7e000000-0000-4000-8000-0000000001c2', 'no_show_follow_up', 'call', now() - interval '1 minute'),
     ('7e000000-0000-4000-8000-0000000003b1', '$B', '7e000000-0000-4000-8000-0000000000cb', null, 'no_show_follow_up', 'call', now() - interval '1 minute');" | grep ERROR && { echo "FAIL fixtures"; ZCLAIM_STATUS=1; exit 1; }
CBA=7e000000-0000-4000-8000-0000000002a1; TA=7e000000-0000-4000-8000-0000000003a1
reset() { q "update public.callbacks set status = 'scheduled', attempts = 0, locked_at = null, due_at = now() - interval '1 minute' where id::text like '7e000000-0000-4000-8000-0000000002%';
             update public.followup_tasks set status = 'pending', attempts = 0, claimed_at = null, outcome_notes = null, due_at = now() - interval '1 minute' where id::text like '7e000000-0000-4000-8000-0000000003%'" > /dev/null; }
# both claims, each list in id order (items due at the same moment may come in either order)
claims() { peek "select jsonb_build_object('cb', public.zella_claim_callback_calls(10), 'task', public.zella_claim_followup_calls(10, null))" \
  | python3 -c "import json,sys; d=json.load(sys.stdin); print(json.dumps({k: sorted(v, key=lambda e: e['id']) for k, v in d.items()}, sort_keys=True))"; }
of() { echo "$1" | python3 -c "import json,sys; d=json.load(sys.stdin); x=[e for e in d['$2'] if e['business']['id']=='$3']; print(json.dumps(x[0], sort_keys=True) if x else '')"; }
key() { echo "$1" | python3 -c "import json,sys; d=json.loads(sys.stdin.read() or 'null'); v=d and d.get('$2'); print(v if not isinstance(v,(dict,list)) else json.dumps(v, sort_keys=True))"; }
switch() { q "update public.platform_settings set value = '$1' where key = 'dedicated_receptionist_live'" > /dev/null; }
pilot() { q "update public.platform_settings set value = '{\"mode\":\"pilot\",\"business_ids\":[$1]}' where key = 'dedicated_receptionist_scope'" > /dev/null; }
q "insert into public.business_assistants (business_id, lifecycle, sync, vapi_assistant_id, synced_hash, synced_generation, desired_generation)
   select '$A', 'active', 'in_sync', 'asst-a-own', public.zella_assistant_desired('$A') ->> 'hash', 1, 1" > /dev/null

# before (red): with the switch on and A in the pilot, A's outgoing calls still go through the shared assistant and number
reset; BEFORE_OFF=$(claims); switch true; pilot "\"$A\""
v=$(claims); a=$(of "$v" cb $A)
if ! zown_now; then
[ "$(key "$a" assistant_id)|$(key "$a" phone_number_id)" = "shared-outbound-asst|shared-outbound-number" ] && ok "before (red): A in the pilot still calls out on the shared assistant and number (REQ-VOX-ISO-02 not met)" || bad "red $a"
[ "$(m5 'zella_claim_callback_calls(integer)')|$(m5 'zella_claim_followup_calls(integer,text[])')" = "$CB0|$FU0" ] && ok "before: production's claims (6389cceb, b5cfa7ee)" || bad "before md5"
fi
switch false

if ! zown_now; then
for f in "$FILE" "$RB"; do
  v=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -d "$DB" -f "$f" 2>&1); [[ "$v" == *ISOLATION_REQUIRED* ]] || bad "isolation $f: $v"
done; ok "the file and its rollback refuse outside read committed"
grep -q "pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0))" "$FILE" && grep -q "pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0))" "$RB" \
  && grep -q "lock_timeout" "$FILE" && grep -q "lock_timeout" "$RB" && [ "$(cat "$FILE" "$RB" | grep -c "__MD5_")" = 0 ] && ok "schema change lock, lock wait limit, every md5 pin filled" || bad "locks or pins"
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && ok "applies" || { bad "applies: $("${P[@]}" -d "$DB" -f "$FILE" 2>&1 | grep -m2 ERROR)"; ZCLAIM_STATUS=1; exit 1; }
CB1=$(m5 'zella_claim_callback_calls(integer)'); FU1=$(m5 'zella_claim_followup_calls(integer,text[])')
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && [ "$(m5 'zella_claim_callback_calls(integer)')|$(m5 'zella_claim_followup_calls(integer,text[])')" = "$CB1|$FU1" ] && [ "$CB1" != "$CB0" ] && [ "$FU1" != "$FU0" ] && ok "applies again (the same versions)" || bad "second apply"
fi
[ "$(q "select string_agg(signature || ':' || definition_md5, ',' order by signature) from public.zella_function_archive where migration = 'zella_dedicated_receptionist_outbound'")" = "public.zella_claim_callback_calls(integer):$CB0,public.zella_claim_followup_calls(integer,text[]):$FU0" ] && ok "both claims archived exactly once" || bad "archive"

# switch off: exactly today's claims
reset; [ "$(claims)" = "$BEFORE_OFF" ] && ok "switch off: both claims hand out exactly what they did before the file (the shared assistant and number)" || bad "off differs"

# green: A in the pilot, in sync: its own assistant, its own number, the saved prompt's variables
switch true; pilot "\"$A\""; reset
v=$(claims); a=$(of "$v" cb $A); t=$(of "$v" task $A); b=$(of "$v" cb $B)
[ "$(key "$a" mode)|$(key "$a" live)|$(key "$a" assistant_id)" = "dedicated|True|asst-a-own" ] && ok "green: A's callback goes out on A's own saved assistant, live" || bad "green cb $a"
[ "$(key "$a" phone_number_id)" = zti-vapi-a-second ] && ok "the callback uses the number its call came in on" || bad "preferred $(key "$a" phone_number_id)"
[ "$(key "$t" phone_number_id)" = zti-suite-vapi-a ] && ok "a task whose call came in on a paused number uses A's oldest active number, never the paused one" || bad "paused $(key "$t" phone_number_id)"
[[ "$(key "$a" variables)" == *zella_notices* && "$(key "$a" variables)" == *zella_closures* ]] && ok "the saved prompt's variables travel with the call" || bad "vars $(key "$a" variables)"
[[ "$a$t" != *shared-outbound* && "$a$t" != *zti-vapi-b* ]] && ok "never the shared assistant or number, never B's number, for A" || bad "cross $a"
[ "$(key "$b" assistant_id)|$(key "$b" phone_number_id)|$(key "$b" mode)" = "shared-outbound-asst|shared-outbound-number|None" ] && ok "B (not in the pilot) keeps today's path exactly" || bad "b $b"
v=$(peek "select public.zella_call_config('$A', null) ->> 'phone_number_id'"); [ "$v" = zti-suite-vapi-a ] && ok "no call to prefer: A's oldest active number" || bad "oldest $v"

# held: the assistant isn't ready (settings moved on) -> never handed out, no attempt used, back in 15 minutes
q "update public.businesses set name = 'Business A renamed' where id = '$A'" > /dev/null; reset
v=$(srv "select jsonb_build_object('cb', public.zella_claim_callback_calls(10), 'task', public.zella_claim_followup_calls(10, null))")
[ -z "$(of "$v" cb $A)" ] && [ -z "$(of "$v" task $A)" ] && [ -n "$(of "$v" cb $B)" ] && ok "out of date: A's callback and task are held, not handed out; B's still are" || bad "held $v"
v=$(q "select status || '/' || attempts || '/' || (due_at between now() + interval '14 minutes' and now() + interval '16 minutes') from public.callbacks where id = '$CBA'")
[ "$v" = "scheduled/0/true" ] && ok "the held callback: back in 15 minutes, no attempt used" || bad "cb held $v"
v=$(q "select status || '/' || attempts || '/' || outcome_notes || '/' || (due_at between now() + interval '14 minutes' and now() + interval '16 minutes') from public.followup_tasks where id = '$TA'")
[ "$v" = "pending/0/assistant_not_ready/true" ] && ok "the held task: pending, no attempt used, reason assistant_not_ready, back in 15 minutes" || bad "task held $v"
v=$(q "select sync || '/' || (next_attempt_at < now() + interval '2 minutes') from public.business_assistants where business_id = '$A'")
[ "$v" = "pending/true" ] && ok "the out-of-date assistant is marked dirty at once (catch-up)" || bad "dirty $v"
v=$(peek "select public.zella_call_config('$A', null)"); [ "$(key "$v" hold)|$(key "$v" live)|$(key "$v" assistant_id)" = "assistant_not_ready|False|None" ] && ok "config: hold assistant_not_ready, no assistant id" || bad "cfg hold $v"
q "update public.businesses set name = 'Business A' where id = '$A'" > /dev/null
for s in pending drifted failed dead_letter; do
  q "update public.business_assistants set sync = '$s' where business_id = '$A'" > /dev/null
  [ "$(key "$(peek "select public.zella_call_config('$A', null)")" hold)" = assistant_not_ready ] || bad "sync $s not held"
done; ok "pending, drifted, failed or a dead letter: held"
q "update public.business_assistants set sync = 'in_sync' where business_id = '$A'" > /dev/null
q "update public.business_phone_numbers set status = 'paused' where business_id = '$A'" > /dev/null
v=$(peek "select public.zella_call_config('$A', null)"); [ "$(key "$v" hold)|$(key "$v" live)" = "number_not_ready|False" ] && ok "no active number of its own: held (number_not_ready), never another business's or the shared one" || bad "no number $v"
q "update public.business_phone_numbers set status = 'active' where business_id = '$A' and vapi_phone_number_id <> 'zti-vapi-a-paused'" > /dev/null
q "update public.platform_settings set value = 'false' where key = 'calls_live'" > /dev/null
v=$(peek "select public.zella_call_config('$A', null)"); [ "$(key "$v" live)|$(key "$v" hold)|$(key "$v" assistant_id)" = "False|None|asst-a-own" ] && ok "calls_live off: not live, no hold (the item is a dry run, as today)" || bad "calls off $v"
q "update public.platform_settings set value = 'true' where key = 'calls_live'" > /dev/null
switch false; v=$(peek "select public.zella_call_config('$A', null)"); [ "$v" = "$(peek "select public.zella_call_config()")" ] && ok "kill switch: the config is today's at once" || bad "kill $v"

# server only
for who in 7e000000-0000-4000-8000-0000000000a1 7e000000-0000-4000-8000-0000000000b1 7e000000-0000-4000-8000-0000000000f1; do
  v=$(as "$who" "select public.zella_call_config('$A', null)"); [[ "$v" == *"permission denied"* ]] || bad "$who calls config: $v"
done; ok "zella_call_config(business, number) is server only: A's and B's members and a Zella Voice owner are refused"

# rollback
q "update public.zella_function_archive set definition = definition || ' ' where migration = 'zella_dedicated_receptionist_outbound' and signature like '%callback%'" > /dev/null
if ! zown_now; then
v=$("${P[@]}" -d "$DB" -f "$RB" 2>&1); [[ "$v" == *ROLLBACK_DRIFT* ]] && [ "$(m5 'zella_claim_followup_calls(integer,text[])')" = "$FU1" ] && ok "rollback refuses an archive that isn't the original; nothing rolled back" || bad "rb drift $v"
q "update public.zella_function_archive set definition = rtrim(definition, ' ') where migration = 'zella_dedicated_receptionist_outbound'" > /dev/null
"${P[@]}" -d "$DB" -f "$RB" > /dev/null 2>&1 && [ "$(m5 'zella_claim_callback_calls(integer)')|$(m5 'zella_claim_followup_calls(integer,text[])')" = "$CB0|$FU0" ] \
  && [ "$(q "select count(*) from pg_proc where oid = to_regprocedure('public.zella_call_config(uuid,text)')")" = 0 ] && ok "rolls back: production's claims exactly, the new config gone" || bad "rollback"
"${P[@]}" -d "$DB" -f "$RB" > /dev/null 2>&1 && ok "rolls back twice" || bad "rollback twice"
reset; [ "$(claims)" = "$BEFORE_OFF" ] && ok "after the rollback the claims are exactly today's" || bad "after rb"
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && [ "$(m5 'zella_claim_callback_calls(integer)')" = "$CB1" ] && ok "applies again after the rollback" || bad "reapply"
fi

echo; [ $fails = 0 ] && echo "ALL PASSED" || echo "$fails FAILED"
ZCLAIM_STATUS=$fails; exit $fails
