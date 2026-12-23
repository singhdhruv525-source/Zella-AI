#!/usr/bin/env bash
# A message template never names both a business and an industry (sql/zella_template_scope.sql; TEN-3, audit R4-2). ISOLATED copy of
# production plus every file before this one in the deploy order; never production. Builds its own database (DB, default
# ztmplscope_<pid>) and drops it at the end.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; NAME=zella_template_scope
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${DB:-ztmplscope_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists \"$DB\"" > /dev/null 2>&1' EXIT
{ "$REPO/tests/lib/build_live.sh" "$DB" && "$REPO/tests/lib/state_before.sh" "$DB" $NAME; } > /dev/null || { echo "FAIL build"; exit 1; }
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtA -v ON_ERROR_STOP=1 -d "$DB")
q() { "${P[@]}" -c "$1" 2>&1; }; apply() { "${P[@]}" -f "$REPO/sql/$NAME.sql" 2>&1; }
rb() { "$REPO/sql/rollback/run.sh" "$REPO/sql/rollback/${NAME}_rollback.sql" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1; }
n=0; fails=0
is() { n=$((n + 1)); if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: got [$2], wanted [$3]"; fails=$((fails + 1)); fi; }
has() { n=$((n + 1)); case "$2" in *"$3"*) echo "PASS $1" ;; *) echo "FAIL $1: got [$2], wanted $3"; fails=$((fails + 1)) ;; esac; }
cons() { q "select coalesce(string_agg(conname || pg_get_constraintdef(oid), '|' order by conname), '') from pg_constraint where conrelid = 'public.message_templates'::regclass"; }
B=f9500000-0000-4000-8000-00000000000a
q "insert into public.businesses (id, name) values ('$B', 'A Test Salon')" > /dev/null
IND=$(q "select id from public.industries limit 1"); [ -n "$IND" ] || { q "insert into public.industries (slug, name) values ('test_trade', 'Test trade')" > /dev/null; IND=$(q "select id from public.industries limit 1"); }
add() { q "insert into public.message_templates (business_id, industry_id, key, channel, body) values ($1, $2, '$3', 'sms', 'Hello')"; }
before=$(cons)
is "before the file a row may name both: the gap" "$(add "'$B'" "'$IND'" both)" ""
has "with such a row the file refuses and changes nothing" "$(apply)" TEMPLATE_SCOPE_EXISTS; is "nothing changed" "$(cons)" "$before"
q "delete from public.message_templates where key = 'both'" > /dev/null
is "it applies" "$(apply)" ""; after=$(cons); is "twice changes nothing" "$(apply)$(cons)" "$after"
has "a row with both is refused" "$(add "'$B'" "'$IND'" both)" message_templates_one_scope
is "one for a business, one for an industry and one for everyone are fine" "$(add "'$B'" null a)$(add null "'$IND'" b)$(add null null c)" ""
has "nor can a business's become an industry's too" "$(q "update public.message_templates set industry_id = '$IND' where key = 'a'")" message_templates_one_scope
q "alter table public.message_templates drop constraint message_templates_one_scope; alter table public.message_templates add constraint message_templates_one_scope check (true)" > /dev/null
has "a different check of that name: the file refuses" "$(apply)" VERSION_MISMATCH; has "and so does the rollback" "$(rb)" ROLLBACK_DRIFT
q "alter table public.message_templates drop constraint message_templates_one_scope" > /dev/null; apply > /dev/null
rb > /dev/null; is "rollback is exact" "$(cons)" "$before"; rb > /dev/null; is "twice too" "$(cons)" "$before"
echo "template_scope: $((n - fails)) passed, $fails failed"; [ "$fails" = 0 ]
