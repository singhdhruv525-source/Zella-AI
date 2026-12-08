#!/usr/bin/env bash
# Fixture: a security suite whose tests pass but whose own cleanup fails, on every run (the base and the result): a
# failure of the runner, never a test name that "already fails on production"
echo "PASS fixture_ok"
echo "FAIL cleanup: zsfixture_left could not be dropped; drop it by this exact name"
echo "FAIL second run of zz_fixture.sql: ERROR:  fixture"
echo "SECURITY SUITE COMPLETE: ran=0 of=0"   # it went through all it holds (no test files here): a complete run whose own steps failed
exit 1
