#!/usr/bin/env bash
# sql/zella_provider_deletions_assistant.sql and sql/zella_provider_deletions_assistant_validate.sql (D-276 §4.3) on
# an ISOLATED copy of production's structure (never production; QA-1). Test rows only; nothing is sent to any provider.
# Needs a template built by tests/lib/build_live.sh (TEMPLATE, default $ZPG_TEMPLATE or zlive). Makes its own database
# (run-unique name) and drops it at the end.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zpda_$$_$RANDOM}; TEMPLATE=${TEMPLATE:-${ZPG_TEMPLATE:-zlive}}
. "$REPO/tests/lib/isolated_guard.sh"
zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" && zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$TEMPLATE" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
trap '"${P[@]}" -d postgres -c "drop database if exists \"$DB\"" > /dev/null 2>&1' EXIT
"${P[@]}" -d postgres -c "create database \"$DB\" template \"$TEMPLATE\"" > /dev/null || { echo "FAIL could not create $DB from $TEMPLATE"; exit 1; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d "$DB" -c "$1" 2>&1; }
run() { "${P[@]}" -d "$DB" -f "$REPO/sql/$1.sql" 2>&1; }
defs() { q "select string_agg(conname || '=' || pg_get_constraintdef(oid) || '/' || convalidated, ' ; ' order by conname) from pg_constraint
            where conrelid = 'public.provider_deletions'::regclass and conname in ('provider_deletions_object_kind_check', 'provider_deletions_reason_check')"; }
add() { q "insert into public.provider_deletions (provider, object_kind, external_id, reason) values ('vapi', '$1', '$2', '$3')"; }
ORIG="provider_deletions_object_kind_check=CHECK ((object_kind = 'call'::text))/true ; provider_deletions_reason_check=CHECK ((reason = ANY (ARRAY['retention'::text, 'customer_erasure'::text, 'business_deletion'::text])))/true"
WIDE_OK="CHECK ((object_kind = ANY (ARRAY['call'::text, 'assistant'::text])))"
WIDE_R="CHECK ((reason = ANY (ARRAY['retention'::text, 'customer_erasure'::text, 'business_deletion'::text, 'orphan'::text])))"
NV="provider_deletions_object_kind_check=$WIDE_OK NOT VALID/false ; provider_deletions_reason_check=$WIDE_R NOT VALID/false"
VAL="provider_deletions_object_kind_check=$WIDE_OK/true ; provider_deletions_reason_check=$WIDE_R/true"

[ "$(defs)" = "$ORIG" ] && ok "before: production's two checks (calls only; retention, customer erasure, business deletion)" || bad "before $(defs)"
v=$(add assistant asst-before business_deletion); [[ "$v" == *provider_deletions_object_kind_check* ]] && ok "before: an assistant can't be queued for deletion" || bad "before assistant $v"
add call call-1 retention > /dev/null

run zella_provider_deletions_assistant > /dev/null && ok "applies" || { bad "applies: $(run zella_provider_deletions_assistant | grep -m2 ERROR)"; exit 1; }
run zella_provider_deletions_assistant > /dev/null && ok "applies again (nothing to do)" || bad "second apply"
[ "$(defs)" = "$NV" ] && ok "both checks widened, NOT VALID (no scan under the strong lock)" || bad "after apply $(defs)"
[ -z "$(add assistant asst-1 business_deletion)" ] && [ -z "$(add assistant asst-2 orphan)" ] && ok "an assistant is queued for closing (business_deletion) and as an orphan" || bad "wide insert"
v=$(add number num-1 retention); [[ "$v" == *object_kind_check* ]] && ok "any other kind is still refused" || bad "other kind $v"
v=$(add call call-2 whim); [[ "$v" == *reason_check* ]] && ok "any other reason is still refused" || bad "other reason $v"
v=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -d "$DB" -f "$REPO/sql/zella_provider_deletions_assistant_validate.sql" 2>&1); [[ "$v" == *ISOLATION_REQUIRED* ]] && ok "validate refuses outside read committed" || bad "isolation $v"
run zella_provider_deletions_assistant_validate > /dev/null && run zella_provider_deletions_assistant_validate > /dev/null && ok "validate runs twice" || bad "validate"
[ "$(defs)" = "$VAL" ] && ok "both checks validated" || bad "validated $(defs)"

# rollbacks, newest first
v=$(run rollback/zella_provider_deletions_assistant_rollback); [[ "$v" == *ROLLBACK_BLOCKED* ]] && ok "main rollback refuses while the validate step is still in place" || bad "order $v"
run rollback/zella_provider_deletions_assistant_validate_rollback > /dev/null && run rollback/zella_provider_deletions_assistant_validate_rollback > /dev/null && ok "validate rollback runs twice" || bad "validate rollback"
[ "$(defs)" = "$NV" ] && ok "validate rollback: back to NOT VALID, same definitions" || bad "after validate rollback $(defs)"
v=$(run rollback/zella_provider_deletions_assistant_rollback); [[ "$v" == *ROWS_EXIST* ]] && ok "main rollback refuses while an assistant or orphan row is queued" || bad "rows $v"
[ "$(defs)" = "$NV" ] && ok "and changed nothing" || bad "refused changed $(defs)"
q "delete from public.provider_deletions where object_kind = 'assistant'" > /dev/null
run rollback/zella_provider_deletions_assistant_rollback > /dev/null && run rollback/zella_provider_deletions_assistant_rollback > /dev/null && ok "main rollback runs twice" || bad "main rollback $(run rollback/zella_provider_deletions_assistant_rollback | grep -m1 ERROR)"
[ "$(defs)" = "$ORIG" ] && ok "production's exact checks are back, validated" || bad "after rollback $(defs)"
[ "$(q "select count(*) from public.provider_deletions")" = 1 ] && ok "the call row is kept" || bad "rows"
run zella_provider_deletions_assistant > /dev/null && run zella_provider_deletions_assistant_validate > /dev/null && [ "$(defs)" = "$VAL" ] && ok "applies again after the rollback" || bad "reapply"
q "alter table public.provider_deletions drop constraint provider_deletions_reason_check, add constraint provider_deletions_reason_check check (reason in ('retention'))" > /dev/null
v=$(run rollback/zella_provider_deletions_assistant_rollback); [[ "$v" == *ROLLBACK_DRIFT* ]] && ok "a changed check stops the rollback (ROLLBACK_DRIFT)" || bad "drift rollback $v"
v=$(run zella_provider_deletions_assistant); [[ "$v" == *VERSION_MISMATCH* ]] && ok "and stops the file (VERSION_MISMATCH)" || bad "drift apply $v"
echo; [ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
