#!/usr/bin/env bash
# sql/zella_followup_cancel_roles.sql (ARCHITECTURE section 27): who may cancel a waiting follow-up. On an isolated copy of production
# now, never production. BEFORE=1 runs the same checks without the file.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; DB=${DB:-zfucancel_$$}
. "$REPO/tests/owner_plan_change/lib.sh" > /dev/null; . "$REPO/tests/lib/pending_cycle.sh"
pcy_start zella_followup_cancel_roles; pcy_cycle
A=$(zf_business "Follow Salon"); X=$(zf_business "Other Salon"); O=$(owner_of "$A"); u() { echo "fc600000-0000-4000-8000-00000000000$1"; }
i=1; for r in admin manager staff staff viewer; do opc_member "$A" $r "$(u $i)" "m$i@follow.test"; i=$((i + 1)); done
q "insert into public.customers (id, business_id, first_name, phone, assigned_to) values ('$(u a)', '$A', 'Mine', '+15555550181', '$(u 3)'), ('$(u b)', '$A', 'Nobody', '+15555550182', null)" | sed 's/^/fixture: /'
task() { q "delete from public.followup_tasks; insert into public.followup_tasks (id, business_id, customer_id, kind, channel, due_at, status) values ('$(u f)', '$A', $([ -n "$1" ] && echo "'$1'" || echo null), 'new_lead_callback', 'call', now() + interval '1 day', '${2:-pending}')" | sed "s/^/fixture: /"; }
try() { asq "$1" "select public.zella_cancel_followup_task('$(u f)')"; }
state() { q "select status from public.followup_tasks"; }
for who in "owner $O" "Admin $(u 1)" "manager $(u 2)"; do task "$(u b)"; is "the ${who% *} cancels one" "$(try "${who#* }") $(state)" "t cancelled"; done
task "$(u a)"; is "staff cancel one for a customer assigned to them" "$(try "$(u 3)") $(state)" "t cancelled"
task "$(u a)"; has "other staff can't" "$(try "$(u 4)")" NOT_YOURS; is "and it still waits" "$(state)" pending
task "$(u b)"; has "nor for a customer nobody has" "$(try "$(u 3)")" NOT_YOURS; task ""; has "nor one with no customer" "$(try "$(u 3)")" NOT_YOURS; is "still waiting" "$(state)" pending
task "$(u a)"; has "a viewer never" "$(try "$(u 5)")" NOT_ALLOWED; has "another business's owner never" "$(try "$(owner_of "$X")")" NOT_ALLOWED; is "still waiting then" "$(state)" pending
q "update public.business_members set status = 'suspended' where user_id = '$(u 2)'" | sed 's/^/fixture: /'; has "nor a member who was switched off" "$(try "$(u 2)")" NOT_ALLOWED
task "$(u a)" in_progress; is "one being worked on isn't cancelled" "$(try "$O") $(state)" "f in_progress"
has "nobody anonymous" "$(q "begin; set local role anon; select public.zella_cancel_followup_task('$(u f)'); commit")" "permission denied"
pcy_drift "do \$\$ begin execute replace(pg_get_functiondef('public.zella_cancel_followup_task(uuid)'::regprocedure), 'cancelled_by_team', 'cancelled_by_us'); end \$\$"
pcy_end
