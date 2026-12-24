#!/usr/bin/env bash
# tests/payment_stop_writes/after_stop_line.sh chooses its order on what the live switches file is written to accept,
# never on whether its apply happened to fail (CodeAnt on #738): with a live switches file that accepts #727's
# zella_prepare_sms (a5e0c67e) but fails on top of #727 (an injected error, raised only when #727's version is there, so
# the other order would still apply), the suite fails ("live switches on top of #727 (production's order)") and passes
# nothing, instead of quietly taking the other order. Isolated server only; the suite makes, and drops, only its own
# run-unique databases (ZTEST_DB below). Its template is run-unique too unless ZPG_TEMPLATE is given: never the shared
# zlive, which tests/lib/build_live.sh could otherwise rebuild under another run. A template made here is recorded by
# its OID and dropped at the end, only while it is that very database; a given ZPG_TEMPLATE is never dropped.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
pass=0; fail=0; ok() { echo "PASS $*"; pass=$((pass + 1)); }; bad() { echo "FAIL $*"; fail=$((fail + 1)); }
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
dboid() { "${P[@]}" -d postgres -c "select oid from pg_database where datname = '$1'"; }
OWN_TPL=""; if [ -z "${ZPG_TEMPLATE:-}" ]; then ZPG_TEMPLATE=zpswls_${$}_tpl; OWN_TPL=$ZPG_TEMPLATE
  [ -z "$(dboid "$OWN_TPL")" ] || { echo "REFUSED: $OWN_TPL already exists" >&2; exit 1; }; fi
export ZPG_TEMPLATE; TPL_OID=""
dropown() { [ -n "$OWN_TPL" ] && [ -n "$TPL_OID" ] && [ "$(dboid "$OWN_TPL")" = "$TPL_OID" ] \
    && "${P[@]}" -d postgres -c "drop database if exists \"$OWN_TPL\" with (force)" > /dev/null 2>&1; TPL_OID=""; }
T=$(mktemp -d); trap 'rm -rf "$T"; dropown' EXIT
SHARED_BEFORE=$(dboid zlive)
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
[ -n "$OWN_TPL" ] && TPL_OID=$(dboid "$OWN_TPL")
[ $rc -ne 0 ] && grep -q '^FAIL live switches on top of #727 (production.s order): INJECTED_FAILURE' <<< "$out" && ! grep -q '^PASS' <<< "$out" \
  && ok "a live switches file that fails on top of #727 fails the suite (no other order taken, nothing passed)" \
  || bad "rc $rc: $(grep -m3 -E '^(PASS|FAIL)' <<< "$out")"
# the template: this run's own (made by the suite's build, then dropped here by its OID), and the shared zlive untouched
if [ -n "$OWN_TPL" ]; then
  made=$TPL_OID; dropown
  # (a state from before an applied file is built without any template, so there may be none to drop)
  [ -z "$(dboid "$OWN_TPL")" ] && [ "$(dboid zlive)" = "$SHARED_BEFORE" ] \
    && ok "nothing is left under this run's own template name ($OWN_TPL, made: ${made:-no}); the shared zlive untouched" \
    || bad "template: own [$OWN_TPL] made [${made:-no}] left [$(dboid "$OWN_TPL")], zlive before [$SHARED_BEFORE] after [$(dboid zlive)]"
fi
echo "$pass passed, $fail failed"; [ "$fail" = 0 ]
