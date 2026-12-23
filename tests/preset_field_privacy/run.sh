#!/usr/bin/env bash
# sql/zella_preset_field_privacy.sql on an isolated copy of production's schema (never production): test.sql fails
# without the file and passes with it (applied twice); two saves at once can't drop a flag (the second waits for the
# first, then sees its flag and is refused); the rollback (twice) restores production's structure exactly; both files
# refuse a changed function (VERSION_MISMATCH) and change nothing; the file applies again after the rollback; both take
# the schema change lock and run only at read committed.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
. "$REPO/tests/lib/own_state.sh" zella_preset_field_privacy   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=zpr_preset_privacy_$$
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} > /dev/null
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
F="$REPO/sql/zella_preset_field_privacy.sql"; RB="$REPO/sql/rollback/zella_preset_field_privacy_rollback.sql"
N=0; pass() { N=$((N + 1)); echo "PASS $*"; }
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2> /dev/null; }
apply() { "${P[@]}" -f "$F" 2> /dev/null; }
fp() { "${P[@]}" -f "$REPO/sql/live/fingerprint.sql" | md5sum | cut -c1-32; }
objs() {
  "${P[@]}" -c "select coalesce(string_agg(md5(pg_get_functiondef(oid)) || ':' || coalesce(proacl::text, ''), ',' order by proname), 'none') from pg_proc where proname in ('zella_preset_field_privacy_trg', 'zella_industry_preset_copy')"
  "${P[@]}" -c "select coalesce(string_agg(pg_get_triggerdef(oid), ','), 'none') from pg_trigger where tgname = 'zella_preset_field_privacy'"
}
FN="'public.zella_preset_field_privacy_trg()'::regprocedure"
CF="'public.zella_industry_preset_copy(text,text[],jsonb,timestamptz)'::regprocedure"

if ! zown_now; then
if "${P[@]}" -f "$HERE/test.sql" > /dev/null 2>&1; then echo "FAIL the test passed without the migration"; exit 1; fi
pass "the test fails without the migration (a save makes a private preset field ordinary)"
before=$(fp); before_objs=$(objs)
apply; after_objs=$(objs); apply
[ "$(objs)" = "$after_objs" ] && [ "$after_objs" != "$before_objs" ] || { echo "FAIL the first apply changed nothing or a second apply changed something"; exit 1; }
pass "applies twice; the second run changes nothing"
fi
out=$("${P[@]}" -f "$HERE/test.sql" 2>&1) || true; grep -q '^PASS ' <<< "$out" || { echo "FAIL test.sql: $(grep -m1 -E 'ERROR|FAILED' <<< "$out")"; exit 1; }
grep -o 'PASS .*' <<< "$out"; N=$((N + 1))

# two saves at once: A marks "notes" private and holds its transaction; B, from a copy read before A, saves "notes" as
# ordinary. B waits for A's row lock, then its trigger sees A's committed flag and refuses.
"${P[@]}" -c "insert into public.industry_crm_presets (key, match, config) values ('zpfp_race', '{zpfprace}',
  '{\"types\": [{\"key\": \"properties\", \"fields\": [{\"key\": \"notes\", \"type\": \"text\"}]}]}')"
"${P[@]}" -c "begin; update public.industry_crm_presets set config = '{\"types\": [{\"key\": \"properties\", \"fields\": [{\"key\": \"notes\", \"type\": \"text\", \"sensitive\": true}]}]}', updated_at = now() where key = 'zpfp_race'; select pg_sleep(3); commit;" > /dev/null & a=$!
sleep 1
out=$("${P[@]}" -c "update public.industry_crm_presets set config = '{\"types\": [{\"key\": \"properties\", \"fields\": [{\"key\": \"notes\", \"label\": \"Notes\", \"type\": \"text\"}]}]}', updated_at = now() where key = 'zpfp_race'" 2>&1) && { echo "FAIL the stale save went through"; exit 1; }
wait $a
[[ "$out" == *PRIVATE_FIELD_STAYS_PRIVATE* ]] || { echo "FAIL expected PRIVATE_FIELD_STAYS_PRIVATE, got: $out"; exit 1; }
[ "$("${P[@]}" -c "select config #> '{types,0,fields,0,sensitive}' from public.industry_crm_presets where key = 'zpfp_race'")" = "true" ] || { echo "FAIL the flag was lost"; exit 1; }
"${P[@]}" -c "delete from public.industry_crm_presets where key = 'zpfp_race'"
pass "two saves at once: the stale one waits, then is refused (PRIVATE_FIELD_STAYS_PRIVATE), and the flag stays"

# a new preset at the same time as a save of the general set: A marks "notes" private in 'other' and holds its
# transaction; B inserts a new preset copied from 'other' before A, with "notes" ordinary. B waits for A's row lock on
# 'other', then reads A's committed flag and is refused (CodeAnt, PR #264).
saved_other=$("${P[@]}" -c "select coalesce((select config::text from public.industry_crm_presets where key = 'other'), '')")
"${P[@]}" -c "insert into public.industry_crm_presets (key, match, config) values ('other', '{}', '{\"types\": []}') on conflict (key) do nothing"
"${P[@]}" -c "update public.industry_crm_presets set config = '{\"types\": [{\"key\": \"jobs\", \"fields\": [{\"key\": \"notes\", \"type\": \"text\"}]}]}' where key = 'other'"
"${P[@]}" -c "begin; update public.industry_crm_presets set config = '{\"types\": [{\"key\": \"jobs\", \"fields\": [{\"key\": \"notes\", \"type\": \"text\", \"sensitive\": true}]}]}' where key = 'other'; select pg_sleep(3); commit;" > /dev/null & a=$!
sleep 1
out=$("${P[@]}" -c "insert into public.industry_crm_presets (key, match, config) values ('zpfp_race2', '{zpfprace2}',
  '{\"types\": [{\"key\": \"jobs\", \"fields\": [{\"key\": \"notes\", \"type\": \"text\"}]}]}')" 2>&1) && { wait $a; echo "FAIL a new preset copied before a flag was set went through"; exit 1; }
wait $a
[[ "$out" == *PRIVATE_FIELD_STAYS_PRIVATE* ]] || { echo "FAIL expected PRIVATE_FIELD_STAYS_PRIVATE, got: $out"; exit 1; }
if [ -n "$saved_other" ]; then "${P[@]}" -c "update public.industry_crm_presets set config = \$z\$$saved_other\$z\$::jsonb where key = 'other'"
else "${P[@]}" -c "delete from public.industry_crm_presets where key = 'other'"; fi
pass "a new preset at the same time as a save of the general set waits, then is refused (PRIVATE_FIELD_STAYS_PRIVATE)"

# a first copy made from the general set as the editor loaded it, while a save of the general set holds its row: the
# copy waits for that save, then sees the newer version and writes nothing (GENERAL_CHANGED; CodeAnt, PR #264)
"${P[@]}" -c "insert into public.industry_crm_presets (key, match, config) values ('other', '{}', '{\"types\": []}') on conflict (key) do nothing"
loaded=$("${P[@]}" -c "select updated_at from public.industry_crm_presets where key = 'other'")
"${P[@]}" -c "begin; update public.industry_crm_presets set config = config || '{\"note\": \"relabelled\"}', updated_at = clock_timestamp() where key = 'other'; select pg_sleep(3); commit;" > /dev/null & a=$!
sleep 1
out=$("${P[@]}" -c "select public.zella_industry_preset_copy('zpfp_race3', '{zpfprace3}', '{\"types\": []}', '$loaded')" 2>&1)
wait $a
[ "$out" = "GENERAL_CHANGED" ] || { echo "FAIL a copy of the general set as it was before a save in progress: $out"; exit 1; }
[ "$("${P[@]}" -c "select count(*) from public.industry_crm_presets where key = 'zpfp_race3'")" = 0 ] || { echo "FAIL a stale copy was written"; exit 1; }
if [ -n "$saved_other" ]; then "${P[@]}" -c "update public.industry_crm_presets set config = \$z\$$saved_other\$z\$::jsonb where key = 'other'"
else "${P[@]}" -c "delete from public.industry_crm_presets where key = 'other'"; fi
pass "a first copy at the same time as a save of the general set waits, then writes nothing (GENERAL_CHANGED)"

[ "$("${P[@]}" -c "select has_function_privilege('authenticated', $FN, 'execute') or has_function_privilege('anon', $FN, 'execute')
     or has_function_privilege('authenticated', $CF, 'execute') or has_function_privilege('anon', $CF, 'execute')
     or not has_function_privilege('service_role', $CF, 'execute')")" = f ] \
  || { echo "FAIL a signed-in user or visitor can call the trigger function or the copy, or the server can't copy"; exit 1; }
pass "the trigger function and the copy are not callable by signed-in users or visitors; the server copies"
if ! zown_now; then
rollback > /dev/null; rollback > /dev/null
[ "$(objs)" = "$before_objs" ] && [ "$(fp)" = "$before" ] || { echo "FAIL the rollback did not restore production's structure exactly"; exit 1; }
pass "rollback twice restores production's structure exactly"
apply; def=$("${P[@]}" -c "select pg_get_functiondef($FN)")
"${P[@]}" -c "do \$\$ begin execute regexp_replace(pg_get_functiondef($FN), 'begin', 'begin perform 1;'); end \$\$" > /dev/null
if out=$("${P[@]}" -f "$F" 2>&1); then echo "FAIL the migration ran over a changed function"; exit 1; fi
[[ "$out" == *VERSION_MISMATCH* ]] || { echo "FAIL expected VERSION_MISMATCH, got: $out"; exit 1; }
if out=$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1); then echo "FAIL the rollback ran over a changed function"; exit 1; fi
[[ "$out" == *VERSION_MISMATCH* ]] || { echo "FAIL expected VERSION_MISMATCH, got: $out"; exit 1; }
printf '%s;\n' "$def" | "${P[@]}" -f - > /dev/null
[ "$(objs)" = "$after_objs" ] || { echo "FAIL a refused run changed something"; exit 1; }
def=$("${P[@]}" -c "select pg_get_functiondef($CF)")
"${P[@]}" -c "do \$\$ begin execute regexp_replace(pg_get_functiondef($CF), 'begin', 'begin perform 1;'); end \$\$" > /dev/null
if out=$("${P[@]}" -f "$F" 2>&1); then echo "FAIL the migration ran over a changed copy function"; exit 1; fi
[[ "$out" == *VERSION_MISMATCH* ]] || { echo "FAIL expected VERSION_MISMATCH for the copy, got: $out"; exit 1; }
if out=$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1); then echo "FAIL the rollback ran over a changed copy function"; exit 1; fi
[[ "$out" == *VERSION_MISMATCH* ]] || { echo "FAIL expected VERSION_MISMATCH for the copy, got: $out"; exit 1; }
printf '%s;\n' "$def" | "${P[@]}" -f - > /dev/null
[ "$(objs)" = "$after_objs" ] || { echo "FAIL a refused run changed something (copy)"; exit 1; }
pass "the migration and the rollback both refuse a changed function (VERSION_MISMATCH) and change nothing"
rollback > /dev/null; apply
[ "$(objs)" = "$after_objs" ] || { echo "FAIL the file did not apply again after the rollback"; exit 1; }
pass "applies again after the rollback"

LOCK="select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));"
for f in "$F" "$RB"; do grep -qF "$LOCK" "$f" || { echo "FAIL $(basename "$f") does not take the schema change lock"; exit 1; }; done
rollback > /dev/null
"${P[@]}" -c "begin; $LOCK select pg_sleep(3); commit;" > /dev/null & h=$!; sleep 1
apply > /dev/null & m=$!; sleep 1
kill -0 $m 2>/dev/null || { echo "FAIL the migration did not wait for the schema change lock"; exit 1; }
wait $h; wait $m; [ "$(objs)" = "$after_objs" ] || { echo "FAIL the migration did not finish after the lock was released"; exit 1; }
pass "both files take the schema change lock; the migration waits while another schema change holds it, then applies"
for f in "$F" "$RB"; do
  if out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -f "$f" 2>&1); then echo "FAIL $(basename "$f") ran at repeatable read"; exit 1; fi
  [[ "$out" == *ISOLATION_REQUIRED* ]] || { echo "FAIL $(basename "$f") at repeatable read: $out"; exit 1; }
done
[ "$(objs)" = "$after_objs" ] || { echo "FAIL a refused run changed something"; exit 1; }
pass "the migration and the rollback refuse to run unless the transaction is read committed (ISOLATION_REQUIRED)"
fi
echo "ALL PASSED ($N checks)"
