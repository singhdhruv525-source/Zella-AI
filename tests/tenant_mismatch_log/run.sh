#!/usr/bin/env bash
# Tests sql/zella_tenant_mismatch_log.sql (tenant isolation audit F-13, group REC) on an ISOLATED copy of production's
# database, never production: the cases fail without the file; the file and the rollback refuse anything but read
# committed and take the schema change lock; the file refuses an object that is not its version; it applies twice; the
# cases pass; the rollback refuses while records exist, while a caller still uses the log, and on drift; it runs twice
# and restores production's catalog exactly; the file applies again after it.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/own_state.sh" zella_tenant_mismatch_log   # applied (sql/MANIFEST): the state just before it, then production now
DB=zt6_mismatch_$$   # one database per run, dropped at the end
. "$REPO/tests/lib/isolated_guard.sh"
zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
bash "$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} > /dev/null
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1 -v ON_ERROR_ROLLBACK=off)
MIG="$REPO/sql/zella_tenant_mismatch_log.sql"
RB="$REPO/sql/rollback/zella_tenant_mismatch_log_rollback.sql"
# the catalog this file touches: its table (columns, constraints, indexes, policies, grants, triggers), its functions,
# and every alert rule; a rollback must give back exactly this
state() { "${P[@]}" -c "select coalesce(to_regclass('public.tenant_mismatches')::text, 'no table'),
  (select string_agg(x, ';' order by x) from (select p.oid::regprocedure::text || md5(pg_get_functiondef(p.oid))
       || coalesce(array(select a::text from unnest(p.proacl) a order by 1)::text, '') x
     from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname ~ 'tenant_mismatch') f),
  (select count(*) from pg_policies where tablename = 'tenant_mismatches'), (select count(*) from pg_trigger where tgname ~ 'tenant_mismatch')"; }
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q; }
pass=0; ok() { echo "PASS $1"; pass=$((pass + 1)); }
fail() { echo "FAIL $1"; exit 1; }

if ! zown_now; then
before=$(state)
[[ "$before" == "no table||0|0" ]] || fail "the isolated copy already has the mismatch log: $before"
"${P[@]}" -f "$HERE/cases.sql" > /dev/null 2>&1 && fail "the cases passed without the file"
ok "the cases fail on production (nothing records a refusal: finding F-13 is real)"

for f in "$MIG" "$RB"; do
  if out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -f "$f" 2>&1); then fail "$(basename "$f") ran at repeatable read"; fi
  [[ "$out" == *ISOLATION_REQUIRED* ]] || fail "$(basename "$f") at repeatable read: $out"
  grep -qF "select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));" "$f" || fail "$(basename "$f") has no schema change lock"
done
[ "$(state)" = "$before" ] || fail "a refused run changed something"
ok "the file and the rollback take the schema change lock and refuse anything but read committed"

"${P[@]}" -c "create function public.zella_record_tenant_mismatch(p jsonb) returns uuid language sql as 'select null::uuid'" > /dev/null
if out=$("${P[@]}" -f "$MIG" 2>&1); then fail "the file applied over a function that is not its version"; fi
[[ "$out" == *VERSION_MISMATCH* ]] && [ "$("${P[@]}" -c "select to_regclass('public.tenant_mismatches') is null")" = t ] || fail "drift refusal: $out"
"${P[@]}" -c "drop function public.zella_record_tenant_mismatch(jsonb)" > /dev/null
"${P[@]}" -c "create table public.tenant_mismatches (id uuid)" > /dev/null
if out=$("${P[@]}" -f "$MIG" 2>&1); then fail "the file applied over a different table"; fi
[[ "$out" == *VERSION_MISMATCH* ]] || fail "table drift refusal: $out"
"${P[@]}" -c "drop table public.tenant_mismatches" > /dev/null
# the same ten columns and types, but no defaults: refused too (an insert relying on them would fail)
"${P[@]}" -c "create table public.tenant_mismatches (id uuid, occurred_at timestamptz, scope text, trusted_business_id uuid, other_business_id uuid,
  actor_kind text, function_name text, reason text, ids jsonb, alert_id uuid)" > /dev/null
# the read-only pre-apply check in docs/admin/DEPLOY_ORDER.md (the sql block after its marker) refuses it as well
check=$(awk '/<!-- tenant-mismatch-log-check -->/ {m = 1; next} m && /^ *```sql/ {c = 1; next} c && /^ *```/ {exit} c' <(cat "$REPO/docs/admin/DEPLOY_ORDER.md" "$REPO"/docs/admin/deploy-steps/*.md))
[ -n "$check" ] && [ "$("${P[@]}" -c "$check" | cut -d'|' -f3)" = f ] || fail "the pre-apply check passed a table without defaults"
if out=$("${P[@]}" -f "$MIG" 2>&1); then fail "the file applied over a table without its defaults"; fi
[[ "$out" == *VERSION_MISMATCH* ]] || fail "defaults drift refusal: $out"
"${P[@]}" -c "drop table public.tenant_mismatches" > /dev/null
# the same columns and defaults, but without the check constraints: refused too
"${P[@]}" -c "create table public.tenant_mismatches (id uuid primary key default gen_random_uuid(), occurred_at timestamptz not null default now(),
  scope text not null, trusted_business_id uuid, other_business_id uuid, actor_kind text not null, function_name text not null, reason text not null,
  ids jsonb not null default '{}'::jsonb, alert_id uuid)" > /dev/null
[ "$("${P[@]}" -c "$check" | cut -d'|' -f3)" = f ] || fail "the pre-apply check passed a table without its constraints"
if out=$("${P[@]}" -f "$MIG" 2>&1); then fail "the file applied over a table without its constraints"; fi
[[ "$out" == *VERSION_MISMATCH* ]] || fail "constraints drift refusal: $out"
"${P[@]}" -c "drop table public.tenant_mismatches" > /dev/null
[ "$(state)" = "$before" ] || fail "could not restore after the drift checks"
ok "the file refuses a function or table that is not its version and changes nothing (VERSION_MISMATCH)"

"${P[@]}" -f "$MIG" > /dev/null 2>&1; after=$(state)
"${P[@]}" -f "$MIG" > /dev/null 2>&1
[ "$(state)" = "$after" ] || fail "the second run changed something"
[ "$("${P[@]}" -c "$check")" = "t|t|t|t" ] || fail "the pre-apply check does not accept the applied file: $("${P[@]}" -c "$check")"
ok "the file applies twice with the same result, and the DEPLOY_ORDER pre-apply check accepts it (t|t|t|t)"
fi
out=$("${P[@]}" -f "$HERE/cases.sql" 2>&1) || fail "cases: $out"
echo "$out" | grep '^PASS' | sed 's/^/  /'; n=$(echo "$out" | grep -c '^PASS'); pass=$((pass + n))
[ "$n" -gt 0 ] && ok "every case passes with the file ($n)" || fail "the cases checked nothing"

if ! zown_now; then
if out=$(rollback 2>&1); then fail "the rollback dropped security records"; fi
[[ "$out" == *ROWS_PRESENT* && "$(state)" == "$after" ]] || fail "rows refusal: $out"
ok "the rollback refuses while the log holds records (ROWS_PRESENT) and changes nothing"

"${P[@]}" -c "create function public.zt6_caller() returns void language plpgsql as \$\$ begin perform public.zella_record_tenant_mismatch('{}'); end \$\$" > /dev/null
if out=$(PGOPTIONS='-c zella.discard_tenant_mismatches=yes' rollback 2>&1); then fail "the rollback ran while a caller uses the log"; fi
[[ "$out" == *IN_USE* && "$(state)" == "$after" ]] || fail "in use refusal: $out"
"${P[@]}" -c "drop function public.zt6_caller()" > /dev/null
ok "the rollback refuses while another function still calls the log (IN_USE)"

"${P[@]}" -c "alter function public.zella_tenant_mismatch_clean(jsonb) volatile" > /dev/null
if out=$(PGOPTIONS='-c zella.discard_tenant_mismatches=yes' rollback 2>&1); then fail "the rollback ran over a drifted function"; fi
[[ "$out" == *ROLLBACK_DRIFT* ]] || fail "rollback drift refusal: $out"
"${P[@]}" -c "alter function public.zella_tenant_mismatch_clean(jsonb) stable" > /dev/null
[ "$(state)" = "$after" ] || fail "could not restore after the rollback drift check"
# a grant change is drift too: an added EXECUTE grant changes who may call a security definer function (SEC-6). The
# rollback refuses and keeps the function; a second apply refuses as well (VERSION_MISMATCH), nothing changed.
for g in "zella_record_tenant_mismatch(jsonb) to authenticated" "zella_refuse_tenant_mismatch(jsonb) to anon" \
         "zella_tenant_mismatch_clean(jsonb) to public" "zella_tenant_mismatches_append_only() to service_role" \
         "zella_tenant_mismatches_fingerprint() to authenticated"; do
  fn=${g% to *}; role=${g##* to }
  "${P[@]}" -c "grant execute on function public.$fn to $role" > /dev/null
  if out=$(PGOPTIONS='-c zella.discard_tenant_mismatches=yes' rollback 2>&1); then fail "the rollback dropped $fn after a grant change"; fi
  [[ "$out" == *ROLLBACK_DRIFT* ]] && [ -n "$("${P[@]}" -c "select to_regprocedure('public.$fn')")" ] || fail "grant drift rollback ($g): $out"
  if out=$("${P[@]}" -f "$MIG" 2>&1); then fail "the file applied over a grant change ($g)"; fi
  [[ "$out" == *VERSION_MISMATCH* ]] || fail "grant drift apply ($g): $out"
  [ "$("${P[@]}" -c "$check" | cut -d'|' -f4)" = f ] || fail "the pre-apply check passed a grant change ($g)"
  "${P[@]}" -c "revoke execute on function public.$fn from $role" > /dev/null
done
[ "$(state)" = "$after" ] || fail "could not restore after the grant drift checks"
ok "the rollback refuses a drifted function or function grant, and a second apply refuses a grant change too; nothing changes (ROLLBACK_DRIFT, VERSION_MISMATCH)"

# a changed table (a column, a constraint, an index, a policy, a grant, its append only trigger or its row security)
# is never dropped by the rollback
T=public.tenant_mismatches
changes=(
  "alter table $T add column zt6_extra text|alter table $T drop column zt6_extra"
  "alter table $T add constraint zt6_check check (reason <> 'x')|alter table $T drop constraint zt6_check"
  "drop index public.tenant_mismatches_occurred_idx|create index tenant_mismatches_occurred_idx on $T (occurred_at desc)"
  "create policy zt6_open on $T for select to authenticated using (true)|drop policy zt6_open on $T"
  "grant select on $T to authenticated|revoke select on $T from authenticated"
  "alter table $T disable trigger zella_tenant_mismatches_append_only|alter table $T enable trigger zella_tenant_mismatches_append_only"
  "alter table $T disable row level security|alter table $T enable row level security"
  "grant select (ids) on $T to authenticated|revoke select (ids) on $T from authenticated"
  "drop trigger zella_tenant_mismatches_append_only on $T; create trigger zella_tenant_mismatches_append_only before update of alert_id or delete on $T for each row execute function public.zella_tenant_mismatches_append_only()|drop trigger zella_tenant_mismatches_append_only on $T; create trigger zella_tenant_mismatches_append_only before update or delete on $T for each row execute function public.zella_tenant_mismatches_append_only()"
  "drop trigger zella_tenant_mismatches_append_only on $T; create trigger zella_tenant_mismatches_append_only before update or delete on $T for each row when (old.scope = 'platform') execute function public.zella_tenant_mismatches_append_only()|drop trigger zella_tenant_mismatches_append_only on $T; create trigger zella_tenant_mismatches_append_only before update or delete on $T for each row execute function public.zella_tenant_mismatches_append_only()")
for c in "${changes[@]}"; do
  change=${c%%|*}; undo=${c#*|}
  "${P[@]}" -c "$change" > /dev/null
  if out=$(PGOPTIONS='-c zella.discard_tenant_mismatches=yes' rollback 2>&1); then fail "the rollback dropped a changed table ($change)"; fi
  [[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$("${P[@]}" -c "select to_regclass('public.tenant_mismatches') is not null")" = t ] || fail "table drift refusal ($change): $out"
  if out=$("${P[@]}" -f "$MIG" 2>&1); then fail "the file applied over a changed table ($change)"; fi
  [[ "$out" == *VERSION_MISMATCH* ]] || fail "table drift apply ($change): $out"
  [ "$("${P[@]}" -c "$check" | cut -d'|' -f3)" = f ] || fail "the pre-apply check passed a changed table ($change)"
  "${P[@]}" -c "$undo" > /dev/null
done
[ "$(state)" = "$after" ] || fail "could not restore after the table drift checks"
ok "a changed table (a column, a constraint, an index, a policy, a table or column grant, its trigger disabled, narrowed to some columns or given a condition, its row security) is refused by the rollback (kept), a second apply and the pre-apply check"

PGOPTIONS='-c zella.discard_tenant_mismatches=yes' rollback > /dev/null 2>&1; rollback > /dev/null 2>&1
[ "$(state)" = "$before" ] || fail "the rollback did not restore production's catalog exactly"
ok "the rollback (run twice, records discarded only with the explicit setting) restores production exactly"

"${P[@]}" -f "$MIG" > /dev/null 2>&1
[ "$(state)" = "$after" ] || fail "the file did not apply again after the rollback"
ok "the file applies again after the rollback"

# a record being written while the rollback runs is never dropped with the table: the rollback locks the table first,
# waits for the writer, then counts (ROWS_PRESENT)
( "${P[@]}" -c "begin; set local role service_role; select public.zella_record_tenant_mismatch('{\"function\": \"zella_tenant_mismatch_clean\", \"reason\": \"call_other_business\"}') is not null; select pg_sleep(3); commit;" > /dev/null 2>&1 ) &
writer=$!; sleep 1
if out=$(rollback 2>&1); then wait "$writer"; fail "the rollback dropped the table under an in-flight record"; fi
wait "$writer"
[[ "$out" == *ROWS_PRESENT* ]] && [ "$("${P[@]}" -c "select count(*) from public.tenant_mismatches where function_name = 'zella_tenant_mismatch_clean'")" = 1 ] \
  || fail "in-flight record: $out"
ok "the rollback locks the table before counting, so a record written meanwhile is kept (ROWS_PRESENT)"

# a writer that holds the table longer than the rollback's lock timeout (5 seconds): the rollback stops with LOCK_BUSY
( "${P[@]}" -c "begin; lock table public.tenant_mismatches in row exclusive mode; select pg_sleep(8); commit;" > /dev/null 2>&1 ) &
writer=$!; sleep 1
if out=$(PGOPTIONS='-c zella.discard_tenant_mismatches=yes' rollback 2>&1); then wait "$writer"; fail "the rollback ran past a busy table"; fi
wait "$writer"
[[ "$out" == *LOCK_BUSY* ]] && [ "$("${P[@]}" -c "select to_regclass('public.tenant_mismatches') is not null")" = t ] || fail "lock busy: $out"
ok "the rollback waits at most 5 seconds for the table, then stops with LOCK_BUSY and changes nothing"
fi
echo "ALL PASSED ($pass checks)"
