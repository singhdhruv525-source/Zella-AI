#!/bin/bash
# M10 "Fix the registration" (owner decision D-93, 4 Dec 2026): the business sees what the carriers said and taps
# "Send it again"; the Zella Voice team resubmits by hand (no provider integration). sql/zella_texting_registration_send_again.sql
# on sql/zella_texting_registration.sql (D1).
# Checks: before the file the business can't ask (the gap); read committed only; apply, again, exact rollback, again,
# apply; owner and admin ask; manager, staff, viewer and another business can't (TEN-3, TEN-7, TEN-9); only while the
# registration needs a change; one open request (asking again changes nothing); audited (DB-13) and a platform alert;
# the business's members read their own request, another business can't (TEN-2); once Zella Voice records a new
# submission the request is no longer open, and a later rejection allows a new one; two step sign in once set up
# (SEC-17); nothing calls a provider; the rollback refuses once a request is recorded; every member reads whether the
# business has an active number and texting is switched on (zella_texting_customer_state), never the number, and an
# unused two step sign in gets MFA_REQUIRED there, never "no number" (CodeAnt review of #276).
# Isolated server only (QA-1); fake businesses and people (SEC-4).
#   tests/texting_send_again/run.sh       (DB and ZPG_TEMPLATE: run-unique names by default)
set -u
ZSFX="$$_$RANDOM"; DB=${DB:-${ZT_DB:-ztsa_run_$ZSFX}}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-ztsa_tpl_$ZSFX}
. "$(dirname "$0")/../locations/lib.sh"
M=zella_texting_registration_send_again
# Test databases (the name claim of tests/resend_lock_order/run.sh, #740): run-unique names, the isolation check before
# anything connects, a claim on both names held for the whole run, the database refused if it already exists, and on
# exit only what this run made is dropped, each by the OID recorded right after the build (also after a failed build).
PQ=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres)
for n in "$DB" "$ZPG_TEMPLATE"; do
  [[ "$n" =~ ^[a-z0-9_]+$ ]] || { echo "REFUSED: database name $n (lower case letters, digits and _ only)"; exit 1; }
done
[ "$DB" != "$ZPG_TEMPLATE" ] || { echo "REFUSED: the database and the template must differ"; exit 1; }
. "$REPO/tests/lib/isolated_guard.sh"
for n in "$DB" "$ZPG_TEMPLATE"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1; done
dboid() { "${PQ[@]}" -c "select oid from pg_database where datname = '$1'"; }
lookup() {   # $1 a name, $2 the variable to set: its OID or ''; a failed lookup refuses the run, nothing dropped or made
  local o; o=$(dboid "$1") || { echo "REFUSED: could not check whether database $1 exists ($ZPG_HOST port $ZPG_PORT); nothing was dropped or made"; exit 1; }
  printf -v "$2" '%s' "$o"; }
ZLKERR=$(mktemp)
coproc ZLK { exec "${PQ[@]}" 2> "$ZLKERR"; }
ZLK_PID=$ZLK_PID
trap 'kill "$ZLK_PID" 2> /dev/null; rm -f "$ZLKERR"; rm -rf "$ZLOG"' EXIT   # until the full cleanup below
zlock() {   # $1 a database name: 0 when this run now holds it; 1 when another run does; 2 when the server did not answer
  local got=""
  { echo "select pg_try_advisory_lock(hashtextextended('zella_test_db:' || '$1', 0));" >&"${ZLK[1]}"; } 2> /dev/null
  read -r -t 10 got <&"${ZLK[0]}" 2> /dev/null
  case "$got" in t) return 0;; f) return 1;; esac
  echo "REFUSED: could not open the lock session to the test server ($ZPG_HOST port $ZPG_PORT)$(kill -0 "$ZLK_PID" 2> /dev/null || echo '; it has stopped'): $(head -3 "$ZLKERR")"
  return 2; }
claimed() { case $1 in 0) return 0;; 1) echo "REFUSED: another run is using the name $2 (set $3 to a new name)";; esac; exit 1; }
zlock "$DB"; claimed $? "$DB" DB
lookup "$DB" have; [ -z "$have" ] || { echo "REFUSED: database $DB already exists; this run uses only a database it makes (set DB to a new name)"; exit 1; }
zlock "$ZPG_TEMPLATE"; claimed $? "$ZPG_TEMPLATE" ZPG_TEMPLATE   # claimed whether or not it exists
TPL_NEW=0; lookup "$ZPG_TEMPLATE" have; [ -z "$have" ] && TPL_NEW=1
export ZELLA_NAME_CLAIMED="$DB $ZPG_TEMPLATE"
OWN_OID=""; TPL_OID=""
zdrop() {   # $1 a database this run made, $2 its OID as made ('' = not recorded: nothing is dropped); a failed drop fails
  local o; o=$(dboid "$1") || { echo "FAIL cleanup: $1 could not be checked; it is kept" >&2; return 1; }
  [ -n "$o" ] || return 0
  [ -n "$2" ] || { echo "FAIL cleanup: $1 has no recorded OID from this run; it is kept" >&2; return 1; }
  if [ "$o" = "$2" ]; then
    "${PQ[@]}" -c "comment on database \"$1\" is null" > /dev/null 2>&1   # unmark a template before it is dropped
    "${PQ[@]}" -c "drop database \"$1\" with (force)" > /dev/null || { echo "FAIL cleanup: could not drop $1" >&2; return 1; }
  else echo "FAIL cleanup: $1 is not the database this run made (OID $o, made $2); it is kept" >&2; return 1; fi
}
cleanup() { local rc=$? c=0; zdrop "$DB" "$OWN_OID" || c=1; if [ "$TPL_NEW" = 1 ]; then zdrop "$ZPG_TEMPLATE" "$TPL_OID" || c=1; fi
  kill "$ZLK_PID" 2> /dev/null; rm -f "$ZLKERR"; rm -rf "$ZLOG"; [ "$c" = 0 ] || exit 1; exit "$rc"; }
trap cleanup EXIT
zella_after_build() { OWN_OID=$(dboid "$DB") || OWN_OID=""
  if [ "$TPL_NEW" = 1 ]; then TPL_OID=$(dboid "$ZPG_TEMPLATE") || TPL_OID=""; fi; return 0; }
# loc_build, with the OIDs recorded right after the build, whether or not it passed
"$REPO/tests/lib/build_live.sh" "$DB"; built=$?
zella_after_build
[ "$built" = 0 ] || { echo "FAIL build"; exit 1; }
[ -n "$OWN_OID" ] || { echo "FAIL the database's OID was not recorded; $DB is kept"; exit 1; }
[ "$TPL_NEW" = 0 ] || [ -n "$TPL_OID" ] || { echo "FAIL the template's OID was not recorded; $ZPG_TEMPLATE is kept (drop it by hand)"; exit 1; }
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
for f in zella_admin_plans_page zella_pricing_v11 zella_admin_access_safety zella_live_switches zella_platform_approvers; do
  "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || { echo "FAIL $f.sql (needed first)"; exit 1; }
done
loc_people
q "insert into public.platform_role_permissions (role, permission) values ('platform_operations', 'comms.manage')" > /dev/null
BA=$(mkbiz 'Test Acme Salons' 'America/Chicago'); BB=$(mkbiz 'Test Other Diner' 'America/Denver')
member "$BA" "${U}01" owner > /dev/null; member "$BA" "${U}02" admin > /dev/null; member "$BA" "${U}03" manager > /dev/null
member "$BA" "${U}04" staff > /dev/null; member "$BA" "${U}05" viewer > /dev/null
member "$BB" "${U}06" owner > /dev/null; member "$BB" "${U}11" admin > /dev/null
apply zella_texting_registration || { bad "needs zella_texting_registration: $(apply_err zella_texting_registration)"; loc_done; exit 1; }
reg() { as "${U}09" "select public.zella_admin_set_texting_registration('$1', '$2', 'Carrier result recorded', 'camp_1', ${3:-null}) ->> 'status'" aal2; }
again() { as "$1" "select public.zella_texting_registration_send_again('$2', ${3:-null}) ->> '${4:-changed}'" "${5:-aal1}"; }
reg "$BA" submitted > /dev/null; reg "$BA" rejected "'The sample messages must show how people opt out'" > /dev/null
reg "$BB" submitted > /dev/null; reg "$BB" rejected "'Website does not match the brand name'" > /dev/null

# ---- the gap, before the file
[ "$(again "${U}01" "$BA" | grep -c 'does not exist')" = 1 ] && ok "before: the business has no way to ask for its registration to be sent again (the gap D-93 closes)" || bad "before"
[ "$(as "${U}05" "select public.zella_texting_customer_state('$BA')" | grep -c 'does not exist')" = 1 ] \
  && ok "before: a member can't ask the server whether customer texts can go (the card read business_phone_numbers through row security)" || bad "before: customer state"

# ---- read committed only, then the standard cycle
e=$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$REPO/sql/$M.sql" 2>&1 | grep -m1 -o 'ISOLATION_REQUIRED')
[ "$e" = ISOLATION_REQUIRED ] && ok "refuses to run at repeatable read" || bad "isolation: $e"
# ---- a busy table: the file waits at most its lock timeout, then refuses and changes nothing (AI-12). A real second
# session holds a read lock on the table (as a text being prepared would) until the apply has been refused
APP="ztsa_hold_$ZSFX"
coproc HOLD { exec env PGAPPNAME="$APP" "${P[@]}" 2>&1; }
echo "begin; lock table public.texting_registrations in access share mode; select 'held';" >&"${HOLD[1]}"
read -r -t 30 held <&"${HOLD[0]}" || held=""
S0=$(snapshot)
w=$( { "${P[@]}" -c "select 1" > /dev/null; for i in $(seq 1 300); do
  n=$(q "select pg_stat_clear_snapshot(); select count(*) from pg_locks l join pg_stat_activity a using (pid) where a.application_name = '$APP' and a.datname = current_database() and l.relation = 'public.texting_registrations'::regclass and l.granted" | tail -1)
  [ "$n" = 1 ] && { echo held; break; }; done; } )
t0=$(date +%s); PGOPTIONS="-c statement_timeout=60s" apply $M; t1=$(date +%s)   # a file without its own timeout fails here, never hangs
echo "rollback;" >&"${HOLD[1]}"; echo '\q' >&"${HOLD[1]}"; wait "$HOLD_PID" 2> /dev/null
[ "$held/$w" = "held/held" ] && grep -q 'lock timeout' "$ZLOG/apply_$M" && [ $((t1 - t0)) -lt 30 ] && [ "$(snapshot)" = "$S0" ] \
  && ok "a table busy in another session: the file stops at its lock timeout and changes nothing" || bad "lock timeout: $held/$w $(apply_err $M)"
# ---- the rollback gives the table's grants back exactly (backend review of #276, DB-4): Supabase gives service_role
# every privilege by default (sql/baseline/10_table_grants.sql), so the table is seeded that way; raw relacl and every
# column's attacl are compared before the apply and after the rollback
q "grant all on public.texting_registrations to service_role" > /dev/null
# and a grant made by another role than the one that runs the files (CodeAnt nitpick on #276): its aclitem names that
# role as grantor, and the rollback must give it back with that grantor. Two run-unique roles, dropped right after
ZG="zr_tsa_g_$ZSFX"; ZH="zr_tsa_h_$ZSFX"
q "create role $ZG nologin; create role $ZH nologin; grant select on public.texting_registrations to $ZG with grant option" > /dev/null
"${P[@]}" -c "set role $ZG" -c "grant select on public.texting_registrations to $ZH" > /dev/null
ACL="select c.relacl::text || ' | ' || coalesce((select string_agg(a.attname || '=' || a.attacl::text, ',' order by a.attnum) from pg_attribute a
       where a.attrelid = c.oid and a.attnum > 0 and not a.attisdropped and a.attacl is not null), '-') from pg_class c where c.oid = 'public.texting_registrations'::regclass"
ACL0=$(q "$ACL")
apply $M || bad "apply for the grants check: $(apply_err $M)"
[ "$(q "$ACL")" != "$ACL0" ] && ok "the file changes the members' read of the table (the check can see a change)" || bad "acl unchanged by the apply"
rollback $M || bad "rollback for the grants check: $(rollback_err $M)"
ACL1=$(q "$ACL")
[ "$ACL1" = "$ACL0" ] && ok "the rollback gives back the table's grants exactly, service_role's full set included ($ACL0)" || bad "grants: before [$ACL0] after [$ACL1]"
[[ "$ACL0" == *"$ZH=r/$ZG"* ]] && [[ "$ACL1" == *"$ZH=r/$ZG"* ]] && ok "a grant made by another role comes back with that role as its grantor" || bad "grantor: before [$ACL0] after [$ACL1] $(rollback_err $M)"
q "revoke all on public.texting_registrations from $ZG cascade; drop role $ZH; drop role $ZG" > /dev/null || bad "could not drop the test roles $ZG and $ZH"
[ "$(q "select count(*) from public.zella_migration_values where migration = '$M'")" = 0 ] && ok "and its record of them is removed" || bad "acl record kept"
apply_cycle $M

# ---- who may ask (D-93, §27)
r="$(again "${U}03" "$BA")/$(again "${U}04" "$BA")/$(again "${U}05" "$BA")/$(again "${U}06" "$BA")/$(again "${U}11" "$BA")"
[ "$r" = "NOT_ALLOWED/NOT_ALLOWED/NOT_ALLOWED/NOT_ALLOWED/NOT_ALLOWED" ] && ok "manager, staff, viewer and another business's owner and admin can't ask for A" || bad "refusals $r"
[ "$(q "select count(*) from public.texting_registrations where fix_requested_at is not null")" = 0 ] && ok "a refusal changes nothing" || bad "refusal wrote"
[ "$(again "${U}02" "$BA" "'Updated the website on the business page'")/$(again "${U}01" "$BA")" = "true/false" ] && ok "an admin asks; asking again while it is open changes nothing" || bad "admin ask"
[ "$(q "select fix_requested_by || '/' || fix_note || '/' || status from public.texting_registrations where business_id = '$BA'")" = "${U}02/Updated the website on the business page/rejected" ] \
  && ok "who asked and the note are kept; the status stays rejected until Zella Voice resubmits (NN-11)" || bad "row"
[ "$(again "${U}06" "$BB")" = true ] && ok "business B's owner asks for B" || bad "owner B"
[ "$(q "select count(*) from public.audit_logs where action = 'comms.texting_registration_send_again' and business_id = '$BA' and user_id = '${U}02' and new_data ->> 'by' = 'admin'")/$(q "select count(*) from public.audit_logs where action = 'comms.texting_registration_send_again'")" = "1/2" ] \
  && ok "each request is audited once, naming the role (DB-13)" || bad "audit"
[ "$(q "select count(*) from public.platform_alerts where kind = 'texting_registration_send_again' and business_id = '$BA'")" = 1 ] && ok "a platform alert asks the Zella Voice team to resubmit" || bad "alert"
[ "$(as "${U}05" "select fix_requested_at is not null from public.texting_registrations where business_id = '$BA'")/$(as "${U}01" "select count(*) from public.texting_registrations where business_id = '$BB'")" = "t/0" ] \
  && ok "the business's members read their own request; another business's row stays hidden (TEN-2)" || bad "read"
# the owner's or admin's note and who asked are for owners and admins only (owner, 6 Dec 2026: this file adds no new
# exposure; tenant isolation review of #276): no member reads those two columns from the table, everyone keeps the
# rest, and only an owner or admin of that business gets them, through zella_texting_registration_fix_request
denied() { as "$1" "select $2 from public.texting_registrations where business_id = '$BA'" | grep -c 'permission denied'; }
r=""; for u in 01 02 03 04 05; do r="$r$(denied "${U}$u" fix_note)$(denied "${U}$u" fix_requested_by)"; done
[ "$r" = 1111111111 ] && ok "no member (owner, admin, manager, staff, viewer) reads the note or who asked from the table" || bad "columns readable: $r"
[ "$(as "${U}03" "select status || '/' || (fix_requested_at is not null)::text from public.texting_registrations where business_id = '$BA'")" = "rejected/true" ] \
  && ok "a manager still reads the status and when it was asked (main's member read is unchanged)" || bad "manager status"
fr() { as "$1" "select public.zella_texting_registration_fix_request('$2') ->> '${3:-fix_note}'" "${4:-aal1}"; }
# nor through the audit log every member reads (CodeAnt on #276): the request's row says who asked, as every audited
# action does (DB-13), and whether a note was given, never the note's words
[ "$(as "${U}05" "select count(*) from public.audit_logs where action = 'comms.texting_registration_send_again' and business_id = '$BA' and new_data::text like '%Updated the website%'")" = 0 ] \
  && [ "$(q "select (new_data ->> 'note_given') || '/' || (new_data ? 'note')::text from public.audit_logs where action = 'comms.texting_registration_send_again' and business_id = '$BA' and user_id = '${U}02'")" = "true/false" ] \
  && ok "the business's audit log says a note was given, never its words" || bad "audit note: $(q "select new_data from public.audit_logs where action = 'comms.texting_registration_send_again' and business_id = '$BA' limit 1")"
[ "$(fr "${U}01" "$BA")/$(fr "${U}02" "$BA" fix_requested_by)" = "Updated the website on the business page/${U}02" ] && ok "an owner and an admin read the note and who asked" || bad "owner/admin read: $(fr "${U}01" "$BA")"
[ "$(fr "${U}03" "$BA")/$(fr "${U}04" "$BA")/$(fr "${U}05" "$BA")/$(fr "${U}06" "$BA")/$(fr "${U}11" "$BA")" = "NOT_ALLOWED/NOT_ALLOWED/NOT_ALLOWED/NOT_ALLOWED/NOT_ALLOWED" ] \
  && ok "manager, staff, viewer and another business's owner and admin can't read A's note" || bad "note refusals"
[ "$("${P[@]}" -c "set role anon" -c "select public.zella_texting_registration_fix_request('$BA')" 2>&1 | grep -c 'permission denied')" = 1 ] && ok "anonymous callers can't read it" || bad "anon read"

# ---- only while it needs a change; a new submission closes the request; a later rejection opens a new one
reg "$BA" submitted > /dev/null
[ "$(again "${U}01" "$BA")" = NOT_REJECTED ] && ok "once Zella Voice records the new submission, there is nothing to send again" || bad "submitted"
reg "$BA" rejected "'Opt out wording still missing'" > /dev/null
[ "$(again "${U}01" "$BA")" = true ] && ok "a later rejection allows a new request" || bad "new request"
# a later rejection that carries the same time as the one answered (CodeAnt nitpick on #276: one transaction's now(),
# or a carrier time entered twice) is still a new rejection: the request is matched by the rejection's own number
q "update public.texting_registrations set status = 'submitted' where business_id = '$BA'; update public.texting_registrations set status = 'rejected' where business_id = '$BA'" > /dev/null
[ "$(again "${U}01" "$BA")" = true ] && ok "a later rejection with the same time as the one answered allows a new request" || bad "same time rejection: $(again "${U}01" "$BA")"
[ "$(again "${U}01" "$BA")" = false ] && ok "and asking again for that rejection changes nothing" || bad "same time, second ask"
BC=$(mkbiz 'Test Coast Salon' 'America/Los_Angeles'); q "insert into auth.users (id, email, invited_at) values ('${U}12', 'person12@locations.test', now())" > /dev/null
member "$BC" "${U}12" owner > /dev/null
[ "$(again "${U}12" "$BC")" = NOT_REJECTED ] && ok "a business with no registration can't ask" || bad "no row"
reg "$BC" approved > /dev/null
[ "$(again "${U}12" "$BC")" = NOT_REJECTED ] && ok "an approved registration can't be sent again" || bad "approved"

# ---- two step sign in; anonymous; nothing calls a provider
reg "$BB" submitted > /dev/null; reg "$BB" rejected "'Brand name differs'" > /dev/null
q "insert into auth.mfa_factors (id, user_id, factor_type, status) values (gen_random_uuid(), '${U}06', 'totp', 'verified')" > /dev/null
[ "$(again "${U}06" "$BB" null changed aal1)/$(again "${U}06" "$BB" null changed aal2)" = "MFA_REQUIRED/true" ] && ok "an owner with two step sign in set up must use it (SEC-17)" || bad "mfa"
[ "$("${P[@]}" -c "set role anon" -c "select public.zella_texting_registration_send_again('$BA', null)" 2>&1 | grep -c 'permission denied')" = 1 ] && ok "anonymous callers can't run it" || bad "anon"
! grep -qiE "http|net\.|pg_net|telnyx|provider_call" "$REPO/sql/$M.sql" && ok "nothing in the file calls a provider (D-93: resubmitted by hand)" || bad "provider"

# ---- what the card says about customer texts (CodeAnt review of #276): any member asks the server whether the
# business has an active Zella Voice number and whether Zella Voice texting is switched on (sms_live, read as the sender
# reads it); yes or no only, never the number. Row security hides business_phone_numbers from a member who set up two
# step sign in and hasn't used it (zella_mfa_required), so an empty read there is not "no number": the server answers
# MFA_REQUIRED instead, and the card says it couldn't check
cs() { as "$1" "select public.zella_texting_customer_state('$2') ->> '$3'" "${4:-aal1}"; }
SMS0=$(q "select value::text from public.platform_settings where key = 'sms_live'")
q "insert into public.platform_settings (key, value) values ('sms_live', 'false'::jsonb) on conflict (key) do update set value = excluded.value" > /dev/null
r=""; for u in 01 02 03 04 05; do r="$r$(cs "${U}$u" "$BA" has_active_number)/$(cs "${U}$u" "$BA" texts_live) "; done
[ "$r" = "false/false false/false false/false false/false false/false " ] && ok "every member of A (owner to viewer) reads: no active number, texting switched off" || bad "customer state, no number: $r"
for b in "$BA" "$BB" "$BC"; do plan "$b" apex 3 > /dev/null; done   # a number needs a plan that allows it (zella_phone_capacity_trg)
n=$(q "insert into public.business_phone_numbers (business_id, e164, status) values ('$BA', '+15555550177', 'active'), ('$BC', '+15555550178', 'paused') returning 1" 2>&1 | grep -c '^1$')
[ "$n/$(cs "${U}05" "$BA" has_active_number)/$(cs "${U}12" "$BC" has_active_number)" = "2/true/false" ] && ok "an active number counts; a paused one doesn't (as zella_text_sender)" || bad "active number: $n/$(cs "${U}05" "$BA" has_active_number)/$(cs "${U}12" "$BC" has_active_number)"
q "update public.platform_settings set value = 'true'::jsonb where key = 'sms_live'" > /dev/null
[ "$(cs "${U}04" "$BA" texts_live)" = true ] && ok "texts_live follows the platform switch sms_live" || bad "texts_live on: $(cs "${U}04" "$BA" texts_live)"
if [ -n "$SMS0" ]; then q "update public.platform_settings set value = '$SMS0'::jsonb where key = 'sms_live'" > /dev/null; else q "delete from public.platform_settings where key = 'sms_live'" > /dev/null; fi
[ "$(as "${U}05" "select string_agg(k, ',' order by k) from jsonb_object_keys(public.zella_texting_customer_state('$BA')) k")" = "has_active_number,texts_live" ] \
  && ok "the answer is two yes or no facts, never the number" || bad "customer state keys"
[ "$(cs "${U}06" "$BA" has_active_number)/$(cs "${U}11" "$BA" has_active_number)/$(cs "${U}09" "$BA" has_active_number)" = "NOT_ALLOWED/NOT_ALLOWED/NOT_ALLOWED" ] \
  && ok "another business's owner and admin, and someone who isn't a member, can't ask about A (TEN-2)" || bad "customer state refusals"
[ "$("${P[@]}" -c "set role anon" -c "select public.zella_texting_customer_state('$BA')" 2>&1 | grep -c 'permission denied')" = 1 ] && ok "anonymous callers can't ask" || bad "anon customer state"
# the trap the card fell into: B's owner set up two step sign in (above) and signed in without it; B has an active number
n=$(q "insert into public.business_phone_numbers (business_id, e164, status) values ('$BB', '+15555550179', 'active') returning 1" 2>&1 | grep -c '^1$')
[ "$n" = 1 ] && [ "$(as "${U}06" "select status from public.texting_registrations where business_id = '$BB'")/$(as "${U}06" "select count(*) from public.business_phone_numbers where business_id = '$BB'")" = "rejected/0" ] \
  && ok "(the trap) at aal1 B's owner reads the registration but no number from the table, though B has one" || bad "trap setup"
[ "$(cs "${U}06" "$BB" has_active_number aal1)/$(cs "${U}06" "$BB" has_active_number aal2)" = "MFA_REQUIRED/true" ] \
  && ok "the server never answers 'no number' there: MFA_REQUIRED at aal1, the truth at aal2 (SEC-17)" || bad "customer state mfa: $(cs "${U}06" "$BB" has_active_number aal1)"

# ---- a request that waited behind a rejection is recorded after it (CodeAnt, PR #276): the time is taken once the row
# lock is held, never the request's start, so it stays open (not hidden as older than the rejection it answers)
member "$BC" "${U}13" admin > /dev/null
q "update public.texting_registrations set status = 'submitted', rejected_at = null, rejection_reason = null, fix_requested_at = null, fix_requested_by = null, fix_note = null where business_id = '$BC'" > /dev/null
( "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub','${U}12','role','authenticated','aal','aal1')::text, true) is null; set local role authenticated; select pg_sleep(0.6); select public.zella_texting_registration_send_again('$BC', null) ->> 'changed'; commit;" > "$ZLOG/race_req" 2>&1 ) &
REQ=$!
sleep 0.2
"${P[@]}" -c "begin; select 1 from public.texting_registrations where business_id = '$BC' for update; select pg_sleep(1); update public.texting_registrations set status = 'rejected', rejected_at = now(), rejection_reason = 'Late rejection in the race test' where business_id = '$BC'; commit;" > /dev/null 2>&1
wait $REQ
[ "$(grep -cx 'true' "$ZLOG/race_req")/$(q "select (fix_requested_at >= rejected_at and fix_requested_for = rejected_at and fix_requested_seq = rejection_seq)::text from public.texting_registrations where business_id = '$BC'")" = "1/true" ] \
  && ok "a request that waited behind the rejection is recorded after it, so it is open" || bad "race: $(tr '\n' ' ' < "$ZLOG/race_req") / $(q "select fix_requested_at, rejected_at from public.texting_registrations where business_id = '$BC'")"

# ---- a rejection recorded by an admin whose transaction started before a request (its rejected_at, now(), is older
# than the request) still allows a new request: the request names the rejection it answers, never an order of times
# (CodeAnt P2 on #276)
q "update public.texting_registrations set rejected_at = fix_requested_at - interval '1 second', rejection_reason = 'Rejected again, recorded late'
    where business_id = '$BC'" > /dev/null
[ "$(again "${U}12" "$BC")" = true ] && ok "a later rejection with an older time still allows a new request" || bad "late older rejection: $(again "${U}12" "$BC")"
[ "$(again "${U}12" "$BC")" = false ] && ok "and asking again for that same rejection changes nothing" || bad "second ask"

# ---- the rollback keeps the record
rollback $M; [ "$(rollback_err $M)" = ROLLBACK_BLOCKED ] && ok "the rollback refuses once a request is recorded (roll forward)" || bad "rollback blocked: $(rollback_err $M)"
loc_done || exit 1
