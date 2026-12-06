#!/usr/bin/env bash
# sql/zella_private_record_access.sql on an isolated copy of production's schema (never production): the behavior
# test (tests/security/private_record_access_test.sql) fails without the file and passes with it (applied twice); the
# rollback (twice) restores production's structure exactly; both files refuse a changed function or read rule
# (VERSION_MISMATCH) and change nothing; the file applies again after the rollback; both take the schema change lock
# and run only at read committed.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=zpr_private_access_$$
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
# the state just before this file: production now while it is not in sql/MANIFEST, the state before it once listed
"$REPO/tests/lib/build_live.sh" "$DB" --until zella_private_record_access
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
T="$REPO/tests/security/private_record_access_test.sql"
F="$REPO/sql/zella_private_record_access.sql"; RB="$REPO/sql/rollback/zella_private_record_access_rollback.sql"
N=0; pass() { N=$((N + 1)); echo "PASS $*"; }
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q; }
fp() { "${P[@]}" -f "$REPO/sql/live/fingerprint.sql" | md5sum | cut -c1-32; }
# this file's objects and the read rule it was written for: definitions, grants and the trigger
objs() {
  "${P[@]}" -c "select coalesce(string_agg(md5(pg_get_functiondef(oid)) || ':' || coalesce(proacl::text, ''), ',' order by proname), 'none')
    from pg_proc where pronamespace = 'public'::regnamespace
      and proname in ('zella_record_private_grants', 'zella_private_record_access_trg', 'zella_can_read_record_secrets', 'zella_can_see_record_file')"
  "${P[@]}" -c "select coalesce(string_agg(pg_get_triggerdef(oid), ','), 'none') from pg_trigger where tgname = 'zella_private_record_access'"
}
TRG="'public.zella_private_record_access_trg()'::regprocedure"; READ="'public.zella_can_read_record_secrets(uuid)'::regprocedure"
drift() { "${P[@]}" -c "do \$\$ begin execute regexp_replace(pg_get_functiondef($1), 'begin', 'begin perform 1;'); end \$\$" > /dev/null; }
saved() { "${P[@]}" -c "select pg_get_functiondef($1)"; }

# docs/admin/DEPLOY_ORDER.md (Private record access, step 1), run exactly as written before the file: it counts every
# staff assignment that reaches private details today, the record itself and an open job that links to one, and not a
# closed job (the read rule ignores its links). A fixture made for the check, rolled back.
CQ=$(awk '/^## /{s = ($0 ~ /^## Private record access/)} s' "$REPO/docs/admin/DEPLOY_ORDER.md" | tr '\n' ' ' \
  | grep -o '`select count(\*) from public.crm_records r [^`]*`' | sed -e 's/^`//' -e 's/`$//' -e 's/  */ /g')
[ -n "$CQ" ] || { echo "FAIL no review count query in docs/admin/DEPLOY_ORDER.md"; exit 1; }
c=$("${P[@]}" -c "begin" -f - -c "$CQ" -c "rollback" 2>&1 <<'SQL'
insert into public.industries (id, name, slug) values ('c7b00000-0000-0000-0000-000000000001', 'Count PA', 'count-pa');
insert into auth.users (id, email, email_confirmed_at) values ('c7b00000-0000-0000-0000-00000000000c', 'tech@count.test', now());
insert into public.businesses (id, name, timezone, is_active, onboarding_status, industry_id)
  values ('c7b00000-0000-0000-0000-0000000000a1', 'Count Co', 'UTC', true, 'active', 'c7b00000-0000-0000-0000-000000000001');
insert into public.business_members (business_id, user_id, role, status)
  values ('c7b00000-0000-0000-0000-0000000000a1', 'c7b00000-0000-0000-0000-00000000000c', 'staff', 'active');
insert into public.crm_record_types (business_id, key, singular, plural, statuses, closed_statuses, fields, enabled) values
 ('c7b00000-0000-0000-0000-0000000000a1', 'units', 'unit', 'units', '[{"key":"open","label":"Open"}]', '{}', '[]', true),
 ('c7b00000-0000-0000-0000-0000000000a1', 'jobs', 'job', 'jobs', '[{"key":"new","label":"New"},{"key":"done","label":"Done"}]', '{done}',
  '[{"key":"unit","label":"Unit","type":"record","target":"units"}]', true);
insert into public.crm_records (id, business_id, type_key, title, status) values
 ('c7b00000-0000-0000-0000-0000000000e1', 'c7b00000-0000-0000-0000-0000000000a1', 'units', 'Boiler', 'open');
insert into public.crm_record_files (business_id, record_id, path, file_name, mime_type, size_bytes, kind, private, status) values
 ('c7b00000-0000-0000-0000-0000000000a1', 'c7b00000-0000-0000-0000-0000000000e1',
  'c7b00000-0000-0000-0000-0000000000a1/c7b00000-0000-0000-0000-0000000000e1/x.jpg', 'code.jpg', 'image/jpeg', 100, 'photo', true, 'ready');
-- an open job assigned to staff that links to the unit (counted), and a closed one (not counted)
insert into public.crm_records (business_id, type_key, title, status, assigned_to, data, closed_at) values
 ('c7b00000-0000-0000-0000-0000000000a1', 'jobs', 'Service', 'new', 'c7b00000-0000-0000-0000-00000000000c',
  '{"unit":"c7b00000-0000-0000-0000-0000000000e1"}', null),
 ('c7b00000-0000-0000-0000-0000000000a1', 'jobs', 'Old service', 'done', 'c7b00000-0000-0000-0000-00000000000c',
  '{"unit":"c7b00000-0000-0000-0000-0000000000e1"}', now());
-- not counted, as the read rules give no access today (CodeAnt, PR #255): an open job linked to an archived unit with a
-- private file, a unit with a private file assigned to a staff member whose membership isn't active, and an open job
-- linked to a unit whose only private file is still being checked and was uploaded by someone else
insert into auth.users (id, email, email_confirmed_at) values ('c7b00000-0000-0000-0000-00000000000d', 'gone@count.test', now());
insert into public.business_members (business_id, user_id, role, status)
  values ('c7b00000-0000-0000-0000-0000000000a1', 'c7b00000-0000-0000-0000-00000000000d', 'staff', 'suspended');
insert into public.crm_records (id, business_id, type_key, title, status, archived_at, assigned_to) values
 ('c7b00000-0000-0000-0000-0000000000e2', 'c7b00000-0000-0000-0000-0000000000a1', 'units', 'Old boiler', 'open', now(), null),
 ('c7b00000-0000-0000-0000-0000000000e3', 'c7b00000-0000-0000-0000-0000000000a1', 'units', 'Gate', 'open', null, 'c7b00000-0000-0000-0000-00000000000d'),
 ('c7b00000-0000-0000-0000-0000000000e4', 'c7b00000-0000-0000-0000-0000000000a1', 'units', 'Shed', 'open', null, null);
insert into public.crm_record_files (business_id, record_id, path, file_name, mime_type, size_bytes, kind, private, status) values
 ('c7b00000-0000-0000-0000-0000000000a1', 'c7b00000-0000-0000-0000-0000000000e2', 'c7b00000-0000-0000-0000-0000000000a1/e2/x.jpg', 'old.jpg', 'image/jpeg', 100, 'photo', true, 'ready'),
 ('c7b00000-0000-0000-0000-0000000000a1', 'c7b00000-0000-0000-0000-0000000000e3', 'c7b00000-0000-0000-0000-0000000000a1/e3/x.jpg', 'gate.jpg', 'image/jpeg', 100, 'photo', true, 'ready'),
 ('c7b00000-0000-0000-0000-0000000000a1', 'c7b00000-0000-0000-0000-0000000000e4', 'c7b00000-0000-0000-0000-0000000000a1/e4/x.jpg', 'shed.jpg', 'image/jpeg', 100, 'photo', true, 'pending');
insert into public.crm_records (business_id, type_key, title, status, assigned_to, data) values
 ('c7b00000-0000-0000-0000-0000000000a1', 'jobs', 'Old boiler check', 'new', 'c7b00000-0000-0000-0000-00000000000c', '{"unit":"c7b00000-0000-0000-0000-0000000000e2"}'),
 ('c7b00000-0000-0000-0000-0000000000a1', 'jobs', 'Shed check', 'new', 'c7b00000-0000-0000-0000-00000000000c', '{"unit":"c7b00000-0000-0000-0000-0000000000e4"}');
SQL
) || { echo "FAIL the deploy order's review count query fails: $CQ: $c"; exit 1; }
[ "$(tail -n1 <<< "$c")" = "1" ] || { echo "FAIL the deploy order's review count missed an open staff job linked to private details, or counted one the read rules give no access to (a closed job, an archived target, an inactive member, a file still being checked): $c"; exit 1; }
pass "the deploy order's review count runs as written and counts open staff jobs linked to private details"

if "${P[@]}" -f "$T" > /dev/null 2>&1; then echo "FAIL the test passed without the migration"; exit 1; fi
pass "the test fails without the migration (staff assign records and reach a gate code)"
before=$(fp); before_objs=$(objs)
"${P[@]}" -f "$F" > /dev/null; after_objs=$(objs); "${P[@]}" -f "$F" > /dev/null
[ "$(objs)" = "$after_objs" ] && [ "$after_objs" != "$before_objs" ] || { echo "FAIL the first apply changed nothing or a second apply changed something"; exit 1; }
pass "applies twice; the second run changes nothing"
out=$("${P[@]}" -f "$T"); echo "$out" | grep -o 'PASS .*'; N=$((N + 1))
[ "$("${P[@]}" -c "select string_agg(r, ',') from (select has_function_privilege(r, 'public.zella_record_private_grants(public.crm_records)', 'execute')::text
     || has_function_privilege(r, 'public.zella_private_record_access_trg()', 'execute')::text r from unnest(array['anon', 'authenticated']) r) x")" = "falsefalse,falsefalse" ] \
  || { echo "FAIL a signed-in user or visitor can call the new functions"; exit 1; }
pass "the new functions are server only (anon and authenticated can't call them)"
rollback > /dev/null; rollback > /dev/null
[ "$(objs)" = "$before_objs" ] && [ "$(fp)" = "$before" ] || { echo "FAIL the rollback did not restore production's structure exactly"; exit 1; }
pass "rollback twice restores production's structure exactly"

# a changed read rule stops the file; a changed trigger function stops the file and the rollback; nothing changes
def=$(saved "$READ"); drift "$READ"
if out=$("${P[@]}" -f "$F" 2>&1); then echo "FAIL the migration applied over a changed read rule"; exit 1; fi
[[ "$out" == *VERSION_MISMATCH* ]] || { echo "FAIL expected VERSION_MISMATCH, got: $out"; exit 1; }
printf '%s;\n' "$def" | "${P[@]}" -f - > /dev/null; [ "$(objs)" = "$before_objs" ] || { echo "FAIL the refused file changed something"; exit 1; }
"${P[@]}" -f "$F" > /dev/null; def=$(saved "$TRG"); drift "$TRG"
if out=$("${P[@]}" -f "$F" 2>&1); then echo "FAIL the migration ran over its own changed function"; exit 1; fi
[[ "$out" == *VERSION_MISMATCH* ]] || { echo "FAIL expected VERSION_MISMATCH, got: $out"; exit 1; }
if out=$(rollback 2>&1); then echo "FAIL the rollback ran over a changed function"; exit 1; fi
[[ "$out" == *VERSION_MISMATCH* ]] || { echo "FAIL expected VERSION_MISMATCH, got: $out"; exit 1; }
printf '%s;\n' "$def" | "${P[@]}" -f - > /dev/null
[ "$(objs)" = "$after_objs" ] || { echo "FAIL a refused run changed something"; exit 1; }
pass "the migration and the rollback both refuse a changed function (VERSION_MISMATCH) and change nothing"
rollback > /dev/null; "${P[@]}" -f "$F" > /dev/null
[ "$(objs)" = "$after_objs" ] || { echo "FAIL the file did not apply again after the rollback"; exit 1; }
pass "applies again after the rollback"

LOCK="select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));"
for f in "$F" "$RB"; do grep -qF "$LOCK" "$f" || { echo "FAIL $(basename "$f") does not take the schema change lock"; exit 1; }; done
pass "the migration and the rollback take the schema change lock before their version check"
# a session holding the lock: the migration waits for it (still waiting after 2 s), then runs
rollback > /dev/null
"${P[@]}" -c "begin; $LOCK select pg_sleep(3); commit;" > /dev/null & h=$!; sleep 1
"${P[@]}" -f "$F" > /dev/null & m=$!; sleep 1
kill -0 $m 2>/dev/null || { echo "FAIL the migration did not wait for the schema change lock"; exit 1; }
wait $h; wait $m; [ "$(objs)" = "$after_objs" ] || { echo "FAIL the migration did not finish after the lock was released"; exit 1; }
pass "the migration waits while another schema change holds the lock, then applies"
for f in "$F" "$RB"; do
  if out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -f "$f" 2>&1); then echo "FAIL $(basename "$f") ran at repeatable read"; exit 1; fi
  [[ "$out" == *ISOLATION_REQUIRED* ]] || { echo "FAIL $(basename "$f") at repeatable read: $out"; exit 1; }
done
[ "$(objs)" = "$after_objs" ] || { echo "FAIL a refused run changed something"; exit 1; }
pass "the migration and the rollback refuse to run unless the transaction is read committed (ISOLATION_REQUIRED)"
echo "ALL PASSED ($N checks)"
