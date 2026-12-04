#!/usr/bin/env bash
# The invitation email pause for the cutover deploy (owner decision of 3 Dec 2026, PR #169 review; documented in
# docs/admin/MANAGE_BACKEND.md, deploy order). Production's staff-invite has no switch yet, but every sender (today's and
# the new ones) asks zella_rate_limit for the key invite-email:business:<business>:3600 before any email and sends
# nothing when it is refused. The pause fills that counter for every business for the deploy window; the release
# removes exactly what the pause added. This runs the two SQL blocks exactly as the document writes them.
# Checks: before (allowed); the hold refuses every business's invitation emails, now and in the next two hours; the
# hold runs twice; another limit's counters are untouched; the release allows them again and removes only the hold's
# rows; the release runs twice.
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). Nothing is emailed. Fake data (SEC-4).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-${ZT_DB:-zella_invite_pause}}
"$REPO/tests/lib/build_live.sh" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
q() { "${P[@]}" -c "$1"; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
DOC="$REPO/docs/admin/MANAGE_BACKEND.md"
block() { awk -v tag="$1" '/^ *```sql$/ { inb = 1; buf = ""; next } /^ *```$/ && inb { if (buf ~ tag) print buf; inb = 0; next } inb { sub(/^   /, ""); buf = buf $0 "\n" }' "$DOC"; }
HOLD=$(block "invite-email pause: hold"); RELEASE=$(block "invite-email pause: release")
[ -n "$HOLD" ] && [ -n "$RELEASE" ] && ok "the document has the hold and the release" || { bad "the document has no pause blocks"; echo "$fails failed"; exit 1; }
BA=$(q "insert into public.businesses (name) values ('Pause Alpha') returning id" | head -1)
BB=$(q "insert into public.businesses (name) values ('Pause Beta') returning id" | head -1)
# what every sender asks before an email (staff-invite/logic.ts SEND_LIMITS: the business's 30 an hour)
send_ok() { q "select public.zella_rate_limit('invite-email:business:$1:3600', 30, 3600)"; }
q "select public.zella_rate_limit('invite:business:$BA:h', 20, 3600)" > /dev/null   # another limit, to stay untouched
[ "$(send_ok "$BA")" = t ] && ok "before: invitation emails are allowed" || bad "before"
"${P[@]}" -c "$HOLD" > /dev/null && ok "the hold runs" || bad "hold: $("${P[@]}" -c "$HOLD" 2>&1 | grep -m1 ERROR)"
[ "$(send_ok "$BA")$(send_ok "$BB")" = ff ] && ok "during the hold every business's invitation emails are refused (nothing is sent)" || bad "hold didn't refuse"
[ "$(q "select count(distinct window_start) from public.rate_limits where key = 'invite-email:business:$BA:3600' and hits >= 1000")" = 3 ] \
  && [ "$(q "select max(window_start) >= now() + interval '1 hour' from public.rate_limits where key = 'invite-email:business:$BA:3600'")" = t ] \
  && ok "the hold covers this hour and the next two (a deploy that crosses the hour stays paused)" || bad "hold windows"
"${P[@]}" -c "$HOLD" > /dev/null && [ "$(send_ok "$BA")" = f ] && ok "the hold runs twice" || bad "second hold"
[ "$(q "select hits from public.rate_limits where key = 'invite:business:$BA:h'")" = 1 ] && ok "other limits' counters are untouched" || bad "other limit changed"
"${P[@]}" -c "$RELEASE" > /dev/null && ok "the release runs" || bad "release: $("${P[@]}" -c "$RELEASE" 2>&1 | grep -m1 ERROR)"
[ "$(q "select count(*) from public.rate_limits where key like 'invite-email:business:%' and hits >= 1000")" = 0 ] && ok "the release removes the hold's rows" || bad "rows left"
[ "$(send_ok "$BA")$(send_ok "$BB")" = tt ] && ok "after the release invitation emails are allowed again" || bad "still refused"
[ "$(q "select hits from public.rate_limits where key = 'invite:business:$BA:h'")" = 1 ] && ok "the release leaves other limits alone" || bad "release touched other"
"${P[@]}" -c "$RELEASE" > /dev/null && [ "$(send_ok "$BA")" = t ] && ok "the release runs twice" || bad "second release"
echo "$fails failed"; [ "$fails" = 0 ]
