#!/usr/bin/env bash
# sql/zella_partner_equal_owner_pending.sql on an ISOLATED copy of production's schema (tests/lib/build_live.sh), never
# production (QA-1). Made up people and businesses only (SEC-4); nothing is sent (NN-3). Owner decision D-80: the
# partner has exactly the owner's platform rights in the functions of files not applied to production yet.
# Checks: with none of those files applied it skips every function with a notice and changes nothing; once they are,
# the partner is still refused (the gap, QA-3); it applies, runs twice, rolls back exactly, runs twice, applies again;
# refuses a version it wasn't written for; and for every changed action the partner can now do it while an admin who
# isn't an owner still can't, another business is unaffected, and nobody approves their own offer.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zpeo_pending_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "${ZPG_HOST:-/var/lib/postgresql/zella-sec}" "${ZPG_PORT:-55433}" "$DB" || exit 1   # its own database: never another server's, never the shared template
if [ "$DB" = "${ZPG_TEMPLATE:-zlive}" ]; then echo "pending.sh: DB must differ from ZPG_TEMPLATE" >&2; exit 1; fi
# #729: the base is production just before #678 (--until), the state this suite was written for, now that sql/MANIFEST lists #678, #725 and #727 as applied (7 Dec 2026)
"$REPO/tests/lib/build_live.sh" "$DB" --until zella_message_caller_match || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
cleanup() { [ -n "${KEEP_DB:-}" ] || psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists \"$DB\"" > /dev/null 2>&1; }
trap cleanup EXIT
F="$REPO/sql/zella_partner_equal_owner_pending.sql"; RB="$REPO/sql/rollback/zella_partner_equal_owner_pending_rollback.sql"
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1"; }
srv() { "${P[@]}" -c "set client_min_messages = warning" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | head -1; }
as() { "${P[@]}" -c "set client_min_messages = warning" -c "begin; select '' from (select set_config('request.jwt.claims', json_build_object('sub', '${U}$1', 'role', 'authenticated', 'aal', 'aal2')::text, true)) x(s); $2; commit;" 2>&1 \
  | grep -v '^$' | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | head -1; }
apply() { "${P[@]}" -f "$REPO/sql/$1.sql" > /dev/null 2>&1 || { bad "needs $1: $("${P[@]}" -f "$REPO/sql/$1.sql" 2>&1 | grep -m1 ERROR)"; exit 1; }; }
for f in zella_admin_access_safety zella_live_switches zella_platform_approvers zella_partner_equal_owner; do apply $f; done

SIGS="'public.zella_ai_model_choice_add(uuid,text,text,text)','public.zella_ai_model_decide(uuid,uuid,boolean,text)','public.zella_ai_model_cancel(uuid,uuid)',
  'public.zella_ai_model_overview(uuid)','public.zella_can_approve(uuid)','public.zella_admin_approver_status()','public.zella_admin_approver_grant(uuid,boolean,text)',
  'public.zella_plan_discount_limit_trg()','public.zella_offer_transition(uuid,text,text)','public.zella_admin_business_notes(uuid,integer)',
  'public.zella_admin_business_note_remove(uuid,text)','public.zella_setup_save_authorize(uuid)','public.zella_business_email_actor_can(uuid,uuid)',
  'public.zella_business_email_platform_admin(uuid,uuid)','public.zella_billing_actor_role(uuid,uuid)'"
fp() { q "select md5(string_agg(coalesce(md5(pg_get_functiondef(to_regprocedure(s))), 'missing'), ',' order by s)) from unnest(array[$SIGS]) s"; }

# ---- none of the files applied: everything skipped, nothing changed
BEFORE=$(fp)
n=$("${P[@]}" -f "$F" 2>&1 | grep -c 'skipped public\.')
[ "$n" = "15" ] && [ "$(fp)" = "$BEFORE" ] && ok "with none of the files applied it skips all 15 functions with a notice and changes nothing" || bad "skip: $n"
[ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_partner_equal_owner_pending'")" = "0" ] && ok "and archives nothing" || bad "archived on skip"

# ---- apply the files it changes
for f in zella_ai_model_gate zella_admin_plans_page zella_pricing_v11 zella_offers_owner_only zella_offer_payment_confirm zella_plan_discount_rule \
         zella_plan_catalog_lock zella_plans_offers_reads zella_discount_controls zella_pricing_versions zella_business_staff_notes zella_setup_actor zella_setup_saves \
         zella_business_email zella_business_email_caps zella_business_email_mailbox_link; do apply $f; done
# zella_billing_tab_reads.sql needs a long billing chain; its one function here is created exactly as that file does
sed -n '/^create or replace function public.zella_billing_actor_role/,/^\$\$;/p' "$REPO/sql/zella_billing_tab_reads.sql" | "${P[@]}" > /dev/null || bad "billing actor role"
[ "$(q "select md5(pg_get_functiondef('public.zella_billing_actor_role(uuid,uuid)'::regprocedure))")" = "36204062b31908aa0d102b6c41ecdb18" ] && ok "zella_billing_actor_role is its file's version" || bad "billing actor role md5"

U=c6000000-0000-0000-0000-00000000000
A=c6000000-0000-0000-0000-0000000000a1; B=c6000000-0000-0000-0000-0000000000b1
# 1 owner, 2 partner (security admin), 3 super admin, 4 billing admin (billing.manage, ai.configure), 6 read only
q "insert into auth.users (id, email, invited_at) values ('${U}1','owner@peop.test',now()), ('${U}2','partner@peop.test',now()), ('${U}3','super@peop.test',now()),
     ('${U}4','billing@peop.test',now()), ('${U}6','readonly@peop.test',now());
   insert into public.platform_admins (user_id, role, is_active) values ('${U}1','zella_owner',true), ('${U}2','security_admin',true), ('${U}3','super_admin',true),
     ('${U}4','billing_admin',true), ('${U}6','read_only_admin',true);
   delete from public.platform_role_permissions where role in ('security_admin','billing_admin','read_only_admin');
   insert into public.platform_role_permissions (role, permission) values ('security_admin','businesses.view'), ('billing_admin','businesses.view'),
     ('billing_admin','billing.view'), ('billing_admin','billing.manage'), ('billing_admin','ai.configure'), ('billing_admin','businesses.manage'), ('read_only_admin','businesses.view');
   insert into public.businesses (id, name) values ('$A', 'Pending Test Salon'), ('$B', 'Other Pending Salon')" > /dev/null || exit 1
[ "$(srv "select public.zella_platform_partner_set('${U}1', '${U}2', 'Named for the test') ->> 'partner'")" = "${U}2" ] && ok "setup: the owner names the partner" || bad "setup partner"

# ---- before: the gap
[ "$(srv "select public.zella_ai_model_choice_add('${U}2', 'voice_llm_model', 'fake-model-1', 'Before the file')")" = "OWNER_REQUIRED" ] && ok "before: the partner can't add an AI model choice (the gap)" || bad "before ai"
[ "$(srv "select public.zella_can_approve('${U}2')")" = "f" ] && ok "before: the partner is not an approver of plans and discounts (the gap)" || bad "before can_approve"

# ---- apply, again, rollback, again, apply
ORIG=$(fp)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" != "$ORIG" ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$passes passed, $fails failed"; exit 1; }
NEW=$(fp)
[ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_partner_equal_owner_pending'")" = "15" ] && ok "archives the 15 originals first" || bad "archive"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$NEW" ] && ok "applies again (no change)" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fp)" = "$ORIG" ] && ok "rollback restores all 15 functions exactly" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fp)" = "$ORIG" ] && ok "rollback runs twice" || bad "second rollback"
DEF=$(q "select pg_get_functiondef('public.zella_can_approve(uuid)'::regprocedure)")
q "create or replace function public.zella_can_approve(p_user uuid default auth.uid()) returns boolean language sql stable as \$\$ select false \$\$" > /dev/null
v=$("${P[@]}" -f "$F" 2>&1 | grep -m1 -o 'VERSION_MISMATCH')
[ "$v" = "VERSION_MISMATCH" ] && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_partner_equal_owner_pending'")" = "0" ] && ok "a version it wasn't written for: VERSION_MISMATCH, nothing changes" || bad "version guard: $v"
q "$DEF" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$NEW" ] && ok "applies again after the rollback" || { bad "re-apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$passes passed, $fails failed"; exit 1; }
DEF=$(q "select pg_get_functiondef('public.zella_ai_model_overview(uuid)'::regprocedure)")
q "create or replace function public.zella_ai_model_overview(p_actor uuid) returns jsonb language sql stable as \$\$ select '{}'::jsonb \$\$" > /dev/null
v=$("${P[@]}" -f "$RB" 2>&1 | grep -m1 -o 'ROLLBACK_DRIFT')
[ "$v" = "ROLLBACK_DRIFT" ] && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_partner_equal_owner_pending'")" = "15" ] && ok "rollback refuses a function changed since, and changes nothing" || bad "rollback drift: $v"
q "$DEF" > /dev/null
[ "$(fp)" = "$NEW" ] || bad "restore after drift"

# ---- AI models (sql/zella_ai_model_gate.sql)
[ "$(srv "select public.zella_ai_model_choice_add('${U}3', 'voice_llm_model', 'fake-model-1', 'Super admin tries')")" = "OWNER_REQUIRED" ] && ok "a super admin still can't add an AI model choice" || bad "super ai"
v=$(srv "select public.zella_ai_model_choice_add('${U}2', 'voice_llm_model', 'fake-model-1', 'Partner adds a choice')")
[ -n "$v" ] && [ "$v" != "OWNER_REQUIRED" ] && [ "$(q "select count(*) from public.ai_model_choices where value = 'fake-model-1'")" = "1" ] && ok "the partner adds an AI model choice" || bad "partner ai: $v"
RQ=$(srv "select public.zella_ai_model_request('${U}4', 'voice_llm_model', 'fake-model-1', 'Billing asks for it')")
[[ "$RQ" =~ ^[0-9a-f-]{36}$ ]] || bad "ai request: $RQ"
[ "$(srv "select public.zella_ai_model_decide('${U}3', '$RQ', false, 'Super admin rejects')")" = "OWNER_REQUIRED" ] && ok "a super admin can't decide an AI model change" || bad "super decide"
[ "$(srv "select public.zella_ai_model_decide('${U}4', '$RQ', false, 'Own request')")" = "OWNER_REQUIRED" ] && ok "the billing admin who asked can't decide it" || bad "own decide"
[ "$(srv "select public.zella_ai_model_decide('${U}2', '$RQ', true, 'Partner approves')")" = "NEEDS_PASSING_EVAL" ] && ok "the partner may decide it (approving still needs a passing evaluation)" || bad "partner decide: $(srv "select public.zella_ai_model_decide('${U}2', '$RQ', true, 'Partner approves')")"
[ "$(srv "select public.zella_ai_model_cancel('${U}6', '$RQ')")" = "NOT_ALLOWED" ] && ok "a read only admin can't cancel someone's AI model request" || bad "readonly cancel"
[ "$(srv "select public.zella_ai_model_cancel('${U}2', '$RQ')")" = "cancelled" ] && ok "the partner cancels it" || bad "partner cancel: $(srv "select public.zella_ai_model_cancel('${U}2', '$RQ')")"
[ "$(srv "select public.zella_ai_model_overview('${U}2') ->> 'owner'")/$(srv "select public.zella_ai_model_overview('${U}3') ->> 'owner'")" = "true/false" ] && ok "the AI model page says the partner is an owner, a super admin isn't" || bad "overview"

# ---- plans and discounts (sql/zella_plan_discount_rule.sql)
[ "$(srv "select public.zella_can_approve('${U}2')")/$(srv "select public.zella_can_approve('${U}3')")" = "t/f" ] && ok "the partner approves plans and discounts; a super admin without the grant doesn't" || bad "can_approve"
[ "$(srv "select a ->> 'via' from jsonb_array_elements(public.zella_admin_approver_status() -> 'admins') a where a ->> 'user_id' = '${U}2'")" = "owner" ] && ok "the approvers list shows the partner as an owner" || bad "approver status"
[ "$(as 1 "select public.zella_admin_approver_grant('${U}2', true, 'Grant to the partner')")" = "NOT_FOUND" ] && ok "approvals.decide is never granted to an owner" || bad "grant partner: $(as 1 "select public.zella_admin_approver_grant('${U}2', true, 'Grant to the partner')")"
[ "$(as 2 "select public.zella_admin_approver_grant('${U}6', true, 'Partner grants') ->> 'result'")" = "saved" ] && ok "the partner grants it to another admin" || bad "partner grant: $(as 2 "select public.zella_admin_approver_grant('${U}6', true, 'Partner grants')")"
[ "$(as 3 "select public.zella_admin_approver_grant('${U}4', false, 'Super revokes')")" = "OWNER_ONLY" ] && ok "a super admin can't" || bad "super grant"
disc() { q "insert into public.business_plan_discounts (business_id, percent_bp, entered_by, idempotency_key) select '$2', 500, '$1', 'fake-' || g || '-' || '$1' || '-$3' from generate_series(1, $4) g" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | head -1; }
[ "$(disc "${U}4" "$A" x 11)" = "DAILY_LIMIT_REACHED" ] && ok "an admin who isn't an owner stops at the daily setup discount limit" || bad "limit billing"
[ "$(disc "${U}2" "$A" y 11)" = "" ] && [ "$(q "select count(*) from public.business_plan_discounts where entered_by = '${U}2'")" = "11" ] && ok "the partner's saves are never counted, like the owner's" || bad "limit partner"

# ---- offers: nobody approves their own offer while the other owner exists (sql/zella_offers_owner_only.sql)
off() { q "insert into public.offers (name, status, discount_kind, percent_off_bp, starts_at, ends_at, channels, max_per_business, needs_approval, submitted_by)
            values ('$1', 'pending_approval', 'percent', 1000, now() + interval '1 day', now() + interval '30 days', array['dashboard'], 1, true, '$2') returning id" | head -1; }
O1=$(off 'Fake partner offer' "${U}2"); O2=$(off 'Fake owner offer' "${U}1"); O3=$(off 'Fake billing offer' "${U}4")
tr() { as "$1" "select public.zella_offer_transition('$2', '$3', 'Fake note for the test')"; }
[ "$(tr 2 "$O1" approve)" = "SECOND_PERSON_NEEDED" ] && ok "the partner can't approve an offer they submitted" || bad "partner own offer: $(tr 2 "$O1" approve)"
[ "$(tr 1 "$O2" approve)" = "SECOND_PERSON_NEEDED" ] && ok "the owner can't approve their own offer either, now that the partner is the other owner" || bad "owner own offer: $(tr 1 "$O2" approve)"
[ "$(tr 4 "$O3" approve)" = "OWNER_ONLY" ] && ok "a billing admin can't approve an offer" || bad "billing approves"
[ "$(tr 2 "$O2" approve | jq -r .status 2>/dev/null)" = "scheduled" ] && ok "the partner approves the owner's offer" || bad "partner approves: $(tr 2 "$O2" approve)"
[ "$(tr 1 "$O1" approve | jq -r .status 2>/dev/null)" = "scheduled" ] && ok "and the owner approves the partner's" || bad "owner approves: $(tr 1 "$O1" approve)"

# ---- staff notes (sql/zella_business_staff_notes.sql)
NA=$(q "insert into public.business_staff_notes (business_id, author_id, body) values ('$A', '${U}4', 'Fake note on A') returning id" | head -1)
NB=$(q "insert into public.business_staff_notes (business_id, author_id, body) values ('$B', '${U}4', 'Fake note on B') returning id" | head -1)
[ "$(as 6 "select public.zella_admin_business_note_remove('$NA', 'Not mine')")" = "NOT_ALLOWED" ] && ok "a read only admin can't remove someone's note" || bad "readonly note"
[ "$(as 2 "select public.zella_admin_business_note_remove('$NA', 'Partner removes it') is not null")" = "t" ] && [ "$(q "select removed_at is null from public.business_staff_notes where id = '$NB'")" = "t" ] \
  && ok "the partner removes another admin's note on business A; business B's note stays" || bad "partner note: $(as 2 "select public.zella_admin_business_note_remove('$NA', 'Partner removes it')")"

# ---- setup saves, business email, billing timeline
[ "$(srv "select public.zella_setup_save_authorize('${U}6')")" = "NOT_ALLOWED" ] && ok "a read only admin can't save setup steps" || bad "readonly setup"
# review 6194759454: the call succeeds and answers the partner's id (any error, empty or not, fails)
v=$(srv "select public.zella_setup_save_authorize('${U}2')"); [ "$v" = "${U}2" ] && ok "the partner's setup save is authorized (it answers the partner's id)" || bad "partner setup: $v"
[ "$(srv "select public.zella_business_email_actor_can('$A', '${U}2')")/$(srv "select public.zella_business_email_actor_can('$A', '${U}6')")" = "t/f" ] && ok "business email: the partner yes, a read only admin no" || bad "email actor"
[ "$(srv "select public.zella_business_email_platform_admin('$A', '${U}2')")/$(srv "select public.zella_business_email_platform_admin('$A', '${U}6')")" = "t/f" ] && ok "mailbox links: the partner yes, a read only admin no" || bad "email platform admin"
[ "$(srv "select public.zella_billing_actor_role('${U}2', '$A')")/$(srv "select public.zella_billing_actor_role('${U}1', '$A')")/$(srv "select public.zella_billing_actor_role('${U}4', '$A')")" = "Zella Voice owner/Zella Voice owner/Billing Admin" ] \
  && ok "the billing timeline names both owners \"Zella Voice owner\"" || bad "billing actor: $(srv "select public.zella_billing_actor_role('${U}2', '$A')")"

echo "$passes passed, $fails failed"
[ "$fails" -eq 0 ]
