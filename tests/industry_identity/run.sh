#!/usr/bin/env bash
# sql/zella_industry_identity.sql on an ISOLATED copy of production's database (tests/lib/build_live.sh) holding
# production's 28 industries (tests/fixtures/reference_config.sql). Never production. Apply, apply again, rollback twice,
# re-apply; drift refused both ways; contrast maths; every seeded identity readable; who may save; what a save refuses.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
ZSFX="$$_$RANDOM"; DB=${DB:-zt_industry_identity_$ZSFX}
# the names, the isolation check, the claim held for the whole run, the OIDs and the cleanup are tests/lib/name_claim.sh's
# (#740; reviewer P3 on #750, as tests/checkout_never_sent/run.sh): run-unique by default, a database that already exists
# is refused, a name another run holds is refused, and only what this run made is dropped at the end. The template is
# run-unique too; one given in ZPG_TEMPLATE that already existed is used, never dropped
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zt_industry_identity_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
# the state just before sql/zella_industry_identity.sql (applied 9 Dec 2026, sql/MANIFEST), which this suite applies itself
zclaim_build --until zella_industry_identity || { echo "FAIL build"; ZCLAIM_STATUS=1; exit 1; }
[ -n "$ZCLAIM_DB_OID" ] || { echo "FAIL the database's OID was not recorded"; ZCLAIM_STATUS=1; exit 1; }
# --until of a file sql/MANIFEST lists builds the past state fresh and makes no template (tests/lib/build_live.sh)
if [ "$ZCLAIM_TPL_NEW" = 1 ] && [ -z "$ZCLAIM_TPL_OID" ]; then
  o=$(zclaim_oid "$ZPG_TEMPLATE") || { echo "FAIL could not check whether the template $ZPG_TEMPLATE exists"; ZCLAIM_STATUS=1; exit 1; }
  [ -z "$o" ] || { echo "FAIL the template's OID was not recorded; $ZPG_TEMPLATE is kept (drop it by hand)"; ZCLAIM_STATUS=1; exit 1; }
fi
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1"; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_industry_identity.sql"; RB="$REPO/sql/rollback/zella_industry_identity_rollback.sql"
# production's industries (the copy holds only what migrations seeded)
q "truncate public.industries cascade" > /dev/null 2>&1
"$REPO/tests/fixtures/load_reference.sh" $DB > /dev/null || { echo "FAIL loading the reference industries"; exit 1; }
has_col() { q "select count(*) from information_schema.columns where table_schema='public' and table_name='industries' and column_name='identity'"; }
fn() { q "select to_regprocedure('public.zella_admin_industry_identity_save(uuid,jsonb)') is not null"; }

"${P[@]}" -f "$F" > /dev/null && [ "$(has_col)" = 1 ] && [ "$(fn)" = t ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
"${P[@]}" -f "$F" > /dev/null && ok "applies again" || bad "second apply"
[ "$(q "select count(*) from public.industries")" = 28 ] && [ "$(q "select count(*) from public.industries where identity->>'art' = 'generic' and slug <> 'other'")" = 0 ] && ok "all 28 industries seeded, none left on the default" || bad "seed: $(q "select string_agg(slug, ' ') from public.industries where identity->>'art' = 'generic'")"
[ "$(q "select count(*) from public.industries where public.zella_contrast_ratio(identity->>'ink', identity->>'tint') < 4.5")" = 0 ] && ok "every seeded ink reads on its tint (4.5:1 or more)" || bad "contrast in seed"
[ "$(q "select round(public.zella_contrast_ratio('#000000','#FFFFFF'), 2)")" = "21.00" ] && [ "$(q "select round(public.zella_contrast_ratio('#777777','#FFFFFF'), 2)")" = "4.48" ] && ok "contrast maths: 21.00 and 4.48" || bad "contrast maths: $(q "select public.zella_contrast_ratio('#777777','#FFFFFF')")"
# 4.496:1 is under 4.5:1, so it is never rounded up to pass (WCAG compares the unrounded ratio)
[ "$(q "select public.zella_contrast_ratio('#767776','#FFFFFF') < 4.5")" = t ] && ok "contrast is not rounded before the 4.5:1 check (4.496 stays under)" || bad "contrast rounded: $(q "select public.zella_contrast_ratio('#767776','#FFFFFF')")"
[ "$(q "select count(*) from public.industries where identity is null")" = 0 ] && ok "no industry without an identity" || bad "null identity"
"${P[@]}" -c "insert into public.industries (name, slug) values ('New one', 'new-one')" > /dev/null && [ "$(q "select identity->>'art' from public.industries where slug='new-one'")" = generic ] && ok "a new industry starts on the default identity" || bad "default"
[ "$("${P[@]}" -c "update public.industries set identity = '{\"tint\":\"red\",\"deep\":\"#000000\",\"ink\":\"#000000\",\"art\":\"salon\"}' where slug='dental'" 2>&1 | grep -c industries_identity_shape)" = 1 ] && ok "the shape check refuses a bad colour" || bad "shape check"

# people
q "insert into public.platform_role_permissions (role, permission) values ('security_admin','businesses.view'),('security_admin','security.view') on conflict do nothing" > /dev/null
q "insert into auth.users (id, email, invited_at) values ('b2000000-0000-0000-0000-000000000001','owner@identity.test',now()),('b2000000-0000-0000-0000-000000000002','sec@identity.test',now())" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('b2000000-0000-0000-0000-000000000001','zella_owner'),('b2000000-0000-0000-0000-000000000002','security_admin')" > /dev/null
as() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', 'b2000000-0000-0000-0000-00000000000$1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  set local role authenticated; $2; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
DENT=$(q "select id from public.industries where slug='dental'")
GOOD='{"tint":"#E3F2EE","deep":"#8CC9B8","ink":"#1F4E42","art":"dental"}'
[ "$(as 1 "select (public.zella_admin_industry_identity_save('$DENT', '$GOOD'::jsonb))->>'changed'")" = true ] && [ "$(q "select identity->>'ink' from public.industries where id='$DENT'")" = "#1F4E42" ] && ok "the owner saves a readable identity" || bad "save: $(as 1 "select public.zella_admin_industry_identity_save('$DENT', '$GOOD'::jsonb)")"
[ "$(q "select count(*) from public.audit_logs where action='industry.identity_updated' and entity_id='$DENT'")" = 1 ] && ok "one audit row for the change" || bad "audit"
[ "$(as 1 "select (public.zella_admin_industry_identity_save('$DENT', '$GOOD'::jsonb))->>'changed'")" = false ] && ok "saving the same identity again changes nothing" || bad "unchanged save"
[ "$(as 1 "select public.zella_admin_industry_identity_save('$DENT', '{\"tint\":\"#FFFFFF\",\"deep\":\"#DDDDDD\",\"ink\":\"#BBBBBB\",\"art\":\"dental\"}'::jsonb)")" = CONTRAST_TOO_LOW ] && [ "$(q "select identity->>'ink' from public.industries where id='$DENT'")" = "#1F4E42" ] && ok "unreadable ink is refused (CONTRAST_TOO_LOW), nothing changes" || bad "contrast refusal"
[ "$(as 1 "select public.zella_admin_industry_identity_save('$DENT', '{\"tint\":\"#FFFFFF\",\"deep\":\"#DDDDDD\",\"ink\":\"#767776\",\"art\":\"dental\"}'::jsonb)")" = CONTRAST_TOO_LOW ] && ok "ink at 4.496:1 is refused too (CONTRAST_TOO_LOW), never rounded up to 4.5" || bad "near miss contrast saved"
[ "$(as 1 "select public.zella_admin_industry_identity_save('$DENT', '{\"tint\":\"#FFFFFF\",\"deep\":\"#DDDDDD\",\"ink\":\"#000000\",\"art\":\"spaceship\"}'::jsonb)")" = INVALID_IDENTITY ] && ok "an unknown picture is refused (INVALID_IDENTITY)" || bad "art refusal"
[ "$(as 1 "select public.zella_admin_industry_identity_save(gen_random_uuid(), '$GOOD'::jsonb)")" = NOT_FOUND ] && ok "an unknown industry is NOT_FOUND" || bad "not found"
[ "$(as 2 "select public.zella_admin_industry_identity_save('$DENT', '$GOOD'::jsonb)")" = NOT_ALLOWED ] && ok "a security admin can't change it (NOT_ALLOWED)" || bad "security admin"
[ "$(q "select has_function_privilege('anon', 'public.zella_admin_industry_identity_save(uuid,jsonb)', 'execute')")" = f ] && ok "signed out callers can't run it" || bad "anon"

# rollback: refuses while an owner edit exists, then works once the edit is put back to the seed
[ "$("${P[@]}" -f "$RB" 2>&1 | grep -c ROLLBACK_WOULD_LOSE_EDITS)" -ge 1 ] && [ "$(has_col)" = 1 ] && ok "rollback refuses while an owner edit exists (ROLLBACK_WOULD_LOSE_EDITS)" || bad "rollback guard"
"${P[@]}" -f "$F" > /dev/null   # re-running the file never overwrites an owner's edit
[ "$(q "select identity->>'ink' from public.industries where id='$DENT'")" = "#1F4E42" ] && ok "re-running the file keeps the owner's edit" || bad "re-run overwrote edit"
# an owner who chooses the neutral colors keeps them too: re-running the file doesn't put the seed back, and the rollback
# counts that choice as an edit
NEUTRAL='{"tint":"#F1EFEA","deep":"#C9C5BC","ink":"#3B3F4C","art":"generic"}'
as 1 "select public.zella_admin_industry_identity_save('$DENT', '$NEUTRAL'::jsonb)" > /dev/null
"${P[@]}" -f "$F" > /dev/null
[ "$(q "select identity = '$NEUTRAL'::jsonb from public.industries where id='$DENT'")" = t ] && ok "re-running the file keeps an owner's choice of the neutral colors" || bad "re-run reseeded a neutral choice: $(q "select identity from public.industries where id='$DENT'")"
[ "$("${P[@]}" -f "$RB" 2>&1 | grep -c ROLLBACK_WOULD_LOSE_EDITS)" -ge 1 ] && [ "$(has_col)" = 1 ] && ok "rollback refuses while an owner's neutral choice exists" || bad "rollback dropped a neutral choice"
q "delete from public.industries where slug='new-one'" > /dev/null
q "update public.industries set identity = public.zella_industry_identity_seed(slug) where id='$DENT'" > /dev/null
# an owner's save that commits while the rollback runs is never dropped: the rollback waits for it, then refuses
# Lock-synchronized, no fixed delays (CodeAnt on #750): the save runs in its own session (run-unique application_name,
# fed through a fifo) and stays open until told to commit; pg_stat_activity shows when it holds its row, pg_locks (after
# pg_stat_clear_snapshot()) when the rollback waits for it. Only then does the save commit.
# an interrupted run still removes the fifo's folder and ends both sessions (CodeAnt nitpick on #750): the claim library
# owns the EXIT trap and runs zclaim_on_exit after it drops the run's databases (their drops end these sessions first)
HOLDP=""; RBP=""; HDIR=""
zclaim_on_exit() { local p; for p in $HOLDP $RBP; do kill "$p" 2> /dev/null; wait "$p" 2> /dev/null; done; [ -z "$HDIR" ] || rm -rf "$HDIR"; }
HAPP="zii_save_$$_$RANDOM"; RAPP="zii_rb_$$_$RANDOM"; HDIR=$(mktemp -d); mkfifo "$HDIR/in"; ROUT="$HDIR/rb.out"
PGAPPNAME=$HAPP "${P[@]}" < "$HDIR/in" > /dev/null 2>&1 & HOLDP=$!
exec {HIN}> "$HDIR/in"
( printf "begin; update public.industries set identity = '%s'::jsonb where id = '%s';\n" "$GOOD" "$DENT" >&"$HIN" ) 2> /dev/null
seen() { q "select pg_stat_clear_snapshot(); $1" | tail -1; }
# polls are paced (CodeAnt nitpick on #750): at most 600 checks 0.1 s apart (60 s), never a tight loop of psql starts
for i in $(seq 1 600); do [ "$(seen "select count(*) from pg_stat_activity where application_name = '$HAPP' and state = 'idle in transaction'")" = 1 ] && break; sleep 0.1; done
( PGAPPNAME=$RAPP "${P[@]}" -f "$RB" > "$ROUT" 2>&1 ) & RBP=$!
waited=0; for i in $(seq 1 600); do
  [ "$(seen "select count(*) from pg_locks l join pg_stat_activity a using (pid) where a.application_name = '$RAPP' and not l.granted")" -ge 1 ] && { waited=1; break; }
  kill -0 $RBP 2> /dev/null || break; sleep 0.1
done
( printf 'commit;\n\\q\n' >&"$HIN" ) 2> /dev/null; exec {HIN}>&-
wait $HOLDP; wait $RBP; RACE=$(cat "$ROUT"); rm -rf "$HDIR"; HOLDP=""; RBP=""; HDIR=""   # their own jobs only: a bare wait would also wait for the claim session
[ $waited = 1 ] && ok "the rollback waited for the save in progress (pg_locks)" || bad "the rollback did not wait for the save in progress: $(grep -m1 ERROR <<< "$RACE")"
[ "$(echo "$RACE" | grep -c ROLLBACK_WOULD_LOSE_EDITS)" -ge 1 ] && [ "$(has_col)" = 1 ] && ok "rollback waits for a save in progress and then refuses (no edit lost)" || bad "rollback raced a save: column $(has_col), $(echo "$RACE" | grep -m1 ERROR)"
if [ "$(has_col)" = 0 ]; then "${P[@]}" -f "$F" > /dev/null; fi
q "update public.industries set identity = public.zella_industry_identity_seed(slug) where id='$DENT'" > /dev/null
"${P[@]}" -f "$RB" > /dev/null && [ "$(has_col)" = 0 ] && [ "$(fn)" = f ] && ok "rollback removes the column and functions" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null && [ "$(has_col)" = 1 ] && ok "applies again after the rollback" || bad "re-apply"
# drift
q "create or replace function public.zella_admin_industry_identity_save(p_industry_id uuid, p_identity jsonb) returns jsonb language sql as \$\$ select '{}'::jsonb \$\$" > /dev/null
[ "$("${P[@]}" -f "$F" 2>&1 | grep -c VERSION_MISMATCH)" -ge 1 ] && ok "apply refuses a changed save function (VERSION_MISMATCH)" || bad "apply drift"
[ "$("${P[@]}" -f "$RB" 2>&1 | grep -c ROLLBACK_DRIFT)" -ge 1 ] && [ "$(has_col)" = 1 ] && ok "rollback refuses a changed save function (ROLLBACK_DRIFT)" || bad "rollback drift"
[ "$(q "select has_function_privilege('anon','public.zella_contrast_ratio(text,text)','execute') or has_function_privilege('anon','public.zella_industry_identity_valid(jsonb)','execute')")" = f ] && ok "signed out callers can't run the helpers (SEC-6)" || bad "helpers open to anon"
echo "$fails failed"; [ $fails -eq 0 ]; ZCLAIM_STATUS=$?; exit "$ZCLAIM_STATUS"   # the library drops what this run made
