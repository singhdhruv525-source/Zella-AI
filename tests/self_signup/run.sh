#!/usr/bin/env bash
# Self sign-up part 1, the database (sql/zella_self_signup.sql; ARCHITECTURE §10.21, D-333), on an ISOLATED copy of
# production's schema (tests/lib/build_live.sh), never production (QA-1). Made up people and businesses only (SEC-4).
# BEFORE=1 runs the same checks against a file that changes nothing, to show they fail without it.
# Checks: the switch off refuses every step; start (once, an existing owner or a staff member of another business may
# start one, a second OPEN one is refused, an admin account is refused, a signed out caller is refused); consent (the
# current text's version and sha256, a changed text refused, all three required kinds move the step on, marketing is
# optional); business (key idempotent, also two at once; a regulated industry refused with INDUSTRY_NEEDS_TEAM; the
# business is self_signup, inactive, and can't be made active before approval); duplicates (normalised name, web
# domain, phone, address, owner's email domain; free email ignored; a live business match is strong; two applicants
# saving the same website at once are both flagged; flags never readable by the applicant); Teach Ava (sections, hash,
# all seven confirmed moves on, services required, size limit); voice (approved voices only); plan (current price
# list, Custom refused, add-ons checked); review (hashes must be current; an edit after it marks it stale); the state
# machine never skips or goes back; isolation (another applicant can't read, change or advance someone else's draft,
# and a refusal never says whether another id exists; owner and staff roles elsewhere stay separate); the email check
# (true or false only, server only, limited per IP and per email, audited with a hash only); rate limits; anon refused;
# the rollback is exact, refuses while applications exist, twice, applies again; drift refused.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zss_run_$$}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zss_live_tpl}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists \"$DB\"" > /dev/null 2>&1' EXIT
# sql/zella_self_signup.sql is applied (sql/MANIFEST): the copy is production just before it, so the file
# still applies, rolls back and applies again here; no later file is in it.
"$REPO/tests/lib/build_live.sh" "$DB" --until zella_self_signup > /dev/null || { echo "FAIL build"; exit 1; }
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1"; }
F="$REPO/sql/zella_self_signup.sql"; RB="$REPO/sql/rollback/zella_self_signup_rollback.sql"
if [ "${BEFORE:-}" = 1 ]; then T=$(mktemp); printf 'begin;\ncommit;\n' > "$T"; F="$T"; RB="$T"; fi
# as <user> <sql>: runs as that signed in user (authenticated), answers the result or the error code only
as() { "${P[@]}" -c "set client_min_messages = warning" -c "begin" \
  -c "select set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated')::text, true)" \
  -c "set local role authenticated" -c "$2" -c "commit" 2>&1 | pick; }
# the error code when there is one, otherwise the last line of the answer
pick() { local o; o=$(cat); if grep -q 'ERROR:' <<< "$o"; then grep -m1 'ERROR:' <<< "$o" | sed -E 's/^.*ERROR: +([A-Z_]+)([: ].*)?$/\1/; s/^.*ERROR: +(.*)$/\1/'; else grep -v '^$' <<< "$o" | tail -1; fi; }
anon() { "${P[@]}" -c "begin" -c "set local role anon" -c "$1" -c "commit" 2>&1 | sed -E 's/^.*ERROR: +(.*)/\1/' | tail -1; }
srv() { "${P[@]}" -c "set client_min_messages = warning" -c "begin" -c "set local role service_role" -c "$1" -c "commit" 2>&1 | pick; }

U=5e000000-0000-0000-0000-0000000000
A1=${U}a1; A2=${U}a2; A3=${U}a3; OW=${U}b1; ST=${U}b2; ADM=${U}c1; AD2=${U}c2
L=5e000000-0000-0000-0000-0000000001b0; S2=5e000000-0000-0000-0000-0000000001b1; S3=5e000000-0000-0000-0000-0000000001b2
IND=$(q "select id from public.industries where slug = 'plumbing'"); REG=$(q "select id from public.industries where slug = 'dental'")
q "insert into auth.users (id, email, invited_at) values ('$A1','alex@examplepipe.test',now()), ('$A2','sam@gmail.com',now()), ('$A3','jo@samepipe.test',now()),
     ('$OW','owner@liveplumb.test',now()), ('$ST','staff@liveplumb.test',now()), ('$ADM','admin@zella.test',now()), ('$AD2','ops@zella.test',now());
   insert into public.platform_admins (user_id, role, is_active) values ('$ADM','read_only_admin',true);
   insert into public.platform_role_permissions (role, permission) values ('read_only_admin','businesses.view') on conflict do nothing;
   insert into public.businesses (id, name, industry_id, onboarding_status, is_active, phone, website, address_line_1, city, state, postal_code, timezone)
     values ('$L', 'Live Plumb LLC', '$IND', 'active', true, '+1 512 555 0177', 'https://www.liveplumb.test/contact', '12 Main Street', 'Austin', 'TX', '78701', 'America/Chicago'),
            ('$S2', 'Second Shop', '$IND', 'active', true, '+15125550188', 'secondshop.test', '9 Elm Road', 'Austin', 'TX', '78702', 'America/Chicago'),
            ('$S3', 'Domain Co', '$IND', 'active', true, null, 'https://samepipe.test', null, null, null, null, 'America/Chicago');
   insert into public.business_members (business_id, user_id, role, status) values ('$L','$OW','owner','active'), ('$S2','$ST','staff','active');
   insert into public.legal_documents (kind, version, title, body, status) values ('terms', '1.0-draft', 'Terms', 'Made up terms for tests.', 'draft');
   update public.platform_settings set value = value || '[{\"id\": \"v-katie\", \"name\": \"Katie\", \"gender\": \"female\", \"language\": \"en\", \"provider\": \"cartesia\"}]'::jsonb where key = 'voice_tts_choices'" > /dev/null || { echo "FAIL fixtures"; exit 1; }

"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || { bad "applies: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again" || bad "second apply"
sw=$(q "select coalesce((select value::text from public.platform_settings where key = 'self_signup_live'), 'none') || (select count(*) from public.live_switch_catalog where key = 'self_signup_live')")
[ "$sw" = "false1" ] && ok "the switch is listed and off" || bad "switch: $sw"
r=$(as "$A1" "select public.zella_signup_start()"); [ "$r" = "SELF_SIGNUP_OFF" ] && ok "switch off: start refused" || bad "switch off: $r"
q "update public.platform_settings set value = 'true'::jsonb where key = 'self_signup_live'" > /dev/null

# start
r=$(anon "select public.zella_signup_start()"); [[ "$r" == *"permission denied"* ]] && ok "anon can't start" || bad "anon: $r"
r=$(as "$A1" "select public.zella_signup_start() ->> 'existing'"); [ "$r" = "false" ] && ok "start makes an application" || bad "start: $r"
r=$(as "$A1" "select public.zella_signup_start() ->> 'existing'"); [ "$r" = "true" ] && ok "start again answers the same one" || bad "start again: $r"
[ "$(q "select count(*) from public.signup_applications where user_id = '$A1'")" = "1" ] && ok "one application" || bad "count"
r=$(as "$ADM" "select public.zella_signup_start()"); [ "$r" = "ADMIN_ACCOUNT" ] && ok "an admin account can't sign up a business" || bad "admin: $r"
r=$(as "$OW" "select public.zella_signup_start() ->> 'existing'"); [ "$r" = "false" ] && ok "an owner of another business may add another business" || bad "owner: $r"
r=$(as "$ST" "select public.zella_signup_start() ->> 'existing'"); [ "$r" = "false" ] && ok "a staff member of another business may sign up their own" || bad "staff: $r"
r=$(q "insert into public.signup_applications (user_id) values ('$OW')" 2>&1); [[ "$r" == *signup_applications_one_open* ]] && ok "a second OPEN application is refused by the constraint" || bad "second open: $r"
r=$(q "update public.signup_applications set status = 'live' where user_id = '$OW'; insert into public.signup_applications (user_id) values ('$OW'); select count(*) from public.signup_applications where user_id = '$OW'" 2>&1)
[ "$r" = "2" ] && ok "a live one doesn't count: a new one may open" || bad "after live: $r"
q "delete from public.signup_applications where user_id = '$OW' and status = 'started'; update public.signup_applications set status = 'started' where user_id = '$OW'" > /dev/null

# consent
sha() { q "select encode(sha256(convert_to($1, 'UTF8')), 'hex')"; }
TV=$(q "select public.zella_legal_current('terms') ->> 'version'"); TH=$(sha "public.zella_legal_current('terms') ->> 'body'")
PV=$(q "select public.zella_legal_current('privacy') ->> 'version'"); PH=$(sha "public.zella_legal_current('privacy') ->> 'body'")
CV=$(q "select value ->> 'version' from public.platform_settings where key = 'signup_calls_consent'"); CH=$(sha "(select value ->> 'text' from public.platform_settings where key = 'signup_calls_consent')")
r=$(as "$A1" "select public.zella_signup_business_save('{\"name\":\"X\"}', gen_random_uuid())"); [ "$r" = "STEP_NOT_READY" ] && ok "business before consent: refused" || bad "skip: $r"
r=$(as "$A1" "select public.zella_signup_consent('terms', '$TV', 'deadbeef')"); [ "$r" = "CONSENT_CHANGED" ] && ok "a consent to another text is refused" || bad "changed: $r"
r=$(as "$A1" "select public.zella_signup_consent('terms', '$TV', '$TH') ->> 'status'"); [ "$r" = "started" ] && ok "terms recorded, step not done yet" || bad "terms: $r"
as "$A1" "select public.zella_signup_consent('privacy', '$PV', '$PH')" > /dev/null
r=$(as "$A1" "select public.zella_signup_consent('calls', '$CV', '$CH') ->> 'status'"); [ "$r" = "consented" ] && ok "terms, privacy and calls: consented" || bad "consented: $r"
r=$(as "$A1" "select public.zella_signup_consent('marketing', null, null, false) -> 'consents' -> 'marketing' ->> 'on'"); [ "$r" = "false" ] && ok "marketing is optional, off" || bad "marketing: $r"
r=$(q "select (consents -> 'terms' ->> 'sha256') = '$TH' and consents -> 'terms' ? 'at' from public.signup_applications where user_id = '$A1'"); [ "$r" = "t" ] && ok "the version, sha256 and time are saved" || bad "consent record: $r"
for u in $A2 $A3 $OW $ST; do as "$u" "select public.zella_signup_start(); select public.zella_signup_consent('terms', '$TV', '$TH'); select public.zella_signup_consent('privacy', '$PV', '$PH'); select public.zella_signup_consent('calls', '$CV', '$CH')" > /dev/null; done

# business
K1=5e000000-0000-0000-0000-00000000aa01
B='{"name":"Example Pipe Pros","industry_id":"'$IND'","website":"examplepipepros.test","phone":"(512) 555-0142","address_line_1":"100 Example Street","city":"Austin","state":"TX","postal_code":"78701","timezone":"America/Chicago"}'
r=$(as "$A1" "select public.zella_signup_business_save('{\"name\":\"Tooth Co\",\"industry_id\":\"$REG\"}', '$K1')"); [ "$r" = "INDUSTRY_NEEDS_TEAM" ] && ok "a regulated industry is refused (BIZ-8)" || bad "regulated: $r"
r=$(as "$A1" "select public.zella_signup_business_save('$B', null)"); [ "$r" = "KEY_REQUIRED" ] && ok "a key is required" || bad "key: $r"
big=$(python3 -c "print('x'*9000)"); r=$(as "$A1" "select public.zella_signup_business_save(jsonb_build_object('name','a','pad','$big'), '$K1')"); [ "$r" = "TOO_LARGE" ] && ok "a large payload is refused" || bad "size: $r"
b1=$(as "$A1" "select public.zella_signup_business_save('$B', '$K1') ->> 'business_id'")
b1b=$(as "$A1" "select public.zella_signup_business_save('$B', '$K1') ->> 'business_id'")
[ -n "$b1" ] && [ "$b1" = "$b1b" ] && [ "$(q "select count(*) from public.businesses where name = 'Example Pipe Pros'")" = "1" ] && ok "the same key twice: one business" || bad "idempotent: $b1 $b1b"
r=$(q "select origin || is_active::text || onboarding_status from public.businesses where id = '$b1'"); [ "$r" = "self_signupfalsebusiness_info" ] && ok "the business is self_signup and inactive" || bad "business: $r"
r=$(q "update public.businesses set is_active = true where id = '$b1'" 2>&1); [[ "$r" == *SIGNUP_NOT_APPROVED* ]] && ok "it can't be made active before approval" || bad "live guard: $r"
r=$(q "update public.businesses set onboarding_status = 'active' where id = '$b1'" 2>&1); [[ "$r" == *SIGNUP_NOT_APPROVED* ]] && ok "or live" || bad "live guard 2: $r"
r=$(q "update public.businesses set is_active = false where id = '$L'; update public.businesses set is_active = true where id = '$L'; select 'ok'" 2>&1); [ "$r" = "ok" ] && ok "a team business is not affected" || bad "team: $r"
r=$(as "$A1" "select public.zella_signup_status() -> 'application' ->> 'status'"); [ "$r" = "business_saved" ] && ok "status: business_saved" || bad "status: $r"
r=$(as "$A1" "select public.zella_signup_status() -> 'application' ->> 'locations'"); [ "$r" = "one" ] && ok "locations: one when not given" || bad "locations default: $r"
r=$(as "$A1" "select public.zella_signup_business_save(jsonb_set('$B'::jsonb, '{locations}', '\"many\"'), '$K1')"); [ "$r" = "BAD_LOCATIONS" ] && ok "locations: one or several only" || bad "locations bad: $r"
as "$A1" "select public.zella_signup_business_save(jsonb_set('$B'::jsonb, '{locations}', '\"several\"'), '$K1')" > /dev/null
r=$(as "$A1" "select public.zella_signup_status() -> 'application' ->> 'locations'"); [ "$r" = "several" ] && ok "locations: several is kept" || bad "locations: $r"
[ "$(q "select count(*) from public.business_members where business_id = '$b1'")" = "0" ] && ok "no membership before approval (no CRM access)" || bad "membership"

# duplicates
B3='{"name":"Same Pipe, Inc.","industry_id":"'$IND'","website":"http://www.LIVEPLUMB.test/about","phone":"512-555-0177","address_line_1":"12 Main St","city":"Austin","state":"TX","postal_code":"78701-1234"}'
as "$A3" "select public.zella_signup_business_save('$B3', '5e000000-0000-0000-0000-00000000aa03')" > /dev/null
r=$(q "select risk_flags -> 'strong' from public.signup_applications where user_id = '$A3'"); [ "$r" = "true" ] && ok "website, phone and address of a live business: strong" || bad "strong: $r"
r=$(q "select (select string_agg(x, '+' order by x) from jsonb_array_elements_text(e -> 'matched') x) from public.signup_applications s, jsonb_array_elements(s.risk_flags -> 'matches') e where s.user_id = '$A3' and e ->> 'id' = '$L'")
[ "$r" = "address+phone+website" ] && ok "normalised matches: website, phone (last 10 digits), address (Street = St, ZIP+4)" || bad "matches: $r"
r=$(q "select e -> 'matched' ->> 0 from public.signup_applications s, jsonb_array_elements(s.risk_flags -> 'matches') e where s.user_id = '$A3' and e ->> 'id' = '$S3'")
[ "$r" = "email_domain" ] && ok "the owner's email domain matches a business website" || bad "email domain: $r"
q "update public.businesses set name = 'Live Plumb' where id = '$L'" > /dev/null
B2='{"name":"live plumb llc","industry_id":"'$IND'"}'
as "$A2" "select public.zella_signup_business_save('$B2', '5e000000-0000-0000-0000-00000000aa02')" > /dev/null
r=$(q "select e ->> 'level' from public.signup_applications s, jsonb_array_elements(s.risk_flags -> 'matches') e where s.user_id = '$A2' and e ->> 'id' = '$L'"); [ "$r" = "low" ] && ok "a name alone (suffix ignored) is a low flag" || bad "name: $r"
r=$(q "select coalesce(email_domain, 'none') || (risk_flags ->> 'free_email') from public.signup_applications where user_id = '$A2'"); [ "$r" = "nonetrue" ] && ok "a free email domain is ignored" || bad "free: $r"
r=$(as "$A3" "select risk_flags from public.signup_applications"); [[ "$r" == *"permission denied"* ]] && ok "the applicant can't read risk_flags" || bad "flags readable: $r"
r=$(as "$A3" "select public.zella_signup_status()::text ~ '(risk|strong|matches|$L)'"); [ "$r" = "f" ] && ok "status never shows other businesses or flags" || bad "status leak: $r"
r=$(q "select risk_flags -> 'existing_owner_of' ->> 0 from public.signup_applications where user_id = '$OW'")
as "$OW" "select public.zella_signup_business_save('{\"name\":\"Owner Two\",\"industry_id\":\"$IND\"}', '5e000000-0000-0000-0000-00000000aa04')" > /dev/null
as "$ST" "select public.zella_signup_business_save('{\"name\":\"Staff Own\",\"industry_id\":\"$IND\"}', '5e000000-0000-0000-0000-00000000aa05')" > /dev/null
r=$(q "select (select risk_flags -> 'existing_owner_of' ->> 0 from public.signup_applications where user_id = '$OW') || ',' || (select risk_flags -> 'staff_at' ->> 0 from public.signup_applications where user_id = '$ST')")
[ "$r" = "$L,$S2" ] && ok "flags: already owns / staff at, for the reviewer" || bad "roles: $r"
r=$(q "select count(*) from public.business_members where user_id in ('$OW','$ST')"); [ "$r" = "2" ] && ok "roles stay separate: no new membership anywhere" || bad "members: $r"
nb=$(q "select business_id from public.signup_applications where user_id = '$ST'")
r=$(as "$ST" "select count(*) from public.businesses where id = '$nb'"); r2=$(as "$ST" "select public.zella_is_member('$nb')")
[ "$r" = "0" ] && [ "$r2" = "f" ] && ok "a staff member gets no member access to their new draft through the old role" || bad "staff reach: $r $r2"
# two applicants saving the same website at once are both flagged
q "insert into auth.users (id, email) values ('${U}d1','p1@x1.test'), ('${U}d2','p2@x2.test')" > /dev/null
for u in ${U}d1 ${U}d2; do as "$u" "select public.zella_signup_start(); select public.zella_signup_consent('terms', '$TV', '$TH'); select public.zella_signup_consent('privacy', '$PV', '$PH'); select public.zella_signup_consent('calls', '$CV', '$CH')" > /dev/null; done
as "${U}d1" "select public.zella_signup_business_save('{\"name\":\"Twin A\",\"industry_id\":\"$IND\",\"website\":\"twinsite.test\"}', '5e000000-0000-0000-0000-00000000ab01')" > /dev/null &
as "${U}d2" "select public.zella_signup_business_save('{\"name\":\"Twin B\",\"industry_id\":\"$IND\",\"website\":\"www.twinsite.test\"}', '5e000000-0000-0000-0000-00000000ab02')" > /dev/null &
wait
r=$(q "select count(*) from public.signup_applications s where s.user_id in ('${U}d1','${U}d2') and exists (select 1 from jsonb_array_elements(s.risk_flags -> 'matches') e where e ->> 'kind' = 'application' and e -> 'matched' ? 'website')")
[ "$r" = "2" ] && ok "two saves of the same website at once: both flagged" || bad "concurrent flags: $r"
# CodeAnt on #914 (:328): an application busy in another step (its row locked) is still flagged against a new match,
# never skipped
q "insert into auth.users (id, email) values ('${U}d3','p3@x3.test'), ('${U}d4','p4@x4.test')" > /dev/null
for u in ${U}d3 ${U}d4; do as "$u" "select public.zella_signup_start(); select public.zella_signup_consent('terms', '$TV', '$TH'); select public.zella_signup_consent('privacy', '$PV', '$PH'); select public.zella_signup_consent('calls', '$CV', '$CH')" > /dev/null; done
as "${U}d3" "select public.zella_signup_business_save('{\"name\":\"Busy Shop\",\"industry_id\":\"$IND\",\"website\":\"busyshop.test\"}', '5e000000-0000-0000-0000-00000000ab03')" > /dev/null
"${P[@]}" -c "begin" -c "select id from public.signup_applications where user_id = '${U}d3' for update" -c "select pg_sleep(2)" -c "commit" > /dev/null 2>&1 &
sleep 0.5
as "${U}d4" "select public.zella_signup_business_save('{\"name\":\"Busy Twin\",\"industry_id\":\"$IND\",\"website\":\"https://busyshop.test/\"}', '5e000000-0000-0000-0000-00000000ab04')" > /dev/null
wait
r=$(q "select count(*) from public.signup_applications s where s.user_id in ('${U}d3','${U}d4') and exists (select 1 from jsonb_array_elements(s.risk_flags -> 'matches') e where e ->> 'kind' = 'application' and e -> 'matched' ? 'website')")
[ "$r" = "2" ] && ok "an application busy in another step is still flagged (not skipped)" || bad "busy flag: $r"
# cross kind (one website, the other the owner's email domain) at once: both flagged
q "insert into auth.users (id, email) values ('${U}d5','p5@crossdom.test'), ('${U}d6','p6@x6.test')" > /dev/null
for u in ${U}d5 ${U}d6; do as "$u" "select public.zella_signup_start(); select public.zella_signup_consent('terms', '$TV', '$TH'); select public.zella_signup_consent('privacy', '$PV', '$PH'); select public.zella_signup_consent('calls', '$CV', '$CH')" > /dev/null; done
as "${U}d5" "select public.zella_signup_business_save('{\"name\":\"Cross One\",\"industry_id\":\"$IND\"}', '5e000000-0000-0000-0000-00000000ab05')" > /dev/null &
as "${U}d6" "select public.zella_signup_business_save('{\"name\":\"Cross Two\",\"industry_id\":\"$IND\",\"website\":\"crossdom.test\"}', '5e000000-0000-0000-0000-00000000ab06')" > /dev/null &
wait
r=$(q "select count(*) from public.signup_applications s where s.user_id in ('${U}d5','${U}d6') and exists (select 1 from jsonb_array_elements(s.risk_flags -> 'matches') e where e ->> 'kind' = 'application')")
[ "$r" = "2" ] && ok "website against email domain at once: both flagged" || bad "cross flag: $r"

# CodeAnt on #914: the live guard also covers INSERT; a creation key another business used is refused; the owner's
# email domain against another applicant's website is matched in both directions
r=$(q "insert into public.businesses (name, industry_id, origin, is_active, onboarding_status, timezone) values ('Sneaky Insert', '$IND', 'self_signup', true, 'active', 'America/Chicago')" 2>&1)
[[ "$r" == *SIGNUP_NOT_APPROVED* ]] && ok "an INSERT of an active self sign-up business is refused too" || bad "insert guard: $r"
r=$(q "insert into public.businesses (name, industry_id, origin, is_active, onboarding_status, timezone) values ('Draft Insert', '$IND', 'self_signup', false, 'business_info', 'America/Chicago'); select 'ok'" 2>&1)
[ "$r" = "ok" ] && ok "an INSERT of an inactive self sign-up draft is allowed" || bad "insert draft: $r"
KT=5e000000-0000-0000-0000-00000000ac01
tb=$(q "select public.zella_create_business_draft(jsonb_build_object('name','Team Draft Co','industry_id','$IND','timezone','America/Chicago'), '$KT') ->> 'business_id'" 2>&1 | tail -1)
q "insert into auth.users (id, email) values ('${U}e1','kim@keyreuse.test')" > /dev/null
as "${U}e1" "select public.zella_signup_start(); select public.zella_signup_consent('terms', '$TV', '$TH'); select public.zella_signup_consent('privacy', '$PV', '$PH'); select public.zella_signup_consent('calls', '$CV', '$CH')" > /dev/null
r=$(as "${U}e1" "select public.zella_signup_business_save('{\"name\":\"Key Reuse\",\"industry_id\":\"$IND\"}', '$KT')")
r2=$(q "select origin from public.businesses where id = '$tb'"); r3=$(q "select coalesce(business_id::text, 'none') from public.signup_applications where user_id = '${U}e1'")
[ "$r" = "KEY_USED" ] && [ "$r2" = "team" ] && [ "$r3" = "none" ] && ok "a key a team draft used is refused; the team draft stays team" || bad "key reuse: $r $r2 $r3"
q "insert into auth.users (id, email) values ('${U}f1','pat@revdomain.test'), ('${U}f2','lee@othershop.test')" > /dev/null
for u in ${U}f1 ${U}f2; do as "$u" "select public.zella_signup_start(); select public.zella_signup_consent('terms', '$TV', '$TH'); select public.zella_signup_consent('privacy', '$PV', '$PH'); select public.zella_signup_consent('calls', '$CV', '$CH')" > /dev/null; done
as "${U}f1" "select public.zella_signup_business_save('{\"name\":\"Rev One\",\"industry_id\":\"$IND\"}', '5e000000-0000-0000-0000-00000000ad01')" > /dev/null
as "${U}f2" "select public.zella_signup_business_save('{\"name\":\"Rev Two\",\"industry_id\":\"$IND\",\"website\":\"https://revdomain.test\"}', '5e000000-0000-0000-0000-00000000ad02')" > /dev/null
r=$(q "select count(*) from public.signup_applications s, jsonb_array_elements(s.risk_flags -> 'matches') e where s.user_id = '${U}f2' and e ->> 'kind' = 'application' and e -> 'matched' ? 'email_domain'")
r2=$(q "select count(*) from public.signup_applications s, jsonb_array_elements(s.risk_flags -> 'matches') e where s.user_id = '${U}f1' and e ->> 'kind' = 'application' and e -> 'matched' ? 'email_domain'")
[ "$r" = "1" ] && [ "$r2" = "1" ] && ok "a website matching another applicant's email domain is flagged both ways" || bad "reverse domain: $r $r2"

# isolation
r=$(as "$A2" "select count(*) from public.signup_applications"); [ "$r" = "1" ] && ok "an applicant reads only their own row" || bad "rls: $r"
r=$(as "$A2" "update public.signup_applications set status = 'reviewed' where user_id = '$A1'"); [[ "$r" == *"permission denied"* ]] && ok "and can't write anyone's" || bad "write: $r"
r=$(as "$A2" "select count(*) from public.businesses where id = '$b1'"); [ "$r" = "0" ] && ok "nor read another applicant's business" || bad "biz read: $r"
r=$(as "$A2" "select count(*) from public.signup_applications where business_id = '$b1'"); r2=$(as "$A2" "select count(*) from public.signup_applications where business_id = gen_random_uuid()")
[ "$r" = "$r2" ] && [ "$r" = "0" ] && ok "a guessed id answers the same as a made up one (no existence leak)" || bad "leak: $r $r2"
r=$(as "$ADM" "select count(*) > 3 from public.signup_applications"); [ "$r" = "t" ] && ok "an admin with businesses.view reads all" || bad "admin read: $r"
r=$(as "$ADM" "select risk_flags from public.signup_applications limit 1"); [[ "$r" == *"permission denied"* ]] && ok "risk_flags only through server code (the later admin review)" || bad "admin flags: $r"

# Teach Ava
r=$(as "$A1" "select public.zella_signup_voice_save('v-katie', array['en'], 'Ava', null)"); [ "$r" = "STEP_NOT_READY" ] && ok "voice before Teach Ava: refused" || bad "voice skip: $r"
r=$(as "$A1" "select public.zella_signup_teach_save('services', '{\"items\":[]}', true)"); [ "$r" = "SERVICES_REQUIRED" ] && ok "services need at least one" || bad "services: $r"
r=$(as "$A1" "select public.zella_signup_teach_save('weather', '{}', true)"); [ "$r" = "BAD_SECTION" ] && ok "an unknown section is refused" || bad "section: $r"
r=$(as "$A1" "select public.zella_signup_teach_save('questions', jsonb_build_object('pad', repeat('x', 40000)), true)"); [ "$r" = "TOO_LARGE" ] && ok "a large section is refused" || bad "teach size: $r"
as "$A1" "select public.zella_signup_teach_save('services', '{\"items\":[{\"name\":\"Drain cleaning\",\"price\":\"From \$149\"}]}', true)" > /dev/null
for s in hours service_area questions emergencies transfers; do as "$A1" "select public.zella_signup_teach_save('$s', '{\"items\":[]}', true)" > /dev/null; done
r=$(as "$A1" "select public.zella_signup_status() -> 'application' ->> 'status'"); [ "$r" = "business_saved" ] && ok "six of seven confirmed: not done" || bad "six: $r"
r=$(as "$A1" "select public.zella_signup_teach_save('never_say', '{\"items\":[\"Never quote a final price\"]}', true) ->> 'status'"); [ "$r" = "teach_saved" ] && ok "all seven confirmed: teach_saved" || bad "seven: $r"

# voice, plan, review
r=$(as "$A1" "select public.zella_signup_voice_save('not-a-voice', array['en'], 'Ava', null)"); [ "$r" = "VOICE_NOT_APPROVED" ] && ok "only approved voices" || bad "voice: $r"
r=$(as "$A1" "select public.zella_signup_voice_save('v-katie', array['en','fr'], 'Ava', null)"); [ "$r" = "BAD_LANGUAGES" ] && ok "English and Spanish only" || bad "langs: $r"
r=$(as "$A1" "select public.zella_signup_voice_save('v-katie', array['en'], '   ', null)"); [ "$r" = "RECEPTIONIST_NAME_REQUIRED" ] && ok "the receptionist needs a name" || bad "name: $r"
r=$(as "$A1" "select public.zella_signup_voice_save('v-katie', array['en'], repeat('a', 41), null)"); [ "$r" = "RECEPTIONIST_NAME_REQUIRED" ] && ok "a name of 41 characters is refused" || bad "name 41: $r"
r=$(as "$A1" "select public.zella_signup_voice_save('v-katie', array['en'], 'Ava', repeat('g', 301))"); [ "$r" = "GREETING_TOO_LONG" ] && ok "a greeting over 300 characters is refused" || bad "greeting: $r"
r=$(as "$A1" "select public.zella_signup_voice_save('v-katie', array['en','es'], ' Rosa ', 'Thanks for calling Example Pipe Pros, this is Rosa.') ->> 'status'"); [ "$r" = "receptionist_saved" ] && ok "voice saved" || bad "voice save: $r"
r=$(as "$A1" "select (public.zella_signup_status() -> 'application' -> 'voice' ->> 'receptionist_name') || '|' || (public.zella_signup_status() -> 'application' -> 'voice' ->> 'greeting')"); [ "$r" = "Rosa|Thanks for calling Example Pipe Pros, this is Rosa." ] && ok "the name and greeting are kept in the draft" || bad "kept: $r"
r=$(as "$A1" "select public.zella_signup_plan_choose('custom', 'monthly', null)"); [ "$r" = "PLAN_NOT_OFFERED" ] && ok "Custom: talk to Zella Voice" || bad "custom: $r"
r=$(as "$A1" "select public.zella_signup_plan_choose('nova', 'monthly', array['minutes_250'])"); [ "$r" = "ADDON_NOT_OFFERED" ] && ok "a pack isn't a sign-up add-on" || bad "pack: $r"
r=$(as "$A1" "select public.zella_signup_plan_choose('nova', 'monthly', array['call_recordings'])"); [ "$r" = "ADDON_NOT_OFFERED" ] && ok "an included add-on isn't sold again" || bad "included: $r"
r=$(as "$A1" "select public.zella_signup_plan_choose('nova', 'yearly', array['call_intelligence']) -> 'plan' ->> 'catalog_version'")
[ "$r" = "$(q "select version from public.pricing_catalog_versions where is_current")" ] && ok "the plan is checked against the current price list" || bad "plan: $r"
r=$(as "$A1" "select public.zella_signup_review_confirm('{\"business\":\"x\"}')"); [ "$r" = "REVIEW_CHANGED" ] && ok "a review of old content is refused" || bad "review stale: $r"
r=$(as "$A1" "select public.zella_signup_review_confirm(public.zella_signup_status() -> 'hashes') ->> 'status'"); [ "$r" = "reviewed" ] && ok "reviewed" || bad "review: $r"
r=$(as "$A1" "select public.zella_signup_teach_save('hours', '{\"items\":[\"Mon to Fri 8 AM to 6 PM\"]}', true) ->> 'status'")
r2=$(as "$A1" "select public.zella_signup_status() -> 'application' ->> 'review_stale'")
[ "$r" = "reviewed" ] && [ "$r2" = "true" ] && ok "an edit never moves back, and marks the review stale" || bad "back: $r $r2"
q "update public.signup_applications set status = 'paid' where user_id = '$A1'" > /dev/null
r=$(as "$A1" "select public.zella_signup_plan_choose('apex', 'monthly', null)"); [ "$r" = "STEP_CLOSED" ] && ok "after payment the plan is closed (Billing changes it)" || bad "closed: $r"
r=$(as "$A1" "select public.zella_signup_review_confirm(public.zella_signup_status() -> 'hashes')"); [ "$r" = "STEP_CLOSED" ] && ok "after payment the review is closed" || bad "review closed: $r"
# D-339: after payment, until approval, the owner can still edit the business, Teach Ava, the voice and the consents
for st in paid checklist_done changes_requested; do
  q "update public.signup_applications set status = '$st' where user_id = '$A1'" > /dev/null
  r=$(as "$A1" "select public.zella_signup_teach_save('hours', '{\"items\":[\"Mon to Sat 8 AM to 6 PM\"]}', true) ->> 'status'")
  r2=$(as "$A1" "select public.zella_signup_voice_save('v-katie', array['en'], 'Rosa', 'Thanks for calling, this is Rosa.') ->> 'status'")
  r3=$(as "$A1" "select public.zella_signup_status() -> 'application' -> 'voice' ->> 'greeting'")
  [ "$r" = "$st" ] && [ "$r2" = "$st" ] && [ "$r3" = "Thanks for calling, this is Rosa." ] && ok "$st: Teach Ava and the voice still save, the status stays" || bad "edit $st: $r $r2 $r3"
  r=$(as "$A1" "select public.zella_signup_plan_choose('apex', 'monthly', null)"); [ "$r" = "STEP_CLOSED" ] && ok "$st: the plan stays closed" || bad "plan $st: $r"
done
r=$(as "$A1" "select public.zella_signup_business_save('$B', gen_random_uuid()) ->> 'status'")
[ "$r" = "changes_requested" ] && ok "changes requested: the business still saves" || bad "business after: $r"
q "update public.signup_applications set status = 'submitted' where user_id = '$A1'" > /dev/null
r=$(as "$A1" "select public.zella_signup_teach_save('hours', '{\"items\":[]}', true)"); r2=$(as "$A1" "select public.zella_signup_voice_save('v-katie', array['en'], 'Ava', null)")
[ "$r" = "UNDER_REVIEW" ] && [ "$r2" = "UNDER_REVIEW" ] && ok "while under review nothing changes" || bad "under review: $r $r2"
r=$(as "$A1" "select public.zella_signup_status() -> 'application' ->> 'status'"); [ "$r" = "submitted" ] && ok "under review: the status still reads" || bad "status read: $r"
q "update public.signup_applications set status = 'paid' where user_id = '$A1'" > /dev/null

# the email check
r=$(anon "select public.zella_signup_email_exists('alex@examplepipe.test', '1.2.3.4')"); [[ "$r" == *"permission denied"* ]] && ok "the email check is server only (the edge function checks the bot token)" || bad "anon email: $r"
r=$(srv "select public.zella_signup_email_exists('ALEX@examplepipe.test ', '9.9.9.1')"); [ "$r" = "t" ] && ok "an existing email: true" || bad "exists: $r"
r=$(srv "select public.zella_signup_email_exists('nobody@examplepipe.test', '9.9.9.1')"); [ "$r" = "f" ] && ok "a new email: false" || bad "new: $r"
r=$(q "select pg_get_function_result('public.zella_signup_email_exists(text,text)'::regprocedure)"); [ "$r" = "boolean" ] && ok "it answers a boolean only" || bad "type: $r"
r=$(q "select count(*) from public.audit_logs where action = 'signup.email_check' and new_data::text like '%examplepipe%'"); r2=$(q "select count(*) from public.audit_logs where action = 'signup.email_check' and length(new_data ->> 'email_sha256') = 64")
[ "$r" = "0" ] && [ "$r2" = "2" ] && ok "each lookup is audited with the email's sha256 only" || bad "audit: $r $r2"
for i in $(seq 1 9); do srv "select public.zella_signup_email_exists('n$i@x.test', '9.9.9.2')" > /dev/null; done
r=$(srv "select public.zella_signup_email_exists('n10@x.test', '9.9.9.2')"); r2=$(srv "select public.zella_signup_email_exists('n11@x.test', '9.9.9.2')")
[ "$r" = "f" ] && [ "$r2" = "RATE_LIMITED" ] && ok "10 a minute per IP" || bad "ip limit: $r $r2"
for i in $(seq 1 20); do srv "select public.zella_signup_email_exists('same@x.test', '10.0.0.$i')" > /dev/null; done
r=$(srv "select public.zella_signup_email_exists('same@x.test', '10.0.1.1')"); [ "$r" = "RATE_LIMITED" ] && ok "20 a day per email" || bad "email limit: $r"
r=$(as "$A2" "select public.zella_signup_status()"); for i in $(seq 1 31); do as "$A2" "select public.zella_signup_teach_save('hours', '{}', false)" > /dev/null; done
r=$(as "$A2" "select public.zella_signup_teach_save('hours', '{}', false)"); [ "$r" = "RATE_LIMITED" ] && ok "30 actions a minute per user" || bad "user limit: $r"

# rollback
r=$("${P[@]}" -f "$RB" 2>&1); [[ "$r" == *ROLLBACK_SWITCH_ON* || "$r" == *ROLLBACK_IN_USE* ]] && ok "rollback refuses while in use" || bad "rollback in use: $r"
q "update public.platform_settings set value = 'false'::jsonb where key = 'self_signup_live'" > /dev/null
r=$("${P[@]}" -f "$RB" 2>&1); [[ "$r" == *ROLLBACK_IN_USE* ]] && ok "and while applications exist (kept, DB-4)" || bad "rollback apps: $r"
before=$(q "select count(*) from pg_proc where proname like 'zella\_signup\_%'")
fresh=zss_rb_$$; "${P[@]}" -c "select 1" > /dev/null
"$REPO/tests/lib/build_live.sh" "$fresh" --until zella_self_signup > /dev/null || { echo "FAIL build (unused copy)"; exit 1; }
PF=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$fresh")
shape() { "${PF[@]}" -c "select md5(string_agg(x, ',' order by x)) from (select a.attname || format_type(a.atttypid, a.atttypmod) x from pg_attribute a where a.attrelid = 'public.businesses'::regclass and a.attnum > 0 and not a.attisdropped union all select tgname from pg_trigger where tgrelid = 'public.businesses'::regclass union all select conname from pg_constraint where conrelid = 'public.businesses'::regclass union all select key from public.platform_settings union all select key from public.live_switch_catalog union all select p.oid::regprocedure::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' union all select attname || coalesce(array_to_string(attacl, ','), '') from pg_attribute where attrelid = 'public.businesses'::regclass and attnum > 0 and not attisdropped) s"; }
s0=$(shape)
"${PF[@]}" -f "$F" > /dev/null 2>&1 && "${PF[@]}" -f "$RB" > /dev/null 2>&1 && "${PF[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs twice on an unused copy" || bad "rollback twice"
[ "$(shape)" = "$s0" ] && ok "the rollback restores exactly (columns, triggers, grants, settings, functions)" || bad "rollback not exact"
"${PF[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again after the rollback" || bad "reapply"
"${PF[@]}" -c "create or replace function public.zella_signup_rank(p text) returns integer language sql immutable as \$x\$ select 1 \$x\$" > /dev/null
r=$("${PF[@]}" -f "$F" 2>&1); [[ "$r" == *VERSION_MISMATCH* ]] && ok "a changed function stops the file" || bad "drift: $r"
r=$("${PF[@]}" -f "$RB" 2>&1); [[ "$r" == *ROLLBACK_DRIFT* ]] && ok "and the rollback" || bad "rollback drift: $r"
psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists $fresh" > /dev/null

echo "$passes passed, $fails failed"
[ "$fails" = 0 ]
