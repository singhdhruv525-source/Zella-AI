#!/usr/bin/env bash
# A Google leads key is replaced only on purpose (sql/zella_google_lead_key_replace.sql, 23 Dec 2026), on an ISOLATED copy of
# production's schema (tests/lib/build_live.sh), never production (QA-1). Made up people and businesses only (SEC-4), and no
# key is printed. BEFORE=1 runs the same checks with a file that changes nothing.
# Checks: today a second create kills the live key; after, the first key is one step, a second create is refused, and a
# replacement needs the created_at the status showed (another key's, none, or a stopped key's own); two creates and two
# replacements at once leave one live key, the one its maker was given; who may do it; what is kept and logged; a lead with
# the live key still arrives; the page of today keeps working; apply, twice, rollback exact, twice, apply again; drift
# refused both ways.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zglk_run_$$}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zglk_live_tpl}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
T=$(mktemp -d)
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists \"$DB\" with (force)" > /dev/null 2>&1; rm -rf "$T"' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" --until zella_google_lead_key_replace > /dev/null || { echo "FAIL build"; exit 1; }
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
is() { [ "$2" = "$3" ] && ok "$1" || bad "$1: got '${2:0:300}', expected '${3:0:200}'"; }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1"; }
code() { sed -nE 's/^(psql:[^:]*:[0-9]+: )?ERROR: +([A-Z_]+).*/\2/p' | head -1; }
F="$REPO/sql/zella_google_lead_key_replace.sql"; RB="$REPO/sql/rollback/zella_google_lead_key_replace_rollback.sql"
if [ "${BEFORE:-0}" = 1 ]; then printf 'begin;\ncommit;\n' > "$T/noop.sql"; F=$T/noop.sql; fi
A=5c600000-0000-4000-8000-0000000000a1; B=5c600000-0000-4000-8000-0000000000b1; U=5c600000-0000-4000-8000-0000000001
# 01 owner of A, 02 and 06 Admins of A, 03 manager, 04 staff, 05 viewer, 09 owner of B
q "set session_replication_role = replica;
 insert into auth.users (id, email, email_confirmed_at) select ('$U' || lpad(n::text, 2, '0'))::uuid, 'person' || n || '@leadkey.test', now() from generate_series(1, 9) n;
 insert into public.profiles (id) select id from auth.users where email like '%@leadkey.test' on conflict do nothing;
 insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('$A', 'Maple Test Salon', 'UTC', true, 'active'), ('$B', 'Birch Test Salon', 'UTC', true, 'active');
 insert into public.business_members (business_id, user_id, role, status) values ('$A','${U}01','owner','active'), ('$A','${U}02','admin','active'), ('$A','${U}06','admin','active'),
   ('$A','${U}03','manager','active'), ('$A','${U}04','staff','active'), ('$A','${U}05','viewer','active'), ('$B','${U}09','owner','active')" > /dev/null || { echo "FAIL fixtures"; exit 1; }

jwt() { echo "{\"sub\":\"$U$1\",\"role\":\"authenticated\",\"aal\":\"aal2\"}"; }
# one committed call as one person, its answer kept in a file (a key is never printed); HOLD keeps the transaction open
call() { "${P[@]}" -c "set client_min_messages = warning" -c begin -c "select set_config('request.jwt.claims', '$(jwt "$1")', true)" -c "set local role ${ROLE:-authenticated}" -c "$2" -c "select pg_sleep(${HOLD:-0})" -c commit > "$3" 2>&1; }
key() { sed -nE 's/.*"key": "(zg_[0-9a-f]{64})".*/\1/p' "$1" | head -1; }
said() { local k; k=$(key "$1"); [ -n "$k" ] && echo made || { code < "$1" | grep . || sed -nE 's/^.*ERROR: +(permission denied).*/\1/p; s/^.*ERROR: +(function .* does not exist).*/no such function/p' "$1" | head -1; }; }
create() { call "$1" "select public.zella_google_lead_key_create('${3:-$A}')" "$2"; }
replace() { call "$1" "select public.zella_google_lead_key_replace('${4:-$A}', $3)" "$2"; }
# what the page does: the status as its JSON text, and created_at sent back as that text
seen() { call "$1" "select public.zella_google_lead_status('$A') ->> 'created_at'" "$T/seen"; echo "'$(grep -E '^[0-9]{4}-' "$T/seen" | head -1)'"; }
# does this answer's key still bring leads in?
works() { local k; k=$(key "$1"); [ -n "$k" ] || { echo none; return; }; q "select case when (r ->> 'ok')::boolean then 'live' else r ->> 'error' end from public.zella_capture_google_lead(jsonb_build_object('google_key', '$k', 'lead_id', 'T$RANDOM$RANDOM', 'is_test', true)) r"; }
none() { q "delete from public.google_lead_keys where business_id in ('$A','$B'); delete from public.audit_logs where business_id in ('$A','$B')" > /dev/null; }
row() { q "select md5(coalesce(string_agg(k::text, ','), '')) from public.google_lead_keys k where business_id = '$A'"; }
waiting() { local i; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and wait_event_type = 'Lock'")" != 0 ] && { echo yes; return; }; sleep 0.05; done; echo no; }
held() { local i; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and wait_event = 'PgSleep'")" != 0 ] && return; sleep 0.05; done; }
SNAP="select md5(string_agg(x, E'\n' order by x)) from (
 select 'f ' || p.oid::regprocedure || ' ' || md5(pg_get_functiondef(p.oid)) || coalesce(p.proacl::text, '') || coalesce(obj_description(p.oid), '') x from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind in ('f', 'p')
 union all select 'c ' || conrelid::regclass || conname || pg_get_constraintdef(oid) from pg_constraint where connamespace = 'public'::regnamespace
 union all select 'l ' || attrelid::regclass || attname || format_type(atttypid, atttypmod) || coalesce(attacl::text, '') from pg_attribute where attrelid = 'public.google_lead_keys'::regclass and attnum > 0
 union all select 'a ' || migration || signature || definition_md5 from public.zella_function_archive) t"
OTHERS="select md5(string_agg(oid::regprocedure::text || md5(pg_get_functiondef(oid)) || coalesce(proacl::text, ''), ',' order by oid::regprocedure::text)) from pg_proc where pronamespace = 'public'::regnamespace and prokind = 'f' and proname not in ('zella_google_lead_key_create', 'zella_google_lead_key_replace')"

S0=$(q "$SNAP"); O0=$(q "$OTHERS")
create 01 "$T/1"; create 02 "$T/2"
is "the gap: today a second Set up kills the first person's key without a word" "$(said "$T/1") $(said "$T/2") $(works "$T/1") $(works "$T/2")" "made made bad_key live"; none

is "refuses repeatable read" "$(PGOPTIONS="-c default_transaction_isolation=repeatable\\ read" "${P[@]}" -f "$F" 2>&1 | code)" ISOLATION_REQUIRED
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
S1=$(q "$SNAP"); "${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies twice" || bad "second apply"; is "the second time changes nothing" "$(q "$SNAP")" "$S1"
is "no other function changed" "$(q "$OTHERS")" "$O0"
is "both functions: signed in people and the server only" "$(q "select string_agg(distinct proacl::text, ' ') || ' ' || count(*) from pg_proc where proname in ('zella_google_lead_key_create', 'zella_google_lead_key_replace')")" "{postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres} 2"

# the first key, then on purpose
create 01 "$T/1"; is "the first key is one step, and works" "$(said "$T/1") $(works "$T/1")" "made live"
W=$(row); create 02 "$T/2"; is "a second Set up is refused and the live key keeps working" "$(said "$T/2") $(works "$T/1")" "KEY_EXISTS live"
S=$(seen 01); replace 01 "$T/3" "$S"; is "naming the key on the screen replaces it: the new one works, the old one doesn't" "$(said "$T/3") $(works "$T/3") $(works "$T/1")" "made live bad_key"
W=$(row); replace 02 "$T/4" "$S"; is "a page still showing the old key is refused, nothing changes" "$(said "$T/4") $(row) $(works "$T/3")" "KEY_CHANGED $W live"
for x in "null" "'2020-01-01'" "now()" "$(seen 01)::timestamptz + interval '1 microsecond'"; do W=$(row); replace 01 "$T/5" "$x"; is "not that key (${x:0:12}): refused" "$(said "$T/5") $(row)" "KEY_CHANGED $W"; done
call 02 "select public.zella_google_lead_key_revoke('$A')" "$T/x"; W=$(row); create 01 "$T/5"; is "a stopped key is still a key: Set up is refused" "$(said "$T/5") $(row)" "KEY_EXISTS $W"
replace 01 "$T/6" "$(seen 01)"; is "and naming it makes a new one that works" "$(said "$T/6") $(works "$T/6")" "made live"
is "the same transaction can't use one name for two keys" "$(q "begin; select set_config('request.jwt.claims', '$(jwt 01)', true); set local role authenticated; do \$x\$ declare c timestamptz; begin
  c := (public.zella_google_lead_status('$A') ->> 'created_at')::timestamptz; perform public.zella_google_lead_key_replace('$A', c);
  begin perform public.zella_google_lead_key_replace('$A', c); raise exception 'REPLACED_TWICE'; exception when others then raise exception '%', sqlerrm; end; end \$x\$" 2>&1 | code)" KEY_CHANGED

# who, and what is kept
W=$(row); L=$(q "select count(*) from public.audit_logs where business_id = '$A'"); S=$(seen 01); r=""
for n in 03 04 05 09; do create $n "$T/w"; r+="$(said "$T/w") "; replace $n "$T/w" "$S"; r+="$(said "$T/w") "; done
is "a manager, staff, a viewer and another business's owner are refused, told nothing about the key" "$r" "$(printf 'NOT_ALLOWED %.0s' 1 2 3 4 5 6 7 8)"
ROLE=anon create 01 "$T/w"; r=$(said "$T/w"); ROLE=anon replace 01 "$T/w" "$S"; is "anonymous can't run either" "$r $(said "$T/w")" "permission denied permission denied"
is "the refusals changed and logged nothing" "$(row) $(q "select count(*) from public.audit_logs where business_id = '$A'")" "$W $L"
replace 09 "$T/w" "$S" $B; is "another business has no such key" "$(said "$T/w")" KEY_CHANGED
is "each key made has one audit entry with last letters only; a replacement also says which it replaced" "$(q "select string_agg(action || ':' || (select string_agg(k || '=' || length(v), ',' order by k) from jsonb_each_text(new_data) e(k, v)), ' ' order by created_at) from public.audit_logs where business_id = '$A' and action = 'google_lead_key_created'")" \
  "google_lead_key_created:hint=4 google_lead_key_created:hint=4,replaced_hint=4 google_lead_key_created:hint=4,replaced_hint=4"
LEAK=""; for i in 1 3 6; do k=$(key "$T/$i"); LEAK+=$(q "select (select count(*) from public.google_lead_keys t where t::text like '%$k%') + (select count(*) from public.audit_logs t where t::text like '%$k%')"); done; is "no key is stored or logged anywhere" "$LEAK" 000

# two at once: the first is held open after its work, the second has to wait for it
none; HOLD=2 create 01 "$T/1" & held; create 02 "$T/2" & w=$(waiting); wait
is "two Set ups at once: one waits and is refused, the first one's key works" "$w $(said "$T/1") $(said "$T/2") $(works "$T/1")" "yes made KEY_EXISTS live"
S=$(seen 01); HOLD=2 replace 01 "$T/1" "$S" & held; replace 02 "$T/2" "$S" & w=$(waiting); wait
is "two replacements of the same key at once: one waits and is refused, the first one's key works" "$w $(said "$T/1") $(said "$T/2") $(works "$T/1")" "yes made KEY_CHANGED live"
S=$(seen 01); HOLD=2 replace 01 "$T/1" "$S" & held; create 02 "$T/2" & wait
is "a replacement and a Set up at once: the replacement's key works" "$(said "$T/1") $(said "$T/2") $(works "$T/1")" "made KEY_EXISTS live"
none; for i in 1 2 3 4 5 6; do create 0$((i % 2 + 1)) "$T/r$i" & done; wait
m=0; alive=0; for i in 1 2 3 4 5 6; do [ "$(said "$T/r$i")" = made ] && m=$((m + 1)); [ "$(works "$T/r$i")" = live ] && alive=$((alive + 1)); done; is "six at once: one key made, and it works" "$m $alive" "1 1"
S=$(seen 01); for i in 1 2 3 4 5 6; do replace 0$((i % 2 + 1)) "$T/r$i" "$S" & done; wait
m=0; alive=0; for i in 1 2 3 4 5 6; do [ "$(said "$T/r$i")" = made ] && m=$((m + 1)); [ "$(works "$T/r$i")" = live ] && alive=$((alive + 1)); done; is "six replacements at once: one key made, and it works" "$m $alive" "1 1"

K=$(row); r=$("${P[@]}" -f "$RB" 2>&1 | code); is "rolls back" "$r" ""
is "the rollback is exact (functions, grants, table, archive) and keeps the key" "$(q "$SNAP") $(row)" "$S0 $K"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rolls back twice" || bad "second rollback"

FN="public.zella_google_lead_key_create(uuid)"; RN="public.zella_google_lead_key_replace(uuid,timestamptz)"
OTHER="create or replace function public.zella_google_lead_key_create(p_business_id uuid) returns jsonb language plpgsql security definer set search_path = public as \$x\$ begin return null; end \$x\$"
OTHER2="create or replace function public.zella_google_lead_key_replace(p_business_id uuid, p_created_at timestamptz) returns jsonb language plpgsql security definer set search_path = public as \$x\$ begin return null; end \$x\$"
drift() { q "$2" > /dev/null || bad "drift set up: $1"; is "$1" "$("${P[@]}" -f "$4" 2>&1 | code)" "$5"; q "$3" > /dev/null || bad "drift undo: $1"; }
DEF=$(q "select pg_get_functiondef('$FN'::regprocedure)")
drift "apply over another version is refused" "$OTHER" "$DEF" "$F" VERSION_MISMATCH
drift "apply when anonymous may run it is refused" "grant execute on function $FN to anon" "revoke execute on function $FN from anon" "$F" VERSION_MISMATCH
drift "apply over someone else's replace function is refused" "$OTHER2; revoke execute on function $RN from public, anon; grant execute on function $RN to authenticated, service_role" "drop function $RN" "$F" VERSION_MISMATCH
is "a refused apply changes nothing" "$(q "$SNAP")" "$S0"
"${P[@]}" -f "$F" > /dev/null 2>&1; is "applies again, the same" "$(q "$SNAP")" "$S1"
if [ "${BEFORE:-0}" != 1 ]; then
  DEF=$(q "select pg_get_functiondef('$FN'::regprocedure)"); DEF2=$(q "select pg_get_functiondef('$RN'::regprocedure)")
  drift "rolling back another version is refused" "$OTHER" "$DEF" "$RB" ROLLBACK_DRIFT
  drift "rolling back another replace function is refused" "$OTHER2" "$DEF2" "$RB" ROLLBACK_DRIFT
  drift "rolling back changed grants is refused" "grant execute on function $RN to anon" "revoke execute on function $RN from anon" "$RB" ROLLBACK_DRIFT
  drift "rolling back without the archive is refused" "create table zarch as select * from public.zella_function_archive where migration = 'zella_google_lead_key_replace'; delete from public.zella_function_archive where migration = 'zella_google_lead_key_replace'" \
    "insert into public.zella_function_archive select * from zarch; drop table zarch" "$RB" ROLLBACK_ARCHIVE
  "${P[@]}" -f "$RB" > /dev/null 2>&1; is "rolls back exactly after all that" "$(q "$SNAP")" "$S0"
fi
echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
