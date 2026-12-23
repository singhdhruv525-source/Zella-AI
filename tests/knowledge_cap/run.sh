#!/usr/bin/env bash
# sql/zella_knowledge_cap.sql (D-276 §5.6; C-1 to C-3) on an ISOLATED copy of production's structure (never
# production; QA-1). Applies sql/zella_admin_plans_page.sql and sql/zella_pricing_v11.sql first (built, not applied),
# so the Core, Nova, Apex and Custom tiers and their knowledge_words exist. Test data only; nothing is sent.
# Run-unique names, claimed for the whole run (tests/lib/name_claim.sh); ZPG_TEMPLATE=<existing template> skips the
# template build. Never a shared template such as zlive.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
ZSFX="$$_$RANDOM"; DB=${DB:-zkcap_$ZSFX}
. "$REPO/tests/lib/own_state.sh" zella_knowledge_cap   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zkcap_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
zclaim_build ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; ZCLAIM_STATUS=1; exit 1; }
# production has files applied that the records still list as pending: the suite runs on what production really is
"$REPO/tests/lib/applied_unrecorded.sh" "$DB" > /dev/null || { echo "FAIL build: production's applied, unrecorded files"; ZCLAIM_STATUS=1; exit 1; }
# The price list files are applied only where the copy doesn't have them yet (the production-equal copy already has them, so applying them again is refused).
have() { [ "$("${P[@]}" -d "$DB" -c "$1")" = "t" ]; }
setup=()
have "select to_regprocedure('public.zella_admin_plans_page(jsonb)') is not null" || setup+=(sql/zella_admin_plans_page.sql)
have "select to_regclass('public.pricing_plans') is not null" || setup+=(sql/zella_pricing_v11.sql)
for f in "${setup[@]}" tests/tenant_isolation/suite/fixture.sql tests/knowledge_cap/fixtures.sql; do
  "${P[@]}" -d "$DB" -f "$REPO/$f" > /dev/null 2>&1 || { echo "FAIL setup $f"; ZCLAIM_STATUS=1; exit 1; }
done
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d "$DB" -c "$1" 2>&1; }
as() { local c
  case "$1" in
    service) c="set local request.jwt.claims = '{\"role\":\"service_role\"}'; set local role service_role;";;
    anon) c="set local request.jwt.claims = '{\"role\":\"anon\"}'; set local role anon;";;
    *) c="set local request.jwt.claims = '{\"role\":\"authenticated\",\"sub\":\"$1\",\"aal\":\"aal2\"}'; set local role authenticated;";;
  esac
  "${P[@]}" -d "$DB" -c "begin; $c $2; commit;" 2>&1; }
A=7e000000-0000-4000-8000-00000000000a; B=7e000000-0000-4000-8000-00000000000b; C=7e000000-0000-4000-8000-00000000000c
u() { echo "7e000000-0000-4000-8000-0000000000$1"; }     # u a1 = A's owner, a3 = A's manager, a4 = staff, a5 = viewer
ZOWNER=7e000000-0000-4000-8000-0000000000f1; SUPPORT=7e000000-0000-4000-8000-0000000000f2
words() { q "select public.zella_knowledge_words('$1')"; }
# an item whose title is one word and whose answer has n-1 words (n words in all)
item() { echo "insert into public.knowledge_items (business_id, kind, title, answer, status) values ('$1', 'faq', '$2', btrim(repeat('w ', $3 - 1)), '$4')"; }
fp() { q "select concat_ws('|', (select string_agg(p.oid::regprocedure::text, ',' order by p.oid::regprocedure::text) from pg_proc p where p.proname in ('zella_word_count', 'zella_knowledge_words', 'zella_knowledge_limit', 'zella_knowledge_usage', 'zella_knowledge_cap', 'zella_admin_set_knowledge_words')),
  (select tgname from pg_trigger where tgname = 'zella_knowledge_zcap_trg'), (select attname from pg_attribute where attrelid = 'public.businesses'::regclass and attname = 'knowledge_words_limit' and not attisdropped))"; }
FP="zella_admin_set_knowledge_words(uuid,integer,text),zella_knowledge_cap(),zella_knowledge_limit(uuid),zella_knowledge_usage(uuid),zella_knowledge_words(uuid),zella_word_count(text)|zella_knowledge_zcap_trg|knowledge_words_limit"

if ! zown_now; then
[ "$(fp)" = "" ] && ok "before: no cap" || bad "before $(fp)"
fi
# the server key seeds the published answers (an answer's own limit is 4,000 characters, so several items)
q "$(item $A Seed 4990 ready); $(item $A Draft 1000 draft); $(item $A Gone 1000 archived); $(item $A Broken 1000 failed); $(item $B Bseed 3000 ready);
   insert into public.knowledge_items (business_id, kind, title, question, answer, status) values ('$C', 'faq', 'Two words', 'three more words', 'and four more here', 'ready')" > /dev/null
if ! zown_now; then
v=$(as "$(u a3)" "$(item $A Big 20 processing)"); [ -z "$v" ] && ok "before: at 4,990 words on a Core plan, a 20 word answer is approved (the gap: nothing counts words)" || bad "before insert $v"
fi
q "delete from public.knowledge_items where title = 'Big'" > /dev/null

for f in zella_knowledge_cap rollback/zella_knowledge_cap_rollback; do
  v=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -d "$DB" -f "$REPO/sql/$f.sql" 2>&1); [[ "$v" == *ISOLATION_REQUIRED* ]] || bad "isolation $f: $v"
done; ok "the file and its rollback refuse outside read committed"
if ! zown_now; then
"${P[@]}" -d "$DB" -f "$REPO/sql/zella_knowledge_cap.sql" > /dev/null 2>&1 && ok "applies" || { bad "applies: $("${P[@]}" -d "$DB" -f "$REPO/sql/zella_knowledge_cap.sql" 2>&1 | grep -m2 ERROR)"; ZCLAIM_STATUS=1; exit 1; }
"${P[@]}" -d "$DB" -f "$REPO/sql/zella_knowledge_cap.sql" > /dev/null 2>&1 && ok "applies again" || bad "second apply"
fi
[ "$(fp)" = "$FP" ] && ok "six functions, the trigger and the Custom contract column" || bad "fp $(fp)"

# the word rule
v=$(q "select concat_ws(',', public.zella_word_count(null), public.zella_word_count(''), public.zella_word_count('   '), public.zella_word_count(E'  Free  parking\n behind\tthe building. '))")
[ "$v" = "0,0,0,5" ] && ok "word rule: runs of non-space characters after trimming (null and blank are 0)" || bad "words $v"

# counting (C-2, C-3): title, question and answer of processing and ready items only
[ "$(words $A)" = 4990 ] && ok "counting: drafts, archived and failed items don't count (4,990)" || bad "count A $(words $A)"
[ "$(words $C)" = 9 ] && ok "counting: title, question and answer all count (C-2: 2 + 3 + 4)" || bad "count C $(words $C)"
v=$(as "$(u a1)" "select concat_ws('|', j ->> 'used', j ->> 'limit', j ->> 'plan', j ->> 'over') from (select public.zella_knowledge_usage('$A') j) s")
[ "$v" = "4990|5000|core|false" ] && ok "usage: A's owner reads 4,990 of 5,000 (core), the same number the check uses" || bad "usage $v"
for who in a3 a2; do v=$(as "$(u $who)" "select public.zella_knowledge_usage('$A') ->> 'used'"); [ "$v" = 4990 ] || bad "usage $who $v"; done; ok "usage: A's admin and manager read it too"
for who in a4 a5 b1; do v=$(as "$(u $who)" "select public.zella_knowledge_usage('$A')"); [[ "$v" == *NOT_ALLOWED* ]] || bad "usage by $who: $v"; done
ok "usage: A's staff and viewer, and B's owner, are refused A's usage"
v=$(as anon "select public.zella_knowledge_usage('$A')"); [[ "$v" == *"permission denied"* ]] && ok "usage: anonymous refused" || bad "anon $v"
for f in "zella_knowledge_words('$A')" "zella_knowledge_limit('$A')"; do v=$(as "$(u a1)" "select public.$f"); [[ "$v" == *"permission denied"* ]] || bad "member $f: $v"; done; ok "the counting and limit functions are server only"

# refusal at approval
n=$(q "select count(*) from public.knowledge_items")
v=$(as "$(u a3)" "$(item $A Twenty 20 processing)"); [[ "$v" == *KNOWLEDGE_LIMIT* && "$v" == *5010* ]] && [ "$(q "select count(*) from public.knowledge_items")" = "$n" ] && ok "refusal: 4,990 + a 20 word answer -> KNOWLEDGE_LIMIT (5,010 of 5,000), nothing saved" || bad "refuse 20 $v"
v=$(as "$(u a3)" "$(item $A Ten 10 processing)"); [ -z "$v" ] && [ "$(words $A)" = 5000 ] && ok "refusal: a 10 word answer is allowed, exactly at the limit (5,000)" || bad "allow 10 $v $(words $A)"
v=$(as "$(u a3)" "$(item $A Later 50 draft)"); [ -z "$v" ] && ok "a draft is saved whatever the count (drafts don't count)" || bad "draft $v"
v=$(as "$(u a3)" "update public.knowledge_items set status = 'processing' where title = 'Later'"); [[ "$v" == *KNOWLEDGE_LIMIT* ]] && [ "$(q "select status from public.knowledge_items where title = 'Later'")" = draft ] && ok "approving that draft is refused; it stays a draft" || bad "approve draft $v"
v=$(as "$(u a4)" "update public.knowledge_items set status = 'processing' where title = 'Draft'"); [[ "$v" == *NOT_ALLOWED* ]] && ok "staff can't approve (only an owner, admin or manager)" || bad "staff approve $v"
v=$(as "$(u a4)" "$(item $A Staff 2 processing)"); [[ "$v" == *NOT_ALLOWED* ]] && ok "staff can't add an approved answer" || bad "staff insert $v"
v=$(as "$(u a4)" "$(item $A StaffDraft 30 draft)"); v2=$(as "$(u a4)" "update public.knowledge_items set answer = 'a better suggested answer' where title = 'StaffDraft'")
[ -z "$v$v2" ] && [ "$(q "select status from public.knowledge_items where title = 'StaffDraft'")" = draft ] && ok "staff can still save and edit a draft for an approver (owner, 9 Dec 2026)" || bad "staff draft $v $v2"
v=$(as "$(u a5)" "$(item $A Viewer 2 processing)"); [[ "$v" == *"row-level security"* || "$v" == *NOT_ALLOWED* ]] && ok "a viewer can't add one" || bad "viewer $v"
v=$(as "$(u a3)" "update public.knowledge_items set answer = btrim(repeat('w ', 999)) where title = 'Seed'"); [ -z "$v" ] && [ "$(words $A)" = 1010 ] && ok "an edit that shortens an answer is allowed (1,010)" || bad "shorten $v $(words $A)"
q "update public.knowledge_items set status = 'ready' where business_id = '$A' and status = 'processing'" > /dev/null

# over the limit after a downgrade (Nova 20,000 -> Core 5,000): nothing hidden, new words refused, fixes allowed
q "$(item $B More 4000 ready)" > /dev/null
q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, idempotency_key, values_hash)
   values ('$B', 2, 'core', 'monthly', 1000, 100, 100, 100, 2, 1, 1, '{en}', 'kcap-b-down-2', 'h')" > /dev/null
v=$(as "$(u b1)" "select concat_ws('|', j ->> 'used', j ->> 'limit', j ->> 'over') from (select public.zella_knowledge_usage('$B') j) s"); [ "$v" = "7000|5000|true" ] && ok "downgraded: B reads 7,000 of 5,000, over" || bad "B over $v"
v=$(q "select public.zella_brain_search('$B', 'Bseed', 3) ->> 'confidence'"); [ "$v" != none ] && ok "downgraded: every published answer is still found" || bad "search $v"
v=$(as "$(u b3)" "$(item $B New 2 processing)"); [[ "$v" == *KNOWLEDGE_LIMIT* ]] && ok "downgraded: a new two-word answer is refused" || bad "B new $v"
v=$(as "$(u b3)" "update public.knowledge_items set answer = 'shorter' where title = 'More'"); [ -z "$v" ] && ok "downgraded: shortening an answer is allowed" || bad "B shorten $v"
v=$(as "$(u b3)" "update public.knowledge_items set status = 'archived' where title = 'Bseed'"); [ -z "$v" ] && ok "downgraded: archiving is allowed" || bad "B archive $v"
v=$(as service "update public.knowledge_items set status = 'ready' where title = 'More'"); [ -z "$v" ] && [ "$(q "select status from public.knowledge_items where title = 'More'")" = ready ] && ok "the processing job (server key) marks an approved item ready whatever the count" || bad "service ready $v"

# isolation
[ "$(words $A)" = 1010 ] && ok "isolation: B's words never count for A" || bad "A changed $(words $A)"

# Custom (C-1)
q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, idempotency_key, values_hash)
   values ('$C', 1, 'custom', 'monthly', 1000, 100, 100, 100, 2, 1, 1, '{en}', 'kcap-c-custom-1', 'h')" > /dev/null
v=$(q "select concat_ws('|', j ->> 'limit', j ->> 'source') from (select public.zella_knowledge_limit('$C') j) s"); [ "$v" = "50000|custom_default" ] && ok "Custom without a contract value: 50,000 (C-1)" || bad "custom $v"
as "$(u c3)" "$(item $C One 2 processing)" > /dev/null; as "$(u c3)" "$(item $C Two 2 processing)" > /dev/null
v=$(q "select count(*) || '|' || max(occurrences) from public.platform_alerts where kind = 'knowledge_limit_contract_missing' and business_id = '$C'"); [ "$v" = "1|2" ] && ok "and one admin alert to enter it (repeats counted on the same alert)" || bad "alert $v"
v=$(as "$SUPPORT" "select public.zella_admin_set_knowledge_words('$C', 12, 'Contract signed 9 Dec')"); [[ "$v" == *NOT_ALLOWED* ]] && ok "only a Zella Voice owner sets the contract value" || bad "support set $v"
v=$(as "$ZOWNER" "select public.zella_admin_set_knowledge_words('$A', 12, 'Contract signed 9 Dec')"); [[ "$v" == *NOT_CUSTOM* ]] && ok "not for a standard plan (NOT_CUSTOM)" || bad "not custom $v"
v=$(as "$ZOWNER" "select public.zella_admin_set_knowledge_words('$C', 12, 'x')"); [[ "$v" == *REASON_REQUIRED* ]] && ok "a reason is required" || bad "reason $v"
v=$(as "$ZOWNER" "select public.zella_admin_set_knowledge_words('$C', 12, 'Contract signed 9 Dec') ->> 'limit'"); [ "$v" = 12 ] && ok "a Zella Voice owner sets C's contract value (12)" || bad "set $v"
v=$(q "select count(*) from public.audit_logs where business_id = '$C' and action = 'knowledge.words_limit_set' and new_data ->> 'limit' = '12' and new_data::text not like '%Contract signed%'"); [ "$v" = 1 ] && ok "one audit row, without the reason's words (members read audit rows)" || bad "audit $v"
v=$(q "select status from public.platform_alerts where kind = 'knowledge_limit_contract_missing' and business_id = '$C'"); [ "$v" = resolved ] && ok "the alert is resolved once the value is set" || bad "alert resolved $v"
v=$(as "$(u c3)" "$(item $C Three 2 processing)"); [[ "$v" == *KNOWLEDGE_LIMIT* ]] && ok "the owner-set value is used (12: C is at 13, a new answer is refused)" || bad "custom limit $v"

# plan source: an upgrade raises the limit
q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, idempotency_key, values_hash)
   values ('$A', 2, 'nova', 'monthly', 1000, 100, 100, 100, 2, 1, 1, '{en}', 'kcap-a-up-2', 'h')" > /dev/null
v=$(q "select public.zella_knowledge_limit('$A') ->> 'limit'"); [ "$v" = 20000 ] && ok "the limit follows the plan in force (upgrade to Nova: 20,000)" || bad "upgrade $v"
q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, idempotency_key, values_hash)
   values ('$A', 3, 'core', 'monthly', 1000, 100, 100, 100, 2, 1, 1, '{en}', 'kcap-a-down-3', 'h')" > /dev/null

# two approvals at once that together pass the limit: exactly one succeeds (A: 1,010 used, 5,000 limit, 2,000 words each)
T1=$(mktemp); T2=$(mktemp)
AS3="set local request.jwt.claims = '{\"role\":\"authenticated\",\"sub\":\"$(u a3)\",\"aal\":\"aal2\"}'; set local role authenticated;"
"${P[@]}" -d "$DB" -c "begin; $AS3 $(item $A RaceOne 2000 processing); select pg_sleep(2); commit;" > "$T1" 2>&1 & RACE1=$!
sleep 0.7
"${P[@]}" -d "$DB" -c "begin; $AS3 $(item $A RaceTwo 2000 processing); commit;" > "$T2" 2>&1; wait "$RACE1"
v=$(q "select string_agg(title, ',' order by title) from public.knowledge_items where title like 'Race%'"); [ "$v" = RaceOne ] && grep -q KNOWLEDGE_LIMIT "$T2" && ok "two approvals at once that together pass the limit: exactly one succeeds" || bad "race $v $(cat "$T2")"
rm -f "$T1" "$T2"

# rollback
if ! zown_now; then
v=$("${P[@]}" -d "$DB" -f "$REPO/sql/rollback/zella_knowledge_cap_rollback.sql" 2>&1); [[ "$v" == *CONTRACT_VALUES_EXIST* ]] && ok "rollback refuses while a contract value is set (never deletes it)" || bad "rollback with value $v"
q "update public.businesses set knowledge_words_limit = null" > /dev/null
n=$(q "select count(*) from public.knowledge_items")
v=$("${P[@]}" -d "$DB" -f "$REPO/sql/rollback/zella_knowledge_cap_rollback.sql" 2>&1 && "${P[@]}" -d "$DB" -f "$REPO/sql/rollback/zella_knowledge_cap_rollback.sql" 2>&1) && ok "rollback runs twice" || bad "rollback $v"
[ "$(fp)" = "" ] && [ "$(q "select count(*) from public.knowledge_items")" = "$n" ] && ok "rollback removes exactly the cap; every item is kept" || bad "after rollback $(fp)"
"${P[@]}" -d "$DB" -f "$REPO/sql/zella_knowledge_cap.sql" > /dev/null 2>&1 && ok "applies again" || bad "reapply"
q "create or replace function public.zella_word_count(p_text text) returns integer language sql immutable as \$\$ select 1 \$\$" > /dev/null
v=$("${P[@]}" -d "$DB" -f "$REPO/sql/zella_knowledge_cap.sql" 2>&1); [[ "$v" == *VERSION_MISMATCH* ]] && ok "a changed function stops the file" || bad "drift $v"
v=$("${P[@]}" -d "$DB" -f "$REPO/sql/rollback/zella_knowledge_cap_rollback.sql" 2>&1); [[ "$v" == *VERSION_MISMATCH* ]] && ok "and the rollback" || bad "drift rb $v"
fi
echo; [ $fails = 0 ] && echo "ALL PASSED" || echo "$fails FAILED"
[ $fails = 0 ]; ZCLAIM_STATUS=$?
exit "$ZCLAIM_STATUS"
