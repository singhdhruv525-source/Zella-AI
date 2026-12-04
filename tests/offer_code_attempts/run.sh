#!/usr/bin/env bash
# Shared offer code limit, on a disposable copy of the deployed schema.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
db=${ZT_DB:-zoffer_attempts}
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $db" > /dev/null 2>&1' EXIT
"$repo/tests/lib/build_live.sh" "$db"
. "$repo/tests/lib/isolated_guard.sh"
p=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$db" -qtAX -v ON_ERROR_STOP=1)
migration="$repo/sql/zella_offer_code_attempts.sql"
rollback="$repo/sql/rollback/zella_offer_code_attempts_rollback.sql"
snapshot() {
  "${p[@]}" -c "select proname, md5(pg_get_functiondef(oid)), proacl from pg_proc
    where proname in ('zella_offer_check_code', 'zella_offer_claim', 'zella_offer_code_attempt_allowed') order by proname"
}
before=$(snapshot)
"${p[@]}" -f "$migration"
after=$(snapshot)
"${p[@]}" -f "$migration"
[[ $(snapshot) == "$after" ]]
for i in 1 2; do
  "${p[@]}" -f "$rollback"
  [[ $(snapshot) == "$before" ]]
done
"${p[@]}" -f "$migration"
[[ $(snapshot) == "$after" ]]
echo "PASS apply, reapply and exact rollback of definitions and grants"

"${p[@]}" -f "$here/test.sql"

# test.sql leaves nine fresh rejections for this business. Hold the last available
# slot in a transaction and verify the claim waits for the preview to commit.
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
as_owner() {
  "${p[@]}" -c "begin; set local role authenticated;
    set local request.jwt.claims = '{\"sub\":\"faca0000-0000-0000-0000-000000000001\",\"role\":\"authenticated\",\"aal\":\"aal2\"}';
    $1; commit;"
}
wait_for_lock() {
  local app=$1 granted=$2
  for i in {1..100}; do
    [[ $( "${p[@]}" -c "select exists (select 1 from pg_locks l join pg_stat_activity a using (pid)
      where a.application_name = '$app' and l.locktype = 'advisory' and l.granted = $granted)" ) == t ]] && return
    sleep 0.03
  done
  echo "Expected advisory lock (granted=$granted) for $app" >&2
  return 1
}
PGAPPNAME=offer_attempt_preview as_owner "select public.zella_offer_check_code('faca0000-0000-0000-0000-000000000013', 'FIXTURE-MISS') ->> 'reason';
  select pg_sleep(4)" >"$tmp/preview" &
preview_pid=$!
wait_for_lock offer_attempt_preview true
PGAPPNAME=offer_attempt_claim as_owner "select public.zella_offer_claim('faca0000-0000-0000-0000-000000000013', null, 'VALID-FIXTURE', 'fixture-concurrent') ->> 'reason'" >"$tmp/claim" &
claim_pid=$!
wait_for_lock offer_attempt_claim false
wait "$preview_pid" "$claim_pid"
[[ $(head -1 "$tmp/preview") == not_found ]]
[[ $(cat "$tmp/claim") == too_many_attempts ]]
[[ $( "${p[@]}" -c "select count(*) from public.offer_redemptions where idempotency_key = 'fixture-concurrent'" ) == 0 ]]
echo "PASS concurrent claim waits and is blocked at ten rejections"
