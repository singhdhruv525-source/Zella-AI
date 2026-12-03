#!/bin/bash
# Release rehearsal for every locations file (QA-5): apply all in order on an isolated copy, roll all back in
# reverse, and check the structure is exactly as before and the customer rows seeded before it are unchanged (DB-4);
# then apply all again.
set -u
. "$(dirname "$0")/lib.sh"
loc_build ${ZT_DB:-zloc_rehearsal}
loc_people; B=$(mkbiz 'Test Rehearsal Co'); member "$B" "${U}01" owner > /dev/null
# customer data seeded before the baseline: the rows a rollback must never delete or change (DB-4)
C=$(q "insert into public.customers (business_id, first_name, phone) values ('$B', 'Ann', '+15555550111') returning id" | head -1)
S=$(q "insert into public.staff_members (business_id, name) values ('$B', 'Sam') returning id" | head -1)
q "insert into public.appointments (business_id, customer_id, title, staff_id, start_time, end_time)
   values ('$B', '$C', 'Rehearsal cut', '$S', date_trunc('day', now()) + interval '3 days 10 hours', date_trunc('day', now()) + interval '3 days 11 hours')" > /dev/null
# the protected rows, whole: every column the table had before the files (captured once, below), so a change to any of
# them shows. After the rollback the tables have exactly those columns again, so this compares complete rows; after an
# apply it leaves out only the columns the files added. Fails closed.
ROWTABLES="businesses business_members customers staff_members appointments"
rows() {
  local sql="" t h
  for t in $ROWTABLES; do
    sql="${sql:+$sql union all }select '$t' || (select jsonb_object_agg(k, v) from jsonb_each(to_jsonb(x)) e(k, v) where k = any (${BASECOLS[$t]}))::text from public.$t x"
  done
  h=$(q "select md5(string_agg(r, '|' order by r)) from ($sql) s(r)" 2>&1)
  [[ "$h" =~ ^[0-9a-f]{32}$ ]] && echo "$h" || { echo "$h" > "$ZLOG/snapshot_err"; echo "ROWS_FAILED $(date +%s%N) $RANDOM"; kill -USR1 "$ZMAIN"; }
}
declare -A BASECOLS
for t in $ROWTABLES; do BASECOLS[$t]="'$(q "select array_agg(column_name::text order by column_name)::text from information_schema.columns where table_schema = 'public' and table_name = '$t'")'::text[]"; done
[ "$(q "select count(*) from public.appointments where business_id = '$B'")" = 1 ] && ok "a customer, a staff member and an appointment exist before the baseline" || bad "seed"
FILES=("${LOC_FILES[@]}")
BEFORE=$(snapshot); ROWS=$(rows)
for f in "${FILES[@]}"; do apply $f || bad "apply $f: $(apply_err $f)"; done
AFTER=$(snapshot); [ "$fails" = 0 ] && ok "all apply in order"
for f in "${FILES[@]}"; do apply $f || bad "second apply $f"; done
[ "$(snapshot)" = "$AFTER" ] && ok "all apply again with no change" || bad "second apply changed something"
for ((i=${#FILES[@]}-1; i>=0; i--)); do rollback ${FILES[$i]} || bad "rollback ${FILES[$i]}: $(rollback_err ${FILES[$i]})"; done
[ "$(snapshot)" = "$BEFORE" ] && ok "all roll back in reverse to exactly the structure before" || bad "rollback not exact"
[ "$(rows)" = "$ROWS" ] && ok "the customer, staff member, appointment and business rows seeded before are all still there, unchanged" || bad "customer rows changed by the rollback"
for f in "${FILES[@]}"; do apply $f || bad "re-apply $f"; done
[ "$(snapshot)" = "$AFTER" ] && ok "and apply again to the same state" || bad "re-apply differs"
[ "$(rows)" = "$ROWS" ] && ok "applying again keeps the seeded customer rows unchanged" || bad "customer rows changed by the re-apply"
[ "$(rollback_try zella_locations)" = ROLLBACK_ORDER ] && ok "rolling back out of order is refused" || bad "order"
loc_done
