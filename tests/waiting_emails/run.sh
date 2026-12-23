#!/bin/bash
# The waiting Must emails (docs/BUSINESS_EMAILS.md, "The waiting emails"): M1 (read only after 3 days unpaid), M6
# (emergency not acknowledged in 15 minutes, withdrawn at the outbox if acknowledged meanwhile, AA34), M8 (number move
# approved), M9 and M10 (texting approved, needs a change), M11 (the per-business texting pause, AA33), M12 (ownership
# transfer, AA31), M13 (support access, AA32), M22 (industry update: available, reminders, applied by itself) and M23
# (safety wording applied to every business).
# Each event lives on another branch, so this test builds the isolated database with that branch's migration files
# first, read with git show into a scratch folder (never into this branch), pinned to the commits below:
#   claude/aiphone-backend         e5720ad8  zella_emergency_ack, zella_number_moves
#   claude/business-manage-backend ed54cc14  zella_billing_read_only
#   claude/industries-backend      6a39a09d  zella_industry_identity, zella_industry_rule_list, zella_admin_industries
# zella_texting_registration is main's own file (from claude/fix-texting-sender, PR #174), applied from this branch.
# For each email file: without its source it refuses with VERSION_MISMATCH and changes nothing; apply, apply again,
# exact rollback, rollback again, apply again; the event queues exactly one intent in its own transaction; a replay
# queues none (AUT-3); a wrong role can't cause it; another business gets none and is never named (TEN-7, TEN-8);
# nothing leaves while email_live is off (NN-3); dates are on the business's own clock in American style with the zone
# named (AA21, AA27). Isolated server only (QA-1); fake businesses, people and numbers (SEC-4).
#   ZWAIT_SCRATCH=<folder> tests/waiting_emails/run.sh       (template ZPG_TEMPLATE, default zwait_live)
set -u
export ZLIVE_BUSINESSES=1   # a business written as live gets its fallback number first, as a real one (tests/lib/live_businesses.sql)
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zwait_live}
# production now (deploy queue repair, 15 Dec 2026): most of these files are in production since; the pending files
# before the first of them still pending come in deploy order (tests/lib/pending_until.sh). sql/zella_email_emergency_ack.sql
# is in production since 15 Dec 2026 (deploy batch 2), so it is no longer the one to stop before (CodeAnt on #847)
export LOC_BASE=now
. "$(dirname "$0")/../locations/lib.sh"
SCR=${ZWAIT_SCRATCH:-$(mktemp -d)}; mkdir -p "$SCR"
AIPHONE=e5720ad8d79e6ae3b57f95af54bc169c970d9ef6
MANAGE=ed54cc14bf7428cd7ba7e17e4fc07def6343e6de; INDUSTRIES=6a39a09d627a0fa10d2a4e7f6ac6d90194bad4f0
src() { # commit file: the source branch's migration, from git into the scratch folder, then applied (not when production has it)
  in_production "$2" && return 0
  git -C "$REPO" show "$1:sql/$2.sql" > "$SCR/$2.sql" 2> /dev/null || { bad "can't read sql/$2.sql at ${1:0:8} (git fetch origin first)"; loc_done; exit 1; }
  "${P[@]}" -f "$SCR/$2.sql" > /dev/null 2>&1 || { bad "source $2: $("${P[@]}" -f "$SCR/$2.sql" 2>&1 | grep -m1 ERROR)"; loc_done; exit 1; }
}

loc_build ${ZT_DB:-zwait_emails}
loc_people
q "insert into public.platform_role_permissions (role, permission) values ('support_admin', 'support.manage')" > /dev/null
q "insert into auth.users (id, email, invited_at) values ('${U}12', 'person12@locations.test', now()), ('${U}13', 'person13@locations.test', now())" > /dev/null
BA=$(mkbiz 'Test Acme Salons' 'America/Chicago'); BB=$(mkbiz 'Test Other Diner' 'America/Denver'); BC=$(mkbiz 'Test Coast Salon' 'America/Los_Angeles')
industry "$BA" beauty-salon; industry "$BB" restaurant; industry "$BC" beauty-salon
for b in "$BA" "$BB" "$BC"; do plan "$b" apex 3 > /dev/null; done
member "$BA" "${U}01" owner > /dev/null; member "$BA" "${U}02" admin > /dev/null; member "$BA" "${U}04" staff > /dev/null; member "$BA" "${U}05" viewer > /dev/null
member "$BB" "${U}06" owner > /dev/null; member "$BB" "${U}11" admin > /dev/null
member "$BC" "${U}12" owner > /dev/null; member "$BC" "${U}13" admin > /dev/null
for f in "${LOC_FILES[@]}" zella_location_number_billing zella_email_intents_one_queue zella_billing_email_fixes zella_email_must; do
  in_production $f || { bad "needs $f, which is not in production (sql/MANIFEST)"; loc_done; exit 1; }; done
FILES=(zella_email_emergency_ack zella_email_number_moves zella_email_texting_registration zella_email_read_only zella_email_industry_updates zella_email_safety_lines
  zella_texting_pause zella_email_texting_pause zella_support_access zella_ownership_transfer)
SOURCED=(zella_email_emergency_ack zella_email_number_moves zella_email_texting_registration zella_email_read_only zella_email_industry_updates zella_email_safety_lines
  zella_texting_pause zella_email_texting_pause)
ZW_ORDER=$(node "$REPO/scripts/deploy_order.mjs") || { bad "scripts/deploy_order.mjs failed"; loc_done; exit 1; }
# FILES is set above: under set -u an unset list fails only inside the process substitution, so grep would match
# nothing and the pending files would be skipped (CodeAnt on #847, 16 Dec 2026)
ZW_FIRST=$(awk '$2 !~ /^skip:/ {print $1}' <<< "$ZW_ORDER" | grep -m1 -xF -f <(printf '%s\n' "${FILES[@]}"))
if [ -n "$ZW_FIRST" ]; then
  "$REPO/tests/lib/pending_until.sh" "$DB" "$ZW_FIRST" || { bad "the pending files before $ZW_FIRST"; loc_done; exit 1; }
fi
srv "select public.zella_platform_partner_set('${U}07', '${U}10', 'The owner names the partner')" > /dev/null

# ---- without its source each file refuses clearly and changes nothing (DB-3)
S0=$(snapshot); refused=0
# (a file whose source production already has can't be tried without it: those are left out, and counted)
nsrc=0
for M in "${SOURCED[@]}"; do
  case $M in zella_email_emergency_ack) need=zella_emergency_ack;; zella_email_number_moves) need=zella_number_moves;; zella_email_texting_registration) need=zella_texting_registration;;
    zella_email_read_only) need=zella_billing_read_only;; zella_email_industry_updates|zella_email_safety_lines) need=zella_admin_industries;; *) need=zella_texting_pause;; esac
  if in_production $need || in_production $M; then continue; fi
  nsrc=$((nsrc + 1))
  apply $M; e=$(apply_err $M); if grep -q VERSION_MISMATCH <<< "$e" && [ "$(snapshot)" = "$S0" ]; then refused=$((refused + 1)); else bad "$M without its source: $e"; fi
done
[ "$refused" = $nsrc ] && [ $nsrc -gt 0 ] && ok "each of the $nsrc files whose source production doesn't have refuses with VERSION_MISMATCH before its source migration, and changes nothing" || true

# ---- the sources, in the order recorded in docs/BUSINESS_EMAILS.md
src $AIPHONE zella_emergency_ack; src $AIPHONE zella_number_moves; { in_production zella_texting_registration || apply zella_texting_registration; } || { bad "source zella_texting_registration: $(apply_err zella_texting_registration)"; loc_done; exit 1; }; src $MANAGE zella_billing_read_only
src $INDUSTRIES zella_industry_identity; src $INDUSTRIES zella_industry_rule_list; src $INDUSTRIES zella_admin_industries
ok "the source migrations apply from their own branches (git show into a scratch folder)"
# a file in production (sql/MANIFEST) had its apply and rollback cycle before it was deployed, and later files build on
# what it made: applying it again must still change nothing (DB-2). Every pending one: the whole cycle
for M in "${FILES[@]}"; do echo "-- $M"
  # (or, where a later file in production changed what it made, it refuses with VERSION_MISMATCH on that one function
  # and changes nothing: only these, each named, so a missing prerequisite or other drift still fails)
  if in_production $M; then S_M=$(snapshot); apply $M; rc=$?
    case $M in zella_email_number_moves) superseded='public.zella_email_number_move_trg()';;
      zella_support_access) superseded='public.zella_support_access_read(uuid,text,integer,integer)';; *) superseded='';; esac   # sql/zella_support_access_mask.sql changed it
    { [ $rc = 0 ] || { [ -n "$superseded" ] && grep -qF "VERSION_MISMATCH: $superseded is not the version this file makes" <<< "$(apply_err $M)"; }; } \
      && [ "$(snapshot)" = "$S_M" ] && ok "in production: applying it again changes nothing" || bad "$M reapply: $(apply_err $M)"
  else apply_cycle $M; fi
done
[ "$(q "select count(*) from cron.job where jobname = 'zella_email_read_only_sweep'")" = 1 ] && ok "M1: the read only sweep runs as a database scheduled job (ARC-5)" || bad "cron"

n() { q "select count(*) from public.billing_email_intents where code = '$1'${2:+ and business_id = '$2'}"; }
fact() { q "select data ->> '$2' from public.billing_email_intents where code = '$1'${3:+ and business_id = '$3'} order by created_at desc limit 1"; }
people() { q "select coalesce(string_agg(p ->> 'user_id', ',' order by p ->> 'user_id'), '') from (select people from public.billing_email_intents where code = '$1' and business_id = '$2' order by created_at desc limit 1) i, jsonb_array_elements(i.people) p"; }
render() { q "select data from public.billing_email_intents where code = '$1' and business_id = '$2' order by created_at desc limit 1" | node "$REPO/tests/email_system/render.mjs" "$1" "${3:-owner}"; }
AMDATE() { echo "[A-Z][a-z]{2} [0-9]{1,2}, [0-9]{4} at [0-9]{1,2}:[0-9]{2} (AM|PM), $1 time"; }
AMDAY='[A-Z][a-z]{2} [0-9]{1,2}, [0-9]{4}'
dated() { # code business fact pattern: the fact is a date in that pattern and the rendered email shows it
  local d t; d=$(fact "$1" "$3" "$2"); t=$(render "$1" "$2")
  grep -Eqx "$4" <<< "$d" && grep -qF "$d" <<< "$t" && ! grep -q '^ERROR' <<< "$t" && ok "$1: renders strictly, with \"$d\" on the business's own clock" || bad "$1 $3 \"$d\" / $(head -c 200 <<< "$t")"
}

# ---- M6: an emergency call not acknowledged in 15 minutes (AP9), to the owners; never the caller
call() { q "insert into public.calls (business_id, direction, status, from_number, transcript, escalation_reason, escalated_at, needs_human)
            values ('$1', 'inbound', 'completed', '+15555550142', 'Taylor Brooks says the boiler is leaking', '$2', now() - interval '${3:-20} minutes', true) returning id" | head -1; }
CA=$(call "$BA" emergency); CB=$(call "$BB" emergency); CN=$(call "$BA" complaint)
[ -n "$(as "${U}01" "select public.zella_emergency_ack_check()" | grep -i 'permission denied')" ] && [ "$(n M6)" = 0 ] && ok "M6: a business owner can't run the check (server only), and nothing is queued" || bad "M6 role"
srv "select public.zella_emergency_ack_check()" > /dev/null
[ "$(n M6 "$BA")/$(n M6 "$BB")/$(n M6)" = "1/1/2" ] && ok "M6: each unacknowledged emergency queues one email for its own business; a complaint none" || bad "M6 count $(n M6 "$BA")/$(n M6 "$BB")/$(n M6)"
[ "$(people M6 "$BA")/$(people M6 "$BB")" = "${U}01/${U}06" ] && ok "M6: to each business's owners only" || bad "M6 people $(people M6 "$BA")/$(people M6 "$BB")"
q "update public.emergency_ack_alerts set last_alerted_at = now() - interval '16 minutes'" > /dev/null; srv "select public.zella_emergency_ack_check()" > /dev/null
[ "$(q "select max(times) from public.emergency_ack_alerts")/$(n M6)" = "2/2" ] && ok "M6: the second alert for the same call queues nothing more" || bad "M6 replay $(n M6)"
[ "$(fact M6 minutes "$BA")" -ge 15 ] 2> /dev/null && ok "M6: says how many minutes it has waited ($(fact M6 minutes "$BA"))" || bad "M6 minutes"
dated M6 "$BA" cameIn "$(AMDATE Chicago)"; dated M6 "$BB" cameIn "$(AMDATE Denver)"
[ -z "$(q "select 1 from public.billing_email_intents where code = 'M6' and data::text ~* 'taylor|brooks|boiler|0142'")" ] && ok "M6: never the caller's name, number or words (COM-5, PRV-3)" || bad "M6 caller data"
# AA34: checked again just before sending; an M6 whose call was acknowledged meanwhile is withdrawn, never sent late
TA6=$(render M6 "$BA"); TB6=$(render M6 "$BB")
srv "select public.zella_queue_platform_email('$BA', 'M6', 'email:M6:$CA:${U}01', 'person1@locations.test', 'An emergency call still needs a person', '<p>x</p>', \$t\$$TA6\$t\$, true, '${U}01', '{}')" > /dev/null
srv "select public.zella_queue_platform_email('$BB', 'M6', 'email:M6:$CB:${U}06', 'person6@locations.test', 'An emergency call still needs a person', '<p>x</p>', \$t\$$TB6\$t\$, true, '${U}06', '{}')" > /dev/null
q "update public.calls set escalation_acknowledged_at = now() where id = '$CA'" > /dev/null
q "insert into public.platform_settings (key, value) values ('email_live', 'true') on conflict (key) do update set value = excluded.value" > /dev/null
# production's switch-on cutoff (sql/zella_email_switch_on_cutoff.sql, "don't send old ones") would finish the emails just
# queued as dry runs; these checks are about emails queued while email is on, so the switch-on moment is set before them
q "update public.platform_settings set value = to_jsonb(now() - interval '1 day') where key = 'email_live_on_at'" > /dev/null
GOT=$(srv "select string_agg(dedupe_key, ',') from public.zella_claim_platform_emails(20) where code = 'M6'")
q "update public.platform_settings set value = 'false' where key = 'email_live'" > /dev/null
[ "$GOT" = "email:M6:$CB:${U}06" ] && [ "$(q "select status || '/' || last_error from public.platform_emails where dedupe_key = 'email:M6:$CA:${U}01'")" = "suppressed/withdrawn: the emergency call was acknowledged" ] \
  && ok "M6: just before sending, the email for an acknowledged call is withdrawn; the unacknowledged one is handed over (AA34, NN-11)" || bad "M6 withdraw $GOT / $(q "select status from public.platform_emails where dedupe_key = 'email:M6:$CA:${U}01'")"
q "update public.platform_emails set status = 'queued', next_attempt_at = now(), attempts = 0 where dedupe_key = 'email:M6:$CB:${U}06'; update public.calls set escalation_resolved_at = now() where id = '$CB'" > /dev/null
srv "select count(*) from public.zella_claim_platform_emails(20)" > /dev/null
[ "$(q "select status from public.platform_emails where dedupe_key = 'email:M6:$CB:${U}06'")" = suppressed ] && ok "M6: a resolved call's email is withdrawn too, also while email_live is off" || bad "M6 resolved"
# an acknowledgement that commits after the withdrawal step but before the claim step: the claim skips that M6 too.
# Another session holds a row the claim's held step must update, and acknowledges the call as it lets go.
CX=$(q "insert into public.calls (business_id, direction, status, from_number, escalation_reason, escalated_at, needs_human)
        values ('$BA', 'inbound', 'completed', '+15555550143', 'emergency', now() - interval '20 minutes', true) returning id" | head -1)
for k in "email:M6:$CX:${U}01" "email:M6:held-blocker:${U}01"; do
  srv "select public.zella_queue_platform_email('$BA', 'M6', '$k', 'person1@locations.test', 'An emergency call still needs a person', '<p>x</p>', \$t\$$TA6\$t\$, true, '${U}01', '{}')" > /dev/null
done
q "update public.platform_emails set attempts = 5, next_attempt_at = now() - interval '1 minute' where dedupe_key = 'email:M6:held-blocker:${U}01'" > /dev/null
q "insert into public.platform_settings (key, value) values ('email_live', 'true') on conflict (key) do update set value = excluded.value" > /dev/null
# production's switch-on cutoff (sql/zella_email_switch_on_cutoff.sql, "don't send old ones") would finish the emails just
# queued as dry runs; these checks are about emails queued while email is on, so the switch-on moment is set before them
q "update public.platform_settings set value = to_jsonb(now() - interval '1 day') where key = 'email_live_on_at'" > /dev/null
"${P[@]}" -c "begin; select 1 from public.platform_emails where dedupe_key = 'email:M6:held-blocker:${U}01' for update; select pg_sleep(1.5);
              update public.calls set escalation_acknowledged_at = now() where id = '$CX'; commit;" > /dev/null 2>&1 &
sleep 0.5; GOT=$(srv "select coalesce(string_agg(dedupe_key, ','), '') from public.zella_claim_platform_emails(20) where code = 'M6'"); wait
q "update public.platform_settings set value = 'false' where key = 'email_live'" > /dev/null
srv "select count(*) from public.zella_claim_platform_emails(20)" > /dev/null
[ -z "$GOT" ] && [ "$(q "select status from public.platform_emails where dedupe_key = 'email:M6:$CX:${U}01'")" = suppressed ] \
  && ok "M6: a call acknowledged between the withdrawal and the claim is not handed over; the next run withdraws it (NN-11)" || bad "M6 race: claimed \"$GOT\""

# an email still sending from an earlier live period (claimed, never answered, then email switched off and on again)
# finishes as a dry run with a plain reason and is never handed over again ("don't send old ones", owner 4 Dec and
# 15 Dec 2026); one claimed in the current live period and not answered is still tried again
for k in stale-send fresh-send; do
  srv "select public.zella_queue_platform_email('$BA', 'M6', 'email:M6:$k:${U}01', 'person1@locations.test', 'An emergency call still needs a person', '<p>x</p>', \$t\$$TA6\$t\$, true, '${U}01', '{}')" > /dev/null
done
q "update public.platform_emails set status = 'sending', attempts = 1, created_at = now() - interval '2 days', claimed_at = now() - interval '2 days',
     next_attempt_at = now() - interval '1 minute' where dedupe_key = 'email:M6:stale-send:${U}01';
   update public.platform_emails set status = 'sending', attempts = 1, created_at = now() - interval '30 minutes', claimed_at = now() - interval '20 minutes',
     next_attempt_at = now() - interval '1 minute' where dedupe_key = 'email:M6:fresh-send:${U}01'" > /dev/null
q "insert into public.platform_settings (key, value) values ('email_live', 'true') on conflict (key) do update set value = excluded.value" > /dev/null
q "update public.platform_settings set value = to_jsonb(now() - interval '1 hour') where key = 'email_live_on_at'" > /dev/null
GOT=$(srv "select coalesce(string_agg(dedupe_key, ',' order by dedupe_key), '') from public.zella_claim_platform_emails(20) where dedupe_key like 'email:M6:%-send:%'")
q "update public.platform_settings set value = 'false' where key = 'email_live'" > /dev/null
[ "$GOT" = "email:M6:fresh-send:${U}01" ] \
  && [ "$(q "select status || '/' || last_error from public.platform_emails where dedupe_key = 'email:M6:stale-send:${U}01'")" = "dry_run/Sending was not confirmed before email was switched off" ] \
  && ok "an email still sending from before email was switched on again finishes as a dry run and is not handed over; one from the current live period is tried again" \
  || bad "stale sending: claimed \"$GOT\", $(q "select status || '/' || coalesce(last_error, '-') from public.platform_emails where dedupe_key = 'email:M6:stale-send:${U}01'")"

# a switch change while a claim runs: the claim takes email_live's switch lock (shared) before it reads the switch and
# its cutoff, so it waits for the change and uses the new cutoff (CodeAnt on #838). Another session, holding the switch's
# own lock (as zella_live_switches takes it), moves the switch-on moment to now; an email queued 30 minutes ago then
# finishes as a dry run, never handed over with the old cutoff
srv "select public.zella_queue_platform_email('$BA', 'M6', 'email:M6:switch-race:${U}01', 'person1@locations.test', 'An emergency call still needs a person', '<p>x</p>', \$t\$$TA6\$t\$, true, '${U}01', '{}')" > /dev/null
q "update public.platform_emails set created_at = now() - interval '30 minutes', next_attempt_at = now() - interval '1 minute' where dedupe_key = 'email:M6:switch-race:${U}01';
   insert into public.platform_settings (key, value) values ('email_live', 'true') on conflict (key) do update set value = excluded.value;
   update public.platform_settings set value = to_jsonb(now() - interval '1 hour') where key = 'email_live_on_at'" > /dev/null
"${P[@]}" -c "begin; select pg_advisory_xact_lock(hashtextextended('zella_live_switch:email_live:', 0)); select pg_sleep(1.5);
              update public.platform_settings set value = to_jsonb(clock_timestamp()) where key = 'email_live_on_at'; commit;" > /dev/null 2>&1 &
# the claim starts only once that session holds the switch lock (seen in its sleep, after taking it), never on a timer;
# if it is never seen, the check fails rather than run without the race
holding() { for _ in $(seq 1 200); do
    [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and pid <> pg_backend_pid() and wait_event = 'PgSleep' and query like '%$1%'")" = 1 ] && return 0
    sleep 0.05; done; return 1; }
if holding 'zella_live_switch:email_live:'; then
  GOT=$(srv "select coalesce(string_agg(dedupe_key, ','), '') from public.zella_claim_platform_emails(20) where dedupe_key like 'email:M6:switch-race:%'")
else GOT="the other session was never seen holding the lock"; fi; wait
q "update public.platform_settings set value = 'false' where key = 'email_live'" > /dev/null
[ -z "$GOT" ] && [ "$(q "select status from public.platform_emails where dedupe_key = 'email:M6:switch-race:${U}01'")" = dry_run ] \
  && ok "a switch change during a claim: the claim waits for it and uses the new switch-on moment (the earlier email finishes as a dry run)" \
  || bad "switch race: claimed \"$GOT\", $(q "select status from public.platform_emails where dedupe_key = 'email:M6:switch-race:${U}01'")"

# a direct switch-off (the service role may write off straight to platform_settings, without the switch lock): written
# but not committed when a claim starts, the claim waits for it and then sees email off, so it hands nothing over
# (CodeAnt on #839)
srv "select public.zella_queue_platform_email('$BA', 'M6', 'email:M6:direct-off:${U}01', 'person1@locations.test', 'An emergency call still needs a person', '<p>x</p>', \$t\$$TA6\$t\$, true, '${U}01', '{}')" > /dev/null
q "update public.platform_emails set next_attempt_at = now() - interval '1 minute' where dedupe_key = 'email:M6:direct-off:${U}01';
   insert into public.platform_settings (key, value) values ('email_live', 'true') on conflict (key) do update set value = excluded.value;
   update public.platform_settings set value = to_jsonb(now() - interval '1 day') where key = 'email_live_on_at'" > /dev/null
"${P[@]}" -c "begin; update public.platform_settings set value = 'false'::jsonb, updated_at = now() where key = 'email_live'; select pg_sleep(1.5); commit; -- direct-off" > /dev/null 2>&1 &
if holding 'direct-off'; then
  GOT=$(srv "select coalesce(string_agg(dedupe_key, ','), '') from public.zella_claim_platform_emails(20) where dedupe_key like 'email:M6:direct-off:%'")
else GOT="the other session was never seen writing"; fi; wait
[ -z "$GOT" ] && [ "$(q "select status from public.platform_emails where dedupe_key = 'email:M6:direct-off:${U}01'")" = dry_run ] \
  && ok "a direct switch-off written during a claim: the claim waits for it, sees email off and hands nothing over" \
  || bad "direct off: claimed \"$GOT\", $(q "select status from public.platform_emails where dedupe_key = 'email:M6:direct-off:${U}01'")"

# ---- M8: a number move approved, to the losing business's owners only; never the receiving business
q "insert into public.business_phone_numbers (business_id, e164, status) values ('$BA', '+15555550199', 'active'), ('$BA', '+15555550198', 'active')" > /dev/null
N1=$(q "select id from public.business_phone_numbers where e164 = '+15555550199'"); N2=$(q "select id from public.business_phone_numbers where e164 = '+15555550198'")
MV=$(srv "select public.zella_number_move_prepare('${U}07', '$N1', '$BB', 'Morgan Hale, owner, agreed by phone', now() - interval '2 hours', 'The owner asked us to move it') ->> 'id'")
[ "$(srv "select public.zella_number_move_decide('${U}08', '$MV', true, 'Support tries to approve')")/$(srv "select public.zella_number_move_decide('${U}07', '$MV', true, 'Own request')")/$(n M8)" = "APPROVER_REQUIRED/OWN_REQUEST/0" ] \
  && ok "M8: someone who isn't the owner or the partner, or the person who prepared it, can't approve; nothing is queued" || bad "M8 roles $(n M8)"
srv "select public.zella_number_move_decide('${U}10', '$MV', true, 'Partner approves the move')" > /dev/null
[ "$(srv "select public.zella_number_move_decide('${U}10', '$MV', true, 'Again')")/$(n M8 "$BA")/$(n M8 "$BB")" = "NOT_PENDING/1/0" ] && ok "M8: the approval queues one email for the losing business; approving again none; the receiving business none" || bad "M8 count $(n M8 "$BA")/$(n M8 "$BB")"
[ "$(people M8 "$BA")" = "${U}01" ] && ok "M8: to the losing business's owners" || bad "M8 people $(people M8 "$BA")"
[ -z "$(q "select 1 from public.billing_email_intents where code = 'M8' and (data::text ilike '%Other Diner%' or data::text like '%$BB%')")" ] && ok "M8: never names the receiving business (TEN-8)" || bad "M8 names B"
[ "$(fact M8 phone "$BA")/$(fact M8 consentBy "$BA")" = "(555) 555 0199/Morgan Hale, owner, agreed by phone" ] && ok "M8: the business's own number and the consent as recorded" || bad "M8 facts"
dated M8 "$BA" moveAt "$(AMDATE Chicago)"; dated M8 "$BA" consentAt "$(AMDATE Chicago)"
MV2=$(srv "select public.zella_number_move_prepare('${U}07', '$N2', '$BB', 'Agreed to move it to Test Other Diner', now() - interval '1 hour', 'The owner asked us to move it') ->> 'id'")
srv "select public.zella_number_move_decide('${U}10', '$MV2', true, 'Partner approves the move')" > /dev/null
[ "$(n M8)/$(q "select count(*) from public.platform_alerts where kind = 'business_email_held' and dedupe_key = 'm8:$MV2'")" = "1/1" ] && ok "M8: a consent note naming the receiving business is never emailed; a person is alerted instead" || bad "M8 named $(n M8)"
BD=$(mkbiz 'Zo' 'America/New_York')
q "insert into public.business_phone_numbers (business_id, e164, status) values ('$BC', '+15555550197', 'active'), ('$BC', '+15555550196', 'active')" > /dev/null
N3=$(q "select id from public.business_phone_numbers where e164 = '+15555550197'"); N4=$(q "select id from public.business_phone_numbers where e164 = '+15555550196'")
MV3=$(srv "select public.zella_number_move_prepare('${U}07', '$N3', '$BD', 'Agreed on the phone with Zo, its owner', now() - interval '1 hour', 'The owner asked us to move it') ->> 'id'")
srv "select public.zella_number_move_decide('${U}10', '$MV3', true, 'Partner approves the move')" > /dev/null
MV4=$(srv "select public.zella_number_move_prepare('${U}07', '$N4', '$BD', 'Zoe Park, owner, agreed by phone', now() - interval '1 hour', 'The owner asked us to move it') ->> 'id'")
srv "select public.zella_number_move_decide('${U}10', '$MV4', true, 'Partner approves the move')" > /dev/null
[ "$(q "select count(*) from public.platform_alerts where kind = 'business_email_held' and dedupe_key = 'm8:$MV3'")/$(q "select count(*) from public.billing_email_intents where code = 'M8' and dedupe_key like '%$MV3%'")" = "1/0" ] \
  && ok "M8: a receiving business with a 2 letter name named in the note is held too, never emailed" || bad "M8 short name $(n M8)"
[ "$(q "select count(*) from public.billing_email_intents where code = 'M8' and dedupe_key like '%$MV4%'")/$(q "select count(*) from public.platform_alerts where dedupe_key = 'm8:$MV4'")" = "1/0" ] \
  && ok "M8: a short name inside another word (Zo in Zoe) is not a match; that email is queued" || bad "M8 short name false match"

# ---- M9: texting registration approved, to the owners and admins
[ "$(as "${U}01" "select public.zella_admin_set_texting_registration('$BA', 'approved', 'The owner tries to approve', 'camp_1', null)" aal2)/$(n M9)" = "NOT_ALLOWED/0" ] \
  && ok "M9: a business owner can't record a texting approval; nothing is queued" || bad "M9 role $(n M9)"
reg() { as "${U}07" "select public.zella_admin_set_texting_registration('$1', '$2', 'Carrier result recorded', 'camp_1', ${3:-null}) ->> 'status'" aal2; }
reg "$BA" submitted > /dev/null; [ "$(n M9)" = 0 ] && ok "M9: a submitted registration queues nothing" || bad "M9 submitted"
reg "$BA" approved > /dev/null; reg "$BA" approved > /dev/null
[ "$(n M9 "$BA")/$(people M9 "$BA")" = "1/${U}01,${U}02" ] && ok "M9: approval queues one email to the owners and admins; recording approved again none" || bad "M9 $(n M9 "$BA")/$(people M9 "$BA")"
[ "$(fact M9 numbers "$BA")" = 2 ] && ok "M9: counts the business's own active numbers it covers (LO12)" || bad "M9 numbers $(fact M9 numbers "$BA")"
dated M9 "$BA" date "$AMDAY"
reg "$BB" approved > /dev/null
[ "$(n M9 "$BB")/$(q "select count(*) from public.platform_alerts where kind = 'business_email_held' and business_id = '$BB' and dedupe_key like 'm9:%'")" = "0/1" ] \
  && ok "M9: a business with no number of its own isn't told it can text customers (D1, NN-11); a person is alerted" || bad "M9 no number"
reg "$BA" not_started > /dev/null; reg "$BA" approved > /dev/null
[ "$(n M9 "$BA")" = 2 ] && ok "M9: approved again after a reset is a new approval, one more email" || bad "M9 again $(n M9 "$BA")"

# ---- M1: read only after 3 days unpaid, then nothing once paused (BIL-6, P2, C8)
sub() { q "insert into public.subscriptions (business_id, status, billing_interval, provider, external_subscription_id, past_due_since, current_period_start, current_period_end)
           values ('$1', 'past_due', 'monthly', 'stripe', 'sub_$2', now() - interval '$3', now() - interval '20 days', now() + interval '10 days') returning id" | head -1; }
inv() { # business suffix [subscription, default sub_<suffix>; empty for none] [kind]
  local s=${3-sub_$2}
  q "insert into public.billing_invoices (business_id, stripe_invoice_id, stripe_subscription_id, kind, status, number, currency, total_minor, amount_due_minor, amount_paid_minor, lines, livemode)
     values ('$1', 'in_$2', nullif('$s', ''), '${4:-renewal}', 'payment_failed', 'ZV-$2', 'usd', 113440, 113440, 0, '[]', false)" > /dev/null; }
SA=$(sub "$BA" A '3 days 1 hour'); inv "$BA" A; SB=$(sub "$BB" B '1 day'); inv "$BB" B; SC=$(sub "$BC" C '3 days 2 hours')
inv "$BA" X "" other; q "update public.billing_invoices set created_at = now() + interval '1 minute', amount_due_minor = 999 where stripe_invoice_id = 'in_X'" > /dev/null
[ -n "$(as "${U}01" "select public.zella_email_read_only_sweep()" | grep -i 'permission denied')" ] && [ "$(n M1)" = 0 ] && ok "M1: a business owner can't run the sweep (server only)" || bad "M1 role"
[ "$(q "select public.zella_billing_read_only('$BA')")" = t ] && ok "M1: business A is read only by the source's own rule" || bad "M1 source"
[ "$(srv "select public.zella_email_read_only_sweep()")/$(srv "select public.zella_email_read_only_sweep()")" = "1/0" ] && ok "M1: the sweep queues one email; the next run none" || bad "M1 sweep"
[ "$(n M1 "$BA")/$(n M1 "$BB")/$(n M1 "$BC")" = "1/0/0" ] && ok "M1: only the business past 3 days unpaid; one only 1 day unpaid gets none" || bad "M1 count"
[ "$(q "select people is null from public.billing_email_intents where code = 'M1'")" = t ] && ok "M1: to the business's owners (the billing rule, resolved by the claim from that business)" || bad "M1 people"
[ "$(q "select count(*) from public.platform_alerts where kind = 'business_email_held' and business_id = '$BC' and dedupe_key like 'm1:%'")/$(n M1 "$BC")" = "1/0" ] && ok "M1: no unpaid invoice on file: nothing made up, a person is alerted (NN-11)" || bad "M1 no invoice"
[ "$(fact M1 amount "$BA")/$(fact M1 invoice "$BA")" = '$1,134.40/ZV-A' ] && ok "M1: the unpaid invoice of that subscription, its number and amount, not a newer unpaid invoice of another kind" || bad "M1 facts $(fact M1 amount "$BA") $(fact M1 invoice "$BA")"
dated M1 "$BA" readOnlyAt "$AMDAY"; dated M1 "$BA" pauseAt "$(AMDATE Chicago)"
grep -q "still answers every call" <<< "$(render M1 "$BA")" && ok "M1: says calls are still answered (BIL-5)" || bad "M1 calls"
[ "$(q "select count(*) from public.audit_logs where action = 'billing.read_only_started' and business_id = '$BA'")" = 1 ] && ok "M1: the read only start is audited once (DB-13)" || bad "M1 audit"
q "update public.subscriptions set past_due_since = now() - interval '6 days' where id = '$SB'" > /dev/null; inv "$BB" B2 sub_B > /dev/null
[ "$(srv "select public.zella_email_read_only_sweep()")/$(n M1 "$BB")" = "0/0" ] && ok "M1: past the pause (D5's email) it is too late for the read only email" || bad "M1 past pause"
q "update public.subscriptions set status = 'active', past_due_since = null where id = '$SA'" > /dev/null
q "update public.subscriptions set status = 'past_due' where id = '$SA'" > /dev/null; q "update public.subscriptions set past_due_since = now() - interval '4 days' where id = '$SA'" > /dev/null
[ "$(srv "select public.zella_email_read_only_sweep()")/$(n M1 "$BA")" = "1/2" ] && ok "M1: a later unpaid spell is a new email" || bad "M1 second spell $(n M1 "$BA")"
# 200 older held businesses (no invoice on file) never crowd out a later one whose invoice is on file (inside a rolled
# back transaction)
R=$("${P[@]}" -c "begin" \
  -c "insert into public.businesses (name, onboarding_status, timezone) select 'Test Held ' || g, 'active', 'America/Chicago' from generate_series(1, 200) g" \
  -c "insert into public.subscriptions (business_id, status, billing_interval, provider, external_subscription_id, past_due_since, current_period_start, current_period_end)
      select id, 'past_due', 'monthly', 'stripe', 'sub_held_' || id, now() - interval '4 days', now() - interval '20 days', now() + interval '10 days' from public.businesses where name like 'Test Held %'" \
  -c "insert into public.billing_invoices (business_id, stripe_invoice_id, stripe_subscription_id, kind, status, number, currency, total_minor, amount_due_minor, amount_paid_minor, lines, livemode)
      values ('$BC', 'in_C', 'sub_C', 'renewal', 'payment_failed', 'ZV-C', 'usd', 5000, 5000, 0, '[]', false)" \
  -c "set local role service_role" -c "select 'swept:' || public.zella_email_read_only_sweep()" -c "reset role" \
  -c "select 'c:' || count(*) from public.billing_email_intents where code = 'M1' and business_id = '$BC'" -c "rollback" 2>&1)
grep -qx "c:1" <<< "$R" && ok "M1: 200 older businesses held for a missing invoice don't crowd out one whose invoice is on file" || bad "M1 held crowd $(grep -E '^(swept|c):|ERROR' <<< "$R" | tr '\n' ' ')"

# ---- M22: an industry update available, its reminders, and applied by itself after 90 days (I1, I3)
SAL=$(q "select id from public.industries where slug = 'beauty-salon'")
draft() { as "${U}07" "select public.zella_admin_industry_draft_save('$SAL', \$j\$$1\$j\$::jsonb, $2) ->> 'revision'" aal2; }
R=$(draft '{"terminology":{"customer":"Guest"}}' 0)
SAFE=$(as "${U}07" "select public.zella_admin_industry_safety_lines_save('$SAL', 'Send emergencies to 911 first.', $R, 1, 'Counsel wording for emergencies', true) ->> 'revision'" aal2)
DR=$(q "select id from public.industry_versions where industry_id = '$SAL' and status = 'draft'")
srv "select public.zella_industry_draft_eval_record('$DR', $SAFE, true, null)" > /dev/null
[ "$(as "${U}09" "select public.zella_admin_industry_publish('$SAL', $SAFE, null)" aal2)/$(n M22)" = "NOT_ALLOWED/0" ] && ok "M22: an admin without platform.configure can't publish; nothing is queued" || bad "M22 role $(n M22)"
as "${U}07" "select public.zella_admin_industry_publish('$SAL', $SAFE, 'Guests and counsel wording')" aal2 > /dev/null
[ "$(n M22 "$BA")/$(n M22 "$BC")/$(n M22 "$BB")" = "1/1/0" ] && ok "M22: publishing queues one email per business of the industry; another industry's business none" || bad "M22 count $(n M22 "$BA")/$(n M22 "$BC")/$(n M22 "$BB")"
[ "$(people M22 "$BA")/$(people M22 "$BC")" = "${U}01/${U}12" ] && ok "M22: to each business's own owners (I1)" || bad "M22 people $(people M22 "$BA")/$(people M22 "$BC")"
[ "$(fact M22 change "$BA")" = "Updated: the words your AI receptionist uses, the safety wording." ] && ok "M22: what changes, in plain words from the versions themselves" || bad "M22 change $(fact M22 change "$BA")"
dated M22 "$BA" acceptBy "$AMDAY"; dated M22 "$BC" autoApply "$AMDAY"
UA=$(q "select id from public.business_industry_updates where business_id = '$BA' and status = 'available'"); UC=$(q "select id from public.business_industry_updates where business_id = '$BC' and status = 'available'")
q "update public.business_industry_updates set due_at = now() + interval '10 days' where id in ('$UA', '$UC')" > /dev/null
srv "select public.zella_industry_updates_due_batch(200)" > /dev/null; srv "select public.zella_industry_updates_due_batch(200)" > /dev/null
[ "$(q "select count(*) from public.billing_email_intents where code = 'M22' and dedupe_key = 'email:M22:$UA:d14'")/$(n M22 "$BA")" = "1/2" ] && ok "M22: the 14 day reminder queues one email; the next run none" || bad "M22 reminder $(n M22 "$BA")"
as "${U}12" "select public.zella_business_industry_update_accept('$UC', 1)" aal2 > /dev/null
[ "$(q "select status from public.business_industry_updates where id = '$UC'")/$(n M22 "$BC")" = "accepted/2" ] && ok "M22: the owner accepting it queues nothing" || bad "M22 owner accept $(n M22 "$BC")"
q "update public.business_industry_updates set due_at = now() - interval '1 minute' where id = '$UA'" > /dev/null
srv "select public.zella_industry_updates_due_batch(200)" > /dev/null; srv "select public.zella_industry_updates_due_batch(200)" > /dev/null
[ "$(q "select status || '/' || decided_via from public.business_industry_updates where id = '$UA'")/$(q "select count(*) from public.billing_email_intents where dedupe_key = 'email:M22:$UA:applied'")" = "accepted/automatic/1" ] \
  && ok "M22: applied by itself after the 90 days: one email; the next run none" || bad "M22 applied"
T=$(render M22 "$BA"); grep -q "applied by itself" <<< "$T" && grep -Eq "Applied $(AMDATE Chicago)" <<< "$T" && grep -Eq "You can undo it until: $AMDAY" <<< "$T" \
  && ok "M22: the applied email says so, when (Chicago time) and until when it can be undone" || bad "M22 applied render $(head -c 300 <<< "$T")"

# ---- M23: safety wording applied to every business of the industry at once (I2), owner only
[ "$(as "${U}09" "select public.zella_admin_industry_safety_apply_all('$SAL', 'safety_rules', 2, 'Urgent counsel wording', 'APPLY TO ALL')" aal2)/$(n M23)" = "NOT_ALLOWED/0" ] && ok "M23: an admin who isn't the owner can't apply safety lines to all; nothing is queued" || bad "M23 role"
as "${U}07" "select public.zella_admin_industry_safety_apply_all('$SAL', 'safety_rules', 2, 'Urgent counsel wording', 'APPLY TO ALL')" aal2 > /dev/null
[ "$(as "${U}07" "select public.zella_admin_industry_safety_apply_all('$SAL', 'safety_rules', 2, 'Urgent counsel wording', 'APPLY TO ALL')" aal2)/$(n M23 "$BA")/$(n M23 "$BC")/$(n M23 "$BB")" = "NO_CHANGE/1/1/0" ] \
  && ok "M23: one email per business of the industry; applying again none; another industry none" || bad "M23 count $(n M23 "$BA")/$(n M23 "$BC")/$(n M23 "$BB")"
[ "$(people M23 "$BA")/$(people M23 "$BC")" = "${U}01/${U}12" ] && ok "M23: to each business's own owners" || bad "M23 people"
[ "$(fact M23 change "$BA")" = "Send emergencies to 911 first." ] && [ -z "$(q "select 1 from public.billing_email_intents where code = 'M23' and data::text like '%Urgent counsel%'")" ] \
  && ok "M23: the new safety wording itself, never the owner's free text reason" || bad "M23 change"
dated M23 "$BA" time "$(AMDATE Chicago)"; dated M23 "$BC" time "$(AMDATE 'Los Angeles')"

# ---- M10: texting registration needs a change (AA33: no fix-by date), to the owners
[ "$(as "${U}01" "select public.zella_admin_set_texting_registration('$BA', 'rejected', 'The owner tries', 'camp_1', 'Name mismatch')" aal2)/$(n M10)" = "NOT_ALLOWED/0" ] \
  && ok "M10: a business owner can't record a rejection; nothing is queued" || bad "M10 role"
reg "$BA" rejected "'The business name does not match the tax record.'" > /dev/null; reg "$BA" rejected "'Again'" > /dev/null
[ "$(n M10 "$BA")/$(people M10 "$BA")/$(n M10 "$BB")" = "1/${U}01/0" ] && ok "M10: a rejection queues one email to the owners; recording rejected again none; the other business none" || bad "M10 $(n M10 "$BA")/$(people M10 "$BA")"
T=$(render M10 "$BA"); grep -q "The business name does not match the tax record." <<< "$T" && ! grep -qi "fix by" <<< "$T" && ! grep -q '^ERROR' <<< "$T" \
  && ok "M10: renders strictly with what the carriers said, and no fix-by date (AA33)" || bad "M10 render $(head -c 200 <<< "$T")"

# ---- M11: the per-business texting pause (AA33): comms.manage pauses, only the owner or the partner switches it back on
CU=$(q "insert into public.customers (business_id, first_name, phone) values ('$BA', 'Casey', '+15555550150') returning id" | head -1)
TK=$(q "insert into public.followup_tasks (business_id, customer_id, kind, channel, due_at, status) values ('$BA', '$CU', 'missed_call', 'sms', now(), 'in_progress') returning id" | head -1)
# each text to its business's own customer with that number (the dispatch destination rule, applied 8 Dec 2026)
CUB=$(q "insert into public.customers (business_id, first_name, phone) values ('$BB', 'Casey', '+15555550150') returning id" | head -1)
SMSBODY="Hello
$(q "select btrim(public.zella_sms_stop_line('en-US'))")"
logsms() { local m='{}' c="$CU"; [ -n "${4:-}" ] && m=$4; [ "$1" = "$BB" ] && c="$CUB"; srv "select public.zella_log_outbound_sms('$1', '$c', '+15555550150', coalesce(public.zella_text_sender('$1') ->> 'from', '+15555550199'), \$b\$$SMSBODY\$b\$, '$2', '${3:-queued}', \$j\$$m\$j\$::jsonb) ->> 'duplicate'"; }
# (production sends a live text only from the business's own registered number, sql/zella_texting_sender.sql, and
# only with the exact stop line, sql/zella_sms_stop_line.sql: the text goes from it, with it, as the app sends it)
[ "$(as "${U}01" "select public.zella_admin_texting_pause('$BA', 'Owner tries to pause')" aal2)/$(as "${U}08" "select public.zella_admin_texting_pause('$BA', 'No comms permission')" aal2)/$(n M11)" = "NOT_ALLOWED/NOT_ALLOWED/0" ] \
  && ok "M11: a business owner, or an admin without comms.manage, can't pause; nothing is queued" || bad "M11 role"
q "insert into public.platform_role_permissions (role, permission) values ('platform_operations', 'comms.manage')" > /dev/null
PZ=$(as "${U}09" "select public.zella_admin_texting_pause('$BA', 'Carrier flagged the texts as spam') ->> 'id'" aal2)
[ "$(as "${U}09" "select public.zella_admin_texting_pause('$BA', 'Again') ->> 'changed'" aal2)/$(n M11 "$BA")/$(people M11 "$BA")/$(n M11 "$BB")" = "false/1/${U}01/0" ] \
  && ok "M11: the pause queues one email to the owners; pausing again changes nothing; the other business none" || bad "M11 count $(n M11 "$BA")"
dated M11 "$BA" since "$(AMDATE Chicago)"
[ -z "$(q "select 1 from public.billing_email_intents where code = 'M11' and data::text like '%Carrier flagged the texts%'")" ] && ok "M11: the staff note is never emailed; the reason is fixed plain words" || bad "M11 note"
# production's texts need an approved texting registration first (sql/zella_texting_sender.sql); these checks are about the
# pause alone, so both businesses' registrations are approved here (M9 and M10 above are done with them)
q "insert into public.texting_registrations (business_id, status, approved_at) values ('$BA', 'approved', now()), ('$BB', 'approved', now())
   on conflict (business_id) do update set status = 'approved', approved_at = now(), rejected_at = null, rejection_reason = null" > /dev/null
# and its own number: the other business needs one to text at all
[ -n "$(q "select 1 from public.business_phone_numbers where business_id = '$BB' and status = 'active'")" ] \
  || q "insert into public.business_phone_numbers (business_id, e164, status) values ('$BB', '+15555550189', 'active')" > /dev/null
[ "$(logsms "$BA" pause-test-1 queued "{\"task_id\":\"$TK\"}")/$(q "select count(*) from public.sms_messages where metadata ->> 'dedupe_key' = 'pause-test-1'")/$(q "select status || ':' || outcome from public.followup_tasks where id = '$TK'")" = "true/0/pending:held: texting_paused" ] \
  && ok "M11: at the dispatch boundary a paused business's live text is not logged or sent; its task is held for later" || bad "M11 boundary $(q "select status || ':' || coalesce(outcome,'') from public.followup_tasks where id = '$TK'")"
[ "$(logsms "$BA" pause-test-2 dry_run)/$(logsms "$BB" pause-test-3)" = "false/false" ] && ok "M11: a dry run, and another business's text, are not held" || bad "M11 others"
# a team alert goes to an active member's own number
q "insert into auth.users (id, email, invited_at) values ('${U}77', 'team77@locations.test', now());
   insert into public.profiles (id, phone) values ('${U}77', '+15555550151') on conflict (id) do update set phone = excluded.phone" > /dev/null
member "$BA" "${U}77" staff > /dev/null
q "insert into public.sms_messages (business_id, direction, status, to_number, message_body, metadata) values ('$BA', 'outbound', 'queued', '+15555550151', 'Team alert', '{\"dedupe_key\":\"staffsms:t1\",\"staff_alert\":\"true\"}')" > /dev/null
[ "$(q "select count(*) from public.sms_messages where metadata ->> 'dedupe_key' = 'staffsms:t1'")" = 1 ] && ok "M11: texts to the business's own team still go" || bad "M11 team"
[ "$(as "${U}09" "select public.zella_admin_texting_unpause('$PZ', 'Carrier cleared it')" aal2)/$(as "${U}08" "select public.zella_admin_texting_unpause('$PZ', 'Carrier cleared it')" aal2)" = "APPROVER_REQUIRED/APPROVER_REQUIRED" ] \
  && ok "M11: only the Zella Voice owner or the partner switch texting back on" || bad "M11 unpause role"
as "${U}10" "select public.zella_admin_texting_unpause('$PZ', 'Carrier cleared the flag')" aal2 > /dev/null
[ "$(logsms "$BA" pause-test-4)/$(q "select count(*) from public.audit_logs where action in ('comms.texting_paused', 'comms.texting_unpaused') and business_id = '$BA'")/$(n M11 "$BA")" = "false/2/1" ] \
  && ok "M11: after the partner switches it back on texts are logged again; both steps audited; no extra email" || bad "M11 unpause"

# ---- M13: support access (AA32): a ticket and a reason, 2 hours, support.manage only, read only, every view audited
TA=$(q "insert into public.support_tickets (business_id, subject) values ('$BA', 'Booking question') returning id" | head -1)
TB=$(q "insert into public.support_tickets (business_id, subject) values ('$BB', 'Other question') returning id" | head -1)
op() { as "$1" "select public.zella_support_access_open('$2', '$3', array['transcripts'], '${4:-The owner asked us to check a booking call}') ->> 'id'" aal2; }
[ "$(op "${U}01" "$BA" "$TA")/$(op "${U}09" "$BA" "$TA")/$(op "${U}08" "$BA" "$TB")/$(op "${U}08" "$BA" "$TA" short)/$(n M13)" = "NOT_ALLOWED/NOT_ALLOWED/TICKET_REQUIRED/REASON_REQUIRED/0" ] \
  && ok "M13: a business owner or an admin without support.manage can't open; another business's ticket and a missing reason are refused; nothing queued" || bad "M13 roles"
GA=$(op "${U}08" "$BA" "$TA")
[ "$(n M13 "$BA")/$(people M13 "$BA")/$(n M13 "$BB")" = "1/${U}01/0" ] && ok "M13: opening queues one email to the owners at once; the other business none" || bad "M13 count"
[ "$(q "select expires_at - opened_at from public.support_access_grants where id = '$GA'")" = "02:00:00" ] && ok "M13: access lasts exactly 2 hours" || bad "M13 2h"
dated M13 "$BA" time "$(AMDATE Chicago)"; dated M13 "$BA" until "$(AMDATE Chicago)"
# the words are kept only for a business that keeps transcripts; this call's are written as such a business's would be
q "set session_replication_role = replica; update public.calls set transcript = 'Taylor Brooks says the boiler is leaking' where id = '$CA'" > /dev/null
R=$(as "${U}08" "select (public.zella_support_access_read('$GA', 'transcripts', 20, 0) -> 'rows')::text" aal2)
grep -q "boiler" <<< "$R" && [ "$(q "select count(*) from public.audit_logs where action = 'support.access_viewed' and entity_id = '$GA'")" = 1 ] && ! grep -q "$CB" <<< "$R" \
  && ok "M13: the opener reads this business's transcripts only, and the view is audited" || bad "M13 read $R"
[ "$(as "${U}08" "select public.zella_support_access_read('$GA', 'contact_details', 20, 0)" aal2)/$(as "${U}07" "select public.zella_support_access_read('$GA', 'transcripts', 20, 0)" aal2)" = "AREA_NOT_OPEN/NOT_ALLOWED" ] \
  && ok "M13: an area not opened, and another admin, are refused" || bad "M13 area"
[ "$(as "${U}12" "select public.zella_support_access_close('$GA', null)" aal2)/$(as "${U}01" "select public.zella_support_access_close('$GA', 'Done') ->> 'changed'" aal2)/$(as "${U}01" "select public.zella_support_access_close('$GA', 'Done') ->> 'changed'" aal2)" = "NOT_ALLOWED/true/false" ] \
  && ok "M13: another business's owner can't close it; the owner closes it, once" || bad "M13 close"
[ "$(as "${U}08" "select public.zella_support_access_read('$GA', 'transcripts', 20, 0)" aal2)/$(as "${U}01" "select public.zella_support_access_list('$BA') -> 0 ->> 'state'" aal2)/$(n M13 "$BA")" = "ACCESS_ENDED/closed/1" ] \
  && ok "M13: closed means no more reads; the business sees it closed; no extra email" || bad "M13 after close"
G2=$(op "${U}08" "$BA" "$TA"); q "update public.support_access_grants set opened_at = opened_at - interval '3 hours', expires_at = expires_at - interval '3 hours' where id = '$G2'" > /dev/null
[ "$(as "${U}08" "select public.zella_support_access_read('$G2', 'transcripts', 20, 0)" aal2)" = ACCESS_ENDED ] && ok "M13: after 2 hours access ends by itself" || bad "M13 expiry"
[ "$(q "select count(*) from public.audit_logs where action in ('support.access_opened', 'support.access_viewed', 'support.access_closed') and business_id = '$BA'")" = 4 ] && ok "M13: opening (2), viewing and closing are audited (SUP-1, TEN-6)" || bad "M13 audit"

# ---- M12: ownership transfer (AA31): code to the owner, the new owner accepts, 48 hour wait, the old owner stays as admin
treq() { as "$1" "select public.zella_ownership_transfer_request('$2', '$3') ->> 'id'" aal2; }
code() { q "select data ->> 'code' from public.billing_email_intents where code = 'M12' and dedupe_key like 'email:M12:$1:code%' order by created_at desc limit 1"; }
m12() { q "select count(*) from public.billing_email_intents where code = 'M12' and data ->> 'stage' = '$2' and business_id = '$1'"; }
[ "$(treq "${U}02" "$BA" "${U}04")/$(treq "${U}01" "$BA" "${U}06")/$(treq "${U}01" "$BA" "${U}01")/$(n M12)" = "NOT_ALLOWED/NEW_OWNER_NOT_MEMBER/NEW_OWNER_REQUIRED/0" ] \
  && ok "M12: only an owner asks; never to someone outside the business, or to themselves; nothing queued" || bad "M12 request roles"
XA=$(treq "${U}01" "$BA" "${U}02")
[ "$(treq "${U}01" "$BA" "${U}04")/$(m12 "$BA" code)/$(people M12 "$BA")" = "TRANSFER_OPEN/1/${U}01" ] && [ "$(code "$XA" | grep -Ecx '[0-9]{6}')" = 1 ] \
  && ok "M12: the code goes to the asking owner only; one open transfer per business" || bad "M12 code $(m12 "$BA" code)/$(people M12 "$BA")"
[ "$(q "select code_hash ~ '^[0-9a-f]{64}' from public.ownership_transfers where id = '$XA'")" = t ] && [ -z "$(q "select 1 from public.audit_logs where entity_id = '$XA' and new_data::text like '%$(code "$XA")%'")" ] \
  && ok "M12: only the code's hash is kept; the audit never holds the code" || bad "M12 hash"
W=$(as "${U}01" "select public.zella_ownership_transfer_confirm('$XA', '000000x')::text" aal2)
[ "$(as "${U}02" "select public.zella_ownership_transfer_confirm('$XA', '$(code "$XA")')" aal2)/$(q "select code_tries from public.ownership_transfers where id = '$XA'")" = "NOT_ALLOWED/1" ] && grep -q CODE_WRONG <<< "$W" \
  && ok "M12: a wrong code counts a try (kept); the new owner can't confirm for the owner" || bad "M12 confirm roles $W"
as "${U}01" "select public.zella_ownership_transfer_confirm('$XA', '$(code "$XA")')" aal2 > /dev/null
[ "$(q "select status || ':' || (code_hash is null) from public.ownership_transfers where id = '$XA'")/$(m12 "$BA" requested)/$(people M12 "$BA")" = "awaiting_acceptance:true/1/${U}01,${U}02" ] \
  && ok "M12: the right code is the second confirmation (SEC-18); the owners and the new owner are told" || bad "M12 requested $(people M12 "$BA")"
dated M12 "$BA" time "$(AMDATE Chicago)"
[ "$(as "${U}01" "select public.zella_ownership_transfer_accept('$XA')" aal2)/$(as "${U}02" "select public.zella_ownership_transfer_accept('$XA') ->> 'status'" aal2)/$(as "${U}02" "select public.zella_ownership_transfer_accept('$XA')" aal2)" = "NOT_ALLOWED/waiting/NOT_WAITING_FOR_ACCEPTANCE" ] \
  && [ "$(m12 "$BA" accepted)" = 1 ] && ok "M12: only the new owner accepts, once; the 48 hour wait starts and both are told" || bad "M12 accept"
dated M12 "$BA" until "$(AMDATE Chicago)"
[ "$(q "select hold_until - accepted_at from public.ownership_transfers where id = '$XA'")/$(srv "select public.zella_ownership_transfer_complete_due(100) ->> 'completed'")" = "2 days/0" ] && ok "M12: nothing moves during the 48 hours" || bad "M12 hold"
q "update public.ownership_transfers set hold_until = now() - interval '1 minute' where id = '$XA'" > /dev/null
[ "$(srv "select public.zella_ownership_transfer_complete_due(100) ->> 'completed'")/$(srv "select public.zella_ownership_transfer_complete_due(100) ->> 'completed'")" = "1/0" ] \
  && [ "$(q "select string_agg(user_id || ':' || role, ',' order by user_id) from public.business_members where business_id = '$BA' and user_id in ('${U}01', '${U}02')")" = "${U}01:admin,${U}02:owner" ] \
  && [ "$(m12 "$BA" completed)/$(people M12 "$BA")" = "1/${U}01,${U}02" ] && ok "M12: after the wait the new owner is owner and the old owner an admin (AA31); both told once" || bad "M12 complete $(people M12 "$BA")"
[ "$(q "select count(*) from public.audit_logs where entity_id = '$XA' and action like 'business.ownership_transfer%'")" = 6 ] && ok "M12: every step audited (requested, code sent, wrong code, confirmed, accepted, transferred)" || bad "M12 audit $(q "select string_agg(action, ',') from public.audit_logs where entity_id = '$XA'")"
[ "$(q "select old_data ->> 'new_owner_role_before' from public.audit_logs where entity_id = '$XA' and action = 'business.ownership_transferred'")" = admin ] \
  && ok "M12: the audit records the new owner's real role before (admin)" || bad "M12 audit role $(q "select old_data from public.audit_logs where entity_id = '$XA' and action = 'business.ownership_transferred'")"
XC=$(treq "${U}12" "$BC" "${U}13"); as "${U}12" "select public.zella_ownership_transfer_confirm('$XC', '$(code "$XC")')" aal2 > /dev/null
[ "$(as "${U}13" "select public.zella_ownership_transfer_cancel('$XC', null)" aal2)/$(as "${U}10" "select public.zella_ownership_transfer_cancel('$XC', null)" aal2)/$(as "${U}10" "select public.zella_ownership_transfer_cancel('$XC', 'The owner called to stop it') ->> 'status'" aal2)" = "NOT_ALLOWED/REASON_REQUIRED/cancelled" ] \
  && [ "$(m12 "$BC" cancelled)/$(fact M12 cancelledBy "$BC")/$(people M12 "$BC")" = "1/Zella Voice/${U}12,${U}13" ] && ok "M12: the new owner can't cancel; the partner cancels with a reason; both are told" || bad "M12 cancel"
XB=$(treq "${U}06" "$BB" "${U}11"); as "${U}06" "select public.zella_ownership_transfer_cancel('$XB', null)" aal2 > /dev/null
[ "$(m12 "$BB" cancelled)/$(m12 "$BB" code)" = "0/1" ] && ok "M12: canceled before the code was entered: only the owner knew, nobody else is emailed" || bad "M12 early cancel"
XB=$(treq "${U}06" "$BB" "${U}11"); as "${U}06" "select public.zella_ownership_transfer_confirm('$XB', '$(code "$XB")')" aal2 > /dev/null; as "${U}11" "select public.zella_ownership_transfer_accept('$XB')" aal2 > /dev/null
q "update public.business_members set status = 'suspended' where business_id = '$BB' and user_id = '${U}11'; update public.ownership_transfers set hold_until = now() - interval '1 minute' where id = '$XB'" > /dev/null
[ "$(srv "select public.zella_ownership_transfer_complete_due(100) ->> 'cancelled'")/$(q "select role from public.business_members where business_id = '$BB' and user_id = '${U}06'")/$(m12 "$BB" cancelled)" = "1/owner/1" ] \
  && ok "M12: a new owner removed during the wait: canceled, nothing changes, the owner is told" || bad "M12 stale"
[ "$(as "${U}11" "select count(*) from public.ownership_transfers")/$(as "${U}06" "select count(*) from public.ownership_transfers")" = "0/2" ] \
  && ok "M12: a new owner who is no longer an active member reads none of the business's transfers; its owner reads them" || bad "M12 read policy $(as "${U}11" "select count(*) from public.ownership_transfers")"
# AA35: a request nobody accepts expires after 7 days, both told once; an expired one can't be accepted
XE=$(treq "${U}12" "$BC" "${U}13"); as "${U}12" "select public.zella_ownership_transfer_confirm('$XE', '$(code "$XE")')" aal2 > /dev/null
XK=$(treq "${U}02" "$BA" "${U}04")
q "update public.ownership_transfers set requested_at = now() - interval '7 days 1 minute' where id in ('$XE', '$XK')" > /dev/null
[ "$(as "${U}13" "select public.zella_ownership_transfer_accept('$XE')" aal2)" = TRANSFER_EXPIRED ] && ok "M12: a request older than 7 days can't be accepted (AA35)" || bad "M12 expired accept"
[ "$(srv "select public.zella_ownership_transfer_complete_due(100) ->> 'expired'")/$(srv "select public.zella_ownership_transfer_complete_due(100) ->> 'expired'")" = "2/0" ] \
  && [ "$(q "select string_agg(status, ',' order by status) from public.ownership_transfers where id in ('$XE', '$XK')")" = "expired,expired" ] && ok "M12: the sweep expires both once; the next run none" || bad "M12 expiry sweep"
[ "$(m12 "$BC" expired)/$(people M12 "$BC")/$(m12 "$BA" expired)" = "1/${U}12,${U}13/0" ] && ok "M12: the expiry email is queued once, to the owner and the new owner; none while only the owner knew (code never entered)" || bad "M12 expiry email $(m12 "$BC" expired)/$(people M12 "$BC")"
T=$(render M12 "$BC"); grep -q "didn't accept it within 7 days" <<< "$T" && grep -Eq "Expired $(AMDATE 'Los Angeles')" <<< "$T" && ok "M12: the expiry email renders strictly on the business's clock" || bad "M12 expiry render $(head -c 200 <<< "$T")"
[ -n "$(as "${U}01" "select public.zella_ownership_transfer_complete_due(100)" | grep -i 'permission denied')" ] && ok "M12: signed in users can't run the completion (server only)" || bad "M12 server only"
[ "$(as "${U}13" "select count(*) from public.ownership_transfers")" = 2 ] && ok "M12: the new owner, still an active member, reads the transfers made to them" || bad "M12 recipient read $(as "${U}13" "select count(*) from public.ownership_transfers")"
# a suspension that commits while the completion runs: the completion waits for it, sees it, and cancels
XL=$(treq "${U}12" "$BC" "${U}13"); as "${U}12" "select public.zella_ownership_transfer_confirm('$XL', '$(code "$XL")')" aal2 > /dev/null; as "${U}13" "select public.zella_ownership_transfer_accept('$XL')" aal2 > /dev/null
q "update public.ownership_transfers set hold_until = now() - interval '1 minute' where id = '$XL'" > /dev/null
"${P[@]}" -c "begin; update public.business_members set status = 'suspended' where business_id = '$BC' and user_id = '${U}13'; select pg_sleep(1.5); commit;" > /dev/null 2>&1 &
sleep 0.5; R=$(srv "select public.zella_ownership_transfer_complete_due(100) ->> 'cancelled'"); wait
[ "$R/$(q "select string_agg(user_id || ':' || role, ',' order by user_id) from public.business_members where business_id = '$BC'")/$(q "select status from public.ownership_transfers where id = '$XL'")" = "1/${U}12:owner,${U}13:admin/cancelled" ] \
  && ok "M12: the new owner suspended while the completion runs: it waits, cancels, and the owner stays the owner" || bad "M12 race $R/$(q "select string_agg(user_id || ':' || role || ':' || status, ',') from public.business_members where business_id = '$BC'")"
q "update public.business_members set status = 'active' where business_id = '$BC' and user_id = '${U}13'" > /dev/null

# ---- never another business's people (TEN-7); the claim; nothing leaves while email_live is off (NN-3)
[ "$(q "select count(*) from public.billing_email_intents i, jsonb_array_elements(i.people) p where i.code in ('M1','M6','M8','M9','M10','M11','M12','M13','M22','M23')
        and not exists (select 1 from public.business_members m where m.business_id = i.business_id and m.user_id = (p ->> 'user_id')::uuid)")" = 0 ] \
  && ok "no waiting email names a person of another business" || bad "cross people"
C=$(q "select count(*) from public.zella_billing_email_claim(200) c, jsonb_array_elements(c.recipients) r where c.code in ('M1','M6','M8','M9','M10','M11','M12','M13','M22','M23')
          and not exists (select 1 from public.business_members m join auth.users u on u.id = m.user_id where m.business_id = c.business_id and u.email = r ->> 'email')")
[ "$C" = 0 ] && [ "$(q "select count(*) from public.billing_email_intents where status = 'pending' and code in ('M1','M6','M8','M9','M10','M11','M12','M13','M22','M23')")" = 0 ] \
  && ok "the claim hands every waiting email to the worker, each to its own business's people only" || bad "claim $C"
q "update public.platform_settings set value = 'false' where key = 'email_live'" > /dev/null
held=0
for c in M1 M6 M8 M9 M10 M11 M12 M13 M22 M23; do
  T=$(render $c "$BA"); k="email:$c:held-test:${U}01"
  srv "select public.zella_queue_platform_email('$BA', '$c', '$k', 'person1@locations.test', 'Subject', '<p>x</p>', \$t\$$T\$t\$, true, '${U}01', '{}')" > /dev/null
  [ "$(srv "select count(*) from public.zella_claim_platform_emails(20)")/$(q "select status from public.platform_emails where dedupe_key = '$k'")" = "0/dry_run" ] && held=$((held + 1)) || bad "$c email_live"
done
[ "$held" = 10 ] && ok "with email_live off none of the 10 is handed to the provider; each is kept as a dry run (NN-3)" || true

# ---- rollback with emails queued keeps them (they are the record); the three new features refuse once they hold records
EMAILS=(zella_email_texting_pause zella_email_emergency_ack zella_email_number_moves zella_email_texting_registration zella_email_read_only zella_email_industry_updates zella_email_safety_lines)
# the files in production (sql/MANIFEST) are not rolled back here: later files build on what they made (their rollbacks
# ran before they were deployed); every pending one is, and its triggers go (each file's tables below)
declare -A ETAB=([zella_email_texting_pause]=business_texting_pauses [zella_email_emergency_ack]=emergency_ack_alerts [zella_email_number_moves]=number_moves
  [zella_email_texting_registration]=texting_registrations [zella_email_read_only]=businesses [zella_email_industry_updates]="business_industry_updates business_industry_update_reminders"
  [zella_email_safety_lines]=industry_safety_applications)
Q0=$(q "select count(*) from public.billing_email_intents"); RBN=0; TABS=""
for M in "${EMAILS[@]}"; do in_production $M && continue; RBN=$((RBN + 1)); [ $M = zella_email_read_only ] || TABS="$TABS ${ETAB[$M]}"; rollback $M || bad "rollback $M: $(rollback_err $M)"; done
TLIST=$(for t in $TABS; do printf "'public.%s'::regclass," "$t"; done); TLIST=${TLIST%,}
[ "$(q "select count(*) from public.billing_email_intents")" = "$Q0" ] && [ "$(q "select count(*) from pg_trigger where tgname like 'zella_email_%' and tgrelid in ($TLIST)")" = 0 ] \
  && { in_production zella_email_emergency_ack || [ -z "$(q "select 1 from pg_proc where proname = 'zella_claim_platform_emails' and prosrc like '%withdrawn: the emergency%'")" ]; } \
  && ok "the $RBN pending email rollbacks run with emails queued, keep every queued email, remove their triggers and restore the outbox claim (the M6 withdrawal stays while sql/zella_email_emergency_ack.sql is in production)" || bad "rollback with emails"
[ "$(rollback_try zella_texting_pause)/$(rollback_try zella_support_access)/$(rollback_try zella_ownership_transfer)" = "ROLLBACK_BLOCKED/ROLLBACK_BLOCKED/ROLLBACK_BLOCKED" ] \
  && ok "the pause, support access and ownership transfer rollbacks refuse once they hold records (roll forward)" || bad "feature rollbacks"
# a record written while the rollback runs: the rollback waits for it and refuses, nothing is dropped (the tables are
# emptied first so the check would otherwise pass)
q "delete from public.business_texting_pauses; delete from public.support_access_grants; delete from public.ownership_transfers" > /dev/null
race() { # migration table insert
  "${P[@]}" -c "begin; $3; select pg_sleep(1.5); commit;" > /dev/null 2>&1 &
  sleep 0.5; local e; e=$(rollback_try $1); wait
  echo "$e/$(q "select count(*) from public.$2" 2>&1 | head -1)"
}
[ "$(race zella_texting_pause business_texting_pauses "insert into public.business_texting_pauses (business_id, note) values ('$BA', 'Race test pause')")" = "ROLLBACK_BLOCKED/1" ] \
  && [ "$(race zella_support_access support_access_grants "insert into public.support_access_grants (business_id, ticket_id, areas, reason, opened_by, opened_at, expires_at)
                 values ('$BA', '$TA', array['transcripts'], 'Race test opening', '${U}08', now(), now() + interval '2 hours')")" = "ROLLBACK_BLOCKED/1" ] \
  && [ "$(race zella_ownership_transfer ownership_transfers "insert into public.ownership_transfers (business_id, from_user, to_user, status) values ('$BC', '${U}12', '${U}13', 'cancelled')")" = "ROLLBACK_BLOCKED/1" ] \
  && ok "a pause, grant or transfer written while its rollback runs is kept: the rollback waits for it and refuses" || bad "rollback race"
# sql/zella_email_emergency_ack.sql is in production since 15 Dec 2026 (deploy batch 2) and is not rolled back above:
# then its trigger still queues one M6 for the new alert; while it is pending, its rollback leaves none (CodeAnt on #847)
M6B=$(n M6 "$BA"); if in_production zella_email_emergency_ack; then M6W=$((M6B + 1)); M6S="queues its one M6 (the email file is in production)"; else M6W=$M6B; M6S="queues nothing"; fi
CD=$(call "$BA" emergency 30); srv "select public.zella_emergency_ack_check()" > /dev/null
[ "$(q "select count(*) from public.emergency_ack_alerts where call_id = '$CD'")/$(n M6 "$BA")" = "1/$M6W" ] && ok "after the rollbacks the source works as before and $M6S" || bad "source after rollback"

# the claim missing (dropped by someone else): M6's rollback refuses it as drift (ROLLBACK_DRIFT), never a raw error,
# and changes nothing; with the claim put back from the archive it rolls back as before (CodeAnt on #838)
apply zella_email_emergency_ack || bad "M6 apply again: $(apply_err zella_email_emergency_ack)"
CLAIM_DEF=$(q "select pg_get_functiondef('public.zella_claim_platform_emails(integer)'::regprocedure)")
q "drop function public.zella_claim_platform_emails(integer)" > /dev/null
[ "$(rollback_try zella_email_emergency_ack)" = ROLLBACK_DRIFT ] && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_email_emergency_ack'")" = 1 ] \
  && ok "M6 rollback: a missing claim is refused as drift (ROLLBACK_DRIFT) and the archive row is kept" || bad "M6 rollback with the claim missing: $(grep -m1 ERROR "$ZLOG/rollback_zella_email_emergency_ack")"
"${P[@]}" -c "$CLAIM_DEF" > /dev/null; q "grant execute on function public.zella_claim_platform_emails(integer) to service_role; revoke all on function public.zella_claim_platform_emails(integer) from public, anon, authenticated" > /dev/null
rollback zella_email_emergency_ack && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_email_emergency_ack'")" = 0 ] \
  && ok "M6 rollback with the claim back: runs and removes the archive row" || bad "M6 rollback after the claim was put back: $(grep -m1 ERROR "$ZLOG/rollback_zella_email_emergency_ack")"

loc_done
