#!/usr/bin/env bash
# What the Integrations tab asks for itself (sql/zella_integrations_page.sql, D-387) on an ISOLATED copy of production now (tests/lib/pending_cycle.sh), never production
# (QA-1). Made up people, businesses, leads, syncs, reviews and connections only (SEC-4: fixture.sql). BEFORE=1 runs the same checks without the file: they must fail (QA-3).
# Checks: who may ask each of the four (every role, somebody who left, another business, a Zella Voice admin, signed out, without the second step), the overview's figures
# counted by hand with the 30 days cut on each business's own clock, a business with nothing, no name, number, address or provider error in any answer, the CRM name's limits,
# clearing and export, a request's limits and its one ticket, a business whose payment failed, what the admin sees; twice, exact rollback, drift.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"; DB=${DB:-zint_page_$$}
. "$REPO/tests/lib/pending_cycle.sh"; pcy_start zella_integrations_page; pcy_cycle
Z=6e100000-0000-4000-8000-0000000000; U=6e100000-0000-4000-8000-0000000001; A=${Z}a1; B=${Z}b1; C=${Z}c1; P=${Z}a5; NOBODY=${Z}ff
# A Example Salon (Los Angeles): 01 owner, 02 Admin, 03 manager, 04 staff, 05 viewer, 06 an Admin who left. B Example Clinic (Kolkata): 09 owner. C Example Studio (nothing
# at all): 08 owner. P Example Diner (payment failed): 11 owner. 07 a Zella Voice admin who sees businesses and not Support, 10 one who sees neither, 12 one who sees both. 02 and 09 have a second step set up
o=$("${PD[@]}" -v Z="$Z" -v U="$U" -f "$HERE/fixture.sql" 2>&1) || { echo "FAIL fixtures: $(grep -m1 ERROR <<< "$o")"; exit 1; }
said() { local o; o=$(cat); if [[ "$o" == *ERROR* ]]; then sed -nE 's/.*ERROR: +([A-Z_]+|permission denied).*/\1/p' <<< "$o" | head -1; else echo "$o"; fi; }
ask() { asq "$U$1" "select $2" | said; }                                       # signed in, the second step done
ask1() { q "begin; $(as "$U$1" aal1) select $2; commit" | sed '1d' | said; }   # signed in, without it
may() { local o; o=$("${3:-ask}" "$1" "public.$2"); [[ "$o" == [\{\[]* ]] && echo yes || echo "${o:-nothing}"; }   # yes, or why not
all() { local n; for n in 01 02 03 04 05 06 07 08 09 10; do may "$n" "$1"; done | xargs; }
out() { q "begin; $1 select public.$2; commit" | said; }                       # not signed in
ANON="set local role anon;"; NOSUB="select set_config('request.jwt.claims', '{\"role\":\"authenticated\"}', true); set local role authenticated;"; SRV="set local role service_role;"
TA=$(q "select (now() at time zone 'America/Los_Angeles')::date"); TB=$(q "select (now() at time zone 'Asia/Kolkata')::date")
la() { q "select to_char('$TA'::date - ($1), 'MM-DD')"; }; ko() { q "select to_char('$TB'::date - ($1), 'MM-DD')"; }   # a day on each business's own clock
tickets() { q "select count(*) from public.support_tickets where business_id = '$1'"; }
crm() { q "select coalesce(setup_data ->> 'other_crm', 'none') from public.businesses where id = '$1'"; }
ONLY2="yes yes NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED"
# nothing of a person in an answer: no customer's, reviewer's or member's name, no number, no address, none of a provider's own words
PEOPLE='Mia|Sampleton|Noah|Fakename|Priya|Madeup|Reviewer|Member[0-9]|Testperson|555555|@|salon\.test|clinic\.test|invalid_grant|Token|Unauthorized|Loved|highlights|ab12|cd34'

echo "-- who may ask"
is "the overview: the owner and an Admin; no manager, staff, viewer, nobody who left, no Zella Voice admin, no other business" "$(all "zella_integrations_overview('$A')")" "$ONLY2"
is "person for person who lists the website forms (the same row of section 27)" "$(all "zella_integrations_overview('$A')")" "$(all "zella_website_forms('$A')")"
is "saving the CRM: the same two" "$(all "zella_other_crm_save('$A', 'Vagaro')")" "$ONLY2"
is "a refused save changed nothing" "$(crm "$A") $(crm "$B") $(crm "$C")" "Vagaro HubSpot none"
is "a request: the same two" "$(all "zella_integration_request('$A', 'Please connect Zapier')")" "$ONLY2"
is "one ticket each for the two who may, none for anyone refused, none in another business" "$(tickets "$A") $(tickets "$B") $(tickets "$C")" "2 0 0"
is "what the admin sees: a Zella Voice admin who sees businesses; nobody of a business, and no admin without that permission" "$(all "zella_admin_integration_asks()")" "NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED yes NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED"
is "another business's owner is told what anyone is told about a business that isn't there" "$(for f in "zella_integrations_overview" "zella_other_crm_save" "zella_integration_request"; do x=", 'Vagaro'"; [ $f = zella_integrations_overview ] && x=""; echo "$(ask 09 "public.$f('$A'$x)")=$(ask 09 "public.$f('$NOBODY'$x)")"; done | xargs)" "NOT_ALLOWED=NOT_ALLOWED NOT_ALLOWED=NOT_ALLOWED NOT_ALLOWED=NOT_ALLOWED"
is "not signed in: refused, and server code has no use for them" "$(for f in "zella_integrations_overview('$A')" "zella_other_crm_save('$A', 'Vagaro')" "zella_integration_request('$A', 'Please connect Zapier')" "zella_admin_integration_asks()"; do out "$ANON" "$f"; out "$NOSUB" "$f"; out "$SRV" "$f"; done | xargs)" \
  "permission denied NOT_ALLOWED permission denied permission denied NOT_ALLOWED permission denied permission denied NOT_ALLOWED permission denied permission denied NOT_ALLOWED permission denied"
is "without the second step, somebody who has one is refused; somebody who has none is not" "$(may 02 "zella_integrations_overview('$A')" ask1) $(may 02 "zella_other_crm_save('$A', 'Vagaro')" ask1) $(may 02 "zella_integration_request('$A', 'Please connect Zapier')" ask1) $(may 01 "zella_integrations_overview('$A')" ask1) $(may 01 "zella_other_crm_save('$A', 'Vagaro')" ask1)" "MFA_REQUIRED MFA_REQUIRED MFA_REQUIRED yes yes"
is "a Zella Voice admin always needs it" "$(may 07 "zella_admin_integration_asks()" ask1) $(may 07 "zella_admin_integration_asks()")" "MFA_REQUIRED yes"
is "none of the refused calls made a ticket" "$(tickets "$A")" 2
is "the two that write are the only ones that can; the two that read only read" "$(q "select string_agg(proname || ':' || provolatile::text, ' ' order by proname) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('zella_integrations_overview', 'zella_other_crm_save', 'zella_integration_request', 'zella_admin_integration_asks')")" "zella_admin_integration_asks:s zella_integration_request:v zella_integrations_overview:s zella_other_crm_save:v"

echo "-- the overview: leads in 30 days"
ov() { ask "$1" "(select $3 from public.zella_integrations_overview('$2') r)"; }
LEADS="concat_ws(' ', r #>> '{leads_30d,total}', (select string_agg(concat_ws(':', s ->> 'source', s ->> 'count'), ' ' order by n) from jsonb_array_elements(r #> '{leads_30d,by_source}') with ordinality t(s, n)))"
is "A: 11, by the service they came through, most first: accepted ones only, the first ten minutes of the 30 days counted, ten minutes before them not, a referral not" "$(ov 01 "$A" "$LEADS")" "11 website_form:4 google_ads:3 facebook_instagram:2 website_chat:2"
is "B, on its own clock: the lead 20 minutes into its 30 days (still the day before in UTC) is counted, the one 20 minutes before them is not; none of A's" "$(ov 09 "$B" "$LEADS")" "1 facebook_instagram:1"
is "the total is the sum of the sources" "$(ov 01 "$A" "(r #>> '{leads_30d,total}')::bigint = (select sum((s ->> 'count')::bigint) from jsonb_array_elements(r #> '{leads_30d,by_source}') s)")" t

echo "-- the overview: last sync and activity"
SYNC="concat_ws(' ', to_char((r #>> '{last_sync,at}')::timestamptz at time zone 'ZONE', 'MM-DD HH24:MI'), r #>> '{last_sync,service}')"
ACT="(select string_agg(concat_ws(' ', to_char((x ->> 'at')::timestamptz at time zone 'ZONE', 'MM-DD HH24:MI'), x ->> 'kind', x ->> 'service', coalesce(x ->> 'count', '-'), coalesce(x ->> 'detail', '-')), ' | ' order by n) from jsonb_array_elements(r -> 'activity') with ordinality t(x, n))"
is "A's last sync: its calendar's own latest time; not the disconnected calendar's later one, not a messaging record's, not an unknown service's" "$(ov 01 "$A" "${SYNC/ZONE/America/Los_Angeles}")" "$(la 1) 18:30 google_calendar"
is "A's newest ten, newest first: a day's syncs are one line with the appointments copied for the first time (a change, a removal and a failure are not), a day's leads from a service are one line, a review's stars only when it is one" \
  "$(ov 01 "$A" "${ACT//ZONE/America/Los_Angeles}")" \
  "$(la 1) 18:30 calendar_synced google_calendar 2 - | $(la 1) 09:00 lead website_form 1 - | $(la 2) 19:00 review google_business_profile 1 5 stars | $(la 2) 08:00 lead google_ads 1 - | $(la 3) 12:00 lead website_chat 2 - | $(la 4) 10:30 lead facebook_instagram 2 - | $(la 5) 15:00 lead website_form 2 - | $(la 6) 10:00 connected facebook_instagram - - | $(la 7) 10:00 review google_business_profile 2 - | $(la 8) 11:00 calendar_synced google_calendar 1 -"
is "each line has exactly at, kind, service, count and detail; the answer exactly the four parts" "$(ov 02 "$A" "concat_ws(' | ', (select string_agg(k, ' ' order by k) from jsonb_object_keys(r) k), (select string_agg(distinct (select string_agg(k, ' ' order by k) from jsonb_object_keys(x) k), ';') from jsonb_array_elements(r -> 'activity') x), jsonb_array_length(r -> 'activity'))")" "activity last_sync leads_30d other_crm | at count detail kind service | 10"
is "B: the calendar whose sign in ended, at the moment its owners were told after it was last connected, with none of the provider's words; a review of one star; connections ended and made; the lead is the eleventh, so it is left out" \
  "$(ov 09 "$B" "${ACT//ZONE/Asia/Kolkata}")" \
  "$(ko 2) 08:00 calendar_error outlook_calendar - - | $(ko 3) 10:00 review google_business_profile 1 1 star | $(ko 4) 12:00 calendar_synced outlook_calendar 0 - | $(ko 12) 10:00 disconnected google_business_profile - - | $(ko 13) 10:00 disconnected shopify - - | $(ko 14) 10:00 disconnected google_ads - - | $(ko 15) 10:00 disconnected facebook_instagram - - | $(ko 18) 10:00 disconnected outlook_mail - - | $(ko 19) 10:00 connected outlook_mail - - | $(ko 20) 10:00 connected own_domain - -"
is "B's last sync is its own calendar's" "$(ov 09 "$B" "${SYNC/ZONE/Asia/Kolkata}")" "$(ko 4) 12:00 outlook_calendar"
is "a business with nothing: zeros, empty lists, no last sync, no CRM" "$(ask 08 "public.zella_integrations_overview('$C')")" '{"activity": [], "last_sync": null, "leads_30d": {"total": 0, "by_source": []}, "other_crm": null}'
is "no customer's, reviewer's or member's name, no number, no address and none of a provider's own words in A's or B's whole answer" "$(ask 01 "public.zella_integrations_overview('$A')::text ~ '$PEOPLE'") $(ask 09 "public.zella_integrations_overview('$B')::text ~ '$PEOPLE'")" "f f"
is "every service and kind is one the page has words for" "$(ov 01 "$A" "(select bool_and(x ->> 'service' in ('google_calendar', 'outlook_calendar', 'gmail', 'outlook_mail', 'own_domain', 'google_ads', 'website_form', 'website_chat', 'facebook_instagram', 'google_business_profile', 'shopify') and x ->> 'kind' in ('calendar_synced', 'calendar_error', 'lead', 'review', 'connected', 'disconnected')) from jsonb_array_elements(r -> 'activity') x)")" t
# the older lines, once the newer ones are gone: what the audit record and the rows' own times say was connected and disconnected
q "set session_replication_role = replica; delete from public.lead_submissions where business_id = '$A'; delete from public.reviews where business_id = '$A'; delete from public.calendar_sync_queue where business_id = '$A'" > /dev/null
is "A without leads, reviews and copies: the calendar's own sync time with nothing added, then each connection made or ended in the 30 days; a key replaced, messaging, a switch off and what is older are not lines" \
  "$(ov 01 "$A" "${ACT//ZONE/America/Los_Angeles}")" \
  "$(la 1) 18:30 calendar_synced google_calendar 0 - | $(la 6) 10:00 connected facebook_instagram - - | $(la 11) 10:00 connected google_ads - - | $(la 12) 10:00 connected google_business_profile - - | $(la 14) 10:00 connected shopify - - | $(la 15) 10:00 connected gmail - - | $(la 16) 10:00 disconnected own_domain - - | $(la 18) 10:00 connected website_form - - | $(la 20) 09:00 connected google_calendar - - | $(la 20) 08:55 disconnected outlook_calendar - -"
is "and no leads are zeros, not nothing" "$(ov 01 "$A" "$LEADS")|$(ov 01 "$A" "r #>> '{leads_30d,by_source}'")" "0|[]"

echo "-- the CRM a business uses"
save() { ask "$1" "public.zella_other_crm_save('$2', $3)"; }
audits() { q "select count(*) from public.audit_logs where business_id = '$1' and action = 'other_crm_changed'"; }
is "saved once by the owner in the first checks, and saying it again wrote nothing: one audit record, with the name before and after" "$(audits "$A") $(q "select old_data::text || ' ' || new_data::text || ' ' || (user_id = '${U}01')::text from public.audit_logs where business_id = '$A' and action = 'other_crm_changed'")" '1 {"other_crm": null} {"other_crm": "Vagaro"} true'
is "the overview says it, and the business's other answers are still there" "$(ov 01 "$A" "r ->> 'other_crm'") $(q "select setup_data ->> 'review_link' from public.businesses where id = '$A'")" "Vagaro https://reviews.example.test/salon"
is "spaces around it are taken off, and the answer is what was saved" "$(save 02 "$A" "E'  \\n Acme CRM \\t '") $(crm "$A")" '{"other_crm": "Acme CRM"} Acme CRM'
is "60 characters are a name; 61 are refused, and a tab, a new line or another control character inside it" "$(save 01 "$A" "repeat('x', 60)" | wc -c) $(save 01 "$A" "repeat('x', 61)") $(save 01 "$A" "E'Acme\\tCRM'") $(save 01 "$A" "E'Acme\\nCRM'") $(save 01 "$A" "E'Acme\\u0007CRM'") $(save 01 "$A" "E'Acme\\u0085CRM'") $(crm "$A" | wc -c)" "78 BAD_INPUT BAD_INPUT BAD_INPUT BAD_INPUT BAD_INPUT 61"
is "nothing clears it, and so does a blank" "$(save 01 "$A" "null") $(crm "$A") $(save 01 "$A" "'Jobber'") $(save 02 "$A" "'   '") $(crm "$A") $(ov 01 "$A" "coalesce(r ->> 'other_crm', 'null')")" '{"other_crm": null} none {"other_crm": "Jobber"} {"other_crm": null} none null'
is "each change is in the audit record, each refusal is not" "$(audits "$A")" 6
save 01 "$A" "'Vagaro'" > /dev/null
# it lives in the business's own row, so the export that hands a business its data has it and a purge takes it with the row: the real export function, on a job of A's
q "set session_replication_role = replica; insert into public.business_export_jobs (id, business_id, business_name, status, requested_by, request_reason, claim_token) values ('${Z}ee', '$A', 'Example Salon', 'running', '${U}01', 'Test export', '${Z}ef')" > /dev/null
is "the business's export has it" "$(q "select public.zella_export_rows('${Z}ee', '${Z}ef', 'businesses', null, 10) #>> '{rows,0,setup_data,other_crm}'")" "Vagaro"

echo "-- a request for an integration"
req() { ask "$1" "public.zella_integration_request('$2', $3)"; }
is "nothing, 501 characters and a control character are refused; no ticket" "$(req 08 "$C" "null") $(req 08 "$C" "'   '") $(req 08 "$C" "repeat('x', 501)") $(req 08 "$C" "E'Zap\\u0007ier'") $(tickets "$C")" "BAD_INPUT BAD_INPUT BAD_INPUT BAD_INPUT 0"
is "500 characters are sent as they are" "$(may 08 "zella_integration_request('$C', repeat('y', 500))") $(q "select count(*) || ' ' || max(length(description)) from public.support_tickets where business_id = '$C'")" "yes 1 500"
one=$(req 01 "$A" "E'  Zapier, for our\\nbooking forms  '"); two=$(req 01 "$A" "E'Zapier, for our\\nbooking forms'")
is "the answer is the ticket, and the same words from the same person a moment later are the same ticket" "$([[ "$one" == '{"ticket_id": "'*'"}' ]] && echo ticket) $([ "$one" = "$two" ] && echo same) $(tickets "$A")" "ticket same 3"
is "it is a support ticket like any other from Settings, marked as an integration request, with the words as written" \
  "$(q "select concat_ws(' | ', subject, replace(description, E'\\n', '/'), status, priority, category, metadata ->> 'kind', metadata ->> 'source', metadata ->> 'tag', (created_by = '${U}01')::text) from public.support_tickets where id = '$(sed -E 's/.*: "(.*)"}/\1/' <<< "$one")'")" \
  "Integration request: Zapier, for our booking forms | Zapier, for our/booking forms | open | normal | other | feature | business_settings | integration_request | true"
is "with the audit record a request from Settings always has" "$(q "select count(*) from public.audit_logs where business_id = '$A' and action = 'business.request_feature' and entity_type = 'support_ticket'")" 3
is "three requests so far, and like any feature request none raised an alert or sent anything: they wait in Support" "$(q "select (select count(*) from public.support_tickets where business_id = '$A' and metadata ->> 'tag' = 'integration_request') || ' ' || (select count(*) from public.platform_alerts where business_id = '$A') || ' ' || (select count(*) from public.staff_notifications where business_id = '$A' and created_at > now() - interval '1 hour')")" "3 0 0"
is "the same words from somebody else, or other words, are another ticket" "$(may 02 "zella_integration_request('$A', E'Zapier, for our\\nbooking forms')") $(may 01 "zella_integration_request('$A', 'Mailchimp')") $(tickets "$A")" "yes yes 5"
# staff may send a feature request (as before); writing the mark into its details doesn't make it an integration request
is "staff can't mark a request of their own" "$(ask 04 "public.zella_business_request('$A', 'feature', 'Integration request: mine', 'Staff wrote this', '{\"tag\": \"integration_request\"}') is not null") $(q "select count(*) from public.support_tickets where business_id = '$A' and metadata ->> 'tag' = 'integration_request'") $(tickets "$A")" "t 5 6"

echo "-- a business whose plan payment failed"
q "update public.platform_settings set value = 'true'::jsonb where key = 'payment_stop_live'" > /dev/null
is "the CRM can't be changed, as the review link can't; nothing was saved" "$(save 11 "$P" "'Toast'") $(ask 11 "public.zella_set_review_link('$P', 'https://reviews.example.test/diner')") $(crm "$P")" "PAYMENT_REQUIRED PAYMENT_REQUIRED Square"
is "a request is still sent (support stays open), and the page still reads" "$(may 11 "zella_integration_request('$P', 'Toast, our till')") $(tickets "$P") $(may 11 "zella_integrations_overview('$P')")" "yes 1 yes"
is "another business is not held by it" "$(save 01 "$A" "'Vagaro CRM'") $(save 01 "$A" "'Vagaro'")" '{"other_crm": "Vagaro CRM"} {"other_crm": "Vagaro"}'
q "update public.platform_settings set value = 'false'::jsonb where key = 'payment_stop_live'" > /dev/null
is "with the stop not in force it saves" "$(save 11 "$P" "'Toast'") $(crm "$P")" '{"other_crm": "Toast"} Toast'

echo "-- what the Zella Voice team sees"
adm() { ask 12 "(select $1 from public.zella_admin_integration_asks() r)"; }    # an admin who sees businesses and Support
adm7() { ask 07 "(select $1 from public.zella_admin_integration_asks() r)"; }   # one who sees businesses only
CRMS="(select string_agg(concat_ws(':', c ->> 'name', c ->> 'businesses'), ' | ' order by n) from jsonb_array_elements(r -> 'other_crms') with ordinality t(c, n))"
REQS="(select string_agg(concat_ws(':', x ->> 'business_name', left(replace(x ->> 'text', E'\\n', '/'), 30), x ->> 'status'), ' | ' order by n) from jsonb_array_elements(r -> 'requests') with ordinality t(x, n))"
is "the CRMs named, most businesses first: one name in other capitals or with spaces around it is one, shown as most wrote it; a cancelled business and a blank are not counted" "$(adm "$CRMS")" "HubSpot:3 | SQUARE:2 | Jobber:1 | Toast:1 | Vagaro:1"
is "the requests, newest first, each with its business, its words, when and where it stands; never staff's own" "$(adm "$REQS")" \
  "Example Diner:Toast, our till:open | Example Salon:Mailchimp:open | Example Salon:Zapier, for our/booking forms:open | Example Salon:Zapier, for our/booking forms:open | Example Studio:yyyyyyyyyyyyyyyyyyyyyyyyyyyyyy:open | Example Salon:Please connect Zapier:open | Example Salon:Please connect Zapier:open"
is "each is the ticket itself, of that business" "$(q "select bool_and(exists (select 1 from public.support_tickets t where t.id = (x ->> 'ticket_id')::uuid and t.business_id = (x ->> 'business_id')::uuid and t.created_at = (x ->> 'created_at')::timestamptz)) from jsonb_array_elements(\$j\$$(adm "r -> 'requests'")\$j\$::jsonb) x")" t
is "each request has exactly these six parts, a CRM its name and its number" "$(adm "concat_ws(' | ', (select string_agg(distinct (select string_agg(k, ' ' order by k) from jsonb_object_keys(x) k), ';') from jsonb_array_elements(r -> 'requests') x), (select string_agg(distinct (select string_agg(k, ' ' order by k) from jsonb_object_keys(x) k), ';') from jsonb_array_elements(r -> 'other_crms') x))")" "business_id business_name created_at status text ticket_id | businesses name"
is "nobody's name, number or address in the whole answer" "$(ask 12 "public.zella_admin_integration_asks()::text ~ '$PEOPLE'")" f
# the notes are support tickets, and Support shows a ticket's words only with support.manage (CodeAnt on #1021): an admin who only sees businesses
# gets the same CRM counts, is told the requests are hidden, and gets nothing of any request: no words, no business, no ticket
is "an admin who sees businesses and not Support: the CRM counts as anybody's, the requests marked hidden, and no request at all" \
  "$([ "$(adm7 "$CRMS")" = "$(adm "$CRMS")" ] && echo same) $(adm7 "concat_ws(' ', r ->> 'requests_hidden', r ? 'requests', (select string_agg(k, ',' order by k) from jsonb_object_keys(r) k))")" "same true f other_crms,requests_hidden"
is "nothing of a request is in that answer: none of its words, its business's name or id, or its ticket" \
  "$(ask 07 "(select bool_or(position(x.s in public.zella_admin_integration_asks()::text) > 0) from (select unnest(array[t.id::text, t.business_id::text, left(t.description, 12)]) s from public.support_tickets t where t.metadata ->> 'tag' = 'integration_request' union all select unnest(array['Example Diner', 'Toast, our till', 'Mailchimp', 'Zapier'])) x)")" f
is "an admin with Support is told nothing is hidden" "$(adm "concat_ws(' ', r ->> 'requests_hidden', r ? 'requests')")" "false t"
q "update public.support_tickets set status = 'resolved', resolved_at = now() where business_id = '$A' and description = 'Mailchimp'; update public.support_tickets set status = 'in_progress' where business_id = '$P'" > /dev/null
is "one that was answered is gone from the list; one being worked on stays" "$(adm "$REQS" | cut -d'|' -f1-2 | xargs)" "Example Diner:Toast, our till:in_progress | Example Salon:Zapier, for our/booking forms:open"
q "set session_replication_role = replica; insert into public.support_tickets (business_id, subject, description, category, metadata, created_at) select '$B', 'Integration request: old ' || i, 'Old request ' || i, 'other', '{\"kind\": \"feature\", \"source\": \"business_settings\", \"tag\": \"integration_request\"}', now() - i * interval '1 day' from generate_series(1, 25) i" > /dev/null
is "at most 20, the newest" "$(adm "concat_ws(' ', jsonb_array_length(r -> 'requests'), r #>> '{requests,0,text}', r #>> '{requests,19,text}')")" "20 Toast, our till Old request 14"

echo "-- two notes from the audit of #1021 (25 Dec 2026)"
# characters nobody sees: the same name with and without them is one CRM, for the business and in the team's count
is "a zero width space, a direction mark and a byte order mark in a name are taken out: it is saved and counted as the name everybody else wrote" \
  "$(save 08 "$C" "E'\\ufeffHub\\u200bSpot\\u202e'") $(crm "$C") $(adm "$CRMS" | cut -d'|' -f1 | xargs)" '{"other_crm": "HubSpot"} HubSpot HubSpot:4'
is "a name of nothing but such characters is no name" "$(save 08 "$C" "E'\\u200b\\u2060 '") $(crm "$C")" '{"other_crm": null} none'
# at most 10 new requests from one business in 24 hours; C has sent one so far
for i in 2 3 4 5 6 7 8 9; do req 08 "$C" "'Request number $i'" > /dev/null; done
is "the tenth request in 24 hours is sent; the eleventh is refused in words the page has, and no ticket is made" \
  "$(may 08 "zella_integration_request('$C', 'Request number 10')") $(req 08 "$C" "'Request number 11'") $(tickets "$C")" "yes TOO_MANY_REQUESTS 10"
is "at the limit, the same words again are still the same ticket, another business still sends, and any other request from Settings is as before" \
  "$([ "$(req 08 "$C" "'Request number 10'")" = "$(req 08 "$C" "'Request number 10'")" ] && [[ "$(req 08 "$C" "'Request number 10'")" == '{"ticket_id"'* ]] && echo same) $(may 01 "zella_integration_request('$A', 'One more for A')") $(ask 08 "public.zella_business_request('$C', 'feature', 'Something else', 'Not an integration', '{}'::jsonb) is not null") $(tickets "$C")" "same yes t 11"
q "update public.support_tickets set created_at = now() - interval '24 hours 1 minute' where business_id = '$C' and description = 'Request number 2'" > /dev/null
is "a day later there is room again: one request older than 24 hours no longer counts" "$(may 08 "zella_integration_request('$C', 'Request number 11')") $(req 08 "$C" "'Request number 12'")" "yes TOO_MANY_REQUESTS"
grep -q 'TOO_MANY_REQUESTS: "' "$REPO/web/src/settings/crm/settingsApi.js" && ok "the page has a sentence for the limit" || bad "the page has no sentence for TOO_MANY_REQUESTS"

pcy_drift "do \$\$ begin execute replace(pg_get_functiondef('public.zella_admin_integration_asks()'::regprocedure), 'limit 20', 'limit 21'); end \$\$"
pcy_end
