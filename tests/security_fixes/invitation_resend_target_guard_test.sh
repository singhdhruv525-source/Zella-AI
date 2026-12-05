#!/usr/bin/env bash
# tests/security_fixes/invitation_resend_authorization.sh uses only a database it creates itself (CodeRabbit on #239):
# given the name of a database that already exists (a plain one, or one marked as another test's template), it refuses
# before building and leaves that database untouched; it never ends that database's sessions or drops it. Isolated
# server only (QA-1). The databases below are this test's own, created and dropped by their exact names.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
PLAIN=zirg_plain_$$; TPL=zirg_tpl_$$
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$PLAIN" || exit 1
A=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
cleanup() { for d in "$PLAIN" "$TPL"; do "${A[@]}" -d postgres -c "drop database if exists $d" > /dev/null 2>&1; done; }
trap cleanup EXIT
for d in "$PLAIN" "$TPL"; do
  "${A[@]}" -d postgres -c "create database $d" > /dev/null && "${A[@]}" -d "$d" -c "create table keep_me (x int); insert into keep_me values (1)" > /dev/null || { echo "FAIL setup $d"; exit 1; }
done
"${A[@]}" -d postgres -c "comment on database $TPL is 'abcdef012345'" > /dev/null   # how tests/lib/build_live.sh marks a template
for d in "$PLAIN" "$TPL"; do
  out=$(ZTEST_DB=$d timeout 300 bash "$REPO/tests/security_fixes/invitation_resend_authorization.sh" 2>&1); code=$?
  kept=$("${A[@]}" -d "$d" -c "select count(*) from keep_me" 2>/dev/null)
  [ $code -ne 0 ] && [[ "$out" == *REFUSED* ]] && [ "$kept" = 1 ] \
    && ok "an existing database ($([ "$d" = "$TPL" ] && echo "marked as a template" || echo plain)) is refused and left untouched" \
    || bad "existing $d: exit $code, kept [$kept], $(echo "$out" | grep -v NOTICE | tail -1)"
done
# with no name given, each run uses a new name (the process id), so two runs never share one
names=$(grep -c 'DB=${ZTEST_DB:-zpr_invitation_resend_$$}' "$REPO/tests/security_fixes/invitation_resend_authorization.sh")
[ "$names" = 1 ] && ok "with no name given, each run uses a new name (zpr_invitation_resend_<pid>)" || bad "default name"
echo "$passes passed, $fails failed"; [ $fails -eq 0 ]
