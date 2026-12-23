#!/usr/bin/env bash
# Sourced by suites that also run on production now (tests/lib/own_state.sh).
#   zown_sql <file.sql> ...   for a suite whose checks are SQL files that fail before the change and pass after it: in
#     part 2 (production now) runs them alone and ends the run; in part 1 it does nothing. Called right after the build
#     and the seed; needs own_state.sh sourced before it
#   zella_launch_industries [<db>]   after the build: on production now a business is made only in a launched industry
#     (sql/zella_industry_launch_gate.sql, BIZ-8; tests/industry_launch_gate checks that gate), so every industry of this
#     copy is launched, as an owner would do. An earlier state has no launch states: nothing to do.
# Needs DB. Isolated databases only (QA-1), test data only (SEC-4).
zella_launch_industries() {
  psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "${1:-$DB}" -qtAX -v ON_ERROR_STOP=1 -c "do \$\$ begin if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'industries' and column_name = 'launch_state')
    then update public.industries set launch_state = 'launched' where launch_state <> 'launched'; end if; end \$\$" > /dev/null || { echo "FAIL could not launch the copy's industries"; exit 1; }; }
zown_sql() {
  zown_now || return 0
  local f out rc=0
  for f in "$@"; do
    if out=$(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1 -f "$f" 2>&1); then
      # a file that reported no PASS checked nothing we can see: never a pass (CodeAnt on #962)
      if grep -oE 'PASS .*' <<< "$out"; then echo "PASS ${f##*/} passes on production now"
      else echo "FAIL ${f##*/} on production now: it reported no PASS"; rc=1; fi
    else grep -oE 'PASS .*' <<< "$out" || true; echo "FAIL ${f##*/} on production now: $(grep -m3 -E 'ERROR|FAIL|CONTEXT' <<< "$out" | tr '\n' ' ')"; rc=1; fi
  done
  exit $rc; }
# zella_confirm_emails [<db>]: every test person's email address verified, as an admin's must be (zella_platform_admin_email_check)
zella_confirm_emails() {
  psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "${1:-$DB}" -qtAX -v ON_ERROR_STOP=1 -c "insert into auth.identities (user_id, provider, email, identity_data)
    select u.id, 'email', u.email, jsonb_build_object('sub', u.id, 'email', u.email, 'email_verified', true) from auth.users u
     where not exists (select 1 from auth.identities i where i.user_id = u.id)" > /dev/null || { echo "FAIL could not confirm the test people's email addresses"; exit 1; }; }
