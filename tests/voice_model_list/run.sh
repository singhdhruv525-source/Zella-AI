#!/usr/bin/env bash
# sql/zella_voice_model_list.sql on an ISOLATED copy of the production state (never production): the voice model list
# leaves zella_assistant_config's body and is read from the platform setting voice_llm_vapi_models (AI-19, REL-11).
# Checks: production's version before; the file refuses (and changes nothing) without the setting, or when the model in
# use is not on it; it applies twice; the new body holds no model id; a missing, empty or malformed list stops the
# assistant with a clear problem (fails closed); the rollback restores production's definition exactly and refuses a
# later change; the read only pre-apply check. No model name is written here: an accepted value is read from the
# function's own list at run time, as tests/model_defaults/run.sh does.
set -uo pipefail
export ZLIVE_BUSINESSES=1   # a business written as live gets its fallback number first, as a real one (tests/lib/live_businesses.sql)
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZVML_DB:-zvoice_model_list}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
"$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || exit 1
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d "$DB" -c "$1"; }
MIG="$REPO/sql/zella_voice_model_list.sql"; RB="$REPO/sql/rollback/zella_voice_model_list_rollback.sql"
LIVE=6d603e06934a166a52d2d3be94b254ea; MINE=2762d5fcc3bf27ede5652f1e71171d46
cfg() { q "select md5(pg_get_functiondef('public.zella_assistant_config(uuid)'::regprocedure))"; }
apply() { "${P[@]}" -d "$DB" -f "$1" 2>&1; }
set_setting() { q "insert into platform_settings (key, value) values ('$1', '$2'::jsonb) on conflict (key) do update set value = excluded.value" > /dev/null; }
B=5d000000-0000-0000-0000-00000000000a
q "insert into businesses (id, name, industry_id, timezone, is_active, onboarding_status)
   select '$B', 'Model List Salon', id, 'UTC', true, 'active' from industries where slug = 'beauty-salon'" > /dev/null
# only the voice model problems (the test business is not otherwise set up)
llm() { q "select coalesce(string_agg(x, ' | ' order by x), '') from jsonb_array_elements_text(public.zella_assistant_config('$B') -> 'problems') x where x like 'voice_llm%'"; }

[ "$(cfg)" = $LIVE ] && ok "zella_assistant_config is production's version" || bad "build differs from production: $(cfg)"
OK_MODEL=$(q "select (regexp_match(prosrc, 'v_vapi_models text\[\] := array\[''([^'']+)'''))[1] from pg_proc where oid = 'public.zella_assistant_config(uuid)'::regprocedure")
[ -n "$OK_MODEL" ] && ok "before: the model list is written in the function's body" || bad "before: no model list in the body"
set_setting voice_llm_model "\"$OK_MODEL\""
[ -z "$(llm)" ] && ok "before: a listed model has no problem" || bad "before: $(llm)"

# pre-apply check (read only): it reports what is missing, by name of setting only
pre() { "${P[@]}" -d "$DB" -c "begin transaction read only" -f "$HERE/pre_apply_check.sql" -c "rollback" | tr '\n' ' ' | sed 's/ $//'; }
[ "$(pre)" = "f|f|f|t|t" ] && ok "pre-apply check (read only): the list setting is missing" || bad "pre-apply check without the list: $(pre)"

out=$(apply "$MIG") && bad "applied without voice_llm_vapi_models" || {
  grep -q 'SETTING_MISSING' <<< "$out" && [ "$(cfg)" = $LIVE ] && ok "without the list setting the file refuses (SETTING_MISSING) and changes nothing" || bad "refusal: $(echo "$out" | grep -m1 ERROR) $(cfg)"; }
for v in '[]' '"not-a-list"' 'null' '["  "]' '["bad id!"]'; do
  set_setting voice_llm_vapi_models "$v"
  out=$(apply "$MIG") && bad "applied with list $v" || {
    grep -q 'SETTING_MISSING' <<< "$out" && [ "$(cfg)" = $LIVE ] && ok "a list setting of $v is refused and nothing changes" || bad "list $v: $(echo "$out" | grep -m1 ERROR)"; }
done
set_setting voice_llm_vapi_models '[42]'
[ "$(pre)" = "t|f|f|t|t" ] && ok "pre-apply check: a list with a number instead of a model id is not valid" || bad "pre-apply check, number in list: $(pre)"
set_setting voice_llm_vapi_models '["test-llm-model"]'
[ "$(pre)" = "t|t|f|t|t" ] && ok "pre-apply check: the model in use is not on the list" || bad "pre-apply check, model not listed: $(pre)"
out=$(apply "$MIG") && bad "applied with the model in use missing from the list" || {
  grep -q 'SETTING_MISMATCH' <<< "$out" && [ "$(cfg)" = $LIVE ] && ok "the model in use must be on the list (SETTING_MISMATCH), nothing changes" || bad "mismatch: $(echo "$out" | grep -m1 ERROR)"; }
q "update platform_settings set value = jsonb_build_array('$OK_MODEL', 'test-llm-model') where key = 'voice_llm_vapi_models'" > /dev/null
[ "$(pre)" = "t|t|t|t|t" ] && ok "pre-apply check: all true once the list holds the model in use" || bad "pre-apply check ready: $(pre)"
# the model in use must be set: missing, JSON null or blank refuses too (the assistant would not be ready)
q "delete from platform_settings where key = 'voice_llm_model'" > /dev/null
[ "$(pre)" = "t|t|f|f|t" ] && ok "pre-apply check: the model setting is missing" || bad "pre-apply check, no model: $(pre)"
for v in MISSING 'null' '""' '"   "'; do
  [ "$v" = MISSING ] || set_setting voice_llm_model "$v"
  out=$(apply "$MIG") && bad "applied with voice_llm_model $v" || {
    grep -q 'SETTING_MISSING: .*voice_llm_model' <<< "$out" && [ "$(cfg)" = $LIVE ] && ok "voice_llm_model $v: the file refuses (SETTING_MISSING) and changes nothing" || bad "model $v: $(echo "$out" | grep -m1 ERROR) $(cfg)"; }
done
set_setting voice_llm_model "\"$OK_MODEL\""
out=$("${P[@]}" -d "$DB" -c "set default_transaction_isolation = 'repeatable read'" -f "$MIG" 2>&1) && bad "applied at repeatable read" || {
  grep -q ISOLATION_REQUIRED <<< "$out" && [ "$(cfg)" = $LIVE ] && ok "refuses outside read committed" || bad "isolation: $(echo "$out" | grep -m1 ERROR)"; }

for i in 1 2; do out=$(apply "$MIG") || { bad "apply (run $i): $(echo "$out" | grep -m2 -E 'ERROR|CONTEXT' | tr '\n' ' ')"; break; }; done
[ "$(cfg)" = $MINE ] && ok "applies twice; zella_assistant_config is this file's version" || bad "after apply: $(cfg)"
[ "$(q "select position('$OK_MODEL' in pg_get_functiondef('public.zella_assistant_config(uuid)'::regprocedure)) = 0 and prosrc !~ 'v_vapi_models text\[\] := array' from pg_proc where oid = 'public.zella_assistant_config(uuid)'::regprocedure")" = t ] \
  && ok "the new body holds no model id and no written list" || bad "a model id is still in the body"
[ "$(q "select count(*) from zella_function_archive where migration = 'zella_voice_model_list' and definition_md5 = '$LIVE'")" = 1 ] && ok "production's definition is archived once" || bad "archive rows"
[ "$(q "select has_table_privilege('authenticated', 'zella_function_archive', 'select') or has_table_privilege('anon', 'zella_function_archive', 'select')")" = f ] \
  && ok "the archive is server only" || bad "the archive is readable by signed-in or anonymous users"

[ -z "$(llm)" ] && ok "the model in use is still accepted (no live change)" || bad "after apply: $(llm)"
set_setting voice_llm_model '"test-llm-model"'
[ -z "$(llm)" ] && ok "a model on the setting's list is accepted" || bad "listed: $(llm)"
set_setting voice_llm_model '"test-unlisted-model"'
[ "$(llm)" = "voice_llm_model test-unlisted-model is not in Vapi's Anthropic model list" ] && ok "a model not on the list: the same problem as before" || bad "unlisted: $(llm)"
q "delete from platform_settings where key = 'voice_llm_model'" > /dev/null
[ "$(llm)" = "voice_llm_model null is not in Vapi's Anthropic model list" ] && ok "no model: the same problem as before" || bad "no model: $(llm)"
set_setting voice_llm_model '"test-llm-model"'
for v in DELETE '[]' '"test-llm-model"' 'null' '["", "  "]' '["bad id!"]' '["test-llm-model", 42]' '["test-llm-model", null]' '["test-llm-model", ["x"]]'; do
  if [ "$v" = DELETE ]; then q "delete from platform_settings where key = 'voice_llm_vapi_models'" > /dev/null; else set_setting voice_llm_vapi_models "$v"; fi
  [ "$(llm)" = "voice_llm_vapi_models is not set or not valid (a JSON array of the model ids the voice provider offers)" ] \
    && [ "$(q "select public.zella_assistant_config('$B') ->> 'ready_to_send'")" = false ] \
    && ok "list setting $v: not ready, with the reason (fails closed)" || bad "list $v: $(llm)"
done
set_setting voice_llm_model '"42"'; set_setting voice_llm_vapi_models '[42]'
[ "$(llm)" = "voice_llm_vapi_models is not set or not valid (a JSON array of the model ids the voice provider offers)" ] && ok "a number on the list is not a model id: not ready (checked each time the list is read)" || bad "numeric list: $(llm)"
set_setting voice_llm_model '"test-llm-model"'
set_setting voice_llm_vapi_models "[\"$OK_MODEL\", \"test-llm-model\"]"

for i in 1 2; do out=$(apply "$RB") || { bad "rollback (run $i): $(echo "$out" | grep -m2 -E 'ERROR|CONTEXT' | tr '\n' ' ')"; break; }; done
[ "$(cfg)" = $LIVE ] && ok "the rollback (run twice) restores production's definition exactly" || bad "after rollback: $(cfg)"
out=$(apply "$MIG") && [ "$(cfg)" = $MINE ] && ok "applies again after the rollback" || bad "re-apply: $(echo "$out" | grep -m1 ERROR)"
q "create or replace function public.zella_assistant_config(p_business_id uuid) returns jsonb language sql stable security definer set search_path = public as \$\$ select '{}'::jsonb \$\$" > /dev/null
CHANGED=$(cfg)
out=$(apply "$RB") && bad "the rollback overwrote a function changed after the migration" || {
  grep -q VERSION_MISMATCH <<< "$out" && [ "$(cfg)" = "$CHANGED" ] && ok "the rollback refuses a function changed after the migration, and changes nothing" || bad "rollback: $(echo "$out" | grep -m1 ERROR)"; }
out=$(apply "$MIG") && bad "the file overwrote a function changed after it" || {
  grep -q VERSION_MISMATCH <<< "$out" && [ "$(cfg)" = "$CHANGED" ] && ok "the file refuses a version it was not written against" || bad "apply on changed: $(echo "$out" | grep -m1 ERROR)"; }

"${P[@]}" -d postgres -c "drop database if exists \"$DB\"" > /dev/null
[ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
