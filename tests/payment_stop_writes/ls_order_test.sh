#!/usr/bin/env bash
# tests/payment_stop_writes/after_stop_line.sh chooses its order on what the live switches file is written to accept,
# never on whether its apply happened to fail (CodeAnt on #738): with a live switches file that accepts #727's
# zella_prepare_sms (a5e0c67e) but fails on top of #727 (an injected error, raised only when #727's version is there, so
# the other order would still apply), the suite fails ("live switches on top of #727 (production's order)") and passes
# nothing, instead of quietly taking the other order. Isolated server only; the suite makes, and drops, only its own
# run-unique databases (ZTEST_DB below; ZPG_TEMPLATE is passed through).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
pass=0; fail=0; ok() { echo "PASS $*"; pass=$((pass + 1)); }; bad() { echo "FAIL $*"; fail=$((fail + 1)); }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
{ cat <<'SQL'
do $$ begin
  if md5(pg_get_functiondef('public.zella_prepare_sms(uuid,uuid,text,jsonb,text)'::regprocedure)) = 'a5e0c67e3eb9bcaa1ad88f13380860f0' then
    raise exception 'INJECTED_FAILURE: only on top of #727';
  end if;
end $$;
SQL
  cat "$REPO/sql/zella_live_switches.sql"; } > "$T/live_switches.sql"
grep -q a5e0c67e3eb9bcaa1ad88f13380860f0 "$T/live_switches.sql" || { bad "the copy no longer names #727's a5e0c67e"; exit 1; }
out=$(ZPSW_LIVE_SWITCHES="$T/live_switches.sql" ZTEST_DB=zpswls_$$ bash "$REPO/tests/payment_stop_writes/after_stop_line.sh" 2>&1); rc=$?
[ $rc -ne 0 ] && grep -q '^FAIL live switches on top of #727 (production.s order): INJECTED_FAILURE' <<< "$out" && ! grep -q '^PASS' <<< "$out" \
  && ok "a live switches file that fails on top of #727 fails the suite (no other order taken, nothing passed)" \
  || bad "rc $rc: $(grep -m3 -E '^(PASS|FAIL)' <<< "$out")"
echo "$pass passed, $fail failed"; [ "$fail" = 0 ]
