#!/bin/bash
# Location and number emails (sql/zella_location_emails.sql): each change queues exactly one email intent in the same
# transaction, a replay queues none, recipients are this business's owners (and the acting admin; P15 only the person
# affected), dates are on the location's or business's own clock, nothing leaves while email_live is off, and another
# business's owners never get it (TEN-7). Rendering is tested in platform-emails/logic_test.ts. Isolated server only.
set -u
. "$(dirname "$0")/../locations/lib.sh"
loc_build ${ZT_DB:-zloc_emails}
M=zella_location_emails
loc_people
BA=$(mkbiz 'Test Acme Salons' 'America/New_York'); BB=$(mkbiz 'Test Other Salon' 'America/Denver')
industry "$BA" beauty-salon; plan "$BA" apex 3 > /dev/null
member "$BA" "${U}01" owner > /dev/null; member "$BA" "${U}02" admin > /dev/null; MSA=$(member "$BA" "${U}04" staff); member "$BB" "${U}06" owner > /dev/null
apply_until $M
cron() { q "select count(*) from cron.job where jobname = 'zella_location_email_sweep'"; }
apply_cycle $M
[ "$(cron)" = 1 ] && ok "the 7 day reminder runs as a database scheduled job (ARC-5)" || bad "cron"
# one email intent queue for billing and location emails (sql/zella_email_intents_one_queue.sql, ARC-7): every check
# below reads that one queue and its one claim
apply zella_email_intents_one_queue && ok "the one intent queue applies over the location emails" || { bad "one queue: $(apply_err zella_email_intents_one_queue)"; loc_done; exit 1; }
# the one queue's own claim already lets P15 reach the person affected whatever their role (written as a manager, now staff)
q "select public.zella_location_email('$BA', 'P15', 'member:one-queue-claim', '{}', jsonb_build_array(jsonb_build_object('user_id', '${U}04', 'role', 'manager')))" > /dev/null
R=$(srv "select string_agg(r ->> 'user_id', ',') from public.zella_billing_email_claim(100) c, jsonb_array_elements(c.recipients) r where c.dedupe_key = 'email:P15:member:one-queue-claim'")
[ "$R" = "${U}04" ] && ok "the one queue's claim: P15 reaches the person affected though they now have a lower role" || bad "one queue P15 claim: $R"
q "delete from public.billing_email_intents where dedupe_key = 'email:P15:member:one-queue-claim'" > /dev/null   # kept out of the P15 counts below
# the email system on top (sql/zella_email_must.sql): American dates, AA27; zella_location_when names the zone's own city
for f in zella_location_number_billing zella_billing_email_fixes zella_email_must; do apply $f || { bad "needs $f: $(apply_err $f)"; loc_done; exit 1; }; done
pilot_on "$BA"
n() { q "select count(*) from public.billing_email_intents where code = '$1'${2:+ and business_id = '$2'}"; }
people() { q "select string_agg(p ->> 'user_id', ',' order by p ->> 'user_id') from public.billing_email_intents i, jsonb_array_elements(i.people) p where i.code = '$1'${2:+ and i.dedupe_key like '%$2%'}"; }
fact() { q "select data ->> '$2' from public.billing_email_intents where code = '$1'${3:+ and dedupe_key like '%$3%'} order by created_at desc limit 1"; }

# ---- P1, with who gets it
LUP=$(as "${U}01" "select public.zella_location_add('$BA', 'Uptown', 'America/Chicago', '{\"line1\":\"5 Oak Ave\",\"city\":\"Chicago\",\"state\":\"IL\"}') ->> 'location_id'")
[ "$(n P1)/$(people P1)/$(fact P1 locationAddress)" = "1/${U}01/5 Oak Ave, Chicago, IL" ] && ok "P1: adding Uptown queues one email to the owner, with its address" || bad "P1 $(n P1) $(people P1) $(fact P1 locationAddress)"
LLK=$(as "${U}02" "select public.zella_location_add('$BA', 'Lakeside') ->> 'location_id'")
[ "$(n P1)/$(people P1 "$LLK")" = "2/${U}01,${U}02" ] && ok "an admin's own change also goes to that admin, besides the owner" || bad "P1 admin $(people P1 "$LLK")"
[ "$(as "${U}01" "select public.zella_location_add('$BA', 'Uptown')")" = LOCATION_NAME_TAKEN ] && [ "$(n P1)" = 2 ] && ok "a repeated add is refused and queues nothing" || bad "replay add"
[ "$(q "select public.zella_location_email('$BA', 'P1', '$LUP', '{}') is null")/$(n P1)" = "t/2" ] && ok "the same event again queues nothing (one key per event)" || bad "replay key"
# ---- P2, P3
RID=$(as "${U}01" "select public.zella_location_add('$BA', 'Harbor', null, null, null, 'Opening in March') ->> 'request_id'")
[ "$(n P2)/$(fact P2 price)" = '1/$39.00 a month' ] && ok "P2: asking for a paid extra queues one email with its price" || bad "P2 $(n P2) $(fact P2 price)"
as "${U}10" "select public.zella_location_request_decide('$RID', false, 'Not now')" aal2 > /dev/null
[ "$(n P3)" = 1 ] && ok "P3: a declined request queues one email" || bad "P3"
# ---- P4 live, P5 paused (location clock), P6 resumed, P10 main
q "insert into public.business_phone_numbers (business_id, e164, status, location_id) values ('$BA', '+15555550142', 'active', '$LUP')" > /dev/null
q "update public.locations set status = 'active', went_live_at = now() where id in ('$LUP', '$LLK')" > /dev/null
[ "$(n P4)/$(fact P4 phone "$LUP")" = "2/(555) 555 0142" ] && ok "P4: each location going live queues one email with its number" || bad "P4 $(n P4) $(fact P4 phone "$LUP")"
[ -n "$(fact P4 hours "$LUP")" ] && [ -n "$(fact P4 firstCall "$LUP")" ] && ok "with its hours and the first call it can take" || bad "P4 facts"
as "${U}01" "select public.zella_location_pause('$LUP', timestamptz '2027-01-15 15:00Z', 'Repairs')" > /dev/null
[ "$(n P5)/$(fact P5 resumeDate)" = "1/Jan 15, 2027 at 9:00 AM, Chicago time" ] && ok "P5: the resume date is written on Uptown's own clock (9:00 AM Chicago, not 15:00 UTC)" || bad "P5 $(fact P5 resumeDate)"
as "${U}01" "select public.zella_location_resume('$LUP')" > /dev/null
[ "$(n P6)" = 1 ] && grep -q 'Chicago time' <<< "$(fact P6 time)" && ok "P6: resuming queues one email, its time in Chicago time" || bad "P6"
# two pause and resume cycles inside the same second are two events each (the key keeps the microseconds)
for ms in 100 200; do
  q "update public.locations set status = 'paused', paused_at = date_trunc('second', now()) + interval '$ms milliseconds', pause_reason = 'Quick check' where id = '$LUP'" > /dev/null
  q "update public.locations set status = 'active', paused_at = null, pause_reason = null where id = '$LUP'" > /dev/null
done
[ "$(n P5)/$(n P6)" = "3/3" ] && ok "two pauses and resumes in the same second each queue their own P5 and P6" || bad "same second pauses: $(n P5)/$(n P6)"
# and two cycles inside one transaction (one now() for both): each transition is still its own event
q "begin;
   update public.locations set status = 'paused', paused_at = now(), pause_reason = 'Quick check' where id = '$LUP';
   update public.locations set status = 'active', paused_at = null, pause_reason = null where id = '$LUP';
   update public.locations set status = 'paused', paused_at = now(), pause_reason = 'Quick check' where id = '$LUP';
   update public.locations set status = 'active', paused_at = null, pause_reason = null where id = '$LUP';
   commit;" > /dev/null
[ "$(n P5)/$(n P6)" = "5/5" ] && ok "two pause and resume cycles in one transaction queue two P5 and two P6" || bad "one transaction pauses: $(n P5)/$(n P6)"
as "${U}01" "select public.zella_location_make_main('$LUP')" > /dev/null
[ "$(n P10)/$(fact P10 newMain)/$(fact P10 oldMain)" = "1/Uptown/Test Acme Salons" ] && ok "P10: the main location change names the new and the old main" || bad "P10 $(fact P10 newMain)/$(fact P10 oldMain)"
as "${U}01" "select public.zella_location_make_main('$LUP')" > /dev/null
[ "$(n P10)" = 1 ] && ok "making it main again changes nothing and queues nothing" || bad "P10 replay"
as "${U}01" "select public.zella_location_make_main((select id from public.locations where business_id = '$BA' and name = 'Test Acme Salons'))" > /dev/null
# ---- P7 close, P8 reminder, P9 outcome
q "insert into public.business_phone_numbers (business_id, e164, status, location_id) values ('$BA', '+15555550143', 'active', '$LLK')" > /dev/null
as "${U}01" "select public.zella_location_close('$LLK', 'Lakeside', 'Lease ended')" > /dev/null
HU=$(q "select public.zella_location_when(held_until, 'America/New_York') from public.location_number_holds where location_id = '$LLK'")
[ "$(n P7)/$(fact P7 phone)/$(fact P7 holdUntil)" = "1/(555) 555 0143/$HU" ] && ok "P7: closing queues one email with the held number and the date to choose, in the location's zone" || bad "P7 $(fact P7 phone) $(fact P7 holdUntil)"
[ "$(q "select public.zella_location_email_sweep()")/$(n P8)" = "0/0" ] && ok "P8: no reminder while the hold has more than 7 days left" || bad "P8 early"
q "update public.location_number_holds set held_until = now() + interval '6 days' where location_id = '$LLK'" > /dev/null
[ "$(q "select public.zella_location_email_sweep()")/$(q "select public.zella_location_email_sweep()")/$(n P8)" = "1/0/1" ] && ok "P8: 7 days before the hold ends, one reminder; the next run queues none" || bad "P8"
q "update public.location_number_holds set held_until = now() - interval '1 minute' where location_id = '$LLK'" > /dev/null
HID=$(q "select id from public.location_number_holds where location_id = '$LLK'")
as "${U}01" "select public.zella_location_number_decide('$HID', 'keep', null)" > /dev/null
[ "$(n P9)/$(fact P9 outcome)/$(fact P9 target)" = "1/kept/Test Acme Salons" ] && ok "P9: the owner's choice queues one email with the outcome" || bad "P9"
# ---- numbers: P11 ordered, S7 connected (reused), P12 forwarding verified, P13 moved, P14 released
q "insert into public.location_number_choices (business_id, location_id, mode, status, chosen_by) values ('$BA', '$LUP', 'new', 'waiting_for_order', '${U}01')" > /dev/null
q "update public.location_number_choices set status = 'ordered', e164 = '+15555550155' where location_id = '$LUP'" > /dev/null
q "insert into public.business_phone_numbers (business_id, e164, status) values ('$BA', '+15555550155', 'active')" > /dev/null
[ "$(n P11)/$(n S7)/$(fact S7 location)" = "1/1/Uptown" ] && ok "P11 and S7: the order and the connected number each queue one email (S7 is the existing one)" || bad "P11/S7 $(n P11)/$(n S7)"
q "update public.location_number_choices set mode = 'forward', status = 'forward_unverified', e164 = '+15555550160' where location_id = '$LUP';
   update public.location_number_choices set status = 'forward_verified', verified_at = now() where location_id = '$LUP'" > /dev/null
[ "$(n P12)" = 1 ] && grep -q 'Chicago time' <<< "$(fact P12 time)" && ok "P12: forwarding verified queues one email, on the location's clock" || bad "P12"
q "update public.business_phone_numbers set business_id = '$BB' where e164 = '+15555550142'" > /dev/null
[ "$(n P13 "$BA")/$(n P13 "$BB")" = "1/1" ] && [ "$(q "select data ->> 'direction' from public.billing_email_intents where code = 'P13' and business_id = '$BB'")" = in ] \
  && ok "P13: a number moved between businesses queues one email for each side, each about its own side" || bad "P13"
[ "$(q "select count(*) from public.billing_email_intents i, jsonb_array_elements(i.people) p where i.code = 'P13' and i.business_id = '$BB' and p ->> 'user_id' <> '${U}06'")" = 0 ] \
  && grep -q 'Denver time' <<< "$(q "select data ->> 'time' from public.billing_email_intents where code = 'P13' and business_id = '$BB'")" \
  && ok "the receiving business's email goes to its own owner only, in Denver time" || bad "P13 people"
# moving it back and forth inside one transaction: each move is its own event for each side
q "begin; update public.business_phone_numbers set business_id = '$BA' where e164 = '+15555550142';
   update public.business_phone_numbers set business_id = '$BB' where e164 = '+15555550142';
   update public.business_phone_numbers set business_id = '$BA' where e164 = '+15555550142'; commit;" > /dev/null
[ "$(q "select count(*) filter (where data ->> 'direction' = 'in') || '/' || count(*) filter (where data ->> 'direction' = 'out') from public.billing_email_intents where code = 'P13' and business_id = '$BA'")" = "2/2" ] \
  && ok "three moves in one transaction: Acme hears both moves in and both moves out (no key collides)" || bad "P13 one transaction: $(q "select count(*) from public.billing_email_intents where code = 'P13' and business_id = '$BA'")"
OID=$(q "insert into public.number_orders (kind, e164, business_id, idempotency_key, requested_by, request_reason) values ('release', '+15555550155', '$BA', gen_random_uuid(), '${U}09', 'Release it') returning id" | head -1)
q "update public.number_orders set status = 'completed' where id = '$OID'" > /dev/null
[ "$(n P14)" = 1 ] && ok "P14: a completed release queues one email" || bad "P14"
# ---- P15: only the person affected
as "${U}02" "select public.zella_member_locations_set('$MSA', array['$LUP']::uuid[])" > /dev/null
[ "$(n P15)/$(people P15)/$(fact P15 locations)" = "1/${U}04/Uptown" ] && ok "P15: a person's locations changing queues one email, to that person only" || bad "P15 $(n P15) $(people P15)"
# review 6182355085: a replacement (the old links removed, the new ones added in one save) is told with the final list
LMN=$(q "select id from public.locations where business_id = '$BA' and is_main")
as "${U}02" "select public.zella_member_locations_set('$MSA', array['$LMN']::uuid[])" > /dev/null
[ "$(n P15)/$(fact P15 locations "member:$MSA")" = "2/$(q "select name from public.locations where id = '$LMN'")" ] \
  && ok "P15: moving a person from Uptown to the main location is one email that names the main location, not \"All locations\"" || bad "P15 replace: $(n P15) $(fact P15 locations "member:$MSA")"
as "${U}02" "select public.zella_member_locations_set('$MSA', array['$LUP']::uuid[])" > /dev/null
q "delete from public.billing_email_intents where code = 'P15' and dedupe_key not in (select dedupe_key from public.billing_email_intents where code = 'P15' order by created_at limit 1)" > /dev/null
S1=$(q "insert into public.staff_members (business_id, name, email) values ('$BA', 'Sam', 'sam@example.com') returning id" | head -1)
as "${U}01" "select public.zella_staff_locations_set('$S1', array['$LUP']::uuid[])" > /dev/null
[ "$(n P15)/$(q "select count(*) from public.billing_email_intents i, jsonb_array_elements(i.people) p where p ->> 'staff_id' = '$S1'")" = "2/1" ] && ok "and to a bookable staff member at their own address" || bad "P15 staff"

# ---- never another business's owners (TEN-7)
[ "$(q "select count(*) from public.billing_email_intents i, jsonb_array_elements(i.people) p where i.business_id = '$BA' and p ->> 'user_id' = '${U}06'")" = 0 ] \
  && ok "no email about Acme names another business's owner" || bad "cross people"
# ---- the worker's claim and the outbox: nothing leaves while email_live is off
R=$(srv "select count(*) from public.zella_billing_email_claim(100) c, jsonb_array_elements(c.recipients) r where (c.business_id = '$BA' and r ->> 'email' like 'person6@%')")
[ "$R" = 0 ] && ok "the worker's claim resolves addresses from each intent's own business only" || bad "claim cross $R"
[ "$(q "select count(*) from public.billing_email_intents where status = 'claimed'")" = "$(q "select count(*) from public.billing_email_intents")" ] && ok "every intent was handed to the worker once" || bad "claimed"
# a person demoted before the worker claims the intent no longer gets it: an owner, or the acting admin who is still an admin
q "select public.zella_location_email('$BA', 'P1', 'demote-test', '{}', jsonb_build_array(jsonb_build_object('user_id', '${U}01', 'role', 'owner'), jsonb_build_object('user_id', '${U}02', 'role', 'admin')))" > /dev/null
q "update public.business_members set role = 'staff' where business_id = '$BA' and user_id = '${U}02'" > /dev/null
R=$(srv "select string_agg(r ->> 'user_id', ',') from public.zella_billing_email_claim(100) c, jsonb_array_elements(c.recipients) r where c.dedupe_key = 'email:P1:demote-test'")
q "update public.business_members set role = 'admin' where business_id = '$BA' and user_id = '${U}02'" > /dev/null
# the role change emails the two role changes above queued (sql/zella_email_must.sql, M codes) are not part of this check;
# they would block that file's rollback below, so they are removed (isolated database only)
q "delete from public.billing_email_intents where business_id = '$BA' and code ~ '^M'" > /dev/null
[ "$R" = "${U}01" ] && ok "an admin demoted to staff before the claim no longer receives the email; the owner still does" || bad "demoted recipient: $R"
# P15 is about the person themself: it reaches the affected active member whatever their role, even one moved to a
# lower role since the intent was written (the one shared claim, as sql/zella_email_must.sql makes it)
q "select public.zella_location_email('$BA', 'P15', 'member:claim-test', '{}', jsonb_build_array(jsonb_build_object('user_id', '${U}04', 'role', 'manager')))" > /dev/null
R=$(srv "select string_agg(r ->> 'user_id', ',') from public.zella_billing_email_claim(100) c, jsonb_array_elements(c.recipients) r where c.dedupe_key = 'email:P15:member:claim-test'")
[ "$R" = "${U}04" ] && ok "P15 reaches the staff member whose locations changed, though written when they were a manager (no role rule for the person affected)" || bad "P15 claim: $R"
srv "select public.zella_queue_platform_email('$BA', 'P5', 'email:P5:test:${U}01', 'person1@locations.test', 'Uptown is paused', '<p>x</p>', 'x', true, '${U}01', '{}')" > /dev/null
srv "select public.zella_queue_platform_email('$BA', 'P5', 'email:P5:test:${U}01', 'person1@locations.test', 'Uptown is paused', '<p>x</p>', 'x', true, '${U}01', '{}')" > /dev/null
[ "$(q "select count(*) from public.platform_emails where dedupe_key = 'email:P5:test:${U}01'")" = 1 ] && ok "the outbox keeps one copy per event and person" || bad "outbox once"
q "update public.platform_settings set value = 'false' where key = 'email_live'" > /dev/null
[ "$(srv "select count(*) from public.zella_claim_platform_emails(20)")/$(q "select status from public.platform_emails where dedupe_key = 'email:P5:test:${U}01'")" = "0/dry_run" ] \
  && ok "with email_live off nothing is handed to the provider; the email is kept as a dry run (NN-3)" || bad "email_live"
[ -n "$(as "${U}01" "select * from public.zella_billing_email_claim(1)" | grep -i 'permission denied')" ] && ok "signed in users can't claim intents (server only)" || bad "claim grant"
[ "$(q "select count(*) from pg_class where relname = 'billing_email_intents' and relrowsecurity")" = 1 ] && ok "row security on, no client grants" || bad "rls"
# ---- under the one queue, re-queueing a held location email works on billing_email_intents (location codes only)
HQ=$(q "select public.zella_location_email('$BA', 'P15', 'member:requeue-one-queue', '{}', jsonb_build_array(jsonb_build_object('user_id', '${U}04', 'role', 'staff')))" | head -1)
q "update public.billing_email_intents set status = 'held', error = 'No email address for that person' where id = '$HQ'" > /dev/null
R=$(srv "select public.zella_location_email_requeue('${U}07', '$HQ', 'Address fixed') ->> 'result'")
[ "$R/$(q "select status || '|' || coalesce(error, '-') from public.billing_email_intents where id = '$HQ'")" = "requeued/pending|-" ] \
  && ok "under the one queue, a held location email is re-queued in billing_email_intents" || bad "one queue requeue: $R"
BH=$(q "select id from public.billing_email_intents where code !~ '^(P[0-9]{1,2}|S7)$' limit 1")
[ -z "$BH" ] || { q "update public.billing_email_intents set status = 'held' where id = '$BH'" > /dev/null
  [ "$(srv "select public.zella_location_email_requeue('${U}07', '$BH', 'Not a location email')")" = NOT_FOUND ] && ok "a billing intent is never re-queued through the location function" || bad "billing requeue"
  q "update public.billing_email_intents set status = 'queued' where id = '$BH'" > /dev/null; }
q "update public.billing_email_intents set status = 'queued' where id = '$HQ'" > /dev/null
# the email system comes off first, in reverse order, so the checks below see the one queue as before
for f in zella_email_must zella_billing_email_fixes zella_location_number_billing; do rollback $f || bad "rollback $f: $(rollback_err $f)"; done
[ "$(rollback_try $M)" = ROLLBACK_ORDER ] && ok "the location emails can't be rolled back under the one queue" || bad "rollback order: $(rollback_err $M)"
N=$(q "select count(*) from public.billing_email_intents where people is not null")
rollback zella_email_intents_one_queue && [ "$(q "select count(*) from public.location_email_intents")" = "$N" ] && [ "$N" -gt 0 ] \
  && ok "rolling back the one queue moves the $N location intents back to their own queue" || bad "one queue rollback: $(rollback_err zella_email_intents_one_queue)"
[ "$(rollback_try $M)" = ROLLBACK_BLOCKED ] && ok "rollback refuses while intents wait for the worker" || bad "rollback not blocked"
# ---- P8 with more holds than one sweep takes: the next sweep reaches the rest (nothing starves behind the limit of 500)
q "begin; alter table public.business_phone_numbers disable trigger user; alter table public.location_number_holds disable trigger user;
   with n as (insert into public.business_phone_numbers (business_id, e164, status, location_id)
              select '$BA', '+1555600' || lpad(g::text, 4, '0'), 'active', '$LLK' from generate_series(1, 501) g returning id)
   insert into public.location_number_holds (business_id, location_id, number_id, held_until) select '$BA', '$LLK', id, now() + interval '5 days' from n;
   alter table public.business_phone_numbers enable trigger user; alter table public.location_number_holds enable trigger user; commit" > /dev/null
[ "$(q "select public.zella_location_email_sweep()")/$(q "select public.zella_location_email_sweep()")/$(q "select public.zella_location_email_sweep()")" = "500/1/0" ] \
  && ok "P8: 501 holds due: 500 reminders, then the last one, then none" || bad "P8 starvation"
# ---- a moved number names only the receiving business's location, even if its old location_id were left on the row
# (review of #188, security). The fill trigger and the composite key stop that today, so both are bypassed here, on the
# test database only, to reach the email trigger with a stale location_id.
LHID=$(q "insert into public.locations (business_id, name) values ('$BA', 'Hidden Branch') returning id" | head -1)
q "insert into public.business_phone_numbers (business_id, e164, status, location_id) values ('$BA', '+15555550177', 'active', '$LHID')" > /dev/null
q "begin; set local session_replication_role = replica; alter table public.business_phone_numbers enable always trigger zella_location_email;
   update public.business_phone_numbers set business_id = '$BB' where e164 = '+15555550177';
   alter table public.business_phone_numbers enable trigger zella_location_email; commit" > /dev/null
q "update public.business_phone_numbers set location_id = null where e164 = '+15555550177'" > /dev/null
[ "$(q "select string_agg(data ->> 'location', ',') from public.location_email_intents where code = 'P13' and business_id = '$BB' and data ->> 'direction' = 'in' and data ->> 'phone' like '%0177'")" = "Test Other Salon" ] \
  && [ "$(q "select count(*) from public.location_email_intents where business_id = '$BB' and data::text like '%Hidden Branch%'")" = 0 ] \
  && ok "P13 in: a stale location_id from the other business is never named; the receiving business's main is" || bad "P13 stale location: $(q "select data from public.location_email_intents where code = 'P13' and business_id = '$BB' and data ->> 'phone' like '%0177'")"
# ---- owner decision (4 Dec 2026): a held intent goes back to the worker only through the server's re-queue, by an
# admin who fixed its data, with a reason; audited; asking again changes nothing; one already in the outbox is never sent again
q "update public.location_email_intents set status = 'queued'" > /dev/null
HI=$(q "select public.zella_location_email('$BA', 'P15', 'member:requeue-test', '{}', jsonb_build_array(jsonb_build_object('user_id', '${U}04', 'role', 'staff')))" | head -1)
srv "select count(*) from public.zella_location_email_claim(100)" > /dev/null
srv "select public.zella_location_email_done('$HI', 'held', 'No email address for that person')" > /dev/null
[ "$(q "select status from public.location_email_intents where id = '$HI'")" = held ] || bad "fixture: the intent is not held"
[ "$(srv "select public.zella_location_email_requeue('${U}10', '$HI', 'Address fixed')")" = NOT_ALLOWED ] && ok "an admin without businesses.manage can't re-queue a held email" || bad "requeue no permission"
[ "$(as "${U}01" "select public.zella_location_email_requeue('${U}01', '$HI', 'Address fixed')" | grep -c 'permission denied')" = 1 ] && ok "nobody signed in calls the re-queue directly (server only)" || bad "requeue client"
[ "$(srv "select public.zella_location_email_requeue('${U}07', '$HI', 'x')")" = REASON_REQUIRED ] && ok "re-queueing needs a reason" || bad "requeue reason"
R=$(srv "select public.zella_location_email_requeue('${U}07', '$HI', 'Address fixed') ->> 'result'")
[ "$R/$(q "select status || '|' || coalesce(error, '-') from public.location_email_intents where id = '$HI'")/$(q "select count(*) from public.audit_logs where action = 'location.email_requeued' and entity_id = '$HI'")" = "requeued/pending|-/1" ] \
  && ok "the owner re-queues the held email: back to waiting for the worker, which checks it all again; audited" || bad "requeue: $R"
[ "$(srv "select public.zella_location_email_requeue('${U}07', '$HI', 'Address fixed') ->> 'result'")/$(q "select count(*) from public.audit_logs where action = 'location.email_requeued' and entity_id = '$HI'")" = "already_waiting/1" ] \
  && ok "asking again changes nothing (already waiting)" || bad "requeue twice"
srv "select count(*) from public.zella_location_email_claim(100)" > /dev/null
srv "select public.zella_location_email_done('$HI', 'queued', null)" > /dev/null
[ "$(srv "select public.zella_location_email_requeue('${U}07', '$HI', 'Send it again') ->> 'result'")/$(q "select status from public.location_email_intents where id = '$HI'")" = "already_sent/queued" ] \
  && ok "an email already in the outbox is never re-queued (already sent)" || bad "requeue sent"
# ---- held intents are kept: the rollback refuses while one is held
q "update public.location_email_intents set status = 'queued'; update public.location_email_intents set status = 'held' where id = (select id from public.location_email_intents order by created_at limit 1)" > /dev/null
[ "$(rollback_try $M)" = ROLLBACK_BLOCKED ] && ok "rollback refuses while an intent is held (its facts exist only there)" || bad "held not blocked"
q "update public.location_email_intents set status = 'queued'" > /dev/null
rollback $M && [ "$(q "select to_regclass('public.location_email_intents') is null")" = t ] && ok "once every intent is in the outbox, the rollback works" || bad "rollback after queued: $(rollback_err $M)"
loc_done
