#!/usr/bin/env bash
# Sourced by tests of one migration on an isolated copy of production's structure (tests/lib/build_live.sh). Needs P (the
# psql command array for that database), REPO, HERE (its test.sql), DB, ZPG_HOST and ZPG_PORT. Never production (QA-1).
#   fp                                       the structure's fingerprint (sql/live/fingerprint.sql)
#   zella_expect_test_fails_without          stops the script when $HERE/test.sql passes before the migration
#   zella_apply_rollback_reapply <file> <rb> applies twice, runs test.sql, rolls back twice through sql/rollback/run.sh,
#                                            checks the fingerprint is exactly as before, and applies again
fp() { "${P[@]}" -f "$REPO/sql/live/fingerprint.sql" | md5sum | cut -c1-32; }
zella_expect_test_fails_without() {
  if "${P[@]}" -f "$HERE/test.sql" > /dev/null 2>&1; then echo "FAIL the test passed without the migration"; exit 1; fi
  echo "PASS the test fails without the migration"
}
zella_apply_rollback_reapply() {
  local f=$1 rb=$2 before
  before=$(fp)
  "${P[@]}" -f "$f"; "${P[@]}" -f "$f"
  "${P[@]}" -f "$HERE/test.sql"
  "$REPO/sql/rollback/run.sh" "$rb" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q
  "$REPO/sql/rollback/run.sh" "$rb" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q
  [ "$(fp)" = "$before" ] || { echo "FAIL the rollback did not restore production's structure exactly"; exit 1; }
  echo "PASS rollback twice restores production's structure exactly"
  "${P[@]}" -f "$f"
  echo "PASS applies again after the rollback"
}
