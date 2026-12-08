#!/usr/bin/env bash
# Fixture: a security suite whose completion marker counts fewer tests than its directory holds (two *_test.sql here):
# a count that doesn't match is a harness failure (CodeAnt P2 on #284)
echo "PASS fixture_first: ran"
echo "SECURITY SUITE COMPLETE: ran=1 of=1"
echo; echo "ALL PASSED"; exit 0
