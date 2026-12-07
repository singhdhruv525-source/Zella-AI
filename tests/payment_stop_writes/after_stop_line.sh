#!/usr/bin/env bash
# sql/zella_payment_stop_writes.sql (R12b) on top of #727 (owner decision D-258, 7 Dec 2026): #727 (applied to production
# 7 Dec 2026, card 727-1) created public.payment_stop_tables with its one row (zella_sms_stop_line_days, not guarded).
# This file used to adopt that list and its rollback dropped it whatever made it, so #727's own exact rollback then
# refused (ROLLBACK_DRIFT; NN-10). On ISOLATED copies of production's database (tests/lib/build_live.sh) with #678,
# #725 and #727 (fake vault secret), then what this file needs (admin access safety, live switches, platform approvers,
# the invitation email gate, R12a). Never production (QA-1). Made up data (SEC-4); nothing is sent (NN-3). Checks:
#   - over #727's list the file applies, twice: #727's row kept exactly, this file's rows added, the guard on its tables;
#   - its rollback (twice) removes only the rows it added and keeps #727's list and row: the structure and the list are
#     exactly as before it; then #727's own rollback runs (it found its list and row as it made them);
#   - the file applies again after its rollback, same state;
#   - a row in the list for one of this file's tables with other values stops the file (VERSION_MISMATCH), nothing changed;
#   - the other order (this file makes the list, then #727 adds its row): rolled back newest first, the list goes with
#     this file's rollback once empty, and the structure is exactly as before both.
#   ZTEST_DB (default zpsw727_$$) and ZPG_TEMPLATE (default zlive) choose the names; every database made here is dropped.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZTEST_DB:-zpsw727_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
F="$REPO/sql/zella_payment_stop_writes.sql"; RB="$REPO/sql/rollback/zella_payment_stop_writes_rollback.sql"
SL="$REPO/sql/zella_sms_stop_line.sql"; SLR="$REPO/sql/rollback/zella_sms_stop_line_rollback.sql"; LS="$REPO/sql/zella_live_switches.sql"
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
made=()
cleanup() { for d in "${made[@]}"; do "${P[@]}" -d postgres -c "drop database if exists \"$d\" with (force)" > /dev/null 2>&1; done; }
trap cleanup EXIT
finish() { echo "$passes passed, $fails failed"; [ "$fails" = 0 ]; exit; }
err() { "${P[@]}" -d "$DB" -f "$1" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p; t; s/^.*ERROR: .*/ERROR/p' | head -1; }
rb() { "$REPO/sql/rollback/run.sh" "$1" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p; t; s/^.*ERROR: .*/ERROR/p' | head -1; }
q() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "$1" 2>&1 | tail -1; }
fp() { "${P[@]}" -d "$DB" -f "$REPO/sql/live/fingerprint.sql" | md5sum; }
s() { echo "$REPO/sql/$1.sql"; }
chain() { for f in "$@"; do e=$(err "$(s "$f")"); [ -z "$e" ] || { echo "$f:$e"; return; }; done; }
LIST="select count(*) || ':' || coalesce(md5(string_agg(table_name || ':' || guarded || ':' || why, ',' order by table_name)), '') from public.payment_stop_tables"
ROW727="select coalesce((select guarded || ':' || why from public.payment_stop_tables where table_name = 'zella_sms_stop_line_days'), 'none')"
HAS="select to_regclass('public.payment_stop_tables') is not null"
fresh() { zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$1" || exit 1; made+=("$1"); DB=$1; "$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || { bad "build $1"; finish; }
  r=$(chain zella_message_caller_match zella_callback_customer zella_admin_access_safety); [ -z "$r" ] || { bad "base: $r"; finish; }
  q "insert into vault.secrets (name, secret) values ('zella_contact_hash_key', 'test-secret-contact-key')" > /dev/null
  [ -z "$(err "$(s zella_contact_key)")" ] || { bad "contact key"; finish; }; }
PRE="zella_platform_approvers zella_invite_email_gate zella_payment_stop"

# production's order: #727 (it makes the list), then live switches and the rest, then this file
fresh "$DB"
[ -z "$(err "$SL")" ] || { bad "#727"; finish; }
if [ -n "$(err "$LS")" ]; then   # main's live switches before #731's rebuild: live switches first, then #727 (same functions)
  [ -z "$(rb "$SLR")" ] && [ -z "$(err "$LS")" ] && [ -z "$(err "$SL")" ] || { bad "live switches and #727"; finish; }
fi
r=$(chain $PRE); [ -z "$r" ] || { bad "prerequisites: $r"; finish; }
[ "$(q "$ROW727")" = "false:written by the server, or a record of another write" ] && [ "$(q "$LIST" | cut -d: -f1)" = 1 ] \
  && ok "base: #727's list with its one row (zella_sms_stop_line_days, not guarded)" || { bad "base list: $(q "$LIST")"; finish; }
B=$(fp); BL=$(q "$LIST")
[ -z "$(err "$F")" ] && [ "$(q "$ROW727")" = "false:written by the server, or a record of another write" ] && [ "$(q "$LIST" | cut -d: -f1)" -gt 100 ] \
  && [ "$(q "select count(*) from pg_trigger where tgname = 'zella_payment_stop_guard' and not tgisinternal")" -gt 50 ] \
  && ok "applies over #727's list: #727's row kept exactly, $(q "$LIST" | cut -d: -f1) rows, the guard on $(q "select count(*) from pg_trigger where tgname = 'zella_payment_stop_guard' and not tgisinternal") tables" || bad "apply: $(err "$F") $(q "$LIST")"
A=$(fp); AL=$(q "$LIST")
[ -z "$(err "$F")" ] && [ "$(fp)" = "$A" ] && [ "$(q "$LIST")" = "$AL" ] && ok "applies twice, same state" || bad "second apply: $(err "$F")"
[ -z "$(rb "$RB")" ] && [ "$(q "$HAS")" = t ] && [ "$(q "$LIST")" = "$BL" ] && [ "$(fp)" = "$B" ] \
  && ok "its rollback removes only its own rows: #727's list and row stay, the structure is exactly as before it" || bad "rollback: $(rb "$RB") has=$(q "$HAS") list=$(q "$LIST")"
[ -z "$(rb "$RB")" ] && [ "$(fp)" = "$B" ] && [ "$(q "$LIST")" = "$BL" ] && ok "its rollback runs twice" || bad "second rollback: $(rb "$RB")"
[ -z "$(err "$F")" ] && [ "$(fp)" = "$A" ] && [ "$(q "$LIST")" = "$AL" ] && ok "applies again after its rollback, same state" || bad "re-apply: $(err "$F")"
[ -z "$(rb "$RB")" ] || bad "rollback before #727's"
e=$(rb "$SLR"); [ -z "$e" ] && [ "$(q "$HAS")" = f ] && ok "then #727's own rollback runs, and the list it made goes with it" || bad "#727's rollback after this file's apply and rollback: [$e] has=$(q "$HAS")"
[ -z "$(err "$SL")" ] || bad "#727 again"
# a row for one of this file's tables with other values: refused, nothing changed
q "insert into public.payment_stop_tables (table_name, guarded, why) values ('customers', false, 'paying and billing')" > /dev/null
X=$(fp); XL=$(q "$LIST")
[ "$(err "$F")" = VERSION_MISMATCH ] && [ "$(fp)" = "$X" ] && [ "$(q "$LIST")" = "$XL" ] && ok "a listed row with other values than this file's stops it (VERSION_MISMATCH), nothing changed" || bad "different row: $(err "$F")"
q "delete from public.payment_stop_tables where table_name = 'customers'" > /dev/null

# the other order: this file makes the list, then #727 adds its row; rolled back newest first
O=${DB}_o; fresh "$O"
[ -n "$(err "$LS")" ] && { bad "live switches on production's"; finish; }
r=$(chain $PRE); [ -z "$r" ] || { bad "prerequisites (other order): $r"; finish; }
B0=$(fp)
[ -z "$(err "$F")" ] && [ -z "$(err "$SL")" ] && [ "$(q "$ROW727")" = "false:written by the server, or a record of another write" ] \
  && ok "other order: this file makes the list, then #727 adds its row" || bad "other order apply: $(err "$F") $(err "$SL")"
[ -z "$(rb "$SLR")" ] && [ -z "$(rb "$RB")" ] && [ "$(q "$HAS")" = f ] && [ "$(fp)" = "$B0" ] \
  && ok "newest first (#727's rollback, then this file's): the list goes once empty, the structure exactly as before both" || bad "other order undo: has=$(q "$HAS")"
finish
