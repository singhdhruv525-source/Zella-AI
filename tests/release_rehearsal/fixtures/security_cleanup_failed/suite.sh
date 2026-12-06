#!/usr/bin/env bash
# Fixture: a security suite whose tests pass but whose own cleanup fails, on every run (the base and the result): a
# failure of the runner, never a test name that "already fails on production"
echo "PASS fixture_ok"
echo "FAIL cleanup: zsfixture_left could not be dropped; drop it by this exact name"
echo "FAIL second run of zz_fixture.sql: ERROR:  fixture"
exit 1
