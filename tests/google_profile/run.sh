#!/usr/bin/env bash
# sql/zella_google_profile_sign_in.sql on ISOLATED copies of production's schema (tests/lib/build_live.sh; never
# production). Test data only, fake values only (SEC-4). Plan: docs/archive/plans/2026-12-04-google-profile-sign-in.md (#265; D-87,
# D-90). Three businesses: A and B connect Google, C keeps an old typed-in link.
# Checks, in order: the file stops at repeatable read and on a changed function; applies twice; old typed-in links stay
# but are unverified and inert, with one audit row and one owner alert each; the free-text save is gone; who may connect
# (owner only, two-step sign-in; never admins, managers, staff, viewers, another business or Zella Voice staff); the
# sign-in state (once, unexpired, same person, business and provider); saving a connection (server only, owner only,
# the scope, the token only in Vault, never in an audit row); the location list (server only, owner only, bad items
# dropped); linking (Google verified, owner or manager in Google, unexpired, the caller's own connection; one business
# per location, the refusal audited and alerted); the worker sees only verified, connected links and the token only for
# its own claim; a refused token; reconnecting the same profile posts waiting replies; disconnect; the 7 day wait;
# a different profile never gets the old replies; the team's audited unlink; the status read; grants and row security;
# the daily job; the rollback (refuses while reviews_live is on, exact functions, keeps data, twice); applies again;
# an unused apply and rollback gives production's fingerprint back exactly; and zella_review_ingest as
# sql/zella_review_brand_name.sql leaves it (earlier in the deploy order) is accepted and restored too.
#   tests/google_profile/run.sh      (env ZPG_TEMPLATE: build_live.sh's template name, run-unique by default)
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
R=${ZT_RUN:-"$$_$RANDOM"}; DB=zgprof_$R   # this run's one database name (concurrent runs never share one)
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zgprof_tpl_$R}   # run-unique, never the shared zlive
# The four phases (MM: the file's own guards; DB: the main run; FRESH: an unused apply and rollback; BRAND: over
# sql/zella_review_brand_name.sql) never overlap, so they use the one claimed name in turn: each phase gets a fresh copy (rebuild below)
MM=$DB; FRESH=$DB; BRAND=$DB
F="$REPO/sql/zella_google_profile_sign_in.sql"; RB="$REPO/sql/rollback/zella_google_profile_sign_in_rollback.sql"
PS=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
PQ=("${PS[@]}" -d postgres)
# Test database names claimed for the whole run, dropped only by the OIDs this run recorded: the shared name claim
# (tests/lib/name_claim.sh, #740), which owns the EXIT trap
. "$REPO/tests/lib/name_claim.sh"
# every temporary file of this run is in one directory of its own, removed on every exit (CodeAnt nitpick on #267). It
# is made only once zclaim_init has installed the exit trap: a run refused before that leaves nothing behind (CodeAnt
# nitpick on #267; tests/google_profile/harness_test.sh)
TMPD=""
tmpf() { mktemp "$TMPD/f.XXXXXX"; }
zclaim_on_exit() { [ -z "$TMPD" ] || rm -rf "$TMPD"; }
zclaim_init "$DB" "$ZPG_TEMPLATE"
TMPD=$(mktemp -d) || { echo "REFUSED: could not make a temporary directory"; exit 1; }
fails=0; n=0; ok() { n=$((n + 1)); echo "PASS $*"; }; bad() { fails=$((fails + 1)); echo "FAIL $*"; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1: wanted [$3], got [$2]"; fi; }
has() { if [[ "$2" == *"$3"* ]]; then ok "$1"; else bad "$1: wanted [$3] in [$2]"; fi; }
# a fresh copy of production for the next phase, under the claim: the last phase's copy is dropped by the OID recorded
# at its build (zclaim_drop: a failed drop fails the run, and the name must be gone), then built again and its OID
# recorded (also after a failed build)
rebuild() {
  zclaim_check
  zclaim_drop "$ZCLAIM_DB" "$ZCLAIM_DB_OID" 0
  local o; o=$(zclaim_oid "$ZCLAIM_DB") && [ -z "$o" ] || { echo "FAIL the last phase's copy of $ZCLAIM_DB is still there; nothing more is built"; exit 1; }
  ZCLAIM_DB_OID=""
  zclaim_build > /dev/null || { echo "could not build $ZCLAIM_DB"; exit 1; }
  # the export's list comes first in the deploy order. It is applied to production (sql/MANIFEST, 23 Dec 2026), so the copy has it; applying it
  # again is refused now that a later applied file changed zella_export_tables (25 Dec 2026). Only a copy without it gets it
  [ "$("${PS[@]}" -d "$ZCLAIM_DB" -c "select to_regprocedure('public.zella_export_left_out()') is not null")" = t ] \
    || "${PS[@]}" -d "$ZCLAIM_DB" -f "$REPO/sql/zella_export_list.sql" > /dev/null || { echo "could not apply sql/zella_export_list.sql"; exit 1; }
  [ -n "$ZCLAIM_DB_OID" ] || { echo "FAIL the OID of $ZCLAIM_DB was not recorded; it is kept"; exit 1; }
  [ "$ZCLAIM_TPL_NEW" = 0 ] || [ -n "$ZCLAIM_TPL_OID" ] || { echo "FAIL the template's OID was not recorded; $ZCLAIM_TPL is kept"; exit 1; }; }
apply() { "${PS[@]}" -d "$1" -f "$F" 2>&1; }
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$1" -q 2>&1; }
fp() { "${PS[@]}" -d "$1" -f "$REPO/sql/live/fingerprint.sql" | md5sum | cut -c1-32; }
q() { "${PS[@]}" -d $DB -c "$1"; }
# one statement as a signed in person (AAL, default aal2) or as the server key (svc); prints its text or ERR:<message>.
# AAL and the person's id go into SQL text, so only aal1 or aal2 and a UUID are taken; anything else is refused before
# any SQL runs (ERR:BAD_AAL, ERR:BAD_SUB; CodeAnt on #267)
as() { local aal=${AAL:-aal2}
  case "$aal" in aal1|aal2) ;; *) echo "ERR:BAD_AAL"; return 1;; esac
  [[ "$1" =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]] || { echo "ERR:BAD_SUB"; return 1; }
  q "do \$\$ declare v text; begin perform set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated', 'aal', '$aal')::text, true);
  set local role authenticated; begin execute \$q\$$2\$q\$ into v; exception when others then v := 'ERR:' || sqlerrm; end; reset role; raise notice 'V=%', v; end \$\$" 2>&1 | sed -n 's/.*V=//p'; }
svc() { q "do \$\$ declare v text; begin perform set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true);
  set local role service_role; begin execute \$q\$$1\$q\$ into v; exception when others then v := 'ERR:' || sqlerrm; end; reset role; raise notice 'V=%', v; end \$\$" 2>&1 | sed -n 's/.*V=//p'; }
anon() { q "do \$\$ declare v text; begin perform set_config('request.jwt.claims', '{\"role\":\"anon\"}', true);
  set local role anon; begin execute \$q\$$1\$q\$ into v; exception when others then v := 'ERR:' || sqlerrm; end; reset role; raise notice 'V=%', v; end \$\$" 2>&1 | sed -n 's/.*V=//p'; }
# Races with a real second session, no fixed sleeps: hold_start runs SQL in a session (a run-unique PGAPPNAME) whose
# transaction stays open until hold_end commits or rolls it back; blocked waits until a session of that name waits for a
# lock in this database, read after pg_stat_clear_snapshot(), and fails the test after 60 seconds
HN=0
hold_start() { HN=$((HN + 1)); HAPP="zgprof_hold_${R}_$HN"; local got=""
  { coproc HOLD { exec env PGAPPNAME="$HAPP" "${PS[@]}" -d $DB 2>&1; }; } 2> /dev/null   # bash notes the claim session's coproc; harmless
  HOLD_IN=${HOLD[1]}; HOLD_OUT=${HOLD[0]}; HOLD_P=$HOLD_PID
  echo "begin; $1; select 'held';" >&"$HOLD_IN"
  read -r -t 60 got <&"$HOLD_OUT"; [ "$got" = held ] || { bad "the second session could not hold its change: $got"; return 1; }; }
hold_end() { echo "$1;" >&"$HOLD_IN"; echo '\q' >&"$HOLD_IN"; wait "$HOLD_P" 2> /dev/null; }
blocked() { local until=$((SECONDS + 60)) n
  while [ $SECONDS -lt $until ]; do
    n=$(q "select pg_stat_clear_snapshot(); select count(*) from pg_locks l join pg_stat_activity a using (pid)
            where a.application_name = '$1' and a.datname = current_database() and not l.granted" | tail -1)
    [ "${n:-0}" -ge 1 ] && return 0
    sleep 0.05   # a short pause between looks: not a psql session back to back for 60 seconds (CodeAnt nitpick on #267)
  done
  return 1; }
# as blocked, but also ends (1) at once when the process given has already finished without waiting: a statement that
# never waits fails its race test at once rather than after 60 seconds
blocked_or_done() { local until=$((SECONDS + 60)) n
  while [ $SECONDS -lt $until ]; do
    n=$(q "select pg_stat_clear_snapshot(); select count(*) from pg_locks l join pg_stat_activity a using (pid)
            where a.application_name = '$1' and a.datname = current_database() and not l.granted" | tail -1)
    [ "${n:-0}" -ge 1 ] && return 0
    kill -0 "$2" 2> /dev/null || return 1
    sleep 0.05   # as in blocked
  done
  return 1; }
# the worker's claims of replies: each comes with its own token, which only the claim's answer gives; cp claims, keeps
# each token by review (external id) for claim(), and prints the claimed external ids in order
CLAIMS=$(tmpf)
cp() { local out; out=$(svc "select coalesce(string_agg((e ->> 'external_id') || '=' || coalesce(e ->> 'claim', '-'), ',' order by e ->> 'external_id'), '') from jsonb_array_elements(public.zella_review_claim_posts(10)) e")
  echo "$out" | tr ',' '\n' | grep '=' >> "$CLAIMS"; echo "$out" | sed 's/=[^,]*//g'; }
live() { q "insert into public.platform_settings (key, value) values ('reviews_live', '$1'::jsonb) on conflict (key) do update set value = excluded.value" > /dev/null; }

PROD_MD5S="zella_export_left_out()=5ccd91c7ae5c29c98d1f3147a3a3729c
zella_oauth_state_issue(text,uuid,uuid,text,integer)=3c293bb1bf7ccf7dcd378e079467d1f0
zella_review_claim_fetch(integer)=dacc5e7c8b016b864e17ebbb33099704
zella_review_claim_posts(integer)=cf902679ce839cffc5ea888b39aa769f
zella_review_decide(uuid,text,text)=3abc7388988bc67c6cec125d4bee4d86
zella_review_ingest(uuid,integer,jsonb)=68a20cbc260f8672091f7f826465579b
zella_review_source_save(uuid,text,text,boolean)=66f5340d37049e59141bd049b417f0c9
zella_review_work_waiting()=2324e46734388b42d264c2b15b7d6478
zella_reviews_list(uuid,text)=e2786339cb0558569995b908ed0984e8
zella_run_schedule_group(text)=d8d204d694f2626f2ad393affcff3ac7
zella_run_scheduled_job(text)=d18b6abe08cff38711d23510e9597434"
md5s() { "${PS[@]}" -d "$1" -c "select string_agg(regexp_replace(s, '^public\.', '') || '=' || coalesce(md5(pg_get_functiondef(to_regprocedure(s))), 'missing'), E'\n' order by s collate \"C\")
  from unnest(array['public.zella_export_left_out()', 'public.zella_oauth_state_issue(text,uuid,uuid,text,integer)', 'public.zella_review_claim_fetch(integer)', 'public.zella_review_claim_posts(integer)',
   'public.zella_review_decide(uuid,text,text)', 'public.zella_review_ingest(uuid,integer,jsonb)', 'public.zella_review_source_save(uuid,text,text,boolean)',
   'public.zella_review_work_waiting()', 'public.zella_reviews_list(uuid,text)', 'public.zella_run_scheduled_job(text)', 'public.zella_run_schedule_group(text)']) s"; }
NEW_FNS="zella_google_profile_connection_gone zella_google_profile_can_connect zella_google_profile_owner_ok zella_google_profile_connection_save zella_google_profile_candidates_save
zella_google_profile_candidates zella_google_profile_link zella_google_profile_disconnect zella_google_profile_revoke_result
zella_google_profile_credentials zella_google_profile_refused zella_google_profile_expire_waiting zella_google_profile_status
zella_admin_google_profile_unlink zella_google_profile_mask_email zella_google_profile_usable zella_review_post_begin zella_google_profile_connect_check zella_review_post_release zella_review_post_result_for zella_review_ingest_for zella_review_post_not_sent zella_review_fetch_now zella_review_post_found_reply"

# ------------------------------------------------------------------ the file's own guards (copies of production)
rebuild   # MM
PROD_FP=$(fp $MM)
check "the copy is production's version of every function this file changes" "$(md5s $MM)" "$PROD_MD5S"
out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${PS[@]}" -d $MM -f "$F" 2>&1)
has "the file runs only at read committed" "$out" "ISOLATION_REQUIRED"
# a lock it needs held elsewhere stops the file after 2 seconds (lock_timeout, reviewer P3 on #267): never a long queue
# behind it on production's tables. A second session holds oauth_states (whose check the file changes); nothing changes
hold_start "lock table public.oauth_states in share mode"
out=$(timeout 30 "${PS[@]}" -d $MM -f "$F" 2>&1); has "a lock held elsewhere stops the file (lock_timeout)" "$out" "lock timeout"
hold_end rollback
check "and nothing changes" "$(md5s $MM):$("${PS[@]}" -d $MM -c "select coalesce(to_regclass('public.google_profile_connections')::text, 'none')")" "$PROD_MD5S:none"
# an archive row of this file that is already there but isn't the function's current version is refused at apply, never
# kept by "on conflict do nothing" (backend review of #267, as #291)
"${PS[@]}" -d $MM -c "insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_google_profile_sign_in', 'public.zella_review_claim_fetch(integer)', 'stale', md5('stale'))" > /dev/null
out=$(apply $MM); has "a stale archive row is refused before anything changes" "$out" "VERSION_MISMATCH"
check "and nothing is left behind by it" "$("${PS[@]}" -d $MM -c "select coalesce(to_regclass('public.google_profile_connections')::text, 'none')")" "none"
"${PS[@]}" -d $MM -c "delete from public.zella_function_archive where migration = 'zella_google_profile_sign_in'" > /dev/null
"${PS[@]}" -d $MM -c "create or replace function public.zella_review_claim_fetch(p_limit integer default 10) returns jsonb language sql security definer set search_path = public as \$\$ select '[]'::jsonb \$\$" > /dev/null
out=$(apply $MM); has "a changed function stops the file" "$out" "VERSION_MISMATCH"
check "and nothing is left behind" "$("${PS[@]}" -d $MM -c "select coalesce(to_regclass('public.google_profile_connections')::text, 'none')")" "none"
grep -q "pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0))" "$F" && grep -q "pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0))" "$RB" \
  && ok "the file and its rollback take the schema change lock" || bad "schema change lock"
# Vault: production's create_secret takes (secret, name, description, key id), the key id optional (read 25 Dec 2026). The
# file's check once named the three-argument function exactly: every test passed on a stand-in that had only that one,
# and production refused the file. The copy now has production's arguments (sql/baseline/00_supabase_stubs.sql), and the
# check takes any create_secret the file's own call works with. This copy still has the changed function from above, so
# a Vault the file accepts gets as far as that refusal; one it could not call is refused first, as something missing
vault_args() { "${PS[@]}" -d $MM -c "select coalesce(string_agg(pg_get_function_arguments(p.oid), ' | '), 'none') from pg_proc p where p.pronamespace = to_regnamespace('vault') and p.proname = 'create_secret'"; }
vault_set() { "${PS[@]}" -d $MM -c "do \$\$ declare r record; begin for r in select p.oid::regprocedure s from pg_proc p where p.pronamespace = to_regnamespace('vault') and p.proname = 'create_secret' loop execute 'drop function ' || r.s; end loop; end \$\$;
  create function vault.create_secret($1) returns uuid language sql as \$f\$ select gen_random_uuid() \$f\$" > /dev/null; }
check "the copy's Vault takes production's arguments" "$(vault_args)" "new_secret text, new_name text DEFAULT NULL::text, new_description text DEFAULT ''::text, new_key_id uuid DEFAULT NULL::uuid"
out=$(apply $MM); has "production's Vault is accepted: the file gets as far as the changed function" "$out" "is not a version this file was written for"
vault_set "new_secret text, new_name text default null, new_description text default null"
out=$(apply $MM); has "the older three-argument Vault is accepted too" "$out" "is not a version this file was written for"
for a in "new_secret text, new_name text" "new_secret text, new_name text, new_description integer" "new_secret text, new_name text, new_description text, new_key_id uuid"; do
  vault_set "$a"
  out=$(apply $MM); has "a Vault the file could not call stops it before anything changes ($a)" "$out" "something this file needs is missing"
done
check "and nothing is left behind by any of them" "$("${PS[@]}" -d $MM -c "select coalesce(to_regclass('public.google_profile_connections')::text, 'none')")" "none"

# ------------------------------------------------------------------ test data before the file (old typed-in links)
rebuild   # DB
OA=a1000000-0000-4000-8000-000000000001; AA=a1000000-0000-4000-8000-000000000002; MA=a1000000-0000-4000-8000-000000000003
SA=a1000000-0000-4000-8000-000000000004; VA=a1000000-0000-4000-8000-000000000005; OB=b1000000-0000-4000-8000-000000000001
OC=c1000000-0000-4000-8000-000000000001; ST=d1000000-0000-4000-8000-000000000001; PA=e1000000-0000-4000-8000-000000000001
PR=e1000000-0000-4000-8000-000000000002
q "insert into auth.users (id, email, email_confirmed_at) select u, 'u' || replace(u::text, '-', '') || '@example.com', now()
   from unnest(array['$OA','$AA','$MA','$SA','$VA','$OB','$OC','$ST','$PA','$PR']::uuid[]) u" > /dev/null || exit 1
A=$(q "insert into public.businesses (name, industry_id) select 'Shop A', id from public.industries where launch_state = 'launched' order by name limit 1 returning id" | head -1)
B=$(q "insert into public.businesses (name, industry_id) select 'Shop B', id from public.industries where launch_state = 'launched' order by name limit 1 returning id" | head -1)
C=$(q "insert into public.businesses (name, industry_id) select 'Shop C', id from public.industries where launch_state = 'launched' order by name limit 1 returning id" | head -1)
q "insert into public.business_members (business_id, user_id, role, status) values ('$A', '$OA', 'owner', 'active'), ('$A', '$AA', 'admin', 'active'),
   ('$A', '$MA', 'manager', 'active'), ('$A', '$SA', 'staff', 'active'), ('$A', '$VA', 'viewer', 'active'), ('$B', '$OB', 'owner', 'active'),
   ('$C', '$OC', 'owner', 'active')" > /dev/null || exit 1
q "set session_replication_role = replica; insert into public.platform_admins (user_id, role, is_active) values ('$PA', 'platform_operations', true), ('$PR', 'read_only_admin', true)" > /dev/null || exit 1
q "delete from public.platform_role_permissions where role in ('platform_operations', 'read_only_admin');
   insert into public.platform_role_permissions (role, permission) values ('platform_operations', 'integrations.manage'), ('read_only_admin', 'businesses.view')" > /dev/null || exit 1
q "insert into public.review_sources (business_id, account_id, location_id) values ('$A', '100', '500'), ('$C', '111', '900')" > /dev/null || exit 1
q "insert into public.reviews (business_id, provider, external_id, rating, body, status, reply, decided_at) values
   ('$A', 'google', 'ga1', 5, 'Great', 'approved', 'Thank you', now() - interval '1 day'),
   ('$C', 'google', 'gc1', 4, 'Good', 'approved', 'Thanks a lot', now() - interval '1 day'),
   ('$A', 'manual', 'm1', 3, 'Okay', 'drafted', null, null)" > /dev/null || exit 1

check "the read-only pre-apply check counts the old links and waiting replies" \
  "$("${PS[@]}" -d $DB -c "begin read only" -f "$HERE/pre_apply_check.sql" -c "commit")" "2|0|2|f"

# ------------------------------------------------------------------ apply
# an owner alert that fails at the apply is retried by a re-run, never lost behind its audit row (CodeAnt on #267): C's
# alert fails at the first apply (a test-only trigger, removed before the second), A's goes out
q "create function public.zgp_test_fail_c_$R() returns trigger language plpgsql as \$\$ begin raise exception 'test: alert failed'; end \$\$;
   create trigger zgp_test_fail_c_$R before insert on public.staff_notifications for each row
     when (new.business_id = '$C' and new.kind = 'google_profile_unverified') execute function public.zgp_test_fail_c_$R()" > /dev/null || exit 1
out=$(apply $DB); [ -z "$(echo "$out" | grep ERROR)" ] && ok "applies on production's copy" || { bad "apply: $(echo "$out" | grep -m1 -A3 ERROR)"; exit 1; }
check "an alert that failed at the apply is recorded as not sent: only A's owners were told" \
  "$(q "select string_agg(case business_id when '$A' then 'A' when '$C' then 'C' end || ':' || coalesce(new_data ->> 'owner_told', '-'), ',' order by business_id = '$C', id)
        from public.audit_logs where action = 'google_profile.legacy_unverified'")::$(q "select count(*) from public.staff_notifications where kind = 'google_profile_unverified'")" "A:true,C:false::1"
q "drop trigger zgp_test_fail_c_$R on public.staff_notifications; drop function public.zgp_test_fail_c_$R()" > /dev/null || exit 1
before=$(fp $DB); out=$(apply $DB); [ -z "$(echo "$out" | grep ERROR)" ] && ok "applies again" || bad "second apply: $out"
check "the second apply changes nothing" "$(fp $DB)" "$before"
# a re-run accepts only the exact pair: this file's version installed and its archived original whole (backend review of
# #267, as #291); a changed archive text, or a changed stored md5, is refused and nothing changes. Each change is undone
ASIG="public.zella_review_ingest(uuid,integer,jsonb)"; AW="migration = 'zella_google_profile_sign_in' and signature = '$ASIG'"
q "update public.zella_function_archive set definition = definition || ' ' where $AW" > /dev/null
out=$(apply $DB); has "a re-run refuses an archived original whose text changed" "$out" "VERSION_MISMATCH"
q "update public.zella_function_archive set definition = left(definition, length(definition) - 1) where $AW" > /dev/null
q "update public.zella_function_archive set definition_md5 = md5('other') where $AW" > /dev/null
out=$(apply $DB); has "a re-run refuses an archived original whose stored md5 changed" "$out" "VERSION_MISMATCH"
q "update public.zella_function_archive set definition_md5 = md5(definition) where $AW" > /dev/null
check "and neither changed anything" "$(fp $DB)" "$before"
check "the wait for disconnected replies is 7 days (D-90.3)" "$(q "select value::text from public.platform_settings where key = 'google_reply_wait_days'")" "7"

# ------------------------------------------------------------------ old typed-in links
check "old typed-in links are kept, unverified, waiting from the apply" \
  "$(q "select string_agg(location_id || ':' || verification || ':' || (connection_id is null) || ':' || (waiting_since is not null), ',' order by location_id) from public.review_sources")" \
  "500:unverified:true:true,900:unverified:true:true"
check "one audit row per old link whose owners were told, not doubled by the second apply; C's told by the re-run" \
  "$(q "select string_agg(case business_id when '$A' then 'A' when '$C' then 'C' end || ':' || count, ',' order by business_id = '$C')
        from (select business_id, count(*) from public.audit_logs where action = 'google_profile.legacy_unverified' and new_data ->> 'owner_told' = 'true' group by 1) x")" "A:1,C:1"
check "one owner alert per business with an old link" \
  "$(q "select count(*) from public.staff_notifications where kind = 'google_profile_unverified'")" "2"
# an old typed-in link can have been changed since a review came in, and a review keeps only Google's review id, so the
# file never guesses: old Google reviews keep an unknown origin (D-90.3, owner, 5 Dec 2026)
check "old Google reviews keep an unknown origin: never filled from the old link" \
  "$(q "select string_agg(external_id || ':' || coalesce(google_location_id, '-'), ',' order by external_id) from public.reviews")" "ga1:-,gc1:-,m1:-"
live true
check "old links are inert: nothing to fetch" "$(svc "select public.zella_review_claim_fetch(10)::text")" "[]"
check "old links are inert: nothing to post" "$(svc "select public.zella_review_claim_posts(10)::text")" "[]"
check "old links are inert: nothing waiting" "$(svc "select public.zella_review_work_waiting()::text")" "0"
check "the old review counts and reads are unchanged" "$(as $MA "select (public.zella_reviews_list('$A') -> 'source' ->> 'verification')")" "unverified"
has "signed-in people can no longer type Google numbers" "$(as $OA "select public.zella_review_source_save('$A', '1', '2', true)::text")" "permission denied"
has "and the function itself answers USE_GOOGLE_SIGN_IN" "$(svc "select public.zella_review_source_save('$A', '1', '2', true)::text")" "USE_GOOGLE_SIGN_IN"
live false

# ------------------------------------------------------------------ who may connect (D-90.1)
check "the business owner may connect" "$(as $OA "select public.zella_google_profile_can_connect('$A')::text")" "true"
for who in $AA $MA $SA $VA $OB $ST $PA; do
  check "not the owner of A ($who): may not connect" "$(as $who "select public.zella_google_profile_can_connect('$A')::text")" "false"
done
# an owner who hasn't set up a two step code yet may connect from a plain sign in (CodeAnt nitpick on #267)
# the harness puts AAL and the person's id into SQL text, so it takes only what they can be (CodeAnt on #267): AAL aal1 or
# aal2, the id a UUID; anything else is refused before any SQL runs. The probe would create a table as the database
# owner if it reached the DO block
PROBE="zgp_aal_probe_$R"
check "the harness refuses an AAL other than aal1 or aal2" "$(AAL=aal3 as $OA "select 1")" "ERR:BAD_AAL"
check "and one carrying SQL, before anything runs" \
  "$(AAL="aal2')::text, true); create table public.$PROBE (); --" as $OA "select 1"):$(q "select coalesce(to_regclass('public.$PROBE')::text, 'none')")" "ERR:BAD_AAL:none"
q "drop table if exists public.$PROBE" > /dev/null   # made only when the harness let the probe through
check "the harness refuses a person id that is not a UUID" "$(as "x', 'role', 'service_role" "select 1")" "ERR:BAD_SUB"
check "an owner with no two step code set up may connect at aal1" "$(AAL=aal1 as $OA "select public.zella_google_profile_can_connect('$A')::text")" "true"
q "insert into auth.mfa_factors (user_id, status) values ('$OA', 'verified')" > /dev/null
check "the owner needs the two-step sign-in" "$(AAL=aal1 as $OA "select public.zella_google_profile_can_connect('$A')::text")" "false"
has "anonymous callers can't ask" "$(anon "select public.zella_google_profile_can_connect('$A')::text")" "permission denied"
q "update public.businesses set suspended_at = now() where id = '$A'" > /dev/null
check "a suspended business can't connect" "$(as $OA "select public.zella_google_profile_can_connect('$A')::text")" "false"
# why not, for google-profile's answer: the two-step sign-in is named only to the owner of an active business
# (CodeAnt P2 on #268)
check "why: a suspended business" "$(AAL=aal1 as $OA "select public.zella_google_profile_connect_check('$A')")" "business_not_active"
q "update public.businesses set suspended_at = null where id = '$A'" > /dev/null
check "why: the owner without the two-step sign-in they set up" "$(AAL=aal1 as $OA "select public.zella_google_profile_connect_check('$A')")" "two_step_required"
check "why: the owner with it may go on" "$(as $OA "select public.zella_google_profile_connect_check('$A')")" "ok"
for who in $AA $OB $PA; do
  check "why: not the owner ($who), with or without the two-step sign-in" "$(as $who "select public.zella_google_profile_connect_check('$A')")/$(AAL=aal1 as $who "select public.zella_google_profile_connect_check('$A')")" "not_allowed/not_allowed"
done
has "anonymous callers can't ask why" "$(anon "select public.zella_google_profile_connect_check('$A')")" "permission denied"

# ------------------------------------------------------------------ the sign-in state
H1=$(printf 'a%.0s' $(seq 64)); H2=$(printf 'b%.0s' $(seq 64)); H3=$(printf 'c%.0s' $(seq 64))
check "a Google profile sign-in can be started" "$(svc "select public.zella_oauth_state_issue('$H1', '$OA', '$A', 'google_profile', 300)::text")" "true"
check "the calendar's provider can't finish it" "$(svc "select public.zella_oauth_state_consume('$H1', '$OA', '$A', 'google')::text")" "false"
check "another business can't finish it" "$(svc "select public.zella_oauth_state_consume('$H1', '$OA', '$B', 'google_profile')::text")" "false"
check "another person can't finish it" "$(svc "select public.zella_oauth_state_consume('$H1', '$AA', '$A', 'google_profile')::text")" "false"
check "the same person finishes it once" "$(svc "select public.zella_oauth_state_consume('$H1', '$OA', '$A', 'google_profile')::text")" "true"
check "a replay is refused" "$(svc "select public.zella_oauth_state_consume('$H1', '$OA', '$A', 'google_profile')::text")" "false"
svc "select public.zella_oauth_state_issue('$H2', '$OA', '$A', 'google_profile', 60)::text" > /dev/null
q "update public.oauth_states set expires_at = now() - interval '1 second' where nonce_hash = '$H2'" > /dev/null
check "an expired one is refused" "$(svc "select public.zella_oauth_state_consume('$H2', '$OA', '$A', 'google_profile')::text")" "false"
check "the calendar still starts its own" "$(svc "select public.zella_oauth_state_issue('$H3', '$OA', '$A', 'google', 300)::text")" "true"
has "signed-in people can't start one directly" "$(as $OA "select public.zella_oauth_state_issue('$H3', '$OA', '$A', 'google_profile', 300)::text")" "permission denied"

# ------------------------------------------------------------------ saving a connection (server only, owner only)
SCOPE='openid email https://www.googleapis.com/auth/business.manage'
# a finished sign-in, as google-profile makes it before saving: its state issued, then used up by the same person for
# the same business. Prints the state's hash, which the save names (CodeAnt P1 on #267)
nh() { printf '%s' "$1" | sha256sum | cut -c1-64; }
signin() { local h; h=$(nh "$1-$2-$RANDOM-$(date +%s%N)")
  svc "select public.zella_oauth_state_issue('$h', '$1', '$2', 'google_profile', 300)" > /dev/null
  svc "select public.zella_oauth_state_consume('$h', '$1', '$2', 'google_profile')" > /dev/null; echo "$h"; }
save() { local h=${7:-$(signin "$1" "$2")}; svc "select public.zella_google_profile_connection_save('$1', '$2', '$3', '$4', '$5', '$6', '$h')::text"; }
has "signed-in people can't save a connection" "$(as $OA "select public.zella_google_profile_connection_save('$OA', '$A', 's', 'a@example.com', '$SCOPE', 'test-refresh-token', '$(nh x)')::text")" "permission denied"
has "an admin of A can't connect A" "$(save $AA $A sub-admin admin.a@example.com "$SCOPE" test-refresh-token-x)" "NOT_ALLOWED"
has "the owner of B can't connect A" "$(save $OB $A sub-b owner.b@example.com "$SCOPE" test-refresh-token-x)" "NOT_ALLOWED"
has "the Business Profile scope is required" "$(save $OA $A sub-a owner.a@example.com 'openid email' test-refresh-token-x)" "SCOPE_MISSING"
# the token is saved only for the sign-in it came from: a state this person used up for this business (CodeAnt P1 on #267)
HU=$(nh "unused-$R"); svc "select public.zella_oauth_state_issue('$HU', '$OA', '$A', 'google_profile', 300)" > /dev/null
has "a sign-in whose state was never used up can't save a token" "$(save $OA $A sub-a owner.a@example.com "$SCOPE" test-refresh-token-x $HU)" "STALE_SIGN_IN"
has "nor one that was never started" "$(save $OA $A sub-a owner.a@example.com "$SCOPE" test-refresh-token-x "$(nh "never-$R")")" "STALE_SIGN_IN"
has "nor another business's sign-in" "$(save $OA $A sub-a owner.a@example.com "$SCOPE" test-refresh-token-x "$(signin $OB $B)")" "STALE_SIGN_IN"
check "nothing was saved" "$(q "select (select count(*) from public.google_profile_connections where business_id = '$A') || ':' || (select count(*) from vault.secrets where name = 'google_profile_$A')")" "0:0"
has "the owner of A connects A" "$(save $OA $A sub-a owner.a@example.com "$SCOPE" test-refresh-token-a1)" "connection_id"
check "the connection is connected, with the Google email and a hash of the Google id only" \
  "$(q "select status || '|' || google_email || '|' || (google_subject_hash = encode(sha256(convert_to('sub-a', 'UTF8')), 'hex')) || '|' || (vault_secret_name = 'google_profile_$A') from public.google_profile_connections where business_id = '$A'")" \
  "connected|owner.a@example.com|true|true"
check "the token is only in Vault" "$(q "select count(*) from vault.secrets where name = 'google_profile_$A' and secret = 'test-refresh-token-a1'")" "1"
check "no audit row holds a token or the full email" \
  "$(q "select count(*) from public.audit_logs where (coalesce(new_data::text, '') || coalesce(old_data::text, '')) ~ '(test-refresh-token|owner\.a@)'")" "0"
check "the connection is audited with a masked email" \
  "$(q "select new_data ->> 'google_email' from public.audit_logs where action = 'google_profile.connected' and business_id = '$A'")" "o***@example.com"
# CodeAnt on #268 (index.ts:228): an earlier sign-in whose token exchange finishes after a newer sign-in saved never
# replaces it. Sign-in 1 is started and used up first, sign-in 2 after it; 2 saves, then 1's late save is refused
# STALE_SIGN_IN, and the connection, its token and its Google account stay sign-in 2's
H1=$(signin $OA $A); H2=$(signin $OA $A)
has "the newer sign-in saves" "$(save $OA $A sub-a2 owner.a@example.com "$SCOPE" test-refresh-token-a2 $H2)" "connection_id"
has "an older sign-in finishing after it is refused" "$(save $OA $A sub-a1 owner.a@example.com "$SCOPE" test-refresh-token-a1-late $H1)" "STALE_SIGN_IN"
check "the newer sign-in's connection and token stay" \
  "$(q "select (google_subject_hash = encode(sha256(convert_to('sub-a2', 'UTF8')), 'hex')) || '|' || (select count(*) from vault.secrets where name = 'google_profile_$A' and secret = 'test-refresh-token-a2') from public.google_profile_connections where business_id = '$A'")" "true|1"
has "the same sign-in saving again is refused too (one save per sign-in)" "$(save $OA $A sub-a2 owner.a@example.com "$SCOPE" test-refresh-token-a2 $H2)" "STALE_SIGN_IN"
has "a sign-in started after it connects" "$(save $OA $A sub-a owner.a@example.com "$SCOPE" test-refresh-token-a1)" "connection_id"
has "signed-in people can't read the connections table" "$(as $OA "select count(*)::text from public.google_profile_connections")" "permission denied"

# ------------------------------------------------------------------ the location list (from Google, never typed)
ITEMS='[{"account_id":"100","location_id":"500","title":"Shop A","address_line":"1 Main St","google_verified":true,"google_role":"OWNER"},
 {"account_id":"100","location_id":"501","title":"Shop A2","google_verified":false,"google_role":"OWNER"},
 {"account_id":"100","location_id":"502","title":"Shop A3","google_verified":true,"google_role":"SITE_MANAGER"},
 {"account_id":"100","location_id":"503","title":"Shop A4","google_verified":true,"google_role":"MANAGER"},
 {"account_id":"x1","location_id":"504","title":"Bad","google_verified":true,"google_role":"OWNER"},
 {"account_id":"100","location_id":"505","title":"","google_verified":true,"google_role":"OWNER"}]'
# the list is saved with the Google account that fetched it (its subject), so a list from an earlier sign-in is refused
cands() { svc "select public.zella_google_profile_candidates_save('$1', '$2', \$j\$$3\$j\$::jsonb, '${4:-sub-a}')::text"; }
has "signed-in people can't save a location list" "$(as $OA "select public.zella_google_profile_candidates_save('$OA', '$A', '[]'::jsonb, 'sub-a')::text")" "permission denied"
has "an admin of A can't save A's list" "$(cands $AA $A "$ITEMS")" "NOT_ALLOWED"
has "B without a connection can't save a list" "$(cands $OB $B "$ITEMS")" "NOT_CONNECTED"
has "a list fetched with another Google account than the one now connected is refused" "$(cands $OA $A "$ITEMS" sub-other)" "STALE_SIGN_IN"
cands $OA $A "$ITEMS" > /dev/null
check "bad items are dropped (4 of 6 kept)" "$(q "select count(*) from public.google_profile_candidates where business_id = '$A'")" "4"
check "the owner sees the list, with which ones can be linked" \
  "$(as $OA "select string_agg((e ->> 'title') || ':' || (e ->> 'can_link') || ':' || coalesce(e ->> 'reason', '-'), ',' order by e ->> 'title') from jsonb_array_elements(public.zella_google_profile_candidates('$A')) e")" \
  "Shop A:true:-,Shop A2:false:not_verified,Shop A3:false:google_role,Shop A4:true:-"
# a profile somewhere else than the business is flagged, never blocked (owner review of #271): the page asks the owner
# to look before linking. Only when the business has a city; Shop A has an address without it, Shop A4 none
q "update public.businesses set city = 'Springfield', state = 'IL' where id = '$A'" > /dev/null
check "a profile whose address doesn't name the business's city is flagged, with the business's place" \
  "$(as $OA "select string_agg((e ->> 'title') || ':' || (e ->> 'other_place') || ':' || coalesce(e ->> 'business_place', '-'), ',' order by e ->> 'title') from jsonb_array_elements(public.zella_google_profile_candidates('$A')) e where e ->> 'title' in ('Shop A', 'Shop A4')")" \
  "Shop A:true:Springfield, IL,Shop A4:false:Springfield, IL"
q "update public.businesses set city = null, state = null where id = '$A'" > /dev/null
check "with no city on the business nothing is flagged" \
  "$(as $OA "select count(*)::text from jsonb_array_elements(public.zella_google_profile_candidates('$A')) e where (e ->> 'other_place')::boolean")" "0"
# CodeAnt on #271: the city is compared with the address's own parts (google-profile joins Google's address lines,
# locality, region and postal code with ", "), never as a substring: a business in York is not in New York, and a
# profile in York (any letter case or spacing) is in York
q "update public.businesses set city = 'York', state = 'PA' where id = '$A';
   update public.google_profile_candidates set address_line = case title when 'Shop A' then '1 Main St,  york , PA, 17401'
     else '5 Broad St, New York, NY, 10001' end where business_id = '$A' and title in ('Shop A', 'Shop A4')" > /dev/null
check "a business in York: a profile in New York is flagged, one in York is not (whole address parts, not a substring)" \
  "$(as $OA "select string_agg((e ->> 'title') || ':' || (e ->> 'other_place'), ',' order by e ->> 'title') from jsonb_array_elements(public.zella_google_profile_candidates('$A')) e where e ->> 'title' in ('Shop A', 'Shop A4')")" \
  "Shop A:false,Shop A4:true"
q "update public.businesses set city = null, state = null where id = '$A';
   update public.google_profile_candidates set address_line = case title when 'Shop A' then '1 Main St' end where business_id = '$A' and title in ('Shop A', 'Shop A4')" > /dev/null
check "the list carries no Google account or location numbers" \
  "$(as $OA "select count(*)::text from jsonb_array_elements(public.zella_google_profile_candidates('$A')) e where e ? 'location_id' or e ? 'account_id'")" "0"
has "an admin of A can't see it" "$(as $AA "select public.zella_google_profile_candidates('$A')::text")" "NOT_ALLOWED"
has "the owner of B can't see it" "$(as $OB "select public.zella_google_profile_candidates('$A')::text")" "NOT_ALLOWED"
cid() { q "select id from public.google_profile_candidates where business_id = '$1' and location_id = '$2'"; }
C500=$(cid $A 500); C501=$(cid $A 501); C502=$(cid $A 502); C503=$(cid $A 503)

# ------------------------------------------------------------------ linking
link() { as $1 "select public.zella_google_profile_link('$2')::text"; }
has "an admin of A can't link" "$(link $AA $C500)" "NOT_ALLOWED"
has "the owner of B can't link A's location" "$(link $OB $C500)" "NOT_ALLOWED"
has "the owner needs the two-step sign-in to link" "$(AAL=aal1 as $OA "select public.zella_google_profile_link('$C500')::text")" "MFA_REQUIRED"
has "a profile Google hasn't verified can't be linked (D-90.5)" "$(link $OA $C501)" "PROFILE_NOT_VERIFIED"
has "a site manager in Google can't link (D-90.5)" "$(link $OA $C502)" "GOOGLE_ROLE_NOT_ALLOWED"
q "update public.google_profile_candidates set expires_at = now() - interval '1 second' where id = '$C503'" > /dev/null
has "an expired choice can't be linked" "$(link $OA $C503)" "CANDIDATE_EXPIRED"
# a newer sign-in, with another Google account, while the owner's pick from the earlier list waits for the business
# lock: the pick is read again after the lock and refused, never linked under the new account (CodeAnt P2 on #267)
HZ=$(signin $OA $A)
hold_start "do \$\$ begin perform public.zella_google_profile_connection_save('$OA', '$A', 'sub-z', 'owner.a@example.com', '$SCOPE', 'test-refresh-token-z', '$HZ'); end \$\$"
CAPP="zgprof_pick_$R"; OUTF=$(tmpf)
PGAPPNAME=$CAPP link $OA $C500 > "$OUTF" 2>&1 &
BG=$!
blocked $CAPP && ok "the pick waits for the newer sign-in's business lock" || bad "the pick never waited for the lock"
hold_end commit; wait $BG
has "a pick from a list a newer sign-in replaced is refused once the lock is free" "$(cat "$OUTF")" "CANDIDATE_EXPIRED"
check "and nothing was linked" "$(q "select count(*) from public.review_sources where business_id = '$A' and verification = 'google_sign_in'")" "0"
save $OA $A sub-a owner.a@example.com "$SCOPE" test-refresh-token-a1 > /dev/null; cands $OA $A "$ITEMS" > /dev/null; C500=$(cid $A 500)
has "the owner links the verified profile" "$(link $OA $C500)" '"linked": true'
check "A's link is verified, from the connection, waiting cleared" \
  "$(q "select account_id || ':' || location_id || ':' || verification || ':' || (connection_id is not null) || ':' || (waiting_since is null) || ':' || location_title from public.review_sources where business_id = '$A'")" \
  "100:500:google_sign_in:true:true:Shop A"
check "the list is used up" "$(q "select count(*) from public.google_profile_candidates where business_id = '$A'")" "0"
check "linking is audited" "$(q "select new_data ->> 'location_id' from public.audit_logs where action = 'google_profile.linked' and business_id = '$A'")" "500"

# a location already linked to another business
save $OB $B sub-b owner.b@example.com "$SCOPE" test-refresh-token-b1 > /dev/null
cands $OB $B '[{"account_id":"200","location_id":"500","title":"Shop A again","google_verified":true,"google_role":"PRIMARY_OWNER"},{"account_id":"200","location_id":"600","title":"Shop B","google_verified":true,"google_role":"OWNER"}]' sub-b > /dev/null
has "B can't link the location A already linked" "$(link $OB "$(cid $B 500)")" "LOCATION_LINKED_ELSEWHERE"
check "and B has no link" "$(q "select count(*) from public.review_sources where business_id = '$B'")" "0"
check "the team gets an alert, and the refusal is audited" \
  "$(q "select (select count(*) from public.platform_alerts where kind = 'google_profile_linked_elsewhere') || ':' || (select count(*) from public.audit_logs where action = 'google_profile.link_refused' and business_id = '$B')")" "1:1"
check "the refusal never names A to B" "$(q "select count(*) from public.audit_logs where action = 'google_profile.link_refused' and new_data::text like '%$A%'")" "0"
has "a direct second link of one location is refused by the database" \
  "$(q "update public.review_sources set location_id = '500', verification = 'google_sign_in', connection_id = (select id from public.google_profile_connections where business_id = '$C') where business_id = '$C'" 2>&1)" "violates"
q "insert into public.google_profile_connections (business_id, google_subject_hash, status) values ('$C', repeat('d', 64), 'disconnected')" > /dev/null
has "even with C's own connection" \
  "$(q "update public.review_sources set location_id = '500', verification = 'google_sign_in', connection_id = (select id from public.google_profile_connections where business_id = '$C') where business_id = '$C'" 2>&1)" "review_sources_google_location_uq"
has "a link can't point at another business's connection" \
  "$(q "update public.review_sources set verification = 'google_sign_in', connection_id = (select id from public.google_profile_connections where business_id = '$A') where business_id = '$C'" 2>&1)" "violates foreign key"
q "delete from public.google_profile_connections where business_id = '$C'" > /dev/null
has "B links its own location" "$(link $OB "$(cid $B 600)")" '"linked": true'

# ------------------------------------------------------------------ the worker: verified, connected links only
live true
CF=$(svc "select string_agg((e ->> 'location_id') || '=' || coalesce(e ->> 'claim', '-'), ',' order by e ->> 'location_id') from jsonb_array_elements(public.zella_review_claim_fetch(10)) e")
check "only A and B are fetched, never C's old link" "$(echo "$CF" | sed 's/=[^,]*//g')" "500,600"
CFA=$(echo "$CF" | tr ',' '\n' | sed -n 's/^500=//p'); CFB=$(echo "$CF" | tr ',' '\n' | sed -n 's/^600=//p')
# the token goes only to the worker holding the claim it names (CodeAnt P2 on #267): each fetch comes with its claim
check "each fetch comes with its own claim, kept only as a hash of it and the location it was made for" "$(q "select coalesce(fetch_claim_hash = encode(sha256(convert_to('$CFA:500', 'UTF8')), 'hex'), false) || ':' || ('$CFA' <> '$CFB') from public.review_sources where business_id = '$A'")" "true:true"
# a claim names one business's row, never the batch (tenant review of #267, TEN-13): A and B were claimed in one batch
has "business B's token is refused for A's claim when both are claimed in one batch" "$(svc "select public.zella_google_profile_credentials('$B', '$CFA')::text")" "NOT_ALLOWED"
check "and B's own claim gets B's token" "$(svc "select public.zella_google_profile_credentials('$B', '$CFB') ->> 'refresh_token'")" "test-refresh-token-b1"
check "a claim that has expired is refused (tried in a transaction that is undone)" \
  "$(q "do \$\$ declare v text; begin update public.review_sources set claimed_at = claimed_at - interval '11 minutes' where business_id = '$A';
        perform set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true);
        begin v := public.zella_google_profile_credentials('$A', '$CFA')::text; exception when others then v := sqlerrm; end;
        raise exception 'R=%', v; end \$\$" 2>&1 | sed -n 's/.*R=//p')" "NOT_ALLOWED"
check "the token goes only to the worker holding the claim" "$(svc "select public.zella_google_profile_credentials('$A', '$CFA') ->> 'refresh_token'")" "test-refresh-token-a1"
has "never for a claim it doesn't hold" "$(svc "select public.zella_google_profile_credentials('$A', gen_random_uuid())::text")" "NOT_ALLOWED"
has "nor without one" "$(svc "select public.zella_google_profile_credentials('$A', null)::text")" "NOT_ALLOWED"
# with the sign-in it belongs to, which the worker names when Google refuses that token (CodeAnt on #267)
SIA=$(svc "select public.zella_google_profile_credentials('$A', '$CFA') ->> 'sign_in'")
check "the worker is told which sign-in the token is from" "$SIA" "$(q "select sign_in_id from public.google_profile_connections where business_id = '$A'")"
has "never to a business without a claim" "$(svc "select public.zella_google_profile_credentials('$C', '$CFA')::text")" "NOT_ALLOWED"
has "never to signed-in people" "$(as $OA "select public.zella_google_profile_credentials('$A', '$CFA')::text")" "permission denied"
# a fetch started for one profile that finishes after the owner linked another is refused: its claim is bound to the
# location it was made for, so its reviews are never filed under the new profile (CodeAnt nitpick on #267). The relink
# is held open in a second session until the late result is seen waiting for the link's row lock, then committed
BITEMS='[{"account_id":"200","location_id":"600","title":"Shop B","google_verified":true,"google_role":"OWNER"},{"account_id":"200","location_id":"601","title":"Shop B2","google_verified":true,"google_role":"OWNER"}]'
cands $OB $B "$BITEMS" sub-b > /dev/null
hold_start "do \$\$ begin perform set_config('request.jwt.claims', json_build_object('sub', '$OB', 'role', 'authenticated', 'aal', 'aal2')::text, true);
   set local role authenticated; perform public.zella_google_profile_link('$(cid $B 601)'); reset role; end \$\$"
CAPP="zgprof_fetch_$R"; OUTF=$(tmpf)
PGAPPNAME=$CAPP svc "select public.zella_review_ingest_for('$B', '$CFB', 200, '[{\"external_id\":\"gb1\",\"name\":\"accounts/200/locations/600/reviews/gb1\",\"rating\":5}]'::jsonb, null)::text" > "$OUTF" 2>&1 &
BGF=$!
blocked $CAPP && ok "a fetch's late result waits for the relink in progress" || bad "the late result never waited for the relink's lock"
hold_end commit; wait $BGF
has "a fetch made for the profile linked before is refused once the other profile is linked" "$(cat "$OUTF")" '"reason": "not_claimed"'
check "none of its reviews came in, under either profile" "$(q "select count(*) from public.reviews where business_id = '$B'")" "0"
check "the relink stands" "$(q "select location_id from public.review_sources where business_id = '$B'")" "601"
# B back on its own profile, its fetch claimed again as before
cands $OB $B "$BITEMS" sub-b > /dev/null; link $OB "$(cid $B 600)" > /dev/null
CFB=$(svc "select string_agg(e ->> 'claim', ',') from jsonb_array_elements(public.zella_review_claim_fetch(10)) e where e ->> 'location_id' = '600'")
check "B is linked to its own profile again, with a new claim" "$(q "select location_id from public.review_sources where business_id = '$B'"):$([ -n "$CFB" ] && echo claimed)" "600:claimed"
# the old call without a claim can't bring reviews in for anyone (CodeAnt nitpick on #267)
check "reviews never come in without the fetch claim they were fetched under" \
  "$(svc "select public.zella_review_ingest('$A', 200, '[{\"external_id\":\"gax\",\"rating\":5}]'::jsonb) ->> 'reason'"):$(q "select count(*) from public.reviews where external_id = 'gax'")" "claim_required:0"
has "a result needs a claim" "$(svc "select public.zella_review_ingest_for('$A', null, 200, '[]'::jsonb, null)::text")" "BAD_REQUEST"
check "never for a claim the worker doesn't hold" "$(svc "select public.zella_review_ingest_for('$A', gen_random_uuid(), 200, '[]'::jsonb, null) ->> 'reason'")" "not_claimed"
has "never for signed-in people" "$(as $OA "select public.zella_review_ingest_for('$A', '$CFA', 200, '[]'::jsonb, null)::text")" "permission denied"
check "ingest keeps the location for new reviews" \
  "$(svc "select public.zella_review_ingest_for('$A', '$CFA', 200, '[{\"external_id\":\"ga2\",\"name\":\"accounts/100/locations/500/reviews/ga2\",\"rating\":5},{\"external_id\":\"ga3\",\"name\":\"accounts/100/locations/500/reviews/ga3\",\"rating\":4},{\"external_id\":\"ga4\",\"name\":\"accounts/100/locations/500/reviews/ga4\",\"rating\":2}]'::jsonb, null) ->> 'new'")" "3"
has "once its fetch is reported, A's worker no longer gets the token" "$(svc "select public.zella_google_profile_credentials('$A', '$CFA')::text")" "NOT_ALLOWED"
# paging (CodeAnt on #270, backend review): each fetch starts from the newest reviews and pages back only until it meets
# reviews already read. The database keeps the newest update time it has read for the link (fetch_seen_until, only
# from reviews kept, never lowered, never set by a failed fetch) and hands it to the next fetch. Tried in a transaction
# that is undone
check "the newest update time read is kept, never lowered or set by a failure, and handed to the next fetch" \
  "$(q "do \$\$ declare k uuid; c jsonb; r text := ''; t record; begin perform set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true);
        for t in select * from (values
            (200, '[{\"external_id\":\"gs1\",\"name\":\"accounts/100/locations/500/reviews/gs1\",\"rating\":5,\"update_time\":\"2026-11-01T10:00:00Z\"},
                   {\"external_id\":\"gs2\",\"name\":\"accounts/100/locations/500/reviews/gs2\",\"rating\":4,\"update_time\":\"2026-11-03T10:00:00.5Z\"},
                   {\"external_id\":\"gs3\",\"name\":\"accounts/200/locations/600/reviews/gs3\",\"rating\":4,\"update_time\":\"2026-12-01T10:00:00Z\"},
                   {\"external_id\":\"gs4\",\"name\":\"accounts/100/locations/500/reviews/gs4\",\"rating\":4,\"update_time\":\"soon\"}]'::jsonb),
            (200, '[{\"external_id\":\"gs5\",\"name\":\"accounts/100/locations/500/reviews/gs5\",\"rating\":5,\"update_time\":\"2026-10-01T10:00:00Z\"}]'::jsonb),
            (503, null)) x(st, it) loop
          k := gen_random_uuid();
          update public.review_sources set claimed_at = now(), fetch_claim_hash = encode(sha256(convert_to(k::text || ':' || location_id, 'UTF8')), 'hex') where business_id = '$A';
          perform public.zella_review_ingest_for('$A', k, t.st, t.it, null);
          r := r || (select coalesce((fetch_seen_until = '2026-11-03T10:00:00.5Z')::text, 'none') from public.review_sources where business_id = '$A') || ',';
        end loop;
        update public.review_sources set next_fetch_at = now() where business_id = '$A';
        c := public.zella_review_claim_fetch(10);
        raise exception 'R=%', r || coalesce((select ((e ->> 'seen_until')::timestamptz = '2026-11-03T10:00:00.5Z')::text from jsonb_array_elements(c) e where e ->> 'business_id' = '$A'), 'none'); end \$\$" 2>&1 | sed -n 's/.*R=//p')" \
  "true,true,true,true"
# the safety-net poll is hourly (owner: reviews are picked up when they arrive; Google's push notifications are decided,
# not built, and this poll stays as the safety net): a fetch is due again within the hour, also after a failure
check "a fetch is due again within the hour, after a success or a failure" \
  "$(q "do \$\$ declare k uuid; r text; begin perform set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true);
        k := gen_random_uuid(); update public.review_sources set claimed_at = now(), fetch_claim_hash = encode(sha256(convert_to(k::text || ':' || location_id, 'UTF8')), 'hex') where business_id = '$A';
        perform public.zella_review_ingest_for('$A', k, 200, '[]'::jsonb, null);
        r := (select (next_fetch_at = now() + interval '1 hour')::text from public.review_sources where business_id = '$A');
        update public.review_sources set consecutive_failures = 3 where business_id = '$A';
        k := gen_random_uuid(); update public.review_sources set claimed_at = now(), fetch_claim_hash = encode(sha256(convert_to(k::text || ':' || location_id, 'UTF8')), 'hex') where business_id = '$A';
        perform public.zella_review_ingest_for('$A', k, 503, null, null);
        raise exception 'R=%', r || ':' || (select (next_fetch_at <= now() + interval '1 hour')::text from public.review_sources where business_id = '$A'); end \$\$" 2>&1 | sed -n 's/.*R=//p')" "true:true"
# a regular fetch that fills its 4 pages before it meets the reviews already read never skips the rest (owner P3 on #270):
# what was read stays as it was, the fetch is due again at once and carries on from where it stopped (resume_token); once
# it meets them, the newest update time of the whole sweep is kept. A first link's backfill ends at its 4 pages. An
# expired resume token starts again from the newest, never counted as a failure. Tried in transactions that are undone
check "a regular fetch that stopped early carries on from where it stopped, then keeps the newest it read" \
  "$(q "do \$\$ declare k uuid; c jsonb; r text := ''; begin perform set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true);
        update public.review_sources set fetch_seen_until = '2026-11-01T00:00:00Z', fetch_resume_token = null, fetch_resume_mark = null where business_id = '$A';
        k := gen_random_uuid(); update public.review_sources set claimed_at = now(), fetch_claim_hash = encode(sha256(convert_to(k::text || ':' || location_id, 'UTF8')), 'hex') where business_id = '$A';
        perform public.zella_review_ingest_for('$A', k, 200, '[{\"external_id\":\"gr1\",\"name\":\"accounts/100/locations/500/reviews/gr1\",\"rating\":5,\"update_time\":\"2026-12-01T10:00:00Z\"}]'::jsonb, 'resume-1');
        r := (select (fetch_seen_until = '2026-11-01T00:00:00Z') || ':' || coalesce(fetch_resume_token, '-') || ':' || (next_fetch_at <= now()) from public.review_sources where business_id = '$A');
        c := public.zella_review_claim_fetch(10);
        r := r || ':' || coalesce((select e ->> 'resume_token' from jsonb_array_elements(c) e where e ->> 'business_id' = '$A'), 'none');
        k := gen_random_uuid(); update public.review_sources set claimed_at = now(), fetch_claim_hash = encode(sha256(convert_to(k::text || ':' || location_id, 'UTF8')), 'hex') where business_id = '$A';
        perform public.zella_review_ingest_for('$A', k, 200, '[{\"external_id\":\"gr2\",\"name\":\"accounts/100/locations/500/reviews/gr2\",\"rating\":5,\"update_time\":\"2026-11-15T10:00:00Z\"}]'::jsonb, null);
        raise exception 'R=%', r || ':' || (select (fetch_seen_until = '2026-12-01T10:00:00Z') || ':' || coalesce(fetch_resume_token, '-') || ':' || (fetch_resume_mark is null)
          from public.review_sources where business_id = '$A'); end \$\$" 2>&1 | sed -n 's/.*R=//p')" "true:resume-1:true:resume-1:true:-:true"
check "a first link's backfill ends at its 4 pages: the newest read is kept, nothing to carry on" \
  "$(q "do \$\$ declare k uuid; begin perform set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true);
        update public.review_sources set fetch_seen_until = null, fetch_resume_token = null, fetch_resume_mark = null where business_id = '$A';
        k := gen_random_uuid(); update public.review_sources set claimed_at = now(), fetch_claim_hash = encode(sha256(convert_to(k::text || ':' || location_id, 'UTF8')), 'hex') where business_id = '$A';
        perform public.zella_review_ingest_for('$A', k, 200, '[{\"external_id\":\"gr1\",\"name\":\"accounts/100/locations/500/reviews/gr1\",\"rating\":5,\"update_time\":\"2026-12-01T10:00:00Z\"}]'::jsonb, 'resume-b');
        raise exception 'R=%', (select (fetch_seen_until = '2026-12-01T10:00:00Z') || ':' || coalesce(fetch_resume_token, '-') || ':' || (next_fetch_at = now() + interval '1 hour')
          from public.review_sources where business_id = '$A'); end \$\$" 2>&1 | sed -n 's/.*R=//p')" "true:-:true"
# a page token Google keeps refusing (every sweep stops early, then 4xx) never loops uncounted (backend review of #270): the
# first refusal restarts from the newest; another before a sweep completes counts as a failure. Tried in a transaction
# that is undone
check "a page token refused again before a sweep completes counts as a failure" \
  "$(q "do \$\$ declare k uuid; v1 jsonb; v2 jsonb; begin perform set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true);
        update public.review_sources set fetch_seen_until = '2026-11-01T00:00:00Z', fetch_resume_token = 'resume-old', fetch_resume_mark = null, fetch_restarted_at = null, consecutive_failures = 0 where business_id = '$A';
        k := gen_random_uuid(); update public.review_sources set claimed_at = now(), fetch_claim_hash = encode(sha256(convert_to(k::text || ':' || location_id, 'UTF8')), 'hex') where business_id = '$A';
        v1 := public.zella_review_ingest_for('$A', k, 400, null, null);
        k := gen_random_uuid(); update public.review_sources set claimed_at = now(), fetch_claim_hash = encode(sha256(convert_to(k::text || ':' || location_id, 'UTF8')), 'hex') where business_id = '$A';
        perform public.zella_review_ingest_for('$A', k, 200, '[]'::jsonb, 'resume-again');
        k := gen_random_uuid(); update public.review_sources set claimed_at = now(), fetch_claim_hash = encode(sha256(convert_to(k::text || ':' || location_id, 'UTF8')), 'hex') where business_id = '$A';
        v2 := public.zella_review_ingest_for('$A', k, 400, null, null);
        raise exception 'R=%', (v1 ->> 'reason') || ':' || (v2 ->> 'reason') || ':' || (select consecutive_failures || ':' || coalesce(fetch_resume_token, '-')
          from public.review_sources where business_id = '$A'); end \$\$" 2>&1 | sed -n 's/.*R=//p')" "restart:fetch_failed:1:-"
# a backlog over 4 pages with a resume token Google always refuses: each fresh sweep stops early and stores a token, each
# resume is refused. Only a completed sweep resets the failure count, so this reaches the 5-failure stop and the owners
# are told, never repeating every 15 minutes uncounted (backend review of #270). Tried in a transaction that is undone
check "a resume token Google always refuses, under a backlog that never completes, reaches the 5-failure stop" \
  "$(q "do \$\$ declare k uuid; begin perform set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true);
        update public.review_sources set status = 'active', fetch_seen_until = '2026-11-01T00:00:00Z', fetch_resume_token = null, fetch_resume_mark = null,
               fetch_restarted_at = null, consecutive_failures = 0, last_error = null where business_id = '$A';
        for i in 1..6 loop
          k := gen_random_uuid(); update public.review_sources set claimed_at = now(), fetch_claim_hash = encode(sha256(convert_to(k::text || ':' || location_id, 'UTF8')), 'hex') where business_id = '$A';
          perform public.zella_review_ingest_for('$A', k, 200, '[]'::jsonb, 'resume-' || i);
          k := gen_random_uuid(); update public.review_sources set claimed_at = now(), fetch_claim_hash = encode(sha256(convert_to(k::text || ':' || location_id, 'UTF8')), 'hex') where business_id = '$A';
          perform public.zella_review_ingest_for('$A', k, 400, null, null);
        end loop;
        raise exception 'R=%', (select status || ':' || consecutive_failures from public.review_sources where business_id = '$A')
          || ':' || (select count(*) from public.staff_notifications where business_id = '$A' and kind = 'reviews_disconnected'); end \$\$" 2>&1 | sed -n 's/.*R=//p')" "error:5:1"
check "a sweep that completes forgets the refusal" \
  "$(q "do \$\$ declare k uuid; begin perform set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true);
        update public.review_sources set fetch_seen_until = '2026-11-01T00:00:00Z', fetch_resume_token = null, fetch_restarted_at = now() where business_id = '$A';
        k := gen_random_uuid(); update public.review_sources set claimed_at = now(), fetch_claim_hash = encode(sha256(convert_to(k::text || ':' || location_id, 'UTF8')), 'hex') where business_id = '$A';
        perform public.zella_review_ingest_for('$A', k, 200, '[]'::jsonb, null);
        raise exception 'R=%', (select (fetch_restarted_at is null)::text from public.review_sources where business_id = '$A'); end \$\$" 2>&1 | sed -n 's/.*R=//p')" "true"
check "an expired resume token starts again from the newest, never counted as a failure" \
  "$(q "do \$\$ declare k uuid; v jsonb; begin perform set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true);
        update public.review_sources set fetch_seen_until = '2026-11-01T00:00:00Z', fetch_resume_token = 'resume-old', fetch_resume_mark = '2026-12-01T10:00:00Z', consecutive_failures = 0 where business_id = '$A';
        k := gen_random_uuid(); update public.review_sources set claimed_at = now(), fetch_claim_hash = encode(sha256(convert_to(k::text || ':' || location_id, 'UTF8')), 'hex') where business_id = '$A';
        v := public.zella_review_ingest_for('$A', k, 400, null, null);
        raise exception 'R=%', (v ->> 'reason') || ':' || (select consecutive_failures || ':' || coalesce(fetch_resume_token, '-') || ':' || (fetch_resume_mark is null) || ':' || (next_fetch_at <= now())
          || ':' || (fetch_seen_until = '2026-11-01T00:00:00Z') from public.review_sources where business_id = '$A'); end \$\$" 2>&1 | sed -n 's/.*R=//p')" "restart:0:-:true:true:true"
# the push handler (Google's NEW_REVIEW notifications, decided, not built) will ask for one location's fetch now
check "the server can ask for a linked location's fetch now" \
  "$(q "do \$\$ declare v text; begin perform set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true);
        update public.review_sources set next_fetch_at = now() + interval '1 hour' where business_id = '$A';
        v := public.zella_review_fetch_now('$A');
        raise exception 'R=%', v || ':' || (select (next_fetch_at <= now())::text from public.review_sources where business_id = '$A') || ':' || public.zella_review_fetch_now('$C'); end \$\$" 2>&1 | sed -n 's/.*R=//p')" "due:true:not_linked"
has "never for signed-in people" "$(as $OA "select public.zella_review_fetch_now('$A')")" "permission denied"
check "with A's location" "$(q "select string_agg(google_location_id, ',' order by external_id) from public.reviews where external_id in ('ga2', 'ga3', 'ga4')")" "500,500,500"
# even holding a claim (made here directly; the worker is never given one for it)
KC=$(q "select gen_random_uuid()"); q "update public.review_sources set claimed_at = now(), fetch_claim_hash = encode(sha256(convert_to('$KC:' || location_id, 'UTF8')), 'hex') where business_id = '$C'" > /dev/null
check "an old typed-in link can't ingest" "$(svc "select public.zella_review_ingest_for('$C', '$KC', 200, '[{\"external_id\":\"gc2\",\"name\":\"accounts/111/locations/900/reviews/gc2\",\"rating\":5}]'::jsonb, null) ->> 'reason'")" "not_verified"
check "nothing came in for C" "$(q "select count(*) from public.reviews where business_id = '$C'")" "1"
check "a reply approved before the apply is never posted, even to the profile linked now: its origin is unknown (D-90.3)" \
  "$(svc "select public.zella_review_claim_posts(10)::text")" "[]"
check "linking did not mark it as for another profile; it waits" \
  "$(q "select status || ':' || coalesce(post_error, '-') from public.reviews where external_id = 'ga1'")" "approved:-"
GA2=$(q "select id from public.reviews where external_id = 'ga2'"); GA3=$(q "select id from public.reviews where external_id = 'ga3'"); GA4=$(q "select id from public.reviews where external_id = 'ga4'")
check "approving says it will post" "$(as $MA "select public.zella_review_decide('$GA2', 'approve', 'Thanks so much')")" "will_post"
# five failed fetches in a row stop the link ("error": nothing is fetched or posted until the owner links a profile
# again). An approved reply then waits as for a disconnected link, from the fifth failure, and after the wait is marked
# google_disconnected; never left approved for ever, neither posted nor marked (CodeAnt on #267, D-90.3). Tried in
# transactions that are undone
check "a link stopped after five failed fetches is not usable: its approved reply waits, and is marked after the wait" \
  "$(q "do \$\$ declare w text; begin perform set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true);
        update public.review_sources set status = 'error', consecutive_failures = 5, waiting_since = now() - interval '8 days' where business_id = '$A';
        -- approved before the link stopped: the wait runs from the later of the two (CodeAnt on #267)
        update public.reviews set decided_at = now() - interval '9 days' where business_id = '$A' and status = 'approved';
        w := coalesce(public.zella_google_profile_usable('$A'), 'none') || ':' || public.zella_google_profile_expire_waiting();
        raise exception 'R=%', w || ':' || (select status || ':' || coalesce(post_error, '-') from public.reviews where id = '$GA2'); end \$\$" 2>&1 | sed -n 's/.*R=//p')" \
  "none:2:failed:google_disconnected"
check "the fifth failed fetch stops the link and starts the wait; nothing is posted meanwhile" \
  "$(q "do \$\$ declare k uuid := gen_random_uuid(); v jsonb; begin perform set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true);
        update public.review_sources set consecutive_failures = 4, claimed_at = now(), fetch_claim_hash = encode(sha256(convert_to(k::text || ':' || location_id, 'UTF8')), 'hex') where business_id = '$A';
        v := public.zella_review_ingest_for('$A', k, 503, null, null);
        raise exception 'R=%', (v ->> 'reason') || ':' || (select status || ':' || (waiting_since = now()) from public.review_sources where business_id = '$A')
          || ':' || coalesce((select string_agg(e ->> 'external_id', ',') from jsonb_array_elements(public.zella_review_claim_posts(10)) e), 'none')
          || ':' || (select public.zella_google_profile_status('$A') ->> 'waiting'
                       from (select set_config('request.jwt.claims', json_build_object('sub', '$OA', 'role', 'authenticated', 'aal', 'aal2')::text, true)) x); end \$\$" 2>&1 | sed -n 's/.*R=//p')" \
  "fetch_failed:error:true:none:2"
# the page promises a post only for a review from the profile linked and connected now (CodeAnt P2 on #271)
GA1=$(q "select id from public.reviews where external_id = 'ga1'")
check "the list says which reviews came from the profile linked now" \
  "$(as $OA "select string_agg((e ->> 'id' = '$GA2')::text || ':' || (e ->> 'origin_linked'), ',' order by e ->> 'id' = '$GA2') from jsonb_array_elements(public.zella_reviews_list('$A') -> 'reviews') e where e ->> 'id' in ('$GA1', '$GA2')")" \
  "false:false,true:true"
check "a review of unknown origin is never said to be from another profile" \
  "$(as $OA "select e ->> 'origin_other_profile' from jsonb_array_elements(public.zella_reviews_list('$A') -> 'reviews') e where e ->> 'id' = '$GA1'")" "false"

# ------------------------------------------------------------------ a refused token
ATT=$(q "select post_attempts from public.reviews where id = '$GA2'")
check "the worker claims the approved reply" "$(cp)" "ga2"
has "a refusal must name the sign-in its token is from" "$(svc "select public.zella_google_profile_refused('$A', 'invalid_grant', null)")" "BAD_REQUEST"
check "Google refusing the token marks the connection" "$(svc "select public.zella_google_profile_refused('$A', 'invalid_grant', '$SIA')")" "needs_reconnect"
check "a reply claimed when Google refused goes back to approved, its attempt given back (never failed by a refusal)" \
  "$(q "select status || ':' || (post_attempts = $ATT) from public.reviews where id = '$GA2'")" "approved:true"
svc "select public.zella_google_profile_refused('$A', 'invalid_grant', '$SIA')" > /dev/null
check "the owners are told once" "$(q "select count(*) from public.staff_notifications where business_id = '$A' and kind = 'google_profile_needs_reconnect'")" "1"
check "nothing is posted or fetched for A" "$(svc "select public.zella_review_claim_posts(10)::text || public.zella_review_claim_fetch(10)::text")" "[][]"
check "the approved reply waits" "$(q "select status from public.reviews where id = '$GA2'")" "approved"
check "and approving now says it waits" "$(as $MA "select public.zella_review_decide('$GA3', 'approve', 'Thank you')")" "waiting_for_google"
has "a token for a refused connection is never handed out" "$(svc "select public.zella_google_profile_credentials('$A', '$CFA')::text")" "NOT_ALLOWED"
has "an unknown reason is refused" "$(svc "select public.zella_google_profile_refused('$A', 'whatever', '$SIA')")" "BAD_REQUEST"

# ------------------------------------------------------------------ reconnecting the same profile (D-90.3)
save $OA $A sub-a owner.a@example.com "$SCOPE" test-refresh-token-a2 > /dev/null
check "signing in again needs the profile picked again" "$(q "select verification from public.review_sources where business_id = '$A'")" "unverified"
check "the Vault secret holds the new token" "$(q "select secret from vault.secrets where name = 'google_profile_$A'")" "test-refresh-token-a2"
cands $OA $A "$ITEMS" > /dev/null
q "update public.review_sources set fetch_seen_until = now(), fetch_resume_token = 'resume-x', fetch_resume_mark = now() where business_id = '$A'" > /dev/null
link $OA "$(cid $A 500)" > /dev/null
check "linking again reads the profile's reviews afresh (nothing known yet)" "$(q "select coalesce(fetch_seen_until::text, '-') || coalesce(fetch_resume_token, '-') || coalesce(fetch_resume_mark::text, '-') from public.review_sources where business_id = '$A'")" "---"
# Google's late refusal of the token from before reconnecting says nothing about the new one (CodeAnt on #267)
check "a refusal for the earlier sign-in's token changes nothing" "$(svc "select public.zella_google_profile_refused('$A', 'invalid_grant', '$SIA')")" "stale"
check "the new connection stays connected" "$(q "select status from public.google_profile_connections where business_id = '$A'")" "connected"
SIA_OLD=$SIA; SIA=$(q "select sign_in_id from public.google_profile_connections where business_id = '$A'")
check "the same profile again: the waiting replies post" \
  "$(cp)" "ga2,ga3"
# the final check just before the worker calls Google (the dispatch boundary, ARC-4)
# the worker names the claim it holds (CodeAnt P2 on #267): a worker with an earlier claim of a reclaimed reply never goes
claim() { local x; x=$(q "select external_id from public.reviews where id = '$1'"); grep "^$x=" "$CLAIMS" | tail -1 | cut -d= -f2; }
# the worker also names the sign-in its access token is from (CodeAnt P2 on #270); by default the connection's current one
sgn() { q "select c.sign_in_id from public.reviews r join public.google_profile_connections c on c.business_id = r.business_id where r.id = '$1'"; }
pb() { svc "select public.zella_review_post_begin('$1', '${2:-$(claim $1)}', '${PSIGN:-$(sgn $1)}')${3:-::text}"; }
OLD=$(claim $GA2); q "update public.reviews set post_claimed_at = now() - interval '16 minutes' where id = '$GA2'" > /dev/null
cp > /dev/null; R2=$(claim $GA2)
check "a claim the worker lost is taken again, and comes with its own new claim" "$(q "select coalesce(post_claim_hash = encode(sha256(convert_to('$R2', 'UTF8')), 'hex'), false) || ':' || ('$R2' <> '$OLD') from public.reviews where id = '$GA2'")" "true:true"
check "the worker with the earlier claim never passes the final check" "$(pb $GA2 "$OLD")" '{"go": false, "reason": "not_claimed"}'
check "and the reply stays claimed by the newer worker" "$(q "select status || ':' || (post_claim_hash = encode(sha256(convert_to('$R2', 'UTF8')), 'hex')) from public.reviews where id = '$GA2'")" "posting:true"
# a worker that stops before its final check (a refused sign-in the database found stale, CodeAnt on #270) gives its claim
# back with the attempt returned; one past the final check may be at Google and keeps it
rel() { svc "select public.zella_review_post_release('$1', '${2:-$(claim $1)}')"; }
ATT3=$(q "select post_attempts from public.reviews where id = '$GA3'")
check "a release names the claim it holds" "$(rel $GA3 "$OLD")" "not_claimed"
check "the worker gives its claim back" "$(rel $GA3)" "released"
check "the reply is approved again, the attempt returned" "$(q "select status || ':' || (post_attempts = $ATT3 - 1) || ':' || (post_claimed_at is null) from public.reviews where id = '$GA3'")" "approved:true:true"
check "and is claimed again" "$(cp)" "ga3"
# a worker that could not get an access token from Google (its token endpoint failed, not a refused sign-in) sent nothing
# and says so for its own claim: the attempt counts, the reply is approved for a retry, and after 5 it is failed with the
# owners told, never left in "posting" to be claimed again every 15 minutes (CodeAnt on #270). Tried in a transaction
# that is undone
# the key the database would not give (a missing Vault secret, an error each time) counts the attempt too, so it ends
# after 5 with the owners told instead of being given back and claimed again every minute (backend review of #270)
check "a reply whose key or token could not be had is retried, and failed after 5 attempts" \
  "$(q "do \$\$ declare c jsonb; k uuid; z uuid; r text := ''; begin perform set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true);
        insert into public.reviews (business_id, provider, external_id, rating, body, status, reply, decided_at, google_location_id)
        values ('$A', 'google', 'gz1', 5, 'Fine', 'approved', 'Thanks', now(), '500') returning id into z;
        for i in 1..5 loop
          c := public.zella_review_claim_posts(10);
          select (e ->> 'claim')::uuid into k from jsonb_array_elements(c) e where e ->> 'external_id' = 'gz1';
          if i = 1 then r := r || public.zella_review_post_not_sent(z, gen_random_uuid(), 'token', 503) || ','; end if;
          r := r || coalesce(public.zella_review_post_not_sent(z, k, case when i % 2 = 0 then 'key' else 'token' end, 503), 'none') || ',';
        end loop;
        raise exception 'R=%', r || (select status || ':' || post_attempts || ':' || post_error from public.reviews where id = z)
          || ':' || (select count(*) from public.staff_notifications where business_id = '$A' and kind = 'review_reply_failed'); end \$\$" 2>&1 | sed -n 's/.*R=//p')" \
  "not_claimed,will_retry,will_retry,will_retry,will_retry,failed,failed:5:Google didn't give Zella Voice access to post it (it answered 503).:1"
has "never for signed-in people" "$(as $OA "select public.zella_review_post_not_sent('$GA3', gen_random_uuid(), 'key', null)")" "permission denied"
# before posting, the worker reads the review again on Google (owner P3 on #270): one that already has a reply is never
# posted over. Ours (the approved words, from an earlier try whose answer was lost) is recorded as posted; anyone else's
# (the owner answered on Google) as replied elsewhere, with their words. Only for the worker's own claim, before the
# final check. Tried in a transaction that is undone
check "a review that already has a reply on Google is not posted: ours is posted, the owner's is replied elsewhere" \
  "$(q "do \$\$ declare c jsonb; k3 uuid; k4 uuid; z3 uuid; z4 uuid; r text; begin perform set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true);
        insert into public.reviews (business_id, provider, external_id, rating, body, status, reply, decided_at, google_location_id)
        values ('$A', 'google', 'gz3', 5, 'Fine', 'approved', 'Thanks', now(), '500') returning id into z3;
        insert into public.reviews (business_id, provider, external_id, rating, body, status, reply, decided_at, google_location_id)
        values ('$A', 'google', 'gz4', 5, 'Fine', 'approved', 'Thanks', now(), '500') returning id into z4;
        c := public.zella_review_claim_posts(10);
        select (e ->> 'claim')::uuid into k3 from jsonb_array_elements(c) e where e ->> 'external_id' = 'gz3';
        select (e ->> 'claim')::uuid into k4 from jsonb_array_elements(c) e where e ->> 'external_id' = 'gz4';
        r := public.zella_review_post_found_reply(z3, gen_random_uuid(), 'accounts/100/locations/500/reviews/gz3', 'Owner wrote this') || ',';
        -- Google's answer must name this review of this location (tenant review of #270): another review's, or this
        -- review of another location, is refused and changes nothing
        r := r || public.zella_review_post_found_reply(z3, k3, 'accounts/100/locations/500/reviews/gz4', 'Other words') || ',';
        r := r || public.zella_review_post_found_reply(z3, k3, 'accounts/200/locations/600/reviews/gz3', 'Other words') || ',';
        r := r || public.zella_review_post_found_reply(z3, k3, 'accounts/999/locations/500/reviews/gz3', 'Other words') || ',';
        r := r || (select status || '/' || coalesce(existing_reply, '-') from public.reviews where id = z3) || ',';
        -- our own words as Google gives them back (other line endings, spaces) are ours: posted, never replied elsewhere
        update public.reviews set reply = e'Thanks so much,\\nsee you soon' where id = z4;
        r := r || public.zella_review_post_found_reply(z3, k3, 'accounts/100/locations/500/reviews/gz3', 'Owner wrote this') || ',' || public.zella_review_post_found_reply(z4, k4, 'accounts/100/locations/500/reviews/gz4', e'  Thanks so much,\\r\\n see  you soon ');
        raise exception 'R=%', r || ':' || (select string_agg(status || '/' || replace(coalesce(existing_reply, '-'), e'\\n', '|') || '/' || (post_claimed_at is null), ',' order by external_id)
          from public.reviews where id in (z3, z4)); end \$\$" 2>&1 | sed -n 's/.*R=//p')" \
  "not_claimed,wrong_review,wrong_review,wrong_review,posting/-,replied_elsewhere,posted:replied_elsewhere/Owner wrote this/true,posted/Thanks so much,|see you soon/true"
has "never for signed-in people" "$(as $OA "select public.zella_review_post_found_reply('$GA3', gen_random_uuid(), 'x', 'x')")" "permission denied"
check "a review that could not be read again says so in the owner's words" \
  "$(q "do \$\$ declare c jsonb; k uuid; z uuid; v text; begin perform set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true);
        insert into public.reviews (business_id, provider, external_id, rating, body, status, reply, decided_at, google_location_id)
        values ('$A', 'google', 'gz5', 5, 'Fine', 'approved', 'Thanks', now(), '500') returning id into z;
        c := public.zella_review_claim_posts(10);
        select (e ->> 'claim')::uuid into k from jsonb_array_elements(c) e where e ->> 'external_id' = 'gz5';
        v := public.zella_review_post_not_sent(z, k, 'review', 500);
        raise exception 'R=%', v || ':' || (select post_error from public.reviews where id = z); end \$\$" 2>&1 | sed -n 's/.*R=//p')" \
  "will_retry:Zella Voice couldn't check the review on Google before posting (it answered 500)."
has "the step that failed is named" "$(svc "select public.zella_review_post_not_sent('$GA3', gen_random_uuid(), 'other', 503)")" "BAD_REQUEST"
check "a key that could not be had says so in the owner's words" \
  "$(q "do \$\$ declare c jsonb; k uuid; z uuid; v text; begin perform set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true);
        insert into public.reviews (business_id, provider, external_id, rating, body, status, reply, decided_at, google_location_id)
        values ('$A', 'google', 'gz2', 5, 'Fine', 'approved', 'Thanks', now(), '500') returning id into z;
        c := public.zella_review_claim_posts(10);
        select (e ->> 'claim')::uuid into k from jsonb_array_elements(c) e where e ->> 'external_id' = 'gz2';
        v := public.zella_review_post_not_sent(z, k, 'key', null);   -- its own statement: the read below sees what it did
        raise exception 'R=%', v || ':' || (select status || ':' || post_error from public.reviews where id = z); end \$\$" 2>&1 | sed -n 's/.*R=//p')" \
  "will_retry:approved:Zella Voice couldn't use this business's Google sign-in to post it."
has "never for signed-in people" "$(as $OA "select public.zella_review_post_release('$GA3', gen_random_uuid())")" "permission denied"
# a token minted from a sign-in the owner has since replaced (reconnect and relink while the worker exchanged it) never
# posts: the final check compares it with the connection's sign-in under the same lock, and gives the claim back
# (CodeAnt P2 on #270; tried in a transaction that is undone)
check "the final check refuses a token from an earlier sign-in and gives the claim back" \
  "$(q "do \$\$ declare v jsonb; begin perform set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true);
        v := public.zella_review_post_begin('$GA3', '$(claim $GA3)', '$SIA_OLD');
        raise exception 'R=%', (v ->> 'reason') || ':' || (select status || ':' || (post_claimed_at is null) from public.reviews where id = '$GA3'); end \$\$" 2>&1 | sed -n 's/.*R=//p')" "stale_sign_in:approved:true"
has "and a final check that names no sign-in is refused" "$(svc "select public.zella_review_post_begin('$GA3', gen_random_uuid(), null)::text")" "BAD_REQUEST"
check "the final check lets a claimed reply go to Google" "$(pb $GA2 '' " ->> 'go'")" "true"
check "a reply past its final check is never given back" "$(rel $GA2)" "sent"
check "nor said to be on Google already: it may be there from this try" "$(svc "select public.zella_review_post_found_reply('$GA2', '$(claim $GA2)', 'accounts/100/locations/500/reviews/ga2', 'x')")" "sent"
check "nor said not to be sent: it may be at Google" "$(svc "select public.zella_review_post_not_sent('$GA2', '$(claim $GA2)', 'token', 503)")" "sent"
# a result is recorded only for the claim that passed the final check (CodeAnt P2 on #267): the worker that lost its claim
# can't mark the newer worker's reply posted or failed
check "a result for an earlier claim changes nothing" "$(svc "select public.zella_review_post_result_for('$GA2', '$OLD', 200)")" "not_claimed"
check "the reply is still the newer worker's" "$(q "select status || ':' || (post_claim_hash = encode(sha256(convert_to('$R2', 'UTF8')), 'hex')) from public.reviews where id = '$GA2'")" "posting:true"
has "never for signed-in people" "$(as $OA "select public.zella_review_post_result_for('$GA2', gen_random_uuid(), 200)")" "permission denied"
# a reply past its final check whose result never came back may be on Google: it is never claimed again (no second public
# reply), and after 15 minutes it is failed for the owner to check on Google (tried in a transaction that is undone)
check "a reply past its final check with no result is never claimed again; after 15 minutes it is failed, and a late result changes nothing" \
  "$(q "do \$\$ declare c jsonb; v text; k uuid := '$R2'; begin
        update public.reviews set post_claimed_at = post_claimed_at - interval '16 minutes', post_sending_at = post_sending_at - interval '16 minutes' where id = '$GA2';
        perform set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true);
        c := public.zella_review_claim_posts(10);
        v := public.zella_review_post_result_for('$GA2', k, 200);
        raise exception 'R=%', (select coalesce((select string_agg(e ->> 'external_id', ',') from jsonb_array_elements(c) e where e ->> 'external_id' = 'ga2'), 'none')
          || ':' || status || ':' || (post_error is not null) || ':' || v from public.reviews where id = '$GA2');
        end \$\$" 2>&1 | sed -n 's/.*R=//p')" "none:failed:true:not_claimed"
# a relink holds the connection row, which the final check waits for (CodeAnt P1 on #267, D-90.3): the check either comes
# first (an already authorized dispatch) or sees the new link. Here the relink is held open in a second session until the
# final check is seen waiting for its lock, then undone
cands $OA $A "$ITEMS" > /dev/null; C503B=$(cid $A 503)
hold_start "do \$\$ begin perform set_config('request.jwt.claims', json_build_object('sub', '$OA', 'role', 'authenticated', 'aal', 'aal2')::text, true);
   set local role authenticated; perform public.zella_google_profile_link('$C503B'); reset role; end \$\$"
CAPP="zgprof_check_$R"; OUTF=$(tmpf)
PGAPPNAME=$CAPP pb $GA3 '' " ->> 'go'" > "$OUTF" 2>&1 &
BGL=$!
blocked $CAPP && W=1 || W=0
hold_end rollback; wait $BGL
check "the final check waits for a relink in progress, then goes on the link that stands" "$(cat "$OUTF"):$W" "true:1"
check "the link that stands is the one the reply came from" "$(q "select location_id from public.review_sources where business_id = '$A'")" "500"
check "the team's unlink takes the connection row too" \
  "$(q "select (strpos(d, 'from public.google_profile_connections') between 1 and strpos(d, 'update public.review_sources'))::text
        from pg_get_functiondef('public.zella_admin_google_profile_unlink(uuid,text)'::regprocedure) d")" "true"
has "never for signed-in people" "$(as $OA "select public.zella_review_post_begin('$GA2', gen_random_uuid(), gen_random_uuid())::text")" "permission denied"
check "a review that is not claimed never goes" "$(svc "select public.zella_review_post_begin('$GA4', gen_random_uuid(), gen_random_uuid())::text")" '{"go": false, "reason": "not_claimed"}'
check "the final check takes the connection row before the review, as disconnect does, so the two never deadlock" \
  "$(q "select (strpos(d, 'from public.google_profile_connections') between 1 and strpos(d, 'from public.reviews r where r.id = p_review_id for update'))::text
        from pg_get_functiondef('public.zella_review_post_begin(uuid,uuid,uuid)'::regprocedure) d")" "true"
svc "select public.zella_review_post_result('$GA2', 200)" > /dev/null; svc "select public.zella_review_post_result('$GA3', 200)" > /dev/null
# two more approved replies for the disconnect below: one past the final check, one not yet
q "insert into public.reviews (business_id, provider, external_id, rating, body, status, reply, decided_at, google_location_id) values
   ('$A', 'google', 'ga5', 5, 'Lovely', 'approved', 'Thanks again', now(), '500'), ('$A', 'google', 'ga6', 4, 'Nice', 'approved', 'Thank you kindly', now(), '500')" > /dev/null
GA5=$(q "select id from public.reviews where external_id = 'ga5'"); GA6=$(q "select id from public.reviews where external_id = 'ga6'")
ATT6=$(q "select post_attempts from public.reviews where id = '$GA6'")   # before the claim
check "the worker claims both" "$(cp)" "ga5,ga6"
C6=$(claim $GA6)
# a post claim names one reply of one business (tenant review of #267, TEN-13): B's reply claimed in the same batch as
# A's never gets its token, final check or result with A's claim (tried in a transaction that is undone)
check "business B's token, final check and result are refused for A's post claim when both are claimed in one batch" \
  "$(q "do \$\$ declare c jsonb; ta uuid; tb uuid; rb uuid; v1 text; v2 text; v3 text; begin
        perform set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true);
        insert into public.reviews (business_id, provider, external_id, rating, body, status, reply, decided_at, google_location_id) values
          ('$A', 'google', 'ga9', 5, 'Great', 'approved', 'Thanks', now(), '500'), ('$B', 'google', 'gb9', 5, 'Great', 'approved', 'Thanks', now(), '600');
        c := public.zella_review_claim_posts(10);
        select (e ->> 'claim')::uuid into ta from jsonb_array_elements(c) e where e ->> 'external_id' = 'ga9';
        select (e ->> 'claim')::uuid, (e ->> 'review_id')::uuid into tb, rb from jsonb_array_elements(c) e where e ->> 'external_id' = 'gb9';
        begin v1 := public.zella_google_profile_credentials('$B', ta)::text; exception when others then v1 := sqlerrm; end;
        v2 := public.zella_review_post_begin(rb, ta, (select sign_in_id from public.google_profile_connections where business_id = '$B')) ->> 'reason';
        v3 := public.zella_review_post_result_for(rb, ta, 200);
        raise exception 'R=%', v1 || ':' || v2 || ':' || v3 || ':' || (public.zella_google_profile_credentials('$B', tb) ->> 'refresh_token');
        end \$\$" 2>&1 | sed -n 's/.*R=//p')" "NOT_ALLOWED:not_claimed:not_claimed:test-refresh-token-b1"
check "a post claim gets the token for its own reply" "$(svc "select public.zella_google_profile_credentials('$A', '$C6') ->> 'refresh_token'")" "test-refresh-token-a2"
check "one passes the final check before the owner disconnects" "$(pb $GA5 '' " ->> 'go'")" "true"
# a refused token for another reply of the business (CodeAnt on #270) never voids a reply already past the final check:
# it may be at Google, so it keeps its claim and its result is recorded (ARC-4); the one not yet past it goes back.
# Tried inside a transaction that is undone, so the disconnect below starts from the same state.
check "a refused token keeps a reply past the final check and voids only the one that isn't" \
  "$(q "do \$\$ begin perform public.zella_google_profile_refused('$A', 'invalid_grant', '$SIA');
        raise exception 'R=%', (select string_agg(external_id || ':' || status, ',' order by external_id) from public.reviews where id in ('$GA5', '$GA6'));
        end \$\$" 2>&1 | sed -n 's/.*R=//p')" "ga5:posting,ga6:approved"

# ------------------------------------------------------------------ disconnect
dis() { svc "select public.zella_google_profile_disconnect('$1', '$2')::text"; }
has "an admin can't disconnect" "$(dis $AA $A)" "NOT_ALLOWED"
has "the owner of B can't disconnect A" "$(dis $OB $A)" "NOT_ALLOWED"
# a sign-in the owner started before disconnecting can't finish afterwards and connect again (CodeAnt nitpick on #268)
HD=$(printf 'd%.0s' $(seq 64))
check "a sign-in started before the disconnect" "$(svc "select public.zella_oauth_state_issue('$HD', '$OA', '$A', 'google_profile', 300)::text")" "true"
HP=$(signin $OA $A)   # another one whose state was used up just before the disconnect, its token exchange still running
# one being issued while the disconnect runs, not yet committed (CodeAnt P1 on #267): its insert holds a key share lock
# on the business row (oauth_states' foreign key), which the disconnect's row lock waits for, so the disconnect sees it
# and uses it up; one issued after the disconnect took that lock waits for it and starts after it
HI=$(nh "inflight-$R")
hold_start "do \$\$ begin perform public.zella_oauth_state_issue('$HI', '$OA', '$A', 'google_profile', 300); end \$\$"
CAPP="zgprof_disc_$R"; OUTF=$(tmpf)
PGAPPNAME=$CAPP svc "select public.zella_google_profile_disconnect('$OA', '$A') ->> 'token'" > "$OUTF" 2>&1 &
BGI=$!
blocked $CAPP && ok "the disconnect waits for the sign-in state being issued" || bad "the disconnect never waited for the state's lock"
hold_end commit; wait $BGI
check "disconnect hands the token back once, for revoking at Google" "$(cat "$OUTF")" "test-refresh-token-a2"
# one lock order with connecting, so a disconnect and a reconnect never deadlock (connecting locks the business row, then
# the Vault secret, then the connection; disconnect took the connection, then the Vault secret): disconnect now takes the
# business row before anything else, as connecting does
check "disconnect locks the business row before the connection and the Vault secret, as connecting does" \
  "$(q "select (strpos(d, 'from public.businesses where id = p_business_id for update') between 1 and strpos(d, 'from public.google_profile_connections where business_id = p_business_id for update'))::text
        from pg_get_functiondef('public.zella_google_profile_disconnect(uuid,uuid)'::regprocedure) d")" "true"
check "can't be finished after it" "$(svc "select public.zella_oauth_state_consume('$HD', '$OA', '$A', 'google_profile')::text")" "false"
check "a state being issued when the disconnect ran is used up by it" "$(svc "select public.zella_oauth_state_consume('$HI', '$OA', '$A', 'google_profile')::text")" "false"
has "and never saves a token" "$(save $OA $A sub-a owner.a@example.com "$SCOPE" test-refresh-token-late $HI)" "STALE_SIGN_IN"
# one whose state was used up before the disconnect never saves its token afterwards: the owner's disconnect wins
# (CodeAnt P1 on #267)
has "a sign-in in flight at the disconnect can't connect again afterwards" "$(save $OA $A sub-a owner.a@example.com "$SCOPE" test-refresh-token-late $HP)" "STALE_SIGN_IN"
check "A stays disconnected, with no token in Vault" \
  "$(q "select status || ':' || (select count(*) from vault.secrets where name = 'google_profile_$A') from public.google_profile_connections where business_id = '$A'")" "disconnected:0"
check "the token is gone from Vault" "$(q "select count(*) from vault.secrets where name like 'google_profile_$A%'")" "0"
check "the connection is disconnected and the link unverified, waiting from now" \
  "$(q "select c.status || ':' || (c.disconnected_at is not null) || ':' || s.verification || ':' || (s.connection_id is null) || ':' || (s.waiting_since > now() - interval '1 minute') from public.google_profile_connections c join public.review_sources s using (business_id) where business_id = '$A'")" \
  "disconnected:true:unverified:true:true"
check "reviews are kept" "$(q "select count(*) from public.reviews where business_id = '$A'")" "7"
check "disconnect voids a claim that has not passed the final check: back to approved, its attempt given back (D-90.3)" \
  "$(q "select status || ':' || (post_attempts = $ATT6) || ':' || (post_claimed_at is null) from public.reviews where id = '$GA6'")" "approved:true:true"
check "so the worker holding it never calls Google" "$(pb $GA6 "$C6")" '{"go": false, "reason": "not_claimed"}'
check "a request already sent to Google keeps its claim" "$(q "select status from public.reviews where id = '$GA5'")" "posting"
check "and its result is recorded as it is (ARC-4, NN-11)" "$(svc "select public.zella_review_post_result('$GA5', 200)")" "posted"
check "a second disconnect has nothing to hand back" "$(svc "select coalesce(public.zella_google_profile_disconnect('$OA', '$A') ->> 'token', 'none')")" "none"
check "disconnect is audited once" "$(q "select count(*) from public.audit_logs where action = 'google_profile.disconnected' and business_id = '$A'")" "1"
check "a failed revoke at Google raises a team alert" "$(svc "select public.zella_google_profile_revoke_result('$A', false)")" "recorded"
check "with an audit row" "$(q "select count(*) from public.platform_alerts where kind = 'google_profile_revoke_failed'")::$(q "select count(*) from public.audit_logs where action = 'google_profile.revoke_failed'")" "1::1"

# ------------------------------------------------------------------ the 7 day wait (D-90.3)
as $MA "select public.zella_review_decide('$GA4', 'approve', 'Sorry to hear that')" > /dev/null
exp() { svc "select public.zella_google_profile_expire_waiting()::text"; }
check "within 7 days nothing is marked" "$(exp)" "0"
# C's reply was approved before its link became unverified at the apply: the wait runs from the later of the two
q "update public.review_sources set waiting_since = now() - interval '8 days' where business_id = '$C'; update public.reviews set decided_at = now() - interval '9 days' where external_id = 'gc1'" > /dev/null
check "after 7 days C's old waiting reply is marked" "$(exp)" "1"
check "Not posted: Google was disconnected, approved words kept" \
  "$(q "select status || ':' || post_error || ':' || reply from public.reviews where external_id = 'gc1'")" "failed:google_disconnected:Thanks a lot"
check "a second run changes nothing" "$(exp)" "0"
check "A's reply, approved after the disconnect, still waits" "$(q "select status from public.reviews where id = '$GA4'")" "approved"
# a reply approved long after the disconnect waits its own 7 days from its approval, never the older disconnect's timer
# (CodeAnt on #267): A disconnected 8 days ago, GA4 approved now (the waiting time is put back after)
WS_A=$(q "select waiting_since from public.review_sources where business_id = '$A'")
q "update public.review_sources set waiting_since = now() - interval '8 days' where business_id = '$A'" > /dev/null
check "a reply approved after a long disconnect is not marked at once" "$(exp)" "0"
check "it waits 7 days from its approval" "$(q "select status from public.reviews where id = '$GA4'")" "approved"
# and the other half (backend review of #267): a reply approved long ago, before a recent disconnect, waits 7 days from
# the disconnect, never marked for its old approval (approved 9 days ago, disconnected 3 days ago)
DA4=$(q "select decided_at from public.reviews where id = '$GA4'")
q "update public.review_sources set waiting_since = now() - interval '3 days' where business_id = '$A'; update public.reviews set decided_at = now() - interval '9 days' where id = '$GA4'" > /dev/null
check "a reply approved before a recent disconnect is not marked for its old approval" "$(exp)" "0"
check "it waits 7 days from the disconnect" "$(q "select status from public.reviews where id = '$GA4'")" "approved"
q "update public.reviews set decided_at = '$DA4' where id = '$GA4'" > /dev/null
q "update public.review_sources set waiting_since = '$WS_A' where business_id = '$A'" > /dev/null
q "update public.reviews set decided_at = now() - interval '8 days' where external_id = 'ga1'" > /dev/null
check "a reply of unknown origin is marked once it has waited 7 days" "$(exp)" "1"
check "Not posted: Google was disconnected, for the reply of unknown origin (D-90.3)" \
  "$(q "select status || ':' || post_error || ':' || reply from public.reviews where external_id = 'ga1'")" "failed:google_disconnected:Thank you"

# ------------------------------------------------------------------ a different profile (D-90.3)
save $OA $A sub-a2 owner.a@example.com "$SCOPE" test-refresh-token-a3 > /dev/null
cands $OA $A "$ITEMS" sub-a2 > /dev/null
# a claim for the old profile whose worker stopped before its final check (CodeAnt on #267): no claim can take it again
# once another profile is linked, so the link ends it with the other replies for the old profile, its attempt given back
q "insert into public.reviews (business_id, provider, external_id, rating, body, status, reply, decided_at, google_location_id, post_attempts, post_claimed_at)
   values ('$A', 'google', 'ga7', 5, 'Kind words', 'posting', 'Thanks so much', now(), '500', 1, now() - interval '1 minute')" > /dev/null
has "the owner links a different profile" "$(link $OA "$(cid $A 503)")" '"not_posted": 3'
check "a reply claimed for the old profile, not yet past its final check, is not posted to the new one: failed, its attempt given back" \
  "$(q "select status || ':' || post_error || ':' || post_attempts || ':' || (post_claimed_at is null) from public.reviews where external_id = 'ga7'")" "failed:other_profile:0:true"
# the page tells a reply for another profile (it won't post) from one waiting for Google (CodeAnt P2 on #271)
check "the list says which reviews came from another profile than the one linked and connected now" \
  "$(as $OA "select string_agg((e ->> 'origin_other_profile') || ':' || (e ->> 'origin_linked'), ',') from jsonb_array_elements(public.zella_reviews_list('$A') -> 'reviews') e where e ->> 'id' = '$GA4'")" "true:false"
check "the waiting reply is never posted to it" \
  "$(q "select status || ':' || post_error || ':' || reply from public.reviews where id = '$GA4'")" "failed:other_profile:Sorry to hear that"
check "nor the one disconnect sent back to wait" "$(q "select status || ':' || post_error from public.reviews where id = '$GA6'")" "failed:other_profile"
check "nothing is claimed for the new profile" "$(svc "select public.zella_review_claim_posts(10)::text")" "[]"
as $MA "select public.zella_review_decide('$GA4', 'approve', 'Sorry to hear that')" > /dev/null
check "re-approving a reply for the old profile waits" "$(q "select status from public.reviews where id = '$GA4'")" "approved"
check "and the daily job marks it at once" "$(exp)" "1"
check "Not posted: a different Google profile was connected" "$(q "select post_error from public.reviews where id = '$GA4'")" "other_profile"
check "location 500 is free again for its real owner" "$(q "select count(*) from public.review_sources where location_id = '500' and verification = 'google_sign_in'")" "0"

# ------------------------------------------------------------------ the team's audited unlink
has "a business owner can't use the team's unlink" "$(as $OA "select public.zella_admin_google_profile_unlink('$B', 'Ownership dispute')::text")" "NOT_ALLOWED"
has "a read-only admin can't" "$(as $PR "select public.zella_admin_google_profile_unlink('$B', 'Ownership dispute')::text")" "NOT_ALLOWED"
has "a reason is required" "$(as $PA "select public.zella_admin_google_profile_unlink('$B', ' ')::text")" "REASON_REQUIRED"
# a reply claimed for posting when the team unlinks (CodeAnt on #267): no claim can take it again, so it goes back to
# approved with its attempt given back and waits, as on disconnect
q "insert into public.reviews (business_id, provider, external_id, rating, body, status, reply, decided_at, google_location_id) values
   ('$B', 'google', 'gb7', 5, 'Superb', 'approved', 'Thank you, B', now(), '600')" > /dev/null
live true; check "B's reply is claimed for posting" "$(cp | tr ',' '\n' | grep -c '^gb7$')" "1"; live false
has "the team unlinks B's profile" "$(as $PA "select public.zella_admin_google_profile_unlink('$B', 'Ownership dispute')::text")" '"unlinked": true'
check "the team's unlink gives back a claim not yet past its final check: approved, its attempt returned" \
  "$(q "select status || ':' || post_attempts || ':' || (post_claimed_at is null) from public.reviews where external_id = 'gb7'")" "approved:0:true"
check "B's link is unverified and the unlink audited with the reason" \
  "$(q "select s.verification || ':' || (select new_data ->> 'reason' from public.audit_logs where action = 'google_profile.admin_unlinked' and business_id = '$B') from public.review_sources s where business_id = '$B'")" \
  "unverified:Ownership dispute"

# ------------------------------------------------------------------ status read
check "a manager sees the state with a masked email" \
  "$(as $MA "select (s ->> 'status') || ':' || (s ->> 'google_email') || ':' || (s -> 'link' ->> 'title') || ':' || (s ->> 'can_connect') from public.zella_google_profile_status('$A') s")" \
  "connected:o***@example.com:Shop A4:false"
check "the owner may connect" "$(as $OA "select public.zella_google_profile_status('$A') ->> 'can_connect'")" "true"
check "no token or Vault name in the status" "$(as $OA "select (public.zella_google_profile_status('$A')::text ~ '(test-refresh|google_profile_)')::text")" "false"
has "staff can't read it" "$(as $SA "select public.zella_google_profile_status('$A')::text")" "NOT_ALLOWED"
has "the owner of B can't read A's" "$(as $OB "select public.zella_google_profile_status('$A')::text")" "NOT_ALLOWED"
# a reply claimed for posting when Google stops listing the profile (CodeAnt on #267): no claim can take it again once
# the link is gone, so it goes back to approved with its attempt given back and waits, as on disconnect
q "insert into public.reviews (business_id, provider, external_id, rating, body, status, reply, decided_at, google_location_id) values
   ('$A', 'google', 'gp1', 5, 'Wonderful', 'approved', 'Thanks, friend', now(), '503')" > /dev/null
live true; check "A's reply is claimed for posting" "$(cp | tr ',' '\n' | grep -c '^gp1$')" "1"; live false
has "refused reasons that unlink: a profile Google no longer lists" "$(svc "select public.zella_google_profile_refused('$A', 'profile_missing', '$(q "select sign_in_id from public.google_profile_connections where business_id = '$A'")')")" "unlinked"
check "the unlink gives back a claim not yet past its final check: approved, its attempt returned" \
  "$(q "select status || ':' || post_attempts || ':' || (post_claimed_at is null) from public.reviews where external_id = 'gp1'")" "approved:0:true"
# and the daily job ends any claim that no worker can take again (a link stopped after 5 failed fetches, or one lost
# some other way): back to approved, its attempt given back, never left in posting. One past its final check is left
# to the claim's own 15 minute rule (it may be at Google)
q "insert into public.reviews (business_id, provider, external_id, rating, body, status, reply, decided_at, google_location_id, post_attempts, post_claimed_at, post_sending_at) values
   ('$A', 'google', 'gp2', 4, 'Good', 'posting', 'Thanks', now(), '503', 2, now() - interval '20 minutes', null),
   ('$A', 'google', 'gp3', 4, 'Fine', 'posting', 'Thanks', now(), '503', 1, now() - interval '20 minutes', now() - interval '19 minutes')" > /dev/null
exp > /dev/null
check "the daily job gives back a lost claim that was not past its final check, and leaves one that was" \
  "$(q "select string_agg(external_id || ':' || status || ':' || post_attempts, ',' order by external_id) from public.reviews where external_id in ('gp2', 'gp3')")" "gp2:approved:1,gp3:posting:1"
q "delete from public.reviews where external_id in ('gp2', 'gp3')" > /dev/null
# an approved reply of unknown origin (no location, from before the sign-in) is waiting too when no profile is usable:
# null against no usable profile must still count (CodeAnt nitpick on #267)
W0=$(as $OA "select public.zella_google_profile_status('$A') ->> 'waiting'")
q "insert into public.reviews (business_id, provider, external_id, rating, body, status, reply, decided_at) values
   ('$A', 'google', 'gnull', 5, 'Old one', 'approved', 'Thanks', now())" > /dev/null
W1=$(as $OA "select public.zella_google_profile_status('$A') ->> 'waiting'")
check "a waiting reply of unknown origin is counted when no profile is usable" "$((W1 - W0))" "1"
# the page can tell a reply of unknown origin (it never posts, D-90.3 option A) from one that waits for its profile
check "the list says which Google reviews have an unknown origin" \
  "$(as $OA "select string_agg((e ->> 'origin_known'), ',') from jsonb_array_elements(public.zella_reviews_list('$A', 'approved') -> 'reviews') e where e ->> 'author_name' is null and e ->> 'body' = 'Old one'")" "false"
q "delete from public.reviews where business_id = '$A' and external_id = 'gnull'" > /dev/null
live false

# deleting a business (the account deletion and business purge paths) cascades its connection row: its Vault refresh
# token goes with it, never left behind with nothing naming it (CodeAnt on #267). A throwaway business with a test token
G1=$(q "insert into public.businesses (name, industry_id) select 'Shop G', id from public.industries where launch_state = 'launched' order by name limit 1 returning id" | head -1)
q "do \$\$ begin perform vault.create_secret('test-refresh-token-g1', 'google_profile_$G1', 'test');
  insert into public.google_profile_connections (business_id, google_subject_hash, google_email, vault_secret_name, scopes, status, connected_by)
  values ('$G1', encode(sha256(convert_to('sub-g1', 'UTF8')), 'hex'), 'owner.g1@example.com', 'google_profile_$G1', '$SCOPE', 'connected', '$OA'); end \$\$" > /dev/null
check "the throwaway business has a connection and its Vault token" \
  "$(q "select (select count(*) from public.google_profile_connections where business_id = '$G1') || ':' || (select count(*) from vault.secrets where name = 'google_profile_$G1')")" "1:1"
q "delete from public.businesses where id = '$G1'" > /dev/null
check "deleting the business removes its connection and its Vault token" \
  "$(q "select (select count(*) from public.google_profile_connections where business_id = '$G1') || ':' || (select count(*) from vault.secrets where name = 'google_profile_$G1')")" "0:0"
check "the other connections' Vault tokens are kept" \
  "$(q "select count(*) from public.google_profile_connections c join vault.secrets s on s.name = c.vault_secret_name")" \
  "$(q "select count(*) from public.google_profile_connections where vault_secret_name is not null")"

# ------------------------------------------------------------------ grants and row security
check "every new function is security definer with a fixed search_path" \
  "$(q "select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = any (string_to_array('$(echo $NEW_FNS | tr ' ' ',')', ',')) and prosecdef and proconfig::text like '%search_path%'")" \
  "$(echo $NEW_FNS | wc -w)"
check "anonymous callers can run none of them" \
  "$(q "select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = any (string_to_array('$(echo $NEW_FNS | tr ' ' ',')', ',')) and has_function_privilege('anon', oid, 'execute')")" "0"
check "signed-in people can run only the six page functions" \
  "$(q "select string_agg(proname, ',' order by proname) from pg_proc where pronamespace = 'public'::regnamespace and proname = any (string_to_array('$(echo $NEW_FNS | tr ' ' ',')', ',')) and has_function_privilege('authenticated', oid, 'execute')")" \
  "zella_admin_google_profile_unlink,zella_google_profile_can_connect,zella_google_profile_candidates,zella_google_profile_connect_check,zella_google_profile_link,zella_google_profile_status"
check "both new tables have row security on and no browser access" \
  "$(q "select string_agg(relname || ':' || relrowsecurity || ':' || has_table_privilege('authenticated', oid, 'select') || ':' || has_table_privilege('anon', oid, 'select'), ',' order by relname) from pg_class where relname in ('google_profile_connections', 'google_profile_candidates') and relnamespace = 'public'::regnamespace")" \
  "google_profile_candidates:true:false:false,google_profile_connections:true:false:false"
check "and browser roles can't insert, update or delete in either (CodeAnt nitpick on #267)" \
  "$(q "select string_agg(relname || ':' || has_table_privilege('authenticated', oid, 'insert') || has_table_privilege('authenticated', oid, 'update') || has_table_privilege('authenticated', oid, 'delete')
     || ':' || has_table_privilege('anon', oid, 'insert') || has_table_privilege('anon', oid, 'update') || has_table_privilege('anon', oid, 'delete'), ',' order by relname)
     from pg_class where relname in ('google_profile_connections', 'google_profile_candidates') and relnamespace = 'public'::regnamespace")" \
  "google_profile_candidates:falsefalsefalse:falsefalsefalse,google_profile_connections:falsefalsefalse:falsefalsefalse"

check "both new tables carry the two-step sign-in policy, like every table with row security" \
  "$(q "select string_agg(tablename || ':' || permissive || ':' || qual, ',' order by tablename) from pg_policies where policyname = 'zella_mfa_required' and tablename in ('google_profile_connections', 'google_profile_candidates')")" \
  "google_profile_candidates:RESTRICTIVE:( SELECT zella_mfa_satisfied() AS zella_mfa_satisfied),google_profile_connections:RESTRICTIVE:( SELECT zella_mfa_satisfied() AS zella_mfa_satisfied)"

# ------------------------------------------------------------------ the daily job (ARC-5)
check "the daily job runs it" "$(q "select public.zella_run_scheduled_job('zella_google_profile_expire_waiting')")" "ok"
check "and it is in the daily group" "$(q "select (public.zella_run_schedule_group('daily') ? 'zella_google_profile_expire_waiting')::text")" "true"

# ------------------------------------------------------------------ rollback
live true; out=$(rollback $DB); has "the rollback refuses while reviews_live is on" "$out" "REVIEWS_LIVE"
check "and changes nothing" "$(q "select count(*) from pg_proc where proname = 'zella_google_profile_link'")" "1"
# a lock it needs held elsewhere stops the rollback after 2 seconds (lock_timeout, reviewer P3 on #267), nothing changed
live false
hold_start "lock table public.platform_settings in share mode"
out=$(timeout 30 "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d $DB -q 2>&1); has "a lock held elsewhere stops the rollback (lock_timeout)" "$out" "lock timeout"
hold_end rollback
check "and changes nothing" "$(q "select count(*) from pg_proc where proname = 'zella_google_profile_link'")" "1"
# reviews_live turned on while the rollback runs (CodeAnt on #267): the rollback locks the switch's row before it reads
# it, so a switch being turned on finishes first and the rollback then refuses. Here the switch is held on, not yet
# committed, in a second session until the rollback is seen waiting for its row, then committed
hold_start "update public.platform_settings set value = 'true'::jsonb where key = 'reviews_live'"
RAPP="zgprof_rb_live_$R"; OUTF=$(tmpf)
PGAPPNAME=$RAPP rollback $DB > "$OUTF" 2>&1 &
BGR=$!
blocked_or_done $RAPP $BGR && W=1 || W=0
hold_end commit; wait $BGR
check "the rollback waits for reviews_live being turned on, then refuses" "$W:$(grep -c REVIEWS_LIVE "$OUTF")" "1:1"
check "and changes nothing" "$(q "select count(*) from pg_proc where proname = 'zella_google_profile_link'")" "1"
# the same when the switch has no row yet (CodeAnt on #267): a row lock locks nothing that isn't there, so the rollback
# locks the settings table against writes instead. A second session inserts reviews_live on, not yet committed, until
# the rollback is seen waiting, then commits: the rollback must wait for it and refuse
q "delete from public.platform_settings where key = 'reviews_live'" > /dev/null
hold_start "insert into public.platform_settings (key, value) values ('reviews_live', 'true'::jsonb)"
RAPP="zgprof_rb_live_new_$R"; OUTF=$(tmpf)
PGAPPNAME=$RAPP rollback $DB > "$OUTF" 2>&1 &
BGR=$!
blocked_or_done $RAPP $BGR && W=1 || W=0
hold_end commit; wait $BGR
check "with no reviews_live row, the rollback waits for one being inserted on, then refuses" "$W:$(grep -c REVIEWS_LIVE "$OUTF")" "1:1"
check "and changes nothing" "$(q "select count(*) from pg_proc where proname = 'zella_google_profile_link'")" "1"
live false
# the archived originals are run only when they are exactly the version each current function was made from (rollback
# hardening): a changed archive text, an archive row of another original, or a missing one is refused, nothing changed
A_SIG="public.zella_review_claim_fetch(integer)"; FMD5() { q "select md5(pg_get_functiondef('$A_SIG'::regprocedure))"; }
ARC=$(q "select definition_md5 from public.zella_function_archive where migration = 'zella_google_profile_sign_in' and signature = '$A_SIG'")
q "update public.zella_function_archive set definition = definition || ' ' where migration = 'zella_google_profile_sign_in' and signature = '$A_SIG'" > /dev/null
out=$(rollback $DB); has "a changed archive text is refused" "$out" "ROLLBACK_DRIFT"
check "and nothing changes" "$(FMD5)" "0c2bc4c3d33e269a256e59d559d0640c"
q "update public.zella_function_archive set definition = left(definition, length(definition) - 1) where migration = 'zella_google_profile_sign_in' and signature = '$A_SIG'" > /dev/null
q "update public.zella_function_archive set definition = definition || ' ', definition_md5 = md5(definition || ' ') where migration = 'zella_google_profile_sign_in' and signature = '$A_SIG'" > /dev/null
out=$(rollback $DB); has "an archive row of an original this version was not made from is refused" "$out" "ROLLBACK_DRIFT"
check "and nothing changes" "$(FMD5)" "0c2bc4c3d33e269a256e59d559d0640c"
q "update public.zella_function_archive set definition = left(definition, length(definition) - 1), definition_md5 = '$ARC' where migration = 'zella_google_profile_sign_in' and signature = '$A_SIG'" > /dev/null
q "alter table public.zella_function_archive rename to zella_function_archive_held" > /dev/null
q "create table public.zella_function_archive as select * from public.zella_function_archive_held where signature <> '$A_SIG'" > /dev/null
out=$(rollback $DB); has "a missing archived original is refused" "$out" "ROLLBACK_ARCHIVE_MISSING"
check "and nothing changes" "$(FMD5)" "0c2bc4c3d33e269a256e59d559d0640c"
q "drop table public.zella_function_archive" > /dev/null; q "alter table public.zella_function_archive_held rename to zella_function_archive" > /dev/null
# a missing archived original of a function changed since is refused too: neither this file's version nor an original it
# was made from, never taken for "already back" (CodeAnt on #267)
q "alter table public.zella_function_archive rename to zella_function_archive_held" > /dev/null
q "create table public.zella_function_archive as select * from public.zella_function_archive_held where signature <> '$A_SIG'" > /dev/null
q "alter function $A_SIG set work_mem = '64kB'" > /dev/null
out=$(rollback $DB); has "a missing archived original of a function that changed since is refused" "$out" "ROLLBACK_DRIFT"
check "and nothing changes" "$(q "select count(*) from pg_proc where proname = 'zella_google_profile_link'")" "1"
q "alter function $A_SIG reset work_mem" > /dev/null
q "drop table public.zella_function_archive" > /dev/null; q "alter table public.zella_function_archive_held rename to zella_function_archive" > /dev/null
check "the archive is whole again" "$(q "select count(*) || ':' || bool_and(md5(definition) = definition_md5) from public.zella_function_archive where migration = 'zella_google_profile_sign_in'")" "11:true"
out=$(rollback $DB) && ok "rolls back" || bad "rollback: $out"
out=$(rollback $DB) && ok "rolls back again (nothing to do)" || bad "second rollback: $out"
check "every changed function is production's again, byte for byte" "$(md5s $DB)" "$PROD_MD5S"
check "the new functions are gone, but for the one that removes a deleted connection's Vault token (the connections are kept)" \
  "$(q "select coalesce(string_agg(proname, ','), '') from pg_proc where pronamespace = 'public'::regnamespace and proname = any (string_to_array('$(echo $NEW_FNS | tr ' ' ',')', ','))")" "zella_google_profile_connection_gone"
# the connections are kept, so their Vault tokens stay guarded: a business deleted after the rollback takes its
# connection (cascade) and its Vault token with it, never a usable refresh token nothing names (CodeAnt on #267)
G2=$(q "insert into public.businesses (name, industry_id) select 'Shop G2', id from public.industries where launch_state = 'launched' order by name limit 1 returning id" | head -1)
q "do \$\$ begin perform vault.create_secret('test-refresh-token-g2', 'google_profile_$G2', 'test');
  insert into public.google_profile_connections (business_id, google_subject_hash, google_email, vault_secret_name, scopes, status, connected_by)
  values ('$G2', encode(sha256(convert_to('sub-g2', 'UTF8')), 'hex'), 'owner.g2@example.com', 'google_profile_$G2', '$SCOPE', 'connected', '$OA'); end \$\$" > /dev/null
q "delete from public.businesses where id = '$G2'" > /dev/null
check "after a rollback that kept the connections, deleting a business still removes its connection and its Vault token" \
  "$(q "select (select count(*) from public.google_profile_connections where business_id = '$G2') || ':' || (select count(*) from vault.secrets where name = 'google_profile_$G2')")" "0:0"
check "the sign-in states are calendar and mailbox only again" \
  "$(q "select pg_get_constraintdef(oid) from pg_constraint where conname = 'oauth_states_provider_check'")" "CHECK ((provider = ANY (ARRAY['google'::text, 'outlook'::text, 'gmail'::text, 'outlook_mail'::text])))"
check "connections, links and review locations are kept (the feature was used)" \
  "$(q "select (select count(*) from public.google_profile_connections) || ':' || (select count(*) from public.reviews where google_location_id is not null)")" "2:8"
check "the free-text save is back for owners and admins, as before" "$(q "select has_function_privilege('authenticated', 'public.zella_review_source_save(uuid,text,text,boolean)', 'execute')::text")" "true"
out=$(apply $DB); [ -z "$(echo "$out" | grep ERROR)" ] && ok "applies again after the rollback" || bad "reapply: $(echo "$out" | grep -m1 ERROR)"
check "and the kept connections are used again" "$(q "select string_agg(status, ',' order by status) from public.google_profile_connections")" "connected,connected"

# an unused apply and rollback gives production back exactly
rebuild   # FRESH
out=$(apply $FRESH); [ -z "$(echo "$out" | grep ERROR)" ] && ok "applies on a fresh copy" || bad "fresh apply: $out"
out=$(rollback $FRESH) && ok "rolls back on the fresh copy" || bad "fresh rollback: $out"
check "production's fingerprint exactly, when nobody connected" "$(fp $FRESH)" "$PROD_FP"
# safe to run twice even after it dropped the tables (CodeAnt nitpick on #267)
out=$(rollback $FRESH) && ok "rolls back again on the fresh copy, its tables already gone" || bad "second fresh rollback: $out"
check "still production's fingerprint" "$(fp $FRESH)" "$PROD_FP"
# a sign-in that saves its connection while an unused rollback runs (CodeAnt on #267): the rollback locks the connections
# table before it decides "nobody connected", so the sign-in either finishes first (and the rollback keeps the table, the
# row and its Vault secret) or waits and fails with the dropped table (its Vault secret undone with it). Never a dropped
# connection with its Vault token left behind. Here the save is held open in a second session until the rollback is seen
# waiting, then committed
out=$(apply $FRESH); [ -z "$(echo "$out" | grep ERROR)" ] && ok "applies again on the fresh copy" || bad "fresh reapply: $out"
OF=f1000000-0000-4000-8000-000000000001
q "insert into auth.users (id, email, email_confirmed_at) values ('$OF', 'fresh.owner@example.com', now())" > /dev/null
F1=$(q "insert into public.businesses (name, industry_id) select 'Shop F', id from public.industries where launch_state = 'launched' order by name limit 1 returning id" | head -1)
q "insert into public.business_members (business_id, user_id, role, status) values ('$F1', '$OF', 'owner', 'active')" > /dev/null
HF=$(signin $OF $F1)
hold_start "do \$\$ begin perform public.zella_google_profile_connection_save('$OF', '$F1', 'sub-f', 'owner.f@example.com', '$SCOPE', 'test-refresh-token-f1', '$HF'); end \$\$"
RAPP="zgprof_rb_vault_$R"; OUTF=$(tmpf)
PGAPPNAME=$RAPP rollback $FRESH > "$OUTF" 2>&1 &
BGR=$!
blocked_or_done $RAPP $BGR && W=1 || W=0
hold_end commit; wait $BGR
check "the rollback waits for a sign-in saving its connection" "$W" "1"
FT=$(q "select coalesce(to_regclass('public.google_profile_connections')::text, 'none')")
FV=$(q "select count(*) from vault.secrets where name = 'google_profile_$F1'")
FC=0; [ "$FT" = none ] || FC=$(q "select count(*) from public.google_profile_connections where business_id = '$F1' and vault_secret_name = 'google_profile_$F1'")
check "and keeps it: the table, the connection and its Vault token, none left behind" "$FT:$FC:$FV" "google_profile_connections:1:1"
# the same with a writer that does not read the sign-in states first (connection_save does, and the rollback's change to
# their provider check waits for that read): only the rollback's own lock on the connections table fences it. F1's test
# connection is removed and the file applied again, so nobody is connected
q "delete from public.google_profile_connections where business_id = '$F1'; delete from vault.secrets where name = 'google_profile_$F1'" > /dev/null
out=$(apply $FRESH); [ -z "$(echo "$out" | grep ERROR)" ] && ok "applies again, nobody connected" || bad "fresh reapply 2: $out"
F2=$(q "insert into public.businesses (name, industry_id) select 'Shop F2', id from public.industries where launch_state = 'launched' order by name limit 1 returning id" | head -1)
hold_start "do \$\$ begin perform vault.create_secret('test-refresh-token-f2', 'google_profile_$F2', 'test');
  insert into public.google_profile_connections (business_id, google_subject_hash, google_email, vault_secret_name, scopes, status, connected_by)
  values ('$F2', encode(sha256(convert_to('sub-f2', 'UTF8')), 'hex'), 'owner.f2@example.com', 'google_profile_$F2', '$SCOPE', 'connected', '$OF'); end \$\$"
RAPP="zgprof_rb_vault2_$R"; OUTF=$(tmpf)
PGAPPNAME=$RAPP rollback $FRESH > "$OUTF" 2>&1 &
BGR=$!
blocked_or_done $RAPP $BGR && W=1 || W=0
hold_end commit; wait $BGR
FT=$(q "select coalesce(to_regclass('public.google_profile_connections')::text, 'none')")
FV=$(q "select count(*) from vault.secrets where name = 'google_profile_$F2'")
FC=0; [ "$FT" = none ] || FC=$(q "select count(*) from public.google_profile_connections where business_id = '$F2' and vault_secret_name = 'google_profile_$F2'")
check "the rollback locks the connections table before it decides nobody connected: a connection saved meanwhile is kept with its Vault token" \
  "$W:$FT:$FC:$FV" "1:google_profile_connections:1:1"

# sql/zella_review_brand_name.sql (earlier in the deploy order) changes one phrase of zella_review_ingest: made here exactly
# as that file makes it, the result that file's md5. This file accepts it, ends the same, and restores it exactly
rebuild   # BRAND
"${PS[@]}" -d $BRAND -c "do \$\$ begin execute replace(pg_get_functiondef('public.zella_review_ingest(uuid,integer,jsonb)'::regprocedure),
  '''Zella could not read your Google reviews 5 times in a row. Check that Zella is still a manager',
  '''Zella Voice could not read your Google reviews 5 times in a row. Check that Zella Voice is still a manager'); end \$\$" > /dev/null
IGMD5() { "${PS[@]}" -d $BRAND -c "select md5(pg_get_functiondef('public.zella_review_ingest(uuid,integer,jsonb)'::regprocedure))"; }
check "the copy has the brand file's zella_review_ingest" "$(IGMD5)" "68a20cbc260f8672091f7f826465579b"
BFP=$(fp $BRAND)
out=$(apply $BRAND); [ -z "$(echo "$out" | grep ERROR)" ] && ok "applies over the brand file's version" || bad "brand apply: $out"
check "and ends as this file's version" "$(IGMD5)" "df98a4bf8ecb5bd80561cdf696978667"
out=$(apply $BRAND); [ -z "$(echo "$out" | grep ERROR)" ] && ok "applies over it twice" || bad "brand second apply: $out"
check "the two new tables are left out of a business's export, each once" \
  "$("${PS[@]}" -d $BRAND -c "select string_agg(table_name || ':' || why, ',' order by table_name) from public.zella_export_left_out() where table_name like 'google_profile%'")" \
  "google_profile_candidates:secret,google_profile_connections:secret"
check "every foreign key of the changed tables has an index with all its columns first (DB-15)" \
  "$("${PS[@]}" -d $BRAND -c "select coalesce(string_agg(c.conname, ',' order by c.conname), 'none') from pg_constraint c where c.contype = 'f'
     and c.conrelid in ('public.google_profile_connections'::regclass, 'public.google_profile_candidates'::regclass, 'public.review_sources'::regclass)
     and not exists (select 1 from pg_index i where i.indrelid = c.conrelid and i.indisvalid and i.indpred is null
       and (i.indkey::int2[])[0:cardinality(c.conkey) - 1] @> c.conkey and (i.indkey::int2[])[0:cardinality(c.conkey) - 1] <@ c.conkey)")" "none"
out=$(rollback $BRAND) && ok "rolls back over the brand file's version" || bad "brand rollback: $out"
check "the brand file's version comes back exactly, with everything else" "$(IGMD5):$(fp $BRAND)" "68a20cbc260f8672091f7f826465579b:$BFP"

# the list of tables an export leaves out is also edited by sql/zella_export_file_purge.sql (#700) and
# sql/zella_export_owner_delivery.sql (#269), each its own entries: this file takes the list as it meets it, with either or
# both, keeps their entries and its rollback gives back exactly that (their real files are in the release rehearsal)
LO="public.zella_export_left_out()"; lomd() { "${PS[@]}" -d $BRAND -c "select md5(pg_get_functiondef('$LO'::regprocedure))"; }
edit() { "${PS[@]}" -d $BRAND -c "do \$x\$ declare d text := pg_get_functiondef('$LO'::regprocedure); begin if position(\$a\$$1\$a\$ in d) = 0 then raise exception 'TEST_FAIL no anchor'; end if; execute replace(d, \$a\$$1\$a\$, \$a\$$2\$a\$); end \$x\$" > /dev/null || bad "the test's own edit of the list"; }
P1="'discount_approvals',"; P2="'discount_approvals', 'export_file_purges',"; O1="'business_email_mailbox_links',"; O2="'business_email_mailbox_links', 'business_export_links',"
names() { "${PS[@]}" -d $BRAND -c "select string_agg(table_name, ' ' order by table_name) from public.zella_export_left_out() where table_name in ('export_file_purges', 'google_profile_candidates', 'google_profile_connections', 'business_export_links')"; }
for c in "#700|$P1|$P2||||export_file_purges google_profile_candidates google_profile_connections" "#269||||$O1|$O2|business_export_links google_profile_candidates google_profile_connections" "#700 and #269|$P1|$P2||$O1|$O2|business_export_links export_file_purges google_profile_candidates google_profile_connections"; do
  IFS='|' read -r label a1 a2 _ b1 b2 want <<< "$c"; LO0=$(lomd); [ -z "$a1" ] || edit "$a1" "$a2"; [ -z "$b1" ] || edit "$b1" "$b2"; MET=$(lomd)
  out="$(apply $BRAND)$(apply $BRAND)"; check "after $label, the list keeps every entry (applied twice)$(grep -m1 ERROR <<< "$out")" "$(names)" "$want"
  out="$(rollback $BRAND)$(rollback $BRAND)"; check "after $label, the rollback gives back the list it met (twice)$(grep -m1 ERROR <<< "$out")" "$(lomd)" "$MET"
  [ -z "$b1" ] || edit "$b2" "$b1"; [ -z "$a1" ] || edit "$a2" "$a1"; check "after $label, the test undid its own edit" "$(lomd)" "$LO0"
done

echo; echo "$n passed, $fails failed"; ZCLAIM_STATUS=$([ $fails -eq 0 ] && echo 0 || echo 1); exit "$ZCLAIM_STATUS"
