#!/usr/bin/env bash
# Fixture: a security suite that ran some tests (one passing, one failing) and was then refused part way (as its isolation
# guard refuses a database name that is too long): its result is incomplete, never a list of failures to compare
echo "PASS fixture_first: ran"
echo "FAIL fixture_second: a real failure"
echo "REFUSED: 'zrr123456781234_s_owner_invitation_acceptance' is not a test database name (z..., lower case)" >&2
exit 1
