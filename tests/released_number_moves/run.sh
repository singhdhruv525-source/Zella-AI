#!/usr/bin/env bash
# sql/zella_released_number_moves.sql (owner decision D-89) on an ISOLATED copy of production's structure with the not
# yet applied number moves and routing identity files (tests/lib/aiphone_fixtures.sh), never production. Made up people,
# businesses and numbers only; nothing calls a provider. Checks:
#   - before the migration a number released from Maple (A) can be assigned straight to Birch (B) (the gap);
#   - the migration refuses any isolation level but read committed, applies, and applies again;
#   - a released number goes back to its own business as today; to another business it is refused
#     (NUMBER_RELEASED_ELSEWHERE) and nothing is written; through an approved move after the hold it arrives;
#   - nobody but the database owner sees or writes the released numbers, signed-in members of either business included;
#   - wrong roles are refused: members can't add numbers, a read only admin can't release, the preparer can't approve;
#   - a number removed with its whole business is not recorded, and a business's records go with it;
#   - drift is refused by the migration and the rollback; the rollback runs twice and leaves the table's triggers as
#     before; the gap is back after it; the migration applies again.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; DB="zrel_$$"
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "${ZPG_HOST:-/var/lib/postgresql/zella-sec}" "${ZPG_PORT:-55433}" "$DB" || exit 1
cleanup() { psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists $DB" > /dev/null 2>&1; }
trap cleanup EXIT
. "$REPO/tests/lib/aiphone_fixtures.sh" zella_number_moves zella_phone_routing_identity
MIG="$REPO/sql/zella_released_number_moves.sql"; RB="$REPO/sql/rollback/zella_released_number_moves_rollback.sql"
# the error code of a failed command, else its last output line
code() { awk '/^ERROR:/ { sub(/^ERROR: +/, ""); sub(/[^A-Z_].*/, ""); print; f = 1; exit } { last = $0 } END { if (!f) print last }'; }
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q > /dev/null 2>&1; }
fp() { q "select coalesce(string_agg(tgname || ':' || md5(pg_get_triggerdef(oid)), ',' order by tgname), '') || '|' || (to_regclass('public.released_phone_numbers') is not null)
          from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass and not tgisinternal"; }
# a signed-in platform admin (aal2) calling an admin function; prints the result or the error code
as_admin() { "${P[@]}" -c "set client_min_messages = warning" -c "begin; set local role authenticated;
  select set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated', 'aal', 'aal2')::text, true) is null;
  $2; commit;" 2>&1 | code; }
release() { q "update public.business_phone_numbers set status = 'paused' where id = '$1'" > /dev/null; as_admin "${U}3" "select public.zella_admin_number_release('$1', 'Test release of a made up number') ->> 'released'"; }
assign() { srv "insert into public.business_phone_numbers (business_id, e164, label, status) values ('$1', '$2', 'Main', 'active') returning business_id"; }
owner_of() { q "select coalesce(string_agg(business_id::text || '/' || status, ','), 'none') from public.business_phone_numbers where e164 = '$1'"; }
EA=+15125550201; EB=+15125550202
before=$(fp)

# the gap, in a transaction that is rolled back
gap() { "${P[@]}" -c "set client_min_messages = warning" -c "begin;
  update public.business_phone_numbers set status = 'paused' where id = '$1';
  delete from public.business_phone_numbers where id = '$1';
  set local role service_role;
  insert into public.business_phone_numbers (business_id, e164, status) values ('$3', '$2', 'active') returning business_id;
  rollback;" 2>&1 | code; }
[ "$(gap "$NA" "$EA" "$B")" = "$B" ] && ok "before: Maple's released number can be assigned straight to Birch (the gap)" || bad "before: $(gap "$NA" "$EA" "$B")"

out=$({ echo "set default_transaction_isolation = 'repeatable read';"; cat "$MIG"; } | "${P[@]}" -f - 2>&1)
[[ "$out" == *ISOLATION_REQUIRED* ]] && [ "$(fp)" = "$before" ] && ok "refuses repeatable read (ISOLATION_REQUIRED), nothing changed" || bad "isolation: $out"
# the routing guard it relies on must be enabled and exactly its file's version, not just present (CodeAnt, PR #266)
q "alter table public.business_phone_numbers disable trigger zella_phone_routing_identity_guard" > /dev/null
out=$("${P[@]}" -f "$MIG" 2>&1)
[[ "$out" == *VERSION_MISMATCH* ]] && [ "$(q "select to_regclass('public.released_phone_numbers') is null")" = "t" ] \
  && ok "refuses while the routing guard is disabled (VERSION_MISMATCH), nothing created" || bad "disabled routing guard: $out"
q "alter table public.business_phone_numbers enable trigger zella_phone_routing_identity_guard" > /dev/null
"${P[@]}" -f "$MIG" > /dev/null 2>&1 && ok "applies" || { bad "apply: $("${P[@]}" -f "$MIG" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
after=$(fp)
"${P[@]}" -f "$MIG" > /dev/null 2>&1 && [ "$(fp)" = "$after" ] && ok "applies again (idempotent)" || bad "second apply"
[ "$(gap "$NA" "$EA" "$B")" = "NUMBER_RELEASED_ELSEWHERE" ] && ok "after: the same steps are refused (NUMBER_RELEASED_ELSEWHERE)" || bad "after gap: $(gap "$NA" "$EA" "$B")"
# the same with the server key doing both steps (CodeAnt on #263): service_role deletes the row and inserts the number
# for another business; the record is kept whoever deletes, and the insert is refused
EK=+15125550212
q "insert into public.business_phone_numbers (business_id, e164, label, status) values ('$A', '$EK', 'Key', 'paused')" > /dev/null
skey=$("${P[@]}" -c "set client_min_messages = warning" -c "begin; set local role service_role;
  delete from public.business_phone_numbers where e164 = '$EK';
  insert into public.business_phone_numbers (business_id, e164, status) values ('$B', '$EK', 'active') returning business_id;
  commit;" 2>&1 | code)
[ "$skey" = NUMBER_RELEASED_ELSEWHERE ] && [ "$(owner_of "$EK")" = "$A/paused" ] && ok "the server key can't delete a number and insert it for another business either" || bad "service role delete and insert: $skey $(owner_of "$EK")"

# a release still in progress when another business is given the number: the assignment waits for it and is refused
# (CodeAnt, PR #266)
ER=+15125550210
NR=$(q "insert into public.business_phone_numbers (business_id, e164, label, status) values ('$A', '$ER', 'Race', 'paused') returning id")
"${P[@]}" -c "begin; delete from public.business_phone_numbers where id = '$NR'; select pg_sleep(3); commit;" > /dev/null 2>&1 & rel=$!
holding() { for _ in $(seq 1 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and state = 'active' and query like '%pg_sleep%' and pid <> pg_backend_pid()")" = "1" ] && return 0; sleep 0.05; done; return 1; }
holding || bad "the release never started"
raced=$(assign "$B" "$ER"); wait $rel
[ "$raced" = "NUMBER_RELEASED_ELSEWHERE" ] && [ "$(owner_of "$ER")" = "none" ] && ok "a number being released meanwhile is still refused to another business" || bad "release race: $raced $(owner_of "$ER")"

# the same race with the assignment at repeatable read, its snapshot taken before the release committed: the record is
# not in that snapshot, so the assignment must fail rather than go through (CodeAnt, PR #266 P2)
ER2=+15125550211
NR2=$(q "insert into public.business_phone_numbers (business_id, e164, label, status) values ('$A', '$ER2', 'Race', 'paused') returning id")
OUT2=$(mktemp)
"${P[@]}" -c "set client_min_messages = warning" -c "begin isolation level repeatable read" -c "set local role service_role" \
  -c "select count(*) from public.business_phone_numbers" -c "select pg_sleep(2)" \
  -c "insert into public.business_phone_numbers (business_id, e164, label, status) values ('$B', '$ER2', 'Main', 'active') returning business_id" \
  -c "commit" > "$OUT2" 2>&1 & asg=$!
sleep 0.5
"${P[@]}" -c "begin" -c "delete from public.business_phone_numbers where id = '$NR2'" -c "select pg_sleep(3)" -c "commit" > /dev/null 2>&1
wait $asg; rr=$(grep -m1 -oE "ERROR: +[A-Za-z_ ]+" "$OUT2" | sed -E 's/ERROR: +//'); rm -f "$OUT2"
[ "$(owner_of "$ER2")" = "none" ] && [ -n "$rr" ] && ok "at repeatable read, an assignment whose snapshot predates the release is refused too ($rr)" || bad "repeatable read race: $(owner_of "$ER2") ${rr:-no error}"

# released, then back to the same business: allowed, as today
[ "$(release "$NA")" = "true" ] && ok "platform operations releases Maple's paused number" || bad "release A"
[ "$(q "select business_id from public.released_phone_numbers where e164 = '$EA'")" = "$A" ] && ok "the release records that it last belonged to Maple" || bad "record A"
[ "$(assign "$B" "$EA")" = "NUMBER_RELEASED_ELSEWHERE" ] && [ "$(owner_of "$EA")" = "none" ] && ok "assigning it to Birch is refused and nothing is written" || bad "to B: $(owner_of "$EA")"
[ "$(assign "$A" "$EA")" = "$A" ] && [ "$(q "select count(*) from public.released_phone_numbers where e164 = '$EA'")" = "0" ] && ok "assigning it back to Maple works and clears the record" || bad "back to A"

# to another business through an approved move after the hold
NA2=$(q "select id from public.business_phone_numbers where e164 = '$EA'")
M=$(srv "select public.zella_number_move_prepare('${U}3', '$NA2', '$B', 'Owner Pat agreed by email, ticket 1001', now() - interval '1 hour', 'Business changed hands') ->> 'id'")
[ "$(srv "select public.zella_number_move_decide('${U}3', '$M', true, 'Consent checked')")" = "APPROVER_REQUIRED" ] && ok "the admin who prepared the move can't approve it" || bad "preparer approves"
[ "$(srv "select public.zella_number_move_decide('${U}2', '$M', true, 'Consent checked') ->> 'status'")" = "approved" ] && ok "the partner approves the move" || bad "approve"
[ "$(srv "select public.zella_number_move_complete('${U}1', '$M')")" = "ON_HOLD" ] && ok "it can't complete during the 24 hour hold" || bad "hold"
q "update public.number_moves set hold_until = now() - interval '1 minute' where id = '$M'" > /dev/null
[ "$(srv "select public.zella_number_move_complete('${U}1', '$M') ->> 'number_status'")" = "paused" ] && [ "$(owner_of "$EA")" = "$B/paused" ] \
  && ok "after the hold the owner completes it: the number arrives at Birch, paused" || bad "move: $(owner_of "$EA")"
NB2=$(q "select id from public.business_phone_numbers where e164 = '$EA'")
[ "$(release "$NB2")" = "true" ] && [ "$(assign "$A" "$EA")" = "NUMBER_RELEASED_ELSEWHERE" ] && [ "$(assign "$B" "$EA")" = "$B" ] \
  && ok "released by Birch, it can go back to Birch but not to Maple" || bad "after move: $(owner_of "$EA")"

# nobody else sees or writes the record
U8=ca000000-0000-0000-0000-000000000008; U9=ca000000-0000-0000-0000-000000000009
q "insert into auth.users (id, email) values ('$U8', 'member-b@aiphone.test'), ('$U9', 'member-a@aiphone.test');
   insert into public.business_members (business_id, user_id, role, status) values ('$B', '$U8', 'owner', 'active'), ('$A', '$U9', 'owner', 'active')" > /dev/null
[ "$(release "$NB")" = "true" ] || bad "release NB"
as_member() { "${P[@]}" -c "set client_min_messages = warning" -c "begin; set local role authenticated;
  select set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated', 'aal', 'aal2')::text, true) is null;
  $2; rollback;" 2>&1 | sed -E 's/^ERROR: +(permission denied).*/\1/' | tail -1; }
r1=$(as_member "$U8" "select count(*) from public.released_phone_numbers"); r2=$(as_member "$U9" "select count(*) from public.released_phone_numbers")
[ "$r1" = "permission denied" ] && [ "$r2" = "permission denied" ] && ok "members of either business can't read released numbers" || bad "member read: $r1 / $r2"
r3=$(srv "select count(*) from public.released_phone_numbers"); r4=$(as_member "$U9" "delete from public.released_phone_numbers")
[[ "$r3" == *"permission denied"* ]] && [ "$r4" = "permission denied" ] && ok "the service role can't read them and members can't clear them" || bad "service read: $r3 / $r4"
r5=$(as_member "$U9" "insert into public.business_phone_numbers (business_id, e164) values ('$A', '+15125550202')")
[ "$r5" = "permission denied" ] && ok "a member can't add a number to their own business" || bad "member insert: $r5"
r6=$(as_member "$U9" "select public.zella_released_number_guard()")
[ "$r6" = "permission denied" ] && ok "members can't call the trigger functions" || bad "member fn: $r6"
q "update public.business_phone_numbers set status = 'paused' where id = '$NS'" > /dev/null
ro=$(as_admin "${U}5" "select public.zella_admin_number_release('$NS', 'Test release of a made up number')")
[ "$ro" = "NOT_ALLOWED" ] && ok "a read only admin can't release a number" || bad "read only release: $ro"

# a business removed with its numbers leaves no record; a removed business's records go with it
q "insert into public.businesses (id, name) values ('ca000000-0000-0000-0000-0000000000e1', 'Elm Test Salon');
   insert into public.business_phone_numbers (business_id, e164, status) values ('ca000000-0000-0000-0000-0000000000e1', '+15125550209', 'active')" > /dev/null
# the delete must succeed and the business must be gone, not only "no record" (CodeAnt on #266)
del=$(q "delete from public.businesses where id = 'ca000000-0000-0000-0000-0000000000e1'" 2>&1); drc=$?
[ "$drc" = 0 ] && [ "$(q "select count(*) from public.businesses where id = 'ca000000-0000-0000-0000-0000000000e1'")" = "0" ] \
  && [ "$(q "select count(*) from public.business_phone_numbers where e164 = '+15125550209'")" = "0" ] \
  && [ "$(q "select count(*) from public.released_phone_numbers where e164 = '+15125550209'")" = "0" ] \
  && ok "a business removed with its number can be removed, and records nothing" || bad "cascade: rc $drc $del"
# a release recorded earlier goes when its business is removed (business_id on delete cascade)
q "insert into public.businesses (id, name) values ('ca000000-0000-0000-0000-0000000000e2', 'Fir Test Salon');
   insert into public.business_phone_numbers (business_id, e164, status) values ('ca000000-0000-0000-0000-0000000000e2', '+15125550208', 'paused')" > /dev/null
q "delete from public.business_phone_numbers where e164 = '+15125550208'" > /dev/null
[ "$(q "select business_id from public.released_phone_numbers where e164 = '+15125550208'")" = "ca000000-0000-0000-0000-0000000000e2" ] || bad "record before removal"
del=$(q "delete from public.businesses where id = 'ca000000-0000-0000-0000-0000000000e2'" 2>&1); drc=$?
[ "$drc" = 0 ] && [ "$(q "select count(*) from public.businesses where id = 'ca000000-0000-0000-0000-0000000000e2'")" = "0" ] \
  && [ "$(q "select count(*) from public.released_phone_numbers where e164 = '+15125550208'")" = "0" ] \
  && ok "a removed business's earlier release records go with it" || bad "record cascade: rc $drc $del"

# drift, rollback, reapply
q "create or replace function public.zella_released_number_guard() returns trigger language plpgsql security definer set search_path = '' as 'begin return new; end'" > /dev/null
drift=$(fp); fdrift=$(q "select md5(pg_get_functiondef('public.zella_released_number_guard()'::regprocedure))")
out=$("${P[@]}" -f "$MIG" 2>&1); [[ "$out" == *VERSION_MISMATCH* ]] && ok "the migration refuses a drifted function (VERSION_MISMATCH)" || bad "migration drift: $out"
out=$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1)
[[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(q "select md5(pg_get_functiondef('public.zella_released_number_guard()'::regprocedure))")" = "$fdrift" ] && ok "the rollback refuses a drifted function (ROLLBACK_DRIFT), nothing changed" || bad "rollback drift: $out"
q "drop function public.zella_released_number_guard() cascade" > /dev/null 2>&1
"${P[@]}" -f "$MIG" > /dev/null 2>&1 && [ "$(fp)" = "$after" ] && ok "applies again over the removed drift" || bad "reapply after drift: $(fp)"
rollback && rollback && ok "the rollback runs twice" || bad "rollback"
[ "$(fp)" = "$before" ] && ok "the rollback leaves the table's triggers as before and removes the table" || bad "after rollback: $(fp)"
NB3=$(q "select id from public.business_phone_numbers where e164 = '$EA'")
[ "$(gap "$NB3" "$EA" "$A")" = "$A" ] && ok "after the rollback the gap is back" || bad "gap after rollback: $(gap "$NB3" "$EA" "$A")"
# the rollback never drops a released_phone_numbers table it didn't create (CodeAnt, PR #266)
q "create table public.released_phone_numbers (e164 text primary key, note text); insert into public.released_phone_numbers values ('+15555550199', 'kept')" > /dev/null
out=$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1)
[[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(q "select note from public.released_phone_numbers")" = "kept" ] && ok "the rollback refuses a released_phone_numbers table that isn't this file's, and keeps it" || bad "foreign table: $out"
q "drop table public.released_phone_numbers" > /dev/null
"${P[@]}" -f "$MIG" > /dev/null 2>&1 && [ "$(fp)" = "$after" ] && ok "applies again after the rollback" || bad "reapply"
finish
