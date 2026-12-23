#!/usr/bin/env bash
# sql/zella_assistant_sync_queue.sql (D-276 spec §3, §4.4, §8.1, §8.2) on an ISOLATED copy of production's structure
# (never production; QA-1). Applies sql/zella_provider_deletions_assistant.sql and sql/zella_dedicated_receptionist.sql
# first (built, not applied). The worker is played here by SQL calls as the server key; nothing is sent anywhere.
# Run-unique names, claimed for the whole run (tests/lib/name_claim.sh); ZPG_TEMPLATE=<existing template> skips the
# template build. Never a shared template such as zlive.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
ZSFX="$$_$RANDOM"; DB=${DB:-zdrq_$ZSFX}
. "$REPO/tests/lib/own_state.sh" zella_assistant_sync_queue   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zdrq_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
zclaim_build ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; ZCLAIM_STATUS=1; exit 1; }
# production has files applied that the records still list as pending: the suite runs on what production really is
"$REPO/tests/lib/applied_unrecorded.sh" "$DB" > /dev/null || { echo "FAIL build: production's applied, unrecorded files"; ZCLAIM_STATUS=1; exit 1; }
for f in tests/tenant_isolation/suite/fixture.sql \
         tests/dedicated_receptionist/fixtures.sql tests/assistant_sync_queue/fixtures.sql; do
  "${P[@]}" -d "$DB" -f "$REPO/$f" > /dev/null 2>&1 || { echo "FAIL setup $f"; ZCLAIM_STATUS=1; exit 1; }
done
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d "$DB" -c "$1" 2>&1; }
as() { local c
  case "$1" in
    service) c="set local request.jwt.claims = '{\"role\":\"service_role\"}'; set local role service_role;";;
    anon) c="set local request.jwt.claims = '{\"role\":\"anon\"}'; set local role anon;";;
    *) c="set local request.jwt.claims = '{\"role\":\"authenticated\",\"sub\":\"$1\",\"aal\":\"aal2\"}'; set local role authenticated;";;
  esac
  "${P[@]}" -d "$DB" -c "begin; $c $2; commit;" 2>&1; }
srv() { as service "$1"; }
A=7e000000-0000-4000-8000-00000000000a; B=7e000000-0000-4000-8000-00000000000b; C=7e000000-0000-4000-8000-00000000000c
u() { echo "7e000000-0000-4000-8000-0000000000$1"; }
FILE="$REPO/sql/zella_assistant_sync_queue.sql"; RB="$REPO/sql/rollback/zella_assistant_sync_queue_rollback.sql"
# the worker's calls
claim() { srv "select coalesce(jsonb_agg(e order by e ->> 'business_id'), '[]') from jsonb_array_elements(public.zella_assistant_sync_claim(${1:-20})) e"; }
env_of() { echo "$1" | python3 -c "import json,sys; d=[e for e in json.load(sys.stdin) if e['business_id']=='$2']; print(json.dumps(d[0]) if d else '')"; }
fld() { echo "$1" | python3 -c "import json,sys; d=json.loads(sys.stdin.read() or 'null'); v=d and d.get('$2'); print(v if not isinstance(v,(dict,list)) else json.dumps(v))"; }
# claim, release every other business's envelope (as a worker that only sends one), print this business's
cl1() { local c e; c=$(claim); for e in $(echo "$c" | python3 -c "import json,sys; [print(x['row_id']+','+x['claim_token']) for x in json.load(sys.stdin) if x['business_id']!='$1']"); do
  srv "select public.zella_assistant_sync_result('${e%,*}', '${e#*,}', 'network')" > /dev/null; done; env_of "$c" "$1"; }
dispatch() { srv "select public.zella_assistant_sync_dispatch('$1', '$2') ->> 'decision'"; }
result() { srv "select public.zella_assistant_sync_result('$1', '$2', $3)"; }
st() { q "select concat_ws('|', lifecycle, sync, desired_generation, synced_generation, attempts, coalesce(last_error_code, '-')) from public.business_assistants where business_id = '$1'"; }
ev() { q "select string_agg(kind, ',' order by id) from public.business_assistant_events where business_id = '$1'"; }
due() { q "update public.business_assistants set next_attempt_at = now() - interval '1 second' where business_id = '$1'" > /dev/null; }
backdate_events() { q "alter table public.business_assistant_events disable trigger user; update public.business_assistant_events set created_at = created_at - interval '1 hour' where $1; alter table public.business_assistant_events enable trigger user" > /dev/null; }
pilot() { q "update public.platform_settings set value = '{\"mode\":\"pilot\",\"business_ids\":[$1]}' where key = 'dedicated_receptionist_scope'" > /dev/null; }
switch() { q "update public.platform_settings set value = '$1' where key = 'dedicated_receptionist_live'" > /dev/null; }
# the clock the receptionist's prompt reads ("It is Wednesday ... at 11:24 AM"). Until sql/zella_dedicated_receptionist_calls.sql the whole prompt was
# hashed, so in part 1 a minute that turned between a claim and its dispatch answered "stale", rightly, and failed a check at random. The copy's
# clock stands still there, and is turned on purpose below. In part 2 it runs, except for that one check
CLOCK_DEF=$(q "select pg_get_functiondef(oid) from pg_proc where proname = 'zella_business_local_now' and pronamespace = 'public'::regnamespace")
[[ "$CLOCK_DEF" == *"DEFAULT now()"* ]] || { echo "FAIL the clock (zella_business_local_now) no longer takes now() by default: hold it another way"; ZCLAIM_STATUS=1; exit 1; }
clock_at() { "${P[@]}" -d "$DB" -c "${CLOCK_DEF/DEFAULT now()/DEFAULT timestamptz \'$1\'}" 2>&1; }
clock_runs() { "${P[@]}" -d "$DB" -c "$CLOCK_DEF" > /dev/null; }
T0=$(q "select now()")
FNS="'zella_assistant_stopped', 'zella_assistant_desired', 'zella_assistant_event', 'zella_assistant_backoff', 'zella_assistant_mark_wanted', 'zella_assistant_mark_dirty', 'zella_assistant_queue_deletion', 'zella_assistant_retire', 'zella_assistant_sync_claim', 'zella_assistant_sync_dispatch', 'zella_assistant_sync_result', 'zella_assistant_sync_sweep', 'zella_admin_business_assistant_requeue', 'zella_assistant_on_publish', 'zella_assistant_on_knowledge', 'zella_assistant_on_business', 'zella_assistant_on_business_delete', 'zella_assistant_on_deletion_request', 'zella_assistant_on_provider_deletion'"
fp() { q "select concat_ws('|', (select count(*) from pg_proc p where p.proname in ($FNS)), (select string_agg(tgname, ',' order by tgname) from pg_trigger where tgname like 'zella_assistant_on_%'))"; }
TRG="zella_assistant_on_business_delete_trg,zella_assistant_on_business_trg,zella_assistant_on_deletion_request_trg,zella_assistant_on_knowledge_trg,zella_assistant_on_provider_deletion_trg,zella_assistant_on_publish_trg"

if ! zown_now; then
[ "$(fp)" = "0" ] && ok "before: no queue functions or triggers" || bad "before $(fp)"
for f in "$FILE" "$RB"; do
  v=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -d "$DB" -f "$f" 2>&1); [[ "$v" == *ISOLATION_REQUIRED* ]] || bad "isolation $f: $v"
done; ok "the file and its rollback refuse outside read committed"
grep -q "pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0))" "$FILE" && grep -q "pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0))" "$RB" \
  && grep -q "lock_timeout" "$FILE" && grep -q "lock_timeout" "$RB" && [ "$(cat "$FILE" "$RB" | grep -c "__MD5_")" = 0 ] && ok "schema change lock, lock wait limit, every md5 pin filled" || bad "locks or pins"
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && ok "applies" || { bad "applies: $("${P[@]}" -d "$DB" -f "$FILE" 2>&1 | grep -m2 ERROR)"; ZCLAIM_STATUS=1; exit 1; }
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && [ "$(fp)" = "19|$TRG" ] && ok "applies again: 19 functions, 6 triggers, nothing existing replaced" || bad "second apply $(fp)"
fi

zown_now || { v=$(clock_at "$T0"); [ -z "$v" ] || { bad "the clock could not be held: $v"; }; }

# server only (TEN-3, SEC-5)
for who in "$(u a1)" "$(u a2)" "$(u b1)" "$(u f1)" anon; do
  for f in "zella_assistant_sync_claim(20)" "zella_assistant_sync_dispatch('$A', '$A')" "zella_assistant_sync_result('$A', '$A', 'ok')" \
           "zella_assistant_mark_wanted('$A')" "zella_assistant_mark_dirty('$A', 'x')" "zella_assistant_sync_sweep(10)" "zella_assistant_stopped('$A')" "zella_assistant_desired('$A')"; do
    v=$(as "$who" "select public.$f"); [[ "$v" == *"permission denied"* ]] || bad "$who calls $f: $v"
  done
done; ok "the worker's functions are server only: A's and B's members, a Zella Voice owner and anonymous are refused"

# mark wanted (§3.2): in scope, not stopped, a number, settings that can be sent
v=$(srv "select public.zella_assistant_mark_wanted('$A') ->> 'reason'"); [ "$v" = out_of_scope ] && ok "the empty pilot: nobody is wanted" || bad "oos $v"
pilot "\"$A\",\"$B\""
q "update public.business_phone_numbers set status = 'paused' where business_id = '$B'" > /dev/null
v=$(srv "select public.zella_assistant_mark_wanted('$B') ->> 'reason'"); [ "$v" = no_number ] && ok "no active number with a Vapi id: not wanted" || bad "no number $v"
q "update public.business_phone_numbers set status = 'active' where business_id = '$B'" > /dev/null
q "update public.businesses set suspended_at = now() where id = '$B'" > /dev/null
v=$(srv "select public.zella_assistant_mark_wanted('$B') ->> 'reason'"); [ "$v" = suspended ] && ok "a suspended business is not wanted" || bad "suspended $v"
q "update public.businesses set suspended_at = null where id = '$B'" > /dev/null
q "update public.platform_settings set value = 'null' where key = 'vapi_server_url'" > /dev/null
v=$(srv "select public.zella_assistant_mark_wanted('$A') ->> 'reason'"); [ "$v" = not_ready ] && ok "settings that can't be sent: not wanted" || bad "not ready $v"
q "update public.platform_settings set value = '\"https://zella.test/functions/v1/voice-rules\"' where key = 'vapi_server_url'" > /dev/null
v=$(srv "select public.zella_assistant_mark_wanted('$A') ->> 'ok'; select public.zella_assistant_mark_wanted('$A') ->> 'ok'"); [ "$v" = "true
true" ] && [ "$(st $A)" = "wanted|pending|0|0|0|-" ] && [ "$(ev $A)" = wanted ] && ok "A wanted: one row, pending, one event, also when asked twice" || bad "wanted $v $(st $A) $(ev $A)"

# a publish marks only that business (§8.1 "B publishes")
q "insert into public.ai_agents (id, business_id, name, agent_type) values ('7e000000-0000-4000-8000-0000000a9e0b', '$B', 'B receptionist', 'receptionist')" > /dev/null
v=$(q "insert into public.agent_config_versions (business_id, agent_id, version, config, status, published_at) values ('$B', '7e000000-0000-4000-8000-0000000a9e0b', 1, '{}', 'published', now())")
[ -z "$v" ] && [ "$(st $B)" = "wanted|pending|0|0|0|-" ] && [ "$(st $A)" = "wanted|pending|0|0|0|-" ] && ok "B publishes: B's row is made; A's generation is unchanged" || bad "publish $v $(st $B) $(st $A)"
q "update public.business_assistants set sync = 'in_sync' where business_id = '$B'" > /dev/null
q "update public.agent_config_versions set status = 'superseded' where business_id = '$B'; update public.agent_config_versions set status = 'published' where business_id = '$B'" > /dev/null
v2=$(q "select sync || '|' || (next_attempt_at - updated_at = interval '10 seconds') from public.business_assistants where business_id = '$B'")
[ "$v2" = "pending|true" ] && ok "a publish marks the row dirty with a 10 second debounce" || bad "publish dirty $v2"
q "update public.business_assistants set sync = 'in_sync' where business_id = '$B'" > /dev/null
q "insert into public.knowledge_items (business_id, kind, title, answer, status) values ('$B', 'faq', 'Parking', 'Free parking behind the building.', 'ready')" > /dev/null
v=$(q "select sync || '|' || (next_attempt_at - updated_at = interval '60 seconds') from public.business_assistants where business_id = '$B'")
[ "$v" = "pending|true" ] && [ "$(st $A)" = "wanted|pending|0|0|0|-" ] && ok "B approves a knowledge answer: only B is marked (60 second debounce)" || bad "knowledge $v"
AT="select next_attempt_at from public.business_assistants where business_id = '$B'"; v0=$(q "$AT")
srv "select public.zella_assistant_mark_dirty('$B', 'settings')" > /dev/null; v=$(q "$AT")
[ -n "$v0" ] && [ "$v" = "$v0" ] && ok "a second mark keeps the earlier time (ten quick saves, one update)" || bad "debounce $v"

# switch off: dry run (§7.2)
due $A; due $B
c=$(claim); ea=$(env_of "$c" $A); eb=$(env_of "$c" $B)
[ "$(fld "$ea" operation)" = create ] && [ "$(fld "$ea" generation)" = 1 ] && [ -n "$(fld "$eb" claim_token)" ] && ok "claim: A and B each get a create envelope (generation 1)" || bad "claim $c"
pl=$(fld "$ea" payload)
grep -q "\"zella_business_id\": \"$A\"" <<< "$pl" && grep -q "\"zella_create_key\": \"$(q "select create_key from public.business_assistants where business_id = '$A'")\"" <<< "$pl" \
  && ! grep -q "$B" <<< "$pl" && ! grep -qiE 'sk_live|eyJ[a-zA-Z0-9]{10,}|test-secret|Customer A|\+15555550101' <<< "$pl" && ok "A's payload: built in the database, A's metadata and create key, nothing of B's, no secret, no customer" || bad "payload"
# today the hash covers only what doesn't change with the date (sql/zella_dedicated_receptionist_calls.sql)
SENT="public.zella_assistant_config('$A') -> 'assistant'"; zown_now && SENT="public.zella_assistant_parts('$A') -> 'stable'"
[ "$(q "select desired_hash = md5(($SENT)::text) from public.business_assistants where business_id = '$A'")" = t ] && ok "desired hash = md5 of the assistant (the eval runner's hash)" || bad "hash"
v=$(claim); [ "$v" = "[]" ] && ok "a second claim gets nothing while both are claimed (one in flight per business)" || bad "double claim $v"
ta=$(fld "$ea" claim_token); tb=$(fld "$eb" claim_token)
[ "$(dispatch "$(fld "$ea" row_id)" "$tb")" = not_claimed ] && ok "dispatch with B's token for A's row: not_claimed" || bad "cross token"
[ "$(dispatch "$(fld "$ea" row_id)" "$ta")" = dry_run ] && [ "$(st $A)" = "wanted|dry_run|1|0|0|-" ] && [ "$(ev $A)" = "wanted,dry_run" ] && ok "switch off: dispatch answers dry_run, records it, nothing sent" || bad "dry run $(st $A) $(ev $A)"
[ "$(dispatch "$(fld "$eb" row_id)" "$tb")" = dry_run ] || bad "dry run B"
v=$(result "$(fld "$ea" row_id)" "$ta" "'ok', 'vapi-a-1', now(), 'e1'"); [[ "$v" == *not_current_claim* ]] && ok "a result after a dry run is refused (nothing was sent)" || bad "result after dry run $v"
due $A; [ "$(claim)" = "[]" ] && ok "while the switch is off, dry-run rows aren't claimed again" || bad "dry claim"

# switch on: create
switch true; due $A; due $B
c=$(claim); ea=$(env_of "$c" $A); ra=$(fld "$ea" row_id); ta=$(fld "$ea" claim_token); eb=$(env_of "$c" $B); rb=$(fld "$eb" row_id); tb=$(fld "$eb" claim_token)
[ "$(fld "$ea" operation)" = create ] && [ "$(fld "$ea" generation)" = 1 ] && ok "switch on: dry-run rows are claimed; the same settings keep generation 1" || bad "on claim $c"
v=$(result "$ra" "$ta" "'ok', 'vapi-a-1', now(), 'e1'"); [[ "$v" == *not_sent* ]] && ok "a result before go is refused (not_sent)" || bad "before go $v"
[ "$(dispatch "$ra" "$ta")" = go ] && [ "$(st $A | cut -d'|' -f2)" = sending ] && ok "dispatch: go, the row is sending" || bad "go"
v=$(result "$ra" "$ta" "'ok', 'vapi-a-1', '2026-12-09 10:00+00', 'e1'"); [[ "$v" == *'"sync": "in_sync"'* ]] && [ "$(st $A)" = "active|in_sync|1|1|0|-" ] && ok "2xx on create: active, in sync, generation 1 synced" || bad "create $v $(st $A)"
v=$(result "$ra" "$ta" "'ok', 'vapi-a-1', now(), 'e1'"); [[ "$v" == *not_current_claim* ]] && [ "$(ev $A | grep -o created | wc -l)" = 1 ] && ok "a second result for that claim counts once" || bad "twice $v"
[ "$(q "select synced_payload = in_flight_payload or in_flight_payload is null from public.business_assistants where business_id = '$A'")" = t ] \
  && [ "$(q "select synced_payload -> 'metadata' ->> 'zella_business_id' from public.business_assistants where business_id = '$A'")" = "$A" ] && ok "the synced payload is exactly what was sent" || bad "synced payload"
# B's create: the answer names A's id (forged): refused by the unique id
[ "$(dispatch "$rb" "$tb")" = go ] || bad "go B"
v=$(result "$rb" "$tb" "'ok', 'vapi-a-1', now(), 'e9'"); [ "$(st $B | cut -d'|' -f1,2,6)" = "wanted|failed|vapi_id_conflict" ] && [ "$(q "select vapi_assistant_id from public.business_assistants where business_id = '$A'")" = vapi-a-1 ] \
  && ok "B's create answered with A's id: refused (vapi_id_conflict), A's row untouched" || bad "forged $v $(st $B)"
[ "$(q "select count(*) from public.platform_alerts where kind = 'assistant_sync_refused' and business_id = '$B' and severity = 'urgent'")" = 1 ] && ok "with one urgent alert" || bad "conflict alert"

# two workers at once: one send in flight per business (§8.2)
q "update public.business_assistants set sync = 'pending', attempts = 0, last_error_code = null where business_id = '$B'" > /dev/null; due $B
# the second claims once the first has answered, and the first commits only after that
coproc W1 { "${P[@]}" -d "$DB" 2>&1; }; W1PID=$W1_PID
echo "begin; set local role service_role; select jsonb_array_length(public.zella_assistant_sync_claim(20));" >&"${W1[1]}"; w1=""; read -r -t 120 w1 <&"${W1[0]}"
w2=$(claim); echo "commit; \\q" >&"${W1[1]}"; wait "$W1PID"
[ "$w1" = 1 ] && [ "$w2" = "[]" ] && [ "$(st $B | cut -d'|' -f2)" = claimed ] && ok "two workers at once: the first claims B, the second gets nothing (SKIP LOCKED, then the claim)" || bad "two workers $w1 $w2"
eb=$(env_of "[$(q "select jsonb_build_object('row_id', id, 'business_id', business_id, 'claim_token', claim_token) from public.business_assistants where business_id = '$B'")]" $B)
result "$(fld "$eb" row_id)" "$(fld "$eb" claim_token)" "'network'" > /dev/null; q "update public.business_assistants set sync = 'failed', last_error_code = 'vapi_id_conflict', attempts = 1 where business_id = '$B'" > /dev/null

# nothing to send when the hashes match (§3.3)
due $A; [ "$(cl1 $A)" = "" ] && ok "in sync and recently verified: nothing claimed" || bad "in sync claimed"
q "update public.business_assistants set sync = 'pending' where business_id = '$A'" > /dev/null; due $A
[ "$(cl1 $A)" = "" ] && [ "$(st $A | cut -d'|' -f2)" = in_sync ] && [ "$(ev $A | grep -c skipped_same)" = 1 ] && ok "dirty but unchanged: skipped_same, nothing sent" || bad "skipped $(st $A)"

# verify and drift (§3.7)
q "update public.business_assistants set verify_due_at = now() - interval '1 second' where business_id = '$A'" > /dev/null; due $A
ea=$(cl1 $A); ta=$(fld "$ea" claim_token)
[ "$(fld "$ea" operation)" = verify ] && [ "$(fld "$ea" echo_hash)" = e1 ] && ok "verify due: a verify envelope with the stored echo hash" || bad "verify env $ea"
dispatch "$ra" "$ta" > /dev/null; result "$ra" "$ta" "'ok', null, '2026-12-09 10:00+00', 'e1'" > /dev/null
[ "$(st $A | cut -d'|' -f2)" = in_sync ] && [ "$(ev $A | grep -c verified)" = 1 ] && ok "the same echo hash and time: verified" || bad "verified $(st $A)"
q "update public.business_assistants set verify_due_at = now() - interval '1 second' where business_id = '$A'" > /dev/null; due $A
ea=$(cl1 $A); ta=$(fld "$ea" claim_token); dispatch "$ra" "$ta" > /dev/null
result "$ra" "$ta" "'ok', null, '2026-12-09 11:00+00', 'e-edited'" > /dev/null
[ "$(st $A | cut -d'|' -f2,6)" = "drifted|drifted" ] && [ "$(q "select count(*) from public.platform_alerts where kind = 'assistant_drift' and business_id = '$A'")" = 1 ] \
  && [ "$(q "select detail::text from public.business_assistant_events where business_id = '$A' and kind = 'drift_found'")" = '{"echo_differs": true, "updated_later": true}' ] \
  && ok "an edit at Vapi: drifted, one alert, the event names what differs, never values" || bad "drift $(st $A)"
ea=$(cl1 $A); ta=$(fld "$ea" claim_token)
[ "$(fld "$ea" operation)" = update ] && dispatch "$ra" "$ta" > /dev/null && result "$ra" "$ta" "'ok', null, '2026-12-09 11:05+00', 'e1'" > /dev/null
[ "$(st $A | cut -d'|' -f2)" = in_sync ] && [ "$(ev $A | grep -c drift_repaired)" = 1 ] && ok "repaired by the next update (drift_repaired)" || bad "repair $(st $A) $(ev $A)"

# version pinning (§3.3, §8.2)
srv "select public.zella_assistant_mark_dirty('$A', 'settings')" > /dev/null; q "update public.businesses set name = 'Business A two' where id = '$A'" > /dev/null; due $A
ea=$(cl1 $A); ta=$(fld "$ea" claim_token); g=$(fld "$ea" generation)
[ "$(fld "$ea" operation)" = update ] && [ "$g" = 2 ] && ok "a changed setting raises the generation (2)" || bad "gen $ea"
q "update public.businesses set name = 'Business A three' where id = '$A'" > /dev/null
[ "$(dispatch "$ra" "$ta")" = stale ] && [ "$(st $A | cut -d'|' -f2)" = pending ] && ok "settings changed after the claim: dispatch answers stale, nothing sent" || bad "stale $(st $A)"
due $A; ea=$(cl1 $A); ta=$(fld "$ea" claim_token); [ "$(fld "$ea" generation)" = 3 ] || bad "gen 3 $ea"
dispatch "$ra" "$ta" > /dev/null; q "update public.businesses set name = 'Business A four' where id = '$A'" > /dev/null
v=$(result "$ra" "$ta" "'ok', null, now(), 'e3'"); [ "$(st $A | cut -d'|' -f2,4)" = "pending|3" ] && ok "settings changed while in flight: generation 3 synced, but pending, never in sync with an older version" || bad "in flight $v $(st $A)"
due $A; ea=$(cl1 $A); told=$ta; ta=$(fld "$ea" claim_token)
v=$(result "$ra" "$told" "'ok', null, now(), 'e3'"); [[ "$v" == *not_current_claim* ]] && ok "a late answer for the older claim is refused" || bad "late $v"
dispatch "$ra" "$ta" > /dev/null; result "$ra" "$ta" "'ok', null, now(), 'e4'" > /dev/null; [ "$(st $A)" = "active|in_sync|4|4|0|-" ] && ok "generation 4 sent and in sync" || bad "gen 4 $(st $A)"

# the time of day is not a setting: a day and a minute pass between the claim and the dispatch
q "update public.businesses set name = 'Business A four b' where id = '$A'" > /dev/null; srv "select public.zella_assistant_mark_dirty('$A', 'x')" > /dev/null; due $A
ea=$(cl1 $A); ta=$(fld "$ea" claim_token); clock_at "$(q "select timestamptz '$T0' + interval '1 day 1 minute'")" > /dev/null; v=$(dispatch "$ra" "$ta")
if zown_now; then [ "$v" = go ] && ok "a day and a minute pass after the claim: still go, the date and time are no part of the hash" || bad "clock $v $(st $A)"
else [ "$v" = stale ] && ok "a day and a minute pass after the claim: stale (this file alone hashes the clock too; sql/zella_dedicated_receptionist_calls.sql ended that)" || bad "clock $v $(st $A)"
  due $A; ea=$(cl1 $A); ta=$(fld "$ea" claim_token); [ "$(dispatch "$ra" "$ta")" = go ] || bad "clock: the next claim $(st $A)"; fi
result "$ra" "$ta" "'ok', null, now(), 'e4b'" > /dev/null; [ "$(st $A | cut -d'|' -f2,5)" = "in_sync|0" ] && ok "  and it is sent" || bad "clock sent $(st $A)"
! zown_now || clock_runs || bad "the clock could not be put back"

# failures (§3.6)
q "update public.businesses set name = 'Business A five' where id = '$A'" > /dev/null; srv "select public.zella_assistant_mark_dirty('$A', 'x')" > /dev/null; due $A
ea=$(cl1 $A); ta=$(fld "$ea" claim_token); v=$(result "$ra" "$ta" "'network'")
[ "$(st $A | cut -d'|' -f2,5)" = "pending|0" ] && ok "network error before go: pending, no attempt used" || bad "before go $v $(st $A)"
due $A; ea=$(cl1 $A); ta=$(fld "$ea" claim_token); dispatch "$ra" "$ta" > /dev/null; result "$ra" "$ta" "'http_error', null, null, null, 422" > /dev/null
[ "$(st $A | cut -d'|' -f2,5,6)" = "failed|1|vapi_422" ] && [ "$(q "select count(*) from public.platform_alerts where kind = 'assistant_sync_refused' and business_id = '$A' and severity = 'urgent'")" = 1 ] \
  && [ "$(q "select next_attempt_at - updated_at = interval '60 seconds' from public.business_assistants where business_id = '$A'")" = t ] && ok "422: failed, the code only, an urgent alert, back-off 1 minute" || bad "422 $(st $A)"
due $A; ea=$(cl1 $A); ta=$(fld "$ea" claim_token); dispatch "$ra" "$ta" > /dev/null; result "$ra" "$ta" "'http_error', null, null, null, 429, 120" > /dev/null
[ "$(st $A | cut -d'|' -f2,5)" = "pending|1" ] && [ "$(q "select next_attempt_at - updated_at = interval '120 seconds' from public.business_assistants where business_id = '$A'")" = t ] && ok "429: no attempt used, Retry-After honoured" || bad "429 $(st $A)"
q "update public.platform_settings set value = '2' where key = 'assistant_sync_per_minute'; update public.business_assistants set sent_at = now() - interval '2 minutes'" > /dev/null
srv "select public.zella_assistant_mark_dirty('$B', 'x')" > /dev/null; due $A; due $B
v=$(claim); [ "$(echo "$v" | python3 -c 'import json,sys; print(len(json.load(sys.stdin)))')" = 1 ] && ok "after a 429 the platform rate halves for 10 minutes (2 a minute -> 1)" || bad "halve $v"
for e in $(echo "$v" | python3 -c 'import json,sys; [print(x["row_id"]+","+x["claim_token"]) for x in json.load(sys.stdin)]'); do result "${e%,*}" "${e#*,}" "'network'" > /dev/null; done
backdate_events "http_status = 429"; q "update public.platform_settings set value = '30' where key = 'assistant_sync_per_minute'" > /dev/null
due $A; ea=$(cl1 $A); ta=$(fld "$ea" claim_token); dispatch "$ra" "$ta" > /dev/null; result "$ra" "$ta" "'http_error', null, null, null, 503" > /dev/null
[ "$(st $A | cut -d'|' -f2,5,6)" = "unknown|2|vapi_503" ] && ok "5xx after go: unknown, an attempt counted" || bad "503 $(st $A)"
due $A; ea=$(cl1 $A); ta=$(fld "$ea" claim_token)
[ "$(fld "$ea" operation)" = reconcile ] && [ "$(fld "$ea" reconcile)" = update ] && [ -n "$(fld "$ea" payload)" ] && ok "unknown: reconcile first (read the assistant, compare with the payload sent)" || bad "reconcile env $ea"
dispatch "$ra" "$ta" > /dev/null; result "$ra" "$ta" "'found', null, now(), 'e5'" > /dev/null
[ "$(st $A | cut -d'|' -f2,5)" = "in_sync|0" ] && [ "$(ev $A | tr ',' '\n' | tail -1)" = reconciled ] && ok "found at Vapi: in sync, reconciled" || bad "found $(st $A)"
q "update public.businesses set name = 'Business A six' where id = '$A'" > /dev/null; srv "select public.zella_assistant_mark_dirty('$A', 'x')" > /dev/null; due $A
ea=$(cl1 $A); ta=$(fld "$ea" claim_token); dispatch "$ra" "$ta" > /dev/null; result "$ra" "$ta" "'http_error', null, null, null, 404" > /dev/null
[ "$(st $A | cut -d'|' -f1,2,6)" = "wanted|pending|assistant_missing" ] && [ "$(q "select vapi_assistant_id is null from public.business_assistants where business_id = '$A'")" = t ] \
  && [ "$(q "select detail ->> 'previous_id_tail' from public.business_assistant_events where business_id = '$A' and detail ? 'previous_id_tail'")" = "pi-a-1" ] \
  && [ "$(q "select count(*) from public.platform_alerts where kind = 'assistant_missing' and business_id = '$A'")" = 1 ] && ok "404 on update: wanted again, the id's tail in the log, assistant_missing alert" || bad "404 $(st $A)"
# a lost create, reconciled by its create key
key1=$(q "select create_key from public.business_assistants where business_id = '$A'")
due $A; ea=$(cl1 $A); ta=$(fld "$ea" claim_token); [ "$(fld "$ea" operation)" = create ] || bad "recreate $ea"
dispatch "$ra" "$ta" > /dev/null; result "$ra" "$ta" "'network'" > /dev/null; [ "$(st $A | cut -d'|' -f2)" = unknown ] && ok "a create's answer lost after go: unknown" || bad "lost create $(st $A)"
due $A; ea=$(cl1 $A); ta=$(fld "$ea" claim_token)
[ "$(fld "$ea" reconcile)" = create ] && [ "$(fld "$ea" create_key)" = "$key1" ] && [ -n "$(fld "$ea" created_after)" ] && ok "reconcile a create: by the stored create key, created after the send" || bad "reconcile create $ea"
dispatch "$ra" "$ta" > /dev/null; result "$ra" "$ta" "'absent'" > /dev/null
[ "$(st $A | cut -d'|' -f2)" = unknown ] && [ "$(q "select next_attempt_at - updated_at = interval '5 minutes' from public.business_assistants where business_id = '$A'")" = t ] && ok "not found once: still unknown, read again in 5 minutes" || bad "absent 1 $(st $A)"
due $A; ea=$(cl1 $A); ta=$(fld "$ea" claim_token); dispatch "$ra" "$ta" > /dev/null; result "$ra" "$ta" "'found', 'vapi-a-2', now(), 'e6'" > /dev/null
[ "$(st $A | cut -d'|' -f1,2)" = "active|in_sync" ] && [ "$(q "select vapi_assistant_id from public.business_assistants where business_id = '$A'")" = vapi-a-2 ] && ok "found on the second read: adopted, no duplicate created" || bad "adopt $(st $A)"
# B: lost create never found on two reads -> created again with the same key
q "update public.business_assistants set sync = 'pending', attempts = 0, last_error_code = null where business_id = '$B'" > /dev/null; due $B
eb=$(cl1 $B); tb=$(fld "$eb" claim_token); dispatch "$rb" "$tb" > /dev/null; result "$rb" "$tb" "'network'" > /dev/null
for i in 1 2; do due $B; eb=$(cl1 $B); tb=$(fld "$eb" claim_token); dispatch "$rb" "$tb" > /dev/null; result "$rb" "$tb" "'absent'" > /dev/null; done
due $B; eb=$(cl1 $B); [ "$(st $B | cut -d'|' -f2)" = claimed ] && [ "$(fld "$eb" operation)" = create ] && ok "not found on two reads: safe to create again" || bad "recreate B $(st $B) $eb"
result "$rb" "$(fld "$eb" claim_token)" "'network'" > /dev/null
# stale sending
due $A; q "update public.businesses set name = 'Business A seven' where id = '$A'" > /dev/null; srv "select public.zella_assistant_mark_dirty('$A', 'x')" > /dev/null; due $A
ea=$(cl1 $A); ta=$(fld "$ea" claim_token); dispatch "$ra" "$ta" > /dev/null
q "update public.business_assistants set sent_at = now() - interval '11 minutes' where business_id = '$A'" > /dev/null; e2=$(cl1 $A)
[ "$(st $A | cut -d'|' -f6)" = stale_sending ] && [ "$(q "select count(*) from public.business_assistant_events where business_id = '$A' and kind = 'lost' and detail ->> 'code' = 'stale_sending'")" = 1 ] \
  && [ "$(fld "$e2" operation)" = reconcile ] && ok "sending for 10 minutes: unknown and reconciled first, never retried blind" || bad "stale sending $(st $A)"
v=$(result "$ra" "$ta" "'ok', null, now(), 'e7'"); [[ "$v" == *not_current_claim* ]] && ok "and its late answer is refused" || bad "stale answer $v"
result "$ra" "$(fld "$e2" claim_token)" "'network'" > /dev/null
# dead letter and the admin requeue
q "update public.business_assistants set sync = 'pending', attempts = 9, next_attempt_at = now() - interval '1 second' where business_id = '$A'" > /dev/null
ea=$(cl1 $A); ta=$(fld "$ea" claim_token); dispatch "$ra" "$ta" > /dev/null; result "$ra" "$ta" "'http_error', null, null, null, 422" > /dev/null
[ "$(st $A | cut -d'|' -f2,5)" = "dead_letter|10" ] && [ "$(q "select count(*) from public.platform_alerts where kind = 'assistant_sync_dead_letter' and business_id = '$A'")" = 1 ] && ok "10 attempts: dead letter, one alert" || bad "dead letter $(st $A)"
due $A; [ "$(cl1 $A)" = "" ] && ok "a dead letter is never claimed" || bad "dl claimed"
for who in a1 f2 f4; do v=$(as "$(u $who)" "select public.zella_admin_business_assistant_requeue('$A', 'Fixed the payload')"); [[ "$v" == *NOT_ALLOWED* ]] || bad "requeue by $who $v"; done; ok "requeue: A's owner, an admin with businesses.view only, a read only admin refused"
v=$(as "$(u f3)" "select public.zella_admin_business_assistant_requeue('$A', 'x')"); [[ "$v" == *REASON_REQUIRED* ]] && ok "requeue needs a reason" || bad "reason $v"
v=$(as "$(u f3)" "select public.zella_admin_business_assistant_requeue('$A', 'Fixed the payload') ->> 'how'"); [ "$v" = dead_letter ] && [ "$(st $A | cut -d'|' -f2,5)" = "pending|0" ] \
  && [ "$(q "select (actor = '$(u f3)')::text from public.business_assistant_events where business_id = '$A' and kind = 'requeued'")" = true ] \
  && [ "$(q "select new_data ->> 'reason' from public.audit_logs where action = 'receptionist.requeued' and entity_id = '$A'")" = "Fixed the payload" ] && ok "ai.configure puts it back once: pending, attempts 0, the person in the event, audited" || bad "requeue $v $(st $A)"
v=$(as "$(u f3)" "select public.zella_admin_business_assistant_requeue('$C', 'Sync now please')"); [[ "$v" == *NOT_ELIGIBLE* ]] && ok "requeue of an out-of-scope business with no row: NOT_ELIGIBLE" || bad "requeue C $v"
# a key problem holds the queue
ea=$(cl1 $A); ta=$(fld "$ea" claim_token); dispatch "$ra" "$ta" > /dev/null; result "$ra" "$ta" "'http_error', null, null, null, 401" > /dev/null
[ "$(q "select count(*) from public.platform_alerts where kind = 'vapi_key_problem' and severity = 'urgent' and business_id is null")" = 1 ] && ok "401: one platform vapi_key_problem alert" || bad "401 alert"
q "update public.business_assistants set next_attempt_at = now() - interval '1 second', sync = 'pending' where sync not in ('claimed', 'sending')" > /dev/null; [ "$(claim)" = "[]" ] && ok "the whole queue backs off for 15 minutes" || bad "401 hold"
backdate_events "http_status = 401"

# stopped businesses (§3.4) and lifecycle (§3.5)
q "update public.businesses set suspended_at = now() where id = '$B'" > /dev/null; due $A; due $B
c=$(claim); [ -n "$(env_of "$c" $A)" ] && [ -z "$(env_of "$c" $B)" ] && [ "$(st $B | cut -d'|' -f6)" = business_stopped ] && [ "$(ev $B | tr ',' '\n' | tail -1)" = deferred ] \
  && ok "B suspended: B deferred with a reason, A syncs normally" || bad "suspended $(st $B)"
for e in $(echo "$c" | python3 -c 'import json,sys; [print(x["row_id"]+","+x["claim_token"]) for x in json.load(sys.stdin)]'); do result "${e%,*}" "${e#*,}" "'network'" > /dev/null; done
q "update public.businesses set suspended_at = null where id = '$B'" > /dev/null
[ "$(q "select next_attempt_at <= now() from public.business_assistants where business_id = '$B'")" = t ] && ok "B resumed: its deferred sync runs at once" || bad "resume"
q "update public.business_assistants set vapi_assistant_id = 'vapi-b-1', lifecycle = 'active', sync = 'in_sync' where business_id = '$B'" > /dev/null
q "insert into public.business_deletion_requests (business_id, business_name, reason, requested_by, froze_business) values ('$B', 'Business B', 'Closing down soon', '$(u b1)', true)" > /dev/null
[ "$(st $B | cut -d'|' -f1)" = retired ] && [ "$(q "select count(*) from public.provider_deletions where object_kind = 'assistant'")" = 0 ] && ok "B frozen for deletion: retired, nothing deleted" || bad "freeze $(st $B)"
q "update public.business_deletion_requests set status = 'cancelled', cancelled_at = now(), cancelled_by = '$(u b1)' where business_id = '$B'" > /dev/null
[ "$(st $B | cut -d'|' -f1,2)" = "active|pending" ] && [ "$(ev $B | tr ',' '\n' | tail -1)" = reactivated ] && ok "\"Keep my account\": active again and marked dirty" || bad "keep $(st $B)"
v=$(q "delete from public.businesses where id = '$B'"); [[ "$v" == *ASSISTANT_ACTIVE* ]] && ok "B can't be purged while its assistant is active (retire, queue, purge)" || bad "purge $v"
q "update public.businesses set cancelled_at = now() where id = '$A'" > /dev/null
[ "$(st $A | cut -d'|' -f1)" = deletion_queued ] && [ "$(q "select concat_ws('|', provider, object_kind, external_id, business_id, reason, status) from public.provider_deletions where object_kind = 'assistant'")" = "vapi|assistant|vapi-a-2|$A|business_deletion|queued" ] \
  && [ "$(st $B | cut -d'|' -f1)" = active ] && ok "A closed: retired and its own Vapi id queued for deletion (business_deletion); B untouched" || bad "close $(st $A)"
q "update public.provider_deletions set status = 'done', done_at = now() where external_id = 'vapi-a-2'" > /dev/null
[ "$(st $A | cut -d'|' -f1)" = deleted ] && [ "$(ev $A | tr ',' '\n' | tail -1)" = deleted ] && ok "the deletion done: deleted" || bad "deleted $(st $A)"
q "update public.businesses set cancelled_at = null where id = '$A'" > /dev/null
v=$(srv "select public.zella_assistant_mark_wanted('$A') ->> 'lifecycle'"); [ "$v" = wanted ] && [ "$(q "select vapi_assistant_id is null and create_key <> '$key1' from public.business_assistants where business_id = '$A'")" = t ] && ok "A comes back (D-25): a fresh assistant, a new create key" || bad "back $v"

# the sweep
q "update public.platform_settings set value = '{\"mode\":\"all\"}' where key = 'dedicated_receptionist_scope'" > /dev/null
q "update public.business_assistants set sync = 'in_sync', synced_hash = 'old', verified_at = now() - interval '2 days', verify_due_at = null where business_id = '$B'" > /dev/null
v=$(srv "select public.zella_assistant_sync_sweep(100)"); [[ "$v" == *'"wanted": 1'* && "$v" == *'"dirty": 1'* ]] && [ "$(st $C | cut -d'|' -f1,2)" = "wanted|pending" ] && [ "$(st $B | cut -d'|' -f2)" = pending ] \
  && ok "the sweep: C (now in scope) wanted, B's changed settings marked dirty" || bad "sweep $v $(st $C) $(st $B)"
q "update public.business_assistants set sync = 'in_sync', synced_hash = desired_hash where business_id = '$B'; update public.business_assistants set synced_hash = (public.zella_assistant_desired('$B') ->> 'hash') where business_id = '$B'" > /dev/null
v=$(srv "select public.zella_assistant_sync_sweep(100) ->> 'verify_due'"); [ "$v" = 1 ] && ok "the sweep makes a daily verify due" || bad "verify due $v"

# rollback (exact; rows kept: they belong to sql/zella_dedicated_receptionist.sql)
n=$(q "select count(*) from public.business_assistants")
q "create or replace function public.zella_assistant_backoff(p_attempts integer) returns interval language sql immutable as \$\$ select interval '1 second' \$\$" > /dev/null
if ! zown_now; then
v=$("${P[@]}" -d "$DB" -f "$RB" 2>&1); [[ "$v" == *VERSION_MISMATCH* ]] && [ "$(fp)" = "19|$TRG" ] && ok "rollback refuses a function changed since (drift), nothing changed" || bad "rb drift $v"
q "drop function public.zella_assistant_backoff(integer)" > /dev/null; "${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 || bad "reapply"
"${P[@]}" -d "$DB" -f "$RB" > /dev/null 2>&1 && "${P[@]}" -d "$DB" -f "$RB" > /dev/null 2>&1 && [ "$(fp)" = "0" ] && [ "$(q "select count(*) from public.business_assistants")" = "$n" ] \
  && ok "rollback twice: every queue function and trigger gone, every row kept" || bad "rollback $(fp)"
v=$("${P[@]}" -d "$DB" -f "$REPO/sql/rollback/zella_dedicated_receptionist_rollback.sql" 2>&1); [[ "$v" == *ROWS_EXIST* ]] && ok "the part 1 rollback still refuses while rows exist" || bad "part1 rb $v"
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && [ "$(fp)" = "19|$TRG" ] && ok "applies again after the rollback" || bad "final apply"
v=$("${P[@]}" -d "$DB" -f "$REPO/sql/rollback/zella_dedicated_receptionist_rollback.sql" 2>&1); [[ "$v" == *VERSION_MISMATCH* && "$v" == *zella_assistant_sync_queue* ]] && ok "part 1's rollback refuses while the queue is applied" || bad "order $v"
fi

echo; [ $fails = 0 ] && echo "ALL PASSED" || echo "$fails FAILED"
ZCLAIM_STATUS=$fails; exit $fails
