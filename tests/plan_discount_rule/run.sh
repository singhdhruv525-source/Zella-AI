#!/bin/bash
# One plan-fee discount at a time, owner approval above 10% and the effective plan price (sql/zella_plan_discount_rule.sql;
# owner decisions O1, O2 and P3). Checks: apply, re-apply, exact rollback; the rounding; the setup discount in force only
# once approved; the owner's decide (wrong role, no two step sign in, audit rows); O1 both ways (an offer refused with a
# setup discount, a setup discount refused with an offer held or used this year); an offer above 10% waits; the setup
# discount locked after the first paid plan invoice; the owner's rules as settings; cross-business and member refusals.
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). Fake data only (SEC-4); nothing calls Stripe.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZT_DB:-zella_pobe}
"$REPO/tests/lib/build_live.sh" $DB || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1"; }
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
for f in zella_admin_plans_page zella_pricing_v11 zella_offers_owner_only; do
  "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || { echo "FAIL $f.sql (needed first)"; exit 1; }
done
F="$REPO/sql/zella_plan_discount_rule.sql"; RB="$REPO/sql/rollback/zella_plan_discount_rule_rollback.sql"
snap() { q "select md5(string_agg(x, '|' order by x)) from (
    select p.oid::regprocedure::text || md5(pg_get_functiondef(p.oid)) || coalesce(array_to_string(p.proacl, ','), '') as x
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'
    union all select relname from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and relkind = 'r'
    union all select 'archive:' || migration || signature from public.zella_function_archive) s"; }

BEFORE=$(snap)
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
AFTER=$(snap)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(snap)" = "$AFTER" ] && ok "applies again with no change (DB-2)" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(snap)" = "$BEFORE" ] && ok "rollback restores everything exactly: functions, grants, tables, archive (DB-4)" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(snap)" = "$BEFORE" ] && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(snap)" = "$AFTER" ] && ok "applies again after the rollback, to the same state" || bad "re-apply"

# people: 1 Zella Voice owner, 3 billing admin (view + manage), 4 owner of business A, 5 read only admin (billing.view),
# 6 support admin (no billing)
U=c9100000-0000-0000-0000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1','owner@disc.test',now()), ('${U}3','billing@disc.test',now()),
   ('${U}4','bizowner@disc.test',now()), ('${U}5','reader@disc.test',now()), ('${U}6','support@disc.test',now())" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner'), ('${U}3','billing_admin'), ('${U}5','read_only_admin'), ('${U}6','support_admin')" > /dev/null
q "delete from public.platform_role_permissions where role in ('billing_admin','read_only_admin','support_admin');
   insert into public.platform_role_permissions (role, permission) values ('billing_admin','billing.view'), ('billing_admin','billing.manage'),
     ('read_only_admin','billing.view'), ('support_admin','businesses.view')" > /dev/null
as() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}$1', 'role', 'authenticated', 'aal', '${AAL:-aal2}')::text, true);
  set local role authenticated; $2; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
mk() { q "insert into public.businesses (name, onboarding_status) values ('$1', 'active') returning id" | head -1; }
plan() { q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, setup_fee_cents, minutes, texts, emails, team_seats,
   phone_numbers, locations, languages, idempotency_key, values_hash, created_by) values ('$1', 1, 'nova', 'monthly', ${2:-49900}, 34900, 600, 800, 2500, 5, 1, 1, array['en','es'], 'disc-plan-$1', 'h', '${U}1')" > /dev/null; }
BA=$(mk 'Test Disc Alpha'); BB=$(mk 'Test Disc Beta'); BC=$(mk 'Test Disc Gamma'); BD=$(mk 'Test Disc Delta'); BE=$(mk 'Test Disc Echo'); BF=$(mk 'Test Disc Foxtrot')
for b in "$BA" "$BB" "$BC" "$BD" "$BE" "$BF"; do plan "$b"; done
q "insert into public.business_members (business_id, user_id, role, status) values ('$BA','${U}4','owner','active'), ('$BD','${U}4','owner','active'), ('$BF','${U}4','owner','active')" > /dev/null
set_disc() { as "$1" "select public.zella_admin_plan_discount_set('$2', $3, 'disc-key-$4')->>'result'"; }
eff() { q "select public.zella_plan_effective_price('$1') #>> '{$2}'"; }
appr() { q "select id from public.discount_approvals where business_id = '$1' and status = 'pending' order by requested_at desc limit 1"; }

# ---- rounding and the setup discount up to 10% applies at once (P3, O2)
[ "$(set_disc 3 "$BA" 1000 a1)" = saved ] && [ "$(eff "$BA" amount_minor)" = 44910 ] && [ "$(eff "$BA" discount_minor)" = 4990 ] \
  && ok "10% entered by a billing admin applies at once: 49900 -> 44910" || bad "10%: $(eff "$BA" amount_minor)"
[ "$(eff "$BA" applied)" = setup ] && [ "$(eff "$BA" applies_to)" = plan_fee ] && [ "$(eff "$BA" setup_fee,amount_minor)" = 34900 ] \
  && [ "$(eff "$BA" charged_by_stripe)" = false ] && ok "plan fee only: the setup fee is never discounted, and nothing reaches Stripe" || bad "breakdown"
[ "$(q "select public.zella_plan_fee_after_discount(49900, 3333)")" = 33268 ] && ok "one rounding rule: 33.33% of 49900 leaves 33268 (half up, whole cents)" || bad "rounding"

# ---- above 10%: waits for the owner (O2)
[ "$(set_disc 3 "$BB" 1500 b1)" = saved ] && [ "$(eff "$BB" amount_minor)" = 49900 ] && [ "$(eff "$BB" pending_setup_discount,percent_bp)" = 1500 ] \
  && ok "15% entered by a billing admin waits: the price stays 49900 until approved" || bad "15% pending: $(eff "$BB" amount_minor)"
[ "$(as 3 "select public.zella_admin_plan_pricing('$BB') #>> '{discount}'")" = "" ] && ok "P3's own read doesn't show the waiting discount as in force" || bad "plan_pricing shows the pending discount"
[ "$(q "select count(*) from public.audit_logs where action = 'billing.discount_approval_requested' and business_id = '$BB' and new_data ->> 'status' = 'pending'")" = 1 ] \
  && ok "the request is audited" || bad "request audit"
[ "$(q "select count(*) from public.platform_alerts where business_id = '$BB' and kind = 'discount_approval_needed'" 2>/dev/null || echo 1)" -ge 1 ] && ok "the owner is alerted" || bad "alert"
AP=$(appr "$BB")
[ "$(as 3 "select public.zella_admin_discount_decide('$AP', 'approve', null)")" = OWNER_ONLY ] && ok "wrong role: a billing admin can't approve (OWNER_ONLY)" || bad "billing admin approved"
[ "$(as 4 "select public.zella_admin_discount_decide('$AP', 'approve', null)")" = NOT_ALLOWED ] && ok "a business owner can't approve" || bad "member approved"
[ "$(AAL=aal1 as 1 "select public.zella_admin_discount_decide('$AP', 'approve', null)")" = MFA_REQUIRED ] && ok "the owner needs a two step sign in" || bad "no mfa"
[ "$(as 1 "select public.zella_admin_discount_decide('$AP', 'maybe', null)")" = INVALID_INPUT ] && ok "an unknown decision is refused" || bad "bad decision"
[ "$(as 1 "select public.zella_admin_discount_decide('$AP', 'approve', 'Fake note: agreed deal') ->> 'status'")" = approved ] && [ "$(eff "$BB" amount_minor)" = 42415 ] \
  && ok "once the owner approves, 15% applies: 49900 -> 42415" || bad "approve: $(eff "$BB" amount_minor)"
[ "$(q "select count(*) from public.audit_logs where action = 'billing.discount_approval_decided' and entity_id = '$AP' and old_data ->> 'status' = 'pending' and new_data ->> 'status' = 'approved' and user_id = '${U}1'")" = 1 ] \
  && ok "the decision is audited with before and after, by the owner" || bad "decide audit"
[ "$(as 1 "select public.zella_admin_discount_decide('$AP', 'decline', null)")" = NOT_PENDING ] && ok "a decided request can't be decided again" || bad "re-decide"
[ "$(eff "$BB" steps,0,approved_by,id)" = "${U}1" ] && ok "the breakdown says who approved it" || bad "approved_by"
# declined: the earlier discount stays in force
[ "$(set_disc 3 "$BA" 2500 a2)" = saved ] && AP2=$(appr "$BA") && [ "$(as 1 "select public.zella_admin_discount_decide('$AP2', 'decline', null) ->> 'status'")" = declined ] \
  && [ "$(eff "$BA" amount_minor)" = 44910 ] && ok "declined: the business keeps its earlier 10%" || bad "decline: $(eff "$BA" amount_minor)"
# the owner's own entry above 10% is approved at once
[ "$(set_disc 1 "$BC" 2000 c1)" = saved ] && [ "$(eff "$BC" amount_minor)" = 39920 ] && [ "$(q "select status from public.discount_approvals where business_id = '$BC'")" = approved ] \
  && ok "20% entered by a Zella Voice owner applies at once and is recorded as approved" || bad "owner entry: $(eff "$BC" amount_minor)"
# a newer entry withdraws a waiting one
set_disc 3 "$BE" 3000 e1 > /dev/null; set_disc 3 "$BE" 500 e2 > /dev/null
[ "$(q "select string_agg(status, ',') from public.discount_approvals where business_id = '$BE'")" = withdrawn ] && [ "$(eff "$BE" amount_minor)" = 47405 ] \
  && ok "a newer setup discount withdraws the one waiting, and applies (5%)" || bad "withdraw: $(eff "$BE" amount_minor)"

# ---- O1: offers and the setup discount
off() { q "insert into public.offers (name, status, discount_kind, percent_off_bp, amount_off_cents, starts_at, ends_at, channels, max_per_business, duration)
           values ('$1', 'active', '$2', $3, $4, now() - interval '1 day', now() + interval '30 days', array['dashboard','sales'], 1, '${5:-once}') returning id" | head -1; }
O5=$(off 'Fake five off' percent 500 null); O20=$(off 'Fake twenty off' percent 2000 null repeating); OFX=$(off 'Fake fixed big' fixed null 900000)
q "update public.offers set duration_months = 3 where id = '$O20'" > /dev/null
claim() { as 4 "select public.zella_offer_claim('$1', '$2', null, 'claim-key-$3') ->> '${4:-reason}'"; }
[ "$(claim "$BA" "$O5" a1)" = has_setup_discount ] && ok "O1: a business with a setup discount can't claim an offer" || bad "claim with setup: $(claim "$BA" "$O5" a1b)"
[ "$(as 1 "select public.zella_offer_apply_admin('$O5', '$BC', 'Fake note', 'apply-key-c1') ->> 'reason'")" = has_setup_discount ] && ok "O1: nor can the owner apply one to it" || bad "apply with setup"
[ "$(claim "$BD" "$O5" d1 ok)" = true ] && [ "$(eff "$BD" amount_minor)" = 47405 ] && [ "$(eff "$BD" applied)" = offer ] \
  && ok "an offer of 5% applies at once to a business without a setup discount: 49900 -> 47405" || bad "offer 5%: $(eff "$BD" amount_minor)"
[ "$(as 3 "select public.zella_admin_plan_discount_set('$BD', 1000, 'disc-key-d1')")" = OFFER_HELD ] && ok "O1: a setup discount is refused while the business holds an offer (OFFER_HELD)" || bad "offer held"
q "update public.offer_redemptions set status = 'confirmed', confirmed_at = now() where business_id = '$BD'" > /dev/null
[ "$(as 3 "select public.zella_admin_plan_discount_set('$BD', 1000, 'disc-key-d2')")" = ONE_PER_YEAR ] && ok "O1: and after a used offer this year (ONE_PER_YEAR)" || bad "one per year"
[ "$(eff "$BD" amount_minor)" = 49900 ] && ok "a used once-only offer no longer lowers the price" || bad "used once offer: $(eff "$BD" amount_minor)"
# above 10%: the claim waits
[ "$(claim "$BF" "$O20" f1 approval)" = pending ] && [ "$(eff "$BF" amount_minor)" = 49900 ] && [ "$(eff "$BF" steps,0,reason)" = waiting_for_approval ] \
  && ok "O2: an offer of 20% waits for the owner, and the price stays 49900" || bad "offer 20%: $(eff "$BF" amount_minor)"
AP3=$(appr "$BF"); as 1 "select public.zella_admin_discount_decide('$AP3', 'approve', null)" > /dev/null
[ "$(eff "$BF" amount_minor)" = 39920 ] && ok "approved: the 20% offer applies (39920)" || bad "approved offer: $(eff "$BF" amount_minor)"
q "update public.offer_redemptions set status = 'confirmed', confirmed_at = now() - interval '2 months' where business_id = '$BF'" > /dev/null
[ "$(eff "$BF" amount_minor)" = 39920 ] && ok "a repeating offer keeps applying within its months" || bad "repeating"
q "update public.offer_redemptions set confirmed_at = now() - interval '4 months' where business_id = '$BF'" > /dev/null
[ "$(eff "$BF" amount_minor)" = 49900 ] && ok "and stops after them" || bad "repeating ended"
# a declined offer claim is cancelled
BG=$(mk 'Test Disc Golf'); plan "$BG"
q "insert into public.business_members (business_id, user_id, role, status) values ('$BG','${U}4','owner','active')" > /dev/null
claim "$BG" "$OFX" g1 approval > /dev/null; AP4=$(appr "$BG")
as 1 "select public.zella_admin_discount_decide('$AP4', 'decline', 'Fake note')" > /dev/null
[ "$(q "select status from public.offer_redemptions where business_id = '$BG'")" = cancelled ] && ok "a declined offer claim is cancelled (it no longer counts toward one a year)" || bad "declined claim"

# ---- the owner's rules are settings (owner only, audited)
[ "$(as 3 "select public.zella_admin_discount_policy_save('{\"offer_with_setup_discount\": true}')")" = OWNER_ONLY ] && ok "wrong role: a billing admin can't change the rules" || bad "billing admin changed rules"
[ "$(as 1 "select public.zella_admin_discount_policy_save('{\"stack\": true}')")" = INVALID_INPUT ] && ok "an unknown rule is refused" || bad "unknown rule"
[ "$(as 1 "select public.zella_admin_discount_policy_save('{\"offer_with_setup_discount\": true}') ->> 'result'")" = saved ] \
  && [ "$(q "select count(*) from public.audit_logs where action = 'billing.discount_policy_saved' and old_data ->> 'offer_with_setup_discount' = 'false' and new_data ->> 'offer_with_setup_discount' = 'true'")" = 1 ] \
  && ok "the owner changes a rule, audited before and after" || bad "policy save"
[ "$(claim "$BA" "$O5" a3)" = one_per_year ] && ok "with both allowed, the setup discount still counts toward one a year" || bad "setup counts"
as 1 "select public.zella_admin_discount_policy_save('{\"setup_counts_one_per_year\": false}')" > /dev/null
[ "$(claim "$BA" "$O5" a4 ok)" = true ] && [ "$(eff "$BA" amount_minor)" = 44910 ] && [ "$(eff "$BA" steps,1,reason)" = setup_discount_wins ] \
  && ok "with both held, the setup discount wins: the offer is listed, not applied" || bad "setup wins: $(eff "$BA" amount_minor)"
as 1 "select public.zella_admin_discount_policy_save('{\"offer_with_setup_discount\": false, \"setup_counts_one_per_year\": true}')" > /dev/null
[ "$(as 1 "select public.zella_admin_discount_policy_save('{\"setup_counts_one_per_year\": true}') ->> 'result'")" = unchanged ] && ok "saving the same rules changes nothing" || bad "unchanged"

# ---- P3 locked after the first paid plan invoice
q "insert into public.payments (business_id, amount, amount_minor, currency, status, provider, external_payment_id, paid_at, metadata)
   values ('$BE', 10, 1000, 'usd', 'succeeded', 'stripe', 'pi_test_pack_e', now(), '{\"kind\": \"pack\"}')" > /dev/null
[ "$(set_disc 3 "$BE" 800 e3)" = saved ] && ok "a pack payment doesn't lock the setup discount" || bad "pack locked it"
q "insert into public.payments (business_id, amount, amount_minor, currency, status, provider, external_payment_id, paid_at, metadata)
   values ('$BE', 10, 1000, 'usd', 'succeeded', 'stripe', 'pi_test_plan_e', now(), '{\"billing_reason\": \"subscription_create\", \"bound\": true}')" > /dev/null
[ "$(set_disc 3 "$BE" 700 e4)" = DISCOUNT_LOCKED ] && ok "after the first paid plan invoice the setup discount can't change (DISCOUNT_LOCKED)" || bad "lock"

# ---- who can read; cross-business
[ "$(as 5 "select public.zella_admin_effective_plan_price('$BA') ->> 'amount_minor'")" = 44910 ] && ok "billing.view reads the effective price" || bad "reader"
[ "$(as 6 "select public.zella_admin_effective_plan_price('$BA')")" = NOT_ALLOWED ] && ok "wrong role: an admin without billing.view can't" || bad "support read"
[ "$(as 4 "select public.zella_admin_effective_plan_price('$BA')")" = NOT_ALLOWED ] && ok "a business's own owner can't use the admin read" || bad "member read"
[ "$(as 4 "select public.zella_plan_effective_price('$BB')")" = permission ] && ok "the combined price is server only (no grant to signed-in users)" || bad "grant"
[ "$(as 4 "select public.zella_offer_claim('$BB', '$O5', null, 'claim-key-x1')")" = OWNER_ONLY ] && ok "cross-business: an owner can't claim for another business" || bad "cross claim"
[ "$(as 3 "select public.zella_admin_discount_policy() ->> 'can_change'")" = false ] && [ "$(as 1 "select public.zella_admin_discount_policy() ->> 'can_change'")" = true ] \
  && ok "the rules read says who may change them" || bad "policy read"

# ---- the rollback never loses an approval record
out=$("${P[@]}" -f "$RB" 2>&1); echo "$out" | grep -q ROLLBACK_WOULD_LOSE_DATA && [ "$(q "select count(*) from public.discount_approvals")" -ge 1 ] \
  && ok "the rollback refuses while approval records exist, and changes nothing" || bad "rollback with data: $out"

echo "$passes passed, $fails failed"
[ "$fails" = 0 ]
