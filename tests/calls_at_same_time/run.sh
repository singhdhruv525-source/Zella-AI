#!/usr/bin/env bash
# sql/zella_calls_at_same_time.sql (D-105) on an isolated copy of production's schema before it (never production):
# on top of the price list v11 (sql/zella_admin_plans_page.sql and sql/zella_pricing_v11.sql, applied first, since only
# they allow core, nova, apex and custom plans), the behavior checks fail without the file and pass with it (applied
# twice); on production's state without the price list, base plans keep today's rule; the rollback (twice) restores the
# function, its grants and the structure exactly; both files refuse a function that drifted; both refuse
# to run outside read committed and take the schema change lock; the file applies again after the rollback.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${ZPG_DB:-zpr_samecalls_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
"$REPO/tests/lib/build_live.sh" "$DB" --until zella_calls_at_same_time
NOV11=${DB}_nov11; "$REPO/tests/lib/build_live.sh" "$NOV11" --until zella_calls_at_same_time
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" -qc "drop database if exists $NOV11" > /dev/null 2>&1' EXIT
"${P[@]}" -f "$REPO/sql/zella_admin_plans_page.sql" > /dev/null 2>&1; "${P[@]}" -f "$REPO/sql/zella_pricing_v11.sql" > /dev/null 2>&1
F="$REPO/sql/zella_calls_at_same_time.sql"; RB="$REPO/sql/rollback/zella_calls_at_same_time_rollback.sql"
T="$HERE/behavior.sql"
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q; }
fp() { "${P[@]}" -f "$REPO/sql/live/fingerprint.sql" | md5sum | cut -c1-32; }
fns() { "${P[@]}" -c "select string_agg(md5(pg_get_functiondef(oid)) || ':' || coalesce(proacl::text, '') || ':' || proowner::regrole::text, ',' order by oid::regprocedure::text) from pg_proc where proname in ('zella_assistant_for_call', 'zella_concurrent_call_limit', 'zella_admin_set_concurrent_calls', 'zella_admin_concurrent_call_reasons')"; }
TRG="'public.zella_assistant_for_call(text,text,text)'::regprocedure"
drift() { "${P[@]}" -c "do \$\$ begin execute regexp_replace(pg_get_functiondef($TRG), 'begin', 'begin perform 1;'); end \$\$" > /dev/null; }
saved() { "${P[@]}" -c "select pg_get_functiondef($TRG)"; }

if "${P[@]}" -f "$T" > /dev/null 2>&1; then echo "FAIL the behavior checks passed without the migration"; exit 1; fi
echo "PASS the behavior checks fail without the migration (every business gets the platform's 10)"
Q=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$NOV11" -qtAX -v ON_ERROR_STOP=1)
"${Q[@]}" -f "$F" > /dev/null
r=$("${Q[@]}" -c "begin; insert into public.businesses (id, name, timezone) values ('cc000000-0000-0000-0000-0000000000e0', 'Plain', 'UTC');
  update public.platform_settings set value = '6' where key = 'voice_max_concurrent_calls';
  select public.zella_concurrent_call_limit('cc000000-0000-0000-0000-0000000000e0'); rollback;" | grep -E '^[0-9]+$')
[ "$r" = 6 ] || { echo "FAIL without the price list a business should keep the platform setting, got $r"; exit 1; }
echo "PASS applies on production's state without the price list, where every business keeps today's rule"
before=$(fp); before_fns=$(fns)
if out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -f "$F" 2>&1); then echo "FAIL the file ran outside read committed"; exit 1; fi
[[ "$out" == *ISOLATION_REQUIRED* ]] && [ "$(fns)" = "$before_fns" ] || { echo "FAIL expected ISOLATION_REQUIRED and no change, got: $out"; exit 1; }
"${P[@]}" -f "$F" > /dev/null; after_fns=$(fns); "${P[@]}" -f "$F" > /dev/null
[ "$(fns)" = "$after_fns" ] && [ "$after_fns" != "$before_fns" ] || { echo "FAIL the first apply changed nothing or a second apply changed the functions"; exit 1; }
echo "PASS refuses outside read committed; applies, and a second run changes nothing"
"${P[@]}" -f "$T" | grep -o 'PASS .*'
rollback > /dev/null; rollback > /dev/null
[ "$(fns)" = "$before_fns" ] || { echo "FAIL the rollback did not restore the three functions and their grants exactly"; exit 1; }
[ "$(fp)" = "$before" ] || { echo "FAIL the rollback did not restore production's structure exactly"; exit 1; }
if "${P[@]}" -f "$T" > /dev/null 2>&1; then echo "FAIL the behavior checks still pass after the rollback"; exit 1; fi
echo "PASS rollback twice restores the functions, their grants and production's structure exactly"
def=$(saved); drift
if out=$("${P[@]}" -f "$F" 2>&1); then echo "FAIL the migration applied over a drifted function"; exit 1; fi
[[ "$out" == *VERSION_MISMATCH* ]] || { echo "FAIL expected VERSION_MISMATCH, got: $out"; exit 1; }
printf '%s;\n' "$def" | "${P[@]}" -f - > /dev/null
"${P[@]}" -f "$F" > /dev/null; def=$(saved); drift
if out=$(rollback 2>&1); then echo "FAIL the rollback ran over a drifted function"; exit 1; fi
[[ "$out" == *ROLLBACK_DRIFT* ]] || { echo "FAIL expected ROLLBACK_DRIFT, got: $out"; exit 1; }
printf '%s;\n' "$def" | "${P[@]}" -f - > /dev/null
[ "$(fns)" = "$after_fns" ] || { echo "FAIL the refused rollback changed something"; exit 1; }
echo "PASS the migration (VERSION_MISMATCH) and the rollback (ROLLBACK_DRIFT) both refuse a function that drifted"
rollback > /dev/null; "${P[@]}" -f "$F" > /dev/null
[ "$(fns)" = "$after_fns" ] || { echo "FAIL the file did not apply again after the rollback"; exit 1; }
"${P[@]}" -f "$T" > /dev/null
echo "PASS applies again after the rollback, and the behavior checks pass again"
# the reasons table (TEN-9 on #287): a table of that name in another shape is refused, never used; once a reason is
# kept, the rollback keeps the table and its rows (DB-4), a second run still succeeds, and the file applies over it
# every part of its definition counts (CodeAnt P2 on #287): columns, defaults, constraints, indexes and triggers
RT=public.concurrent_call_limit_reasons
tshape() { "${P[@]}" -c "select md5(string_agg(x, ',' order by x)) from (
  select a.attname || format_type(a.atttypid, a.atttypmod) || a.attnotnull || coalesce(pg_get_expr(d.adbin, d.adrelid), '') x
    from pg_attribute a left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum where a.attrelid = '$RT'::regclass and a.attnum > 0 and not a.attisdropped
  union all select pg_get_constraintdef(oid) from pg_constraint where conrelid = '$RT'::regclass
  union all select pg_get_indexdef(indexrelid) from pg_index where indrelid = '$RT'::regclass
  union all select tgname from pg_trigger where tgrelid = '$RT'::regclass and not tgisinternal) s"; }
mine_t=$(tshape)
while IFS='|' read -r change undo; do
  "${P[@]}" -c "$change" > /dev/null; changed=$(tshape)
  if out=$("${P[@]}" -f "$F" 2>&1); then echo "FAIL the file used a reasons table changed by: $change"; exit 1; fi
  [[ "$out" == *VERSION_MISMATCH* ]] && [ "$(tshape)" = "$changed" ] || { echo "FAIL expected VERSION_MISMATCH and no change for: $change, got: $out"; exit 1; }
  "${P[@]}" -c "$undo" > /dev/null
  [ "$(tshape)" = "$mine_t" ] || { echo "FAIL could not undo: $change"; exit 1; }
done <<SHAPES
alter table $RT add column note text|alter table $RT drop column note
alter table $RT alter column id drop default|alter table $RT alter column id set default gen_random_uuid()
alter table $RT alter column created_at drop default|alter table $RT alter column created_at set default now()
alter table $RT drop constraint concurrent_call_limit_reasons_reason_check|alter table $RT add constraint concurrent_call_limit_reasons_reason_check check (length(reason) between 3 and 500)
alter table $RT drop constraint concurrent_call_limit_reasons_business_id_fkey|alter table $RT add constraint concurrent_call_limit_reasons_business_id_fkey foreign key (business_id) references public.businesses (id) on delete cascade
drop index public.concurrent_call_limit_reasons_business_idx; create index concurrent_call_limit_reasons_business_idx on $RT (business_id)|drop index public.concurrent_call_limit_reasons_business_idx; create index concurrent_call_limit_reasons_business_idx on $RT (business_id, created_at desc)
create trigger zz_extra before insert on $RT for each row execute function suppress_redundant_updates_trigger()|drop trigger zz_extra on $RT
SHAPES
"${P[@]}" -c "insert into public.businesses (id, name, timezone) values ('cc000000-0000-0000-0000-0000000000d1', 'Kept reason', 'UTC');
  insert into public.concurrent_call_limit_reasons (business_id, audit_log_id, set_by, old_limit, new_limit, reason)
  values ('cc000000-0000-0000-0000-0000000000d1', gen_random_uuid(), gen_random_uuid(), null, 7, 'Contract of 1 Dec')" > /dev/null
rollback > /dev/null; rollback > /dev/null
[ "$("${P[@]}" -c "select count(*) from public.concurrent_call_limit_reasons where reason = 'Contract of 1 Dec'")" = 1 ] \
  && [ -z "$("${P[@]}" -c "select proname from pg_proc where proname in ('zella_admin_set_concurrent_calls', 'zella_admin_concurrent_call_reasons', 'zella_concurrent_call_limit')")" ] \
  || { echo "FAIL the rollback lost a kept reason or left a function"; exit 1; }
"${P[@]}" -f "$F" > /dev/null; [ "$(fns)" = "$after_fns" ] || { echo "FAIL the file did not apply over the kept reasons table"; exit 1; }
"${P[@]}" -c "delete from public.concurrent_call_limit_reasons; delete from public.businesses where id = 'cc000000-0000-0000-0000-0000000000d1'" > /dev/null
echo "PASS a reasons table that differs in a column, default, constraint, index or trigger is refused; the rollback (twice) keeps a given reason, and the file applies over it"
# an earlier draft's three argument reader (before the id cursor) is refused, never left beside the new one, and the
# rollback removes it (tenant review on #287)
OLD3="public.zella_admin_concurrent_call_reasons(uuid,timestamptz,integer)"
"${P[@]}" -c "create function public.zella_admin_concurrent_call_reasons(p_business_id uuid, p_before timestamptz, p_limit integer) returns jsonb
  language sql as \$\$ select '[]'::jsonb \$\$; grant execute on function $OLD3 to authenticated" > /dev/null
with_old=$(fns); with_old_fp=$(fp)
if out=$("${P[@]}" -f "$F" 2>&1); then echo "FAIL the file applied beside the old three argument reader"; exit 1; fi
[[ "$out" == *OLD_REASONS_SIGNATURE* ]] && [ "$(fns)" = "$with_old" ] && [ "$(fp)" = "$with_old_fp" ] || { echo "FAIL expected OLD_REASONS_SIGNATURE and no change, got: $out"; exit 1; }
rollback > /dev/null
[ -z "$("${P[@]}" -c "select to_regprocedure('$OLD3')")" ] || { echo "FAIL the rollback left the old three argument reader"; exit 1; }
"${P[@]}" -f "$F" > /dev/null; [ "$(fns)" = "$after_fns" ] || { echo "FAIL the file did not apply again after removing the old reader"; exit 1; }
echo "PASS the old three argument reader is refused (OLD_REASONS_SIGNATURE) and the rollback removes it"
LOCK="hashtextextended('zella_schema_change', 0)"
for f in "$F" "$RB"; do
  grep -qF "select pg_advisory_xact_lock($LOCK);" "$f" || { echo "FAIL $(basename "$f") does not take the schema change lock"; exit 1; }
done
if out=$(PGOPTIONS='-c default_transaction_isolation=serializable' rollback 2>&1); then echo "FAIL the rollback ran outside read committed"; exit 1; fi
[[ "$out" == *ISOLATION_REQUIRED* ]] || { echo "FAIL expected ISOLATION_REQUIRED from the rollback, got: $out"; exit 1; }
echo "PASS the migration and the rollback take the schema change lock and refuse outside read committed"
