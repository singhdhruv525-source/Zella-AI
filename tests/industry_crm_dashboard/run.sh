#!/bin/bash
# The CRM an industry gets, chosen on its page in the admin dashboard (sql/zella_industry_crm_dashboard.sql; owner,
# 23 Dec 2026, D-366): the dashboard, the parts, who loses what, the CRM's own read, US spelling in the starting records.
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). Fake data only (SEC-4).
# The file is applied (sql/MANIFEST, 24 Dec 2026), so the run has two parts (tests/lib/own_state.sh): production just before
# the file (before, apply, twice, every check, rollback, guards, as when it was built), then production now, where nothing is
# applied or rolled back and every check of what the file does runs again on what production has.
# Part 1 only, because the file does it once, when it runs, to the rows it finds, and on production now this suite's rows are
# put in after it ran: the fill of the 28 industries this suite seeds, the respelling of the three starting records it
# seeds, and the CRM's read compared with the one before the file. Part 2 checks the same three on the copy's own rows instead
# (its industries, its starting records, the functions' fingerprints), and gives this suite's rows by hand what the file
# would have given them, so that every check after that runs as in part 1.
#   BEFORE=1 tests/industry_crm_dashboard/run.sh   the behavior checks without the file (they fail): part 1 alone
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZT_DB:-zt_industry_crm_dashboard_$$}
. "$REPO/tests/lib/own_state.sh" zella_industry_crm_dashboard   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists \"$DB\" with (force)" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} || exit 1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtA -v ON_ERROR_STOP=1 -d "$DB")
# the answer's first line; for an error its code. A psql that says nothing on a failure is a lost connection, never a pass.
q() { local o; o=$("${P[@]}" -c "$1" 2>&1); local rc=$?
  [ $rc -ne 0 ] && [ -z "$o" ] && { echo "NO_ANSWER"; return; }
  sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' <<< "$o" | grep -vE '^(DETAIL|HINT|CONTEXT|LINE|PL/|NOTICE)|^$' | head -1; }
as() { q "do \$j\$ begin perform set_config('request.jwt.claims', '{\"sub\":\"$1\",\"role\":\"authenticated\",\"aal\":\"aal2\"}', false); end \$j\$; set role authenticated; $2"; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
is() { [ "$1" = "$2" ] && ok "$3" || bad "$3: got '$1', want '$2'"; }
F="$REPO/sql/zella_industry_crm_dashboard.sql"; RB="$REPO/sql/rollback/zella_industry_crm_dashboard_rollback.sql"
before() { [ "${BEFORE:-0}" = 1 ]; }   # the failing run without the file
families() { q "select string_agg(d || ' ' || n, ', ' order by d) from (select crm_dashboard d, count(*) n from public.industry_configurations group by 1) x"; }
# the 18 labels the file respells, as they stand in a starting record
BRITISH='"(Colour cards?|Enrolments?|Enquir(y|ies)|Administrative enquir(y|ies)|Trial or enquiry|Trials and enquiries|Group or event enquiry|Group and event enquiries|Event or catering enquiry|Open for enquiries|Labour cost|Travellers|Fortnightly|Cancelled)"'
if zown_now; then
  # ---- production now, the copy's own rows, before this suite puts its own in their place: the file found them when the copy
  # was built, so they hold what it did once (ARCHITECTURE 18.4a.3 by slug, 'crm' for a slug it doesn't name; US spelling)
  is "$(q "select count(*) from public.industry_configurations c join public.industries i on i.id = c.industry_id left join (values
      ('plumbing', 'logistics'), ('electrical', 'logistics'), ('hvac', 'logistics'), ('home-services', 'logistics'),
      ('pest-control', 'logistics'), ('landscaping-lawn-care', 'logistics'), ('cleaning-services', 'logistics'), ('automotive', 'logistics'),
      ('real-estate', 'real-estate'), ('property-management', 'real-estate'), ('hospitality', 'hotel'), ('travel', 'hotel'),
      ('healthcare', 'hospital'), ('dental', 'hospital'), ('pet-care-veterinary', 'hospital'),
      ('education', 'school'), ('childcare', 'school'), ('fitness', 'school'), ('restaurant', 'pos'), ('ecommerce', 'ecommerce'),
      ('legal', 'projects'), ('financial-services', 'projects'), ('insurance', 'projects'), ('professional-services', 'projects')) d(slug, dashboard) on d.slug = i.slug
     where c.crm_dashboard is distinct from coalesce(d.dashboard, 'crm')")" 0 "production now: no industry of the copy has another family than 18.4a.3 gives its slug"
  is "$(families)" "crm 3, hospital 2, hotel 2, logistics 5, pos 1, projects 3, real-estate 1, school 2" "production now: the copy's own 19 industries have their families"
  # both had the one label Cancelled: nothing else of them changed, so no key did (cancelled stays), nor any other label
  is "$(q "select count(*) filter (where a.old_value ~ '$BRITISH') || ' had one, ' || count(*) filter (where p.config::text ~ '$BRITISH') || ' have one now, '
       || count(*) filter (where p.config = replace(a.old_value, '\"Cancelled\"', '\"Canceled\"')::jsonb and p.config <> a.old_value::jsonb) || ' changed in that label only'
     from public.zella_text_archive a join public.industry_crm_presets p on p.key = a.row_key
    where a.migration = 'zella_industry_crm_dashboard' and a.tbl = 'industry_crm_presets' and a.col = 'config'")" "2 had one, 0 have one now, 2 changed in that label only" \
    "production now: the copy's own starting records with a British label are respelled, keys and all else kept; the archive has them as they were"
fi
"${P[@]}" -c "delete from public.industries" > /dev/null || { echo "FAIL clearing the industries"; exit 1; }
"$REPO/tests/fixtures/load_reference.sh" "$DB" > /dev/null || { echo "FAIL reference industries"; exit 1; }

# ---- people, businesses, starting records (all fake)
U=c8000000-0000-0000-0000-00000000000; B=b8000000-0000-0000-0000-00000000000
q "insert into auth.users (id, email, invited_at) select ('${U}'||n)::uuid, 'u'||n||'@icd.test', now() from generate_series(1,6) n" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner'), ('${U}2','support_admin'), ('${U}3','billing_admin')" > /dev/null
q "delete from public.platform_role_permissions where role in ('support_admin','billing_admin'); insert into public.platform_role_permissions (role, permission) values ('support_admin','businesses.view'), ('support_admin','platform.configure'), ('billing_admin','businesses.view')" > /dev/null
ind() { q "select id from public.industries where slug = '$1'"; }
PLU=$(ind plumbing); AUT=$(ind automotive); SAL=$(ind beauty-salon)
q "insert into public.businesses (id, name, industry_id, timezone) values ('${B}1','Example Pipes','$PLU','America/New_York'), ('${B}2','Example Drains','$PLU','America/New_York'),
   ('${B}3','Example Leaks','$PLU','America/New_York'), ('${B}4','Example Garage','$AUT','America/New_York'), ('${B}5','Example Salon','$SAL','America/New_York')" > /dev/null
is "$(q "select count(*) from public.businesses where id::text like 'b8000000%'")" 5 "five example businesses to start with"
q "insert into public.business_members (business_id, user_id, role, status) values ('${B}1','${U}4','owner','active'), ('${B}4','${U}5','owner','active'), ('${B}5','${U}6','owner','active')" > /dev/null
# Example Drains switched Dispatch off itself; Example Leaks chose it itself
q "insert into public.business_capabilities (business_id, capability, enabled) values ('${B}2','dispatch',false), ('${B}3','dispatch',true)" > /dev/null
q "delete from public.industry_crm_presets where key in ('beauty_salon','automotive','other'); insert into public.industry_crm_presets (key, match, config, updated_at) values
 ('beauty_salon', array['beautysalon'], '{\"types\":[{\"key\":\"colour_cards\",\"singular\":\"Colour card\",\"plural\":\"Colour cards\",\"title_label\":\"Client\",\"fields\":[{\"key\":\"formula\",\"label\":\"Formula\",\"type\":\"text\",\"sensitive\":true},{\"key\":\"often\",\"label\":\"How often\",\"type\":\"select\",\"options\":[\"Weekly\",\"Fortnightly\"]}],\"statuses\":[{\"key\":\"cancelled\",\"label\":\"Cancelled\",\"tone\":\"danger\"}],\"closed_statuses\":[\"cancelled\"],\"columns\":[\"often\"]}]}', '2026-12-01'),
 ('automotive', array['automotive'], '{\"types\":[{\"key\":\"repair_orders\",\"singular\":\"Repair order\",\"plural\":\"Repair orders\",\"fields\":[{\"key\":\"labour\",\"label\":\"Labour cost\",\"type\":\"number\"}],\"statuses\":[{\"key\":\"open\",\"label\":\"Open\"}],\"columns\":[]}]}', '2026-12-01'),
 ('other', array['other'], '{\"types\":[{\"key\":\"notes\",\"singular\":\"Enquiry from Colour Lane\",\"plural\":\"Records\",\"fields\":[],\"statuses\":[],\"columns\":[]}]}', '2026-12-01')" > /dev/null
q "select public.zella_apply_crm_preset('${B}5')" > /dev/null
q "update public.crm_record_types set plural = 'Colour notes' where business_id = '${B}5' and key = 'colour_cards'" > /dev/null
OWN0=$(q "select md5(string_agg(t::text, '|' order by id)) from public.crm_record_types t")
PRE0=$(q "select md5(string_agg(key || config::text, '|' order by key)) from public.industry_crm_presets")
NAV0=$(as ${U}4 "select md5((public.zella_workspace_navigation('${B}1') - 'crm_dashboard')::text)")
nfn() { q "select count(*) from pg_proc where proname like 'zella_admin_industry_%' and proname in ('zella_admin_industry_part_counts','zella_admin_industry_crm','zella_admin_industry_dashboard_set','zella_admin_industry_part_set')"; }

if zown_now; then
  # production now: nothing is applied. The file ran before this suite's industries and starting records were there, and it
  # fills and respells once, so they start as any row made since: with CRM, and spelled as written
  is "$(families)" "crm 28" "production now: the 28 industries this suite seeded after the file all start with CRM"
  # by hand, what the file gave these rows in part 1: the two industries the checks below use get their family of 18.4a.3,
  # and the salons' starting record its US spelling (after Example Salon took its own copy, as in part 1)
  q "update public.industry_configurations set crm_dashboard = 'logistics' where industry_id in ('$PLU', '$AUT')" > /dev/null
  q "update public.industry_crm_presets set config = jsonb_set(jsonb_set(config, '{types,0,singular}', '\"Color card\"'), '{types,0,plural}', '\"Color cards\"') where key = 'beauty_salon'" > /dev/null
elif ! before; then
  is "$(nfn)" 0 "a database without the file to start with"
  o=$("${P[@]}" -c "begin transaction isolation level repeatable read" -f "$F" 2>&1); grep -q ISOLATION_REQUIRED <<< "$o" && ok "refuses anything but read committed" || bad "isolation: $o"
  o=$("${P[@]}" -f "$F" 2>&1) && ok "applies" || bad "apply: $o"
  o=$("${P[@]}" -f "$F" 2>&1) && ok "applies twice" || bad "second apply: $o"
fi
if ! before; then
  is "$(nfn)" 4 "four functions"
  # the applied state: production now still has this file's five functions (a later file that replaces one changes its fingerprint here)
  is "$(q "select string_agg(md5(pg_get_functiondef(s::regprocedure)), ' ' order by o) from unnest(array['public.zella_workspace_navigation(uuid)', 'public.zella_admin_industry_part_counts(uuid,jsonb)',
     'public.zella_admin_industry_crm(uuid,uuid)', 'public.zella_admin_industry_dashboard_set(uuid,uuid,text,text,text)', 'public.zella_admin_industry_part_set(uuid,uuid,text,boolean,text,jsonb,text)']) with ordinality u(s, o)")" \
    "d62b6e6527b9920c98d4928d3aea04e4 9a65e933214d4668286846f5fd9cb72d 947afada3ac04ac44a350ec386630fc0 814b2e75f5040d0d2c8f3610b42d20b9 dd67583c2c96fe2896881b6455c5f5ef" \
    "the CRM's read and the four functions are this file's$(zown_now && echo " on production now")"
fi

# ---- the dashboard of each industry (ARCHITECTURE 18.4a.3)
# part 1 only: the file fills the families once, for the industries it finds; on production now this suite's 28 came after it
# (the copy's own are checked above)
zown_now || is "$(families)" "crm 4, ecommerce 1, hospital 3, hotel 2, logistics 8, pos 1, projects 4, real-estate 2, school 3" "all 28 industries have the family of 18.4a.3"
is "$(q "select crm_dashboard from public.industry_configurations where industry_id = '$PLU'")" logistics "plumbing uses Logistics$(zown_now && echo " (set by hand above)")"
is "$(q "update public.industry_configurations set crm_dashboard = 'warehouse' where industry_id = '$PLU'")" new "a dashboard outside the nine is refused by the table"
is "$(q "with i as (insert into public.industries (name, slug) values ('Example New Trade','example-new-trade') returning id) insert into public.industry_configurations (industry_id) select id from i returning crm_dashboard")" crm "a new industry starts with CRM"

# ---- the CRM's own read, and one business never reads another's
nav() { as "$1" "select public.zella_workspace_navigation('$2') ->> 'crm_dashboard'"; }
is "$(nav ${U}4 ${B}1)" logistics "a plumbing owner's CRM knows its family"
is "$(nav ${U}6 ${B}5)" crm "a salon owner's CRM knows its family"
is "$(nav ${U}4 ${B}4)" NOT_ALLOWED "another business's CRM can't be read"
is "$(nav ${U}2 ${B}1)" NOT_ALLOWED "a Zella Voice admin who isn't a member can't read it this way"
# part 1 only: the read before the file against the read after it. On production now there is no read from before the file to
# compare with (its fingerprint is checked above instead)
zown_now || is "$(as ${U}4 "select md5((public.zella_workspace_navigation('${B}1') - 'crm_dashboard')::text)")" "$NAV0" "everything else in that read is as it was"
for s in "public.zella_admin_industry_part_counts(uuid,jsonb)" "public.zella_admin_industry_crm(uuid,uuid)" "public.zella_admin_industry_dashboard_set(uuid,uuid,text,text,text)" "public.zella_admin_industry_part_set(uuid,uuid,text,boolean,text,jsonb,text)"; do
  is "$(q "select has_function_privilege('authenticated','$s','execute') || ' ' || has_function_privilege('anon','$s','execute') || ' ' || has_function_privilege('service_role','$s','execute')")" "false false true" "server only: ${s%%(*}"
done
is "$(as ${U}4 "update public.industry_configurations set crm_dashboard = 'pos'")" permission "a signed in person can't write the table"

# ---- reading it
crm() { q "select public.zella_admin_industry_crm($1, '$2') $3"; }
is "$(crm "'${U}4'" "$PLU" "")" NOT_ALLOWED "read: a business owner is refused"
is "$(crm null "$PLU" "")" NOT_ALLOWED "read: nobody is refused"
is "$(crm "'${U}3'" "$PLU" "->> 'can_edit'")" false "read: an admin with businesses.view reads it and can't edit"
is "$(crm "'${U}2'" "$PLU" "->> 'can_edit'")" true "read: platform.configure may edit"
is "$(crm "'${U}3'" "${U}9" "")" NOT_FOUND "read: an unknown industry"
is "$(crm "'${U}3'" "$PLU" "->> 'businesses'")" 3 "read: three plumbing businesses"
is "$(crm "'${U}3'" "$PLU" "->> 'operations_label'")" "Plumbing operations" "read: the menu's name for the industry's work"
part() { q "select concat_ws(' ', x ->> 'on', x ->> 'businesses', x ->> 'change') from jsonb_array_elements(public.zella_admin_industry_crm('${U}3', '$1') -> 'parts') x where x ->> 'key' = '$2'"; }
is "$(part "$PLU" dispatch)" 'true 2 {"dispatch": 1}' "read: two have Dispatch; switching it off takes it from the one that never chose"
is "$(part "$SAL" scheduling)" 'true 1 {"checkins": 1, "waitlist": 1, "scheduling": 1}' "read: Calendar off also takes Check ins and Waitlist, which need it"
is "$(part "$AUT" waitlist)" 'false 0 {"waitlist": 1}' "read: switching Waitlist on gives it to one"
# the counts are what the CRM itself decides, for every part and business
is "$(q "select count(*) from public.industries i cross join lateral jsonb_array_elements(public.zella_admin_industry_crm('${U}1', i.id) -> 'parts') p
   where (p ->> 'businesses')::int <> (select count(*) from public.businesses b where b.industry_id = i.id and public.zella_capability_on(b.id, p ->> 'key'))")" 0 "read: every count agrees with zella_capability_on"

# ---- changing the dashboard
WHY="The trades team asked for the CRM layout"
dset() { q "select public.zella_admin_industry_dashboard_set('${U}$1', '$2', '$3', '$4', '$5') ->> '${6:-dashboard}'"; }
audits() { q "select count(*) from public.audit_logs where action = '$1'"; }
is "$(dset 3 "$PLU" crm logistics "$WHY")" NOT_ALLOWED "dashboard: without platform.configure refused"
is "$(dset 4 "$PLU" crm logistics "$WHY")" NOT_ALLOWED "dashboard: a business owner refused"
is "$(dset 2 "$PLU" warehouse logistics "$WHY")" INVALID_DASHBOARD "dashboard: outside the nine refused"
is "$(dset 2 "$PLU" crm logistics "short")" REASON_REQUIRED "dashboard: a short reason refused"
is "$(dset 2 "$PLU" crm hotel "$WHY")" STALE "dashboard: changed since the page read it refused"
is "$(dset 2 "${U}9" crm hotel "$WHY")" NOT_FOUND "dashboard: an unknown industry"
is "$(audits industry.crm_dashboard_set)" 0 "dashboard: a refusal writes no audit row"
is "$(dset 2 "$PLU" logistics logistics "$WHY" changed) $(audits industry.crm_dashboard_set)" "false 0" "dashboard: the same one changes nothing"
is "$(dset 2 "$PLU" crm logistics "$WHY" businesses)" 3 "dashboard: platform.configure changes it and says how many it reaches"
is "$(nav ${U}4 ${B}1)" crm "dashboard: the business's CRM reads the new one"
is "$(nav ${U}5 ${B}4)" logistics "dashboard: another industry keeps its own"
is "$(q "select concat_ws('|', user_id, entity_id = '$PLU', old_data ->> 'crm_dashboard', new_data ->> 'crm_dashboard', new_data ->> 'reason', new_data ->> 'businesses') from public.audit_logs where action = 'industry.crm_dashboard_set'")" \
  "${U}2|t|logistics|crm|$WHY|3" "dashboard: one audit row with who, before, after, reason and how many"

# ---- changing a part
ver() { crm "'${U}3'" "$1" "->> 'version'"; }
pset() { q "select public.zella_admin_industry_part_set('${U}$1', '$2', '$3', $4, '$5', '$6', '$7') ->> '${8:-on}'"; }
has() { q "select public.zella_capability_on('$1', '$2')"; }
V=$(ver "$PLU"); W2="Plumbing dispatch moves to its own page"
is "$(pset 3 "$PLU" dispatch false "$V" '{"dispatch":1}' "$W2")" NOT_ALLOWED "part: without platform.configure refused"
is "$(pset 2 "$PLU" warehouse false "$V" '{}' "$W2")" UNKNOWN_PART "part: an unknown part refused"
is "$(pset 2 "$PLU" dispatch false "$V" '{"dispatch":1}' "short")" REASON_REQUIRED "part: a short reason refused"
is "$(pset 2 "$PLU" dispatch false "0000" '{"dispatch":1}' "$W2")" STALE "part: parts changed since the page read them refused"
is "$(pset 2 "$PLU" dispatch false "$V" '{}' "$W2")" COUNT_CHANGED "part: more businesses lose it than the page said, refused"
is "$(pset 2 "$PLU" dispatch false "$V" '{"dispatch":"x"}' "$W2")" COUNT_CHANGED "part: a count that isn't a number is no count"
is "$(pset 2 "$PLU" waitlist true "$V" '{}' "$W2" on)" true "part: Waitlist on for plumbing (Calendar, which it needs, is on)"
V=$(ver "$PLU")
is "$(has ${B}1 dispatch) $(has ${B}2 dispatch) $(has ${B}3 dispatch)" "t f t" "part: before, one off by its own choice"
is "$(pset 2 "$PLU" dispatch false "$V" '{"dispatch":1}' "$W2" on)" false "part: Dispatch off for plumbing"
is "$(has ${B}1 dispatch) $(has ${B}2 dispatch) $(has ${B}3 dispatch)" "f f t" "part: the business that chose it itself keeps it"
is "$(has ${B}1 waitlist)" t "part: a part switched on reaches a business that never chose"
is "$(q "select features #> '{capabilities,optional}' ? 'dispatch' from public.industry_configurations where industry_id = '$PLU'")" t "part: off stays optional, so a business may still choose it"
is "$(as ${U}4 "select public.zella_set_capability('${B}1', 'dispatch', true) #>> '{dispatch,enabled}'")" true "part: and its owner can switch it on again in Settings"
is "$(q "select concat_ws('|', user_id, old_data #> '{capabilities,on}' ? 'dispatch', new_data #> '{capabilities,on}' ? 'dispatch', new_data ->> 'reason', new_data ->> 'businesses_losing') from public.audit_logs where action = 'industry.crm_part_set' and new_data ->> 'part' = 'dispatch'")" \
  "${U}2|t|f|$W2|{\"dispatch\": 1}" "part: one audit row with who, before, after, reason and who loses what"
V=$(ver "$PLU")
is "$(pset 2 "$PLU" dispatch false "$V" '{}' "$W2" changed) $(audits industry.crm_part_set)" "false 2" "part: the same setting changes nothing"
is "$(pset 1 "$SAL" scheduling false "$(ver "$SAL")" '{"scheduling":1}' "$W2")" COUNT_CHANGED "part: what else goes with Calendar must have been shown too"
is "$(pset 1 "$SAL" scheduling false "$(ver "$SAL")" '{"scheduling":1,"checkins":1,"waitlist":1}' "$W2" on)" false "part: an owner switches Calendar off for salons"
is "$(has ${B}5 checkins)" f "part: Check ins goes with it"
is "$(pset 1 "$SAL" classes true "$(ver "$SAL")" '{}' "$W2" on)" true "part: Classes needs nothing"
is "$(pset 1 "$(ind ecommerce)" checkins true "$(ver "$(ind ecommerce)")" '{}' "$W2")" PART_NEEDS "part: Check ins can't be on without Calendar"
is "$(has ${B}4 checkins)" t "part: another industry's businesses are as they were"
is "$(q "select features - 'capabilities' = (select features - 'capabilities' from public.industry_configurations where industry_id = '$AUT') from public.industry_configurations where industry_id = '$PLU'")" t "part: the industry's other settings are kept"
is "$(q "select string_agg(business_id || capability || enabled, ',' order by business_id) from public.business_capabilities where business_id <> '${B}1'")" "${B}2dispatchfalse,${B}3dispatchtrue" "part: no business's own choice was written"

# ---- US spelling in the starting records
pre() { q "select config #>> '{types,0,$2}' from public.industry_crm_presets where key = '$1'"; }
if ! zown_now; then   # part 1 only: the file respells once the starting records it finds; on production now this suite's three
  # came after it and stay as written (the copy's own are checked at the top)
  is "$(pre beauty_salon plural) $(pre beauty_salon singular)" "Color cards Color card" "spelling: Color cards"
  is "$(pre beauty_salon key) $(pre beauty_salon statuses,0,key) $(pre beauty_salon closed_statuses,0)" "colour_cards cancelled cancelled" "spelling: keys never change"
  is "$(pre beauty_salon statuses,0,label) $(pre beauty_salon fields,1,options,1) $(pre beauty_salon fields,0,sensitive)" "Canceled Every 2 weeks true" "spelling: statuses and choices; a private field stays private"
  is "$(pre automotive fields,0,label) $(pre automotive fields,0,key)" "Labor cost labour" "spelling: a field's name, not its key"
  is "$(pre other singular)" "Enquiry from Colour Lane" "spelling: a label an admin wrote is left alone"
fi
is "$(q "select md5(string_agg(t::text, '|' order by id)) from public.crm_record_types t")" "$OWN0" "spelling: no business's own records changed"
q "select public.zella_apply_crm_preset('${B}5')" > /dev/null
is "$(q "select singular || ', ' || plural from public.crm_record_types where business_id = '${B}5'")" "Colour card, Colour notes" "spelling: opening the CRM again doesn't rename a business's own records"
q "insert into public.businesses (id, name, industry_id, timezone) values ('${B}6','Example Second Salon','$SAL','America/New_York'); select public.zella_apply_crm_preset('${B}6')" > /dev/null
is "$(q "select plural from public.crm_record_types where business_id = '${B}6'")" "Color cards" "spelling: a new business starts with US spelling"

if ! zown_now && ! before; then   # production now is never applied to or rolled back here
  o=$("${P[@]}" -f "$F" 2>&1) && is "$(q "select crm_dashboard from public.industry_configurations where industry_id = '$PLU'")" crm "applying again keeps what an admin chose" || bad "third apply: $o"
  # a preset an admin saved since keeps that save; the others go back exactly
  q "update public.industry_crm_presets set config = jsonb_set(config, '{types,0,plural}', '\"Work orders\"') where key = 'automotive'" > /dev/null
  o=$("${P[@]}" -f "$RB" 2>&1) && ok "rolls back" || bad "rollback: $o"
  is "$(pre automotive plural)" "Work orders" "rollback: a preset saved since keeps that save"
  is "$(pre beauty_salon plural)" "Colour cards" "rollback: the others get their labels back"
  q "update public.industry_crm_presets set config = jsonb_set(jsonb_set(config, '{types,0,plural}', '\"Repair orders\"'), '{types,0,fields,0,label}', '\"Labour cost\"') where key = 'automotive'" > /dev/null
  is "$(q "select md5(string_agg(key || config::text, '|' order by key)) from public.industry_crm_presets")" "$PRE0" "rollback: the presets are exactly as before"
  is "$(nfn) $(q "select count(*) from information_schema.columns where column_name = 'crm_dashboard'") $(q "select md5(pg_get_functiondef('public.zella_workspace_navigation(uuid)'::regprocedure))")" "0 0 bd91ba9c832b5ac91080d8d63010149e" "rollback: functions, column and the CRM's read are production's"
  is "$(audits industry.crm_dashboard_set)" 1 "rollback: the audit log keeps every choice"
  o=$("${P[@]}" -f "$RB" 2>&1) && ok "rolls back twice" || bad "second rollback: $o"
  o=$("${P[@]}" -f "$F" 2>&1) && ok "applies again after a rollback" || bad "apply after rollback: $o"
  q "create or replace function public.zella_admin_industry_crm(p_actor uuid, p_industry_id uuid) returns jsonb language sql as 'select null::jsonb'" > /dev/null
  o=$("${P[@]}" -f "$F" 2>&1); grep -q VERSION_MISMATCH <<< "$o" && ok "a changed function stops the file" || bad "guard: $o"
  o=$("${P[@]}" -f "$RB" 2>&1); grep -q ROLLBACK_DRIFT <<< "$o" && ok "and the rollback" || bad "rollback guard: $o"
fi
echo "$fails failed"; [ "$fails" = 0 ]
