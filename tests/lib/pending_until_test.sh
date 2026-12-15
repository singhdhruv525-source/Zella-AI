#!/usr/bin/env bash
# Checks that tests/lib/pending_until.sh refuses (REFUSED, from tests/lib/isolated_guard.sh) before it applies anything
# when the target is not a test database on the isolated test server: a network host, or a name that is not a test
# database name (z..., lower case). Nothing is applied in any of these cases (CodeAnt on #838).
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
fails=0
refused() {   # refused <label> <host> <port> <db>
  local out
  if out=$(ZPG_HOST="$2" ZPG_PORT="$3" "$HERE/pending_until.sh" "$4" --all 2>&1); then
    echo "FAIL pending_until: $1 (accepted)"; fails=$((fails + 1))
  elif echo "$out" | grep -q '^REFUSED'; then
    echo "PASS pending_until: $1"
  else
    echo "FAIL pending_until: $1 (stopped for another reason: $(echo "$out" | head -1))"; fails=$((fails + 1))
  fi
}
refused "a network host is refused"                   db.example.invalid 5432 zpending_test
refused "a database name that is not a test one"      /var/lib/postgresql/zella-sec 55433 Production_DB
refused "the maintenance database is refused"          /var/lib/postgresql/zella-sec 55433 postgres_x
# a name that is not pending (misspelled, or applied) is refused before any file is applied: on an empty test database
# the first pending file would fail, so the message shows which check stopped it
export ZPG_HOST=/var/lib/postgresql/zella-sec ZPG_PORT=55433; E=zpending_until_empty_$$
psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "create database $E" > /dev/null
for name in zella_no_such_file zella_business_email_datez; do
  out=$("$HERE/pending_until.sh" "$E" "$name" 2>&1); rc=$?
  if [ $rc -ne 0 ] && echo "$out" | grep -q "sql/$name.sql is not pending" && ! echo "$out" | grep -q 'failed:'; then
    echo "PASS pending_until: '$name' (not pending) is refused before anything is applied"
  else echo "FAIL pending_until: '$name' (not pending): $(echo "$out" | head -1)"; fails=$((fails + 1)); fi
done
out=$("$HERE/pending_until.sh" "$E" zella_business_email_dates zella_no_such_file 2>&1)
if [ $? -ne 0 ] && echo "$out" | grep -q "does not come before" && ! echo "$out" | grep -q 'failed:'; then
  echo "PASS pending_until: a start that is not before the end is refused before anything is applied"
else echo "FAIL pending_until: start not before the end: $(echo "$out" | head -1)"; fails=$((fails + 1)); fi
psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists $E" > /dev/null
[ "$fails" = 0 ]
