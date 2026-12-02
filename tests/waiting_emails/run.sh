#!/bin/bash
# The waiting Must emails whose events now exist (docs/BUSINESS_EMAILS.md, "The waiting emails"): M1 (read only after 3
# days unpaid), M6 (emergency not acknowledged in 15 minutes), M8 (number move approved), M9 (texting approved), M22
# (industry update: available, reminders, applied by itself) and M23 (safety wording applied to every business).
# Each event lives on another branch, so this test builds the isolated database with that branch's migration files
# first, read with git show into a scratch folder (never into this branch), pinned to the commits below:
#   claude/aiphone-backend         e5720ad8  zella_emergency_ack, zella_number_moves
#   claude/fix-texting-sender      00521174  zella_texting_registration          (PR #174)
#   claude/business-manage-backend ed54cc14  zella_billing_read_only
#   claude/industries-backend      6a39a09d  zella_industry_identity, zella_industry_rule_list, zella_admin_industries
# For each email file: without its source it refuses with VERSION_MISMATCH and changes nothing; apply, apply again,
# exact rollback, rollback again, apply again; the event queues exactly one intent in its own transaction; a replay
# queues none (AUT-3); a wrong role can't cause it; another business gets none and is never named (TEN-7, TEN-8);
# nothing leaves while email_live is off (NN-3); dates are on the business's own clock in American style with the zone
# named (AA21, AA27). Isolated server only (QA-1); fake businesses, people and numbers (SEC-4).
#   ZWAIT_SCRATCH=<folder> tests/waiting_emails/run.sh       (template ZPG_TEMPLATE, default zwait_live)
set -u
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zwait_live}
. "$(dirname "$0")/../locations/lib.sh"
SCR=${ZWAIT_SCRATCH:-$(mktemp -d)}; mkdir -p "$SCR"
AIPHONE=e5720ad8d79e6ae3b57f95af54bc169c970d9ef6; TEXTING=005211746f810f0986517477dd79662cec8e2250
MANAGE=ed54cc14bf7428cd7ba7e17e4fc07def6343e6de; INDUSTRIES=6a39a09d627a0fa10d2a4e7f6ac6d90194bad4f0
src() { # commit file: the source branch's migration, from git into the scratch folder, then applied
  git -C "$REPO" show "$1:sql/$2.sql" > "$SCR/$2.sql" 2> /dev/null || { bad "can't read sql/$2.sql at ${1:0:8} (git fetch origin first)"; loc_done; exit 1; }
  "${P[@]}" -f "$SCR/$2.sql" > /dev/null 2>&1 || { bad "source $2: $("${P[@]}" -f "$SCR/$2.sql" 2>&1 | grep -m1 ERROR)"; loc_done; exit 1; }
}

loc_build ${ZT_DB:-zwait_emails}
loc_people
q "insert into auth.users (id, email, invited_at) values ('${U}12', 'person12@locations.test', now()), ('${U}13', 'person13@locations.test', now())" > /dev/null
BA=$(mkbiz 'Test Acme Salons' 'America/Chicago'); BB=$(mkbiz 'Test Other Diner' 'America/Denver'); BC=$(mkbiz 'Test Coast Salon' 'America/Los_Angeles')
industry "$BA" beauty-salon; industry "$BB" restaurant; industry "$BC" beauty-salon
for b in "$BA" "$BB" "$BC"; do plan "$b" apex 3 > /dev/null; done
member "$BA" "${U}01" owner > /dev/null; member "$BA" "${U}02" admin > /dev/null; member "$BA" "${U}04" staff > /dev/null; member "$BA" "${U}05" viewer > /dev/null
member "$BB" "${U}06" owner > /dev/null; member "$BB" "${U}11" admin > /dev/null
member "$BC" "${U}12" owner > /dev/null; member "$BC" "${U}13" admin > /dev/null
for f in "${LOC_FILES[@]}" zella_location_number_billing zella_email_intents_one_queue zella_billing_email_fixes zella_email_must; do apply $f || { bad "needs $f: $(apply_err $f)"; loc_done; exit 1; }; done
srv "select public.zella_platform_partner_set('${U}07', '${U}10', 'The owner names the partner')" > /dev/null

FILES=(zella_email_emergency_ack zella_email_number_moves zella_email_texting_registration zella_email_read_only zella_email_industry_updates zella_email_safety_lines)
# ---- without its source each file refuses clearly and changes nothing (DB-3)
S0=$(snapshot); refused=0
for M in "${FILES[@]}"; do
  e=$(apply_err $M); if grep -q VERSION_MISMATCH <<< "$e" && [ "$(snapshot)" = "$S0" ]; then refused=$((refused + 1)); else bad "$M without its source: $e"; fi
done
[ "$refused" = ${#FILES[@]} ] && ok "each of the ${#FILES[@]} email files refuses with VERSION_MISMATCH before its source migration, and changes nothing" || true

# ---- the sources, in the order recorded in docs/BUSINESS_EMAILS.md
src $AIPHONE zella_emergency_ack; src $AIPHONE zella_number_moves; src $TEXTING zella_texting_registration; src $MANAGE zella_billing_read_only
src $INDUSTRIES zella_industry_identity; src $INDUSTRIES zella_industry_rule_list; src $INDUSTRIES zella_admin_industries
ok "the source migrations apply from their own branches (git show into a scratch folder)"
for M in "${FILES[@]}"; do echo "-- $M"; apply_cycle $M; done
[ "$(q "select count(*) from cron.job where jobname = 'zella_email_read_only_sweep'")" = 1 ] && ok "M1: the read only sweep runs as a database scheduled job (ARC-5)" || bad "cron"

n() { q "select count(*) from public.billing_email_intents where code = '$1'${2:+ and business_id = '$2'}"; }
fact() { q "select data ->> '$2' from public.billing_email_intents where code = '$1'${3:+ and business_id = '$3'} order by created_at desc limit 1"; }
people() { q "select coalesce(string_agg(p ->> 'user_id', ',' order by p ->> 'user_id'), '') from (select people from public.billing_email_intents where code = '$1' and business_id = '$2' order by created_at desc limit 1) i, jsonb_array_elements(i.people) p"; }
render() { q "select data from public.billing_email_intents where code = '$1' and business_id = '$2' order by created_at desc limit 1" | node "$REPO/tests/email_system/render.mjs" "$1" "${3:-owner}"; }
AMDATE() { echo "[A-Z][a-z]{2} [0-9]{1,2}, [0-9]{4} at [0-9]{1,2}:[0-9]{2} (AM|PM), $1 time"; }
AMDAY='[A-Z][a-z]{2} [0-9]{1,2}, [0-9]{4}'
dated() { # code business fact pattern: the fact is a date in that pattern and the rendered email shows it
  local d t; d=$(fact "$1" "$3" "$2"); t=$(render "$1" "$2")
  echo "$d" | grep -Eqx "$4" && grep -qF "$d" <<< "$t" && ! grep -q '^ERROR' <<< "$t" && ok "$1: renders strictly, with \"$d\" on the business's own clock" || bad "$1 $3 \"$d\" / $(head -c 200 <<< "$t")"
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
inv() { q "insert into public.billing_invoices (business_id, stripe_invoice_id, kind, status, number, currency, total_minor, amount_due_minor, amount_paid_minor, lines, livemode)
           values ('$1', 'in_$2', 'renewal', 'payment_failed', 'ZV-$2', 'usd', 113440, 113440, 0, '[]', false)" > /dev/null; }
SA=$(sub "$BA" A '3 days 1 hour'); inv "$BA" A; SB=$(sub "$BB" B '1 day'); inv "$BB" B; SC=$(sub "$BC" C '3 days 2 hours')
[ -n "$(as "${U}01" "select public.zella_email_read_only_sweep()" | grep -i 'permission denied')" ] && [ "$(n M1)" = 0 ] && ok "M1: a business owner can't run the sweep (server only)" || bad "M1 role"
[ "$(q "select public.zella_billing_read_only('$BA')")" = t ] && ok "M1: business A is read only by the source's own rule" || bad "M1 source"
[ "$(srv "select public.zella_email_read_only_sweep()")/$(srv "select public.zella_email_read_only_sweep()")" = "1/0" ] && ok "M1: the sweep queues one email; the next run none" || bad "M1 sweep"
[ "$(n M1 "$BA")/$(n M1 "$BB")/$(n M1 "$BC")" = "1/0/0" ] && ok "M1: only the business past 3 days unpaid; one only 1 day unpaid gets none" || bad "M1 count"
[ "$(q "select people is null from public.billing_email_intents where code = 'M1'")" = t ] && ok "M1: to the business's owners (the billing rule, resolved by the claim from that business)" || bad "M1 people"
[ "$(q "select count(*) from public.platform_alerts where kind = 'business_email_held' and business_id = '$BC'")/$(n M1 "$BC")" = "1/0" ] && ok "M1: no unpaid invoice on file: nothing made up, a person is alerted (NN-11)" || bad "M1 no invoice"
[ "$(fact M1 amount "$BA")/$(fact M1 invoice "$BA")" = '$1,134.40/ZV-A' ] && ok "M1: the unpaid invoice's number and amount" || bad "M1 facts $(fact M1 amount "$BA")"
dated M1 "$BA" readOnlyAt "$AMDAY"; dated M1 "$BA" pauseAt "$(AMDATE Chicago)"
grep -q "still answers every call" <<< "$(render M1 "$BA")" && ok "M1: says calls are still answered (BIL-5)" || bad "M1 calls"
[ "$(q "select count(*) from public.audit_logs where action = 'billing.read_only_started' and business_id = '$BA'")" = 1 ] && ok "M1: the read only start is audited once (DB-13)" || bad "M1 audit"
q "update public.subscriptions set past_due_since = now() - interval '6 days' where id = '$SB'" > /dev/null; inv "$BB" B2 > /dev/null
[ "$(srv "select public.zella_email_read_only_sweep()")/$(n M1 "$BB")" = "0/0" ] && ok "M1: past the pause (D5's email) it is too late for the read only email" || bad "M1 past pause"
q "update public.subscriptions set status = 'active', past_due_since = null where id = '$SA'" > /dev/null
q "update public.subscriptions set status = 'past_due' where id = '$SA'" > /dev/null; q "update public.subscriptions set past_due_since = now() - interval '4 days' where id = '$SA'" > /dev/null
[ "$(srv "select public.zella_email_read_only_sweep()")/$(n M1 "$BA")" = "1/2" ] && ok "M1: a later unpaid spell is a new email" || bad "M1 second spell $(n M1 "$BA")"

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

# ---- never another business's people (TEN-7); the claim; nothing leaves while email_live is off (NN-3)
[ "$(q "select count(*) from public.billing_email_intents i, jsonb_array_elements(i.people) p where i.code in ('M1','M6','M8','M9','M22','M23')
        and not exists (select 1 from public.business_members m where m.business_id = i.business_id and m.user_id = (p ->> 'user_id')::uuid)")" = 0 ] \
  && ok "no waiting email names a person of another business" || bad "cross people"
C=$(q "select count(*) from public.zella_billing_email_claim(200) c, jsonb_array_elements(c.recipients) r where c.code in ('M1','M6','M8','M9','M22','M23')
          and not exists (select 1 from public.business_members m join auth.users u on u.id = m.user_id where m.business_id = c.business_id and u.email = r ->> 'email')")
[ "$C" = 0 ] && [ "$(q "select count(*) from public.billing_email_intents where status = 'pending' and code in ('M1','M6','M8','M9','M22','M23')")" = 0 ] \
  && ok "the claim hands every waiting email to the worker, each to its own business's people only" || bad "claim $C"
q "update public.platform_settings set value = 'false' where key = 'email_live'" > /dev/null
held=0
for c in M1 M6 M8 M9 M22 M23; do
  T=$(render $c "$BA"); k="email:$c:held-test:${U}01"
  srv "select public.zella_queue_platform_email('$BA', '$c', '$k', 'person1@locations.test', 'Subject', '<p>x</p>', \$t\$$T\$t\$, true, '${U}01', '{}')" > /dev/null
  [ "$(srv "select count(*) from public.zella_claim_platform_emails(20)")/$(q "select status from public.platform_emails where dedupe_key = '$k'")" = "0/dry_run" ] && held=$((held + 1)) || bad "$c email_live"
done
[ "$held" = 6 ] && ok "with email_live off none of the 6 is handed to the provider; each is kept as a dry run (NN-3)" || true

# ---- rollback with emails queued keeps them (they are the record), and the source still works after it
Q0=$(q "select count(*) from public.billing_email_intents")
for M in "${FILES[@]}"; do rollback $M || bad "rollback $M: $(rollback_err $M)"; done
[ "$(q "select count(*) from public.billing_email_intents")" = "$Q0" ] && [ "$(q "select count(*) from pg_trigger where tgname like 'zella_email_%' and tgrelid in ('public.emergency_ack_alerts'::regclass, 'public.number_moves'::regclass, 'public.texting_registrations'::regclass, 'public.business_industry_updates'::regclass, 'public.business_industry_update_reminders'::regclass, 'public.industry_safety_applications'::regclass)")" = 0 ] \
  && ok "the six rollbacks run with emails queued, keep every queued email and remove every trigger" || bad "rollback with emails"
CD=$(call "$BA" emergency 30); srv "select public.zella_emergency_ack_check()" > /dev/null
[ "$(q "select count(*) from public.emergency_ack_alerts where call_id = '$CD'")/$(n M6 "$BA")" = "1/1" ] && ok "after the rollback the source works as before and queues nothing" || bad "source after rollback"
loc_done
