#!/bin/bash
# Emails queued before email was switched on are never sent (sql/zella_email_switch_on_cutoff.sql, owner decision
# 4 Dec 2026, option A "Don't send old ones"): the moment email_live is turned on is recorded; at claim time a row
# created before that moment finishes as dry_run with a plain reason and is never handed out as sending; a row created
# after it is sent as before. Turning email_live on again moves the moment; on while already on does not. Apply, again,
# exact rollback, again, apply.
# Isolated server only (QA-1); fake businesses and people (SEC-4). Nothing is sent: the claim only hands rows to a
# worker, and no worker runs here (NN-3).
#   tests/email_system/switch_on.sh
set -u
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zemail_live}
. "$(dirname "$0")/../locations/lib.sh"
loc_build ${ZT_DB:-zemail_switch_on}
loc_people
B=$(mkbiz 'Test Acme Salons' 'America/Chicago'); member "$B" "${U}01" owner > /dev/null
M=zella_email_switch_on_cutoff
setlive() { q "insert into public.platform_settings (key, value, updated_at) values ('email_live', '$1'::jsonb, now())
               on conflict (key) do update set value = excluded.value, updated_at = excluded.updated_at" > /dev/null; }
queue() { # key, age: an email for the owner, created that long ago
  q "select public.zella_queue_platform_email('$B', 'M2', 'email:M2:$1:${U}01', 'person1@locations.test', 'A notice', '<p>x</p>', 'x', true, '${U}01', '{}')" > /dev/null
  q "update public.platform_emails set created_at = now() - interval '$2', next_attempt_at = now() - interval '$2' where dedupe_key = 'email:M2:$1:${U}01'" > /dev/null
}
st() { q "select status || '|' || coalesce(last_error, '-') from public.platform_emails where dedupe_key = 'email:M2:$1:${U}01'"; }
claimed() { q "select coalesce(string_agg(dedupe_key, ',' order by dedupe_key), 'none') from public.zella_claim_platform_emails(50)"; }
since() { q "select coalesce((select value #>> '{}' from public.platform_settings where key = 'email_live_on_at'), 'unset')"; }
OLDCLAIM=$(q "select md5(pg_get_functiondef('public.zella_claim_platform_emails(integer)'::regprocedure))")

setlive false
apply_cycle $M
[ "$(q "select count(*) from public.zella_function_archive where migration = '$M'")" = 1 ] && ok "the claim it replaces is archived first" || bad "archive"

# ---- an email queued 3 days before switch-on, whose claim never ran while email was off
queue old '3 days'
[ "$(st old)" = "queued|-" ] || bad "fixture: the old email is not waiting"
[ "$(since)" = unset ] && ok "no switch-on moment until email_live is turned on" || bad "since before: $(since)"
setlive true
S1=$(since)
[ "$(q "select ('$S1'::timestamptz between now() - interval '1 minute' and now())::text")" = true ] && ok "turning email_live on records the moment (email_live_on_at)" || bad "since $S1"
C=$(claimed)
[ "$C" = none ] && [ "$(st old)" = "dry_run|Queued before email was switched on" ] \
  && ok "the email queued 3 days before switch-on is never handed out: it ends dry_run, \"Queued before email was switched on\"" || bad "old email: $C $(st old)"
[ "$(claimed)/$(st old)" = "none/dry_run|Queued before email was switched on" ] && ok "and stays that way (final, never sent later)" || bad "old again"

# ---- an email created after switch-on is sent as before
queue new '0 seconds'
[ "$(claimed)/$(q "select status from public.platform_emails where dedupe_key = 'email:M2:new:${U}01'")" = "email:M2:new:${U}01/sending" ] \
  && ok "an email created after switch-on is handed out for sending" || bad "new email: $(st new)"

# ---- on while already on keeps the moment; off and on again moves it
setlive true
[ "$(since)" = "$S1" ] && ok "setting email_live on while it is already on keeps the first moment" || bad "moved while on: $(since)"
setlive false
queue whileoff '1 hour'
q "update public.platform_emails set next_attempt_at = now() + interval '1 hour' where dedupe_key = 'email:M2:whileoff:${U}01'" > /dev/null   # not due while off
claimed > /dev/null
[ "$(st whileoff)" = "queued|-" ] || bad "fixture: the email queued while off was finished early"
q "update public.platform_emails set next_attempt_at = now() - interval '1 minute' where dedupe_key = 'email:M2:whileoff:${U}01'" > /dev/null
sleep 1; setlive true
[ "$(q "select ('$(since)'::timestamptz > '$S1'::timestamptz)::text")" = true ] && ok "switched off and on again: the new moment is recorded" || bad "since not moved"
[ "$(claimed)/$(st whileoff)" = "none/dry_run|Queued before email was switched on" ] \
  && ok "an email queued while it was off (its try not yet due then) is not sent at the next switch-on" || bad "while off: $(st whileoff)"

# ---- through the audited switch functions (the owner asks, the partner approves): the moment is recorded there too
setlive false
S2=$(since)
srv "select public.zella_platform_partner_set('${U}07', '${U}10', 'The owner names the partner')" > /dev/null
RID=$(srv "select public.zella_live_switch_request_on('${U}07', 'email_live', null, 'Email provider set up')")
D=$(srv "select public.zella_live_switch_decide('${U}10', '$RID', true, 'ON', 'Partner agrees')")
[ "$(q "select value #>> '{}' from public.platform_settings where key = 'email_live'")" = true ] && [ "$(q "select ('$(since)'::timestamptz > '$S2'::timestamptz)::text")" = true ] \
  && ok "switched on through the audited request and approval: the moment is recorded in that same change" || bad "audited switch: $RID / $D / $(since)"
# ---- who may write the moment; the original claim comes back exactly
[ -n "$(as "${U}01" "update public.platform_settings set value = to_jsonb(now()) where key = 'email_live_on_at'" | grep -i 'permission denied')" ] \
  && ok "signed in people can't change the switch-on moment" || bad "moment writable"
[ -n "$(as "${U}01" "select * from public.zella_claim_platform_emails(1)" | grep -i 'permission denied')" ] && ok "signed in people can't claim emails" || bad "claim grant"
rollback $M && [ "$(q "select md5(pg_get_functiondef('public.zella_claim_platform_emails(integer)'::regprocedure))")" = "$OLDCLAIM" ] \
  && [ "$(q "select count(*) from pg_trigger where tgname = 'zella_email_live_on_at'")" = 0 ] && ok "rollback puts the claim back exactly and removes the trigger" || bad "rollback: $(rollback_err $M)"
[ "$(st old)" = "dry_run|Queued before email was switched on" ] && ok "emails already finished stay finished after the rollback" || bad "rollback changed rows"
apply $M && ok "applies again after the rollback" || bad "reapply: $(apply_err $M)"
setlive false
loc_done
