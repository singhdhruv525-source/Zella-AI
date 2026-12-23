#!/usr/bin/env bash
# Fixture: a security suite that only records the database name prefix the rehearsal gave it (in ZRR_TEST_PREFIX_FILE)
printf '%s' "$ZSEC_PREFIX" > "$ZRR_TEST_PREFIX_FILE"
echo "PASS fixture_prefix: ran"
