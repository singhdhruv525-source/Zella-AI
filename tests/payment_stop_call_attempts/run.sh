#!/usr/bin/env bash
# sql/zella_payment_stop_call_attempts.sql: outbound_call_attempts is decided in the failed payment stop's list (D-124).
# On an ISOLATED copy of production now (tests/lib/pending_cycle.sh), never production. Made up data only (SEC-4). BEFORE=1 leaves the file
# out: the checks marked "before" must then hold and the rest fail.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"; DB=${DB:-zstopatt_$$}
export ZLIVE_BUSINESSES=1   # a business written as live goes live as a real one, with a fallback number (tests/lib/live_businesses.sql)
. "$REPO/tests/lib/pending_cycle.sh"; pcy_start zella_payment_stop_call_attempts
A=6a900000-0000-4000-8000-0000000000a1; B=6a900000-0000-4000-8000-0000000000b1
row() { q "select coalesce((select guarded || ': ' || why from public.payment_stop_tables where table_name = 'outbound_call_attempts'), 'not decided')"; }
if [ "${BEFORE:-0}" = 1 ]; then is "before: nobody decided it" "$(row)" "not decided"; pcy_end; exit; fi
fp() { { pcy_fp; "${PD[@]}" -c "select table_name, guarded, why from public.payment_stop_tables order by 1"; } | md5sum | cut -c1-32; }   # the list too
n=$(q "select count(*) from public.payment_stop_tables"); pcy_cycle
is "decided: not guarded, the server writes it" "$(row)" "false: written by the server, or a record of another write"
is "one row more, no trigger on the table" "$(( $(q "select count(*) from public.payment_stop_tables") - n )) $(q "select count(*) from pg_trigger where tgrelid = 'public.outbound_call_attempts'::regclass and tgname = 'zella_payment_stop_guard'")" "1 0"
is "no member can write it, so there is nothing to refuse" "$(q "select has_table_privilege('authenticated', 'public.outbound_call_attempts', 'insert, update, delete') or has_any_column_privilege('authenticated', 'public.outbound_call_attempts', 'insert, update')")" f
for r in insert update; do   # a right to one column is a right to write too (CodeAnt on #999)
  q "grant $r (id) on public.outbound_call_attempts to authenticated" > /dev/null; has "a member who may $r one column stops the file" "$(run "$F")" VERSION_MISMATCH
  q "revoke $r (id) on public.outbound_call_attempts from authenticated" > /dev/null; is "and without that right it runs again ($r)" "$(run "$F" | grep -cE "ERROR|VERSION_MISMATCH")" 0
done
pcy_drift "update public.payment_stop_tables set guarded = true where table_name = 'outbound_call_attempts'"
pcy_end
