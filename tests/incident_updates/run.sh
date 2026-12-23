#!/usr/bin/env bash
# sql/zella_incident_updates.sql on an ISOLATED copy of the production schema (never production), after
# sql/zella_admin_permissions.sql (merged, not applied). Test people and businesses only.
# Checks: the gap before (a second incident for the same problem opens and notifies everyone again); applies, and
# applies again; SIMILAR_OPEN is returned and nothing is opened unless forced; updates are internal and tell owners
# again only when asked; only support.manage may post or edit; admins who can see incidents read updates, business
# members and anonymous don't; edits are audited and only for open incidents; rollback refuses while updates exist,
# then runs twice; reapply; a changed function stops the file and the rollback.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${DB:-zla_incidents_$$}
. "$REPO/tests/lib/own_state.sh" zella_incident_updates   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
# this suite drops and recreates DB: only a database named for this suite, and never the template
[[ "$DB" =~ ^z[a-z0-9_]*incident[a-z0-9_]*_[0-9]+$ ]] || { echo "REFUSED: DB must be this suite's own database (z...incident...), not '$DB'" >&2; exit 1; }
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
trap '"${P[@]}" -d postgres -c "drop database if exists $DB" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; exit 1; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d $DB -c "$1"; }
MIG="$REPO/sql/zella_incident_updates.sql"; RB="$REPO/sql/rollback/zella_incident_updates_rollback.sql"
# the production chain this builds on: the writing clean up (applied) and the admin permissions (merged, not applied;
grep -q t <<< "$(q "select position('zella_admin_can' in pg_get_functiondef('public.zella_open_incident(text,text)'::regprocedure)) > 0")" || { echo "zella_open_incident is not the admin permissions version"; exit 1; }
as() {   # as <sub> <sql>: authenticated with a code (aal2); prints R=<result or error>
  local claims; claims=$(printf '{"role":"%s","aal":"aal2"%s}' "${3:-authenticated}" "${1:+,\"sub\":\"$1\"}")
  q "do \$\$ declare r text; begin perform set_config('request.jwt.claims', '$claims', true); execute 'set local role ${3:-authenticated}';
     begin execute '$2' into r; raise notice 'R=%', r; exception when others then raise notice 'R=%', sqlerrm; end; reset role; end \$\$" 2>&1 | sed -n 's/.*R=//p'
}
SA=f5000000-0000-0000-0000-000000000001; RO=f5000000-0000-0000-0000-000000000002; OW=f5000000-0000-0000-0000-000000000003
B1=f5000000-0000-0000-0000-0000000000b1
q "insert into auth.users (id, email, email_confirmed_at) select u, 'inc' || right(u::text, 1) || '@incidents.test', now() from unnest(array['$SA','$RO','$OW']::uuid[]) u;
   -- an admin's email address must be verified (zella_platform_admin_email_check)
   insert into auth.identities (user_id, provider, email, identity_data) select u.id, 'email', u.email, jsonb_build_object('sub', u.id, 'email', u.email, 'email_verified', true) from auth.users u where not exists (select 1 from auth.identities i where i.user_id = u.id)" > /dev/null || exit 1
q "insert into public.profiles (id) select u from unnest(array['$SA','$RO','$OW']::uuid[]) u on conflict do nothing" > /dev/null || exit 1
q "insert into public.platform_admins (user_id, role, is_active) values ('$SA', 'support_admin', true), ('$RO', 'read_only_admin', true)" > /dev/null || exit 1
q "insert into public.platform_role_permissions (role, permission) values ('support_admin', 'support.manage'), ('support_admin', 'businesses.view'), ('read_only_admin', 'businesses.view') on conflict do nothing" > /dev/null || exit 1
q "insert into public.businesses (id, name) values ('$B1', 'Incident Test')" > /dev/null || exit 1
q "insert into public.business_members (business_id, user_id, role) values ('$B1', '$OW', 'owner')" > /dev/null || exit 1
notes() { q "select count(*) from public.staff_notifications where business_id = '$B1' and kind like 'incident%'"; }

before=$(notes)
as "$SA" "select public.zella_open_incident(''Texts delayed'', null)::text" > /dev/null
as "$SA" "select public.zella_open_incident(''texts delayed!'', null)::text" > /dev/null
if ! zown_now; then
[ "$(q "select count(*) from public.platform_incidents where lower(title) like 'texts delayed%'")" = "2" ] && ok "before: the same problem opens twice and owners are told twice (the gap; $before to $(notes) notices)" || bad "before"
fi
q "delete from public.platform_incidents" > /dev/null

if ! zown_now; then
"${P[@]}" -d $DB -f "$MIG" > /dev/null 2>&1 && ok "applies" || { bad "applies"; "${P[@]}" -d $DB -f "$MIG" 2>&1 | tail -3; exit 1; }
"${P[@]}" -d $DB -f "$MIG" > /dev/null 2>&1 && ok "applies again (idempotent)" || bad "second apply"
fi

r=$(as "$SA" "select public.zella_open_incident_checked(''Text messages delayed'', ''Carrier slow'', false) ->> ''opened''")
[ "$r" = "true" ] && ok "a support admin opens an incident" || bad "open: $r"
INC=$(q "select id from public.platform_incidents where title = 'Text messages delayed'")
n0=$(notes)
r=$(as "$SA" "select public.zella_open_incident_checked(''TEXT MESSAGES delayed!!'', null, false)::text")
[[ "$r" == *"SIMILAR_OPEN"* && "$r" == *"$INC"* ]] && [ "$(q "select count(*) from public.platform_incidents")" = "1" ] && [ "$(notes)" = "$n0" ] && ok "a second one for the same problem returns SIMILAR_OPEN with the open incident, opens nothing and tells no one" || bad "similar: $r ($(notes) vs $n0 notices)"
r=$(as "$SA" "select public.zella_open_incident_checked(''Text messages delayed in Texas'', null, false) ->> ''code''")
[ "$r" = "SIMILAR_OPEN" ] && [ "$(notes)" = "$n0" ] && ok "a longer title for the same problem is caught too, and tells no one" || bad "contains: $r ($(notes) vs $n0 notices)"
r=$(as "$SA" "select public.zella_open_incident_checked(''!!!'', null, true) ->> ''opened''")
[ "$r" = "true" ] && [ "$(q "select count(*) from public.platform_incidents where title = '!!!' and status = 'open'")" = "1" ] && ok "an incident whose title has no words is open (the case below needs it)" || bad "punctuation incident not opened: $r"
r=$(as "$SA" "select public.zella_open_incident_checked(''Power outage'', null, false)::text")
[[ "$r" == *'"opened": true'* ]] && ok "an open incident whose title has no words isn't matched against every new title" || bad "empty key: $r"
q "delete from public.platform_incidents where title in ('!!!', 'Power outage')" > /dev/null
r=$(as "$SA" "select public.zella_open_incident_checked(''Text messages delayed in Texas'', null, true) ->> ''opened''")
[ "$r" = "true" ] && ok "Open anyway (force) opens it" || bad "force: $r"
r=$(as "$SA" "select public.zella_open_incident_checked(''Calendar sync stopped'', null, false) ->> ''opened''")
[ "$r" = "true" ] && ok "a different problem opens without a warning" || bad "different: $r"
r=$(as "$RO" "select public.zella_open_incident_checked(''Anything else'', null, true)::text")
[[ "$r" == *"NOT_ALLOWED"* ]] && ok "a read only admin can't open one" || bad "ro open: $r"

n1=$(notes)
r=$(as "$SA" "select public.zella_incident_post_update(''$INC'', ''Carrier confirmed the delay'') ->> ''notified_businesses''")
[ "$r" = "0" ] && [ "$(notes)" = "$n1" ] && ok "an update is internal by default: no owner is told" || bad "quiet update: $r $(notes) $n1"
r=$(as "$SA" "select public.zella_incident_post_update(''$INC'', ''Messages are flowing again slowly'', true) ->> ''notified_businesses''")
[ "${r:-0}" -gt 0 ] && [ "$(notes)" -gt "$n1" ] && ok "with Tell all active businesses, owners are told ($r businesses)" || bad "notify: $r"
[ "$(q "select count(*) from public.staff_notifications where kind = 'incident_update' and (delivery_status is distinct from 'skipped' or sms_status is distinct from 'skipped')")" = "0" ] && ok "in the app only: no notice is left for email or text delivery" || bad "incident notices queued for delivery"
[ "$(q "select count(*) from public.audit_logs where action = 'platform.incident_updated' and entity_id = '$INC'")" = "2" ] && ok "each update is audited" || bad "update audit"
# the same update sent again with the page's ref (a lost response): the saved one comes back, nobody is told twice
REF=f4400000-0000-0000-0000-0000000000aa
n0=$(notes)
first=$(as "$SA" "select public.zella_incident_post_update(''$INC'', ''Retry safe update'', true, ''$REF'') ->> ''id''")
n3=$(notes)
[ "$n3" -gt "$n0" ] && ok "the first post with a ref tells the owners" || bad "first post with a ref told nobody: $n0 -> $n3"
again=$(as "$SA" "select public.zella_incident_post_update(''$INC'', ''Retry safe update'', true, ''$REF'')::text")
[[ "$first" =~ ^[0-9a-f-]{36}$ ]] && [[ "$again" == *"\"id\": \"$first\""* ]] && [[ "$again" == *'"already_saved": true'* ]] && [ "$(notes)" = "$n3" ] && [ "$(q "select count(*) from public.platform_incident_updates where client_ref = '$REF'")" = "1" ] && ok "a repeat with the same ref returns the saved update and tells nobody again" || bad "retry: $first / $again, notes $(notes) vs $n3"
r=$(as "$RO" "select public.zella_incident_post_update(''$INC'', ''hello there'', false)::text")
[[ "$r" == *"NOT_ALLOWED"* ]] && ok "a read only admin can't post updates" || bad "ro post: $r"
r=$(as "$SA" "select public.zella_incident_post_update(''$INC'', ''x'', false)::text")
[[ "$r" == *"BAD_INPUT"* ]] && ok "a too short update is refused" || bad "short: $r"
r=$(as "$RO" "select count(*)::text from public.platform_incident_updates")
[ "$r" = "3" ] && ok "a read only admin reads the timeline" || bad "ro read: $r"
r=$(as "$OW" "select count(*)::text from public.platform_incident_updates")
[ "$r" = "0" ] && ok "a business owner reads none of it" || bad "owner read: $r"
r=$(as "" "select count(*)::text from public.platform_incident_updates" anon)
[[ "$r" == *"permission denied"* ]] && ok "anonymous reads nothing" || bad "anon: $r"
r=$(as "$SA" "insert into public.platform_incident_updates (incident_id, body) values (''$INC'', ''direct write'') returning id::text")
[[ "$r" == *"permission denied"* ]] && ok "nobody writes the timeline directly" || bad "direct: $r"

n2=$(notes)
r=$(as "$SA" "select public.zella_incident_edit(''$INC'', ''Text messages delayed (one carrier)'', ''Only one carrier'')::text")
[ "$r" = "true" ] && [ "$(q "select title from public.platform_incidents where id = '$INC'")" = "Text messages delayed (one carrier)" ] && [ "$(notes)" = "$n2" ] && ok "an open incident is edited without telling anyone" || bad "edit: $r"
[ "$(q "select old_data ->> 'title' from public.audit_logs where action = 'platform.incident_edited' and entity_id = '$INC'")" = "Text messages delayed" ] && ok "the edit is audited with the old and new text" || bad "edit audit"
r=$(as "$RO" "select public.zella_incident_edit(''$INC'', ''Changed by read only'', null)::text")
[[ "$r" == *"NOT_ALLOWED"* ]] && ok "a read only admin can't edit" || bad "ro edit: $r"
q "update public.platform_incidents set status = 'resolved', resolved_at = now() where id = '$INC'" > /dev/null
r=$(as "$SA" "select public.zella_incident_edit(''$INC'', ''Too late'', null)::text")
[[ "$r" == *"NOT_OPEN"* ]] && ok "a resolved incident can't be edited" || bad "resolved edit: $r"
r=$(as "$SA" "select public.zella_incident_post_update(''$INC'', ''Posted too late'')::text")
[[ "$r" == *"NOT_OPEN"* ]] && ok "nor given new updates" || bad "resolved post: $r"

if ! zown_now; then
out=$("${P[@]}" -d $DB -f "$RB" 2>&1)
[[ "$out" == *"DRIFT"* ]] && ok "the rollback refuses while updates exist" || bad "rollback with updates: $out"
q "delete from public.platform_incident_updates" > /dev/null   # test updates only; the rollback never deletes updates itself
o1=$("${P[@]}" -d $DB -f "$RB" 2>&1); e1=$?; o2=$("${P[@]}" -d $DB -f "$RB" 2>&1); e2=$?
[ $e1 -eq 0 ] && [ $e2 -eq 0 ] && ok "once there are no updates, the rollback runs, and again once nothing is left" || bad "rollback: $o1 $o2"
v=$(q "select coalesce(to_regclass('public.platform_incident_updates')::text, '') || coalesce(to_regprocedure('public.zella_open_incident_checked(text,text,boolean)')::text, '')") && [ -z "$v" ] && ok "rollback removes the table and functions" || bad "left over"
# marked as the file's own, so it gets past the mark check and is stopped by the shape check
q "create table public.platform_incident_updates (id uuid primary key, incident_id uuid, notified_businesses integer, created_at timestamptz);
   comment on table public.platform_incident_updates is 'zella_incident_updates.sql'" > /dev/null
out=$("${P[@]}" -d $DB -f "$MIG" 2>&1); rc=$?
[ $rc -ne 0 ] && [[ "$out" == *"a different platform_incident_updates table"* ]] && [ "$(q "select to_regprocedure('public.zella_incident_post_update(uuid,text,boolean,uuid)') is null")" = "t" ] && ok "a timeline table of another shape stops the file before anything is installed" || bad "other table: $out"
q "drop table public.platform_incident_updates" > /dev/null
# the same columns and types, but not created by the file (no mark): the file stops, and the rollback never drops it
q "create table public.platform_incident_updates (id uuid primary key, incident_id uuid, body text, notified_businesses integer, created_by uuid, client_ref uuid, created_at timestamptz)" > /dev/null
out=$("${P[@]}" -d $DB -f "$MIG" 2>&1)
[[ "$out" == *"did not create"* ]] && ok "a look alike timeline table the file didn't create stops the file" || bad "look alike: $out"
out=$("${P[@]}" -d $DB -f "$RB" 2>&1)
[[ "$out" == *"was not created by"* ]] && [ -n "$(q "select to_regclass('public.platform_incident_updates')")" ] && ok "and the rollback refuses to drop it" || bad "rollback dropped a look alike: $out"
q "drop table public.platform_incident_updates" > /dev/null
[ -n "$(q "select to_regprocedure('public.zella_open_incident(text,text)')")" ] && ok "zella_open_incident itself is untouched" || bad "open_incident gone"
"${P[@]}" -d $DB -f "$MIG" > /dev/null 2>&1 && ok "applies again after the rollback" || bad "reapply"
# a replay index that doesn't enforce one update per incident and page id stops the file
q "drop index public.platform_incident_updates_client_ref_idx; create index platform_incident_updates_client_ref_idx on public.platform_incident_updates (incident_id, client_ref) where client_ref is not null" > /dev/null
out=$("${P[@]}" -d $DB -f "$MIG" 2>&1); rc=$?
[ $rc -ne 0 ] && [[ "$out" == *"platform_incident_updates_client_ref_idx is not the unique index"* ]] && ok "a replay index that isn't unique stops the file" || bad "non unique index: $out"
q "drop index public.platform_incident_updates_client_ref_idx; create unique index platform_incident_updates_client_ref_idx on public.platform_incident_updates (incident_id) include (client_ref) where client_ref is not null" > /dev/null || { bad "include index fixture"; exit 1; }
out=$("${P[@]}" -d $DB -f "$MIG" 2>&1); rc=$?
[ $rc -ne 0 ] && [[ "$out" == *"platform_incident_updates_client_ref_idx is not the unique index"* ]] && ok "nor one unique on the incident alone, with the ref only included" || bad "include index: $out"
q "drop index public.platform_incident_updates_client_ref_idx" > /dev/null
"${P[@]}" -d $DB -f "$MIG" > /dev/null 2>&1 && [ "$(q "select indisunique from pg_index where indexrelid = 'public.platform_incident_updates_client_ref_idx'::regclass")" = "t" ] && ok "and with it gone the file creates the unique one" || bad "index recreate"
q "create or replace function public.zella_incident_edit(p_incident uuid, p_title text, p_detail text default null) returns boolean language sql security definer set search_path = '' as \$f\$ select true \$f\$" > /dev/null
out=$("${P[@]}" -d $DB -f "$MIG" 2>&1)
[[ "$out" == *"VERSION_MISMATCH"* ]] && ok "a changed function stops the file (VERSION_MISMATCH)" || bad "drift: $out"
out=$("${P[@]}" -d $DB -f "$RB" 2>&1)
[[ "$out" == *"DRIFT"* ]] && ok "and the rollback (DRIFT)" || bad "rollback drift: $out"
q "create or replace function public.zella_public_status() returns jsonb language sql stable as \$f\$ select coalesce(jsonb_agg(i.title), '[]'::jsonb) from public.platform_incidents i \$f\$" > /dev/null
out=$("${P[@]}" -d $DB -f "$MIG" 2>&1)
[[ "$out" == *"shows incident titles"* ]] && ok "a status page that shows incident titles stops the file (an edit must never publish a title)" || bad "title guard: $out"
fi

echo
[ $fails -eq 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
