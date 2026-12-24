#!/usr/bin/env bash
# The tenant isolation fixes of 22 Dec 2026 (audit F-04, F-07, F-09, F-10 in part, F-11, F-15, F-16, F-18, F-19, F-20,
# F-23) on an ISOLATED copy of production's structure (tests/lib/build_live.sh), never production. Fake values only.
#   every file, in its deploy order: applies; applies again and changes nothing; refuses when a function it replaces has
#     changed (VERSION_MISMATCH), and when it runs at another isolation level;
#   behavior.sql with all of them applied: each gap is closed, and the same business's own work still goes through;
#   the export's two lists name every table with a business_id;
#   rollbacks, last file first: refuse on drift; each brings the schema, the grants and the row security back exactly (the
#     whole schema dump compared); again changes nothing; a quarantine that holds events is not dropped.
#   Two parts (tests/lib/own_state.sh): the files on production just before the first of them, then production now, where the
#     same checks run with nothing applied.
#   BEFORE=1   runs behavior.sql just before the files: it must fail (the gaps).
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
. "$REPO/tests/lib/own_state.sh" zella_tenant_server_links zella_quarantined_events
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${DB:-zti_fixes_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists \"$DB\"" > /dev/null 2>&1' EXIT
export ZLIVE_PENDING="${ZLIVE_PENDING-zella_tenant_late_links zella_export_admin_reasons}"   # found by this suite, 23 Dec 2026; empty: production as it is
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; exit 1; }
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -c "$1" 2>&1; }
ap() { "${P[@]}" -f "$REPO/sql/$1.sql" 2>&1; }
rb() { "$REPO/sql/rollback/run.sh" "$REPO/sql/rollback/$1_rollback.sql" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1; }
. "$REPO/tests/lib/pg_dump.sh"
dump() { local o; o=$(zella_pg_dump -s "$DB") || { echo "no dump $RANDOM$RANDOM"; return 1; }; grep -vE '^\\(un)?restrict' <<< "$o" | sort | md5sum; }
behavior() { "${P[@]}" -f "$HERE/behavior.sql" 2>&1; }
FILES=(zella_quarantined_events zella_inbound_text_binding zella_tenant_writer_links zella_tenant_link_arrays
       zella_invitation_keeps_role zella_store_lookup_log_business zella_export_list zella_admin_reads_audited zella_tenant_server_links)
if [ "${BEFORE:-}" = 1 ]; then out=$(behavior); echo "$out" | grep -E '^(PASS|FAIL)|ERROR'; grep -qE '^FAIL|ERROR' <<< "$out" && exit 1 || exit 0; fi

# a function each file replaces, for the drift checks
declare -A FN=([zella_quarantined_events]='zella_receive_inbound_sms(text,text,text,text)' [zella_inbound_text_binding]='zella_ingest_event(uuid,text,text,text,jsonb,text,uuid,uuid)'
  [zella_tenant_writer_links]='zella_tenant_link_guard()' [zella_tenant_link_arrays]='zella_tenant_array_guard()' [zella_invitation_keeps_role]='zella_invite_staff(uuid,text,text,text)'
  [zella_store_lookup_log_business]='zella_store_lookup_log(uuid,text,uuid,text,boolean)' [zella_export_list]='zella_export_rows(uuid,uuid,text,text,integer)'
  [zella_admin_reads_audited]='zella_admin_calls(timestamptz,timestamptz,uuid,text,text,text,boolean,text,integer,integer,text)'
  [zella_tenant_server_links]=index)
# (zella_tenant_server_links replaces no function: its drift is an index of its own, on another column)
drift() { [ "$1" != index ] || { q "create index if not exists table_events_table_id_same_biz_idx on public.table_events (id)" > /dev/null; echo "drop index public.table_events_table_id_same_biz_idx;" > "$TMP/fn.sql"; return; } # function: adds a comment line to its body and prints the statement that puts it back
  q "select pg_get_functiondef('public.$1'::regprocedure)" > "$TMP/fn.sql"
  { sed '0,/^begin$/s//begin -- drift/' "$TMP/fn.sql"; } | "${P[@]}" -f - > /dev/null 2>&1
}
TMP=$(mktemp -d); trap 'rm -rf "$TMP"; psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists \"$DB\"" > /dev/null 2>&1' EXIT
declare -A BEFORE_MD
zown_now || for f in "${FILES[@]}"; do
  BEFORE_MD[$f]=$(dump); fn=${FN[$f]}
  if [ "$f" != zella_tenant_link_arrays ]; then   # (that one is new)
    drift "$fn"; out=$(ap $f); now=$(q "select count(*) from public.zella_function_archive where migration = '$f'")
    [[ "$out" == *VERSION_MISMATCH* && "$now" = 0 ]] || bad "$f must refuse a changed $fn: $(echo "$out" | grep -m1 ERROR)"
    "${P[@]}" -f "$TMP/fn.sql" > /dev/null 2>&1
  fi
  out=$({ echo "set default_transaction_isolation = 'repeatable read';"; cat "$REPO/sql/$f.sql"; } | "${P[@]}" -f - 2>&1)
  [[ "$out" == *ISOLATION_REQUIRED* && "$(dump)" = "${BEFORE_MD[$f]}" ]] || bad "$f must run at read committed only, and a refusal changes nothing"
  out=$(ap $f) || { bad "$f applies: $(echo "$out" | grep -m1 ERROR)"; continue; }
  a=$(dump); out=$(ap $f) && [ "$(dump)" = "$a" ] && [ "$a" != "${BEFORE_MD[$f]}" ] && ok "$f: refuses drift and other isolation levels, applies, applies again unchanged" \
    || bad "$f second apply: $(echo "$out" | grep -m1 ERROR)"
done

out=$(behavior); echo "$out" | grep -E '^(PASS|FAIL)'
grep -q ERROR <<< "$out" && bad "behavior.sql stopped: $(echo "$out" | grep -m1 ERROR)"
fails=$((fails + $(echo "$out" | grep -c '^FAIL')))

# every table with a business_id is in exactly one of the export's two lists (partitions and old copies aside)
LISTS="with t as (select c.relname::text n from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p') and not c.relispartition
         and c.relname !~ '_pre_partition\$' and exists (select 1 from pg_attribute a where a.attrelid = c.oid and a.attname = 'business_id' and not a.attisdropped)),
       l as (select unnest(public.zella_export_tables()) n union all select table_name from public.zella_export_left_out())
     select coalesce(string_agg(t.n || ':' || (select count(*) from l where l.n = t.n), ', '), 'none') from t where (select count(*) from l where l.n = t.n) <> 1"
r=$(q "$LISTS"); [ "$r" = none ] && ok "every table with a business_id is either exported or left out with a reason" || bad "export lists: $r (name each table in sql/zella_export_list.sql's successor)"
r=$(q "begin; create table public.zti_new_table (id uuid, business_id uuid); $LISTS; rollback;"); [ "$r" = "zti_new_table:0" ] && ok "a new table in neither list is caught, and is not exported" || bad "a new table is not caught: $r"
r=$(q "select coalesce(string_agg(t, ','), 'none') from unnest(public.zella_export_tables()) t where t ~ '(_y[0-9]{4}m|_default\$|_pre_partition\$)'"); [ "$r" = none ] && ok "no partition is exported next to its table" || bad "partitions: $r"

# the two step sign in guard (claude/mfa-policy-gap-2) once it is here: no table without the policy
[ ! -x "$REPO/tests/mfa_policy_gap/guard.sh" ] || { out=$("$REPO/tests/mfa_policy_gap/guard.sh" --db "$DB" 2>&1) && ok "the two step sign in guard passes" || bad "two step guard: $(echo "$out" | grep -m3 -E 'BAD|FAIL')"; }
[ "$(q "select schedule || ' ' || command from cron.job where jobname = 'zella_quarantine_sweep'")" = "29 4 * * * select public.zella_quarantine_sweep()" ] && ok "the daily deletion of old kept events is scheduled" || bad "no sweep job"

if zown_now; then echo; [ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }; exit 0; fi
# rollbacks, last first
q "insert into public.quarantined_events (provider, event_type, raw_ref, reason) values ('telnyx', 'message.received', 'zti', 'unknown_number')" > /dev/null
for ((i = ${#FILES[@]} - 1; i >= 0; i--)); do
  f=${FILES[$i]}
  if [ $f = zella_quarantined_events ]; then
    a=$(dump); out=$(rb $f); [[ "$out" == *QUARANTINE_NOT_EMPTY* && "$(dump)" = "$a" ]] && ok "the quarantine is not dropped while it holds an event" || bad "quarantine rollback: $out"
    q "delete from public.quarantined_events" > /dev/null
  fi
  if [ $f = zella_inbound_text_binding ]; then out=$(rb zella_quarantined_events); [[ "$out" == *IN_USE* ]] && ok "the quarantine is not rolled back under the text binding" || bad "IN_USE: $out"; fi
  [ "${FN[$f]}" != index ] || q "drop index public.table_events_table_id_same_biz_idx" > /dev/null
  drift "${FN[$f]}"; out=$(rb $f); [[ "$out" == *ROLLBACK_DRIFT* ]] || bad "$f rollback must refuse a changed function: $out"
  "${P[@]}" -f "$TMP/fn.sql" > /dev/null 2>&1; [ "${FN[$f]}" != index ] || ap $f > /dev/null
  out=$(rb $f) || { bad "$f rollback: $(echo "$out" | grep -m1 ERROR)"; continue; }
  b=$(dump); out=$(rb $f); [ "$b" = "${BEFORE_MD[$f]}" ] && [ "$(dump)" = "$b" ] && ok "$f: the rollback refuses drift, is exact, and runs twice" || bad "$f rollback is not exact: $(echo "$out" | grep -m1 ERROR)"
done
[ "$(q "select count(*) from cron.job where jobname = 'zella_quarantine_sweep'")" = 0 ] && ok "the rollback removes the daily job" || bad "job left"
[ "$(q "select count(*) from public.zella_function_archive where migration in ($(printf "'%s'," "${FILES[@]}" | sed 's/,$//'))")" = 0 ] && ok "no archived copy is left behind" || bad "archive rows left"
echo; [ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
