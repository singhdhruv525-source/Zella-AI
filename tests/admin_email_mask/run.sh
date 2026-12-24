#!/usr/bin/env bash
# sql/zella_admin_email_mask.sql on an ISOLATED copy of production (tests/lib/build_live.sh). The copy already has
# zella_call_answered, zella_call_answered_readers and zella_admin_no_caller_numbers (applied 20 Dec 2026, in sql/MANIFEST),
# so it starts from production's two message reads. Never point this at production.
#   BEFORE=1 tests/admin_email_mask/run.sh   the behavior checks without the file (they fail)
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${DB:-zemailmask_$$}
. "$REPO/tests/lib/own_state.sh" zella_admin_email_mask   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
zella_refuse_template "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
export PGOPTIONS='-c client_min_messages=notice'
P="psql -h $ZPG_HOST -p $ZPG_PORT -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB"
M="$REPO/sql/zella_admin_email_mask.sql"; RM="$REPO/sql/rollback/zella_admin_email_mask_rollback.sql"
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} || { echo "FAIL build"; exit 1; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
md() { $P -c "select md5(pg_get_functiondef('$1'::regprocedure))"; }
MS='public.zella_admin_messages(text,timestamp with time zone,timestamp with time zone,uuid,text,text,text,text,integer,integer)'
DS='public.zella_admin_message_detail(text,uuid,boolean)'
if ! zown_now; then
[ "$(md "$MS") $(md "$DS")" = "7c56b4760c327f354b240c6b6057dc6d 6ec257ac84400ea3af7626c1f5d66ced" ] && ok "the copy has production's two message reads" || bad "the reads are $(md "$MS") $(md "$DS")"
fi
check() { $P -f "$HERE/test.sql" 2>&1 | grep -oE '(PASS|FAIL) .*' ; }
if ! zown_now; then
if [ -n "${BEFORE:-}" ]; then
  out=$(check); echo "$out"; grep -q FAIL <<< "$out" && echo "before the file the check fails, as it should" && exit 0; echo "FAIL the check passes without the file"; exit 1
fi
out=$(check); grep -q "^FAIL" <<< "$out" && ok "before the file the check fails" || bad "the check passes before the file"
for i in 1 2; do out=$($P -f "$M" 2>&1) || bad "apply $i: $(echo "$out" | grep -m1 ERROR)"; done
fi
# production now: the list read also writes who looked, sql/zella_admin_reads_audited.sql's edit of this file's version
AFTER=635312e6c2838ac061b2db52b80e503a; if zown_now; then AFTER=3773002b9b48fc2ad82f884c474b263b; fi
[ "$(md "$MS") $(md "$DS")" = "$AFTER f137128d2c4311eb4955df23c86edbf0" ] && ok "$(zown_now || echo "applies twice; ")both reads are this file's$(zown_now && echo ", the list as zella_admin_reads_audited changed it")" || bad "after apply: $(md "$MS") $(md "$DS")"
[ "$($P -c "select count(*) from public.zella_function_archive where migration = 'zella_admin_email_mask'")" = 2 ] && ok "both replaced reads are archived" || bad "archive"
[ "$($P -c "select has_function_privilege('authenticated', '$DS', 'execute') and not has_function_privilege('anon', '$DS', 'execute')")" = t ] && ok "grants unchanged" || bad "grants"
out=$(check); echo "$out"; grep -q "^FAIL" <<< "$out" && bad "the check after the file"
if ! zown_now; then
for i in 1 2; do out=$($P -f "$RM" 2>&1) || bad "rollback $i: $(echo "$out" | grep -m1 ERROR)"; done
[ "$(md "$MS") $(md "$DS")" = "7c56b4760c327f354b240c6b6057dc6d 6ec257ac84400ea3af7626c1f5d66ced" ] && ok "the rollback runs twice and restores both reads exactly" || bad "after rollback: $(md "$MS") $(md "$DS")"
[ "$($P -c "select count(*) from public.zella_function_archive where migration = 'zella_admin_email_mask'")" = 0 ] && ok "the rollback clears its archive" || bad "rollback archive"
out=$($P -f "$M" 2>&1) || bad "re-apply: $(echo "$out" | grep -m1 ERROR)"
[ "$(md "$DS")" = f137128d2c4311eb4955df23c86edbf0 ] && ok "applies again after the rollback" || bad "re-apply result"
$P -c "do \$x\$ begin execute replace(pg_get_functiondef('$DS'::regprocedure), 'INVALID_CHANNEL', 'INVALID_CHANNEL_'); end \$x\$" > /dev/null 2>&1 \
  || $P -c "do \$x\$ begin execute replace(pg_get_functiondef('$DS'::regprocedure), 'NOT_FOUND', 'NOT_FOUND_'); end \$x\$" > /dev/null
out=$($P -f "$RM" 2>&1); grep -q ROLLBACK_DRIFT <<< "$out" && ok "the rollback refuses a changed read (ROLLBACK_DRIFT)" || bad "rollback drift: $(echo "$out" | grep -m1 ERROR)"
out=$($P -f "$M" 2>&1); grep -q VERSION_MISMATCH <<< "$out" && ok "the file refuses a changed read (VERSION_MISMATCH)" || bad "apply drift: $(echo "$out" | grep -m1 ERROR)"
fi
[ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
