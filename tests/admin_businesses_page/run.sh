#!/bin/bash
# zella_admin_businesses_page (sql/zella_admin_businesses_page.sql): the admin Businesses list in one database read.
# It must keep every rule of the edge action businesses_list (web/supabase/functions/owner-provision-business/
# businesses.ts): stages, owners, plans, problems, search, filters, sorts, pages and statistics. Isolated server only
# (tests/lib/build_live.sh); never production (QA-1). Fake data only (SEC-4).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# run-unique names (the database and build_live.sh's template), claimed for the whole run (tests/lib/name_claim.sh,
# #740): concurrent runs never share or drop each other's database; only what this run made is dropped (CodeAnt on #750)
ZSFX="$$_$RANDOM"; DB=${ZT_DB:-zt_admin_businesses_page_$ZSFX}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zt_admin_businesses_page_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"; zclaim_init "$DB" "$ZPG_TEMPLATE"
# the state just before sql/zella_industry_identity.sql (applied 9 Dec 2026, sql/MANIFEST), which this suite applies itself
zclaim_build --until zella_industry_identity || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1"; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_admin_businesses_page.sql"; RB="$REPO/sql/rollback/zella_admin_businesses_page_rollback.sql"
q "truncate public.industries cascade" > /dev/null 2>&1
"$REPO/tests/fixtures/load_reference.sh" $DB > /dev/null || { echo "FAIL reference industries"; exit 1; }
"${P[@]}" -f "$REPO/sql/zella_industry_identity.sql" > /dev/null || { echo "FAIL needs zella_industry_identity"; exit 1; }
fns() { q "select count(*) from pg_proc where proname = 'zella_admin_businesses_page'"; }

# apply, again, roll back, again, apply again
"${P[@]}" -f "$F" > /dev/null && [ "$(fns)" = 1 ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
"${P[@]}" -f "$F" > /dev/null && ok "applies again" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null && [ "$(fns)" = 0 ] && ok "rollback removes it" || bad "rollback"
"${P[@]}" -f "$RB" > /dev/null && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null && [ "$(fns)" = 1 ] && ok "applies again after the rollback" || bad "re-apply"

# people: an admin (zella_owner), a signed in user who isn't an admin, and owners
q "insert into auth.users (id, email, invited_at) values
   ('c4000000-0000-0000-0000-000000000001','admin@bp.test',now()), ('c4000000-0000-0000-0000-000000000004','someone@bp.test',now()),
   ('c4000000-0000-0000-0000-000000000011','owner1@biz.test',now())" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('c4000000-0000-0000-0000-000000000001','zella_owner')" > /dev/null
as() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', 'c4000000-0000-0000-0000-00000000000$1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  set local role authenticated; $2; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
# the page as the admin, with a jsonb request; j <request> <jsonpath expression on the answer>
page() { as 1 "select public.zella_admin_businesses_page('$1'::jsonb)"; }
j() { as 1 "select (public.zella_admin_businesses_page('$1'::jsonb)) #>> '{$2}'"; }
names() { as 1 "select string_agg(r->>'name', ',' order by o) from jsonb_array_elements(public.zella_admin_businesses_page('$1'::jsonb)->'rows') with ordinality x(r, o)"; }

# businesses, one per stage (dental unless said), created a minute apart so newest first is known
DEN=$(q "select id from public.industries where slug='dental'"); SAL=$(q "select id from public.industries where slug='beauty-salon'")
mk() { q "insert into public.businesses (name, industry_id, onboarding_status, phone, created_at) values ('$1', '$2', '$3', $4, now() - interval '$5 minutes') returning id" | head -1; }
BDRAFT=$(mk 'Draft Co' "$DEN" business_info null 10)
BCOMP=$(mk 'Complete Co' "$DEN" testing null 9)
BREADY=$(mk 'ready co' "$DEN" ready null 8)
BLIVE=$(mk 'Live Co' "$SAL" active "'+15555550100'" 7)
BPAUSED=$(mk 'Paused Co' "$DEN" paused null 6)
BFAILED=$(mk 'Failed Co' "$DEN" business_info null 5)
BSUSP=$(mk 'Susp Co' "$DEN" active null 4)
BCANC=$(mk 'Canc Co' "$DEN" active null 3)
BCING=$(mk 'Cancelling Co' "$DEN" active null 2)
q "update public.businesses set onboarding_status = 'failed' where id = '$BFAILED'" > /dev/null
q "update public.businesses set suspended_at = now() where id = '$BSUSP'" > /dev/null
q "update public.businesses set cancelled_at = now() where id = '$BCANC'" > /dev/null
q "update public.businesses set cancel_at = now() + interval '10 days' where id = '$BCING'" > /dev/null

# owners: Live Co has an active owner member (and an accepted invitation for the same email, other case);
# Draft Co: an older sent invitation past its expiry and a newer revoked one; Complete Co: a failed invitation;
# ready co: a pending invitation still in date
q "insert into public.business_members (business_id, user_id, role, status) values ('$BLIVE','c4000000-0000-0000-0000-000000000011','owner','active')" > /dev/null
q "insert into public.business_invitations (business_id, email, owner_name, role, status, expires_at, created_at, invited_by) select v.*, 'c4000000-0000-0000-0000-000000000001'::uuid from (values
   ('$BLIVE'::uuid,'OWNER1@biz.test','Olive Owner','owner','accepted', now() + interval '5 days', now() - interval '2 days'),
   ('$BDRAFT','old@biz.test','Old Name','owner','sent', now() - interval '1 day', now() - interval '3 days'),
   ('$BDRAFT','new@biz.test','New Name','owner','revoked', now() + interval '5 days', now() - interval '1 day'),
   ('$BCOMP','fail@biz.test','Fay','owner','failed', now() + interval '5 days', now() - interval '1 day'),
   ('$BREADY','wait@biz.test','Wade','owner','pending', now() + interval '5 days', now() - interval '1 day')) v" > /dev/null
# plans: Live Co base v1 then pro v2 (the higher version wins)
q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, idempotency_key, values_hash)
   values ('$BLIVE', 1, 'base', 'monthly', 0, 0, 0, 0, 1, 1, 1, '{en}', 'bp-plan-1', 'h1'), ('$BLIVE', 2, 'pro', 'monthly', 0, 0, 0, 0, 1, 1, 1, '{en}', 'bp-plan-2', 'h2')" > /dev/null
# problems: Paused Co: integration_disconnected warning (counts as integration_error) and an urgent acknowledged alert,
# plus an info alert and a resolved one that don't count, plus a failing integration (already covered by the alert);
# Failed Co: two failing integrations; Canc Co: a failing integration (a canceled business has no open problems)
q "insert into public.platform_alerts (business_id, kind, title, severity, status, dedupe_key) values
   ('$BPAUSED','integration_disconnected','Calendar disconnected','warning','open','bp-1'),
   ('$BPAUSED','voice_down','Voice is down','urgent','acknowledged','bp-2'),
   ('$BPAUSED','note_only','Just so you know','info','open','bp-3'),
   ('$BPAUSED','old_one','Fixed already','urgent','resolved','bp-4')" > /dev/null
q "insert into public.integrations (business_id, provider, integration_type, status) values
   ('$BPAUSED','google','calendar','error'), ('$BFAILED','google','calendar','error'), ('$BFAILED','twilio','sms','disconnected'), ('$BCANC','google','calendar','error')" > /dev/null
# calls: Live Co, two; the newer one is its last call
q "insert into public.calls (business_id, direction, status, created_at, answered_at, from_number, to_number) values
   ('$BLIVE','inbound','completed', now() - interval '2 hours', now(), '+15555550101', '+15555550100'),
   ('$BLIVE','inbound','completed', now() - interval '1 hour', now(), '+15555550101', '+15555550100')" > /dev/null

# who may read it
[ "$(as 4 "select public.zella_admin_businesses_page('{}'::jsonb)")" = NOT_ALLOWED ] && ok "a signed in user who isn't an admin is refused" || bad "non admin"
[ "$(q "select has_function_privilege('anon','public.zella_admin_businesses_page(jsonb)','execute')")" = f ] && ok "signed out callers can't run it" || bad "anon"
# an admin whose role doesn't have businesses.view is refused too (TEN-7)
q "insert into auth.users (id, email, invited_at) values ('c4000000-0000-0000-0000-000000000005','billing@bp.test',now())" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('c4000000-0000-0000-0000-000000000005','billing_admin')" > /dev/null
q "delete from public.platform_role_permissions where role = 'billing_admin' and permission = 'businesses.view'" > /dev/null
[ "$(as 5 "select public.zella_admin_businesses_page('{}'::jsonb)")" = NOT_ALLOWED ] && ok "an admin role without businesses.view is refused" || bad "role without businesses.view: $(as 5 "select public.zella_admin_businesses_page('{}'::jsonb)")"

# stages and newest first
[ "$(names '{}')" = "Cancelling Co,Canc Co,Susp Co,Failed Co,Paused Co,Live Co,ready co,Complete Co,Draft Co" ] && ok "newest first" || bad "newest: $(names '{}')"
STG=$(as 1 "select string_agg(r->>'name' || '=' || (r->>'stage') || (case when (r->>'cancelling')::boolean then '+' else '' end), ',' order by lower(r->>'name')) from jsonb_array_elements(public.zella_admin_businesses_page('{}'::jsonb)->'rows') r")
[ "$STG" = "Canc Co=cancelled,Cancelling Co=live+,Complete Co=complete,Draft Co=draft,Failed Co=failed,Live Co=live,Paused Co=paused,ready co=complete,Susp Co=suspended" ] && ok "stages as stageOf, cancelling marked" || bad "stages: $STG"

# owners
row() { as 1 "select r #>> '{$2}' from jsonb_array_elements(public.zella_admin_businesses_page('{}'::jsonb)->'rows') r where r->>'name' = '$1'"; }
[ "$(row 'Live Co' owner,email)" = owner1@biz.test ] && [ "$(row 'Live Co' owner,status)" = accepted ] && [ "$(row 'Live Co' owner,name)" = "Olive Owner" ] && ok "active owner member wins, email from the account, invited name kept for the same email" || bad "live owner: $(row 'Live Co' owner)"
[ "$(row 'Draft Co' owner,email)" = old@biz.test ] && [ "$(row 'Draft Co' owner,expired)" = true ] && ok "newest invitation that isn't revoked; sent past expiry is expired" || bad "draft owner: $(row 'Draft Co' owner)"
[ "$(row 'ready co' owner,status)" = pending ] && [ "$(row 'ready co' owner,expired)" = false ] && ok "pending in date isn't expired" || bad "ready owner: $(row 'ready co' owner)"
[ "$(row 'Paused Co' owner)" = "" ] && ok "no owner is null" || bad "paused owner: $(row 'Paused Co' owner)"

# plans
[ "$(row 'Live Co' plan,tier)" = pro ] && [ "$(row 'Live Co' plan,version)" = 2 ] && ok "the highest plan version" || bad "plan: $(row 'Live Co' plan)"

# problems
KINDS() { as 1 "select string_agg(i->>'kind' || ':' || (i->>'severity'), ',' order by o) from jsonb_array_elements(public.zella_admin_businesses_page('{}'::jsonb)->'rows') r, jsonb_array_elements(r->'problems'->'items') with ordinality x(i, o) where r->>'name' = '$1'"; }
[ "$(KINDS 'Paused Co')" = "voice_down:urgent,integration_error:warning" ] && [ "$(row 'Paused Co' problems,count)" = 2 ] && ok "alerts one per kind, disconnected counts as integration error, urgent first, info and resolved left out" || bad "paused problems: $(KINDS 'Paused Co')"
[ "$(row 'Paused Co' problems,items,1,title)" = "Calendar disconnected" ] && ok "an alert's own title wins over the worked out one" || bad "paused title"
FK=$(KINDS 'Failed Co'); echo "$FK" | grep -q "setup_failed:urgent" && echo "$FK" | grep -q "integration_error:warning" && ok "failed setup and failing integrations: $FK" || bad "failed problems: $FK"
[ "$(as 1 "select i->>'title' from jsonb_array_elements(public.zella_admin_businesses_page('{}'::jsonb)->'rows') r, jsonb_array_elements(r->'problems'->'items') i where r->>'name' = 'Failed Co' and i->>'kind' = 'integration_error'")" = "2 integrations aren't working" ] && ok "two failing integrations say so" || bad "integration title"
[ "$(KINDS 'Complete Co')" = "invitation_failed:warning" ] && [ "$(KINDS 'Draft Co')" = "invitation_expired:warning" ] && ok "failed and expired owner invitations" || bad "invitation problems: $(KINDS 'Complete Co') / $(KINDS 'Draft Co')"
[ "$(row 'Canc Co' problems,count)" = 0 ] && ok "a canceled business has no open problems" || bad "canceled problems: $(row 'Canc Co' problems)"
[ "$(row 'Live Co' problems,count)" = 0 ] && ok "an accepted owner has no invitation problem" || bad "live problems"

# search
[ "$(names '{"q":"olive"}')" = "Live Co" ] && ok "search by owner name" || bad "owner name: $(names '{"q":"olive"}')"
[ "$(names '{"q":"OWNER1@BIZ"}')" = "Live Co" ] && ok "search by owner email, any case" || bad "owner email"
[ "$(names '{"q":"(555) 555-0100"}')" = "Live Co" ] && ok "a phone typed with punctuation matches on digits" || bad "phone digits: $(names '{"q":"(555) 555-0100"}')"
[ "$(names '{"q":"(55)"}')" = "" ] && ok "fewer than 3 digits never match by digits" || bad "short digits: $(names '{"q":"(55)"}')"
[ "$(names '{"q":"beauty"}')" = "Live Co" ] && ok "search by industry name" || bad "industry name"
[ "$(names '{"q":"READY"}')" = "ready co" ] && ok "search by name, any case" || bad "name"
[ "$(names '{"q":"50%"}')" = "" ] && [ "$(names '{"q":"_"}')" = "" ] && ok "% and _ are plain characters" || bad "wildcards"

# filters
[ "$(names '{"stage":"complete"}')" = "ready co,Complete Co" ] && ok "stage filter" || bad "stage: $(names '{"stage":"complete"}')"
[ "$(names '{"stage":"cancelling"}')" = "Cancelling Co" ] && ok "cancelling filter" || bad "cancelling"
[ "$(names "{\"industryId\":\"$SAL\"}")" = "Live Co" ] && ok "industry filter" || bad "industry"
[ "$(names "{\"industryId\":\"$DEN\",\"stage\":\"draft\"}")" = "Draft Co" ] && ok "industry and stage together" || bad "industry and stage"
[ "$(names '{"plan":"pro"}')" = "Live Co" ] && [ "$(as 1 "select jsonb_array_length(public.zella_admin_businesses_page('{\"plan\":\"none\"}'::jsonb)->'rows')")" = 8 ] && ok "plan filter, and without a plan" || bad "plan filter"
# the price list's tiers filter too (none here is on them): never "every business" under a chosen tier
for t in core nova apex custom; do [ "$(as 1 "select jsonb_array_length(public.zella_admin_businesses_page('{\"plan\":\"$t\"}'::jsonb)->'rows')")" = 0 ] || bad "plan filter $t shows businesses"; done \
  && ok "plan filter on core, nova, apex and custom (no business on them here: none shown)"
[ "$(names '{"problem":true}')" = "Failed Co,Paused Co,Complete Co,Draft Co" ] && ok "has a problem" || bad "problem: $(names '{"problem":true}')"
[ "$(j '{"stage":"nonsense","industryId":"not-a-uuid","sort":"weird"}' total)" = 9 ] && ok "unknown filter values are ignored" || bad "unknown values"

# sorts
[ "$(names '{"sort":"oldest"}')" = "Draft Co,Complete Co,ready co,Live Co,Paused Co,Failed Co,Susp Co,Canc Co,Cancelling Co" ] && ok "oldest first" || bad "oldest: $(names '{"sort":"oldest"}')"
[ "$(names '{"sort":"name"}')" = "Canc Co,Cancelling Co,Complete Co,Draft Co,Failed Co,Live Co,Paused Co,ready co,Susp Co" ] && ok "name, A to Z, ignoring case" || bad "name sort: $(names '{"sort":"name"}')"
[ "$(names '{"sort":"problems","problem":true}')" = "Failed Co,Paused Co,Complete Co,Draft Co" ] && ok "most problems, then urgent, then newest" || bad "problems sort: $(names '{"sort":"problems","problem":true}')"

# pages
[ "$(j '{"size":7}' size)" = 25 ] && [ "$(j '{"size":50}' size)" = 50 ] && ok "page size 25, 50 or 100" || bad "size"
[ "$(j '{"page":999}' page)" = 0 ] && [ "$(j '{"page":999}' total)" = 9 ] && ok "a page past the end is the last page; total is exact" || bad "page clamp"

# statistics (all businesses, not the filtered set)
ST=$(as 1 "select concat_ws('/', s->>'totalBusinesses', s->>'live', s->>'drafts', s->>'activeWorkspaces', s->>'pendingInvitations', s->>'withProblems', s->>'complete') from (select public.zella_admin_businesses_page('{\"stage\":\"draft\"}'::jsonb)->'stats' s) x")
AW=$(q "select count(*) filter (where is_active) from public.businesses")
[ "$ST" = "9/2/1/$AW/1/4/2" ] && ok "stats: 9 businesses, 2 live, 1 draft, active workspaces, 1 invitation waiting, 4 with a problem, 2 complete" || bad "stats: $ST (active workspaces $AW)"

# industries: active or used, with identity and how many businesses (not canceled)
# the chip count is the number of businesses the industry filter returns (canceled ones included), so they agree
[ "$(as 1 "select i->>'businesses' from jsonb_array_elements(public.zella_admin_businesses_page('{}'::jsonb)->'industries') i where i->>'id' = '$DEN'")" = "$(j "{\"industryId\":\"$DEN\"}" total)" ] && [ "$(j "{\"industryId\":\"$DEN\"}" total)" = 8 ] && ok "an industry's count is what its filter shows (8, canceled included)" || bad "industry count"
[ "$(as 1 "select i->'identity'->>'art' from jsonb_array_elements(public.zella_admin_businesses_page('{}'::jsonb)->'industries') i where i->>'id' = '$SAL'")" = salon ] && [ "$(row 'Live Co' identity,art)" = salon ] && ok "industries and rows carry the identity" || bad "identity"

# last call
[ "$(as 1 "select (r->>'lastCallAt')::timestamptz > now() - interval '61 minutes' from jsonb_array_elements(public.zella_admin_businesses_page('{}'::jsonb)->'rows') r where r->>'name' = 'Live Co'")" = t ] && [ "$(row 'Paused Co' lastCallAt)" = "" ] && ok "last call is the newest, null when none" || bad "last call"

# more than 100 owners: every one shows its email (the edge action stopped at 100)
q "insert into auth.users (id, email, invited_at) select ('c4100000-0000-0000-0000-' || lpad(g::text, 12, '0'))::uuid, 'many' || g || '@biz.test', now() from generate_series(1, 150) g" > /dev/null
q "insert into public.businesses (name, industry_id, onboarding_status, created_at) select 'Many ' || lpad(g::text, 3, '0'), '$DEN', 'active', now() - interval '1 day' - g * interval '1 second' from generate_series(1, 150) g" > /dev/null
q "insert into public.business_members (business_id, user_id, role, status) select b.id, ('c4100000-0000-0000-0000-' || lpad(substr(b.name, 6)::int::text, 12, '0'))::uuid, 'owner', 'active' from public.businesses b where b.name like 'Many %'" > /dev/null
[ "$(as 1 "select r->'owner'->>'email' from jsonb_array_elements(public.zella_admin_businesses_page('{\"q\":\"Many 150\"}'::jsonb)->'rows') r")" = many150@biz.test ] && ok "the 150th owner shows its email" || bad "150th owner"
P2="select count(*) || '/' || count(*) filter (where r->'owner'->>'email' is null) from jsonb_array_elements(public.zella_admin_businesses_page('{\"q\":\"many\",\"size\":100,\"page\":1}'::jsonb)->'rows') r"
# page 2 holds the last 50 of the 150, every one with its email (an empty page would prove nothing)
[ "$(as 1 "$P2")" = "50/0" ] && ok "every owner on page 2 (50 rows) shows an email" || bad "page 2 owners: $(as 1 "$P2") (rows/without email)"

# drift
q "create or replace function public.zella_admin_businesses_page(p jsonb default '{}'::jsonb) returns jsonb language sql as \$\$ select '{}'::jsonb \$\$" > /dev/null
[ "$("${P[@]}" -f "$F" 2>&1 | grep -c VERSION_MISMATCH)" -ge 1 ] && ok "apply refuses a changed function (VERSION_MISMATCH)" || bad "apply drift"
[ "$("${P[@]}" -f "$RB" 2>&1 | grep -c ROLLBACK_DRIFT)" -ge 1 ] && [ "$(fns)" = 1 ] && ok "rollback refuses a changed function (ROLLBACK_DRIFT)" || bad "rollback drift"
echo "$fails failed"; ZCLAIM_STATUS=$fails; [ $fails -eq 0 ]
