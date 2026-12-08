#!/usr/bin/env bash
# Fixture: a security suite that can't copy the database for one test on every run, so that test never runs
echo "PASS fixture_ok"
echo "FAIL copy $ZSEC_FROM for fixture_never_ran"
echo; echo "1 FAILED"; exit 1
