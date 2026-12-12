#!/usr/bin/env bash
# sql/zella_admin_attention.sql on an ISOLATED copy of production's database (tests/lib/build_live.sh). Never production.
# Apply, apply again, rollback twice, apply again; drift refused both ways; who may call it; what each role sees; what
# counts (open, urgent, last 24 hours) and what doesn't; most urgent first.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# a run-unique database, dropped when the run ends (a fixed name let two runs drop each other's database: CodeAnt on
# #776, the 7 Dec zella_fixc lesson)
DB=zt_admin_attention_$$_$RANDOM
DROP_DB_AT_END=1
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
# dropped at the end only once the guard has confirmed the isolated test server, and only a name this run made up
# ... and only the very database this run built: its OID is recorded after each build (DB_OID), and one that
# no longer has it is left alone (CodeAnt on #776)
zdb_oid() { psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "select oid from pg_database where datname = '$DB'" 2> /dev/null; }
zdrop_own() { local o; o=$(zdb_oid); { [ -n "$o" ] && [ "$o" = "${DB_OID:-}" ]; } || return 0
  psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists \"$DB\" with (force)" > /dev/null 2>&1 \
    || { echo "FAIL cleanup: $DB could not be dropped; drop it by this exact name"; return 1; }; }
DB_OID=""
[ -n "${DROP_DB_AT_END:-}" ] && trap 'rc=$?; zdrop_own || rc=1; exit $rc' EXIT   # a failed drop fails the run
"$REPO/tests/lib/build_live.sh" $DB || exit 1
DB_OID=$(zdb_oid)
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1"; }
code() { "${P[@]}" -c "$1" 2>&1 | sed -nE 's/^ERROR: +([A-Za-z_]+).*/\1/p' | head -1; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_admin_attention.sql"; RB="$REPO/sql/rollback/zella_admin_attention_rollback.sql"
exists() { q "select to_regprocedure('public.zella_admin_attention()') is not null"; }

# 1. apply, again, rollback twice, apply again
"${P[@]}" -f "$F" > /dev/null && [ "$(exists)" = t ] && ok "applies" || bad "apply"
"${P[@]}" -f "$F" > /dev/null && ok "applies again (safe to run twice)" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null && [ "$(exists)" = f ] && ok "rollback removes it" || bad "rollback"
"${P[@]}" -f "$RB" > /dev/null && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null && [ "$(exists)" = t ] && ok "applies again after the rollback" || bad "re-apply"

# 2. drift: a changed function is refused by both files, and nothing changes
q "create or replace function public.zella_admin_attention() returns jsonb language sql stable as \$\$ select '[]'::jsonb \$\$"
before=$(q "select md5(pg_get_functiondef('public.zella_admin_attention()'::regprocedure))")
[ "$("${P[@]}" -f "$F" 2>&1 | grep -c VERSION_MISMATCH)" -ge 1 ] && ok "apply refuses a different function (VERSION_MISMATCH)" || bad "apply drift"
[ "$("${P[@]}" -f "$RB" 2>&1 | grep -c ROLLBACK_DRIFT)" -ge 1 ] && ok "rollback refuses a changed function (ROLLBACK_DRIFT)" || bad "rollback drift"
[ "$(q "select md5(pg_get_functiondef('public.zella_admin_attention()'::regprocedure))")" = "$before" ] && ok "nothing changed on refusal" || bad "changed on refusal"
q "drop function public.zella_admin_attention()"; "${P[@]}" -f "$F" > /dev/null || bad "restore"

# 3. people: platform admins by role, a business owner, and grants
# zella_owner holds every permission without rows; the other roles get exactly these
q "insert into public.platform_role_permissions (role, permission) values
  ('billing_admin','businesses.view'),('billing_admin','billing.view'),
  ('security_admin','businesses.view'),('security_admin','security.view') on conflict do nothing" > /dev/null
# invited and never signed in: allowed as an admin by zella_platform_admin_email_check
q "insert into auth.users (id, email, invited_at) select ('a1000000-0000-0000-0000-00000000000' || n)::uuid, r || '@attention.test', now()
     from (values (1,'zella_owner'),(2,'billing_admin'),(3,'security_admin'),(4,'member')) x(n, r)" > /dev/null
q "insert into public.platform_admins (user_id, role) select ('a1000000-0000-0000-0000-00000000000' || n)::uuid, r
     from (values (1,'zella_owner'),(2,'billing_admin'),(3,'security_admin')) x(n, r)" > /dev/null
as() { # user number, then the select; prints the answer or the error code
  "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', 'a1000000-0000-0000-0000-00000000000$1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
    set local role authenticated; $2; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\)' | grep . | tail -1
}
[ "$(q "select has_function_privilege('anon', 'public.zella_admin_attention()', 'execute')")" = f ] && ok "signed-out callers can't run it" || bad "anon can execute"
refused=$("${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', 'a1000000-0000-0000-0000-000000000004', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  set local role authenticated; select public.zella_admin_attention(); commit;" 2>&1 | sed -nE 's/^ERROR: +([A-Za-z_]+).*/\1/p' | head -1)
[ "$refused" = NOT_ALLOWED ] && ok "a signed-in user who isn't a platform admin is refused (NOT_ALLOWED)" || bad "non-admin: ${refused:-not refused}"
[ "$(as 1 "select public.zella_admin_attention()")" = "[]" ] && ok "nothing waiting: an empty list, never made-up items" || bad "empty: $(as 1 "select public.zella_admin_attention()")"

# 4. items: what counts and what doesn't
BIZ=$(q "insert into public.businesses (name, industry_id) select 'Attention Test', id from public.industries limit 1 returning id" | head -1)
q "insert into public.platform_alerts (kind, title, severity, status) values ('t_urgent', 'urgent open', 'urgent', 'open'), ('t_resolved', 'urgent resolved', 'urgent', 'resolved'), ('t_warning', 'warning open', 'warning', 'open')" > /dev/null
q "insert into public.platform_incidents (title, status) values ('open one', 'open'), ('resolved one', 'resolved')" > /dev/null
q "insert into public.business_verification_documents (business_id, kind, file_path, file_name, mime_type, size_bytes, status) values
   ('$BIZ', 'business_registration', 'a/1.pdf', '1.pdf', 'application/pdf', 1, 'pending_review'), ('$BIZ', 'owner_identity', 'a/2.pdf', '2.pdf', 'application/pdf', 1, 'verified')" > /dev/null
q "insert into public.automation_dead_letters (source_table, source_id, reason, status) values ('t', gen_random_uuid(), 'r', 'open'), ('t', gen_random_uuid(), 'r', 'dismissed')" > /dev/null
# an outgoing text names its customer and that customer's number (production's dispatch destination guard refuses any
# other outgoing row since 9 Dec 2026): a fake test customer of this business
CUS=$(q "insert into public.customers (business_id, first_name, phone) values ('$BIZ', 'Attention', '+15555550100') returning id" | head -1)
q "insert into public.sms_messages (business_id, customer_id, to_number, direction, status, created_at) values ('$BIZ', '$CUS', '+15555550100', 'outbound', 'failed', now() - interval '1 hour'), ('$BIZ', '$CUS', '+15555550100', 'outbound', 'failed', now() - interval '2 days'), ('$BIZ', '$CUS', '+15555550100', 'outbound', 'sent', now())" > /dev/null
kinds() { as "$1" "select string_agg((e->>'kind') || '=' || (e->>'count'), ' ' order by o) from jsonb_array_elements(public.zella_admin_attention()) with ordinality x(e, o)"; }
OWNER=$(kinds 1)
[ "$OWNER" = "alert_urgent=1 incident_open=1 document_review=1 dead_letter=1 message_failed=1" ] && ok "owner sees each open item once, most urgent first: $OWNER" || bad "owner list: $OWNER"
[ "$(kinds 2)" = "alert_urgent=1 incident_open=1 dead_letter=1 message_failed=1" ] && ok "billing admin doesn't see documents to review (needs businesses.manage)" || bad "billing admin: $(kinds 2)"
[ "$(kinds 3)" = "alert_urgent=1 incident_open=1 dead_letter=1 message_failed=1" ] && ok "security admin sees only what its permissions allow" || bad "security admin: $(kinds 3)"
[ "$(as 1 "select (public.zella_admin_attention()->0->>'oldest_at') is not null")" = t ] && ok "each item says how long it has waited (oldest_at)" || bad "oldest_at missing"
echo "$((fails)) failed"; [ $fails -eq 0 ]
