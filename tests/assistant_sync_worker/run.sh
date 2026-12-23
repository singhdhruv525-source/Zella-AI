#!/usr/bin/env bash
# sql/zella_assistant_sync_worker.sql (D-276 spec §3.5, §3.6, §3.7) on an ISOLATED copy of production's structure (never
# production; QA-1). Applies sql/zella_provider_deletions_assistant.sql, sql/zella_dedicated_receptionist.sql,
# sql/zella_assistant_sync_queue.sql and sql/zella_dedicated_receptionist_calls.sql first (built, not applied). The
# workers are played by SQL calls as the server key; nothing is sent anywhere.
# Run-unique names, claimed for the whole run (tests/lib/name_claim.sh); ZPG_TEMPLATE=<existing template> skips the
# template build (use a production-equal one: see tests/dedicated_receptionist_calls/run.sh). Never a shared template.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
ZSFX="$$_$RANDOM"; DB=${DB:-zdrw_$ZSFX}
. "$REPO/tests/lib/own_state.sh" zella_assistant_sync_worker   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zdrw_tpl_$ZSFX}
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
FILE="$REPO/sql/zella_assistant_sync_worker.sql"; RB="$REPO/sql/rollback/zella_assistant_sync_worker_rollback.sql"
CLAIM0=8fe09ee45fd8939d8d6dded136c55011
cmd5() { q "select md5(pg_get_functiondef('public.zella_assistant_sync_claim(integer)'::regprocedure))"; }
nfn() { q "select count(*) from pg_proc where proname in ('zella_assistant_queue_orphans', 'zella_provider_deletion_assistant_check')"; }
claim() { srv "select coalesce(jsonb_agg(e order by e ->> 'business_id'), '[]') from jsonb_array_elements(public.zella_assistant_sync_claim(20)) e"; }
env_of() { echo "$1" | python3 -c "import json,sys; d=[e for e in json.load(sys.stdin) if e['business_id']=='$2']; print(json.dumps(d[0]) if d else '')"; }
fld() { echo "$1" | python3 -c "import json,sys; d=json.loads(sys.stdin.read() or 'null'); v=d and d.get('$2'); print(v if not isinstance(v,(dict,list)) else json.dumps(v, sort_keys=True))"; }
cl1() { local c e; c=$(claim); for e in $(echo "$c" | python3 -c "import json,sys; [print(x['row_id']+','+x['claim_token']) for x in json.load(sys.stdin) if x['business_id']!='$1']"); do
  srv "select public.zella_assistant_sync_result('${e%,*}', '${e#*,}', 'network')" > /dev/null; done; env_of "$c" "$1"; }
due() { q "update public.business_assistants set next_attempt_at = now() - interval '1 second' where business_id = '$1'" > /dev/null; }
pilot() { q "update public.platform_settings set value = '{\"mode\":\"pilot\",\"business_ids\":[$1]}' where key = 'dedicated_receptionist_scope'" > /dev/null; }
switch() { q "update public.platform_settings set value = '$1' where key = 'dedicated_receptionist_live'" > /dev/null; }
# A to in sync, as the worker would: claim, go, ok with Vapi's id
in_sync() { local e r t; due "$1"; e=$(cl1 "$1"); r=$(fld "$e" row_id); t=$(fld "$e" claim_token)
  srv "select public.zella_assistant_sync_dispatch('$r', '$t')" > /dev/null
  srv "select public.zella_assistant_sync_result('$r', '$t', 'ok', '$2', now(), 'echo-$1', 200)" > /dev/null; }
verify_env() { q "update public.business_assistants set verify_due_at = now() - interval '1 second' where business_id = '$1'" > /dev/null; cl1 "$1"; }
release() { srv "select public.zella_assistant_sync_result('$(fld "$1" row_id)', '$(fld "$1" claim_token)', 'network')" > /dev/null; }

pilot "\"$A\",\"$B\""; switch true
srv "select public.zella_assistant_mark_wanted('$A'); select public.zella_assistant_mark_wanted('$B')" > /dev/null
in_sync "$A" "vapi-a-1"; in_sync "$B" "vapi-b-1"
[ "$(q "select string_agg(lifecycle || '/' || sync, ',' order by business_id) from public.business_assistants")" = "active/in_sync,active/in_sync" ] && ok "setup: A and B active and in sync" || bad "setup $(q "select string_agg(lifecycle || '/' || sync || '/' || coalesce(last_error_code,'-'), ',' order by business_id) from public.business_assistants")"

# red: part 2's verify envelope has no payload, and the two functions don't exist
if ! zown_now; then
[ "$(cmd5)" = "$CLAIM0" ] && [ "$(nfn)" = 0 ] && ok "before: part 2's claim (8fe09ee4), no orphan or check function" || bad "before $(cmd5) $(nfn)"
e=$(verify_env "$A"); [ "$(fld "$e" operation)" = verify ] && [ "$(fld "$e" payload)" = None ] && ok "before (red): a verify envelope carries no payload, so the echo hash can't be projected" || bad "red verify $e"
fi
if zown_now; then e=$(verify_env "$A"); fi
release "$e"

if ! zown_now; then
for f in "$FILE" "$RB"; do
  v=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -d "$DB" -f "$f" 2>&1); [[ "$v" == *ISOLATION_REQUIRED* ]] || bad "isolation $f: $v"
done; ok "the file and its rollback refuse outside read committed"
grep -q "pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0))" "$FILE" && grep -q "pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0))" "$RB" \
  && grep -q "lock_timeout" "$FILE" && grep -q "lock_timeout" "$RB" && [ "$(cat "$FILE" "$RB" | grep -c "__MD5_")" = 0 ] && ok "schema change lock, lock wait limit, every md5 pin filled" || bad "locks or pins"
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && ok "applies" || { bad "applies: $("${P[@]}" -d "$DB" -f "$FILE" 2>&1 | grep -m2 ERROR)"; ZCLAIM_STATUS=1; exit 1; }
CLAIM1=$(cmd5)
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && [ "$(cmd5)" = "$CLAIM1" ] && [ "$CLAIM1" != "$CLAIM0" ] && [ "$(nfn)" = 2 ] && ok "applies again (the same versions; two new functions)" || bad "second apply"
fi
[ "$(q "select string_agg(signature || ':' || definition_md5, ',') from public.zella_function_archive where migration = 'zella_assistant_sync_worker'")" = "public.zella_assistant_sync_claim(integer):$CLAIM0" ] && ok "part 2's claim archived exactly once" || bad "archive"
v=$(q "select length(a) - length(b) from (select pg_get_functiondef('public.zella_assistant_sync_claim(integer)'::regprocedure) a, (select definition from public.zella_function_archive where migration = 'zella_assistant_sync_worker') b) x")
[ "$v" = "$(python3 -c "print(len(\" when v_op = 'verify' then r.synced_payload end,   /* zella_assistant_sync_worker: the paths the echo hash reads */\") - len(' end,'))")" ] && ok "the claim differs from part 2's by that one change only" || bad "claim diff $v"

# green: verify carries exactly what Vapi was sent
e=$(verify_env "$A"); v=$(fld "$e" payload)
w=$(q "select synced_payload::text from public.business_assistants where business_id = '$A'" | python3 -c "import json,sys; print(json.dumps(json.load(sys.stdin), sort_keys=True))")
[ "$(fld "$e" operation)" = verify ] && [ "$v" = "$w" ] && [ "$(fld "$e" echo_hash)" = "echo-$A" ] && ok "green: a verify envelope carries the payload Vapi was sent (synced_payload) and the stored echo hash" || bad "verify payload"
[[ "$v" == *"$A"* && "$v" != *"$B"* ]] && ok "A's verify envelope holds A's payload, nothing of B's" || bad "verify cross"
release "$e"
q "update public.businesses set name = 'Business A v2' where id = '$A'" > /dev/null; srv "select public.zella_assistant_mark_dirty('$A', 'test')" > /dev/null; due "$A"
e=$(cl1 "$A"); [ "$(fld "$e" operation)" = update ] && [[ "$(fld "$e" payload)" == *"Business A v2"* ]] && ok "an update envelope is unchanged: the new payload" || bad "update env $(fld "$e" operation)"
release "$e"; q "update public.businesses set name = 'Business A' where id = '$A'" > /dev/null

# server only
for who in "$(u a1)" "$(u b1)" "$(u f1)" anon; do
  for f in "zella_assistant_queue_orphans('[]')" "zella_provider_deletion_assistant_check('$A', 1, '$A')"; do
    v=$(as "$who" "select public.$f"); [[ "$v" == *"permission denied"* ]] || bad "$who calls $f: $v"
  done
done; ok "both new functions are server only: A's and B's members, a Zella Voice owner and anonymous are refused"

# orphans (§3.6)
OLD=$(q "select to_char(now() - interval '2 hours', 'YYYY-MM-DD\"T\"HH24:MI:SS\"Z\"')"); NEW=$(q "select to_char(now() - interval '5 minutes', 'YYYY-MM-DD\"T\"HH24:MI:SS\"Z\"')")
ROWB=$(q "select id from public.business_assistants where business_id = '$B'"); KEYB=$(q "select create_key from public.business_assistants where business_id = '$B'")
it() { echo "{\"vapi_id\":\"$1\",\"business_id\":\"$2\",\"row_id\":\"${3:-}\",\"create_key\":\"${4:-}\",\"created_at\":\"${5:-$OLD}\"}"; }
orph() { srv "select public.zella_assistant_queue_orphans('[$1]')"; }
pdc() { q "select count(*) from public.provider_deletions where object_kind = 'assistant' and reason = 'orphan'"; }
switch false
v=$(orph "$(it vapi-orphan-1 $A)"); [[ "$v" == *'"reason": "switch_off"'* ]] && [ "$(pdc)" = 0 ] && ok "switch off: nothing is queued (the kill switch stops the sweep too)" || bad "switch off $v"
switch true
v=$(orph "$(it vapi-a-1 $A),$(it vapi-b-1 $B)"); [[ "$v" == *'"kept": 2'* ]] && [ "$(pdc)" = 0 ] && ok "an id A's or B's row holds is kept" || bad "held ids $v"
# B's create in flight: its row has no Vapi id yet and the create key matches -> kept (the reconcile adopts it)
v=$(q "update public.business_assistants set lifecycle = 'wanted', vapi_assistant_id = null, sync = 'unknown' where business_id = '$B'"); [ -z "$v" ] || bad "setup in flight $v"
v=$(orph "$(it vapi-b-lost $B $ROWB $KEYB)"); [[ "$v" == *'"kept": 1'* ]] && [ "$(pdc)" = 0 ] && ok "a create still being reconciled (its row and create key, no id yet) is kept" || bad "in flight $v"
v=$(orph "$(it vapi-b-dup $B $ROWB 00000000-0000-4000-8000-000000000001)"); [[ "$v" == *'"queued": 1'* ]] && ok "the same row with another create key (a duplicate of an earlier create) is queued" || bad "dup $v"
v=$(q "update public.business_assistants set lifecycle = 'active', vapi_assistant_id = 'vapi-b-1', sync = 'in_sync' where business_id = '$B'"); [ -z "$v" ] || bad "reset b $v"
v=$(orph "$(it vapi-new $A '' '' $NEW)"); [[ "$v" == *'"kept": 1'* ]] && ok "an assistant made in the last hour is kept (a create may still be in flight)" || bad "new $v"
v=$(orph "{\"vapi_id\":\"vapi-standby\",\"created_at\":\"$OLD\"},{\"vapi_id\":\"vapi-hand\",\"business_id\":\"not-a-uuid\",\"created_at\":\"$OLD\"},$(it '../x' $A)")
[[ "$v" == *'"unmarked": 3'* ]] && [[ "$v" == *'"queued": 0'* ]] && ok "no Zella Voice metadata (the standby, one made by hand) or a bad id: never touched" || bad "unmarked $v"
v=$(orph "$(it vapi-orphan-a $A),$(it vapi-orphan-gone 7e000000-0000-4000-8000-0000000000ee)")
[[ "$v" == *'"queued": 2'* ]] && ok "two real orphans are queued" || bad "orphans $v"
v=$(q "select string_agg(external_id || '/' || provider || '/' || object_kind || '/' || reason || '/' || status || '/' || coalesce(business_id::text, 'null'), ',' order by external_id) from public.provider_deletions where reason = 'orphan'")
[ "$v" = "vapi-b-dup/vapi/assistant/orphan/queued/$B,vapi-orphan-a/vapi/assistant/orphan/queued/$A,vapi-orphan-gone/vapi/assistant/orphan/queued/null" ] && ok "queued as assistant deletions, reason orphan, with the business when it still exists" || bad "rows $v"
v=$(orph "$(it vapi-orphan-a $A)"); [[ "$v" == *'"already": 1'* ]] && [ "$(pdc)" = 3 ] && ok "queued once: a second sweep finds it already queued" || bad "again $v"
[ "$(q "select count(*) || '/' || max(occurrences) from public.platform_alerts where kind = 'assistant_orphan' and status <> 'resolved'")" = "1/2" ] && ok "one alert a day (two runs that queued something count on it), no business named" || bad "alert $(q "select count(*), max(occurrences) from public.platform_alerts where kind = 'assistant_orphan'")"
v=$(srv "select public.zella_assistant_queue_orphans((select jsonb_agg(jsonb_build_object('vapi_id', 'x' || g)) from generate_series(1, 501) g))"); [[ "$v" == *BAD_INPUT* ]] && ok "more than 500 items a call: refused" || bad "501 $v"
v=$(srv "select public.zella_assistant_queue_orphans('{}')"); [[ "$v" == *BAD_INPUT* ]] && ok "not a list: refused" || bad "obj $v"

# the deletion check (§3.5)
mkdel() { q "insert into public.provider_deletions (provider, object_kind, external_id, business_id, reason, status, claim_seq) values ('vapi', '$1', '$2', $3, '$4', 'sending', 7) returning id"; }
chk() { srv "select public.zella_provider_deletion_assistant_check('$1', ${3:-7}, $2)"; }
D1=$(mkdel assistant vapi-del-a "'$A'" business_deletion)
[ "$(chk "$D1" "'$A'")" = ok ] && ok "the assistant's metadata names the row's business: ok" || bad "own $(chk "$D1" "'$A'")"
[ "$(chk "$D1" "'$A'" 8)" = not_sending ] && [ "$(chk 00000000-0000-4000-8000-000000000000 "'$A'")" = not_sending ] && ok "another claim, or no such row: not_sending" || bad "claim"
[ "$(chk "$D1" "'$B'")" = not_ours ] && ok "metadata names another business: not_ours" || bad "other"
[ "$(chk "$D1" "null")" = not_ours ] && [ "$(chk "$D1" "'not-a-uuid'")" = not_ours ] && ok "no metadata, or not a business id: not_ours" || bad "none"
[ "$(q "select severity || '/' || business_id from public.platform_alerts where kind = 'assistant_not_ours' and dedupe_key = '$D1'")" = "urgent/$A" ] && ok "not_ours raises one urgent alert for that row" || bad "alert not ours"
D2=$(mkdel assistant vapi-a-1 "'$A'" business_deletion)
[ "$(chk "$D2" "'$A'")" = not_ours ] && ok "an id A's active row still uses: never deleted, even with A's metadata" || bad "active id"
D3=$(mkdel call vapi-call-1 "'$A'" retention)
[ "$(chk "$D3" "'$A'")" = not_ours ] && ok "a call deletion is not an assistant: not_ours" || bad "call kind"
D4=$(mkdel assistant vapi-purged null orphan)
[ "$(chk "$D4" "'7e000000-0000-4000-8000-0000000000ee'")" = ok ] && ok "a purged business's row (business null): ok only when the metadata's business is gone" || bad "purged gone"
[ "$(chk "$D4" "'$B'")" = not_ours ] && ok "a row with no business whose metadata names a live business: not_ours" || bad "purged live"
q "update public.provider_deletions set status = 'queued' where id = '$D1'" > /dev/null
[ "$(chk "$D1" "'$A'")" = not_sending ] && ok "a row not being sent: not_sending" || bad "queued"
q "delete from public.provider_deletions where id in ('$D1', '$D2', '$D3', '$D4')" > /dev/null

# rollback
q "create or replace function public.zella_provider_deletion_assistant_check(p_id uuid, p_claim bigint, p_meta_business text) returns text language sql as \$x\$ select 'ok' \$x\$" > /dev/null
if ! zown_now; then
v=$("${P[@]}" -d "$DB" -f "$RB" 2>&1); [[ "$v" == *VERSION_MISMATCH* ]] && [ "$(cmd5)" = "$CLAIM1" ] && ok "rollback refuses a changed function (VERSION_MISMATCH); nothing rolled back" || bad "rb drift $v"
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1; v=$?; [ "$v" != 0 ] && ok "the file refuses it too (VERSION_MISMATCH)" || bad "file drift"
q "drop function public.zella_provider_deletion_assistant_check(uuid, bigint, text)" > /dev/null; "${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1
q "update public.zella_function_archive set definition = definition || ' ' where migration = 'zella_assistant_sync_worker'" > /dev/null
v=$("${P[@]}" -d "$DB" -f "$RB" 2>&1); [[ "$v" == *ROLLBACK_DRIFT* ]] && ok "rollback refuses an archive that isn't the original (ROLLBACK_DRIFT)" || bad "rb archive $v"
q "update public.zella_function_archive set definition = rtrim(definition, ' ') where migration = 'zella_assistant_sync_worker'" > /dev/null
v=$("${P[@]}" -d "$DB" -f "$REPO/sql/rollback/zella_assistant_sync_queue_rollback.sql" 2>&1); [[ "$v" == *VERSION_MISMATCH* || "$v" == *ROLLBACK* ]] && ok "part 2's rollback still refuses (the stack rolls back in reverse order)" || bad "part2 rb $v"
"${P[@]}" -d "$DB" -f "$RB" > /dev/null 2>&1 && [ "$(cmd5)" = "$CLAIM0" ] && [ "$(nfn)" = 0 ] && ok "rolls back: part 2's claim exactly, both functions gone" || bad "rollback $(cmd5) $(nfn)"
"${P[@]}" -d "$DB" -f "$RB" > /dev/null 2>&1 && [ "$(cmd5)" = "$CLAIM0" ] && ok "rolls back twice" || bad "rollback twice"
[ "$(pdc)" = 3 ] && ok "the queued orphan rows are kept (a rollback deletes no data)" || bad "rows kept"
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && [ "$(cmd5)" = "$CLAIM1" ] && [ "$(nfn)" = 2 ] && ok "applies again after the rollback" || bad "reapply"

# the worker itself against this queue, with the fake Vapi (spec §8.3): web/supabase/functions/assistant-sync/logic.ts
DENO=${DENO:-deno}
if out=$(cd "$REPO/web/supabase/functions/assistant-sync" && ZDB="$DB" NO_COLOR=1 "$DENO" test --no-lock --allow-run=psql --allow-env --allow-read "$HERE/e2e_test.ts" 2>&1); then
  ok "the worker against the real queue with the fake Vapi: $(echo "$out" | grep -oE '[0-9]+ passed' | tail -1) (spec §8.3)"
else bad "worker e2e: $(echo "$out" | grep -E "FAILED|=>|Error|error" | head -12)"; fi
fi

echo; [ $fails = 0 ] && echo "ALL PASSED" || echo "$fails FAILED"
ZCLAIM_STATUS=$fails; exit $fails
