#!/usr/bin/env bash
# SEC-6: the functions anyone can call without signing in, on production now (tests/lib/build_live.sh, an ISOLATED copy, never
# production), are exactly the ones docs/ARCHITECTURE.md section 30 lists, each with the kind it says. A migration that opens
# one more adds its line in the pull request that records it as applied.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=zanonfn_$$; . "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
A=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
trap '"${A[@]}" -d postgres -c "drop database if exists \"$DB\" with (force)" > /dev/null 2>&1' EXIT
pass=0; fail=0; ok() { pass=$((pass + 1)); echo "PASS $*"; }; bad() { fail=$((fail + 1)); echo "FAIL $*"; }
# "name kind" for every function in the table under "Functions callable without sign-in"
listed() { awk '/^\*\*Functions callable without sign-in/{on=1} on && /^\*\*Edge endpoints/{exit} on && /^\| `zella_/' "$REPO/docs/ARCHITECTURE.md" \
  | while IFS='|' read -r _ names kind _; do for n in $(grep -oE '`zella_[a-z0-9_]+`' <<< "$names" | tr -d '`'); do echo "$n $(tr -d ' ' <<< "$kind")"; done; done | LC_ALL=C sort; }
open_now() { "${A[@]}" -d "$DB" -c "select distinct proname || ' ' || case when prosecdef then 'definer' else 'invoker' end from pg_proc
  where pronamespace = 'public'::regnamespace and has_function_privilege('anon', oid, 'execute')" | LC_ALL=C sort; }
"$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || { echo "FAIL build"; exit 1; }
want=$(listed); got=$(open_now)
[ "$(grep -c . <<< "$want")" -gt 0 ] && [ -z "$(uniq -d <<< "$want")" ] && ok "the list reads, each function once ($(grep -c . <<< "$want"))" || bad "the list in ARCHITECTURE section 30 can't be read"
d=$(LC_ALL=C comm -13 <(echo "$want") <(echo "$got")); [ -z "$d" ] && ok "every function open to anyone is listed" || bad "open to anyone but not listed: $(tr '\n' ',' <<< "$d")"
d=$(LC_ALL=C comm -23 <(echo "$want") <(echo "$got")); [ -z "$d" ] && ok "every function listed is open" || bad "listed but not open: $(tr '\n' ',' <<< "$d")"
# the check sees both kinds of change
"${A[@]}" -d "$DB" -c "create function public.zella_zz_open() returns int language sql as 'select 1'; grant execute on function public.zella_zz_open() to anon; revoke all on function public.zella_public_status() from public, anon" > /dev/null
now=$(open_now); [ "$(LC_ALL=C comm -13 <(echo "$want") <(echo "$now"))" = "zella_zz_open invoker" ] && ok "a new open function is noticed" || bad "a new open function goes unnoticed"
[ "$(LC_ALL=C comm -23 <(echo "$want") <(echo "$now"))" = "zella_public_status definer" ] && ok "a closed one is noticed" || bad "a closed one goes unnoticed"
# the two public writers keep their limit (the old note said they had none)
n=$("${A[@]}" -d "$DB" -c "select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('zella_unsubscribe_lookup', 'zella_unsubscribe_email') and prosrc like '%zella_rate_limit(%'")
[ "$n" = 2 ] && ok "both unsubscribe functions have a rate limit" || bad "unsubscribe rate limit: $n of 2"
echo "$pass passed, $fail failed"; [ "$fail" = 0 ]
