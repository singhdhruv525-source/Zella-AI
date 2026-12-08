#!/usr/bin/env bash
# Fixture: a security suite that stops before running any test (as its isolation guard would), with no FAIL line
echo "REFUSED: the fixture suite stops before any test" >&2
exit 1
