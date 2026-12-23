#!/usr/bin/env bash
# sql/zella_business_staff_notes.sql on an ISOLATED copy of the production schema (never production). Test data only.
# Checks: applies, and applies again; a Zella Voice owner adds a note (audited with its id and length, never its text);
# an empty or too long note is refused; a read only admin lists notes but can't add or remove; a business member and a
# signed in stranger can't list, add or read the table; another admin can't remove someone else's note, but removes
# their own, and the owner removes anyone's, each with a reason (audited, never visible to the business); removed notes aren't listed; newest first and
# the limit cap; an unknown business is refused; the rollback (run twice) drops the functions and keeps every note;
# applying again shows them again; a different table of the same name stops the file.
# Staff notes stay out of whole business exports even after rollback.
#   tests/business_staff_notes/run.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${DB:-zstaffnotes_$$}
. "$REPO/tests/lib/own_state.sh" zella_business_staff_notes   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
trap '"${P[@]}" -d postgres -c "drop database if exists $DB" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; exit 1; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d $DB -c "$1"; }
if [ -z "$(q "select to_regprocedure('public.zella_export_tables()')")" ]; then
  "${P[@]}" -d "$DB" -f "$REPO/sql/zella_business_export.sql" > /dev/null || exit 1
fi
export_before=$(q "select md5(pg_get_functiondef('public.zella_export_tables()'::regprocedure))")
OWNER=f4000000-0000-0000-0000-000000000001; OPS=f4000000-0000-0000-0000-000000000002; RO=f4000000-0000-0000-0000-000000000003
MEMBER=f4000000-0000-0000-0000-000000000004; STRANGER=f4000000-0000-0000-0000-000000000005
q "insert into auth.users (id, email, email_confirmed_at) values ('$OWNER', 'owner@notes.test', now()), ('$OPS', 'ops@notes.test', now()),
   ('$RO', 'readonly@notes.test', now()), ('$MEMBER', 'member@notes.test', now()), ('$STRANGER', 'stranger@notes.test', now());
   -- an admin's email address must be verified (zella_platform_admin_email_check)
   insert into auth.identities (user_id, provider, email, identity_data) select u.id, 'email', u.email, jsonb_build_object('sub', u.id, 'email', u.email, 'email_verified', true) from auth.users u where not exists (select 1 from auth.identities i where i.user_id = u.id)" > /dev/null || exit 1
# test admins: the role trigger of an older schema copy may only know some roles, so it is skipped for these inserts
q "set session_replication_role = replica; insert into public.platform_admins (user_id, role, is_active) values
   ('$OWNER', 'zella_owner', true), ('$OPS', 'platform_operations', true), ('$RO', 'read_only_admin', true)" > /dev/null || exit 1
q "delete from public.platform_role_permissions where role in ('platform_operations', 'read_only_admin');
   insert into public.platform_role_permissions (role, permission) values ('platform_operations', 'businesses.view'),
   ('platform_operations', 'businesses.manage'), ('read_only_admin', 'businesses.view')" > /dev/null || exit 1
BIZ=$(q "insert into public.businesses (name, industry_id) select 'Notes Test', id from public.industries i order by coalesce(to_jsonb(i) ->> 'launch_state', 'launched') = 'launched' desc, i.name limit 1 returning id" | head -1)
q "insert into public.business_members (business_id, user_id, role, status) values ('$BIZ', '$MEMBER', 'owner', 'active')" > /dev/null || exit 1

# runs one statement as a signed in person (two step verified) and prints its text result, or ERR:<message>
as() { q "do \$\$ declare v text; begin perform set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  set local role authenticated; begin execute \$q\$$2\$q\$ into v; exception when others then v := 'ERR:' || sqlerrm; end; reset role; raise notice 'V=%', v; end \$\$" 2>&1 | sed -n 's/.*V=//p'; }

if ! zown_now; then
"${P[@]}" -d $DB -f "$REPO/sql/zella_business_staff_notes.sql" > /dev/null 2>&1 && ok "applies" || { bad "applies"; "${P[@]}" -d $DB -f "$REPO/sql/zella_business_staff_notes.sql" 2>&1 | tail -3; exit 1; }
"${P[@]}" -d $DB -f "$REPO/sql/zella_business_staff_notes.sql" > /dev/null 2>&1 && ok "applies again (idempotent)" || bad "second apply"
fi

v=$(as $OWNER "select (public.zella_admin_business_note_add('$BIZ', '  Owner prefers email, not calls  ') ->> 'body')")
[ "$v" = "Owner prefers email, not calls" ] && ok "the owner adds a note (trimmed)" || bad "add: $v"
N1=$(q "select id from public.business_staff_notes where business_id = '$BIZ'")
export_excludes_notes() {
  [ "$(q "select 'calls' = any(t) and not ('business_staff_notes' = any(t)) from public.zella_export_tables() t")" = "t" ]
}
export_excludes_notes && ok "whole business exports omit staff notes and still list calls" || bad "export table list"
J=$(q "insert into public.business_export_jobs (business_id, business_name, status, requested_by, request_reason, claim_token)
       values ('$BIZ', 'Notes Test', 'running', '$OWNER', 'Test export', gen_random_uuid()) returning id")
out=$(q "select public.zella_export_rows(id, claim_token, 'business_staff_notes', null, 1)
         from public.business_export_jobs where id = '$J'" 2>&1)
[[ "$out" == *"NOT_EXPORTED: business_staff_notes"* ]] && ok "export row reads refuse staff notes" || bad "export rows: $out"
a=$(q "select action || '|' || entity_type || '|' || (new_data ->> 'length') || '|' || (new_data::text like '%prefers%')::text || '|' || (user_id = '$OWNER')::text
       from public.audit_logs where entity_id = '$N1'")
[ "$a" = "business.note_added|business_staff_note|30|false|true" ] && ok "audited as business.note_added with id and length, never the text" || bad "audit: $a"
v=$(as $OWNER "select public.zella_admin_business_note_add('$BIZ', '   ')::text"); [[ "$v" == *NOTE_EMPTY* ]] && ok "an empty note is refused" || bad "empty: $v"
v=$(as $OWNER "select public.zella_admin_business_note_add('$BIZ', repeat('a', 2001))::text"); [[ "$v" == *NOTE_TOO_LONG* ]] && ok "a note over 2000 characters is refused" || bad "long: $v"
v=$(as $OWNER "select (public.zella_admin_business_note_add('$BIZ', repeat('b', 2000)) ->> 'id') is not null"); [ "$v" = "true" ] && ok "2000 characters are accepted" || bad "2000: $v"
v=$(as $OWNER "select public.zella_admin_business_note_add('00000000-0000-0000-0000-000000000009', 'x')::text"); [[ "$v" == *NOT_FOUND* ]] && ok "an unknown business is refused" || bad "unknown: $v"

v=$(as $RO "select (r ->> 'total') || '|' || (r ->> 'canAdd') || '|' || (r -> 'rows' -> 0 ->> 'canRemove') || '|' || (r -> 'rows' -> 1 ->> 'author_email') from public.zella_admin_business_notes('$BIZ') r")
[ "$v" = "2|false|false|owner@notes.test" ] && ok "a read only admin lists the notes, with authors, and may not add or remove" || bad "readonly list: $v"
v=$(as $RO "select public.zella_admin_business_note_add('$BIZ', 'x')::text"); [[ "$v" == *NOT_ALLOWED* ]] && ok "a read only admin can't add" || bad "readonly add: $v"
v=$(as $RO "select public.zella_admin_business_note_remove('$N1', 'not mine')::text"); [[ "$v" == *NOT_ALLOWED* ]] && ok "a read only admin can't remove" || bad "readonly remove: $v"
for who in $MEMBER $STRANGER; do
  v=$(as $who "select public.zella_admin_business_notes('$BIZ')::text"); [[ "$v" == *NOT_ALLOWED* ]] && ok "not an admin ($who): can't list" || bad "list as $who: $v"
  v=$(as $who "select public.zella_admin_business_note_add('$BIZ', 'x')::text"); [[ "$v" == *NOT_ALLOWED* ]] && ok "not an admin ($who): can't add" || bad "add as $who: $v"
  v=$(as $who "select count(*)::text from public.business_staff_notes"); [[ "$v" == ERR* ]] && ok "not an admin ($who): can't read the table ($v)" || bad "table as $who: $v"
done
v=$(as $RO "select count(*)::text from public.business_staff_notes"); [[ "$v" == ERR* ]] && ok "even an admin can't read the table directly, only through the functions" || bad "table as admin: $v"

v=$(as $OPS "select (public.zella_admin_business_note_add('$BIZ', 'Waiting on their new number') ->> 'mine')"); [ "$v" = "true" ] && ok "an admin with businesses.manage adds a note" || bad "ops add: $v"
N2=$(q "select id from public.business_staff_notes where body = 'Waiting on their new number'")
v=$(as $OPS "select (r -> 'rows' -> 0 ->> 'body') || '|' || (r -> 'rows' -> 0 ->> 'canRemove') || '|' || (r -> 'rows' -> 2 ->> 'canRemove') from public.zella_admin_business_notes('$BIZ') r")
[ "$v" = "Waiting on their new number|true|false" ] && ok "newest first; another admin may remove only their own note" || bad "ops list: $v"
v=$(as $OPS "select public.zella_admin_business_note_remove('$N1', 'Not needed any more')::text"); [[ "$v" == *NOT_YOUR_NOTE* ]] && ok "another admin can't remove the owner's note" || bad "ops remove other: $v"
v=$(as $OPS "select public.zella_admin_business_note_remove('$N2', '')::text"); [[ "$v" == *REASON_REQUIRED* ]] && ok "removing needs a reason" || bad "no reason: $v"
v=$(as $OPS "select (public.zella_admin_business_note_remove('$N2', 'Number arrived') ->> 'removed')"); [ "$v" = "true" ] && ok "an admin removes their own note" || bad "ops remove own: $v"
v=$(as $OWNER "select (public.zella_admin_business_note_remove('$N1', 'Owner now takes calls') ->> 'removed')"); [ "$v" = "true" ] && ok "the owner removes a note" || bad "owner remove: $v"
v=$(as $OWNER "select public.zella_admin_business_note_remove('$N1', 'Again please')::text"); [[ "$v" == *NOT_FOUND* ]] && ok "a removed note can't be removed again" || bad "remove twice: $v"
v=$(as $OWNER "select (r ->> 'total') || '|' || jsonb_array_length(r -> 'rows') from public.zella_admin_business_notes('$BIZ') r"); [ "$v" = "1|1" ] && ok "removed notes aren't listed" || bad "after remove: $v"
c=$(q "select count(*) || '|' || string_agg(new_data ->> 'reason', ',' order by created_at) from public.audit_logs where action = 'business.note_removed'")
[ "$c" = "2|Number arrived,Owner now takes calls" ] && ok "each removal audited as business.note_removed with its reason" || bad "remove audit: $c"
k=$(q "select count(*) from public.business_staff_notes where removed_at is not null"); [ "$k" = "2" ] && ok "removed notes are kept, marked removed" || bad "kept: $k"
c=$(q "select count(*) filter (where business_id is null and new_data ->> 'business_id' = '$BIZ') || '|' || count(*) from public.audit_logs where action like 'business.note_%'")
[ "$c" = "5|5" ] && ok "note audit rows (3 added, 2 removed) name the business inside the row, not in business_id" || bad "audit business: $c"
v=$(as $MEMBER "select count(*)::text from public.audit_logs where action like 'business.note_%' or entity_type = 'business_staff_note'")
[ "$v" = "0" ] && ok "the business's owner can't see that notes were added or removed" || bad "member sees audit: $v"

for i in $(seq 1 105); do q "insert into public.business_staff_notes (business_id, author_id, body, created_at) values ('$BIZ', '$OWNER', 'bulk $i', now() + interval '$i seconds')" > /dev/null; done
v=$(as $OWNER "select jsonb_array_length(r -> 'rows') || '|' || (r -> 'rows' -> 0 ->> 'body') || '|' || (r ->> 'total') from public.zella_admin_business_notes('$BIZ', 500) r")
[ "$v" = "100|bulk 105|106" ] && ok "at most 100 a call, newest first, total exact" || bad "limit: $v"

if ! zown_now; then
"${P[@]}" -d $DB -f "$REPO/sql/rollback/zella_business_staff_notes_rollback.sql" > /dev/null 2>&1 && ok "rollback" || bad "rollback"
"${P[@]}" -d $DB -f "$REPO/sql/rollback/zella_business_staff_notes_rollback.sql" > /dev/null 2>&1 && ok "rollback again (idempotent)" || bad "rollback again"
c=$(q "select (to_regprocedure('public.zella_admin_business_notes(uuid,integer)') is null)::text || '|' || (select count(*) from public.business_staff_notes)")
[ "$c" = "true|108" ] && ok "rollback drops the functions and keeps every note" || bad "after rollback: $c"
[ "$(q "select md5(pg_get_functiondef('public.zella_export_tables()'::regprocedure))")" = "$export_before" ] && ok "original exporter restored" || bad "exporter definition after rollback"
export_excludes_notes && ok "rollback keeps staff notes out of exports" || bad "export table list after rollback"
"${P[@]}" -d $DB -f "$REPO/sql/zella_business_staff_notes.sql" > /dev/null 2>&1 && ok "applies again after the rollback" || bad "reapply"
v=$(as $OWNER "select (r ->> 'total') from public.zella_admin_business_notes('$BIZ') r"); [ "$v" = "106" ] && ok "and the notes show again" || bad "after reapply: $v"

"$REPO/tests/lib/build_live.sh" "${DB}_x" ${zown_until:+--until "$zown_until"} > /dev/null
"${P[@]}" -d ${DB}_x -c "create table public.business_staff_notes (id int)" > /dev/null
out=$("${P[@]}" -d ${DB}_x -f "$REPO/sql/zella_business_staff_notes.sql" 2>&1)
[[ "$out" == *"VERSION_MISMATCH: a different business_staff_notes table"* ]] && ok "a different table of the same name stops the file" || bad "conflict: $out"
fi
"${P[@]}" -d postgres -c "drop database if exists ${DB}_x" > /dev/null

"${P[@]}" -d postgres -c "drop database if exists $DB" > /dev/null
echo "fails=$fails"; [ $fails -eq 0 ]
