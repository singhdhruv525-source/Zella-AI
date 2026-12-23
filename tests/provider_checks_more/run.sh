#!/usr/bin/env bash
# sql/zella_provider_checks_more.sql on an ISOLATED copy of production (tests/lib/aiphone_fixtures.sh, made up people
# only), never production (QA-1). Checks: the copy has production's two functions (md5 as read on 16 Dec 2026); the four
# new services record and the old three still do; only anthropic is handed to the n8n workflow; bills: only the owner
# and the partner set and read them, input checks, one row per service and month (a second set replaces it), audited
# with the old and the new row; grants; applies twice; rollback exactly (md5 and grants of every public function),
# twice, keeps the bills; applies again and finds them; drift refused both ways.
#   tests/provider_checks_more/run.sh            all of it
#   BEFORE=1 tests/provider_checks_more/run.sh   the behaviour checks without the file (they must fail)
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; DB=${DB:-zt_provider_checks_more}
. "$REPO/tests/lib/own_state.sh" zella_provider_checks_more   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
trap 'for d in "$DB"; do psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists \"$d\" with (force)" > /dev/null 2>&1; done' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1"; }
srv() { "${P[@]}" -c "set client_min_messages = warning" -c "set role service_role" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | head -1; }
finish() { echo "$passes passed, $fails failed"; [ "$fails" = 0 ]; }
# made up people only (SEC-4): U1 the owner, U2 the partner, U3 platform operations, U5 read only, U7 billing
U=cb000000-0000-0000-0000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1','owner@providers.test',now()), ('${U}2','partner@providers.test',now()),
     ('${U}3','ops@providers.test',now()), ('${U}5','readonly@providers.test',now()), ('${U}7','billing@providers.test',now());
   insert into public.platform_admins (user_id, role, is_active) values ('${U}1','zella_owner',true), ('${U}2','read_only_admin',true),
     ('${U}3','platform_operations',true), ('${U}5','read_only_admin',true), ('${U}7','billing_admin',true)" > /dev/null || { echo "FAIL fixtures"; exit 1; }
[ "$(srv "select public.zella_platform_partner_set('${U}1', '${U}2', 'Test partner')" | grep -c -E '^[A-Z_]+$')" = 0 ] || { echo "FAIL partner"; exit 1; }
F="$REPO/sql/zella_provider_checks_more.sql"; RB="$REPO/sql/rollback/zella_provider_checks_more_rollback.sql"
REC="'public.zella_record_provider_check(text,boolean,text)'::regprocedure"; CLAIM="'public.zella_claim_provider_checks(integer)'::regprocedure"
FP="select md5(string_agg(p.oid::regprocedure::text || md5(pg_get_functiondef(p.oid)) || coalesce(array_to_string(p.proacl, ','), ''), ',' order by p.oid::regprocedure::text)) from pg_proc p where p.pronamespace = 'public'::regnamespace"
ARCH="select count(*) from public.zella_function_archive where migration = 'zella_provider_checks_more'"
one() { q "$1" | tail -1; }
if ! zown_now; then
[ "$(one "select md5(pg_get_functiondef($REC)) || '/' || md5(pg_get_functiondef($CLAIM))")" = "a1e326e19d39c53ea4d742e913afd203/42a5d0a4d4b45d42336e8e1865c33dac" ] \
  && ok "the copy has production's two functions" || bad "the copy's functions differ from production's"
fi
q "insert into public.platform_settings (key, value) values ('provider_checks_live', 'true'::jsonb) on conflict (key) do update set value = excluded.value" > /dev/null

checks() {
  for p in stripe cartesia elevenlabs anthropic n8n; do
    [ "$(srv "select public.zella_record_provider_check('$p', true, null)")" = ok ] && ok "records a $p check" || bad "record $p"
  done
  [ "$(srv "select public.zella_record_provider_check('telnyx', false, 'timeout')")" = failed ] && ok "the old services still record" || bad "record telnyx"
  [ "$(srv "select public.zella_record_provider_check('acme', true, null)")" = UNKNOWN_PROVIDER ] && ok "an unknown service is refused" || bad "unknown"
  q "delete from public.provider_health" > /dev/null
  c=$(srv "select string_agg(x ->> 'provider', ',' order by x ->> 'provider') from jsonb_array_elements(public.zella_claim_provider_checks(10)) x")
  [ "$c" = "anthropic,resend,telnyx,vapi" ] && ok "the workflow is handed anthropic too, never the three the server checks" || bad "claim: $c"
  set_bill() { srv "select public.zella_provider_bill_set('$1', '$2', '$3', $4, 'USD', 'June bill')${5:-->> 'amount_cents'}"; }
  [ "$(set_bill "${U}7" n8n 2026-12-01 5000)" = APPROVER_REQUIRED ] && ok "a billing admin can't set a bill" || bad "billing set"
  [ "$(set_bill "${U}3" n8n 2026-12-01 5000)" = APPROVER_REQUIRED ] && ok "nor platform operations" || bad "ops set"
  [ "$(set_bill "${U}1" acme 2026-12-01 5000)" = INVALID_PROVIDER ] && ok "only a known service" || bad "provider"
  [ "$(set_bill "${U}1" n8n 2026-12-15 5000)" = INVALID_MONTH ] && ok "the month is its first day" || bad "month"
  [ "$(set_bill "${U}1" n8n 2026-12-01 -1)" = INVALID_AMOUNT ] && ok "no negative amount" || bad "negative"
  [ "$(set_bill "${U}1" n8n 2026-12-01 100000001)" = INVALID_AMOUNT ] && ok "at most \$1,000,000" || bad "too big"
  [ "$(srv "select public.zella_provider_bill_set('${U}1', 'n8n', '2026-12-01', 1, 'JPY', null)")" = INVALID_CURRENCY ] && ok "a price currency only" || bad "currency"
  [ "$(set_bill "${U}1" n8n 2026-12-01 5000)" = 5000 ] && ok "the owner sets a bill" || bad "owner set"
  [ "$(set_bill "${U}2" n8n 2026-12-01 5200)" = 5200 ] && ok "the partner replaces it" || bad "partner set"
  [ "$(set_bill "${U}2" resend 2026-12-01 2000)" = 2000 ] && ok "another service's bill" || bad "second service"
  [ "$(one "select count(*) from public.provider_bills where month = '2026-12-01'")" = 2 ] && ok "one row per service and month" || bad "rows"
  a=$(one "select count(*) || '/' || count(*) filter (where old_data is null) || '/' || count(*) filter (where (old_data ->> 'amount_cents') = '5000' and (new_data ->> 'amount_cents') = '5200') from public.audit_logs where action = 'billing.provider_bill_set'")
  [ "$a" = "3/2/1" ] && ok "each set audited with the old and the new row" || bad "audit: $a"
  [ "$(srv "select public.zella_provider_bills('${U}5', '2026-12-01')")" = APPROVER_REQUIRED ] && ok "a read only admin can't read bills" || bad "read only read"
  r=$(srv "select string_agg((x ->> 'provider') || '=' || (x ->> 'amount_cents'), ',') from jsonb_array_elements(public.zella_provider_bills('${U}1', '2026-12-01') -> 'rows') x")
  [ "$r" = "n8n=5200,resend=2000" ] && ok "the owner reads the month's bills" || bad "read: $r"
  g=$(one "select has_function_privilege('authenticated', 'public.zella_provider_bill_set(uuid,text,date,bigint,text,text)', 'execute')::text
    || has_function_privilege('anon', 'public.zella_provider_bills(uuid,date)', 'execute')::text
    || has_table_privilege('authenticated', 'public.provider_bills', 'select')::text")
  [ "$g" = falsefalsefalse ] && ok "only the server calls them; nobody signed in reads the table" || bad "grants: $g"
}
if [ "${BEFORE:-}" = 1 ]; then checks; echo "$passes passed, $fails failed (before the file: the checks of new behaviour must fail)"; [ "$fails" -gt 0 ]; exit $?; fi
before=$(one "$FP")
if ! zown_now; then
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
after=$(one "$FP")
[ "$(one "select md5(pg_get_functiondef($REC)) || '/' || md5(pg_get_functiondef($CLAIM))")" = "24b0012d34c008cd332d64cd2a6a2a68/76b861f076df11ff157d51748e5b1161" ] \
  && ok "both functions are this file's version" || bad "new md5s"
[ "$(one "$ARCH")" = 2 ] && ok "both old versions are archived" || bad "archive"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(one "$FP")" = "$after" ] && ok "a second run changes nothing (DB-2)" || bad "second run"
fi
checks
if ! zown_now; then
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(one "$FP")" = "$before" ] && [ "$(one "$ARCH")" = 0 ] \
  && ok "the rollback puts every public function and grant back exactly" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
[ "$(one "select count(*) from public.provider_bills")" = 2 ] && ok "the rollback keeps the bills (DB-4)" || bad "bills kept"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(one "$FP")" = "$before" ] && ok "the rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(one "$FP")" = "$after" ] && [ "$(one "select count(*) from public.provider_bills")" = 2 ] \
  && ok "applies again after the rollback and keeps the bills" || bad "re-apply"
"${P[@]}" -c "create or replace function public.zella_claim_provider_checks(p_limit integer default 5) returns jsonb language sql as 'select ''[]''::jsonb'" > /dev/null
drift=$(one "$FP")
[ "$(q "$(cat "$RB")" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | grep -m1 -E '^[A-Z_]+$')" = ROLLBACK_DRIFT ] && [ "$(one "$FP")" = "$drift" ] \
  && ok "the rollback refuses a changed function (ROLLBACK_DRIFT), nothing changed" || bad "rollback drift"
"${P[@]}" -f "$RB" > /dev/null 2>&1; "${P[@]}" -c "delete from public.zella_function_archive where migration = 'zella_provider_checks_more'" > /dev/null
[ "$(q "$(cat "$F")" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | grep -m1 -E '^[A-Z_]+$')" = VERSION_MISMATCH ] && [ "$(one "$FP")" = "$drift" ] \
  && ok "the file refuses a changed function (VERSION_MISMATCH), nothing changed" || bad "apply drift"
fi
finish
