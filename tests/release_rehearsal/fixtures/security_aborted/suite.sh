#!/usr/bin/env bash
# Fixture: a security suite that reports one failing test and then stops early (exit 1, no completion marker): what it
# printed is not a result, so the rehearsal fails as a harness failure (CodeAnt P2 on #284)
echo "PASS fixture_first: ran"
echo "FAIL fixture_second: a real failure"
exit 1
