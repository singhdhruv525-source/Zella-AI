#!/usr/bin/env bash
# Tests sql/zella_inbound_email_sender.sql (CodeRabbit PR #209) on an ISOLATED copy of production's database, never
# production: the cases fail without the file; the file refuses a drifted function and anything but read committed;
# it applies twice; the cases pass; the rollback (twice, through sql/rollback/run.sh) restores the function and its
# grants exactly and refuses drift; the file applies again after it.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=zpr_inbound_sender_$$   # one database per run, dropped at the end
# a run-unique template name: build_live.sh checks the template name even with --until (which builds none), so the
# shared default zlive, claimed by another run, would refuse this one (CodeAnt on #769)
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-${DB}_tpl}
. "$REPO/tests/lib/isolated_guard.sh"
zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
bash "$REPO/tests/lib/build_live.sh" "$DB" --until zella_inbound_email_sender > /dev/null
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1 -v ON_ERROR_ROLLBACK=off)
MIG="$REPO/sql/zella_inbound_email_sender.sql"
RB="$REPO/sql/rollback/zella_inbound_email_sender_rollback.sql"
FN="'public.zella_receive_inbound_email(text,jsonb)'::regprocedure"
state() { "${P[@]}" -c "select pg_get_functiondef(oid), proacl, proowner, provolatile from pg_proc where oid = $FN"; }
archived() { "${P[@]}" -c "select count(*) from public.zella_function_archive where migration = 'zella_inbound_email_sender'"; }
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q; }
pass=0; ok() { echo "PASS $1"; pass=$((pass + 1)); }
fail() { echo "FAIL $1"; exit 1; }

[ "$("${P[@]}" -c "select md5(pg_get_functiondef($FN))")" = 1f3faa7e6a9fe868b8fd87c4cf22c880 ] || fail "the isolated copy is not production's receiver"
before=$(state)
"${P[@]}" -f "$HERE/cases.sql" > /dev/null 2>&1 && fail "the cases passed without the file"
ok "the cases fail on production's receiver (the finding is real)"

for f in "$MIG" "$RB"; do
  if out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -f "$f" 2>&1); then fail "$(basename "$f") ran at repeatable read"; fi
  [[ "$out" == *ISOLATION_REQUIRED* ]] || fail "$(basename "$f") at repeatable read: $out"
done
grep -qF "select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));" "$MIG" \
  && grep -qF "select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));" "$RB" || fail "the schema change lock is missing"
[ "$(state)" = "$before" ] || fail "a refused run changed the function"
ok "the file and the rollback take the schema change lock and refuse anything but read committed"

"${P[@]}" -c "alter function public.zella_receive_inbound_email(text,jsonb) stable" > /dev/null
drift=$(state)
if out=$("${P[@]}" -f "$MIG" 2>&1); then fail "the file applied over a drifted function"; fi
[[ "$out" == *VERSION_MISMATCH* && "$(state)" == "$drift" && "$(archived)" == 0 ]] || fail "drift refusal: $out"
"${P[@]}" -c "alter function public.zella_receive_inbound_email(text,jsonb) volatile" > /dev/null
[ "$(state)" = "$before" ] || fail "could not restore the function after the drift check"
ok "the file refuses a drifted function and changes nothing (VERSION_MISMATCH)"

"${P[@]}" -f "$MIG" > /dev/null; after=$(state)
"${P[@]}" -f "$MIG" > /dev/null
[ "$(state)" = "$after" ] && [ "$(archived)" = 1 ] || fail "the second run changed something"
[ "$("${P[@]}" -c "select md5(pg_get_functiondef($FN))")" = 6a50df0218c690b415494d843fbacdcc ] || fail "unexpected new md5"
[ "$("${P[@]}" -c "select has_function_privilege('service_role', $FN, 'execute') and not has_function_privilege('anon', $FN, 'execute')
     and not has_function_privilege('authenticated', $FN, 'execute')")" = t ] || fail "grants changed"
ok "the file applies twice with the same result; service role only"

"${P[@]}" -f "$HERE/cases.sql" > /dev/null
ok "cases: display name spoofing refused, bad senders ignored, real senders and opt-outs work, the other business untouched"

"${P[@]}" -c "alter function public.zella_receive_inbound_email(text,jsonb) stable" > /dev/null
drift=$(state)
if out=$(rollback 2>&1); then fail "the rollback ran over a drifted function"; fi
[[ "$out" == *ROLLBACK_DRIFT* && "$(state)" == "$drift" && "$(archived)" == 1 ]] || fail "rollback drift refusal: $out"
"${P[@]}" -c "alter function public.zella_receive_inbound_email(text,jsonb) volatile" > /dev/null
[ "$(state)" = "$after" ] || fail "could not restore the function after the rollback drift check"
ok "the rollback refuses a drifted function and changes nothing (ROLLBACK_DRIFT)"

rollback > /dev/null; rollback > /dev/null
[ "$(state)" = "$before" ] && [ "$(archived)" = 0 ] || fail "the rollback did not restore production's function exactly"
ok "the rollback (run twice) restores production's function, grants and owner exactly"

"${P[@]}" -f "$MIG" > /dev/null
[ "$(state)" = "$after" ] || fail "the file did not apply again after the rollback"
ok "the file applies again after the rollback"
echo "ALL PASSED ($pass checks)"
