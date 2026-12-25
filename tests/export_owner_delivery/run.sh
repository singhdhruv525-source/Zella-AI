#!/usr/bin/env bash
# Tests sql/zella_export_owner_delivery.sql (owner decision D-88, 4 Dec 2026) on an ISOLATED copy of production's
# database, never production: the cases fail without the file; the file and its rollback refuse anything but read
# committed and take the schema change lock; the file refuses a drifted function; it applies twice; the cases pass;
# the rollback refuses drift, runs twice and restores production exactly; the file applies again after it. Nothing is
# sent: emails are only written to the outbox, with email_live off except where a case turns it on inside its own
# transaction (rolled back).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=zpr_export_owner_$$   # one database per run, dropped at the end
. "$REPO/tests/lib/isolated_guard.sh"
zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
bash "$REPO/tests/lib/build_live.sh" "$DB" > /dev/null
# the file adds its table to the list of tables an export leaves out (sql/zella_export_list.sql, not applied yet)
[ "$(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAc "select to_regprocedure('public.zella_export_left_out()') is null")" = f ] || psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qX -v ON_ERROR_STOP=1 -f "$REPO/sql/zella_export_list.sql" > /dev/null
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1 -v ON_ERROR_ROLLBACK=off)
MIG="$REPO/sql/zella_export_owner_delivery.sql"
RB="$REPO/sql/rollback/zella_export_owner_delivery_rollback.sql"
state() { "${P[@]}" -c "select md5(string_agg(x, '|' order by x)) from (
  select p.oid::regprocedure::text || md5(pg_get_functiondef(p.oid)) || coalesce(p.proacl::text, '') x from pg_proc p
   where p.pronamespace = 'public'::regnamespace and (p.proname like 'zella_export%' or p.proname like 'zella_owner_export%')
  union all select 'pol:' || polname || coalesce(pg_get_expr(polqual, polrelid), '') from pg_policy where polrelid = 'storage.objects'::regclass
  union all select 'col:' || column_name || data_type from information_schema.columns where table_schema = 'public' and table_name = 'business_export_jobs'
  union all select 'linkcol:' || column_name || data_type from information_schema.columns where table_schema = 'public' and table_name = 'business_export_links'
  union all select 'con:' || conrelid::regclass || conname || pg_get_constraintdef(oid) from pg_constraint where conrelid in ('public.business_export_jobs'::regclass, 'public.platform_emails'::regclass)
  union all select 'idx:' || indexdef from pg_indexes where schemaname = 'public' and tablename in ('business_export_jobs', 'platform_emails')
  union all select 'arch:' || migration || signature from public.zella_function_archive where migration = 'zella_export_owner_delivery') s"; }
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q; }
pass=0; ok() { echo "PASS $1"; pass=$((pass + 1)); }
fail() { echo "FAIL $1"; exit 1; }

before=$(state)
"${P[@]}" -f "$HERE/cases.sql" > /dev/null 2>&1 && fail "the cases passed without the file"
ok "the cases fail on production's database (an admin asks, nothing goes to the owner)"

for f in "$MIG" "$RB"; do
  if out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -f "$f" 2>&1); then fail "$(basename "$f") ran at repeatable read"; fi
  [[ "$out" == *ISOLATION_REQUIRED* ]] || fail "$(basename "$f") at repeatable read: $out"
  grep -qF "select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));" "$f" || fail "$(basename "$f") has no schema change lock"
done
[ "$(state)" = "$before" ] || fail "a refused run changed something"
ok "the file and the rollback take the schema change lock and refuse anything but read committed"

"${P[@]}" -c "alter function public.zella_export_request(uuid,uuid,text) stable" > /dev/null
drift=$(state)
if out=$("${P[@]}" -f "$MIG" 2>&1); then fail "the file applied over a changed zella_export_request"; fi
[[ "$out" == *VERSION_MISMATCH* && "$(state)" == "$drift" ]] || fail "drift refusal: $out"
"${P[@]}" -c "alter function public.zella_export_request(uuid,uuid,text) volatile" > /dev/null
"${P[@]}" -c "create function public.zella_owner_exports(p_business uuid) returns jsonb language sql as 'select null::jsonb'" > /dev/null
drift=$(state)
if out=$("${P[@]}" -f "$MIG" 2>&1); then fail "the file replaced a different zella_owner_exports"; fi
[[ "$out" == *VERSION_MISMATCH* && "$(state)" == "$drift" ]] || fail "new function drift refusal: $out"
"${P[@]}" -c "drop function public.zella_owner_exports(uuid)" > /dev/null
[ "$(state)" = "$before" ] || fail "could not restore after the drift checks"
ok "the file refuses a changed zella_export_request and a different function under a new name, changing nothing (VERSION_MISMATCH)"

"${P[@]}" -f "$MIG" > /dev/null; after=$(state)
"${P[@]}" -f "$MIG" > /dev/null
[ "$(state)" = "$after" ] && [ "$after" != "$before" ] || fail "the second run changed something"
[ "$("${P[@]}" -c "select bool_and(not has_function_privilege('authenticated', p, 'execute') and not has_function_privilege('anon', p, 'execute'))
  from unnest(array['public.zella_export_request(uuid,uuid,text)', 'public.zella_export_unmailed(integer)',
                    'public.zella_export_mail_owner(uuid,text,text,text)']::regprocedure[]) p")" = t ] || fail "a server only function is callable by people"
[ "$("${P[@]}" -c "select bool_and(not has_function_privilege('anon', p, 'execute'))
  from unnest(array['public.zella_owner_export_request(uuid)', 'public.zella_owner_exports(uuid)', 'public.zella_owner_export_seen(uuid)',
                    'public.zella_owner_export_files(uuid)']::regprocedure[]) p")" = t ] || fail "an owner function is callable without signing in"
ok "the file applies twice with the same result; the worker's functions are server only and the owner's need a sign in"

"${P[@]}" -f "$HERE/cases.sql" > /dev/null
ok "cases: (D-92) the email link: stored copy has no usable code, a hash only, server only, opens with no sign in and is audited without the code, a wrong or another business's code fails, an expired link fails, the 24 hours are exact on the server's clock (opens with one second left, not at 24 hours or after), it stops for a gone export or a former owner; only the owner asks (admin, manager, staff, viewer, another business, Zella Voice owner and super admin refused; the admin path says OWNER_ONLY); no Zella Voice approval, a fresh code instead (D-175); one V6 email to the owner who asked, audited; mailed only when sent or queued with email live, never a dry run; only that owner closes the pop-up; only that owner opens the files (never a Zella Voice owner, another business, the other owner, an admin or staff), audited; an expired export and a former owner fail"

"${P[@]}" -c "alter function public.zella_owner_exports(uuid) volatile" > /dev/null
drift=$(state)
if out=$(rollback 2>&1); then fail "the rollback ran over a changed function"; fi
[[ "$out" == *ROLLBACK_DRIFT* && "$(state)" == "$drift" ]] || fail "rollback drift refusal: $out"
"${P[@]}" -c "alter function public.zella_owner_exports(uuid) stable" > /dev/null
[ "$(state)" = "$after" ] || fail "could not restore after the rollback drift check"
ok "the rollback refuses a changed function and changes nothing (ROLLBACK_DRIFT)"

rollback > /dev/null; rollback > /dev/null
[ "$(state)" = "$before" ] || fail "the rollback did not restore production exactly"
ok "the rollback (run twice) restores production's functions, policies and columns exactly"

"${P[@]}" -f "$MIG" > /dev/null
[ "$(state)" = "$after" ] || fail "the file did not apply again after the rollback"
# a mailed export keeps its record through a rollback: the columns stay
"${P[@]}" -c "set session_replication_role = replica;
  insert into public.businesses (id, name) values ('d9000000-0000-4000-8000-000000000001', 'Kept');
  insert into public.business_export_jobs (business_id, business_name, status, requested_by, request_reason, owner_notice_seen_at)
  values ('d9000000-0000-4000-8000-000000000001', 'Kept', 'ready', gen_random_uuid(), 'Asked by the business owner', now())" > /dev/null
rollback > /dev/null
[ "$("${P[@]}" -c "select count(*) from public.business_export_jobs where owner_notice_seen_at is not null")" = 1 ] || fail "the rollback lost a record"
ok "the file applies again after the rollback; a rollback with a used column keeps it and its values"
# the list of tables an export leaves out is also edited by sql/zella_export_file_purge.sql (#700) and
# sql/zella_google_profile_sign_in.sql (#267), each its own entries: any order, each entry kept, the rollback exact
LO="public.zella_export_left_out()"; lomd() { "${P[@]}" -c "select md5(pg_get_functiondef('$LO'::regprocedure))"; }
edit() { "${P[@]}" -c "do \$x\$ declare d text := pg_get_functiondef('$LO'::regprocedure); begin if position(\$a\$$1\$a\$ in d) = 0 then raise exception 'TEST_FAIL no anchor'; end if; execute replace(d, \$a\$$1\$a\$, \$a\$$2\$a\$); end \$x\$" > /dev/null; }
P1="'discount_approvals',"; P2="'discount_approvals', 'export_file_purges',"; G1="'google_lead_keys', "; G2="'google_lead_keys', 'google_profile_candidates', 'google_profile_connections', "
names() { "${P[@]}" -c "select string_agg(table_name, ' ' order by table_name) from public.zella_export_left_out() where table_name in ('export_file_purges', 'google_profile_candidates', 'google_profile_connections', 'business_export_links')"; }
for c in "#700|$P1|$P2||||business_export_links export_file_purges" "#267||||$G1|$G2|business_export_links google_profile_candidates google_profile_connections" "#700 and #267|$P1|$P2||$G1|$G2|business_export_links export_file_purges google_profile_candidates google_profile_connections"; do
  IFS='|' read -r label a1 a2 _ b1 b2 want <<< "$c"; LO0=$(lomd); [ -z "$a1" ] || edit "$a1" "$a2"; [ -z "$b1" ] || edit "$b1" "$b2"; MET=$(lomd)
  "${P[@]}" -f "$MIG" > /dev/null; "${P[@]}" -f "$MIG" > /dev/null; [ "$(names)" = "$want" ] || fail "after $label the list holds: $(names)"
  rollback > /dev/null; rollback > /dev/null; [ "$(lomd)" = "$MET" ] || fail "after $label the rollback gave back another list"
  [ -z "$b1" ] || edit "$b2" "$b1"; [ -z "$a1" ] || edit "$a2" "$a1"; [ "$(lomd)" = "$LO0" ] || fail "the test did not undo its own edit ($label)"
done
ok "after #700, #267 or both, the export's list keeps every entry and the rollback gives back the list it met"
# D-368: with #692 applied, erasing a customer stops the links already emailed to exports that hold them
for f in zella_erase_customer_call_metadata zella_erase_customer_export_copies zella_export_owner_delivery; do "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || fail "$f did not apply"; done
out=$("${P[@]}" -f "$HERE/erase.sql" 2>&1) || fail "erasure and links: $(grep -m1 ERROR <<< "$out")"
ok "(D-368) a link already emailed stops in the same step as the erasure, the file purge off; a waiting email gets no link; an earlier export's and another business's links still open"
echo "ALL PASSED ($pass checks)"
