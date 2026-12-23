#!/usr/bin/env bash
# sql/zella_fk_delete_order.sql on an ISOLATED copy of production (tests/lib/build_live.sh), never production. Test data only.
# Shows the fault first: with the checking key firing first, deletes fail. Then the same deletes in both orders after the file, on every link.
#   tests/fk_delete_order/run.sh      PostgreSQL 16, or the server named by ZPG_HOST and ZPG_PORT
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433} ZPG_COLLATION=${ZPG_COLLATION:-icu:und}
DB=${DB:-zfkdo_$$}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zfkdo_live_tpl}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
A=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
trap '"${A[@]}" -d postgres -c "drop database if exists \"$DB\" with (force)" > /dev/null 2>&1' EXIT
fails=0; n=0; ok() { echo "PASS $*"; n=$((n + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
t() { [ "$2" = "$3" ] && ok "$1" || bad "$1: got '$2', expected '$3'"; }
q() { "${A[@]}" -d "$DB" -c "$1" 2>&1; }
f() { "${A[@]}" -d "$DB" -f "$1" 2>&1; }
UP=$REPO/sql/zella_fk_delete_order.sql; DOWN=$REPO/sql/rollback/zella_fk_delete_order_rollback.sql
UNTIL=(); grep -qE '^zella_fk_delete_order( |$)' "$REPO/sql/MANIFEST" && UNTIL=(--until zella_fk_delete_order)
"$REPO/tests/lib/build_live.sh" "$DB" ${UNTIL[@]+"${UNTIL[@]}"} > /dev/null || { echo "FAIL build"; exit 1; }
# every key, index, trigger and comment of the schema; object numbers left out. A read that fails is never equal to another
fp() { local o; o=$(q "select x from (select conrelid::regclass || ' ' || conname || ' ' || pg_get_constraintdef(oid) || convalidated || (conparentid <> 0) || coalesce(obj_description(oid, 'pg_constraint'), '') x from pg_constraint where connamespace = 'public'::regnamespace
  union all select pg_get_indexdef(indexrelid) || indisvalid from pg_index i join pg_class c on c.oid = i.indrelid where c.relnamespace = 'public'::regnamespace
  union all select tgrelid::regclass || pg_get_triggerdef(oid) || tgenabled::text from pg_trigger where not tgisinternal
  union all select kind || table_name || object_name from public.zella_same_business_links) s order by x collate \"C\"") && [ "$(wc -l <<< "$o")" -gt 500 ] || { echo "no fingerprint $RANDOM$RANDOM"; return 1; }; md5sum <<< "$o"; }
KEYS="select conrelid::regclass || ' ' || conname || ' ' || regexp_replace(pg_get_constraintdef(oid), ' ON DELETE .*\$', '') || condeferrable || convalidated from pg_constraint where contype = 'f' and connamespace = 'public'::regnamespace order by 1"
OKS=$'delete the assistant version it should have: ok\ndelete the assistant version it has: ok\ndelete a customer with a conversation: ok\ndelete a knowledge answer with history: ok\npurge a cancelled business: ok'

start=$(fp); keys=$(q "$KEYS"); links=$(f "$HERE/depends.sql" | grep -c .)
[ "$links" -ge 120 ] && ok "before: $links keys only check while the key beside them clears or removes the row" || bad "before: $links keys"
# the check last: a copy made by the rollback, whose second keys are the newest
f "$UP" > /dev/null && f "$DOWN" > /dev/null || bad "apply and roll back once"
t "the check last, as when the keys were made: none in the wrong order" "$(f "$HERE/order.sql")" 0
good=$(f "$HERE/links.sql"); real=$(f "$HERE/real.sql" | tail -n +2)
t "before, the check last: an assistant version, a customer, an answer and a business are deleted" "$real" "$OKS"
t "every link was tried" "$(grep -c 'NOT TESTED' <<< "$good") of $(grep -c . <<< "$good")" "0 of $(q "select count(*) from pg_constraint f join pg_constraint s on s.conrelid = f.conrelid and s.confrelid = f.confrelid and s.contype = 'f' and s.conkey @> f.conkey and cardinality(s.conkey) = 2 where f.contype = 'f' and f.connamespace = 'public'::regnamespace and cardinality(f.conkey) = 1 and f.conparentid = 0 and s.conparentid = 0 and f.conkey <> array[(select attnum from pg_attribute where attrelid = f.conrelid and attname = 'business_id')]")"
# the check first: the same schema, other numbers
f "$HERE/flip.sql" > /dev/null; wrong=$(f "$HERE/order.sql"); [ "$wrong" -ge 120 ] && ok "THE FAULT, made on purpose: the same schema with other object numbers, $wrong checks fire first" || bad "flip: $wrong"
real=$(f "$HERE/real.sql" | tail -n +2)
t "  an assistant version, a customer with a conversation and an answer can't be deleted (23503)" "$(grep -c '23503 .*_same_biz$' <<< "$real")" 4
t "  the purge works either way: it removes every row of the business before any check" "$(tail -1 <<< "$real")" "purge a cancelled business: ok"
badl=$(f "$HERE/links.sql"); t "  and $wrong links refuse a delete they should carry out" "$(diff <(echo "$good") <(echo "$badl") | grep -c '^> .*delete=23503')" "$wrong"

# the file
out=$(f "$UP") && ok "applies, on the copy in the wrong order" || bad "apply: $out"
a1=$(fp); out=$(f "$UP") && [ "$(fp)" = "$a1" ] && ok "applies again: nothing changes" || bad "second apply: $out"
t "no key depends on the order any more" "$(f "$HERE/depends.sql")" ""
t "every key stays: same names, tables, columns, validated, not deferrable" "$(q "$KEYS" | md5sum)" "$(md5sum <<< "$keys")"
for o in first last; do
  [ $o = last ] && { f "$HERE/flip.sql" > /dev/null; }
  now=$(f "$HERE/links.sql"); t "after ($o set of numbers): all $(grep -c . <<< "$good") links delete, clear or refuse exactly as in the right order, and refuse another business's row by the same key at once" "$now" "$good"
  t "after ($o set of numbers): the real deletes and the purge work" "$(f "$HERE/real.sql" | tail -n +2)" "$OKS"
done
t "a row of another business is refused on every link, before the transaction ends" "$(grep -cE 'cross=23503 [a-z0-9_]+ at once$' <<< "$good")" "$(grep -c . <<< "$good")"
# a link added later
q "create table public.zz_late (id uuid primary key default gen_random_uuid(), business_id uuid not null references public.businesses on delete cascade, customer_id uuid references public.customers on delete set null,
  constraint zz_late_same_biz foreign key (business_id, customer_id) references public.customers (business_id, id))" > /dev/null
t "a link added later the old way is found" "$(f "$HERE/depends.sql")" "zz_late.zz_late_same_biz"
f "$UP" > /dev/null; t "  and put right by running the file again" "$(f "$HERE/depends.sql")$(q "select pg_get_constraintdef(oid) from pg_constraint where conname = 'zz_late_same_biz'")" "FOREIGN KEY (business_id, customer_id) REFERENCES customers(business_id, id) ON DELETE SET NULL (customer_id)"
q "drop table public.zz_late" > /dev/null

# rollback
q "alter table public.conversations drop constraint conversations_customer_id_fkey_same_biz, add constraint conversations_customer_id_fkey_same_biz foreign key (business_id, customer_id) references public.customers (business_id, id) on delete cascade deferrable; comment on constraint conversations_customer_id_fkey_same_biz on public.conversations is 'Same delete rule as conversations_customer_id_fkey, so either may fire first; only checked before sql/zella_fk_delete_order.sql'" > /dev/null
b=$(fp); out=$(f "$DOWN"); [[ "$out" == *"ROLLBACK_DRIFT: changed since: conversations.conversations_customer_id_fkey_same_biz"* ]] && [ "$(fp)" = "$b" ] && ok "the rollback refuses a key changed since, and changes nothing" || bad "drift: $out"
q "alter table public.conversations drop constraint conversations_customer_id_fkey_same_biz, add constraint conversations_customer_id_fkey_same_biz foreign key (business_id, customer_id) references public.customers (business_id, id) on delete set null (customer_id); comment on constraint conversations_customer_id_fkey_same_biz on public.conversations is 'Same delete rule as conversations_customer_id_fkey, so either may fire first; only checked before sql/zella_fk_delete_order.sql'" > /dev/null
for i in 1 2; do out=$(f "$DOWN") || bad "rollback $i: $out"; t "rollback, run $i: every key, index, trigger and comment as before" "$(fp)" "$start"; done

# refusals before anything changes
for x in "$UP" "$DOWN"; do out=$({ echo "set default_transaction_isolation = 'repeatable read';"; cat "$x"; } | "${A[@]}" -d "$DB" -f - 2>&1); [[ "$out" == *ISOLATION_REQUIRED* ]] && ok "$(basename "$x") runs at read committed only" || bad "isolation: $out"; done
q "alter table public.conversations alter constraint conversations_customer_id_fkey_same_biz deferrable" > /dev/null; b=$(fp)
out=$(f "$UP"); [[ "$out" == *"VERSION_MISMATCH: not the keys this file expects: conversations.conversations_customer_id_fkey_same_biz"* ]] && [ "$(fp)" = "$b" ] && ok "a key that isn't the one expected stops the file, nothing changed" || bad "guard: $out"
q "alter table public.conversations alter constraint conversations_customer_id_fkey_same_biz not deferrable" > /dev/null
t "  (put back)" "$(fp)" "$start"
"${A[@]}" -d "$DB" -c "begin; lock table public.conversations in row exclusive mode; select pg_sleep(12); commit" > /dev/null 2>&1 & h=$!; sleep 1
s=$SECONDS; out=$(f "$UP"); [[ "$out" == *"lock timeout"* ]] && [ $((SECONDS - s)) -lt 8 ] && [ "$(fp)" = "$start" ] && ok "a busy table stops it within its lock timeout ($((SECONDS - s)) s), nothing changed" || bad "lock: $out"
q "select pg_terminate_backend(pid) from pg_stat_activity where datname = current_database() and pid <> pg_backend_pid() and query like '%pg_sleep(12)%'" > /dev/null; wait $h 2> /dev/null
echo; echo "$n passed, $fails failed on PostgreSQL $(q "show server_version")"; [ $fails = 0 ]
