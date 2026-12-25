#!/usr/bin/env bash
# sql/zella_ticket_subjects.sql (audit of 25 Dec 2026): what a support ticket says reaches only a Zella Voice admin with support.manage. On an ISOLATED copy of production now and the pending files before it (tests/lib/pending_cycle.sh), never production (QA-1). Made up people, businesses,
# tickets and alerts only (SEC-4: fixture.sql). BEFORE=1 runs the same checks without the file: they must fail (QA-3).
# Checks: a new urgent, cancellation or plan change request's alert holds the business and the ticket's reference, never the subject; an alert from before the file is
# untouched in the table and hidden on reading; one admin with one set of permissions at a time (businesses.view only, support.manage only, audit.view only, both views,
# all three, none) reads the alerts and the count of what is left out, and every answer is searched for the seeded words; the alert email, and the count of digests
# frozen with a ticket's words (the select of the deploy steps); who may call what; the database functions that read the audit record or support tickets for an admin;
# a callback's reason stays one of nine fixed words; twice, exact rollback, drift.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"; DB=${DB:-zticketsubj_$$}
. "$REPO/tests/lib/pending_cycle.sh"; pcy_start zella_ticket_subjects; pcy_cycle
Z=7c500000-0000-4000-8000-0000000000; A=${Z}a1; B=${Z}b1; ADMIN=${Z}21
o=$("${PD[@]}" -v Z="$Z" -f "$HERE/fixture.sql" 2>&1) || { echo "FAIL fixtures: $(grep -m1 ERROR <<< "$o")"; exit 1; }
WORDS='QUOKKA7|WOMBAT3|NUMBAT9|BILBY5|DINGO2'   # what the tickets say
said() { local o c; o=$(cat); if [[ "$o" == *ERROR* ]]; then c=$(sed -nE 's/.*ERROR: +([A-Z_]+|permission denied).*/\1/p' <<< "$o"); echo "${c%%$'\n'*}"; else echo "$o"; fi; }   # the answer, or the refusal's code
ask() { asq "$Z$1" "select $2" | said; }                                      # signed in, the second step done
words() { grep -oE "$WORDS" <<< "$1" | sort -u | xargs; }                     # which of the seeded words an answer holds
# the one test admin's role gets exactly these permissions (made up for this check; none when empty)
perms() { q "set session_replication_role = replica; delete from public.platform_role_permissions where role = 'support_admin';
  insert into public.platform_role_permissions (role, permission) select 'support_admin', p from unnest(string_to_array(nullif('$1', ''), ' ')) p" > /dev/null; }
alerts() { ask "${1:-21}" "coalesce(jsonb_agg(to_jsonb(a) order by a.first_seen_at), '[]'::jsonb) from public.platform_alerts a"; }   # as the bell reads them: the table itself
row() { q "select md5(string_agg(to_jsonb(a)::text, '|' order by a.id)) from public.platform_alerts a where a.id in ('${Z}f1', '${Z}f2')"; }
OLD=$(row)

echo "-- a new request's alert"
send() { ask 01 "public.zella_business_request('$A', '$1', '$2', '$3', '$4'::jsonb)"; }
T1=$(send issue 'Freezer broke QUOKKA7, call 555 010 4477' 'The whole story QUOKKA7' '{"urgent": true}'); T2=$(send cancellation 'Closing the shop WOMBAT3' 'WOMBAT3 in full' '{}')
T3=$(send plan_change 'Need more minutes NUMBAT9' 'NUMBAT9 in full' '{}'); T4=$(send issue 'A small thing QUOKKA7' 'Not urgent' '{}')
[[ "$T1$T2$T3$T4" =~ ^[0-9a-f-]{144}$ ]] && ok "the owner sent four requests" || bad "the requests: $T1 $T2 $T3 $T4"
ref() { echo "ZV $(tr -d - <<< "$1" | cut -c1-8 | tr a-f A-F)"; }
new() { q "select $2 from public.platform_alerts where dedupe_key = '$1'"; }
is "an urgent request: the business and the ticket's reference, nothing the ticket says" "$(new "$T1" detail)" "Maple Test Salon. Ticket $(ref "$T1"), in Support."
is "a request to cancel: the same" "$(new "$T2" detail)" "Maple Test Salon. Ticket $(ref "$T2"), in Support."
is "a plan change: the same" "$(new "$T3" detail)" "Maple Test Salon. Ticket $(ref "$T3"), in Support."
is "none of the three alerts holds a word of its ticket, in any column" "$(words "$(q "select to_jsonb(a) from public.platform_alerts a where a.dedupe_key in ('$T1', '$T2', '$T3')")")" ""
is "kind, title, severity, business and the ticket to open are as before" "$(q "select string_agg(kind || '/' || title || '/' || severity || '/' || (business_id = '$A') || '/' || (meta ->> 'ticket_id' = dedupe_key) || '/' || status || '/' || occurrences, ' | ' order by first_seen_at, kind) from public.platform_alerts where dedupe_key in ('$T1', '$T2', '$T3')")" \
  "support_urgent_ticket/Urgent support request/urgent/true/true/open/1 | support_cancellation_request/A business asked to cancel/urgent/true/true/open/1 | support_plan_change_request/A business asked for a plan change/info/true/true/open/1"
is "each says it holds no words" "$(q "select string_agg(distinct meta ->> 'words', ',') from public.platform_alerts where dedupe_key in ('$T1', '$T2', '$T3')")" "none"
is "a request that is not urgent raises no alert, as before" "$(q "select count(*) from public.platform_alerts where dedupe_key = '$T4'")" 0
is "the tickets keep their subjects, and the audit record its own (never rewritten)" "$(q "select (select count(*) from public.support_tickets where id in ('$T1', '$T2', '$T3') and subject ~ '$WORDS') || ' ' || (select count(*) from public.audit_logs where entity_id in ('$T1', '$T2', '$T3') and new_data ->> 'subject' ~ '$WORDS')")" "3 3"

echo "-- one set of permissions at a time: the alerts as the bell reads them, and how many are left out"
for set in "businesses.view" "audit.view" "businesses.view audit.view" ""; do
  perms "$set"; o=$(alerts); n="${set:-no permission}"
  is "$n: no word of a ticket in the alerts" "$(words "$o")" ""
  is "$n: every alert that holds none is there, the new ones too" "$(jq -r '[.[].kind] | sort | join(" ")' <<< "$o" 2>&1)" "provider_down queue_backlog support_cancellation_request support_plan_change_request support_urgent_ticket"
  is "$n: told that one open alert is left out" "$(ask 21 "public.zella_admin_alerts_left_out()")" 1
done
for set in "support.manage" "businesses.view audit.view support.manage"; do
  perms "$set"; o=$(alerts)
  is "$set: the alerts from before the file are there with what they say" "$(words "$o") $(jq 'length' <<< "$o" 2>&1)" "BILBY5 7"
  is "$set: nothing is left out" "$(ask 21 "public.zella_admin_alerts_left_out()")" 0
done
is "a Zella Voice owner and a super admin read them all" "$(words "$(alerts 22)") $(ask 22 "public.zella_admin_alerts_left_out()") $(words "$(alerts 23)") $(ask 23 "public.zella_admin_alerts_left_out()")" "BILBY5 0 BILBY5 0"
perms "businesses.view audit.view"
is "an alert from before the file is untouched in the table" "$(row)" "$OLD"
is "who may ask how many are left out: an admin; nobody of a business, nobody who is no longer an admin, nobody signed out, no server code" \
  "$(ask 01 "public.zella_admin_alerts_left_out()") $(ask 24 "public.zella_admin_alerts_left_out()") $(q "begin; set local role anon; select public.zella_admin_alerts_left_out(); commit" | said) $(q "begin; set local role service_role; select public.zella_admin_alerts_left_out(); commit" | said)" \
  "NOT_ALLOWED NOT_ALLOWED permission denied permission denied"
is "and only with the second step" "$(q "begin; $(as "$ADMIN" aal1) select public.zella_admin_alerts_left_out(); commit" | sed '1d' | said)" "MFA_REQUIRED"
is "which alerts may hold a ticket's words: the three kinds unless marked, and anything without a kind" \
  "$(q "select string_agg(public.zella_alert_ticket_words(k, m)::text, ' ' order by i) from (values (1, 'support_urgent_ticket', '{}'::jsonb), (2, 'support_cancellation_request', '{\"ticket_id\": \"x\"}'), (3, 'support_plan_change_request', null), (4, 'support_urgent_ticket', '{\"words\": \"none\"}'), (5, 'provider_down', '{}'), (6, null, '{\"words\": \"none\"}'), (7, 'support_urgent_ticket', '{\"words\": \"some\"}')) x(i, k, m)")" "true true true false false true true"

echo "-- the alert email"
q "set session_replication_role = replica; insert into public.platform_settings (key, value) values ('email_live', 'true'::jsonb), ('email_from_address', '\"alerts@example.test\"'::jsonb) on conflict (key) do update set value = excluded.value" > /dev/null
o=$(q "select public.zella_claim_admin_alert_email(25)")
is "the email gets no word of a ticket" "$(words "$o")" ""
is "the alert from before the file is in it without its detail; every other alert keeps its own" "$(jq -r '[.alerts[] | .kind + "=" + (.detail // "none")] | sort | join(" | ")' <<< "$o" 2>&1)" \
  "provider_down=Two checks in a row failed | queue_backlog=12 messages have waited more than 10 minutes | support_cancellation_request=Maple Test Salon. Ticket $(ref "$T2"), in Support. | support_plan_change_request=Maple Test Salon. Ticket $(ref "$T3"), in Support. | support_urgent_ticket=Maple Test Salon. Ticket $(ref "$T1"), in Support. | support_urgent_ticket=none"
is "and its detail is still in the table" "$(q "select detail from public.platform_alerts where id = '${Z}f1'")" "Maple Test Salon: Old words BILBY5 before the change"

echo "-- digests frozen before the file (the count the deploy steps run before email goes live)"
# the select is read from the deploy steps, so what the owner runs is what is tested here
STEPS="$REPO/docs/admin/deploy-steps/202612261400-ticket-subjects.md"; FROZEN=$(sed -n '/^```sql frozen-digests$/,/^```$/p' "$STEPS" | sed '1d;$d')
[ -n "$FROZEN" ] && ok "the deploy steps hold the select" || bad "no select between \`\`\`sql frozen-digests and \`\`\` in $STEPS"
is "no digest is frozen with a ticket's words on the copy" "$(q "$FROZEN")" 0
# three digests as zella_admin_alert_email_begin freezes them: one answered (its text is erased), one waiting that lists only other alerts, one waiting with the old alert's detail
q "insert into public.admin_alert_email_sends (id, alert_ids, request, status, finished_at) values
  ('${Z}71', array['${Z}f1']::uuid[], null, 'sent', now()),
  ('${Z}72', array['${Z}f3', '$(new "$T1" id)']::uuid[], jsonb_build_object('to', jsonb_build_array('person22@tickets.test'), 'subject', '[Zella Voice] 2 alerts', 'text', 'Here is what needs your attention on Zella Voice:' || chr(10) || '- URGENT: Telnyx is not responding' || chr(10) || '  Two checks in a row failed' || chr(10) || '- URGENT: Urgent support request (Maple Test Salon)' || chr(10) || '  Maple Test Salon. Ticket $(ref "$T1"), in Support.'), 'sending', null)" > /dev/null
is "a digest that was answered, and one waiting without a ticket's words, don't count" "$(q "$FROZEN")" 0
q "insert into public.admin_alert_email_sends (id, alert_ids, request, status) values ('${Z}73', array['${Z}f3', '${Z}f1']::uuid[], jsonb_build_object('to', jsonb_build_array('person22@tickets.test'), 'subject', '[Zella Voice] 2 alerts (2 urgent)',
  'text', 'Here is what needs your attention on Zella Voice:' || chr(10) || '- URGENT: Urgent support request (Maple Test Salon)' || chr(10) || '  Maple Test Salon: Old words BILBY5 before the change'), 'sending')" > /dev/null
is "one waiting with an old alert's detail in its text counts" "$(q "$FROZEN")" 1
q "delete from public.admin_alert_email_sends where id in ('${Z}71', '${Z}72', '${Z}73')" > /dev/null

echo "-- a callback's reason: one of nine fixed words, so no number can be in it"
# zella_admin_call_detail sends a callback's reason as stored, beside an outcome that goes through zella_hide_phone_numbers (D-292). That is right only while the
# database allows nothing but these words as a reason; sql/zella_ticket_subjects.sql leaves the function alone for that reason. If this check is ever loosened or
# dropped, these fail, and the reason has to go through zella_hide_phone_numbers in the same change
is "callbacks_reason_check allows exactly the nine words" "$(q "select string_agg(m[1], ' ' order by m[1]) from regexp_matches((select pg_get_constraintdef(c.oid) from pg_constraint c where c.conrelid = 'public.callbacks'::regclass and c.conname = 'callbacks_reason_check' and c.contype = 'c' and c.convalidated), '''([^'']*)''::text', 'g') m")" \
  "after_hours appointment_request booking_failed missed_call needs_human new_lead other requested transfer_failed"
o=$(q "insert into public.callbacks (business_id, call_id, reason, status) values ('$A', '${Z}c1', 'Call back on 555-010-4477 please', 'new')")
has "a reason with a phone number in it is refused" "$o" "callbacks_reason_check"
o=$(q "update public.callbacks set reason = '555-010-4477' where id = '${Z}d1'"); has "also when a callback is changed" "$o" "callbacks_reason_check"
is "and no callback holds one" "$(q "select count(*) from public.callbacks where reason !~ '^[a-z_]+\$'")" 0
perms "businesses.view"; o=$(ask 21 "public.zella_admin_call_detail('${Z}c1', false)")
is "a call's detail: the reason is its word, the outcome's number is hidden, no customer number in the answer" "$(jq -c '[.callbacks[] | [.reason, .outcome]]' <<< "$o" 2>&1) $(grep -oE '4477|0141' <<< "$o" | sort -u | xargs)" '[["missed_call","Left a message, call [number hidden] back"]] '
is "the file leaves zella_admin_call_detail as production has it" "$(q "select md5(pg_get_functiondef('public.zella_admin_call_detail(uuid,boolean)'::regprocedure))")" "46b664673910a9f7a5af58ec6bd34b79"

echo "-- what else reads the audit record or a ticket for an admin (every permission but support.manage)"
perms "businesses.view businesses.manage businesses.lifecycle plans.manage billing.view billing.manage ai.configure telephony.manage integrations.manage comms.manage security.view security.manage calls.content audit.view analytics.view reports.view legal.manage platform.configure platform.on_call"
is "the tables themselves give an admin no audit row, no ticket, no reply and no note" "$(for t in audit_logs support_tickets support_ticket_messages support_ticket_notes; do ask 21 "count(*) from public.$t"; done | xargs)" "permission denied 0 0 permission denied"
LOC=$(q "select id from public.locations where business_id = '$A' order by created_at limit 1")
sweep=""; real=0
for f in "zella_admin_billing_timeline('$A', 50, 0)" "zella_admin_call_usage('$A', null, null, 50, 0)" "zella_admin_happening_now(50)" "zella_admin_attention()" "zella_admin_businesses_page('{}'::jsonb)" \
  "zella_admin_scheduler_health()" "zella_admin_voice_alerts()" "zella_admin_messaging_alerts()" "zella_platform_health_summary()" "zella_admin_alert_rules()" ${LOC:+"zella_location_history('$LOC', 100, null, null)"} \
  "zella_admin_automation_detail('$T1')" "zella_admin_automation_detail('${Z}e1')" "zella_admin_support_chat_context('$T1')" "zella_support_access_list('$A')"; do
  o=$(asq "$ADMIN" "select public.$f"); sweep+="$o"$'\n'; [[ "$o" == [\{\[]* ]] && real=$((real + 1))
done
is "none of them answers with a word of a ticket" "$(words "$sweep")" ""
[ "$real" -ge 9 ] && ok "and $real of them answered for real, not with a refusal" || bad "only $real of the functions answered: $(head -c 600 <<< "$sweep")"

echo "-- grants, as before"
is "who may call the two replaced functions is as before" "$(q "select string_agg(has_function_privilege(r, f, 'execute')::text, ' ') from unnest(array['public.zella_support_ticket_alert_trg()', 'public.zella_claim_admin_alert_email(integer)']) f, unnest(array['anon', 'authenticated', 'service_role']) r")" \
  "false false false false false true"
is "the two new ones: no one signed out" "$(q "select string_agg(has_function_privilege(r, f, 'execute')::text, ' ') from unnest(array['public.zella_alert_ticket_words(text,jsonb)', 'public.zella_admin_alerts_left_out()']) f, unnest(array['anon', 'authenticated', 'service_role']) r")" "false true true false true false"
pcy_drift "create or replace function public.zella_support_ticket_alert_trg() returns trigger language plpgsql security definer set search_path = '' as \$\$ begin return new; end \$\$"
pcy_end
