#!/bin/bash
# The data deletion notice (sql/zella_email_purge_notice.sql, M18, owner decision AA29): the purge queues one notice per
# owner in its own transaction, before the business is deleted; a replay queues none; another business's owners never
# get it; while email_live is off it becomes a dry run and its address is erased; sent or given up, no address or fact
# is left; if it can't be queued the purge still runs and an alert is raised. Apply, again, exact rollback, again, apply.
# Isolated server only (QA-1); fake businesses and people (SEC-4). Template: ZPG_TEMPLATE (zemail_live).
#   tests/email_system/purge.sh
set -u
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zemail_live}
. "$(dirname "$0")/../locations/lib.sh"
loc_build ${ZT_DB:-zemail_purge}
loc_people
q "insert into public.platform_role_permissions (role, permission) values ('support_admin', 'security.manage') on conflict do nothing" > /dev/null
C=$(mkbiz 'Closed Test Salon' 'America/Chicago'); C2=$(mkbiz 'Second Closed Salon' 'America/Denver'); B=$(mkbiz 'Open Test Salon' 'America/Denver')
member "$C" "${U}01" owner > /dev/null; member "$C" "${U}02" admin > /dev/null; member "$C2" "${U}04" owner > /dev/null; member "$B" "${U}06" owner > /dev/null
q "update public.businesses set cancelled_at = now() - interval '120 days', is_active = false where id in ('$C', '$C2')" > /dev/null
M=zella_email_purge_notice
apply_cycle $M
srv "select public.zella_retention_policy_set('${U}07', 'cancelled_business', 30, 'approved', 'Counsel approved 30 days')" > /dev/null
srv "select public.zella_retention_switch_set('${U}07', true, 'For the test')" > /dev/null
run() { # business: a purge run asked, approved by two people, offered 20 days ago
  local r; r=$(srv "select public.zella_business_purge_request('${U}08', '$1', now() - interval '20 days', 'Emailed the owner the export link', 'Past its retention date') ->> 'id'")
  srv "select public.zella_retention_run_approve('${U}08', '$r', 'Checked it')" > /dev/null; srv "select public.zella_retention_run_approve('${U}07', '$r', 'Checked it')" > /dev/null; echo "$r"
}
exe() { srv "select public.zella_business_purge_execute('${U}07', '$1', '$2') ->> 'status'"; }
# proof of order: a test only trigger notes the moment the business row is deleted
q "create table public.zz_deleted (business_id uuid, at timestamptz);
   create function public.zz_note_delete() returns trigger language plpgsql as \$\$ begin insert into public.zz_deleted values (old.id, clock_timestamp()); return null; end \$\$;
   create trigger zz_note_delete after delete on public.businesses for each row execute function public.zz_note_delete()" > /dev/null
R1=$(run "$C")
[[ "$(exe "$R1" "closed test salon")" == *CONFIRM_MISMATCH* ]] && [ "$(q "select count(*) from public.business_purge_notices")" = 0 ] && ok "a refused purge queues no notice (it rolls back with the purge)" || bad "refused"
[ "$(exe "$R1" "Closed Test Salon")" = done ] && ok "the purge runs" || bad "purge $(exe "$R1" "Closed Test Salon")"
[ "$(q "select count(*) from public.business_purge_notices where run_id = '$R1'")/$(q "select string_agg(to_email, ',') from public.business_purge_notices where run_id = '$R1'")" = "1/person1@locations.test" ] \
  && ok "M18: one notice, to the business's owner only (not its admin, never another business's owner)" || bad "notice $(q "select string_agg(coalesce(to_email,'-'), ',') from public.business_purge_notices")"
[ "$(q "select n.created_at < d.at from public.business_purge_notices n, public.zz_deleted d where n.run_id = '$R1' and d.business_id = '$C'")" = t ] \
  && ok "M18: queued in the purge's own transaction, before the business was deleted" || bad "order"
[ "$(q "select count(*) from public.businesses where id = '$C'")/$(q "select count(*) from public.business_members where business_id = '$C'")" = "0/0" ] && ok "the business and its members are gone" || bad "left"
q "update public.retention_purge_runs set status = 'running' where id = '$R1'" > /dev/null 2>&1; q "update public.retention_purge_runs set status = 'done' where id = '$R1'" > /dev/null 2>&1
[ "$(q "select count(*) from public.business_purge_notices where run_id = '$R1'")" = 1 ] && ok "M18: a replay of the run queues none" || bad "replay"
T=$(q "select data from public.business_purge_notices where run_id = '$R1'" | node "$REPO/tests/email_system/render.mjs" M18)
grep -q "Closed Test Salon's data is being deleted" <<< "$T" && grep -q "This is final" <<< "$T" && grep -Eq "^[A-Z][a-z]{2} [0-9]{1,2}, [0-9]{4} at [0-9]{1,2}:[0-9]{2} (AM|PM), Chicago time$" <<< "$T" \
  && grep -q "Zella.*Voice LLC" <<< "$T" && ok "M18 renders strictly: what is deleted, that it is final, the date on the business's clock, the legal name" || bad "render $(head -c 300 <<< "$T")"
# email_live off: the claim makes it a dry run and erases the address and the facts at once
q "update public.platform_settings set value = 'false' where key = 'email_live'" > /dev/null
[ "$(srv "select count(*) from public.zella_purge_notice_claim(20)")/$(q "select status || ':' || coalesce(to_email, 'none') || ':' || data::text from public.business_purge_notices where run_id = '$R1'")" = "0/dry_run:none:{}" ] \
  && ok "M18: held while email_live is off: a dry run, and no address or fact is left" || bad "dry run $(q "select status, to_email from public.business_purge_notices")"
[ "$(q "select count(*) from public.business_purge_notices where to_email is not null or data <> '{}'")" = 0 ] && ok "no address is kept after the purge's notice is finished" || bad "address left"
# email_live on (set directly, as a test only): sent erases; five failures give up, erase and alert
R2=$(run "$C2"); exe "$R2" "Second Closed Salon" > /dev/null
q "set session_replication_role = replica; insert into public.platform_settings (key, value) values ('email_live', 'true') on conflict (key) do update set value = 'true'" > /dev/null
K=$(srv "select id || ' ' || claim_token from public.zella_purge_notice_claim(20)")
[ "$(srv "select public.zella_purge_notice_finish('${K%% *}', '${K##* }', true, 're_1', null)")/$(q "select status || ':' || coalesce(to_email, 'none') from public.business_purge_notices where run_id = '$R2'")" = "sent/sent:none" ] \
  && ok "M18: sent, then its address is erased" || bad "sent"
q "insert into public.business_purge_notices (run_id, to_email, data) values (gen_random_uuid(), 'retry@example.com', '{\"business\":\"x\"}')" > /dev/null
for i in 1 2 3 4 5; do q "update public.business_purge_notices set next_attempt_at = now() where status = 'pending'" > /dev/null; K=$(srv "select id || ' ' || claim_token from public.zella_purge_notice_claim(20)"); L=$(srv "select public.zella_purge_notice_finish('${K%% *}', '${K##* }', false, null, 'HTTP 500')"); done
[ "$L/$(q "select status || ':' || coalesce(to_email, 'none') from public.business_purge_notices where data = '{}' and attempts = 5")/$(q "select count(*) from public.platform_alerts where kind = 'business_email_failed'")" = "failed/failed:none/1" ] \
  && ok "M18: after 5 failed tries it is given up, its address erased, and an alert raised" || bad "give up $L"
q "set session_replication_role = replica; update public.platform_settings set value = 'false' where key = 'email_live'; delete from public.platform_settings where key = 'email_live'" > /dev/null
# can't be queued: the purge still runs on schedule, and the failure is alerted
C3=$(mkbiz 'Third Closed Salon' 'America/Chicago'); member "$C3" "${U}11" owner > /dev/null
q "update public.businesses set cancelled_at = now() - interval '120 days', is_active = false where id = '$C3'" > /dev/null
R3=$(run "$C3"); q "alter table public.business_purge_notices rename to business_purge_notices_away" > /dev/null
[ "$(exe "$R3" "Third Closed Salon")" = done ] && [ "$(q "select count(*) from public.platform_alerts where kind = 'business_email_failed' and detail like 'M18%'")" = 1 ] \
  && ok "M18: when the notice can't be queued, the purge still runs and the failure is alerted" || bad "queue failure"
q "alter table public.business_purge_notices_away rename to business_purge_notices" > /dev/null
[ -n "$(as "${U}06" "select * from public.zella_purge_notice_claim(1)" | grep -i 'permission denied')" ] && [ -n "$(as "${U}06" "select count(*) from public.business_purge_notices" | grep -i 'permission denied')" ] \
  && ok "signed in people can't claim notices or read the table" || bad "grants"
q "drop trigger zz_note_delete on public.businesses; drop function public.zz_note_delete(); drop table public.zz_deleted" > /dev/null
loc_done
