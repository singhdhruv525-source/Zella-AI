#!/usr/bin/env bash
# sql/zella_admin_industry_reads.sql on an ISOLATED copy of production's database (tests/lib/build_live.sh) with
# production's 28 industries and sql/zella_industry_identity.sql + sql/zella_admin_attention.sql applied. Never
# production. Apply/rollback/drift; the industry summary's counts (live, needs you per role, calls today in each
# business's own day); the per business attention helper agrees with zella_admin_attention; Happening now shows only
# real events, newest first, limited; who may call them.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# run-unique names (the database and build_live.sh's template), claimed for the whole run (tests/lib/name_claim.sh,
# #740): concurrent runs never share or drop each other's database; only what this run made is dropped (CodeAnt on #750)
ZSFX="$$_$RANDOM"; DB=${ZT_DB:-zt_admin_industry_reads_$ZSFX}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zt_admin_industry_reads_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"; zclaim_init "$DB" "$ZPG_TEMPLATE"
# the state just before sql/zella_industry_identity.sql (applied 9 Dec 2026, sql/MANIFEST), which this suite applies itself
zclaim_build --until zella_industry_identity || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1"; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_admin_industry_reads.sql"; RB="$REPO/sql/rollback/zella_admin_industry_reads_rollback.sql"
q "truncate public.industries cascade" > /dev/null 2>&1
"$REPO/tests/fixtures/load_reference.sh" $DB > /dev/null || { echo "FAIL reference industries"; exit 1; }
for f in zella_admin_attention zella_industry_identity; do "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null || { echo "FAIL needs $f"; exit 1; }; done
fns() { q "select count(*) from pg_proc where proname in ('zella_admin_industry_summary','zella_admin_happening_now','zella_admin_attention_by_business')"; }

"${P[@]}" -f "$F" > /dev/null && [ "$(fns)" = 3 ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
"${P[@]}" -f "$F" > /dev/null && ok "applies again" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null && [ "$(fns)" = 0 ] && [ "$(q "select count(*) from pg_indexes where indexname in ('audit_logs_business_status_idx','audit_logs_person_created_idx')")" = 0 ] && ok "rollback removes them and both indexes" || bad "rollback"
"${P[@]}" -f "$RB" > /dev/null && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null && [ "$(fns)" = 3 ] && ok "applies again after the rollback" || bad "re-apply"

# people
q "insert into public.platform_role_permissions (role, permission) values ('billing_admin','businesses.view'),('billing_admin','billing.view') on conflict do nothing" > /dev/null
q "insert into auth.users (id, email, invited_at) values ('c3000000-0000-0000-0000-000000000001','o@reads.test',now()),('c3000000-0000-0000-0000-000000000002','b@reads.test',now()),('c3000000-0000-0000-0000-000000000004','m@reads.test',now())" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('c3000000-0000-0000-0000-000000000001','zella_owner'),('c3000000-0000-0000-0000-000000000002','billing_admin')" > /dev/null
as() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', 'c3000000-0000-0000-0000-00000000000$1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  set local role authenticated; $2; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }

# businesses: two dental (one live), one salon (live, Chicago), plumbing has none; a cancelled one doesn't count
DEN=$(q "select id from public.industries where slug='dental'"); SAL=$(q "select id from public.industries where slug='beauty-salon'")
A=$(q "insert into public.businesses (name, industry_id, onboarding_status, timezone) values ('Dent A', '$DEN', 'active', 'America/New_York') returning id" | head -1)
B=$(q "insert into public.businesses (name, industry_id, onboarding_status, timezone) values ('Dent B', '$DEN', 'owner_setup', null) returning id" | head -1)
C=$(q "insert into public.businesses (name, industry_id, onboarding_status, timezone) values ('Salon C', '$SAL', 'active', 'America/Chicago') returning id" | head -1)
q "insert into public.businesses (name, industry_id, onboarding_status, cancelled_at) values ('Gone D', '$SAL', 'active', now())" > /dev/null
# calls: Salon C, two answered since local midnight and one just before it; Dent B (no zone): one now. Missed and
# outbound calls today are not "answered today" (the greeting says answered), so Salon C stays at 2.
q "insert into public.calls (business_id, direction, status, created_at, answered_at, from_number, to_number) select v.*, '+15555550100', '+15555550101' from (values
   ('$C'::uuid,'inbound','completed', (date_trunc('day', now() at time zone 'America/Chicago') at time zone 'America/Chicago') + interval '1 minute', now()),
   ('$C','inbound','completed', now(), now()),
   ('$C','inbound','completed', (date_trunc('day', now() at time zone 'America/Chicago') at time zone 'America/Chicago') - interval '30 minutes', now()),
   ('$C','inbound','missed', now(), null),
   ('$C','outbound','completed', now(), now()),
   ('$B','inbound','completed', now(), now())) v" > /dev/null
# attention: a document to review on Dent A, a failed text on Salon C, a platform incident (no business), a refund on nobody's industry
q "insert into public.business_verification_documents (business_id, kind, file_path, file_name, mime_type, size_bytes, status) values ('$A','business_registration','r/1.pdf','1.pdf','application/pdf',1,'pending_review')" > /dev/null
# the failed text names its customer and goes to the customer's own number: since card 08 (sql/zella_dispatch_destination.sql,
# applied 8 Dec) an outgoing text with no customer must go to an active member, so a bare row is refused
q "with c as (insert into public.customers (business_id, first_name, phone) values ('$C', 'Casey', '+15555550188') returning business_id, id, phone)
   insert into public.sms_messages (business_id, customer_id, to_number, direction, status, created_at) select c.business_id, c.id, c.phone, 'outbound', 'failed', now() from c" > /dev/null
q "insert into public.platform_incidents (title, status) values ('Platform wide', 'open')" > /dev/null
q "update public.businesses set onboarding_status = 'failed' where id = '$B'" > /dev/null

sum() { as $1 "select string_agg(e->>'slug' || ':' || (e->>'businesses') || '/' || (e->>'live') || '/' || (e->>'needs_you') || '/' || (e->>'calls_today'), ' ' order by e->>'slug') from jsonb_array_elements(public.zella_admin_industry_summary()->'industries') e"; }
S1=$(sum 1)
# setting setup to failed also raises an urgent provisioning_failed alert for Dent B (a database trigger), so dental has 3
[ "$S1" = "beauty-salon:1/1/1/2 dental:2/1/3/1" ] && ok "owner: salon 1 business, 1 live, 1 needs you, 2 calls today; dental 2, 1 live, 3 need you (document, blocked, its urgent alert), 1 call" || bad "owner summary: $S1"
[ "$(sum 2)" = "beauty-salon:1/1/1/2 dental:2/1/2/1" ] && ok "billing admin doesn't count the document (needs businesses.manage)" || bad "billing admin: $(sum 2)"
[ "$(as 1 "select (public.zella_admin_industry_summary()->>'others')::int")" = 26 ] && ok "others: the 26 active industries with no business" || bad "others: $(as 1 "select public.zella_admin_industry_summary()->>'others'")"
[ "$(as 1 "select public.zella_admin_industry_summary()->'industries'->0->>'slug'")" = dental ] && ok "most needs you first" || bad "order"
[ "$(as 1 "select (public.zella_admin_industry_summary()->'industries'->0->'identity'->>'art')")" = dental ] && ok "each industry carries its identity" || bad "identity"
[ "$(as 1 "select jsonb_array_length(public.zella_admin_industry_summary()->'industries'->0->'business_list')")" = 2 ] && [ "$(as 1 "select public.zella_admin_industry_summary()->'industries'->0->'business_list'->0->>'live'")" = true ] && ok "business list, live first" || bad "business list"
# helper agrees with zella_admin_attention for every business linked kind
q "insert into public.automation_dead_letters (business_id, source_table, source_id, reason, status) values ('$A','t',gen_random_uuid(),'r','open')" > /dev/null
# the helper is server only, so this check runs as the server with the owner's claims (no switch to the signed in role)
server() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', 'c3000000-0000-0000-0000-00000000000$1', 'role', 'authenticated', 'aal', 'aal2')::text, true); $2; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep . | head -1; }
AGREE=$(server 1 "select count(*) from (select e->>'kind' k, (e->>'count')::bigint n from jsonb_array_elements(public.zella_admin_attention()) e) a full join (select kind k, sum(n) n from public.zella_admin_attention_by_business() where kind <> 'blocked' group by kind) h using (k) where coalesce(a.k, h.k) not in ('incident_open') and a.n is distinct from h.n")
[ "$AGREE" = 0 ] && ok "per business helper agrees with zella_admin_attention for every business linked kind" || bad "helper disagrees on $AGREE kind(s)"
[ "$(q "select has_function_privilege('authenticated', 'public.zella_admin_attention_by_business()', 'execute')")" = f ] && ok "the helper is server only" || bad "helper grant"
# happening now
q "update public.businesses set onboarding_status = 'active' where id = '$B'" > /dev/null
q "insert into public.audit_logs (business_id, user_id, action, entity_type) values ('$A','c3000000-0000-0000-0000-000000000001','business.size_changed','business')" > /dev/null
# a business member's own change (not a platform admin) never shows; neither do calls, which would flood the list
q "insert into public.audit_logs (business_id, user_id, action, entity_type) values ('$C','c3000000-0000-0000-0000-000000000004','customer.updated','customer')" > /dev/null
q "insert into public.calls (business_id, direction, status, created_at, answered_at) values ('$A','inbound','completed', now(), now())" > /dev/null
H=$(as 1 "select string_agg(e->>'code', ',') from jsonb_array_elements(public.zella_admin_happening_now(20)) e")
echo "$H" | grep -q "business.went_live" && echo "$H" | grep -q "admin.action" && echo "$H" | grep -q "document.uploaded" && echo "$H" | grep -q "business.created" && ok "happening now holds real events: $H" || bad "happening now: $H"
[ "$(as 1 "select (public.zella_admin_happening_now(20)->0->>'code')")" = "admin.action" ] && [ "$(as 1 "select public.zella_admin_happening_now(20)->0->>'action'")" = "business.size_changed" ] && ok "newest first, with the admin action's name" || bad "order: $(as 1 "select public.zella_admin_happening_now(20)->0")"
H20=$(as 1 "select string_agg(coalesce(e->>'action', e->>'code'), ',') from jsonb_array_elements(public.zella_admin_happening_now(20)) e")
echo "$H20" | grep -qv "customer.updated" && ! echo "$H20" | grep -q "call.answered" && ok "only platform admins' actions, and no call events" || bad "happening sources: $H20"
[ "$(as 2 "select count(*) from jsonb_array_elements(public.zella_admin_happening_now(20)) e where e->>'code' = 'admin.action'")" = 0 ] && ok "a role without audit.view sees no admin actions" || bad "billing admin sees admin actions"
# document uploads are for admins who can open the Verification desk (businesses.manage; owner decision E9, 1 Dec 2026)
[ "$(as 2 "select count(*) from jsonb_array_elements(public.zella_admin_happening_now(20)) e where e->>'code' = 'document.uploaded'")" = 0 ] && [ "$(as 2 "select jsonb_array_length(public.zella_admin_happening_now(20))")" -gt 0 ] && ok "a view only admin (no businesses.manage) gets no document uploads, but still other events" || bad "view only admin sees document uploads"
[ "$(as 1 "select jsonb_array_length(public.zella_admin_happening_now(100))")" -le 20 ] && [ "$(as 1 "select jsonb_array_length(public.zella_admin_happening_now(2))")" = 2 ] && ok "limit clamped to 20, honoured below" || bad "limit"
[ "$(as 1 "select count(*) from jsonb_array_elements(public.zella_admin_happening_now(20)) e where e ? 'email' or e ? 'phone' or e ? 'from_number'")" = 0 ] && ok "no personal data in events" || bad "personal data"
# who may call
[ "$(as 4 "select public.zella_admin_industry_summary()")" = NOT_ALLOWED ] && [ "$(as 4 "select public.zella_admin_happening_now()")" = NOT_ALLOWED ] && ok "a non admin is refused (NOT_ALLOWED)" || bad "non admin"
[ "$(q "select has_function_privilege('anon','public.zella_admin_industry_summary()','execute') or has_function_privilege('anon','public.zella_admin_happening_now(integer)','execute')")" = f ] && ok "signed out callers can't run them" || bad "anon"
# drift
q "create or replace function public.zella_admin_happening_now(p_limit integer default 8) returns jsonb language sql as \$\$ select '[]'::jsonb \$\$" > /dev/null
[ "$("${P[@]}" -f "$F" 2>&1 | grep -c VERSION_MISMATCH)" -ge 1 ] && ok "apply refuses a changed function (VERSION_MISMATCH)" || bad "apply drift"
[ "$("${P[@]}" -f "$RB" 2>&1 | grep -c ROLLBACK_DRIFT)" -ge 1 ] && [ "$(fns)" = 3 ] && ok "rollback refuses a changed function (ROLLBACK_DRIFT)" || bad "rollback drift"
echo "$fails failed"; ZCLAIM_STATUS=$fails; [ $fails -eq 0 ]
