#!/usr/bin/env bash
# The 28 October 2026 features (on call rota, languages, review replies, cross-sell, scorecards, status page,
# notification extras) on ISOLATED copies of production now (tests/lib/build_live.sh; never production, QA-1). Test data
# only (SEC-4); nothing is sent (NN-3). The seven files are part of the schema baseline, so no earlier state can be
# built: this suite only holds production now to what they promised. One fresh copy per feature.
#   tests/features/run.sh     (env ZPG_HOST ZPG_PORT DB; FEATURES="on_call status" runs some of them; DENO)
set -uo pipefail
export ZLIVE_BUSINESSES=1   # a business written as live gets its fallback number first, as a real one (tests/lib/live_businesses.sql)
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${DB:-zfeatures_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
. "$REPO/tests/lib/now_helpers.sh"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
DENO=${DENO:-deno}; WORK=$(mktemp -d)
trap '"${P[@]}" -d postgres -c "drop database if exists $DB with (force)" > /dev/null 2>&1; rm -rf "$WORK"' EXIT
FAILS=0; fail() { echo "FAIL $*"; FAILS=$((FAILS + 1)); }; pass() { echo "PASS $*"; }
q() { "${P[@]}" -d "$1" -c "$2"; }
cd "$HERE"   # the test files read ../voice-reliability/fixture.sql
for f in ${FEATURES:-on_call languages reviews cross_sell scorecards status notification_extras}; do
  "$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || { fail "$f: could not build the copy"; exit 1; }
  # Zella Voice's own templates and settings, as in production (no customer data; every live switch off)
  q "$DB" "delete from public.industries" > /dev/null && "$REPO/tests/fixtures/load_reference.sh" "$DB" > /dev/null || { fail "$f: reference configuration"; exit 1; }
  zella_launch_industries
  # the test people the files name, with their email addresses verified
  q "$DB" "insert into auth.users (id, email, email_confirmed_at)
    select v.id::uuid, 'person' || v.n || '@features.zella.test', now()
      from (values (1, '0aaaaaaa-0000-4000-8000-000000000001'), (2, '0aaaaaaa-0000-4000-8000-000000000002'), (3, '0aaaaaaa-0000-4000-8000-000000000003'),
                   (4, '0bbbbbbb-0000-4000-8000-000000000001'), (5, '0bbbbbbb-0000-4000-8000-000000000009'), (6, '0dddddd0-0000-4000-8000-000000000001')) v(n, id)" > /dev/null || { fail "$f: test people"; continue; }
  zella_confirm_emails
  before=$FAILS
  out=$("${P[@]}" -d "$DB" -f "${f}_test.sql" 2>&1) || fail "${f}_test: $(grep -m1 -A2 -E 'ERROR|error:' <<< "$out" | tr '\n' ' ')"
  grep -o 'PASS.*' <<< "$out" || { [ "$FAILS" != "$before" ] || fail "${f}_test checked nothing"; }
  if [ -f "${f}_after.sh" ]; then . "./${f}_after.sh"; fi
done
echo; if [ "$FAILS" = 0 ]; then echo "ALL PASSED"; else echo "$FAILS FAILED"; exit 1; fi
