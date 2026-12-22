#!/usr/bin/env bash
# sql/zella_staff_sms_dry_run.sql on an isolated copy of production's schema: the test fails without the file, passes
# with it (applied twice); the rollback (twice) restores production's structure exactly; the file applies again.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=zpr_staff_sms_$$
. "$REPO/tests/lib/own_state.sh" zella_staff_sms_dry_run   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"}
. "$REPO/tests/lib/now_helpers.sh"; zown_sql "$HERE/test.sql"
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
F="$REPO/sql/zella_staff_sms_dry_run.sql"; RB="$REPO/sql/rollback/zella_staff_sms_dry_run_rollback.sql"
fp() { "${P[@]}" -f "$REPO/sql/live/fingerprint.sql" | md5sum | cut -c1-32; }
if "${P[@]}" -f "$HERE/test.sql" > /dev/null 2>&1; then echo "FAIL the test passed without the migration"; exit 1; fi
echo "PASS the test fails without the migration"
before=$(fp)
# one schema change at a time: the file and the rollback refuse anything but read committed, and nothing changes
if PGOPTIONS='-c default_transaction_isolation=serializable' "${P[@]}" -f "$F" > /dev/null 2>&1; then echo "FAIL the file ran at serializable"; exit 1; fi
if PGOPTIONS='-c default_transaction_isolation=serializable' "${P[@]}" -f "$RB" > /dev/null 2>&1; then echo "FAIL the rollback ran at serializable"; exit 1; fi
[ "$(fp)" = "$before" ] || { echo "FAIL a refused run changed something"; exit 1; }
echo "PASS the file and the rollback run only at read committed"
"${P[@]}" -f "$F"; "${P[@]}" -f "$F"
"${P[@]}" -f "$HERE/test.sql"
"$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q
"$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q
[ "$(fp)" = "$before" ] || { echo "FAIL the rollback did not restore production's structure exactly"; exit 1; }
echo "PASS rollback twice restores production's structure exactly"
"${P[@]}" -f "$F"
echo "PASS applies again after the rollback"
# a dry run row survives the rollback as 'skipped' with its reason, and the column is kept while it holds one
"${P[@]}" -c "insert into public.businesses (id, name) values ('e6000000-0000-0000-0000-0000000000cc', 'Rollback C');
  insert into public.staff_notifications (business_id, kind, severity, title, sms_status, sms_reason) values ('e6000000-0000-0000-0000-0000000000cc', 'transfer_failures', 'urgent', 'Kept', 'dry_run', 'sms_live_off')"
"$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>/dev/null
[ "$("${P[@]}" -c "select sms_status || ':' || sms_reason from public.staff_notifications where title = 'Kept'")" = "skipped:sms_live_off" ] \
  || { echo "FAIL a dry run row was not kept as skipped with its reason"; exit 1; }
echo "PASS the rollback keeps recorded rows (dry run becomes skipped, reason kept)"
"${P[@]}" -c "delete from public.staff_notifications where title = 'Kept'; delete from public.businesses where id = 'e6000000-0000-0000-0000-0000000000cc'; alter table public.staff_notifications drop column sms_reason"
"${P[@]}" -f "$F"
# a changed function stops the rollback, and nothing changes
"${P[@]}" -c "do \$\$ begin execute replace(pg_get_functiondef('public.zella_mark_staff_sms()'::regprocedure), 'v_off text;', 'v_off text; -- changed'); end \$\$"
if "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>/dev/null; then echo "FAIL the rollback ran over a changed function"; exit 1; fi
[ "$("${P[@]}" -c "select count(*) from public.zella_function_archive where migration = 'zella_staff_sms_dry_run'")" = "3" ] || { echo "FAIL the refused rollback changed something"; exit 1; }
echo "PASS a changed function stops the rollback and nothing changes"
if "${P[@]}" -f "$F" > /dev/null 2>&1; then echo "FAIL the file applied over a changed function"; exit 1; fi
echo "PASS a changed function stops the file (VERSION_MISMATCH)"
