#!/usr/bin/env bash
# sql/zella_staff_own_work.sql (D-91, D-231; security finding R1-1) on an ISOLATED copy of production now, never production
# (QA-1). Two parts (tests/lib/own_state.sh): production just before the two files, then production now, where the same matrix must hold
# with nothing applied. Made up data (SEC-4). Every refusal is tried first without the file, where it must go through (the finding), then with
# it. Also with sql/zella_private_record_access.sql, whose rules for records it goes with.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; HERE="$REPO/tests/staff_own_work"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=zsow_$$
. "$REPO/tests/lib/own_state.sh" zella_staff_own_work zella_private_record_access
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
trap '"${P[@]}" -d postgres -c "drop database if exists $DB with (force)" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; exit 1; }
M="$REPO/sql/zella_staff_own_work.sql"; R="$REPO/sql/rollback/zella_staff_own_work_rollback.sql"; PR="$REPO/sql/zella_private_record_access.sql"
pass=0; fail=0; ok() { pass=$((pass + 1)); echo "PASS $*"; }; bad() { fail=$((fail + 1)); echo "FAIL $*"; }
err() { "${P[@]}" -d "$DB" "${@:2}" -f "$1" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p; t; s/^.*ERROR: .*/ERROR/p' | head -1; }
q() { "${P[@]}" -d "$DB" -c "$1" 2>&1 | tail -1; }
fp() { "${P[@]}" -d "$DB" -f "$REPO/sql/live/fingerprint.sql" | md5sum; }
rows() { q "select md5(string_agg(x, '|' order by x)) from (select c::text x from public.customers c union all select c::text from public.callbacks c union all select t::text from public.crm_tasks t union all select r::text from public.crm_records r) z"; }
"${P[@]}" -d "$DB" -f "$HERE/fixture.sql" > /dev/null || { echo "FAIL fixture"; exit 1; }

I=50000000-0000-4000-8000-0000000000
declare -A U=([owner]=${I}01 [admin]=${I}02 [manager]=${I}03 [staff]=${I}04 [other]=${I}05 [viewer]=${I}06 [outside]=${I}07)
# as <who> <sql>: the statement as that signed-in person, always undone; prints its value or its error's first word(s)
as() { local out; out=$("${P[@]}" -d "$DB" -c "begin" -c "select set_config('request.jwt.claims', '{\"sub\":\"${U[$1]}\",\"role\":\"authenticated\",\"aal\":\"aal1\"}', true)" \
    -c "set local role authenticated" -c "$2" -c "rollback" 2>&1 | grep -vE '^(\{.*\}|)$')
  if grep -q '^ERROR:' <<< "$out"; then out=$(grep -m1 '^ERROR:' <<< "$out"); else out=$(tail -1 <<< "$out"); fi
  sed -E 's/^ERROR: +//; s/^([A-Z_]{4,}).*/\1/' <<< "$out"; }
# the calls the matrix refuses to staff: <label>|<wanted refusal>|<sql>
C=60000000-0000-4000-8000-0000000000   # callbacks: 01 the other's, 02 staff's own, 03 nobody's, 04 on the lead of nobody, the other's
L=61000000-0000-4000-8000-0000000000   # leads: 01 the other's, 02 staff's own, 03 nobody's, 04 nobody's with the other's callback
T=62000000-0000-4000-8000-0000000000   # tasks and records: 01 the other's, 02 staff's own, 03 nobody's
B=${I}b1
REC="public.zella_save_record('$B', 'job'"
REFUSED=(
"give a lead to someone|ASSIGN_NOT_ALLOWED|select public.zella_assign_lead('${L}01', '${U[other]}')"
"take someone's lead|ASSIGN_NOT_ALLOWED|select public.zella_assign_lead('${L}01', '${U[staff]}')"
"claim a lead nobody has|ASSIGN_NOT_ALLOWED|select public.zella_assign_lead('${L}03', '${U[staff]}')"
"give away their own lead|ASSIGN_NOT_ALLOWED|select public.zella_assign_lead('${L}02', '${U[other]}')"
"take someone's callback|ASSIGN_NOT_ALLOWED|select public.zella_reassign_callback('${C}01', '${U[staff]}')"
"claim a callback nobody has|ASSIGN_NOT_ALLOWED|select public.zella_reassign_callback('${C}03', '${U[staff]}')"
"give away their own callback|ASSIGN_NOT_ALLOWED|select public.zella_reassign_callback('${C}02', '${U[other]}')"
"assign while updating their own callback|ASSIGN_NOT_ALLOWED|select public.zella_update_callback('${C}02', p_assign_to => '${U[other]}')"
"assign someone's callback to themselves while updating|ASSIGN_NOT_ALLOWED|select public.zella_update_callback('${C}01', p_assign_to => '${U[staff]}')"
"complete someone's callback|NOT_YOURS|select public.zella_update_callback('${C}01', 'completed', 'done')"
"add a note to someone's callback|NOT_YOURS|select public.zella_update_callback('${C}01', null, 'note')"
"complete a callback nobody has|NOT_YOURS|select public.zella_update_callback('${C}03', 'completed', 'done')"
"cancel someone's callback|NOT_YOURS|select public.zella_cancel_callback('${C}01', 'x')"
"move someone's callback|NOT_YOURS|select public.zella_reschedule_callback('${C}01', now() + interval '1 day') is not null"
"log a call on someone's callback|NOT_YOURS|select public.zella_record_callback_attempt('${C}01', 'connected') is not null"
"finish someone's task|NOT_YOURS|select public.zella_complete_task('${T}01')"
"make a task for someone else|ASSIGN_NOT_ALLOWED|select public.zella_staff_create_task('$B', null, 'Call', null, '${U[other]}', 'normal') is not null"
"close someone's lead|NOT_YOURS|select public.zella_set_lead_stage('${L}01', 'won')"
"close a lead nobody has when that cancels someone's callback|NOT_YOURS|select public.zella_set_lead_stage('${L}04', 'lost', 'no')"
"close someone's record|NOT_YOURS|select public.zella_set_record_status('${T}01', 'done')"
"edit someone's record|NOT_YOURS|select $REC, '${T}01', 'Changed', 'open', null, '${U[other]}', null, '{}') is not null"
"write a lead's assignee into the table|ASSIGN_NOT_ALLOWED|update public.customers set assigned_to = '${U[staff]}' where id = '${L}01' returning 'written'"
"add a lead with an assignee into the table|ASSIGN_NOT_ALLOWED|insert into public.customers (business_id, first_name, assigned_to) values ('$B', 'New', '${U[other]}') returning 'written'"
"close someone's lead in the table|NOT_YOURS|update public.customers set lead_stage = 'won' where id = '${L}01' returning 'written'"
)
if ! zown_now; then
gone=0; for r in "${REFUSED[@]}"; do IFS='|' read -r w e s <<< "$r"; got=$(as staff "$s"); [[ "$got" =~ ^[A-Z_]{4,}$ || "$got" == *rror* ]] && { bad "without the file, '$w' should go through: $got"; gone=1; }; done
[ $gone = 0 ] && ok "without the file a staff member can do every one of the ${#REFUSED[@]} (the finding)"
before=$(fp); data=$(rows)
[ "$(err "$M" -c 'set default_transaction_isolation = serializable')" = ISOLATION_REQUIRED ] && [ "$(fp)" = "$before" ] && ok "refused outside read committed" || bad isolation
[ -z "$(err "$M")" ] && [ "$(rows)" = "$data" ] && ok "applies, changing no row" || bad "apply: $("${P[@]}" -d "$DB" -f "$M" 2>&1 | grep ERROR)"
after=$(fp); [ -z "$(err "$M")" ] && [ "$(fp)" = "$after" ] && ok "a second run changes nothing" || bad "second run"
fi

allowed() { # the matrix with the file on
  local r w e s who got f0=$fail
  for r in "${REFUSED[@]}"; do IFS='|' read -r w e s <<< "$r"
    got=$(as staff "$s"); [ "$got" = "$e" ] && ok "staff can't $w ($e)" || bad "staff $w: got [$got], want $e"
    for who in owner admin manager; do got=$(as $who "$s"); [[ "$got" =~ ^[A-Z_]{4,}$ || "$got" == *rror* ]] && bad "$who can't $w: $got"; done
    for who in viewer outside; do got=$(as $who "$s"); [[ "$got" =~ ^(NOT_ALLOWED|NOT_FOUND|CUSTOMER_MERGED|ASSIGN_NOT_ALLOWED|ERROR)$ || "$got" == *"row-level security"* || "$got" == UPDATE* || -z "$got" || "$got" == not_found ]] || bad "$who could $w: $got"; done
  done
  [ $fail = $f0 ] && ok "owner, admin and manager still do all ${#REFUSED[@]}; a viewer and another business's owner do none"
  while IFS='|' read -r w s; do [ -n "$w" ] || continue; got=$(as staff "$s"); [[ "$got" =~ ^[A-Z_]{4,}$ || "$got" == *rror* || -z "$got" ]] && bad "staff can no longer $w: [$got]" || ok "staff still $w"; done <<EOF
complete their own callback|select public.zella_update_callback('${C}02', 'completed', 'done')
add a note to their own callback|select public.zella_update_callback('${C}02', null, 'note')
move their own callback|select public.zella_reschedule_callback('${C}02', now() + interval '1 day') is not null
log a call on their own callback|select 'logged ' || (public.zella_record_callback_attempt('${C}02', 'connected') is not null)
cancel their own callback|select public.zella_cancel_callback('${C}02', 'x')
finish their own task|select public.zella_complete_task('${T}02')
finish a task nobody has|select public.zella_complete_task('${T}03')
make a task for themselves|select public.zella_staff_create_task('$B', null, 'Call', null, '${U[staff]}', 'normal') is not null
make a task for nobody|select public.zella_staff_create_task('$B', null, 'Call', null, null, 'normal') is not null
close their own lead|select public.zella_set_lead_stage('${L}02', 'won')
close a lead nobody has|select public.zella_set_lead_stage('${L}03', 'lost', 'no')
move someone's lead to contacted (editing leads is staff's, section 27)|select public.zella_set_lead_stage('${L}01', 'contacted')
close their own record|select public.zella_set_record_status('${T}02', 'done')
edit their own record|select $REC, '${T}02', 'Changed', 'open', null, '${U[staff]}', null, '{}') is not null
edit a record nobody has|select $REC, '${T}03', 'Changed', 'open', null, null, null, '{}') is not null
add a record for nobody|select $REC, null, 'New', 'open', null, null, null, '{}') is not null
edit someone's lead's name|update public.customers set first_name = 'Renamed' where id = '${L}01' returning 'written'
EOF
  got=$(as staff "with n as (insert into public.customers (business_id, first_name, phone, lead_stage) values ('$B', 'Walk in', '+15555550177', 'new') returning id) select 'added' from n")
  [ "$got" = added ] && ok "staff still add a lead, and the business's own assignment rule still gives it to someone" || bad "staff adds a lead: $got"
}
allowed
a=$("${P[@]}" -d "$DB" -c "begin" -c "select set_config('request.jwt.claims', '{\"sub\":\"${U[staff]}\",\"role\":\"authenticated\",\"aal\":\"aal1\"}', true)" -c "set local role authenticated" \
  -c "insert into public.customers (business_id, first_name, lead_stage) values ('$B', 'Ruled', 'new')" -c "reset role" -c "select assigned_to is not null from public.customers where first_name = 'Ruled'" -c rollback 2>&1 | tail -1)
[ "$a" = t ] && ok "the assignment rule gave the staff member's new lead to someone" || bad "assignment rule: $a"
# server code: no signed-in person (the call workflow, jobs, the AI)
for s in "select public.zella_record_callback_attempt('${C}01', 'connected') is not null" "select public.zella_move_open_work('$B', '${U[other]}', '${U[manager]}') is not null" "update public.customers set assigned_to = '${U[other]}' where id = '${L}03' returning 'written'"; do
  got=$("${P[@]}" -d "$DB" -c begin -c "set local role service_role" -c "$s" -c rollback 2>&1 | grep -v '^$' | tail -1); [[ "$got" == *ERROR* ]] && bad "server code: $got" || ok "server code still works: ${s:0:60}"
done
[ "$(q "select bool_or(has_function_privilege(r, 'public.zella_staff_may_work(uuid,uuid,boolean)', 'execute')) from unnest(array['anon','authenticated']) r")" = f ] && ok "the helper is server only" || bad "helper grants"
# someone reassigns the callback while the staff member closes it: the close waits, then is refused
q "update public.callbacks set assigned_to = '${U[staff]}' where id = '${C}03'" > /dev/null
( "${P[@]}" -d "$DB" -c begin -c "update public.callbacks set assigned_to = '${U[other]}' where id = '${C}03'" -c "select pg_sleep(1.5)" -c commit > /dev/null ) & sleep 0.6
got=$(as staff "select public.zella_cancel_callback('${C}03', 'x')"); wait $!
[ "$got" = NOT_YOURS ] && ok "a callback given to someone else at the same moment isn't closed by the first person" || bad "race: $got"
q "update public.callbacks set assigned_to = null where id = '${C}03'" > /dev/null
got=$(as staff "select $REC, '${T}03', 'Changed', 'open', null, '${U[staff]}', null, '{}') is not null")
if zown_now; then   # production has both files: the records file's rule too, and nothing to apply or roll back
  [ "$got" = ASSIGN_NOT_ALLOWED ] && ok "staff can't claim a record nobody has" || bad "claim a record: $got"
  echo "$pass passed, $fail failed"; [ "$fail" = 0 ]; exit
fi
# with the records file, in both orders: the same structure, and the matrix again
[ -z "$(err "$PR")" ] && both=$(fp) && ok "sql/zella_private_record_access.sql applies on top" || bad "records file on top"
got=$(as staff "select $REC, '${T}03', 'Changed', 'open', null, '${U[staff]}', null, '{}') is not null"); [ "$got" = ASSIGN_NOT_ALLOWED ] && ok "and staff can't claim a record nobody has" || bad "claim a record: $got"
p0=$pass; allowed > /tmp/zsow_$$; fail=$((fail + $(grep -c ^FAIL /tmp/zsow_$$))); n=$(grep -c ^FAIL /tmp/zsow_$$); grep ^FAIL /tmp/zsow_$$; rm -f /tmp/zsow_$$; pass=$p0; [ "$n" = 0 ] && ok "the whole matrix holds with both files"
[ -z "$(err "$REPO/sql/rollback/zella_private_record_access_rollback.sql")" ] && [ "$(fp)" = "$after" ] || bad "records rollback"
# drift and rollback
q "create or replace function public.zella_complete_task(p_task_id uuid, p_cancel boolean default false) returns boolean language sql as \$f\$ select true \$f\$" > /dev/null; d=$(fp)
[ "$(err "$R")" = ROLLBACK_DRIFT ] && [ "$(fp)" = "$d" ] && [ "$(err "$M")" = VERSION_MISMATCH ] && [ "$(fp)" = "$d" ] && ok "a changed function stops the rollback and the file, changing nothing" || bad drift
"${P[@]}" -d "$DB" -c "do \$x\$ begin execute (select definition from public.zella_function_archive where migration = 'zella_staff_own_work' and signature like '%complete_task%'); end \$x\$"
[ -z "$(err "$R")" ] && [ "$(fp)" = "$before" ] && [ -z "$(err "$R")" ] && [ "$(fp)" = "$before" ] && ok "the rollback is exact, twice" || bad "rollback: $(err "$R")"
[ -z "$(err "$PR")" ] && [ -z "$(err "$M")" ] && [ "$(fp)" = "$both" ] && ok "the other order gives the same structure" || bad "other order"
echo "$pass passed, $fail failed"; [ "$fail" = 0 ]
