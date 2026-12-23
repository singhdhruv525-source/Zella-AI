#!/bin/bash
# Incidents need the support permission, checked in the database (owner, 20 Dec 2026, Operations page: "Support staff,
# checked"). Production already enforces it (zella_admin_can('support.manage') in each function; md5s read 20 Dec 2026),
# so this suite only proves it and stops a later change from loosening it. Isolated server only (tests/lib/build_live.sh);
# never production (QA-1). Made up data only (SEC-4).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZT_DB:-zt_incident_perms_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zt_incident_perms_tpl_$$_$RANDOM}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"; export ZPG_TEMPLATE
zclaim_build || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1"; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
# the versions production runs (read only, 20 Dec 2026): a change to any of them must come with this suite updated
for sig in "zella_open_incident(text,text)|ef2aa6687f11d0155dff1ea6b231d78d" "zella_open_incident_checked(text,text,boolean)|60baa4d2414a8001635ead319ee6b4e2" \
           "zella_incident_edit(uuid,text,text)|e0215d925eed949c81af4ee8d21ac576" "zella_incident_post_update(uuid,text,boolean,uuid)|e7e5bb22ad48b14d09b41536783ff248" \
           "zella_set_incident_public(uuid,boolean,text,text)|f377c246cc302f6f77783e886538aee4" "zella_resolve_incident(uuid,text)|5db8609d6d8148cf1bc6c60cd197ecb4"; do
  s=${sig%%|*}; want=${sig##*|}
  [ "$(q "select md5(pg_get_functiondef('public.$s'::regprocedure))")" = "$want" ] && ok "$s is production's version" || bad "$s differs from production's"
done
# people: 1 a Zella Voice owner, 2 support (support.manage), 3 read only (businesses.view)
U=c9100000-0000-0000-0000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1','o@inc.test',now()), ('${U}2','s@inc.test',now()), ('${U}3','r@inc.test',now());
   insert into public.platform_admins (user_id, role, is_active) values ('${U}1','zella_owner',true), ('${U}2','support_admin',true), ('${U}3','read_only_admin',true);
   delete from public.platform_role_permissions where role in ('support_admin','read_only_admin');
   insert into public.platform_role_permissions (role, permission) values ('support_admin','businesses.view'), ('support_admin','support.manage'), ('read_only_admin','businesses.view')" > /dev/null
as() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}$1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  set local role authenticated; $2; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
uuid_re='^[0-9a-f-]{36}$'
# read only: every action refused
N0=$(q "select count(*) from public.platform_incidents")
[ "$(as 3 "select public.zella_open_incident('Fake outage title', 'Fake detail')")" = NOT_ALLOWED ] && ok "read only can't open an incident" || bad "read only open"
[ "$(as 3 "select public.zella_open_incident_checked('Fake outage title', 'Fake detail', false)")" = NOT_ALLOWED ] && ok "read only can't open one through the checked open" || bad "read only open checked"
I=$(as 2 "select public.zella_open_incident('Fake outage title', 'Fake detail')")
[[ "$I" =~ $uuid_re ]] && ok "support opens an incident" || bad "support open: $I"
[ "$(as 3 "select public.zella_incident_edit('$I', 'Fake new title', 'Fake detail')")" = NOT_ALLOWED ] && ok "read only can't edit it" || bad "read only edit"
[ "$(as 3 "select public.zella_incident_post_update('$I', 'Fake update text here', false, null)")" = NOT_ALLOWED ] && ok "read only can't post an update" || bad "read only update"
[ "$(as 3 "select public.zella_set_incident_public('$I', true, 'Fake public message long enough', 'phone')")" = NOT_ALLOWED ] && ok "read only can't show it to every business" || bad "read only public"
[ "$(as 3 "select public.zella_resolve_incident('$I', 'Fake note')")" = NOT_ALLOWED ] && ok "read only can't resolve it" || bad "read only resolve"
# every refused action left no trace: no other incident, the same title, detail, status and visibility, and no update
[ "$(q "select concat_ws('|', status, is_public, title, detail) from public.platform_incidents where id = '$I'")" = "open|f|Fake outage title|Fake detail" ] \
  && [ "$(q "select count(*) from public.platform_incidents")" = "$((N0 + 1))" ] \
  && [ "$(q "select count(*) from public.platform_incident_updates where incident_id = '$I'")" = 0 ] \
  && ok "the refusals changed nothing (no incident opened, no edit, no update)" || bad "refusals wrote: $(q "select concat_ws('|', status, is_public, title, detail) from public.platform_incidents where id = '$I'") $(q "select count(*) from public.platform_incidents")/$((N0 + 1)) $(q "select count(*) from public.platform_incident_updates where incident_id = '$I'")"
# support and the owner: allowed
[ "$(as 2 "select 'shown' from (select public.zella_set_incident_public('$I', true, 'Fake public message long enough', 'phone')) x")" = shown ] && ok "support shows it to every business" || bad "support public: $(as 2 "select public.zella_set_incident_public('$I', true, 'Fake public message long enough', 'phone')")"
[ "$(as 1 "select 'resolved' from (select public.zella_resolve_incident('$I', 'Fake note')) x")" = resolved ] && ok "a Zella Voice owner resolves it" || bad "owner resolve: $(as 1 "select public.zella_resolve_incident('$I', 'Fake note')")"
echo "$fails failed"; [ $fails -eq 0 ]; ZCLAIM_STATUS=$?; exit "$ZCLAIM_STATUS"
