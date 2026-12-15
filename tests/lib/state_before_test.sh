#!/usr/bin/env bash
# Checks tests/lib/state_before.sh: it refuses a target that isn't a test database on the isolated test server, and a
# name with no sql/ file, before anything is built or applied; an applied file (in sql/MANIFEST) gets production as it
# stood just before it, so its own suite can still run it.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
fails=0; ok() { echo "PASS state_before: $*"; }; bad() { echo "FAIL state_before: $*"; fails=$((fails + 1)); }
out=$(ZPG_HOST=db.example.invalid ZPG_PORT=5432 "$HERE/state_before.sh" zstate_test zella_business_clock 2>&1) \
  && bad "a network host was accepted" || { echo "$out" | grep -q '^REFUSED' && ok "a network host is refused" || bad "network host: $(echo "$out" | head -1)"; }
export ZPG_HOST=/var/lib/postgresql/zella-sec ZPG_PORT=55433
out=$("$HERE/state_before.sh" Production_DB zella_business_clock 2>&1) \
  && bad "a database that is not a test one was accepted" || { echo "$out" | grep -q '^REFUSED' && ok "a database that is not a test one is refused" || bad "not a test db: $(echo "$out" | head -1)"; }
for name in zella_no_such_file "zella_business_clock;x" ".*"; do
  out=$("$HERE/state_before.sh" zstate_test_$$ "$name" 2>&1) && bad "'$name' was accepted" \
    || { echo "$out" | grep -q "does not exist" && ok "'$name' (no such file) is refused" || bad "'$name': $(echo "$out" | head -1)"; }
done
# an applied file: production as it stood just before it (the last file in sql/MANIFEST, so its own change is absent)
last=$(sed -e 's/#.*//' -e 's/[[:space:]]//g' "$REPO/sql/MANIFEST" | grep -v '^$' | tail -1)
DB=zstate_before_$$
if "$HERE/state_before.sh" "$DB" "$last" > /dev/null 2>&1; then ok "an applied file ($last) gets the state just before it"
else bad "an applied file ($last) was refused"; fi
psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists $DB" > /dev/null 2>&1
[ "$fails" = 0 ]
