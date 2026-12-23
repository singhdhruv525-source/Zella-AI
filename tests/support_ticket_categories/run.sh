#!/bin/bash
# Support ticket categories are a fixed list, checked in the database (sql/zella_support_ticket_categories.sql; owner,
# 20 Dec 2026: "Fixed list"). Isolated server only (tests/lib/build_live.sh); never production (QA-1). Fake data only.
#   BEFORE=1 tests/support_ticket_categories/run.sh   the behavior checks without the file (they fail)
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZT_DB:-zt_ticket_categories_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zt_ticket_categories_tpl_$$_$RANDOM}
. "$REPO/tests/lib/own_state.sh" zella_support_ticket_categories   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"; export ZPG_TEMPLATE
zclaim_build ${zown_until:+--until "$zown_until"} || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1"; }
err() { "${P[@]}" -c "$1" 2>&1 | sed -nE '/violates check constraint "support_tickets_category_check"/{s/.*/CHECK_VIOLATION/p;q}; s/^ERROR: +([A-Z_]+).*/\1/p' | head -1; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_support_ticket_categories.sql"; RB="$REPO/sql/rollback/zella_support_ticket_categories_rollback.sql"
# production's fingerprint (sql/live/fingerprint.sql) does not cover check constraints: every check on support_tickets,
# validated or not, with its comment, is added
fp() { { "${P[@]}" -f "$REPO/sql/live/fingerprint.sql"; q "select string_agg(conname || ' ' || convalidated || ' ' || pg_get_constraintdef(oid) || ' ' || coalesce(obj_description(oid, 'pg_constraint'), ''), ';' order by conname) from pg_constraint where conrelid = 'public.support_tickets'::regclass and contype = 'c'"; } | md5sum | cut -c1-32; }
ORIG=$(fp)
B=0cc0ca70-0000-0000-0000-0000000000b1
q "alter table public.businesses disable trigger user; insert into public.businesses (id, name) values ('$B', 'Fake Category Co'); alter table public.businesses enable trigger user" > /dev/null
tk() { q "insert into public.support_tickets (business_id, subject, category) values ('$B', 'Fake', $1) returning id" | head -1; }

if ! zown_now; then
if [ -z "${BEFORE:-}" ]; then
  # an old value outside the list: the file refuses and changes nothing
  LEGACY=$(tk "'technical'")
  [ "$(err "$(cat "$F")")" = CATEGORY_NOT_IN_LIST ] && [ "$(fp)" = "$ORIG" ] && ok "an existing category outside the list is refused, nothing changed" || bad "legacy refusal"
  q "delete from public.support_tickets where id = '$LEGACY'" > /dev/null
  "${P[@]}" -f "$F" > /dev/null && [ "$(fp)" != "$ORIG" ] && ok "applies" || { bad "apply: $(err "$(cat "$F")")"; echo "$fails failed"; exit 1; }
  NEW=$(fp)
  "${P[@]}" -f "$F" > /dev/null && [ "$(fp)" = "$NEW" ] && ok "applies again (no change)" || bad "second apply"
  [ "$(q "select convalidated from pg_constraint where conname = 'support_tickets_category_check'")" = t ] && ok "the check is validated" || bad "validated"
  [ "$(err "begin; set transaction isolation level repeatable read; $(sed 1d "$F")")" = ISOLATION_REQUIRED ] && ok "refuses repeatable read" || bad "isolation"
fi
fi

# behavior: the seven keys and no category are accepted, anything else is refused, on insert and on update
good=0; for k in calls texts_email calendar billing setup account other; do [ -n "$(tk "'$k'" 2>/dev/null)" ] && good=$((good + 1)); done
[ $good = 7 ] && [ -n "$(tk null)" ] && ok "the seven keys and no category are accepted" || bad "accepted keys ($good)"
[ "$(err "insert into public.support_tickets (business_id, subject, category) values ('$B', 'Fake', 'Billing')")" = CHECK_VIOLATION ] && ok "a shown word instead of a key is refused" || bad "word refused"
[ "$(err "insert into public.support_tickets (business_id, subject, category) values ('$B', 'Fake', 'phone')")" = CHECK_VIOLATION ] && ok "a free typed category is refused" || bad "free text refused"
T=$(tk "'calls'")
[ "$(err "update public.support_tickets set category = 'urgent stuff' where id = '$T'")" = CHECK_VIOLATION ] && ok "an update to a category outside the list is refused" || bad "update refused"

if ! zown_now; then
if [ -z "${BEFORE:-}" ]; then
  q "delete from public.support_tickets where business_id = '$B'" > /dev/null
  "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q > /dev/null \
    && "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q > /dev/null \
    && [ "$(fp)" = "$ORIG" ] && ok "rollback twice restores production's structure exactly" || bad "rollback"
  [ -n "$(tk "'anything'")" ] && ok "after the rollback any category text is accepted again" || bad "after rollback"
  q "delete from public.support_tickets where business_id = '$B'" > /dev/null
  "${P[@]}" -f "$F" > /dev/null && [ "$(fp)" = "$NEW" ] && ok "applies again after the rollback" || bad "reapply"
  # drift: another check of that name is refused by both the file and the rollback
  q "alter table public.support_tickets drop constraint support_tickets_category_check; alter table public.support_tickets add constraint support_tickets_category_check check (category is null or category in ('calls'))" > /dev/null
  [ "$(err "$(cat "$F")")" = VERSION_MISMATCH ] && ok "another check of that name is refused (VERSION_MISMATCH)" || bad "drift apply"
  [ "$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1 | grep -o ROLLBACK_DRIFT | head -1)" = ROLLBACK_DRIFT ] && ok "the rollback refuses a changed check (ROLLBACK_DRIFT)" || bad "drift rollback"
fi
fi
[ $fails = 0 ] && echo "all checks passed" || echo "$fails failed"
exit $((fails > 0))
