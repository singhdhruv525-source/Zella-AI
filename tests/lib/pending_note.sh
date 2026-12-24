#!/usr/bin/env bash
# tests/lib/pending_note.sh <file without .sql> ...: a suite calls this when it applies a file production doesn't have yet to what it tests as
# production now (tests/lib/build_live.sh does it for ZLIVE_PENDING). It says so, and tells whoever runs the suite through the file
# $ZLIVE_NOTED, so a hidden output can't hide it: tests/lib/own_state.sh names the files in its last line, tests/run_all.sh marks the suite green*.
# Its tests: tests/lib/own_state_test.sh, tests/lib/run_all_test.sh
for n in "$@"; do
  echo "NOTE production now, and sql/$n.sql, which is not applied there yet"
  [ -z "${ZLIVE_NOTED:-}" ] || echo "$n" >> "$ZLIVE_NOTED"
done
