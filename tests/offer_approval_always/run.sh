#!/bin/bash
# Every offer waits for an approver (sql/zella_offer_approval_always.sql; owner, 20 Dec 2026: "every discount need
# approval"; REQ-BIL-27). Isolated server only (tests/lib/build_live.sh); never production (QA-1). Fake data only
# (SEC-4); nothing calls Stripe.
#   BEFORE=1 tests/offer_approval_always/run.sh   the behavior checks without the file (they fail)
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZT_DB:-zt_offer_approval_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zt_offer_approval_tpl_$$_$RANDOM}
. "$REPO/tests/lib/own_state.sh" zella_offer_approval_always   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"; export ZPG_TEMPLATE
zclaim_build ${zown_until:+--until "$zown_until"} || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1"; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_offer_approval_always.sql"; RB="$REPO/sql/rollback/zella_offer_approval_always_rollback.sql"
SIGS="'public.zella_offer_needs_approval(offers)','public.zella_offer_rule_save(text,boolean,jsonb)'"
fp() { q "select md5(string_agg(md5(pg_get_functiondef(s::regprocedure)), ',' order by s)) from unnest(array[$SIGS]) s"; }
ORIG=$(fp)

# people: 1 and 2 Zella Voice owners
U=c8100000-0000-0000-0000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1','o1@approval.test',now()), ('${U}2','o2@approval.test',now())" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner'), ('${U}2','zella_owner')" > /dev/null
q "insert into public.offer_rules (key, enabled, config) values
     ('approval_thresholds', true, '{\"percent_bp\":3000,\"always_types\":[\"custom_negotiated\"],\"amount_cents\":10000,\"max_redemptions\":200}'),
     ('expiry_warning', true, '{\"days_before\":3}')
   on conflict (key) do update set enabled = excluded.enabled, config = excluded.config" > /dev/null
as() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}$1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  set local role authenticated; $2; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
# a small offer the old thresholds let through: 25% off, at most 100 uses
off() { q "insert into public.offers (name, status, discount_kind, percent_off_bp, max_redemptions, starts_at, ends_at, channels, max_per_business)
            values ('$1', 'draft', 'percent', 2500, 100, now() + interval '1 day', now() + interval '30 days', array['dashboard'], 1) returning id" | head -1; }
OLD=$(off 'Fake saved before')

if ! zown_now; then
if [ -z "${BEFORE:-}" ]; then
  [ "$(q "select needs_approval from public.offers where id = '$OLD'")" = f ] || bad "the draft starts without needs_approval"
  "${P[@]}" -f "$F" > /dev/null && [ "$(fp)" != "$ORIG" ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
  NEW=$(fp)
  "${P[@]}" -f "$F" > /dev/null && [ "$(fp)" = "$NEW" ] && ok "applies again (no change)" || bad "second apply"
  [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_offer_approval_always'")" = 2 ] && ok "both replaced functions are archived" || bad "archive"
  [ "$(q "select has_function_privilege('authenticated', 'public.zella_offer_needs_approval(offers)', 'execute')")" = f ] \
    && [ "$(q "select has_function_privilege('authenticated', 'public.zella_offer_rule_save(text,boolean,jsonb)', 'execute')")" = t ] \
    && ok "grants unchanged" || bad "grants"
fi
fi

# ---- behavior
zown_now || { [ "$(q "select needs_approval from public.offers where id = '$OLD'")" = t ] && ok "a draft saved before now waits for an approver too" || bad "old draft: $(q "select needs_approval from public.offers where id = '$OLD'")"; }   # changed once, when the file was applied
O=$(off 'Fake small offer')
[ "$(as 1 "select public.zella_offer_transition('$O', 'submit', null) ->> 'status'")" = pending_approval ] \
  && ok "a 25% offer with 100 uses waits for approval when submitted" || bad "submit: $(as 1 "select public.zella_offer_transition('$O', 'submit', null)")"
[ "$(as 1 "select public.zella_offer_transition('$O', 'approve', null)")" = SECOND_PERSON_NEEDED ] && ok "the owner who submitted it can't approve it" || bad "self approve: $(as 1 "select public.zella_offer_transition('$O', 'approve', null)")"
[ "$(as 2 "select public.zella_offer_transition('$O', 'approve', null) ->> 'status'")" = scheduled ] && ok "the other owner approves it" || bad "approve: $(as 2 "select public.zella_offer_transition('$O', 'approve', null)")"
[ "$(as 1 "select public.zella_offer_rule_save('approval_thresholds', true, '{\"percent_bp\":5000}'::jsonb)")" = RULE_FIXED ] \
  && ok "the thresholds can't be changed any more (RULE_FIXED)" || bad "rule fixed: $(as 1 "select public.zella_offer_rule_save('approval_thresholds', true, '{\"percent_bp\":5000}'::jsonb)")"
[ "$(q "select config ->> 'percent_bp' from public.offer_rules where key = 'approval_thresholds'")" = 3000 ] && ok "and the refusal changed nothing" || bad "rule changed"
[ "$(as 1 "select 'saved' from (select public.zella_offer_rule_save('expiry_warning', true, '{\"days_before\":5}'::jsonb)) x")" = saved ] \
  && [ "$(q "select config ->> 'days_before' from public.offer_rules where key = 'expiry_warning'")" = 5 ] && ok "other rules still save" || bad "other rule: $(as 1 "select public.zella_offer_rule_save('expiry_warning', true, '{\"days_before\":5}'::jsonb)")"

if ! zown_now; then
if [ -z "${BEFORE:-}" ]; then
  O3=$(off 'Fake draft before rollback')
  "${P[@]}" -f "$RB" > /dev/null && [ "$(fp)" = "$ORIG" ] && ok "rollback restores both functions exactly" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
  [ "$(q "select needs_approval from public.offers where id = '$O3'")" = f ] && ok "rollback works drafts out again by the old rule" || bad "rollback drafts"
  [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_offer_approval_always'")" = 0 ] && ok "rollback clears its archive" || bad "rollback archive"
  "${P[@]}" -f "$RB" > /dev/null && [ "$(fp)" = "$ORIG" ] && ok "rollback runs twice" || bad "second rollback"
  "${P[@]}" -f "$F" > /dev/null && [ "$(fp)" = "$NEW" ] && ok "applies again after the rollback" || bad "re-apply"
  # CodeAnt on #865 (4992490049): one function at the old version and the other at the new one is refused, never
  # half applied with only one original archived
  NEED_NEW=$(q "select pg_get_functiondef('public.zella_offer_needs_approval(offers)'::regprocedure)")
  q "$(q "select definition from public.zella_function_archive where migration = 'zella_offer_approval_always' and signature = 'public.zella_offer_needs_approval(offers)'")" > /dev/null
  MIXED=$(fp)
  [ "$("${P[@]}" -f "$F" 2>&1 | grep -c VERSION_MISMATCH)" -ge 1 ] && [ "$(fp)" = "$MIXED" ] && ok "apply refuses a mixed pair (one old, one new), nothing changed" || bad "mixed pair applied"
  q "$NEED_NEW" > /dev/null; [ "$(fp)" = "$NEW" ] || bad "restore after the mixed case"
  # CodeAnt on #865 (4992499236): a missing function is drift too; the rollback refuses and keeps its archive
  SAVE_NEW=$(q "select pg_get_functiondef('public.zella_offer_rule_save(text,boolean,jsonb)'::regprocedure)")
  q "drop function public.zella_offer_rule_save(text,boolean,jsonb)" > /dev/null
  [ "$("${P[@]}" -f "$RB" 2>&1 | grep -c ROLLBACK_DRIFT)" -ge 1 ] && ok "rollback refuses when a function is missing (ROLLBACK_DRIFT)" || bad "rollback ran with a function missing"
  [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_offer_approval_always'")" = 2 ] && ok "and keeps its archive" || bad "archive deleted with a function missing"
  q "$SAVE_NEW" > /dev/null; [ "$(fp)" = "$NEW" ] || bad "restore after the missing case"
  q "create or replace function public.zella_offer_needs_approval(o public.offers) returns boolean language sql stable as \$\$ select false \$\$" > /dev/null
  [ "$("${P[@]}" -f "$F" 2>&1 | grep -c VERSION_MISMATCH)" -ge 1 ] && ok "apply refuses a changed function (VERSION_MISMATCH)" || bad "apply drift"
  [ "$("${P[@]}" -f "$RB" 2>&1 | grep -c ROLLBACK_DRIFT)" -ge 1 ] && ok "rollback refuses a changed function (ROLLBACK_DRIFT)" || bad "rollback drift"
fi
fi
echo "$fails failed"; [ $fails -eq 0 ]; ZCLAIM_STATUS=$?; exit "$ZCLAIM_STATUS"
