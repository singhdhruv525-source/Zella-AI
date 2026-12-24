#!/usr/bin/env bash
# Zella Voice tests: sql/zella_admin_staff_invite.sql (#705) and the failed payment stop's list of tables (#676, applied to production):
# staff_invitation_admin_reasons is written only by Zella Voice staff through a server function, so #705 lists it as not guarded
# (D-124), takes the row out only with the table, and refuses a list whose shape or security isn't production's.
# Covers: #705 on production now, a second run, both ends of its rollback, and every changed list. (#705 before #676 can no longer
# happen; that order was tested until 9 Dec 2026.)
# Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). Made up data only.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
ZOWN_ONLY_BEFORE="it checks applying and rolling back a file that is applied; tests/admin_staff_invite/run.sh checks what it does on production now"
. "$REPO/tests/lib/own_state.sh" zella_admin_staff_invite
DB=${DB:-zr8_staffinvite_order}
. "$REPO/tests/lib/aiphone_fixtures.sh" zella_invite_email_gate zella_payment_stop
F="$REPO/sql/zella_admin_staff_invite.sql"; RB="$REPO/sql/rollback/zella_admin_staff_invite_rollback.sql"
apply() { local e; e=$("${P[@]}" -f "$1" 2>&1 | grep -m1 ERROR); [ -z "$e" ] && echo ok || echo "$e"; }
row() { if [ "$(q "select to_regclass('public.payment_stop_tables') is null")" = t ]; then echo "no list"; else
  q "select coalesce((select guarded::text || '/' || why from public.payment_stop_tables where table_name = 'staff_invitation_admin_reasons'), 'none')"; fi; }
WANT="false/Zella Voice platform data"
# production has #676 (applied), so #705 always comes after it
[ "$(apply "$F")/$(row)" = "ok/$WANT" ] && ok "#705 after #676 lists its reasons table as not guarded" || bad "#705 after #676: $(apply "$F") $(row)"
[ "$(apply "$F")/$(row)" = "ok/$WANT" ] && ok "#705 runs again, the row unchanged" || bad "#705 re-run: $(row)"
[ "$(q "select count(*) from pg_trigger where tgrelid = 'public.staff_invitation_admin_reasons'::regclass and tgname = 'zella_payment_stop_guard'")" = 0 ] \
  && ok "the reasons table gets no payment stop guard" || bad "guard on reasons"
# #705's rollback: the row goes with the table, and stays while the table is kept for its reasons (DB-4)
q "insert into public.staff_invitation_admin_reasons (business_id, invitation_id, audit_log_id, action, actor, reason)
   values ('$A', gen_random_uuid(), gen_random_uuid(), 'staff_invited', '${U}3', 'A made up reason for the test')" > /dev/null
[ "$(apply "$RB")/$(row)" = "ok/$WANT" ] && ok "rolled back with reasons kept: the row stays" || bad "rollback kept: $(row)"
q "delete from public.staff_invitation_admin_reasons" > /dev/null
[ "$(apply "$RB")/$(row)" = "ok/none" ] && ok "rolled back with the table dropped: the row goes" || bad "rollback dropped: $(row)"
# a list of the right columns but other security is refused too, never adopted (as #671 checks payment_stop_events;
# CodeAnt on #671): its owner, grants, row security, policies, comment, constraints, indexes and triggers
for c in "grant select on public.payment_stop_tables to authenticated|revoke select on public.payment_stop_tables from authenticated|a grant to signed in users" \
         "grant insert on public.payment_stop_tables to service_role|revoke insert on public.payment_stop_tables from service_role|a write grant to the server key" \
         "alter table public.payment_stop_tables disable row level security|alter table public.payment_stop_tables enable row level security|row security off" \
         "alter table public.payment_stop_tables force row level security|alter table public.payment_stop_tables no force row level security|row security forced" \
         "create policy zr_open on public.payment_stop_tables for select using (true)|drop policy zr_open on public.payment_stop_tables|a policy" \
         "alter table public.payment_stop_tables owner to service_role|alter table public.payment_stop_tables owner to postgres; revoke all on public.payment_stop_tables from service_role; grant select on public.payment_stop_tables to service_role|another owner" \
         "comment on table public.payment_stop_tables is 'something else'|comment on table public.payment_stop_tables is 'Zella Voice failed payment stop: every table with a business''s rows, guarded or not and why (sql/zella_payment_stop_writes.sql)'|another comment" \
         "create index zr_extra on public.payment_stop_tables (why)|drop index public.zr_extra|an extra index" \
         "alter table public.payment_stop_tables alter column why set default 'x'|alter table public.payment_stop_tables alter column why drop default|a default"; do
  IFS='|' read -r do undo what <<< "$c"
  q "$do" > /dev/null
  [[ "$(apply "$F")" == *"VERSION_MISMATCH: a different payment_stop_tables"* ]] && [ "$(row)" = none ] \
    && ok "a payment_stop_tables with $what stops #705, changing nothing" || bad "security $what: $(apply "$F") $(row)"
  q "$undo" > /dev/null
done
[ "$(apply "$F")/$(row)" = "ok/$WANT" ] && ok "with #676's list as it made it, #705 applies" || bad "after the security cases: $(apply "$F")"
[ "$(apply "$RB")/$(row)" = "ok/none" ] && ok "and rolls back" || bad "final rollback"
finish
