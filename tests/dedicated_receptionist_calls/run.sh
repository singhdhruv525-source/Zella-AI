#!/usr/bin/env bash
# sql/zella_dedicated_receptionist_calls.sql (D-276 spec §3.3, §5.1, §5.2, §8.2) on an ISOLATED copy of production's
# structure (never production; QA-1). Applies sql/zella_provider_deletions_assistant.sql,
# sql/zella_dedicated_receptionist.sql and sql/zella_assistant_sync_queue.sql first (built, not applied). Calls are SQL
# calls to zella_assistant_for_call as the server key; nothing is sent anywhere.
# Run-unique names, claimed for the whole run (tests/lib/name_claim.sh); ZPG_TEMPLATE=<existing template> skips the
# template build. Never a shared template such as zlive.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
ZSFX="$$_$RANDOM"; DB=${DB:-zdrc_$ZSFX}
. "$REPO/tests/lib/own_state.sh" zella_dedicated_receptionist_calls   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zdrc_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
zclaim_build ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; ZCLAIM_STATUS=1; exit 1; }
# production has files applied that the records still list as pending: the suite runs on what production really is
"$REPO/tests/lib/applied_unrecorded.sh" "$DB" > /dev/null || { echo "FAIL build: production's applied, unrecorded files"; ZCLAIM_STATUS=1; exit 1; }
for f in tests/tenant_isolation/suite/fixture.sql tests/dedicated_receptionist/fixtures.sql tests/assistant_sync_queue/fixtures.sql; do
  "${P[@]}" -d "$DB" -f "$REPO/$f" > /dev/null 2>&1 || { echo "FAIL setup $f"; ZCLAIM_STATUS=1; exit 1; }
done
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d "$DB" -c "$1" 2>&1; }
# as the server key, today; or tomorrow: production lists closures by the business's own date
# (zella_brain_closures(business, now()), sql/zella_closures_local_day.sql), so tomorrow is that function's clock moved
# one day on, and the live notice (it ends by the clock) gone, inside a transaction that is always rolled back
SVC="set local request.jwt.claims = '{\"role\":\"service_role\"}'; set local role service_role;"
srv() { if [ "${2:-}" = tomorrow ]; then
    "${P[@]}" -d "$DB" -c "begin; alter function public.zella_brain_closures(uuid, timestamptz) rename to zella_brain_closures_zdr_today;
      create function public.zella_brain_closures(p uuid, a timestamptz) returns jsonb language sql stable set search_path = public as \$f\$ select public.zella_brain_closures_zdr_today(p, a + interval '1 day') \$f\$;
      grant execute on function public.zella_brain_closures(uuid, timestamptz) to service_role;
      update public.live_notices set cleared_at = now() where business_id = '$A'; $SVC $1; rollback;" 2>&1
  else "${P[@]}" -d "$DB" -c "begin; $SVC $1; commit;" 2>&1; fi; }
as() { "${P[@]}" -d "$DB" -c "begin; set local request.jwt.claims = '{\"role\":\"authenticated\",\"sub\":\"$1\",\"aal\":\"aal2\"}'; set local role authenticated; $2; commit;" 2>&1; }
A=7e000000-0000-4000-8000-00000000000a; B=7e000000-0000-4000-8000-00000000000b; C=7e000000-0000-4000-8000-00000000000c
DAY1=today; DAY2=tomorrow
FILE="$REPO/sql/zella_dedicated_receptionist_calls.sql"; RB="$REPO/sql/rollback/zella_dedicated_receptionist_calls_rollback.sql"
call() { srv "select public.zella_assistant_for_call('+1555555011$1', 'zti-suite-vapi-$2', '$3')" "${4:-UTC}"; }
desired() { srv "select public.zella_assistant_desired('$1') ->> 'hash'" "${2:-UTC}"; }
built_md5() { srv "select md5((public.zella_assistant_config('$1') -> 'assistant')::text)" "${2:-UTC}"; }
FORCALL0=86d2f66d46f0626718765e594c87ff5c
fcmd5() { q "select md5(pg_get_functiondef('public.zella_assistant_for_call(text,text,text)'::regprocedure))"; }
dsmd5() { q "select md5(pg_get_functiondef('public.zella_assistant_desired(uuid)'::regprocedure))"; }
DESIRED0=$(dsmd5)

# a closure on DAY1's date only, and a live notice: both change by date and must stay out of the saved assistant
q "insert into public.business_closures (business_id, starts_on, ends_on, label) select '$A', d, d, 'Staff training' from (select (now() at time zone (select timezone from public.businesses where id = '$A'))::date d) x;
   insert into public.live_notices (business_id, kind, message, ends_at) values ('$A', 'closing_early', 'Closed early today for a staff event.', now() + interval '1 day')" > /dev/null
if ! zown_now; then
[ "$(fcmd5)" = "$FORCALL0" ] && ok "before: zella_assistant_for_call is production's version (86d2f66d)" || bad "before for_call $(fcmd5)"
fi
v=$(q "select md5(pg_get_functiondef('public.zella_brain_prompt(uuid)'::regprocedure)) || '|' || md5(pg_get_functiondef('public.zella_brain_context(uuid)'::regprocedure))")
[ "$v" = "dce2e8789e44650416f8101998b71f6c|dc1b2a0247fd05cffd11698fccd9ea9b" ] && ok "the base is production's (20 Dec 2026): its prompt (TODAY, then the notices, the payment rule last) and its closures by the business's own date" || bad "base prompt $v"
[ "$(built_md5 $A $DAY1)" != "$(built_md5 $A $DAY2)" ] && ok "precondition: today's per-call assistant differs from tomorrow's (the closure ends today; the notice ends tonight)" || bad "precondition"
if ! zown_now; then
[ "$(desired $A $DAY1)" != "$(desired $A $DAY2)" ] && ok "before (red): part 2's desired hash changes from today to tomorrow, so every saved assistant would update daily" || bad "red: the gap isn't shown"
fi
BEFORE_ANS=$(call a a before-1 $DAY1)
q "delete from public.assistant_deliveries" > /dev/null

if ! zown_now; then
for f in "$FILE" "$RB"; do
  v=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -d "$DB" -f "$f" 2>&1); [[ "$v" == *ISOLATION_REQUIRED* ]] || bad "isolation $f: $v"
done; ok "the file and its rollback refuse outside read committed"
grep -q "pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0))" "$FILE" && grep -q "pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0))" "$RB" \
  && grep -q "lock_timeout" "$FILE" && grep -q "lock_timeout" "$RB" && [ "$(cat "$FILE" "$RB" | grep -c "__MD5_")" = 0 ] && ok "schema change lock, lock wait limit, every md5 pin filled" || bad "locks or pins"
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && ok "applies" || { bad "applies: $("${P[@]}" -d "$DB" -f "$FILE" 2>&1 | grep -m2 ERROR)"; ZCLAIM_STATUS=1; exit 1; }
FORCALL1=$(fcmd5); DESIRED1=$(dsmd5)
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && [ "$(fcmd5)" = "$FORCALL1" ] && [ "$FORCALL1" != "$FORCALL0" ] && ok "applies again (the same versions)" || bad "second apply"
fi
[ "$(q "select string_agg(signature, ',' order by signature) from public.zella_function_archive where migration = 'zella_dedicated_receptionist_calls'")" = "public.zella_assistant_desired(uuid),public.zella_assistant_for_call(text,text,text)" ] \
  && ok "both replaced functions archived exactly once" || bad "archive"

# green: the desired hash leaves out what changes by date
[ "$(desired $A $DAY1)" = "$(desired $A $DAY2)" ] && ok "green: the same assistant today and tomorrow has the same desired hash" || bad "green $(desired $A $DAY1) $(desired $A $DAY2)"
h1=$(desired $A); q "update public.live_notices set cleared_at = now() where business_id = '$A'" > /dev/null
[ "$(desired $A)" = "$h1" ] && ok "a notice ending changes nothing saved (it travels per call)" || bad "notice changed hash"
q "update public.live_notices set cleared_at = null where business_id = '$A'" > /dev/null
q "update public.businesses set name = 'Business A renamed' where id = '$A'" > /dev/null
[ "$(desired $A)" != "$h1" ] && ok "a real settings change still changes it" || bad "rename"
q "update public.businesses set name = 'Business A' where id = '$A'" > /dev/null

# the parts (§5.2): placeholders where the per-call text was; rendering gives today's prompt exactly
pv() { srv "select $1 from (select public.zella_assistant_parts('$A') p) s" "${2:-UTC}"; }
[ "$(pv "p ->> 'ready_to_send'")" = true ] && ok "parts: ready to send" || bad "parts ready $(pv "p -> 'problems'")"
v=$(pv "concat_ws('|', p #>> '{variables,zella_closures}' like '%Staff training%', p #>> '{variables,zella_notices}' like '%Closed early today%')" $DAY1)
[ "$v" = "t|t" ] && ok "the variables carry the day's closures and notices" || bad "variables $v"
v=$(pv "p #>> '{variables,zella_closures}'" $DAY2); [ -z "$v" ] && ok "tomorrow the closure is gone from the variables" || bad "day2 closures $v"
v=$(pv "concat_ws('|', (select count(*) from regexp_matches(p #>> '{stable,model,messages,0,content}', '\{\{ zella_closures \}\}', 'g')), (select count(*) from regexp_matches(p #>> '{stable,model,messages,0,content}', '\{\{ zella_notices \}\}', 'g')), p #>> '{stable,model,messages,0,content}' like '%Staff training%', p #>> '{stable,model,messages,0,content}' like '%Closed early%')" $DAY1)
[ "$v" = "1|1|f|f" ] && ok "the stable prompt holds each placeholder once and neither the closure nor the notice" || bad "stable $v"
v=$(pv "concat_ws('|', (select count(*) from regexp_matches(p #>> '{stable,model,messages,0,content}', '\{\{ zella_today \}\}', 'g')), p #>> '{stable,model,messages,0,content}' like '%TODAY%- It is %', p #>> '{variables,zella_today}' like E'\nTODAY\n- It is %', position('{{ zella_today }}{{ zella_notices }}' in p #>> '{stable,model,messages,0,content}') > 0)" $DAY1)
[ "$v" = "1|f|t|t" ] && ok "the business's date and time (TODAY, 15 Dec 2026) travel per call: one placeholder, right before the notices, never in the saved prompt" || bad "today $v"
render="replace(replace(replace(replace(replace(p #>> '{stable,model,messages,0,content}', '{% raw %}', ''), '{% endraw %}', ''), '{{ zella_closures }}', p #>> '{variables,zella_closures}'), '{{ zella_today }}', p #>> '{variables,zella_today}'), '{{ zella_notices }}', p #>> '{variables,zella_notices}')"
for d in $DAY1 $DAY2; do
  v=$(srv "select $render = public.zella_assistant_config('$A') #>> '{assistant,model,messages,0,content}' from (select public.zella_assistant_parts('$A') p) s" $d)
  [ "$v" = t ] || bad "render $d $v"
done; ok "rendered with its variables, the saved prompt is exactly the per-call prompt, today and tomorrow"
v=$(srv "select (p -> 'stable') - 'model' = (public.zella_assistant_config('$A') -> 'assistant') - 'model' from (select public.zella_assistant_parts('$A') p) s"); [ "$v" = t ] && ok "everything but the prompt is today's assistant, unchanged" || bad "rest $v"
v=$(srv "select (p -> 'stable')::text ~* 'sk_live|eyJ[a-z0-9]{10,}|test-secret|Customer A|\+15555550101' from (select public.zella_assistant_parts('$A') p) s"); [ "$v" = f ] && ok "no secret-shaped string, no customer in the saved assistant" || bad "scan"
v=$(srv "select (p -> 'variables')::text like '%$B%' or (p -> 'stable')::text like '%Business B%' from (select public.zella_assistant_parts('$A') p) s"); [ "$v" = f ] && ok "nothing of B's in A's parts" || bad "cross"
# Liquid escaping (SEC-21): business text can never reach Vapi's reserved variables
q "update public.businesses set name = 'Acme {{ customer.number }} {% if x %} {% endraw %}' where id = '$A'" > /dev/null
v=$(pv "p #>> '{stable,model,messages,0,content}'")
o=$(echo "$v" | grep -o '{% raw %}' | wc -l); c=$(echo "$v" | grep -o '{% endraw %}' | wc -l)
[ "$o" = "$c" ] && [ "$o" -ge 1 ] && echo "$v" | python3 -c "
import re,sys; s=sys.stdin.read()
out=re.sub(r'\{% raw %\}.*?\{% endraw %\}', '', s, flags=re.S)   # what Liquid would read as code
assert re.findall(r'\{\{.*?\}\}|\{%.*?%\}', out) == ['{{ zella_closures }}', '{{ zella_today }}', '{{ zella_notices }}'], re.findall(r'\{\{.*?\}\}|\{%.*?%\}', out)
assert '{{ customer.number }}' in s" && ok "a business name with {{ customer.number }}, {% if %} and {% endraw %}: inert, inside raw blocks; only the three placeholders are live" || bad "escape $v"
v=$(pv "p #>> '{stable,firstMessage}'"); [[ "$v" != *"{{"* && "$v" != *"{%"* && "$v" == *customer.number* ]] && ok "the saved greeting has no Liquid sequence left (braces split), the words kept" || bad "greeting $v"
q "update public.businesses set name = 'Business A' where id = '$A'" > /dev/null

# saved versus built (§5.1, §8.2)
v=$(call a a after-1 $DAY1); [ "$v" = "$BEFORE_ANS" ] && [ "$(q "select delivery_mode from public.assistant_deliveries where provider_call_id = 'after-1'")" = built ] \
  && ok "switch off: exactly the same answer and config hash as before the file, recorded as built" || bad "switch off answer"
q "update public.platform_settings set value = '{\"mode\":\"pilot\",\"business_ids\":[\"$A\"]}' where key = 'dedicated_receptionist_scope'" > /dev/null
[ "$(srv "select public.zella_assistant_mark_wanted('$A') ->> 'ok'")" = true ] || bad "A wanted"
q "update public.platform_settings set value = '{\"mode\":\"pilot\",\"business_ids\":[]}' where key = 'dedicated_receptionist_scope'" > /dev/null
q "update public.platform_settings set value = 'true' where key = 'dedicated_receptionist_live';
   update public.business_assistants set lifecycle = 'active', sync = 'in_sync', vapi_assistant_id = '0a5e2c1e-1111-4222-8333-444455556666',
     synced_hash = (public.zella_assistant_desired('$A') ->> 'hash'), synced_generation = 1, desired_generation = 1 where business_id = '$A'" > /dev/null
v=$(call a a out-1); [[ "$v" == *'"assistant": {'* ]] && ok "switch on, A not in scope: built" || bad "oos $v"
q "update public.platform_settings set value = '{\"mode\":\"pilot\",\"business_ids\":[\"$A\"]}' where key = 'dedicated_receptionist_scope'" > /dev/null
v=$(call a a saved-1 $DAY1)
echo "$v" | python3 -c "
import json,sys; d=json.load(sys.stdin)
assert d['ok'] and d['outcome']=='served' and d['assistant_id']=='0a5e2c1e-1111-4222-8333-444455556666' and 'assistant' not in d, d
v=d['variables']; assert set(v)=={'zella_closures','zella_today','zella_notices'} and all(isinstance(x,str) for x in v.values()), v
assert v['zella_today'].startswith('\nTODAY\n- It is '), v
assert 'Staff training' in v['zella_closures'] and 'Closed early' in v['zella_notices']" && ok "in sync, switch on, in the pilot: A's saved id and A's day's variables, no assistant body" || bad "saved $v"
v=$(q "select concat_ws('|', outcome, delivery_mode, config_hash = (select synced_hash from public.business_assistants where business_id = '$A'), assistant_row = (select id from public.business_assistants where business_id = '$A')) from public.assistant_deliveries where provider_call_id = 'saved-1'")
[ "$v" = "served|saved|t|t" ] && ok "recorded: served, saved, the synced hash (what Vapi holds), the row" || bad "saved record $v"
v=$(call a a saved-2 $DAY2); [[ "$v" == *assistant_id* ]] && [[ "$v" != *"Staff training"* ]] && ok "tomorrow: still the saved id (no daily update), the closure gone from the variables" || bad "day 2 $v"
v=$(call b b b-1); [[ "$v" == *'"assistant": {'* && "$v" != *0a5e2c1e* ]] && ok "B (not in the pilot) gets its own built assistant, never A's id" || bad "B $v"
q "update public.businesses set name = 'Business A new name' where id = '$A'" > /dev/null
v=$(call a a changed-1); [[ "$v" == *'"assistant": {'* && "$v" != *assistant_id* ]] && [ "$(q "select sync from public.business_assistants where business_id = '$A'")" = pending ] \
  && ok "one setting changed: built from the current settings, and the row marked dirty at once" || bad "changed $v"
q "update public.businesses set name = 'Business A' where id = '$A'; update public.business_assistants set sync = 'in_sync' where business_id = '$A'" > /dev/null
for s in "sync = 'drifted'" "sync = 'pending'" "lifecycle = 'retired'"; do
  q "update public.business_assistants set $s where business_id = '$A'" > /dev/null
  v=$(call a a "st-$RANDOM"); [[ "$v" == *'"assistant": {'* ]] || bad "$s: $v"
  q "update public.business_assistants set lifecycle = 'active', sync = 'in_sync' where business_id = '$A'" > /dev/null
done; ok "drifted, pending or retired: built"
q "update public.platform_settings set value = 'false' where key = 'dedicated_receptionist_live'" > /dev/null
v=$(call a a off-1); [[ "$v" == *'"assistant": {'* ]] && ok "the switch off again (the kill switch): built on the next call" || bad "kill $v"
q "update public.platform_settings set value = 'true' where key = 'dedicated_receptionist_live'" > /dev/null
v=$(call a z unknown-1); [[ "$v" == *unknown_number* ]] && ok "an unknown number: unchanged" || bad "unknown $v"
q "update public.platform_settings set value = 'null' where key = 'vapi_server_url'" > /dev/null
v=$(call a a nr-1); [[ "$v" == *not_ready* && "$v" != *'"assistant_id"'* ]] && ok "settings that can't be sent: not_ready, as today, never the saved id" || bad "not ready $v"
q "update public.platform_settings set value = '\"https://zella.test/functions/v1/voice-rules\"' where key = 'vapi_server_url'" > /dev/null
q "update public.businesses set voice_max_concurrent_calls = 1 where id = '$A'; delete from public.assistant_deliveries" > /dev/null
call a a live-1 > /dev/null; v=$(call a a live-2); [[ "$v" == *over_call_limit* ]] && ok "a saved call counts toward calls at the same time" || bad "limit $v"
q "update public.businesses set voice_max_concurrent_calls = null where id = '$A'" > /dev/null
v=$(as "7e000000-0000-4000-8000-0000000000a1" "select public.zella_assistant_parts('$A')"); [[ "$v" == *"permission denied"* ]] && ok "the parts are server only" || bad "parts grant $v"

# rollback (exact)
q "update public.platform_settings set value = 'false' where key = 'dedicated_receptionist_live'" > /dev/null
if ! zown_now; then
"${P[@]}" -d "$DB" -f "$RB" > /dev/null 2>&1 && [ "$(fcmd5)" = "$FORCALL0" ] && [ "$(q "select count(*) from public.assistant_deliveries where delivery_mode is not null")" -ge 1 ] \
  && [ "$(q "select count(*) from pg_attribute where attrelid = 'public.assistant_deliveries'::regclass and attname in ('delivery_mode', 'assistant_row') and not attisdropped")" = 2 ] \
  && ok "rollback with calls recorded: the functions come back, the two columns and their evidence are kept (never dropped with data)" || bad "rb with data"
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && [ "$(fcmd5)" = "$FORCALL1" ] && ok "applies again over the kept columns" || bad "reapply over columns"
q "alter table public.assistant_deliveries disable trigger user; delete from public.assistant_deliveries; alter table public.assistant_deliveries enable trigger user" > /dev/null
q "create or replace function public.zella_assistant_parts(p_business_id uuid) returns jsonb language sql as \$\$ select '{}'::jsonb \$\$" > /dev/null
v=$("${P[@]}" -d "$DB" -f "$RB" 2>&1); [[ "$v" == *VERSION_MISMATCH* ]] && [ "$(fcmd5)" = "$FORCALL1" ] && ok "rollback refuses a function changed since (drift)" || bad "rb drift $v"
q "drop function public.zella_assistant_parts(uuid)" > /dev/null; "${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 || bad "reapply"
"${P[@]}" -d "$DB" -f "$RB" > /dev/null 2>&1 && "${P[@]}" -d "$DB" -f "$RB" > /dev/null 2>&1 && ok "rollback, then rollback again" || bad "rollback $("${P[@]}" -d "$DB" -f "$RB" 2>&1 | grep -m1 ERROR)"
[ "$(fcmd5)" = "$FORCALL0" ] && [ "$(dsmd5)" = "$DESIRED0" ] && [ "$(q "select count(*) from pg_proc where proname in ('zella_assistant_parts', 'zella_assistant_saved_answer')")" = 0 ] \
  && [ "$(q "select count(*) from pg_attribute where attrelid = 'public.assistant_deliveries'::regclass and attname in ('delivery_mode', 'assistant_row') and not attisdropped")" = 0 ] \
  && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_dedicated_receptionist_calls'")" = 0 ] && ok "rollback is exact: production's for_call (86d2f66d) and part 2's desired back, new functions and columns gone" || bad "after rb $(fcmd5) $(dsmd5)"
v=$("${P[@]}" -d "$DB" -f "$REPO/sql/rollback/zella_assistant_sync_queue_rollback.sql" 2>&1); [ -z "$(echo "$v" | grep ERROR)" ] && "${P[@]}" -d "$DB" -f "$REPO/sql/zella_assistant_sync_queue.sql" > /dev/null 2>&1 && ok "after it, part 2 rolls back and applies again" || bad "part2 rb $v"
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && [ "$(fcmd5)" = "$FORCALL1" ] && [ "$(dsmd5)" = "$DESIRED1" ] && ok "applies again after the rollback, the same versions" || bad "final apply"
v=$("${P[@]}" -d "$DB" -f "$REPO/sql/rollback/zella_assistant_sync_queue_rollback.sql" 2>&1); [[ "$v" == *VERSION_MISMATCH* ]] && ok "part 2's rollback refuses while this file is applied" || bad "order $v"


# NN-9 on production's prompt: the payment rule still comes after the notices
v=$(srv "select position('{{ zella_notices }}' in p #>> '{stable,model,messages,0,content}') < position('PAYMENT DETAILS' in p #>> '{stable,model,messages,0,content}') and position('PAYMENT DETAILS' in p #>> '{stable,model,messages,0,content}') > 0 from (select public.zella_assistant_parts('$A') p) s")
[ "$v" = t ] && ok "on production's prompt the payment rule stays after the notices (NN-9)" || bad "payment rule $v"
fi

echo; [ $fails = 0 ] && echo "ALL PASSED" || echo "$fails FAILED"
ZCLAIM_STATUS=$fails; exit $fails
