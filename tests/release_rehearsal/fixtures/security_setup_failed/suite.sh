#!/usr/bin/env bash
# Fixture: a security suite whose one test never runs because its setup copy fails, on the base and the result alike
# (the tenant specialist's advisory on #284): a setup failure is a harness error, not counted as run, and it fails the
# rehearsal even though it is the same on both sides, with nothing compared
echo "FAIL copy $ZSEC_FROM for fixture_setup"
echo "SECURITY SUITE COMPLETE: ran=0 of=1"
echo; echo "1 FAILED"; exit 1
