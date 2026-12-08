#!/bin/bash
# The Must emails and the usage emails (sql/zella_email_must.sql, owner decision MA4): for each trigger, the event
# queues exactly one intent in its own transaction, a replay queues none, another business gets none and its people
# are never named (TEN-7), nothing leaves while email_live is off (NN-3), and the date in the rendered text is on the
# business's own clock in American style with the zone named (AA21, AA27). The waiting Must emails: their call point
# queues once and renders strictly. Apply, apply again, exact rollback, rollback again, apply again.
# Isolated server only (QA-1); fake businesses, people and numbers (SEC-4). Template: ZPG_TEMPLATE (zemail_live).
#   tests/email_system/run.sh
set -u
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zemail_live}
. "$(dirname "$0")/../locations/lib.sh"
loc_build ${ZT_DB:-zemail_must}
loc_people
BA=$(mkbiz 'Test Acme Salons' 'America/Chicago'); BB=$(mkbiz 'Test Other Salon' 'America/Denver')
for b in "$BA" "$BB"; do industry "$b" beauty-salon; plan "$b" apex 3 > /dev/null; done
member "$BA" "${U}01" owner > /dev/null; member "$BA" "${U}02" admin > /dev/null; MSA=$(member "$BA" "${U}04" staff); member "$BA" "${U}05" viewer > /dev/null
member "$BB" "${U}06" owner > /dev/null; member "$BB" "${U}11" admin > /dev/null
for f in "${LOC_FILES[@]}" zella_location_number_billing zella_email_intents_one_queue zella_billing_email_fixes; do apply $f || { bad "needs $f: $(apply_err $f)"; loc_done; exit 1; }; done
# payments are stubbed on in this isolated copy: zella_payments_live answers true for the run and is put back at the
# end; the payments_live flag itself is never switched on (NN-3)
PL_DEF=$(q "select pg_get_functiondef('public.zella_payments_live()'::regprocedure)")
q "create or replace function public.zella_payments_live() returns boolean language sql stable security definer set search_path = public as \$\$ select true \$\$" > /dev/null
M=zella_email_must

# ---- apply, again, rollback, again, apply
apply_cycle $M
[ "$(q "select count(*) from cron.job where jobname = 'zella_email_privacy_due_sweep'")" = 1 ] && ok "the privacy request sweep runs as a database scheduled job (ARC-5)" || bad "cron"

n() { q "select count(*) from public.billing_email_intents where code = '$1'${2:+ and business_id = '$2'}"; }
fact() { q "select data ->> '$2' from public.billing_email_intents where code = '$1'${3:+ and business_id = '$3'} order by created_at desc limit 1"; }
people() { q "select coalesce(string_agg(p ->> 'user_id', ',' order by p ->> 'user_id'), '') from public.billing_email_intents i, jsonb_array_elements(i.people) p where i.code = '$1' and i.business_id = '$2'"; }
render() { q "select data from public.billing_email_intents where code = '$1' and business_id = '$2' order by created_at desc limit 1" | node "$REPO/tests/email_system/render.mjs" "$1" "${3:-owner}"; }
AMDATE='[A-Z][a-z]{2} [0-9]{1,2}, [0-9]{4} at [0-9]{1,2}:[0-9]{2} (AM|PM), Chicago time'
AMDAY='[A-Z][a-z]{2} [0-9]{1,2}, [0-9]{4}'
# one check per Must email: once, the right people, the date on the business's clock in the rendered text, nothing for B
must() { # code, label, expected people, date fact, date pattern [, expected count]
  local code=$1 label=$2 want=$3 key=$4 pat=$5 cnt=${6:-1} txt d
  d=$(fact "$code" "$key" "$BA"); txt=$(render "$code" "$BA")
  [ "$(n "$code" "$BA")" = "$cnt" ] && ok "$code: $label queues one email per event" || bad "$code count $(n "$code" "$BA")"
  [ "$(q "select coalesce(string_agg(p ->> 'user_id', ',' order by p ->> 'user_id'), '') from (select people from public.billing_email_intents where code = '$code' and business_id = '$BA' order by created_at desc limit 1) i, jsonb_array_elements(i.people) p")" = "$want" ] && ok "$code: to this business's right people only" || bad "$code people $(people "$code" "$BA") want $want"
  echo "$d" | grep -Eqx "$pat" && grep -qF "$d" <<< "$txt" && ! grep -q '^ERROR' <<< "$txt" \
    && ok "$code: renders strictly, with \"$d\" on the business's clock" || bad "$code date \"$d\" / $(head -c 200 <<< "$txt")"
  [ "$(n "$code" "$BB")" = 0 ] && ok "$code: the other business gets none" || bad "$code other business"
}

# ---- M2 and M3: message only on and off, to the owners and admins
srv "select public.zella_platform_partner_set('${U}07', '${U}10', 'The owner names the partner')" > /dev/null
srv "select public.zella_live_switch_off('${U}07', 'full_service', '$BA', 'OFF', 'Calendar connection errors')" > /dev/null
must M2 "message only" "${U}01,${U}02" since "$AMDATE"
[ "$(fact M2 cause "$BA")" = "Calendar connection errors" ] && ok "M2: says why, in the words recorded" || bad "M2 cause"
srv "select public.zella_live_switch_off('${U}07', 'full_service', '$BA', 'OFF', 'Again')" > /dev/null
[ "$(n M2 "$BA")" = 1 ] && ok "M2: switching it off again changes nothing and queues nothing" || bad "M2 replay"
RID=$(srv "select public.zella_live_switch_request_on('${U}07', 'full_service', '$BA', 'Calendar fixed')")
srv "select public.zella_live_switch_decide('${U}10', '$RID', true, 'ON', 'Partner agrees')" > /dev/null
must M3 "back to full service" "${U}01,${U}02" time "$AMDATE"

# ---- M4 and M5: suspended by Zella Voice and lifted (payment is D8 and D9)
q "update public.businesses set suspended_at = now(), suspension_reason = 'A payment to Zella Voice was disputed with the bank' where id = '$BA'" > /dev/null
must M4 "suspended by Zella Voice" "${U}01" since "$AMDATE"
q "update public.businesses set suspension_reason = 'Updated note' where id = '$BA'" > /dev/null
[ "$(n M4 "$BA")" = 1 ] && ok "M4: a later edit of the same suspension queues nothing" || bad "M4 replay"
q "update public.businesses set suspended_at = null, suspension_reason = null where id = '$BA'" > /dev/null
must M5 "suspension lifted" "${U}01" time "$AMDATE"
q "update public.businesses set suspended_at = now(), suspension_reason = 'Payment overdue' where id = '$BB'" > /dev/null
[ "$(n M4 "$BB")" = 0 ] && ok "M4: a suspension for payment is D8's, never a second email" || bad "M4 payment"
q "update public.businesses set suspended_at = null, suspension_reason = null where id = '$BB'" > /dev/null
# an email that can't be queued never stops its event, and a person sees an alert with the code and its SQLSTATE only
q "alter table public.billing_email_intents rename to billing_email_intents_away" > /dev/null
q "update public.businesses set suspended_at = now(), suspension_reason = 'A test decision' where id = '$BB'" > /dev/null
q "update public.businesses set suspended_at = null, suspension_reason = null where id = '$BB'" > /dev/null
q "alter table public.billing_email_intents_away rename to billing_email_intents" > /dev/null
[ "$(q "select count(*) from public.platform_alerts where kind = 'business_email_failed' and business_id = '$BB' and detail ~ '^M[45]: error [0-9A-Z]{5}$'")" -ge 1 ] \
  && ok "an email that can't be queued: the event still happens and an alert says which email failed (code and SQLSTATE)" || bad "failure alert $(q "select string_agg(detail, ',') from public.platform_alerts where kind = 'business_email_failed'")"

# ---- M15: someone becomes an admin, to the owners and that person
q "update public.business_members set role = 'admin' where id = '$MSA'" > /dev/null
must M15 "a new admin" "${U}01,${U}04" time "$AMDATE"
q "update public.business_members set role = 'admin' where id = '$MSA'" > /dev/null
q "update public.business_members set role = 'manager' where id = '$MSA'" > /dev/null
[ "$(n M15 "$BA")" = 1 ] && ok "M15: the same role again, or a lower one, queues nothing" || bad "M15 replay $(n M15 "$BA")"
[ "$(fact M15 changedBy "$BA")/$(fact M15 newRole "$BA")" = "Zella Voice/admin" ] && ok "M15: says who changed it (the server is Zella Voice) and the new role" || bad "M15 facts $(fact M15 changedBy "$BA")"

# ---- M16: a whole business export starts
q "insert into public.business_export_jobs (business_id, business_name, status, requested_by, request_reason) values ('$BA', 'Test Acme Salons', 'approved', '${U}07', 'The owner asked for a copy')" > /dev/null
srv "select public.zella_export_claim()" > /dev/null
must M16 "an export started" "${U}01" time "$AMDATE"
q "update public.business_export_jobs set claimed_at = now() - interval '1 hour' where business_id = '$BA'" > /dev/null
srv "select public.zella_export_claim()" > /dev/null
[ "$(n M16 "$BA")" = 1 ] && ok "M16: claiming the same export again queues nothing" || bad "M16 replay"

# ---- M17: a privacy request at 21 days, 28 days and overdue (never who asked)
RQ=$(q "insert into public.data_rights_requests (business_id, kind, requester_name, requester_contact, created_at, due_at) values ('$BA', 'erase', 'Taylor Brooks', 'taylor@example.com', now() - interval '22 days', now() + interval '8 days') returning id" | head -1)
q "insert into public.data_rights_requests (business_id, kind, created_at, due_at) values ('$BB', 'export', now() - interval '5 days', now() + interval '25 days')" > /dev/null
[ "$(q "select public.zella_email_privacy_due_sweep()")/$(q "select public.zella_email_privacy_due_sweep()")" = "1/0" ] && ok "M17: the sweep queues the 21 day email once; the next run none" || bad "M17 sweep"
must M17 "a privacy request due" "${U}01" dueOn "$AMDAY"
[ -z "$(q "select 1 from public.billing_email_intents where code = 'M17' and (data::text ~* 'taylor|brooks')")" ] && ok "M17: never names who asked (COM-5)" || bad "M17 requester"
q "update public.data_rights_requests set created_at = now() - interval '29 days' where id = '$RQ'" > /dev/null; q "select public.zella_email_privacy_due_sweep()" > /dev/null
q "update public.data_rights_requests set due_at = now() - interval '1 hour' where id = '$RQ'" > /dev/null; q "select public.zella_email_privacy_due_sweep()" > /dev/null
[ "$(q "select string_agg(data ->> 'stage', ',' order by created_at) from public.billing_email_intents where code = 'M17'")" = "21,28,overdue" ] && ok "M17: one email at 21 days, 28 days and overdue" || bad "M17 stages"
grep -q "A privacy request is overdue" <<< "$(render M17 "$BA")" && ok "M17: the overdue email says so" || bad "M17 overdue render"
# 500 older requests already told about their stage never hold back a newer one (the batch counts only the untold)
q "insert into public.data_rights_requests (business_id, kind, created_at, due_at) select '$BB', 'export', now() - interval '27 days', now() + interval '3 days' from generate_series(1, 500)" > /dev/null
q "select public.zella_email_privacy_due_sweep()" > /dev/null
NEWER=$(q "insert into public.data_rights_requests (business_id, kind, created_at, due_at) values ('$BB', 'export', now() - interval '22 days', now() + interval '8 days') returning id" | head -1)
[ "$(q "select public.zella_email_privacy_due_sweep()")/$(q "select count(*) from public.billing_email_intents where dedupe_key = 'email:M17:$NEWER:21'")" = "1/1" ] \
  && ok "M17: request 501 is told on the next run, not held back by the 500 already told" || bad "M17 batch"
q "delete from public.billing_email_intents where code = 'M17' and business_id = '$BB'; delete from public.data_rights_requests where business_id = '$BB' and created_at <= now() - interval '21 days'" > /dev/null

# ---- usage: U1 to U4 at 80% and 100% (texts and emails), M21 at 105%
stripe_setup() { # business n
  local plan_id; plan_id=$(q "select id from public.business_plans where business_id = '$1' order by version desc limit 1")
  q "insert into public.subscriptions (business_id, status, billing_interval, provider, external_subscription_id, current_period_start, current_period_end)
     values ('$1', 'active', 'monthly', 'stripe', 'sub_$2', now() - interval '10 days', now() + interval '20 days');
     select public.zella_billing_open_period('$1', now())" > /dev/null
}
stripe_setup "$BA" A; stripe_setup "$BB" B
PK=$(q "select period_start::text from public.billing_periods where business_id = '$BA' order by period_start desc limit 1")
thr() { q "insert into public.usage_threshold_events (business_id, threshold_key, period_key, event_type, usage_minutes, limit_minutes, resource) values ('$BA', '$1:pct:$2', '$PK', 'approaching', $3, 100, '$1') on conflict do nothing" > /dev/null; }
thr texts 80 80; thr texts 100 100; thr emails 80 81; thr emails 100 100; thr texts 80 80
[ "$(n U1 "$BA")/$(n U2 "$BA")/$(n U3 "$BA")/$(n U4 "$BA")/$(n U1 "$BB")" = "1/1/1/1/0" ] && ok "U1 to U4: texts and emails at 80% and 100% queue one email each; a replay none; the other business none" || bad "U $(n U1 "$BA")/$(n U2 "$BA")/$(n U3 "$BA")/$(n U4 "$BA")"
T=$(render U3 "$BA"); [ "$(fact U3 used "$BA")" = 81 ] && grep -Eq "Renews: $AMDAY" <<< "$T" && ok "U3: the numbers and the renewal date on the business's clock" || bad "U3 $(head -c 300 <<< "$T")"
BUF=$(q "select id from public.allowance_buckets where business_id = '$BA' and resource = 'texts' and kind = 'buffer' limit 1")
if [ -n "$BUF" ]; then
  q "update public.allowance_buckets set used = granted where id = '$BUF'" > /dev/null; q "update public.allowance_buckets set used = granted where id = '$BUF'" > /dev/null
  [ "$(n M21 "$BA")/$(fact M21 resource "$BA")" = "1/texts" ] && ok "M21: the texts reserve used up queues one email; a replay none" || bad "M21 $(n M21 "$BA")"
  T=$(render M21 "$BA"); grep -q "All texts have stopped, including reminders" <<< "$T" && grep -Eq "Renews: $AMDAY" <<< "$T" && ok "M21: says every text stopped, with the renewal date" || bad "M21 render $(head -c 200 <<< "$T")"
else bad "M21: no texts reserve bucket in the test period"; fi

# ---- M24: Zella Voice changes the languages (a member's own change is theirs, no email)
q "insert into public.business_languages (business_id, primary_language, extra_languages) values ('$BA', 'en-US', '{}')" > /dev/null
[ "$(n M24 "$BA")" = 1 ] && [ "$(fact M24 after "$BA")" = English ] && ok "M24: languages set by Zella Voice queue one email" || bad "M24 insert $(n M24 "$BA")"
q "update public.business_languages set extra_languages = array['es'] where business_id = '$BA'" > /dev/null
[ "$(n M24 "$BA")/$(fact M24 before "$BA")/$(fact M24 after "$BA")" = "2/English/English and Spanish" ] && ok "M24: a change by Zella Voice says before and after" || bad "M24 $(fact M24 after "$BA")"
q "begin; select set_config('request.jwt.claims', json_build_object('sub','${U}01','role','authenticated')::text, true); update public.business_languages set extra_languages = '{}' where business_id = '$BA'; commit;" > /dev/null
[ "$(n M24 "$BA")" = 2 ] && ok "M24: the owner's own change queues nothing" || bad "M24 member"
q "update public.business_languages set extra_languages = '{}' where business_id = '$BA'" > /dev/null
[ "$(n M24 "$BA")" = 2 ] && ok "M24: saving the same languages again queues nothing" || bad "M24 replay"
must M24 "the receptionist changed by Zella Voice" "${U}01" time "$AMDATE" 2

# ---- M24 for the voice: the business's own voice (by anyone) and the platform default it inherits; display names only
V1=$(q "select c ->> 'id' from jsonb_array_elements(public.zella_voice_choices()) with ordinality c(c, o) order by o limit 1"); N1=$(q "select public.zella_email_voice_name('$V1')")
V2=$(q "select c ->> 'id' from jsonb_array_elements(public.zella_voice_choices()) with ordinality c(c, o) order by o offset 1 limit 1"); N2=$(q "select public.zella_email_voice_name('$V2')")
vn() { q "select count(*) from public.billing_email_intents where code = 'M24' and data ->> 'setting' = 'Voice'${1:+ and business_id = '$1'}"; }
q "begin; select set_config('request.jwt.claims', json_build_object('sub','${U}01','role','authenticated')::text, true); insert into public.business_voice (business_id, voice_id) values ('$BA', '$V1'); commit;" > /dev/null
q "update public.business_voice set voice_id = '$V1' where business_id = '$BA'" > /dev/null
[ "$(vn "$BA")/$(vn "$BB")" = "1/0" ] && ok "M24 voice: the owner choosing a voice queues one email; the same voice again none; the other business none" || bad "M24 voice $(vn "$BA")/$(vn "$BB")"
T=$(q "select data from public.billing_email_intents where code = 'M24' and data ->> 'setting' = 'Voice' and business_id = '$BA'")
[ "$(q "select (data ->> 'before') || '/' || (data ->> 'after') from public.billing_email_intents where code = 'M24' and data ->> 'setting' = 'Voice' and business_id = '$BA'")" = "The standard voice/$N1" ] \
  && ! grep -q "$V1" <<< "$T" && ok "M24 voice: before and after by display name (\"$N1\"), never the voice's id (AI-19)" || bad "M24 voice words $T"
grep -q "changed this setting" <<< "$(echo "$T" | node "$REPO/tests/email_system/render.mjs" M24)" && grep -Eq "When: $AMDATE" <<< "$(echo "$T" | node "$REPO/tests/email_system/render.mjs" M24)" && ok "M24 voice: names who changed it, on the business's clock" || bad "M24 voice render"
q "insert into public.platform_settings (key, value) values ('voice_tts_voice_id', to_jsonb('$V2'::text)) on conflict (key) do update set value = excluded.value" > /dev/null
q "update public.platform_settings set value = to_jsonb('$V2'::text) where key = 'voice_tts_voice_id'" > /dev/null
[ "$(vn "$BA")/$(vn "$BB")/$(q "select data ->> 'after' from public.billing_email_intents where code = 'M24' and data ->> 'setting' = 'Voice' and business_id = '$BB'")" = "1/1/$N2" ] \
  && ok "M24 voice: a new platform default reaches only the businesses that inherit it, once; the same default again none" || bad "M24 default $(vn "$BA")/$(vn "$BB")"

# ---- M25: the fallback number changes, last 4 digits only
AG=$(q "insert into public.ai_agents (business_id, name, agent_type, is_default) values ('$BA', 'Receptionist', 'receptionist', true) returning id" | head -1)
CF=$(q "insert into public.ai_agent_configs (agent_id, escalation_rules) values ('$AG', '{}') returning id" | head -1)
q "update public.ai_agent_configs set escalation_rules = '{\"fallback_number\": \"+15555550142\"}' where id = '$CF'" > /dev/null
q "update public.ai_agent_configs set escalation_rules = '{\"fallback_number\": \"+15555550142\"}' where id = '$CF'" > /dev/null
must M25 "where calls go changed" "${U}01" time "$AMDATE"
[ "$(fact M25 before "$BA")/$(fact M25 after "$BA")" = "Not set/ending 0142" ] && [ -z "$(q "select 1 from public.billing_email_intents where code = 'M25' and data::text like '%5555550142%'")" ] \
  && ok "M25: the number only as its last 4 digits; the same number again queues nothing" || bad "M25 words"

# ---- M27: an invitation expires, to the invited address only (resolved from this business's invitations)
IV=$(q "insert into public.business_invitations (business_id, email, owner_name, invited_by, status, expires_at) values ('$BA', 'invitee@example.com', 'Pat Doe', '${U}07', 'sent', now() - interval '1 hour') returning id" | head -1)
IB=$(q "insert into public.business_invitations (business_id, email, owner_name, invited_by, status, expires_at) values ('$BB', 'other@example.com', 'Lee Roe', '${U}07', 'sent', now() + interval '3 days') returning id" | head -1)
q "select public.zella_check_invitations()" > /dev/null; q "select public.zella_check_invitations()" > /dev/null
[ "$(n M27 "$BA")/$(n M27 "$BB")" = "1/0" ] && ok "M27: an expired invitation queues one email; the next check none; the other business none" || bad "M27 $(n M27 "$BA")"
grep -Eq "Expired $AMDATE" <<< "$(render M27 "$BA" invited)" && ok "M27: renders strictly for the invited person, the date on the business's clock" || bad "M27 render"
q "select public.zella_business_email('$BA', 'M27', 'cross:test', '{\"expiredOn\":\"x\"}', '[{\"invitation_id\":\"$IB\"}]')" > /dev/null

# ---- the waiting Must emails: their call point queues once, renders strictly; bad codes are refused
declare -A WAIT=(
  [M6]='{"cameIn":"Dec 6, 2026 at 2:14 AM, Chicago time","minutes":15}'
  [M8]='{"phone":"(555) 555 0199","moveAt":"Nov 12, 2026 at 3:02 PM, Chicago time","consentBy":"Alex Kim, owner","consentAt":"Nov 10, 2026 at 3:02 PM, Chicago time"}'
  [M9]='{"date":"Dec 9, 2026","numbers":4}' [M10]='{"fixBy":"Dec 16, 2026","carrierSaid":"The name does not match."}'
  [M11]='{"since":"Dec 2, 2026 at 9:00 AM, Chicago time","cause":"Too many complaints."}'
  [M12]='{"stage":"requested","changedBy":"Morgan Hale, owner","newOwner":"jo***@example.com","time":"Dec 2, 2026 at 10:00 AM, Chicago time","until":"Dec 4, 2026 at 10:00 AM, Chicago time"}'
  [M13]='{"ticket":"ZV T 1","time":"Dec 2, 2026 at 10:00 AM, Chicago time","until":"Dec 2, 2026 at 12:00 PM, Chicago time","areas":"Call transcripts","cause":"You asked us to check a booking."}'
  [M14]='{"person":"Jordan Lee","time":"Dec 2, 2026 at 10:15 AM, Chicago time","until":"Dec 2, 2026 at 10:45 AM, Chicago time","ticket":"ZV T 1"}'
  [M22]='{"acceptBy":"Mar 1, 2027","autoApply":"Mar 1, 2027","change":"A clearer price answer."}'
  [M23]='{"time":"Dec 2, 2026 at 9:00 AM, Chicago time","change":"Emergencies are sent to 911 first."}'
)
good=0
for c in "${!WAIT[@]}"; do
  a=$(q "select public.zella_business_email('$BA', '$c', 'wait:1', \$j\$${WAIT[$c]}\$j\$::jsonb, public.zella_email_people('$BA', array['owner'])) is not null")
  b=$(q "select public.zella_business_email('$BA', '$c', 'wait:1', \$j\$${WAIT[$c]}\$j\$::jsonb, public.zella_email_people('$BA', array['owner'])) is not null")
  # the renderer must finish and print the email: an empty answer (node failed) is not a pass
  if t=$(set -o pipefail; render "$c" "$BA") && [ -n "$t" ] && [ "$a/$b" = "t/f" ] && ! grep -q '^ERROR' <<< "$t"; then good=$((good + 1)); else bad "$c waiting: $a/$b $(head -c 160 <<< "$t")"; fi
done
[ "$good" = "${#WAIT[@]}" ] && ok "the ${#WAIT[@]} waiting Must emails: their call point queues once per event and each renders strictly" || bad "waiting $good"
[ "$(q "select public.zella_business_email('$BA', 'A1', 'x', '{}', null)" 2>&1 | grep -c BAD_INPUT)" = 1 ] && ok "the call point takes Must and usage codes only" || bad "call point codes"
# M1 ("Account read only") was retired with the read only stage (D-112, #169 rebuild R10; CodeAnt P1 on #701): it has no
# template, so the call point refuses it and queues nothing (an intent nobody could render)
[ "$(q "select public.zella_business_email('$BA', 'M1', 'retired:1', '{}', public.zella_email_people('$BA', array['owner']))" 2>&1 | grep -c BAD_INPUT)" = 1 ] \
  && [ -z "$(q "select 1 from public.billing_email_intents where dedupe_key = 'email:M1:retired:1'")" ] \
  && ok "the retired M1 is refused BAD_INPUT and nothing is queued (D-112)" || bad "M1 queued"
# Backend review on #701 (P3): the queue's own checks take M2 to M27 only, as the header says, so an M1 (or an M code with
# no template) written straight to the table is refused too. Each insert is rolled back; the check that refused it is named
ins() {   # "taken" only when the row was really inserted (its RETURNING row came back); a refusal by one of the two
  # checks names that check; any other failure is printed as an error, never read as taken (review on #701)
  local out; out=$("${P[@]}" -c "begin" -c "insert into public.billing_email_intents (business_id, code, dedupe_key, data) values ('$BA', '$1', '$2', '{}'::jsonb) returning 'inserted:' || code" -c "rollback" 2>&1)
  if [[ "$out" =~ billing_email_intents_(code|dedupe_key)_check ]]; then echo "${BASH_REMATCH[1]}_check"
  elif [ "$out" = "inserted:$1" ]; then echo taken
  else echo "error:$(head -1 <<< "$out" | tr -s ' ' '_' | cut -c1-80)"; fi; }
CKS="$(ins M1 email:M1:x:1) $(ins M2 email:M1:x:1) $(ins M0 email:M0:x:1) $(ins M28 email:M28:x:1) $(ins M99 email:M99:x:1) $(ins M2 email:M2:x:1) $(ins M10 email:M10:x:1) $(ins M27 email:M27:x:1) $(ins D1 email:D1:x:1) $(ins U4 email:U4:x:1)"
[ "$CKS" = "code_check dedupe_key_check code_check code_check code_check taken taken taken taken taken" ] \
  && ok "the queue's checks refuse M1 and any M code outside M2 to M27, in the code and in the key; M2, M10, M27, D1 and U4 are taken" || bad "queue checks: $CKS"
[ "$(q "select public.zella_business_email('$BA', 'M6', 'nobody', '{}', '[]')" | grep -c .)" = 0 ] && [ -z "$(q "select 1 from public.billing_email_intents where dedupe_key = 'email:M6:nobody'")" ] \
  && ok "no one to write to: nothing is queued" || bad "empty people"

# ---- never another business's people (TEN-7), the claim, and nothing leaves while email_live is off (NN-3)
[ "$(q "select count(*) from public.billing_email_intents i, jsonb_array_elements(i.people) p where i.business_id = '$BA' and p ->> 'user_id' in ('${U}06', '${U}11')")" = 0 ] \
  && ok "no email about business A names a person of business B" || bad "cross people"
# one claim, kept, so every check below looks at the batch that was really handed out
q "create table public.zz_claimed as select * from public.zella_billing_email_claim(100)" > /dev/null
[ "$(q "select count(*) from public.zz_claimed")" -gt 0 ] && ok "the claim hands out the queued intents" || bad "claim empty"
C=$(q "select string_agg(c.code || ':' || (r ->> 'email') || ':' || (r ->> 'role'), ',' order by c.code) from public.zz_claimed c, jsonb_array_elements(c.recipients) r where c.code = 'M27'")
[ "$C" = "M27:invitee@example.com:invited" ] && ok "the claim writes to the invited address of this business only, never another business's invitation" || bad "claim M27 $C"
[ "$(q "select count(*) from public.zz_claimed c, jsonb_array_elements(c.recipients) r where c.business_id = '$BA' and r ->> 'email' in ('person6@locations.test', 'person11@locations.test')")" = 0 ] \
  && ok "the claim resolves people from each intent's own business" || bad "claim cross"
[ "$(q "select string_agg(code || ':' || coalesce(mandatory::text, 'catalogue'), ',' order by code) from public.zz_claimed where code in ('U1', 'U2', 'U3', 'U4') and business_id = '$BA'")" = "U1:catalogue,U2:catalogue,U3:catalogue,U4:catalogue" ] \
  && ok "usage notices are not forced: the catalogue decides (U1 and U3 follow the owner's settings, U2 and U4 always go)" || bad "usage mandatory $(q "select string_agg(code || ':' || coalesce(mandatory::text, '-'), ',') from public.zz_claimed where code like 'U%'")"
q "drop table public.zz_claimed" > /dev/null
[ "$(q "select count(*) from public.billing_email_intents where status = 'pending'")" = 0 ] && ok "every intent was handed to the worker" || bad "pending left"
T=$(render M2 "$BA")
srv "select public.zella_queue_platform_email('$BA', 'M2', 'email:M2:test:${U}01', 'person1@locations.test', 'Your AI receptionist is taking messages only', '<p>x</p>', \$t\$$T\$t\$, true, '${U}01', '{}')" > /dev/null
srv "select public.zella_queue_platform_email('$BA', 'M2', 'email:M2:test:${U}01', 'person1@locations.test', 'Your AI receptionist is taking messages only', '<p>x</p>', \$t\$$T\$t\$, true, '${U}01', '{}')" > /dev/null
[ "$(q "select count(*) from public.platform_emails where dedupe_key = 'email:M2:test:${U}01'")" = 1 ] && ok "the outbox keeps one copy per event and person" || bad "outbox once"
q "update public.platform_settings set value = 'false' where key = 'email_live'" > /dev/null
[ "$(srv "select count(*) from public.zella_claim_platform_emails(20)")/$(q "select status from public.platform_emails where dedupe_key = 'email:M2:test:${U}01'")" = "0/dry_run" ] \
  && ok "with email_live off nothing is handed to the provider; the email is kept as a dry run (NN-3)" || bad "email_live"
TV=$(q "select data from public.billing_email_intents where code = 'M24' and data ->> 'setting' = 'Voice' and business_id = '$BA'" | node "$REPO/tests/email_system/render.mjs" M24)
srv "select public.zella_queue_platform_email('$BA', 'M24', 'email:M24:voice:test:${U}01', 'person1@locations.test', 'Your AI receptionist''s voice changed', '<p>x</p>', \$t\$$TV\$t\$, true, '${U}01', '{}')" > /dev/null
[ "$(srv "select count(*) from public.zella_claim_platform_emails(20)")/$(q "select status from public.platform_emails where dedupe_key = 'email:M24:voice:test:${U}01'")" = "0/dry_run" ] \
  && ok "M24 voice: held as a dry run while email_live is off" || bad "M24 voice email_live"
[ -n "$(as "${U}01" "select public.zella_business_email('$BA', 'M2', 'x', '{}', null)" | grep -i 'permission denied')" ] && ok "signed in users can't call the email call point (server only)" || bad "grant"

# ---- dates: never UTC; the location clock in American style, an unknown zone gives no date
[ "$(q "select count(*) from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname = 'public' and (p.proname like 'zella_billing_email%' or p.proname like 'zella_email%' or p.proname like 'zella_location_email%' or p.proname = 'zella_billing_usage_email_trg') and p.prosrc ~* 'time zone ''utc'''")" = 0 ] \
  && ok "no email function writes a date in UTC any more (zella_stripe_emails.sql's are replaced, DB-10)" || bad "UTC left"
[ "$(q "select public.zella_location_when('2027-01-15 15:00Z', 'America/Indiana/Indianapolis')")" = "Jan 15, 2027 at 10:00 AM, Indianapolis time" ] && ok "a location's moment: American order, the zone by its own name" || bad "when $(q "select public.zella_location_when('2027-01-15 15:00Z', 'America/Indiana/Indianapolis')")"
[ -z "$(q "select public.zella_location_when(now(), 'Nowhere/Unknown')")" ] && ok "an unknown zone gives no date (the email is held), never New York time" || bad "unknown zone"

# ---- rollback is refused once Must emails are queued; it works on a clean copy (apply_cycle above)
[ "$(rollback_try $M)" = ROLLBACK_BLOCKED ] && ok "rollback refuses once Must or usage emails are in the queue (roll forward)" || bad "rollback not blocked: $(rollback_err $M)"
q "$PL_DEF" > /dev/null
[ "$(q "select coalesce((select value::text from public.platform_settings where key = 'payments_live'), 'unset')")" != true ] && [ "$(q "select public.zella_payments_live()")" = f ] \
  && ok "the test never switches payments_live on (the lookup was stubbed and is put back)" || bad "payments_live"
loc_done
