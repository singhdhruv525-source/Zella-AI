#!/usr/bin/env bash
# A business's Google sign-in that Google renews replaces the kept one only while that is still the one sent, and only a refusal of
# the kept one asks the business to connect again (sql/zella_google_profile_token_kept.sql; D-87, AUT-10, SEC-14), on an
# ISOLATED copy of production's database (tests/lib/build_live.sh). Never production; made up tokens only. It builds its
# own database (DB, default zgptok_<pid>) and drops it at the end.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zgptok_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists \"$DB\"" > /dev/null 2>&1' EXIT
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtA -v ON_ERROR_STOP=1 -d "$DB")
F="$REPO/sql/zella_google_profile_token_kept.sql"; R="$REPO/sql/rollback/zella_google_profile_token_kept_rollback.sql"
"$REPO/tests/lib/build_live.sh" "$DB" --until zella_google_profile_token_kept || exit 1
q() { "${P[@]}" -c "$1" 2>&1; }
n=0; fails=0
is() { n=$((n + 1)); if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: got [$2], wanted [$3]"; fails=$((fails + 1)); fi; }
has() { n=$((n + 1)); case "$2" in *"$3"*) echo "PASS $1" ;; *) echo "FAIL $1: got [$2], wanted $3"; fails=$((fails + 1)) ;; esac; }
rb() { "$REPO/sql/rollback/run.sh" "$R" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1; }
fp() { q "select md5((select string_agg(p.oid::regprocedure::text || pg_get_functiondef(p.oid) || coalesce(array_to_string(p.proacl, ','), ''), '|' order by p.oid::regprocedure::text) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f')
  || (select string_agg(table_name || column_name || data_type, '|' order by table_name, ordinal_position) from information_schema.columns where table_schema = 'public'))"; }
# the files it follows, until they are applied (then the baseline has them)
if [ "$(q "select to_regclass('public.google_profile_connections') is null")" = t ]; then
  has "it refuses to go first" "$("${P[@]}" -f "$F" 2>&1)" "VERSION_MISMATCH: apply sql/zella_google_profile_sign_in.sql first"
  # zella_export_list is applied to production (sql/MANIFEST), so the copy has it: applying it again is refused now that a later applied file
  # changed zella_export_tables (25 Dec 2026). Only a copy without it gets it
  for x in zella_export_list zella_google_profile_sign_in; do
    [ "$x" = zella_export_list ] && [ "$(q "select to_regprocedure('public.zella_export_left_out()') is not null")" = t ] && continue
    "${P[@]}" -f "$REPO/sql/$x.sql" > /dev/null || { echo "could not apply $x"; exit 1; }
  done
fi
before=$(fp)
is "the file applies" "$("${P[@]}" -f "$F" 2>&1)" ""; after=$(fp)
is "a second run changes nothing" "$("${P[@]}" -f "$F" 2>&1)$(fp)" "$after"
A=f8700000-0000-4000-8000-00000000000a; B=f8700000-0000-4000-8000-00000000000b; OWN=f8700000-0000-4000-8000-0000000000e2
SI=f8700000-0000-4000-8000-000000000051; SB=f8700000-0000-4000-8000-000000000052; CA=f8700000-0000-4000-8000-0000000000c1
is "test data: two businesses with their own Google sign-in" "$(q "insert into auth.users (id, email, email_confirmed_at) values ('$OWN', 'owner@example.test', now());
  insert into public.businesses (id, name) values ('$A', 'A Test Salon'), ('$B', 'B Test Salon');
  insert into public.business_members (business_id, user_id, role, status) values ('$A', '$OWN', 'owner', 'active');
  insert into public.google_profile_connections (id, business_id, google_subject_hash, vault_secret_name, sign_in_id) values ('$CA', '$A', repeat('a', 64), 'google_profile_$A', '$SI');
  insert into public.google_profile_connections (business_id, google_subject_hash, vault_secret_name, sign_in_id) values ('$B', repeat('b', 64), 'google_profile_$B', '$SB')"
  q "select vault.create_secret('token-gp-1', 'google_profile_$A'), vault.create_secret('token-gp-b', 'google_profile_$B')" > /dev/null)" ""
kept() { q "select decrypted_secret from vault.decrypted_secrets where name = 'google_profile_${1:-$A}'"; }
rot() { q "select public.zella_google_profile_token_rotated('$1', '$2', '$3', '$4')"; }
ref() { q "select public.zella_google_profile_token_refused('$A', '$1', '$2')"; }
st() { q "select status from public.google_profile_connections where business_id = '$A'"; }
nn() { q "select count(*) from public.staff_notifications where business_id = '$A' and kind = 'google_profile_needs_reconnect'"; }
is "Google renews the sign-in: kept" "$(rot $A $SI token-gp-1 token-gp-2) $(kept)" "saved token-gp-2"
is "another item of the run that sent the old one can't undo it" "$(rot $A $SI token-gp-1 token-gp-2b) $(kept)" "superseded token-gp-2"
is "the same answer reported twice changes nothing" "$(rot $A $SI token-gp-1 token-gp-2) $(kept)" "already_saved token-gp-2"
is "two at once: exactly one wins" "$( (rot $A $SI token-gp-2 token-gp-3a & rot $A $SI token-gp-2 token-gp-3b & wait) | sort | tr '\n' ' ')" "saved superseded "
q "select vault.update_secret((select id from vault.secrets where name = 'google_profile_$A'), 'token-gp-3')" > /dev/null
is "an empty, short or broken one is never kept" "$(rot $A $SI token-gp-3 '') $(rot $A $SI token-gp-3 short) $(rot $A $SI token-gp-3 'has a space in it') $(kept)" "bad_token bad_token bad_token token-gp-3"
is "never through another business, nor for another business's sign-in" "$(rot $B $SI token-gp-3 token-gp-9) $(rot $A $SB token-gp-3 token-gp-9) $(kept) $(kept $B)" "no_connection no_connection token-gp-3 token-gp-b"
is "Google refusing the old one, a renewed one kept meanwhile: nothing changes, nobody is told" "$(ref $SI token-gp-1) $(st) $(nn)" "superseded connected 0"
is "a refusal from before the owner connected again changes nothing" "$(ref $SB token-gp-3) $(st) $(nn)" "stale connected 0"
has "a refusal must name the token" "$(q "select public.zella_google_profile_token_refused('$A', '$SI', null)")" BAD_REQUEST
is "Google refusing the kept one: connect again, said once" "$(ref $SI token-gp-3) $(st) $(nn)" "needs_reconnect needs_reconnect 1"
is "said again: no second notice" "$(ref $SI token-gp-3) $(nn)" "needs_reconnect 1"
is "nothing is kept for a sign-in that must be done again" "$(rot $A $SI token-gp-3 token-gp-4) $(kept)" "no_connection token-gp-3"
is "no token in any alert, notice or audit row" "$(q "select (select count(*) from public.platform_alerts t where t::text ~ 'token-gp-') + (select count(*) from public.staff_notifications t where t::text ~ 'token-gp-') + (select count(*) from public.audit_logs t where t::text ~ 'token-gp-')")" 0
is "server only" "$(q "select count(*) || ' ' || bool_or(has_function_privilege(r, p.oid, 'execute')) from pg_proc p, unnest(array['anon','authenticated']) r where p.proname in ('zella_google_profile_token_rotated', 'zella_google_profile_token_refused')")" "4 false"
def=$(q "select pg_get_functiondef('public.zella_google_profile_token_refused(uuid,uuid,text)'::regprocedure)")
q "create or replace function public.zella_google_profile_token_refused(p_business_id uuid, p_sign_in uuid, p_sent text) returns text language sql security definer set search_path = '' as 'select null::text'" > /dev/null
has "apply refuses a changed function" "$("${P[@]}" -f "$F" 2>&1)" VERSION_MISMATCH; has "so does the rollback" "$(rb)" ROLLBACK_DRIFT
q "$def" > /dev/null; is "and nothing changed" "$(fp)" "$after"
rb > /dev/null; is "rollback is exact" "$(fp)" "$before"; rb > /dev/null; is "twice too" "$(fp)" "$before"
is "it applies again" "$("${P[@]}" -f "$F" 2>&1)$(fp)" "$after"
echo "google_profile_token: $((n - fails)) passed, $fails failed"; [ "$fails" = 0 ]
