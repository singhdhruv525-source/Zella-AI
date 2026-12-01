#!/usr/bin/env bash
# Sourced by the "Manage after setup" suites (tests/admin_closures, admin_numbers, admin_members, admin_billing_state).
# Needs P (the psql command array for the test database) and U (a user id prefix without its last digit).
#   as <user digit> <sql> [aal]  runs as that signed in person (aal2 unless given); prints the first line of the answer,
#                                or the error code alone (NOT_ALLOWED, MFA_REQUIRED, ...)
#   anon <sql>                    the same, signed out
as() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}$1', 'role', 'authenticated', 'aal', '${3:-aal2}')::text, true);
  set local role authenticated; $2; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
anon() { "${P[@]}" -c "begin; set local role anon; $1; commit;" 2>&1 | sed -E 's/^ERROR: +//' | grep . | head -1; }
