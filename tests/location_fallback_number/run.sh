#!/usr/bin/env bash
# D-273 for locations (sql/zella_location_fallback_number.sql): a location's own fallback number is never a Zella Voice number.
# On an isolated copy of today's production (QA-1); fake businesses and numbers (SEC-4); nothing is sent.
#   tests/location_fallback_number/run.sh       (run-unique names by default)
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
# applied with zella_fallback_number_required just before it: production before both, then production now
. "$REPO/tests/lib/own_state.sh" zella_location_fallback_number zella_fallback_number_required
ZSFX="$$_$RANDOM"; DB=${DB:-zlfn_run_$ZSFX}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zlfn_tpl_$ZSFX} LOC_BASE=now
. "$(dirname "$0")/../locations/lib.sh"; . "$REPO/tests/lib/name_claim.sh"
TMPD=$(mktemp -d); zclaim_on_exit() { rm -rf "$ZLOG" "$TMPD"; }
M=zella_location_fallback_number; N=zella_fallback_number_required
zclaim_init "$DB" "$ZPG_TEMPLATE"; zclaim_build ${zown_until:+--until "$zown_until"} || { echo "FAIL build"; exit 1; }
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
loc_people
A=$(mkbiz 'Test Acme Salons'); B=$(mkbiz 'Test Other Diner'); C=$(mkbiz 'Test Paused Spa')
member "$A" "${U}01" owner > /dev/null; member "$A" "${U}03" manager > /dev/null; member "$B" "${U}06" owner > /dev/null
q "insert into public.business_phone_numbers (business_id, e164, status) values ('$A', '+15125550201', 'active'), ('$B', '+15125550202', 'active'), ('$C', '+15125550203', 'active'), ('$C', '+15125550204', 'paused')" > /dev/null
q "update public.businesses set suspended_at = now(), suspension_reason = 'Test' where id = '$C'" > /dev/null
loc() { q "select id from public.locations where business_id = '$1' and is_main"; }
# a business's main location is there already, or made here
for b in "$A" "$B"; do [ -n "$(loc "$b")" ] || q "insert into public.locations (business_id, name, status, is_main) values ('$b', 'Main', 'active', true)" > /dev/null; done
LA=$(loc "$A"); LB=$(loc "$B"); [ -n "$LA" ] && [ -n "$LB" ] || { bad "fixture: main locations"; loc_done; exit 1; }
err() { sed -nE 's/^.*ERROR: +([A-Z_]+).*/\1/p' | head -1; }
# set <person> <location> <transfer> <fallback or empty>: the app's own function; prints ok or the code
set_() { local v="{\"transfer_number\": \"$3\"$([ -n "$4" ] && echo ", \"fallback_number\": \"$4\"")}"
  r=$(as "$1" "select 'ok' from public.zella_location_setting_set('$2', 'transfers', '$v', 'Test change')" aal2); echo "$r"; }
fb() { q "select coalesce(value ->> 'fallback_number', 'none') from public.location_settings where location_id = '$1' and setting_key = 'transfers'"; }
num() { q "$1" 2>&1 | err; }

# ---- before
if ! zown_now; then
apply $M; grep -q "VERSION_MISMATCH: apply sql/zella_fallback_number_required.sql first" "$ZLOG/apply_$M" && ok "before $N it refuses, naming it" || bad "dependency: $(apply_err $M)"
apply $N || { bad "apply $N: $(apply_err $N)"; loc_done; exit 1; }
[ "$(set_ "${U}01" "$LA" +15125550301 +15125550202)" = ok ] && [ "$(fb "$LA")" = +15125550202 ] && ok "before: an owner saves another business's Zella Voice number as a location's fallback (the gap)" || bad "before: $(set_ "${U}01" "$LA" +15125550301 +15125550202)"
e=$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$REPO/sql/$M.sql" 2>&1 | grep -m1 -o ISOLATION_REQUIRED); [ "$e" = ISOLATION_REQUIRED ] && ok "refuses repeatable read" || bad "isolation"
apply_cycle $M
else   # production now: the one saved before the file is written past its check
  q "alter table public.location_settings disable trigger zella_location_fallback_guard" > /dev/null
  q "insert into public.location_settings (business_id, location_id, setting_key, value) values ('$A', '$LA', 'transfers', '{\"transfer_number\": \"+15125550301\", \"fallback_number\": \"+15125550202\"}')" > /dev/null || bad "fixture: one saved before"
  q "alter table public.location_settings enable trigger zella_location_fallback_guard" > /dev/null
fi
[ "$(q "select bool_or(has_function_privilege(r, f, 'execute')) from unnest(array['anon','authenticated','service_role']) r, unnest(array['public.zella_location_fallback_guard()', 'public.zella_location_fallback_number_guard()']) f")" = f ] && ok "nobody can call the two trigger functions" || bad "grants"

# ---- the steps file's read only query lists the one saved before
V=$(sed -n '/^-- location-fallback-start/,/^-- location-fallback-end/p' "$REPO/docs/admin/deploy-steps/202612230135-location-fallback-number.md" | grep -v '^--')
[ -n "$V" ] && [ "$(q "$V" | cut -d'|' -f1,2)" = "Test Acme Salons|$(q "select name from public.locations where id = '$LA'")" ] && ok "the deploy steps' read only query lists the location that already holds one" || bad "query: $(q "$V")"
[ "$(set_ "${U}01" "$LA" +15125550302 +15125550202)" = ok ] && ok "one saved before the file, left unchanged, never blocks another edit" || bad "unchanged"

# ---- saving
for n in "+15125550201 its own" "+15125550203 a suspended business's" "+15125550204 a paused"; do
  [ "$(set_ "${U}01" "$LA" +15125550302 "${n%% *}")" = FALLBACK_LOOPS ] && [ "$(fb "$LA")" = +15125550202 ] && ok "refused, nothing changed: ${n#* } Zella Voice number" || bad "$n"; done
[ "$(set_ "${U}01" "$LA" +15125550302 +15125550390)" = ok ] && [ "$(fb "$LA")" = +15125550390 ] && ok "a phone a person answers is saved" || bad "valid"
[ "$(set_ "${U}01" "$LA" +15125550302 +15125550202)" = FALLBACK_LOOPS ] && ok "going back to the old one is refused" || bad "back"
[ "$(set_ "${U}01" "$LA" +15125550302 '')" = ok ] && [ "$(fb "$LA")" = none ] && ok "a location without its own fallback is still fine" || bad "none"
[ "$(set_ "${U}03" "$LA" +15125550302 +15125550390)/$(set_ "${U}06" "$LA" +15125550302 +15125550390)" = NOT_ALLOWED/NOT_ALLOWED ] && ok "a manager and another business's owner still can't change it" || bad "roles"
[ "$(set_ "${U}09" "$LA" +15125550302 +15125550201)" = FALLBACK_LOOPS ] && ok "a Zella Voice admin is refused too" || bad "admin: $(set_ "${U}09" "$LA" +15125550302 +15125550201)"
[ "$(num "insert into public.location_settings (business_id, location_id, setting_key, value) values ('$B', '$LB', 'transfers', '{\"transfer_number\": \"+15125550303\", \"fallback_number\": \"+15125550201\"}')")" = FALLBACK_LOOPS ] && ok "a direct insert is refused" || bad "direct insert"
q "update public.businesses set onboarding_status = 'business_info' where id = '$B'" > /dev/null
[ "$(set_ "${U}06" "$LB" +15125550303 +15125550201)" = FALLBACK_LOOPS ] && ok "in setup too" || bad "setup: $(set_ "${U}06" "$LB" +15125550303 +15125550201)"
[ "$(num "insert into public.location_settings (business_id, location_id, setting_key, value) values ('$B', '$LB', 'greeting', '\"Hello from Main\"')")" = "" ] && ok "other settings are untouched" || bad "greeting"

# ---- a number becoming a Zella Voice number
[ "$(set_ "${U}01" "$LA" +15125550302 +15125550390)" = ok ] || bad "fixture"
[ "$(num "insert into public.business_phone_numbers (business_id, e164, status) values ('$B', '+15125550390', 'active')")" = FALLBACK_NUMBER_REQUIRED ] \
  && [ "$(num "update public.business_phone_numbers set e164 = '+15125550390' where e164 = '+15125550202'")" = FALLBACK_NUMBER_REQUIRED ] && ok "a live location's fallback can't become a Zella Voice number (added or re-numbered)" || bad "register"
q "alter table public.location_settings disable trigger zella_location_fallback_guard; update public.location_settings set value = value || '{\"fallback_number\": \"+15125550204\"}' where location_id = '$LA' and setting_key = 'transfers'; alter table public.location_settings enable trigger zella_location_fallback_guard" > /dev/null
[ "$(num "update public.business_phone_numbers set status = 'active' where e164 = '+15125550204'")" = FALLBACK_NUMBER_REQUIRED ] && ok "nor be switched on" || bad "switch on"
[ "$(num "update public.business_phone_numbers set status = 'paused' where e164 = '+15125550203'")" = "" ] && [ "$(num "insert into public.business_phone_numbers (business_id, e164, status) values ('$B', '+15125550391', 'active')")" = "" ] && ok "pausing one, and any other number, pass" || bad "other numbers"

# ---- both at the same moment: the second waits for the first and is refused
# tests/locations/lib.sh's race(), but each session is waited for by its own id: a bare wait would also wait for the name
# claim's session and never return
race() { # a b: a holds its transaction open until b is seen waiting on a lock
  local p1 p2 i up=no; RACE_OVERLAP=no; : > "$TMPD/r2"
  ( PGAPPNAME=zrace1 "${P[@]}" -c "begin" -c "$1" -c "select pg_sleep(6)" -c "commit" > "$TMPD/r1" 2>&1 ) & p1=$!
  for i in $(seq 60); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zrace1' and query like 'select pg_sleep%'")" = 1 ] && { up=yes; break; }; sleep 0.05; done
  if [ "$up" = yes ]; then
    ( PGAPPNAME=zrace2 "${P[@]}" -c "$2" > "$TMPD/r2" 2>&1 ) & p2=$!
    for i in $(seq 40); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zrace2' and wait_event_type = 'Lock'")" = 1 ] && { RACE_OVERLAP=yes; break; }; sleep 0.05; done
    wait "$p2"
  fi
  wait "$p1"
}
W() { echo "insert into public.location_settings (business_id, location_id, setting_key, value) values ('$A', '$LA', 'transfers', '{\"transfer_number\": \"+15125550302\", \"fallback_number\": \"$1\"}') on conflict (location_id, setting_key) do update set value = excluded.value"; }
R() { echo "insert into public.business_phone_numbers (business_id, e164, status) values ('$B', '$1', 'active')"; }
race "$(R +15125550395)" "$(W +15125550395)"; [ "$RACE_OVERLAP" = yes ] && grep -q FALLBACK_LOOPS "$TMPD/r2" && ok "a number being registered: the save waits, then is refused" || bad "race 1: $RACE_OVERLAP $(cat "$TMPD/r2")"
race "$(W +15125550396)" "$(R +15125550396)"; [ "$RACE_OVERLAP" = yes ] && grep -q FALLBACK_NUMBER_REQUIRED "$TMPD/r2" && ok "a fallback being saved: the registration waits, then is refused" || bad "race 2: $RACE_OVERLAP $(cat "$TMPD/r2")"

# ---- drift, order
if ! zown_now; then
S0=$(snapshot); q "alter table public.location_settings disable trigger zella_location_fallback_guard" > /dev/null
apply $M; a=$(grep -c VERSION_MISMATCH "$ZLOG/apply_$M"); rollback $M; b=$(grep -c ROLLBACK_DRIFT "$ZLOG/rollback_$M"); q "alter table public.location_settings enable trigger zella_location_fallback_guard" > /dev/null
[ "$a" -ge 1 ] && [ "$b" -ge 1 ] && [ "$(snapshot)" = "$S0" ] && ok "a switched off check stops the file and its rollback, changing nothing" || bad "drift $a $b"
q "do \$x\$ begin execute replace(pg_get_functiondef('public.zella_location_fallback_number_guard()'::regprocedure), 'begin', 'begin '); end \$x\$" > /dev/null; S0=$(snapshot)
apply $M; a=$(grep -c VERSION_MISMATCH "$ZLOG/apply_$M"); rollback $M; b=$(grep -c ROLLBACK_DRIFT "$ZLOG/rollback_$M")
[ "$a" -ge 1 ] && [ "$b" -ge 1 ] && [ "$(snapshot)" = "$S0" ] && ok "so does a changed function" || bad "function drift $a $b"
fi
loc_done; ZCLAIM_STATUS=$([ "$fails" = 0 ] && echo 0 || echo 1); exit "$ZCLAIM_STATUS"
