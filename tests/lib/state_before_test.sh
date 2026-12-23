#!/usr/bin/env bash
# Checks tests/lib/state_before.sh: it refuses a target that isn't a test database on the isolated test server, and a
# name with no sql/ file, before anything is built or applied; an applied file (in sql/MANIFEST) gets production as it
# stood just before it, so its own suite can still run it.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
fails=0; ok() { echo "PASS state_before: $*"; }; bad() { echo "FAIL state_before: $*"; fails=$((fails + 1)); }
out=$(ZPG_HOST=db.example.invalid ZPG_PORT=5432 "$HERE/state_before.sh" zstate_test zella_business_clock 2>&1) \
  && bad "a network host was accepted" || { grep -q '^REFUSED' <<< "$out" && ok "a network host is refused" || bad "network host: $(echo "$out" | head -1)"; }
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
out=$("$HERE/state_before.sh" Production_DB zella_business_clock 2>&1) \
  && bad "a database that is not a test one was accepted" || { grep -q '^REFUSED' <<< "$out" && ok "a database that is not a test one is refused" || bad "not a test db: $(echo "$out" | head -1)"; }
for name in zella_no_such_file "zella_business_clock;x" ".*"; do
  out=$("$HERE/state_before.sh" zstate_test_$$ "$name" 2>&1) && bad "'$name' was accepted" \
    || { grep -q "does not exist" <<< "$out" && ok "'$name' (no such file) is refused" || bad "'$name': $(echo "$out" | head -1)"; }
done
# the lookup in sql/MANIFEST gives the same answer every time: "sed | grep -q" under pipefail did not (grep stops reading
# early, sed is cut off, and a file that IS applied read as "not pending" about one time in four, 22 Dec 2026)
wrong=$(grep -nE 'MANIFEST" *\| *grep -[a-zA-Z]*q' "$REPO"/tests/lib/*.sh "$REPO"/tests/*/*.sh | grep -v 'state_before_test.sh')
[ -z "$wrong" ] && ok "no helper or suite reads sql/MANIFEST into grep -q" || bad "reads sql/MANIFEST into grep -q: $wrong"
# an applied file: production as it stood just before it (the last file in sql/MANIFEST, so its own change is absent)
last=$(sed -e 's/#.*//' -e 's/[[:space:]]//g' "$REPO/sql/MANIFEST" | grep -v '^$' | tail -1)
DB=zstate_before_$$
if "$HERE/state_before.sh" "$DB" "$last" > /dev/null 2>&1; then ok "an applied file ($last) gets the state just before it"
else bad "an applied file ($last) was refused"; fi
psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists $DB" > /dev/null 2>&1
# and the state is the one before the file, not after it (CodeAnt on #845): sql/zella_business_clock.sql (applied) marks
# every function it rewrites with /* zella_business_clock */, so just before it no function holds the mark; production
# now (build_live.sh, every applied file) holds it, which shows the check can tell the two apart
mark() { psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d "$1" -c "select count(*) from pg_proc where prosrc like '%/* zella_business_clock */%'" 2>&1; }
if "$HERE/state_before.sh" "$DB" zella_business_clock > /dev/null 2>&1; then
  n=$(mark "$DB"); [ "$n" = 0 ] && ok "the state before zella_business_clock lacks its change" || bad "the state before zella_business_clock already holds its change ($n functions)"
else bad "zella_business_clock was refused"; fi
psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists $DB" > /dev/null 2>&1
if "$REPO/tests/lib/build_live.sh" "$DB" > /dev/null 2>&1; then
  n=$(mark "$DB"); [ "$n" -gt 0 ] 2>/dev/null && ok "production now holds zella_business_clock's change ($n functions), so the check above can fail" || bad "production now lacks zella_business_clock's mark ($n)"
else bad "build_live.sh failed"; fi
psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists $DB" > /dev/null 2>&1
[ "$fails" = 0 ]
