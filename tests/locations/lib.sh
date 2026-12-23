#!/bin/bash
# Shared by the locations tests (template zloc_live, never the shared zlive) (tests/locations, tests/location_*): builds an isolated copy of production
# (tests/lib/build_live.sh) with the files the locations work stacks on, and gives helpers to act as a person.
# Isolated server only; never production (QA-1). Fake businesses, people and numbers only (SEC-4).
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433} ZPG_TEMPLATE=${ZPG_TEMPLATE:-zloc_live}
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
. "$REPO/tests/lib/isolated_guard.sh"
# a name given from outside is checked before any clean up is set: a refused name is never dropped (tests/lib/template_guard_test.sh)
for ZLOC_N in "${DB:-}" "${ZT_DB:-}"; do [ -z "$ZLOC_N" ] || zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$ZLOC_N" || exit 1; done
loc_build() { # db
  zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$1" || { unset DB; exit 1; }
  DB=$1
  # #729: the base is production just before #678 (--until), the state this suite was written for, now that sql/MANIFEST lists #678, #725 and #727 as applied (7 Dec 2026).
  # LOC_BASE=now (deploy queue repair, 15 Dec 2026): production now instead, for a suite whose file is still pending;
  # the files below are in production then, and the suite applies the pending ones before its own (pending_until)
  # LOC_BASE=before:<name> (16 Dec 2026): the state sql/<name>.sql meets, whether pending or applied
  # (tests/lib/state_before.sh), for a suite whose own file has since been applied
  if [ "${LOC_BASE:-}" = now ] || [[ "${LOC_BASE:-}" == before:* ]]; then
    if [ "${LOC_BASE}" = now ]; then "$REPO/tests/lib/build_live.sh" "$DB" || exit 1
    else
      [[ "${LOC_BASE#before:}" =~ ^[A-Za-z0-9_]+$ ]] || { echo "FAIL LOC_BASE=$LOC_BASE is not a file name"; exit 1; }
      if ! sed -e 's/#.*//' -e 's/[[:space:]]//g' "$REPO/sql/MANIFEST" | grep -xF -- "${LOC_BASE#before:}" > /dev/null; then
        "$REPO/tests/lib/build_live.sh" "$DB" || exit 1; fi
      "$REPO/tests/lib/state_before.sh" "$DB" "${LOC_BASE#before:}" || exit 1
    fi
    declare -F zella_after_build > /dev/null && zella_after_build
    P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
    return 0
  fi
  "$REPO/tests/lib/build_live.sh" "$DB" --until zella_message_caller_match || exit 1
  # a suite that drops only what it made records its databases here, right after they are made, before anything else can fail
  declare -F zella_after_build > /dev/null && zella_after_build
  P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
  local f
  for f in zella_admin_plans_page zella_pricing_v11 zella_admin_access_safety zella_live_switches zella_platform_approvers; do
    "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || { echo "FAIL $f.sql (needed first)"; exit 1; }
  done
}
q() { "${P[@]}" -c "$1"; }
# apply and rollback keep their own output, so a failure is reported from the run that failed, never by running the file again
ZLOG=$(mktemp -d); trap 'rm -rf "$ZLOG"' EXIT
# a failed fingerprint stops the test at once (snapshot runs in a subshell, so it signals this shell); never compared
ZMAIN=$$
trap 'echo "FAIL a fingerprint snapshot failed, the test stops: $(grep -m1 ERROR "$ZLOG/snapshot_err" 2> /dev/null)"; fails=$((fails + 1)); loc_done; exit 1' USR1
apply() { "${P[@]}" -f "$REPO/sql/$1.sql" > "$ZLOG/apply_$1" 2>&1; }
apply_err() { grep -m1 ERROR "$ZLOG/apply_$1" 2> /dev/null || echo "no error from the last apply of $1 (the state after it differed)"; }
rollback() { "${P[@]}" -f "$REPO/sql/rollback/$1_rollback.sql" > "$ZLOG/rollback_$1" 2>&1; }
rollback_err() { # the code or first error of the last rollback of $1, without running it again
  grep -m1 -oE 'ROLLBACK_[A-Z_]+' "$ZLOG/rollback_$1" 2> /dev/null || grep -m1 ERROR "$ZLOG/rollback_$1" 2> /dev/null \
    || echo "no error from the last rollback of $1 (the state after it differed)"
}
rollback_try() { rollback "$1"; rollback_err "$1"; } # a rollback a test expects to be refused: runs it once, prints its code
# as <user uuid> <sql> [aal]: runs the statement as that signed in person; prints the result or the error code only
as() {
  local aal=${3:-aal1}
  "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub','$1','role','authenticated','aal','$aal')::text, true) is null; set local role authenticated; $2; commit;" 2>&1 \
    | grep -v '^f$' | sed -E 's/^(psql:[^E]*)?ERROR: +([A-Z][A-Z_]+).*/\2/' | grep -v '^CONTEXT\|^DETAIL\|^HINT\|^PL/pgSQL\|^SQL statement' | head -1
}
# one structure fingerprint plus grants, constraints and comments, so a rollback can be compared with the state before
snapshot() {
  local FP h; FP=$(grep -v '^--' "$REPO/sql/live/fingerprint.sql" | tr -d ';')
  h=$(q "select md5(string_agg(x, '|' order by x)) from (
    select grp || hash || items as x from ($FP) f
    union all select md5(pg_get_functiondef(p.oid)) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.prokind = 'f'
    union all select conrelid::regclass::text || conname || pg_get_constraintdef(oid) from pg_constraint where connamespace = 'public'::regnamespace
    union all select p.oid::regprocedure::text || coalesce(array_to_string(p.proacl, ','), '') from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'
    union all select relname || coalesce(array_to_string(relacl, ','), '') || relrowsecurity from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and relkind = 'r'
    union all select key || value::text from public.platform_settings
    union all select 'archive:' || migration || signature from public.zella_function_archive) s" 2> "$ZLOG/snapshot_err") || h=
  # a failed snapshot never matches anything, so a broken fingerprint query can't pass as an exact restore
  [[ "$h" =~ ^[0-9a-f]{32}$ ]] && echo "$h" || { echo "SNAPSHOT_FAILED $(date +%s%N) $RANDOM"; kill -USR1 "$ZMAIN"; return 1; }
}
U=d1000000-0000-0000-0000-0000000000
# people: 01 owner A, 02 admin A, 03 manager A, 04 staff A, 05 viewer A, 06 owner B, 07 platform owner, 08 support admin
# (businesses.view), 09 platform manager (businesses.manage), 10 partner, 11 admin B
loc_people() {
  q "insert into auth.users (id, email, invited_at) select ('${U}' || lpad(i::text, 2, '0'))::uuid, 'person' || i || '@locations.test', now() from generate_series(1, 11) i" > /dev/null
  q "insert into public.platform_admins (user_id, role) values ('${U}07','zella_owner'), ('${U}08','support_admin'), ('${U}09','platform_operations'), ('${U}10','read_only_admin')" > /dev/null
  q "delete from public.platform_role_permissions where role in ('support_admin','platform_operations');
     insert into public.platform_role_permissions (role, permission) values ('support_admin','businesses.view'), ('platform_operations','businesses.view'), ('platform_operations','businesses.manage')" > /dev/null
}
mkbiz() { q "insert into public.businesses (name, onboarding_status, timezone) values ('$1', 'active', '${2:-America/New_York}') returning id" | head -1; }
member() { q "insert into public.business_members (business_id, user_id, role, status) values ('$1','$2','$3','active') returning id" | head -1; }
# in_production f: sql/f.sql is in sql/MANIFEST (production has it); with LOC_BASE=now a suite doesn't apply it again
in_production() { sed -e 's/#.*//' -e 's/[[:space:]]//g' "$REPO/sql/MANIFEST" | grep -x -- "$1" > /dev/null; }
loc_done() { echo "$passes passed, $fails failed"; [ "$fails" = 0 ]; }
# as the server (service_role), for the live switch functions that take a verified actor
srv() { "${P[@]}" -c "set client_min_messages = warning" -c "set role service_role" -c "$1" 2>&1 | sed -E 's/^(psql:[^E]*)?ERROR: +([A-Z][A-Z_]+).*/\2/' | head -1; }
industry() { q "update public.businesses set industry_id = (select id from public.industries where slug = '$2') where id = '$1'" > /dev/null; }
plan() { # business tier [locations included]
  q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, setup_fee_cents, minutes, texts, emails, team_seats,
     phone_numbers, locations, languages, idempotency_key, values_hash, created_by)
     values ('$1', coalesce((select max(version) + 1 from public.business_plans where business_id = '$1'), 1), '$2', 'monthly', 109900, 0, 100, 100, 100, 5, ${3:-1}, ${3:-1}, array['en'],
             'loc-' || gen_random_uuid(), 'h', '${U}07')" 2>&1 | sed -E 's/^(psql:[^E]*)?ERROR: +([A-Z][A-Z_]+).*/\2/' | grep -v '^$' | head -1
}
# names the business as the pilot and turns the switch on with the owner (07) and the partner (10)
pilot_on() {
  q "update public.locations set created_at = created_at - interval '15 days' where is_main" > /dev/null
  srv "select public.zella_platform_partner_set('${U}07', '${U}10', 'The owner names the partner')" > /dev/null
  as "${U}07" "select public.zella_location_pilot_set('$1', 'Pilot business chosen by the owner')" aal2 > /dev/null
  local id; id=$(srv "select public.zella_live_switch_request_on('${U}07', 'locations_pilot_enabled', null, 'Start the Locations pilot')")
  srv "select public.zella_live_switch_decide('${U}10', '$id', true, 'ON', 'Partner agrees')" > /dev/null
}
# every locations file in order
LOC_FILES=(zella_locations zella_location_reservations zella_location_pilot zella_location_lifecycle zella_location_go_live zella_location_book_anyway
  zella_location_time_zone zella_location_screens zella_location_close_choices zella_location_numbers zella_location_emails)
apply_until() { local f; for f in "${LOC_FILES[@]}"; do [ "$f" = "$1" ] && return 0; apply $f || { bad "needs $f: $(apply_err $f)"; loc_done; exit 1; }; done; }
# the standard apply, again, rollback, again, apply checks for one file
apply_cycle() {
  local M=$1 BEFORE AFTER
  BEFORE=$(snapshot)
  apply $M && ok "applies" || { bad "apply: $(apply_err $M)"; loc_done; exit 1; }
  AFTER=$(snapshot)
  apply $M && [ "$(snapshot)" = "$AFTER" ] && ok "applies again with no change (safe to run twice)" || bad "second apply: $(apply_err $M)"
  rollback $M && [ "$(snapshot)" = "$BEFORE" ] && ok "rollback restores everything exactly" || bad "rollback: $(rollback_err $M)"
  rollback $M && [ "$(snapshot)" = "$BEFORE" ] && ok "rollback runs twice" || bad "second rollback"
  apply $M && [ "$(snapshot)" = "$AFTER" ] && ok "applies again after the rollback, to the same state" || bad "re-apply"
}
# shared by tests/location_reservations and tests/owner_scenarios (DB-9 "even concurrently"); needs q, P and TMPD.
# Sets RACE_OVERLAP (yes when the two transactions really overlapped) and RACE_SEEN (what the database saw).
race() { # a b wait|nowait: two sessions write; the first holds its transaction open until the second is seen at the database
  # wait: the second must be seen waiting on a lock while the first is still open (the two transactions overlap)
  # nowait: the second must finish while the first is still open (nothing made it wait)
  local a=$1 b=$2 want=${3:-wait} i p2
  RACE_OVERLAP=no
  ( PGAPPNAME=zrace1 "${P[@]}" -c "begin" -c "$a" -c "select pg_sleep(8)" -c "commit" > "$TMPD/r1" 2>&1 ) &
  local up=no
  for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zrace1' and query like 'select pg_sleep%'")" = 1 ] && { up=yes; break; }; sleep 0.1; done
  # a barrier: session 2 starts only once session 1 has written and holds its transaction; otherwise the race isn't run (and fails)
  if [ "$up" != yes ]; then RACE_SEEN="session 1 never reached its open transaction"; echo "RACE_NOT_RUN" > "$TMPD/r2"; wait; return; fi
  ( PGAPPNAME=zrace2 "${P[@]}" -c "begin" -c "$b" -c "commit" > "$TMPD/r2" 2>&1 ) & p2=$!
  for i in $(seq 70); do
    if [ "$want" = wait ]; then
      [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zrace2' and wait_event_type = 'Lock'")" = 1 ] && { RACE_OVERLAP=yes; break; }
    elif ! kill -0 "$p2" 2> /dev/null; then
      [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zrace1' and query like 'select pg_sleep%'")" = 1 ] && RACE_OVERLAP=yes; break
    fi
    sleep 0.1
  done
  RACE_SEEN=$(q "select coalesce(string_agg(application_name || ':' || coalesce(wait_event_type, '-') || ':' || left(query, 40), '; '), 'none') from pg_stat_activity where datname = current_database() and application_name like 'zrace%'")
  wait
}
