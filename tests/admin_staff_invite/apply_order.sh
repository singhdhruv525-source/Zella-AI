#!/usr/bin/env bash
# Zella Voice tests: sql/zella_admin_staff_invite.sql (#705) and the failed payment stop's write guard
# sql/zella_payment_stop_writes.sql (#676) apply in either order. #676 lists every table with business_id, guarded or
# not (D-124); #705's staff_invitation_admin_reasons is written only by Zella Voice staff through a server function, so
# it is listed as not guarded, ('staff_invitation_admin_reasons', false, 'Zella Voice platform data') (DEPLOY_ORDER,
# R12b step 2). #705 registers it whenever the list exists; #705's rollback takes the row out only with the table.
# Covers: #676 then #705, a re-run of #676 after both, #705 then #676, and both rollbacks.
# Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). Made up data only.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; DB=${DB:-zr8_staffinvite_order}
. "$REPO/tests/lib/aiphone_fixtures.sh" zella_invite_email_gate zella_payment_stop
F="$REPO/sql/zella_admin_staff_invite.sql"; RB="$REPO/sql/rollback/zella_admin_staff_invite_rollback.sql"
W="$REPO/sql/zella_payment_stop_writes.sql"; WRB="$REPO/sql/rollback/zella_payment_stop_writes_rollback.sql"
apply() { local e; e=$("${P[@]}" -f "$1" 2>&1 | grep -m1 ERROR); [ -z "$e" ] && echo ok || echo "$e"; }
row() { if [ "$(q "select to_regclass('public.payment_stop_tables') is null")" = t ]; then echo "no list"; else
  q "select coalesce((select guarded::text || '/' || why from public.payment_stop_tables where table_name = 'staff_invitation_admin_reasons'), 'none')"; fi; }
WANT="false/Zella Voice platform data"
# #676, then #705, then #676 again
[ "$(apply "$W")" = ok ] && ok "#676 applies on its own" || { bad "#676 first: $(apply "$W")"; finish; exit 1; }
[ "$(apply "$F")/$(row)" = "ok/$WANT" ] && ok "#705 after #676 lists its reasons table as not guarded" || bad "#705 after #676: $(apply "$F") $(row)"
[ "$(apply "$W")/$(row)" = "ok/$WANT" ] && ok "#676 runs again after #705" || bad "#676 re-run: $(apply "$W")"
[ "$(apply "$F")/$(row)" = "ok/$WANT" ] && ok "#705 runs again, the row unchanged" || bad "#705 re-run: $(row)"
[ "$(q "select count(*) from pg_trigger where tgrelid = 'public.staff_invitation_admin_reasons'::regclass and tgname = 'zella_payment_stop_guard'")" = 0 ] \
  && ok "the reasons table gets no payment stop guard" || bad "guard on reasons"
# #705's rollback: the row goes with the table, and stays while the table is kept for its reasons (DB-4)
q "insert into public.staff_invitation_admin_reasons (business_id, invitation_id, audit_log_id, action, actor, reason)
   values ('$A', gen_random_uuid(), gen_random_uuid(), 'staff_invited', '${U}3', 'A made up reason for the test')" > /dev/null
[ "$(apply "$RB")/$(row)" = "ok/$WANT" ] && [ "$(apply "$W")" = ok ] && ok "rolled back with reasons kept: the row stays, #676 still runs" || bad "rollback kept: $(row) $(apply "$W")"
q "delete from public.staff_invitation_admin_reasons" > /dev/null
[ "$(apply "$RB")/$(row)" = "ok/none" ] && [ "$(apply "$W")" = ok ] && ok "rolled back with the table dropped: the row goes, #676 still runs" || bad "rollback dropped: $(row) $(apply "$W")"
# #705, then #676
[ "$(apply "$WRB")/$(row)" = "ok/no list" ] || bad "#676 rollback: $(apply "$WRB")"
[ "$(apply "$F")" = ok ] && ok "#705 applies before #676" || bad "#705 first: $(apply "$F")"
[ "$(apply "$W")/$(row)" = "ok/$WANT" ] && ok "#676 after #705 applies, the reasons table not guarded" || bad "#676 after #705: $(apply "$W") $(row)"
[ "$(apply "$W")" = ok ] && ok "#676 runs again" || bad "#676 re-run 2"
[ "$(apply "$RB")/$(row)/$(apply "$WRB")" = "ok/none/ok" ] && ok "both roll back, #705 first" || bad "both rollbacks"
# #705 alone: it makes the list, and its rollback takes the list away again
[ "$(apply "$F")/$(row)" = "ok/$WANT" ] && [ "$(apply "$RB")/$(row)" = "ok/no list" ] && ok "#705 alone makes the list and its rollback removes it" || bad "#705 alone: $(row)"
# a list of another shape stops #705, changing nothing
q "create table public.payment_stop_tables (table_name text primary key, guarded boolean)" > /dev/null
[[ "$(apply "$F")" == *"VERSION_MISMATCH: a different payment_stop_tables"* ]] && [ "$(q "select to_regclass('public.staff_invitation_admin_reasons') is null")" = t ] \
  && ok "a payment_stop_tables of another shape stops #705, nothing made" || bad "shape: $(apply "$F")"
q "drop table public.payment_stop_tables" > /dev/null
finish
