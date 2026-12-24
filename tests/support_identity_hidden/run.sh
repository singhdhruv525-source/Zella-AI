#!/bin/bash
# Owner decision D-363 (23 Dec 2026): a business sees "Zella Voice" on every audit entry a Zella Voice person made, never a name,
# email or id (sql/zella_support_identity_hidden.sql). Checks, on an isolated copy of production:
#   before the file, the gap: the list shows the support person's email, and a member reads their id straight from the table;
#   after it: the list, the location history, the automation history, the export and direct reads, for every role; a person who is
#   both on the team and Zella Voice staff, in both capacities; a former member; former Zella Voice staff whose row is gone; our
#   admins and the server still see who it was;
#   nothing leaks by default: every function that writes an audit entry is read (writers.sql), and only what a member alone can
#   write shows such a person;
#   no stored row changed; read committed only, apply twice, exact rollback twice, drift refused, a held table stops it in 2 seconds.
# Isolated server only (QA-1); fake people (SEC-4).
#   tests/support_identity_hidden/run.sh       (DB and ZPG_TEMPLATE: run-unique names by default)
set -u
export ZLIVE_BUSINESSES=1   # a business written as live gets its fallback number first, as a real one (tests/lib/live_businesses.sql)
ZSFX="$$_$RANDOM"; DB=${DB:-${ZT_DB:-zsih_run_$ZSFX}}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zsih_tpl_$ZSFX}
. "$(dirname "$0")/../locations/lib.sh"
M=zella_support_identity_hidden
. "$REPO/tests/lib/name_claim.sh"
zclaim_on_exit() { rm -rf "$ZLOG"; }
zclaim_init "$DB" "$ZPG_TEMPLATE"
zclaim_build || { echo "FAIL build"; exit 1; }
[ -n "$ZCLAIM_DB_OID" ] || { echo "FAIL the database's OID was not recorded; $DB is kept"; exit 1; }
[ "$ZCLAIM_TPL_NEW" = 0 ] || [ -n "$ZCLAIM_TPL_OID" ] || { echo "FAIL the template's OID was not recorded; $ZPG_TEMPLATE is kept (drop it by hand)"; exit 1; }
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
is() { [ "$2" = "$3" ] && ok "$1" || bad "$1: got [$2], wanted [$3]"; }

# ---- people: loc_people's (01 owner, 02 admin, 03 manager, 04 staff, 05 viewer, 06 other business's owner, 07 platform owner,
# 08 support, 09 operations), and here 12 a former team member, 09 is ALSO a manager of business A (the person who is both),
# 10 an admin of business A who once was Zella Voice staff
loc_people
q "insert into auth.users (id, email, invited_at) values ('${U}12', 'person12@locations.test', now());
   insert into public.platform_role_permissions (role, permission) values ('support_admin', 'support.manage')" > /dev/null
BA=$(mkbiz 'Test Acme Salons' 'America/Chicago'); BB=$(mkbiz 'Test Other Diner' 'America/Denver')
member "$BA" "${U}01" owner > /dev/null; member "$BA" "${U}02" admin > /dev/null; member "$BA" "${U}03" manager > /dev/null
member "$BA" "${U}04" staff > /dev/null; member "$BA" "${U}05" viewer > /dev/null; member "$BA" "${U}09" manager > /dev/null
member "$BA" "${U}12" staff > /dev/null; member "$BA" "${U}10" admin > /dev/null
# 10 is on the team too, and WAS Zella Voice staff: their row is deleted, as when someone leaves
q "delete from public.platform_admins where user_id = '${U}10'" > /dev/null
q "delete from public.business_members where business_id = '$BA' and user_id = '${U}12'" > /dev/null
member "$BB" "${U}06" owner > /dev/null
q "insert into public.profiles (id, first_name, last_name) values ('${U}08', 'Sam', 'Support'), ('${U}01', 'Olive', 'Owner'), ('${U}09', 'Bo', 'Both')
   on conflict (id) do update set first_name = excluded.first_name, last_name = excluded.last_name" > /dev/null
LA=$(q "select id from public.locations where business_id = '$BA' order by is_main desc limit 1" | head -1)
[ -n "$LA" ] || LA=$(q "insert into public.locations (business_id, name, is_main, time_zone) values ('$BA', 'Main', true, 'America/Chicago') returning id" | head -1)
AUT=a3630000-0000-4000-8000-000000000001
# log <person or null> <action> <entity type> <entity id or null> [new_data] [old_data] [user agent]: one entry, named by its request id
log() { q "insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data, old_data, user_agent)
  values ('$BA', $1, '$2', '$3', $4, ${5:-null}, ${6:-null}, ${7:-null})" > /dev/null; }
p() { echo "'${U}$1'"; }
# a real support access, opened and ended through the functions
TK=$(q "insert into public.support_tickets (business_id, subject) values ('$BA', 'Booking question') returning id" | head -1)
open_access() { as "${U}08" "select public.zella_support_access_open('$BA', '$TK', array['transcripts'], 'The owner asked us to check a booking call') ->> 'id'" aal2; }
G=$(open_access); [ -n "$G" ] && ok "a support access is open (through the real function)" || bad "support access"
as "${U}08" "select public.zella_support_access_close('$G')" aal2 > /dev/null
G2=$(open_access); as "${U}01" "select public.zella_support_access_close('$G2')" > /dev/null
# someone else's entries and the person who is both, in each capacity
log "$(p 08)" platform.business_data_viewed business null
log "$(p 08)" business.viewed business null
log "$(p 08)" setup.saved business null
log "$(p 01)" receptionist.updated business null
log "$(p 12)" customer.updated customer null
log "$(p 09)" inbox.updated business null
# an admin's setup save when the request held no browser, an action nobody has named yet, and one both sides can take
log "$(p 09)" spam.settings_updated business null
log "$(p 09)" brand_new.admin_thing business null
log "$(p 09)" receptionist.language_changed business null
log "$(p 10)" business.note_added business null
log "$(p 10)" setup.finished business null
log "$(p 10)" call.updated call null
log "$(p 09)" platform.plan_saved business null
log "$(p 09)" business.note_added business null
log "$(p 09)" telephony.number_move_stopped business null
log "$(p 09)" comms.texting_registration_send_again business null
log "$(p 09)" support.access_closed support_access null "'{\"by\":\"support\"}'"
log "$(p 09)" support.access_closed support_access null "'{\"by\":\"owner\"}'"
log "$(p 09)" hours.updated business null "null" "null" "'Mozilla/5.0'"
log null system.checked business null
log "$(p 01)" automation.paused automation "'$AUT'" "'{\"status\":\"paused\"}'" "'{\"status\":\"active\"}'"
log "$(p 08)" automation.resumed automation "'$AUT'" "'{\"status\":\"active\"}'" "'{\"status\":\"paused\"}'"
log "$(p 09)" automation.paused automation "'$AUT'" "'{\"status\":\"paused\"}'" "'{\"status\":\"active\"}'"
log "$(p 08)" location.updated location "'$LA'"
log "$(p 01)" location.updated location "'$LA'"
log "$(p 09)" location.updated location "'$LA'" "'{\"by\":\"member\"}'"
rows() { q "select count(*) || ':' || md5(string_agg(row_to_json(a)::text, ',' order by a.id)) from public.audit_logs a"; }
ROWS=$(rows)

list() { as "$1" "select public.zella_security_log('$BA', 200)::text" "${2:-aal1}"; }
who() { as "${U}01" "select coalesce(string_agg(distinct x ->> 'who' collate \"C\", ','), 'none') from jsonb_array_elements(public.zella_security_log('$BA', 200)) x where x ->> 'action' = '$1'"; }
direct() { as "$1" "select count(*) from public.$2 where business_id = '$BA'" 2>&1 | sed -E 's/.*(permission denied for table [a-z_]+).*/\1/'; }
STAFF_RE='person0?8@|Sam|Support"|d1000000-0000-0000-0000-000000000008'

# ---- the gap, before the file
is "before: the list shows the support person's own email" "$(who support.access_opened)" person8@locations.test
is "before: a staff member of the business reads Zella Voice people's ids straight from the table" \
  "$(as "${U}04" "select count(*) > 0 from public.audit_logs where user_id = '${U}08'")" t
is "before: the owner reads who opened a support access from its table" "$(as "${U}01" "select count(*) > 0 from public.support_access_grants where opened_by = '${U}08'")" t
[[ "$(as "${U}01" "select public.zella_location_history('$LA')::text")" =~ $STAFF_RE ]] && ok "before: a location's history names them too" || bad "before: location history"
PLATFORM_BEFORE=$(as "${U}08" "select md5(public.zella_location_history('$LA')::text)" aal2)
EXPORT_BEFORE=$(q "select public.zella_export_platform_only('support_access_grants')::text")

# ---- read committed only, a held table, then the standard cycle
e=$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$REPO/sql/$M.sql" 2>&1 | grep -m1 -o ISOLATION_REQUIRED)
is "refuses to run at repeatable read" "$e" ISOLATION_REQUIRED
S0=$(snapshot)
PGAPPNAME=zsih_hold_$ZSFX "${P[@]}" -c "begin" -c "lock table public.audit_logs in access exclusive mode" -c "select pg_sleep(30)" > /dev/null 2>&1 & HP=$!
for _ in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where application_name = 'zsih_hold_$ZSFX' and query like 'select pg_sleep%'")" = 1 ] && break; sleep 0.1; done
timeout 20 "${P[@]}" -f "$REPO/sql/$M.sql" > "$ZLOG/held" 2>&1; grep -q 'lock timeout' "$ZLOG/held" && ok "a table held by someone else stops it in seconds" || bad "held: $(head -2 "$ZLOG/held")"
q "select pg_terminate_backend(pid) from pg_stat_activity where application_name = 'zsih_hold_$ZSFX'" > /dev/null; wait "$HP" 2> /dev/null
is "and nothing of it stays" "$(snapshot)" "$S0"
apply_cycle $M
is "no stored row changed" "$(rows)" "$ROWS"

# ---- the list
is "a support access opened by Zella Voice: Zella Voice" "$(who support.access_opened)" "Zella Voice"
is "ended once by Zella Voice and once by the owner: each says who" "$(who support.access_closed)" "Zella Voice,person1@locations.test"
is "data viewed by Zella Voice" "$(who platform.business_data_viewed)" "Zella Voice"
is "any other action of a Zella Voice person, whatever its name" "$(who setup.saved)/$(who business.viewed)" "Zella Voice/Zella Voice"
is "the owner's own action still shows the owner" "$(who receptionist.updated)" person1@locations.test
is "a former team member's still shows them" "$(who customer.updated)" person12@locations.test
is "both, acting as a team member: shown as the team member" "$(who inbox.updated)" person9@locations.test
is "both, an admin action: Zella Voice" "$(who platform.plan_saved)/$(who business.note_added)" "Zella Voice/Zella Voice"
is "both, ending a support access as support: Zella Voice" "$(as "${U}01" "select string_agg(distinct x ->> 'who', ',') from jsonb_array_elements(public.zella_security_log('$BA', 200)) x where x ->> 'action' = 'support.access_closed' and x ->> 'who' like 'person9%'")" ""
is "both, a setup save with no browser recorded, a new action nobody listed, one both sides can take: Zella Voice" \
  "$(who spam.settings_updated)/$(who brand_new.admin_thing)/$(who receptionist.language_changed)" "Zella Voice/Zella Voice/Zella Voice"
is "former staff whose row is gone: still known as both, from the log of their row" \
  "$(q "select count(*) || '/' || public.zella_audit_person('$BA', '${U}10') from public.platform_admins where user_id = '${U}10'")" 0/both
is "former staff, an admin action and any other: Zella Voice; as a team member: them" \
  "$(as "${U}01" "select string_agg(distinct x ->> 'who', ',') from jsonb_array_elements(public.zella_security_log('$BA', 200)) x where x ->> 'action' in ('business.note_added', 'setup.finished')")/$(who call.updated)" "Zella Voice/person10@locations.test"
# with the log of their row deleted too (a retention run), nothing says they were staff: only what is unmistakably ours stays hidden
is "former staff with that log deleted as well: an ordinary team member, but an admin's own entries stay hidden" \
  "$(q "begin; set local session_replication_role = replica; delete from public.audit_logs where entity_type in ('platform_admin', 'platform_admins');
        select public.zella_audit_person('$BA', '${U}10') || ':' || string_agg(public.zella_audit_by_zella(public.zella_audit_person('$BA', '${U}10'), a, n, b)::text, ',' order by i)
          from (values (1, 'business.note_added', null::jsonb, null), (2, 'support.access_opened', null, null), (3, 'staff_invited', '{\"by\":\"platform_admin\"}', null),
                       (4, 'hours.updated', null, 'Mozilla/5.0'), (5, 'setup.finished', null, null), (6, 'call.updated', null, null)) v(i, a, n, b); rollback" | tail -1)" \
  team:true,true,true,true,false,false
is "both, written by the admin server function (it records a browser): Zella Voice" "$(who hours.updated)" "Zella Voice"
is "both, the two business actions under Zella Voice prefixes: them" "$(who telephony.number_move_stopped)/$(who comms.texting_registration_send_again)" "person9@locations.test/person9@locations.test"
# ---- nothing leaks by default: every function that writes an audit entry, read from the database (writers.sql), with the functions
# our own server code and our admin pages name. The list of a member's own actions is read from the rule itself
SRV=("$REPO/web/supabase/functions/owner-provision-business" "$REPO/web/supabase/functions/_shared")
NS=$(grep -rhoE 'zella_[a-z0-9_]+' "${SRV[@]}" --include='*.ts' | sort -u); NP=$(node "$(dirname "$0")/admin_pages.mjs" "$REPO")
NAMES=$(sort -u <<< "$NS"$'\n'"$NP")
[ "$(wc -l <<< "$NS")" -gt 200 ] && [ "$(wc -l <<< "$NP")" -gt 200 ] && ok "our server code names $(wc -l <<< "$NS") functions, our admin pages $(wc -l <<< "$NP")" || bad "names: $NS / $NP"
scan() { { echo "create temp table sih_server(name text); copy sih_server from stdin;"; echo "$NAMES"; echo '\.'; cat "$(dirname "$0")/writers.sql"; cat <<'SQL'
create temp table sih_list as select m[1] a from regexp_matches((select prosrc from pg_proc where proname = 'zella_audit_by_zella'), '''([a-z_.]+)''', 'g') m
 where not public.zella_audit_by_zella('both', m[1], null, null);
SQL
  echo "$1"; } | "${P[@]}" 2>&1; }
# a word that ends in . or _ is the start of names built as the function runs: nothing on the list may start with it
LEAK="select coalesce(string_agg(distinct l.a || ' by ' || o.fn, ', '), 'none') from sih_list l join sih_ours o on o.word = l.a or (o.word ~ '[._]\$' and starts_with(l.a, o.word))"
is "both: no action that an admin, our server, or a trigger can write is on the member's list" "$(scan "$LEAK")" none
# the files that wait to be deployed: their functions aren't in this copy yet. sih_right: a function that reads who is staff;
# with a +, one signed-in people may call already
PEND=$({ scan "select fn from sih_right union all select '+' || fn from sih_f where signed_in"; echo "$NAMES"; } | sort -u | node "$(dirname "$0")/pending_words.mjs" "$REPO" $M 2> "$ZLOG/pend")
is "nor any that a file waiting to be deployed gives our side ($(cat "$ZLOG/pend"))" \
  "$(scan "select a from sih_list" | sort -u | while read -r a; do grep -E " ${a//./\\.}\$" <<< "$PEND"; done)" ""
[[ "$PEND" == *"zella_admin_staff_invite staff_invited"* || ! -e "$(echo "$REPO"/docs/admin/deploy-order.d/*-zella_admin_staff_invite.txt)" ]] && ok "and it does read them (the staff invitation made on the admin page)" || bad "pending: ${PEND:0:300}"
is "the scan has enough to read (functions of ours over 250, of a member alone over 80, the list over 80)" \
  "$(scan "select (select count(distinct fn) > 250 from sih_ours) and (select count(distinct fn) > 80 from sih_member) and (select count(*) > 80 from sih_list)")" t
is "and every action on it is really written by a member's function" \
  "$(scan "select coalesce(string_agg(a, ', '), 'none') from sih_list l where not exists (select 1 from sih_member m where m.word = l.a or (m.word ~ '[._]\$' and starts_with(l.a, m.word)))")" none
is "a team member who never was staff: nothing their own functions write is hidden" \
  "$(scan "select coalesce(string_agg(distinct word, ', '), 'none') from sih_member where public.zella_audit_by_zella('team', word, null, null)")" none
LIST=$(scan "select a from sih_list"); is "nor does our server code write one of them itself" "$(for a in $LIST; do grep -rlE "[\"'\`]${a//./\\.}[\"'\`]" "${SRV[@]}" --include='*.ts' --exclude='*_test.ts'; done | sort -u)" ""
# the scan itself: an admin function added tomorrow that writes a member's action is caught, one with a new action is hidden as it is
q "create function public.zella_admin_sih_probe() returns void language plpgsql as 'begin insert into public.audit_logs (action) values (''call.updated''), (''tomorrow.thing''); end'" > /dev/null
is "the scan catches a new admin function that writes a member's action" "$(scan "$LEAK")" "call.updated by zella_admin_sih_probe"
is "and its new action is hidden without anyone listing it" "$(q "select public.zella_audit_by_zella('both', 'tomorrow.thing', null, null)")" t
# a function of ours that only looks an entry up by its action writes nothing; one that looks it up and writes it is caught
q "drop function public.zella_admin_sih_probe(); create function public.zella_admin_sih_probe() returns bigint language sql as \$z\$select count(case a.action when 'call.updated' then 1 end) from public.audit_logs a where a.user_id is not null and a.action = 'call.updated'\$z\$" > /dev/null
is "reading an action isn't writing it" "$(scan "$LEAK")" none
q "create or replace function public.zella_admin_sih_probe() returns bigint language sql as \$z\$insert into public.audit_logs (action) select 'call.updated' where not exists (select 1 from public.audit_logs a where a.action = 'call.updated'); select 1::bigint\$z\$" > /dev/null
is "but writing it after reading it is caught" "$(scan "$LEAK")" "call.updated by zella_admin_sih_probe"
q "create or replace function public.zella_admin_sih_probe() returns bigint language sql as \$z\$insert into public.audit_logs (action) select a.action from public.audit_logs a where a.action = 'call.updated'; select 1::bigint\$z\$" > /dev/null
is "and so is copying the entry it looked up" "$(scan "$LEAK")" "call.updated by zella_admin_sih_probe"
q "drop function public.zella_admin_sih_probe()" > /dev/null
[ "$(who system.checked)" != none ] && ! [[ "$(who system.checked)" =~ @ ]] && ok "an entry of the system names nobody ($(who system.checked))" || bad "system: $(who system.checked)"
for i in 01 02; do L=$(list "${U}$i"); [[ -n "$L" && "$L" == \[* && ! "$L" =~ $STAFF_RE ]] && ok "nothing in the list person $i gets names the support person" || bad "list $i: ${L:0:200}"; done
# who may read the list is as before: owner and admin; another business's owner never
is "manager, staff, viewer and another business's owner still can't read it" \
  "$(for i in 03 04 05 06; do r=$(list "${U}$i"); [[ "$r" == \[* ]] && echo read || echo no; done | sort -u)" no

# ---- direct reads
is "no signed-in person reads audit_logs directly" "$(for i in 01 02 03 04 05 06 08; do direct "${U}$i" audit_logs; done | sort -u)" "permission denied for table audit_logs"
is "nor support_access_grants" "$(for i in 01 02 08; do direct "${U}$i" support_access_grants; done | sort -u)" "permission denied for table support_access_grants"
is "the business still sees its support accesses, through the function, with nobody named" \
  "$(as "${U}01" "select (public.zella_support_access_list('$BA')::text ~ '$G') || '/' || (public.zella_support_access_list('$BA')::text ~ '${U}08|person8@|Sam')")" "true/false"

is "signed-in people hold no right of any kind on either table (MAINTAIN included, on version 17)" \
  "$(q "select count(*) from pg_class c, aclexplode(c.relacl) a where c.oid in ('public.audit_logs'::regclass, 'public.support_access_grants'::regclass) and a.grantee in (0, 'authenticated'::regrole, 'anon'::regrole)")" 0

# ---- a location's history
H=$(as "${U}01" "select public.zella_location_history('$LA')::text")
[[ "$H" == *'"by_name": "Zella Voice"'* && "$H" == *'Olive Owner'* && ! "$H" =~ $STAFF_RE && "$H" != *'Bo Both'* ]] && ok "a location's history: Zella Voice for ours and for someone who is both (our admin pages use the same function), the owner by name" || bad "location history: ${H:0:400}"
is "a Zella Voice admin reads the same history exactly as before" "$(as "${U}08" "select md5(public.zella_location_history('$LA')::text)" aal2)" "$PLATFORM_BEFORE"

# ---- the automation history
ah() { as "$1" "select string_agg(coalesce(right(x ->> 'user_id', 2), '-') || ':' || (x ->> 'by_zella') || ':' || (x ->> 'from') || '>' || (x ->> 'to'), ' ' order by x ->> 'action', x ->> 'user_id') from jsonb_array_elements(public.zella_automation_history('$BA')) x" "${2:-aal1}"; }
W="01:false:active>paused -:true:active>paused -:true:paused>active"
is "every active member reads the automation history, ours without an id" "$(for i in 01 02 03 04 05; do ah "${U}$i"; done | sort -u)" "$W"
is "the person who is both reads it too, with the two step sign in our people must use" "$(ah "${U}09")/$(ah "${U}09" aal2)" "MFA_REQUIRED/$W"
is "another business's owner, a former member and a Zella Voice admin are refused" "$(for i in 06 12 08; do ah "${U}$i" aal2; done | sort -u)" NOT_ALLOWED
q "update public.business_members set status = 'suspended' where business_id = '$BA' and user_id = '${U}05'" > /dev/null 2>&1 \
  || q "update public.business_members set status = 'inactive' where business_id = '$BA' and user_id = '${U}05'" > /dev/null
is "a member who is switched off is refused" "$(ah "${U}05")" NOT_ALLOWED
q "insert into auth.mfa_factors (id, user_id, factor_type, status, created_at, updated_at) values (gen_random_uuid(), '${U}02', 'totp', 'verified', now(), now())" > /dev/null
is "someone with two step sign in set up must have used it" "$(ah "${U}02")/$(ah "${U}02" aal2)" "MFA_REQUIRED/$W"

# ---- the export (the filter the export itself uses)
X=$(q "select public.zella_export_row_filter('audit_logs')")
is "the export leaves out every Zella Voice entry" "$(q "select count(*) from public.audit_logs t where t.business_id = '$BA' and t.user_id = '${U}08' and $X")" 0
is "and keeps what someone who is both did for the business, only that" \
  "$(q "select string_agg(t.action, ',' order by t.action) from public.audit_logs t where t.business_id = '$BA' and t.user_id = '${U}09' and t.entity_type <> 'business_members' and $X")" \
  "comms.texting_registration_send_again,inbox.updated,telephony.number_move_stopped"
is "the owner's, the former member's and the system's stay" "$(q "select count(distinct t.action) from public.audit_logs t where t.business_id = '$BA' and t.action in ('receptionist.updated', 'customer.updated', 'system.checked') and $X")" 3
A=$(q "select public.zella_export_platform_only('support_access_grants')::text")
[[ "$EXPORT_BEFORE" != *opened_by* && "$A" == *opened_by* && "$A" == *closed_by* ]] && ok "the export drops who opened and who ended a support access" || bad "export columns: $EXPORT_BEFORE / $A"

# and the real export, asked for, approved and read page by page through its own functions
q "insert into public.platform_role_permissions (role, permission) values ('support_admin', 'businesses.manage') on conflict do nothing" > /dev/null
J=$(q "select public.zella_export_request('$BA', '${U}08', 'The owner asked for a copy')" 2>&1 | tail -1)
q "select public.zella_export_decide('$J', '${U}07', true, null)" > /dev/null 2>&1
T=$(q "select public.zella_export_claim() ->> 'token'" 2>&1 | tail -1)
XA=$(q "select public.zella_export_rows('$J', '$T', 'audit_logs', null, 1000)::text" 2>&1); XG=$(q "select public.zella_export_rows('$J', '$T', 'support_access_grants', null, 1000)::text" 2>&1)
[[ "$XA" == *receptionist.updated* && "$XA" == *inbox.updated* && ! "$XA" =~ $STAFF_RE && "$XA" != *platform.plan_saved* ]] && ok "the export's audit rows: the business's own, nothing of ours" || bad "export rows: ${XA:0:300}"
[[ "$XG" == *"$G"* && ! "$XG" =~ $STAFF_RE && "$XG" != *opened_by* && "$XG" != *closed_by* ]] && ok "the export's support accesses: there, with nobody of ours named" || bad "export grants: ${XG:0:300}"

# ---- our side still knows who it was
is "the server reads the full identity" "$(srv "select count(*) > 0 from public.audit_logs where user_id = '${U}08' and action = 'support.access_opened'")" t
is "nobody calls the rule or the person check" "$(q "select count(*) from (values ('anon'), ('authenticated'), ('service_role')) r(n), (values ('public.zella_audit_by_zella(text,text,jsonb,text)'), ('public.zella_audit_person(uuid,uuid)')) f(s) where has_function_privilege(n, s, 'execute')")" 0
is "only signed-in people call the automation history" "$(q "select string_agg(n, ',') from (values ('anon'), ('authenticated'), ('service_role')) r(n) where has_function_privilege(n, 'public.zella_automation_history(uuid)', 'execute')")" authenticated

# ---- speed: a year of a busy business (50,000 entries, a third of them ours)
q "set session_replication_role = replica;   -- the id guard takes one lock per row, too many for one insert this size
   insert into public.audit_logs (business_id, user_id, action, entity_type, created_at)
   select '$BA', (array['${U}01', '${U}08', '${U}09'])[1 + i % 3]::uuid, 'customer.updated', 'customer', now() - i * interval '10 minutes' from generate_series(1, 50000) i" > /dev/null
q "analyze public.audit_logs" > /dev/null
T0=$(date +%s%N); for _ in 1 2 3 4 5; do list "${U}01" > /dev/null; done; MS=$(( ($(date +%s%N) - T0) / 5000000 ))
[ "$(q "select count(*) >= 50000 from public.audit_logs")" = t ] && [ "$MS" -lt 500 ] && ok "the 200 newest of 50,000 entries come back in $MS ms, connection included (limit 500)" || bad "slow: $MS ms"

# ---- drift
# grants: any right this file wasn't written for stops it, before it and after it
rollback $M; G0=$(q "select relacl::text from pg_class where oid = 'public.audit_logs'::regclass")
[ "$(q "select current_setting('server_version_num')::int >= 170000")" = t ] && GW='authenticated=rm/postgres' || GW='authenticated=r/postgres'
[[ "$G0" == *"$GW"* ]] && ok "after the rollback signed-in people hold exactly production's rights on audit_logs for this version ($GW)" || bad "rolled back grants: $G0"
q "grant insert on public.audit_logs to authenticated" > /dev/null; S1=$(snapshot)
apply $M; is "an extra right on audit_logs stops the file" "$(grep -o -m1 'VERSION_MISMATCH: the grants on public.audit_logs' "$ZLOG/apply_$M")" "VERSION_MISMATCH: the grants on public.audit_logs"
is "changing nothing" "$(snapshot)" "$S1"
q "revoke insert on public.audit_logs from authenticated" > /dev/null; apply $M && ok "and it applies once that is gone" || bad "apply after the grant drift: $(apply_err $M)"
q "create or replace function public.zella_audit_person(p_business uuid, p_user uuid) returns text language sql stable security definer set search_path = '' as 'select null::text'" > /dev/null
S1=$(snapshot)
apply $M; is "a changed rule stops the file" "$(grep -o -m1 VERSION_MISMATCH "$ZLOG/apply_$M")" VERSION_MISMATCH
is "and its rollback" "$(rollback_try $M)" ROLLBACK_DRIFT
is "neither changed anything" "$(snapshot)" "$S1"
loc_done
