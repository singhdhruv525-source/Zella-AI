#!/usr/bin/env bash
# sql/zella_business_ai_model.sql (owner, 14 Dec 2026, D-295: each business's own AI model, chosen from the admin
# dashboard) on an ISOLATED copy of production's structure (never production; QA-1). Test data only (SEC-4): the model
# values are made up and nothing is called. Checks:
#   - before the file, there is no per business model (the gap);
#   - applies twice; nothing is chosen for any business by the file;
#   - only a Zella Voice owner (the owner or the partner) saves, with a reason; another admin reads only; a business's
#     own owner and anonymous callers can't read it; only models on the allowed list with a passing latest evaluation;
#     the same choice again is UNCHANGED; null goes back to the platform default; every save is audited;
#   - the next call's assistant uses the business's model; another business keeps the platform's; a model that later
#     fails its evaluation or leaves the list stops being used;
#   - the rollback refuses while a business has its own model, then restores zella_assistant_config exactly, twice;
#   - on top of sql/zella_recording_per_plan.sql (from this tree, else its branch), both changes hold and the rollback
#     gives back that file's version.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
ZSFX="$$_$RANDOM"; DB=${DB:-zbmod_$ZSFX}
. "$REPO/tests/lib/own_state.sh" zella_business_ai_model   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zbmod_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
zclaim_build ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; ZCLAIM_STATUS=1; exit 1; }
FILE="$REPO/sql/zella_business_ai_model.sql"; RB="$REPO/sql/rollback/zella_business_ai_model_rollback.sql"
WORK=$(mktemp -d); zclaim_on_exit() { rm -rf "$WORK"; }
REC="$REPO/sql/zella_recording_per_plan.sql"
[ -f "$REC" ] || { git -C "$REPO" show origin/claude/recording-per-plan:sql/zella_recording_per_plan.sql > "$WORK/rec.sql" 2> /dev/null && REC="$WORK/rec.sql" || REC=""; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "$1" 2>&1; }
chk() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (got '$2', want '$3')"; fi; }
# a signed in person with a two step sign in (aal2) evaluating an expression
as() { q "do \$\$ declare r text; begin perform set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  perform set_config('request.jwt.claim.sub', '$1', true); set local role authenticated; begin r := $2; exception when others then r := 'ERR:' || sqlerrm; end; reset role;
  raise warning 'R=%', r; end \$\$" 2>&1 | sed -n 's/.*R=//p' | head -1; }
cfg_md5() { q "select md5(pg_get_functiondef('public.zella_assistant_config(uuid)'::regprocedure))"; }
model_of() { q "select public.zella_assistant_config('$1') #>> '{assistant,model,model}'"; }

OWNER=e9200000-0000-4000-8000-000000000001; OPS=e9200000-0000-4000-8000-000000000002; MEMBER=e9200000-0000-4000-8000-000000000003
BIZ=e9200000-0000-4000-8000-0000000000b1; BIZ2=e9200000-0000-4000-8000-0000000000b2
q "insert into auth.users (id, email, invited_at) values ('$OWNER', 'owner@model.test', now()), ('$OPS', 'ops@model.test', now()), ('$MEMBER', 'member@model.test', now());
   insert into public.platform_admins (user_id, role) values ('$OWNER', 'zella_owner'), ('$OPS', 'platform_operations') on conflict do nothing;
   insert into public.platform_role_permissions (role, permission) values ('platform_operations', 'businesses.view'), ('platform_operations', 'businesses.manage'), ('platform_operations', 'ai.configure') on conflict do nothing;
   insert into public.businesses (id, name, industry_id, onboarding_status, timezone) values
     ('$BIZ', 'Model Test Salon', (select id from public.industries where slug = 'beauty-salon'), 'active', 'America/Chicago'),
     ('$BIZ2', 'Other Test Salon', (select id from public.industries where slug = 'beauty-salon'), 'active', 'America/Chicago');
   insert into public.business_members (business_id, user_id, role, status) values ('$BIZ', '$MEMBER', 'owner', 'active');
   insert into public.platform_settings (key, value) values ('voice_llm_model', '\"model-default\"') on conflict (key) do update set value = excluded.value;
   insert into public.ai_model_choices (setting_key, value, reason, added_by) values
     ('voice_llm_model', 'model-default', 'Test list', '$OWNER'), ('voice_llm_model', 'model-a', 'Test list', '$OWNER'),
     ('voice_llm_model', 'model-b', 'Test list', '$OWNER'), ('voice_llm_model', 'model-c', 'Test list', '$OWNER');" > /dev/null || { echo "FAIL fixtures"; ZCLAIM_STATUS=1; exit 1; }
for e in "model-default:true" "model-a:true" "model-b:false"; do IFS=: read -r v p <<< "$e"
  q "select public.zella_ai_model_eval_record('voice_llm_model', '$v', $p, 10, case when $p then 0 else 2 end, 'test run')" > /dev/null || bad "eval $v"; done
# as Supabase does: new tables in public get every privilege for its roles unless a file takes them away
q "alter default privileges in schema public grant all on tables to anon, authenticated, service_role" > /dev/null
base_cfg=$(cfg_md5)

zown_now || chk "before: no per business model (the gap)" "$(q "select to_regprocedure('public.zella_business_model_save(uuid,text,text)') is null")" t
if ! zown_now; then
out=$("${P[@]}" -d "$DB" -f "$FILE" 2>&1) && ok "the file applies" || { bad "apply: $(echo "$out" | grep -m1 ERROR)"; ZCLAIM_STATUS=1; exit 1; }
c1=$(cfg_md5); out=$("${P[@]}" -d "$DB" -f "$FILE" 2>&1) && [ "$(cfg_md5)" = "$c1" ] && ok "the file applies again, changing nothing" || bad "second apply: $(echo "$out" | grep -m1 ERROR)"
fi
chk "nothing is chosen by the file" "$(q "select count(*) from public.business_ai_models")" 0
chk "every business keeps the platform model" "$(model_of "$BIZ")" model-default

save() { as "$1" "public.zella_business_model_save('$BIZ', $2, $3)::text"; }
v=$(save "$OPS" "'model-a'" "'Faster replies'"); [[ "$v" == *OWNER_REQUIRED* ]] && ok "another admin can't choose a model" || bad "ops save $v"
v=$(save "$MEMBER" "'model-a'" "'Faster replies'"); [[ "$v" == *NOT_ALLOWED* ]] && ok "the business's own owner can't choose a model" || bad "member save $v"
v=$(save "$OWNER" "'model-a'" "''"); [[ "$v" == *REASON_REQUIRED* ]] && ok "a reason is needed" || bad "no reason $v"
v=$(save "$OWNER" "'model-z'" "'Not on the list'"); [[ "$v" == *NOT_IN_ALLOWED_LIST* ]] && ok "a model not on the allowed list is refused" || bad "unlisted $v"
v=$(save "$OWNER" "'model-b'" "'Failed its tests'"); [[ "$v" == *NEEDS_PASSING_EVAL* ]] && ok "a model whose latest evaluation failed is refused" || bad "failed eval $v"
v=$(save "$OWNER" "'model-c'" "'Never tested'"); [[ "$v" == *NEEDS_PASSING_EVAL* ]] && ok "a model never evaluated is refused" || bad "no eval $v"
v=$(save "$OWNER" "'model-a'" "'Faster replies for a busy salon'"); [[ "$v" == *'"chosen": "model-a"'* && "$v" == *'"effective": "model-a"'* ]] && ok "the owner chooses a listed model that passed" || bad "save $v"
chk "the next call uses it" "$(model_of "$BIZ")" model-a
chk "another business keeps the platform model" "$(model_of "$BIZ2")" model-default
v=$(save "$OWNER" "'model-a'" "'Again'"); [[ "$v" == *UNCHANGED* ]] && ok "the same choice again is UNCHANGED" || bad "unchanged $v"
chk "the save is audited, with the reason" "$(q "select count(*) from public.audit_logs where action = 'business.ai_model_set' and business_id = '$BIZ' and new_data ->> 'model' = 'model-a' and new_data ->> 'reason' = 'Faster replies for a busy salon'")" 1

g() { as "$1" "public.zella_business_model_get('$BIZ')::text"; }
v=$(g "$OPS"); [[ "$v" == *'"chosen": "model-a"'* && "$v" == *'"can_edit": false'* && "$v" == *'"chosen_in_use": true'* && "$v" == *'"default": "model-default"'* ]] && ok "another admin reads it, without editing" || bad "ops get $v"
v=$(g "$OWNER"); [[ "$v" == *'"provider": "anthropic"'* && "$v" == *'"can_edit": true'* && "$v" == *'"eval_state": "failed"'* && "$v" == *'"eval_state": "none"'* ]] && ok "the owner reads it with every model's latest evaluation" || bad "owner get $v"
v=$(g "$MEMBER"); [[ "$v" == *NOT_ALLOWED* ]] && ok "the business's own owner can't read it" || bad "member get $v"
v=$("${P[@]}" -d "$DB" -c "set role anon" -c "select public.zella_business_model_get('$BIZ')" 2>&1 | tail -1); [[ "$v" == *"permission denied"* ]] && ok "anonymous can't call it" || bad "anon $v"
v=$("${P[@]}" -d "$DB" -c "set role authenticated" -c "select public.zella_business_model_effective('$BIZ')" 2>&1 | tail -1); [[ "$v" == *"permission denied"* ]] && ok "signed in people can't call the server only part" || bad "effective $v"
v=$("${P[@]}" -d "$DB" -c "set role service_role" -c "insert into public.business_ai_models (business_id, model, reason) values ('$BIZ2', 'model-a', 'Skipping the owner check')" 2>&1 | tail -1); [[ "$v" == *"permission denied"* ]] && ok "the server key can't write a choice directly (only through the owner checked save)" || bad "service_role write $v"
v=$("${P[@]}" -d "$DB" -c "set role authenticated" -c "select * from public.business_ai_models" 2>&1 | tail -1); [[ "$v" == *"permission denied"* ]] && ok "the table is not readable directly" || bad "table $v"

q "select public.zella_ai_model_eval_record('voice_llm_model', 'model-a', false, 10, 3, 'later run')" > /dev/null
chk "a model that fails a later evaluation stops being used at the next call" "$(model_of "$BIZ")" model-default
v=$(g "$OPS"); [[ "$v" == *'"chosen": "model-a"'* && "$v" == *'"chosen_in_use": false'* ]] && ok "and the page says the choice is not in use" || bad "not in use $v"
q "select public.zella_ai_model_eval_record('voice_llm_model', 'model-a', true, 10, 0, 'fixed')" > /dev/null
chk "passing again: used again" "$(model_of "$BIZ")" model-a
q "delete from public.ai_model_choices where setting_key = 'voice_llm_model' and value = 'model-a'" > /dev/null
chk "taken off the allowed list: the platform model again" "$(model_of "$BIZ")" model-default
q "insert into public.ai_model_choices (setting_key, value, reason, added_by) values ('voice_llm_model', 'model-a', 'Back', '$OWNER')" > /dev/null

# a save that commits while the rollback runs (after any count, before the drop) must never be dropped with the table
q "delete from public.business_ai_models" > /dev/null
( "${P[@]}" -d "$DB" -c "begin" -c "insert into public.business_ai_models (business_id, model, reason) values ('$BIZ2', 'model-a', 'In flight')" -c "select pg_sleep(2.5)" -c "commit" > /dev/null 2>&1 ) &
inflight=$!; sleep 1
if ! zown_now; then
out=$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1)
wait "$inflight"
[[ "$out" == *ROLLBACK_HAS_CHOICES* ]] && [ "$(q "select count(*) from public.business_ai_models where business_id = '$BIZ2'")" = 1 ] \
  && ok "a save committed while the rollback waits is seen, not dropped (ROLLBACK_HAS_CHOICES)" || bad "in flight: $out / table: $(q "select to_regclass('public.business_ai_models')")"
q "delete from public.business_ai_models where business_id = '$BIZ2'" > /dev/null
fi
q "insert into public.business_ai_models (business_id, model, reason, set_by) select '$BIZ', 'model-a', 'Faster replies for a busy salon', '$OWNER' where not exists (select 1 from public.business_ai_models where business_id = '$BIZ')" > /dev/null
if ! zown_now; then
out=$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1); [[ "$out" == *ROLLBACK_HAS_CHOICES* ]] && ok "the rollback refuses while a business has its own model" || bad "rollback with choices: $out"
fi
v=$(save "$OWNER" "null" "'Back to the platform model'"); [[ "$v" == *'"chosen": null'* && "$v" == *'"effective": "model-default"'* ]] && ok "null goes back to the platform default" || bad "clear $v"
chk "and it is audited" "$(q "select count(*) from public.audit_logs where action = 'business.ai_model_set' and business_id = '$BIZ'")" 2
# CodeAnt on #834: at repeatable read the count could use a snapshot from before the lock wait, so the rollback refuses
# anything but read committed, before it takes any lock, and undoes nothing
if ! zown_now; then
out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1)
[[ "$out" == *ISOLATION_REQUIRED* ]] && ok "the rollback refuses repeatable read" || bad "rollback at repeatable read: ${out:0:160}"
chk "nothing undone at repeatable read" "$(q "select to_regclass('public.business_ai_models') is not null")" t
# an archived definition changed since: refused, never executed (CodeAnt 4921390861)
. "$REPO/tests/lib/rollback_archive_missing.sh"
# the archive gone (CodeAnt 4921747012): refused while anything of the file is left, whatever the config's text says
rollback_archive_missing_checks "$RB" zella_business_ai_model 'public.zella_assistant_config(uuid)'
q "create table public._zbam_keep as select * from public.zella_function_archive where migration = 'zella_business_ai_model';
   delete from public.zella_function_archive where migration = 'zella_business_ai_model';
   do \$\$ begin execute replace(pg_get_functiondef('public.zella_assistant_config(uuid)'::regprocedure), 'zella_business_model_effective', 'zella_bmodel_eff_edited'); end \$\$" > /dev/null
out=$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1)
# a config edited since is a third version: refused as a change made since (ROLLBACK_DRIFT, CodeAnt 4922103340's rule)
[[ "$out" == *ROLLBACK_DRIFT* ]] && ok "no archive and a config edited since: refused (ROLLBACK_DRIFT)" || bad "no archive, edited config: $(echo "$out" | grep -m1 -E 'ERROR|ROLLBACK_')"
chk "the model table and functions are kept" "$(q "select (to_regclass('public.business_ai_models') is not null)::text || (to_regprocedure('public.zella_business_model_effective(uuid)') is not null)::text")" truetrue
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_assistant_config(uuid)'::regprocedure), 'zella_bmodel_eff_edited', 'zella_business_model_effective'); end \$\$;
   insert into public.zella_function_archive select * from public._zbam_keep; drop table public._zbam_keep" > /dev/null || bad "the test could not put the config back"
rollback_archive_changed_check "$RB" zella_business_ai_model 'public.zella_assistant_config(uuid)'
rollback_drift_without_archive_check "$RB" zella_business_ai_model 'public.zella_assistant_config(uuid)'
# the archived function gone since the file (here renamed away, so its grants come back with it): drift, never recreated
q "alter function public.zella_assistant_config(uuid) rename to zella_assistant_config_hidden_by_test" > /dev/null
out=$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1)
[[ "$out" == *ROLLBACK_DRIFT* ]] && ok "the rollback stops on an archived function dropped since (ROLLBACK_DRIFT)" || bad "dropped function: $(echo "$out" | grep -m1 -E 'ERROR|ROLLBACK_')"
chk "the dropped function is not recreated" "$(q "select to_regprocedure('public.zella_assistant_config(uuid)') is null")" t
q "alter function public.zella_assistant_config_hidden_by_test(uuid) rename to zella_assistant_config" > /dev/null || bad "the test could not put zella_assistant_config back"
"$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q > /dev/null 2>&1 && "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q > /dev/null 2>&1 \
  && ok "rolls back twice" || bad "rollback $("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1 | tail -1)"
chk "zella_assistant_config is exactly as before" "$(cfg_md5)" "$base_cfg"
chk "the table and functions are gone" "$(q "select (to_regclass('public.business_ai_models') is null)::text || (to_regprocedure('public.zella_business_model_save(uuid,text,text)') is null)::text")" truetrue

# on top of the recording file (both change zella_assistant_config)
if [ -n "$REC" ]; then
  "${P[@]}" -d "$DB" -f "$REC" > /dev/null 2>&1 || bad "the recording file applies"
  rec_cfg=$(cfg_md5)
  out=$("${P[@]}" -d "$DB" -f "$FILE" 2>&1) && ok "applies on top of the recording file" || bad "apply on recording: $(echo "$out" | grep -m1 ERROR)"
  d=$(q "select pg_get_functiondef('public.zella_assistant_config(uuid)'::regprocedure)")
  [[ "$d" == *zella_business_model_effective* && "$d" == *transcriptPlan* ]] && ok "both changes hold" || bad "both changes"
  "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q > /dev/null 2>&1 && chk "the rollback gives back the recording file's version" "$(cfg_md5)" "$rec_cfg" || bad "rollback on recording"
else
  bad "the recording file is not available to test against"
fi
fi

echo; [ $fails = 0 ] && echo "ALL PASSED" || echo "$fails FAILED"
ZCLAIM_STATUS=$fails; exit $fails
