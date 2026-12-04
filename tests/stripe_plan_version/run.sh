#!/usr/bin/env bash
# A new plan version for a business already paying through Stripe (owner decision of 4 Dec 2026, PR #169 review),
# sql/zella_stripe_plan_version.sql. With the Stripe plan guard, Plan & pricing can't save a version for such a business
# (STRIPE_PLAN_MANAGED). Now a Zella Voice owner asks for one (zella_admin_plan_version_stripe): built from the version in
# effect with only price and allowances changed, checked by zella_plan_evaluate. With payments off: a dry run, nothing
# asked of Stripe. On: the version's Stripe Price is created first (the outbox, idempotency key version_price:<key>), and
# only Stripe's answer saves the version, tied to that Price, as a draft (effective_from infinity) that changes nothing
# until a plan change to it is applied (upgrade) or scheduled (downgrade); a released downgrade makes it a draft again.
# Checks: before; apply cycle with drift; who may (owner only, two step; not billing.manage alone, not a business owner,
# not signed out); input; dry run; the Price first; the draft saved only from Stripe's answer, for its own business;
# the draft never takes effect by itself (current plan, limits, the next period); Change plan uses its Price; applied,
# scheduled and released; a refused Price; the rollback refuses while drafts wait.
# Isolated server only; never production (QA-1). Stripe is never called: the outbox is answered by hand (stubbed).
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"; . "$HERE/../stripe_pipeline/lib.sh"
REPO="$ZF_REPO"; DB=${DB:-${ZT_DB:-zella_plan_version}}
"$REPO/tests/lib/build_live.sh" "$DB" || exit 1
"${P[@]}" -d "$DB" -f "$REPO/sql/zella_stripe_plan_guard.sql" > /dev/null 2>&1 || { echo "FAIL the plan guard didn't apply"; exit 1; }
F="$REPO/sql/zella_stripe_plan_version.sql"; RB="$REPO/sql/rollback/zella_stripe_plan_version_rollback.sql"
FN='zella_admin_plan_version_stripe(uuid,jsonb,text,uuid)'
fn() { q "select count(*) from pg_proc where oid = to_regprocedure('public.$FN')"; }
q "update public.platform_settings set value = 'false' where key = 'payments_live'" > /dev/null
b=$(zf_business "Version One"); u=$(owner_of "$b"); v1=$(zf_plan "$b" 29900 0); zf_active "$b" "$v1" 29900 PV
q "update public.subscriptions set metadata = metadata || '{\"stripe_item\":\"si_PV\",\"stripe_price\":\"price_PV\"}' where business_id = '$b'; select public.zella_stripe_link_add('prod_PV', 'product', '$b', false)" > /dev/null
plain=$(zf_business "No Stripe"); zf_plan "$plain" 9900 0 > /dev/null
own=f6000000-0000-0000-0000-000000000001; ops=f6000000-0000-0000-0000-000000000002
q "insert into auth.users (id, email, invited_at, email_confirmed_at) values ('$own', 'owner@version.test', now(), now()), ('$ops', 'ops@version.test', now(), now());
   insert into public.platform_admins (user_id, role) values ('$own', 'zella_owner'), ('$ops', 'platform_operations');
   delete from public.platform_role_permissions where role = 'platform_operations';
   insert into public.platform_role_permissions (role, permission) values ('platform_operations', 'billing.view'), ('platform_operations', 'billing.manage')" > /dev/null
K1=f6000000-0000-0000-0000-0000000000a1; K2=f6000000-0000-0000-0000-0000000000a2; K3=f6000000-0000-0000-0000-0000000000a3; K4=f6000000-0000-0000-0000-0000000000a4
ask() { as_user "$1" "${5:-aal2}" "select public.zella_admin_plan_version_stripe('$2', '$3'::jsonb, 'Owner asked for more minutes', '$4')::text"; }
ask_e() { as_user_e "$1" "${5:-aal2}" "select public.zella_admin_plan_version_stripe('$2', '$3'::jsonb, '${6:-Owner asked for more minutes}', '$4')"; }
UP='{"price_cents": 59900, "minutes": 1500}'

[ "$(as_user_e "$own" aal2 "select public.zella_admin_plan_save('$b', '{\"tier\":\"base\",\"billing_interval\":\"monthly\",\"price_cents\":59900,\"setup_fee_cents\":0,\"minutes\":1500,\"texts\":200,\"emails\":200,\"team_seats\":3,\"phone_numbers\":1,\"locations\":1,\"languages\":[\"en\"]}', '{}', 'k-before-1234')")" = STRIPE_PLAN_MANAGED ] \
  && [ "$(fn)" = 0 ] && ok "before: Plan & pricing refuses a version for a Stripe business, and nothing else makes one (the gap)" || bad "before"
zf_cycle zella_stripe_plan_version zella_stripe_plan_version_rollback "public.$FN" '^zella_(admin_plan_version_stripe|stripe_after_version_price|stripe_failed_version_price|plan_version_draft_effect|billing_plan_current|billing_plan_at)$'
[ "$(fn)" = 1 ] || "${P[@]}" -d "$DB" -f "$F" > /dev/null

# who may (TEN-7, SEC-9)
[ "$(ask_e "$ops" "$b" "$UP" "$K1")" = NOT_ALLOWED ] && ok "billing.manage alone isn't enough (a Zella Voice owner only)" || bad "ops"
[ "$(ask_e "$u" "$b" "$UP" "$K1")" = NOT_ALLOWED ] && ok "the business's own owner can't" || bad "member"
[ "$(ask_e "$own" "$b" "$UP" "$K1" aal1)" = MFA_REQUIRED ] && ok "needs two step sign in" || bad "aal1"
[[ "$("${P[@]}" -d "$DB" -c "set role anon; select public.zella_admin_plan_version_stripe('$b', '$UP'::jsonb, 'Owner asked for more minutes', '$K1')" 2>&1)" == *"permission denied"* ]] && ok "signed out callers can't" || bad "anon"
# input
[ "$(ask_e "$own" "$plain" "$UP" "$K1")" = NOT_STRIPE_MANAGED ] && ok "a business not paying through Stripe uses Plan & pricing" || bad "not stripe"
[ "$(ask_e "$own" "$b" '{"price_cents": 59900, "tier": "pro"}' "$K1")" = INVALID_INPUT ] && ok "only price and allowances can change (the tier can't)" || bad "unknown key"
[ "$(ask_e "$own" "$b" '{"billing_interval": "yearly"}' "$K1")" = INVALID_INPUT ] && ok "the billing interval can't change here" || bad "interval"
[ "$(ask_e "$own" "$b" '{"price_cents": "lots"}' "$K1")" = INVALID_PLAN ] && ok "values are checked like Plan & pricing" || bad "invalid plan"
[ "$(ask_e "$own" "$b" '{"minutes": 900}' "$K1")" = SAME_PRICE ] && ok "the same price is refused (Change plan needs a different price)" || bad "same price"
[ "$(ask_e "$own" "$b" "$UP" "$K1" aal2 no)" = REASON_REQUIRED ] && ok "a reason is required" || bad "reason"
# payments off: a dry run, nothing asked
DRY=$(ask "$own" "$b" "$UP" "$K1")
[ "$(echo "$DRY" | jq -r '.status + " " + (.repeated|tostring)')" = "dry_run false" ] && [ "$(q "select count(*) from public.billing_outbox where business_id = '$b'")" = 0 ] \
  && [ "$(q "select count(*) from public.billing_plan_version_requests")" = 0 ] && ok "payments off: a dry run, no Stripe command, nothing saved (NN-3, ARC-8)" || bad "dry run: $DRY"
[ "$(q "select count(*) from public.audit_logs where action = 'billing.plan_version_stripe_dry_run' and business_id = '$b' and user_id = '$own' and entity_id = '$K1'")" = 1 ] \
  && [ "$(ask "$own" "$b" "$UP" "$K1" | jq -r .repeated)" = true ] && ok "the dry run is audited once; the same key answers it again" || bad "dry run audit"
# payments on: the Price first
q "update public.platform_settings set value = 'true' where key = 'payments_live'" > /dev/null
A=$(ask "$own" "$b" "$UP" "$K2")
[ "$(echo "$A" | jq -r .status)" = pricing ] && [ "$(q "select kind || ' ' || path || ' ' || (body ->> 'unit_amount') || ' ' || (body ->> 'product') || ' ' || (body #>> '{recurring,interval}') from public.billing_outbox where idempotency_key = 'version_price:$K2'")" = "version_price /v1/prices 59900 prod_PV month" ] \
  && ok "payments on: one Stripe Price command, keyed version_price:<key>, for this business's product" || bad "price first: $A"
[ "$(q "select count(*) from public.business_plans where business_id = '$b'")" = 1 ] && ok "no version is saved before Stripe answers" || bad "saved early"
[ "$(ask "$own" "$b" "$UP" "$K2" | jq -r .repeated)" = true ] && [ "$(q "select count(*) from public.billing_outbox where business_id = '$b'")" = 1 ] && ok "the same key and values: the same request, one command" || bad "repeat"
[ "$(ask_e "$own" "$b" '{"price_cents": 69900}' "$K2")" = KEY_REUSED ] && ok "the same key with other values is refused" || bad "key reuse"
# Stripe answers at another amount: refused, nothing saved
q "update public.billing_outbox set body = body where false" > /dev/null
OB=$(q "select id from public.billing_outbox where idempotency_key = 'version_price:$K2'")
copy="${DB}_mis"; "${P[@]}" -d postgres -c "drop database if exists $copy" -c "create database $copy template $DB" > /dev/null
id=$("${P[@]}" -d "$copy" -c "select id from public.zella_billing_outbox_claim(1, '$OB')")
[[ "$("${P[@]}" -d "$copy" -c "select public.zella_billing_outbox_result('$OB', true, 'price_BAD', '{\"id\":\"price_BAD\",\"unit_amount\":1,\"livemode\":false}', null, false, false, 1)" 2>&1)" == *BINDING* ]] \
  && ok "a Price at another amount than asked is refused (BINDING)" || bad "amount mismatch"
"${P[@]}" -d postgres -c "drop database $copy" > /dev/null
# Stripe's answer saves the draft, tied to that Price
zf_sent "$b" price_PV2 '{"unit_amount":59900}' > /dev/null
D=$(q "select id from public.business_plans where business_id = '$b' and version = 2")
[ -n "$D" ] && [ "$(q "select price_cents || ' ' || minutes || ' ' || texts || ' ' || (effective_from = 'infinity')::text from public.business_plans where id = '$D'")" = "59900 1500 200 true" ] \
  && ok "Stripe's answer saves version 2 from the version in effect with the changes, as a draft" || bad "draft: $(q "select price_cents, minutes, effective_from from public.business_plans where business_id = '$b' order by version")"
[ "$(q "select local_id from public.billing_stripe_links where stripe_id = 'price_PV2' and kind = 'price' and local_kind = 'plan_price' and business_id = '$b'")" = "$D" ] \
  && [ "$(q "select status || ' ' || plan_id from public.billing_plan_version_requests where id = '$K2'")" = "saved $D" ] && ok "tied to that Price, for this business only" || bad "link"
[ "$(q "select count(*) from public.audit_logs where action = 'billing.plan_version_saved_draft' and business_id = '$b' and entity_id = '$D'")" = 1 ] && ok "the draft is audited" || bad "draft audit"
# a draft changes nothing by itself
[ "$(q "select (public.zella_billing_plan_current('$b')).version")" = 1 ] && [ "$(q "select public.zella_plan_limits('$b') ->> 'voice_minutes'")" = 500 ] \
  && [ "$(q "select (public.zella_billing_plan_at('$b', now() + interval '40 days')).version")" = 1 ] && ok "the draft isn't the current plan, its limits don't apply, and the next period keeps version 1" || bad "draft took effect"
# Change plan to the draft uses its Price (no second Price command)
cid=$(as_user "$own" aal2 "select public.zella_admin_plan_change_start('$b', '$D', 'Owner wants the bigger plan') ->> 'change_id'")
[ -n "$cid" ] && [ "$(q "select count(*) from public.billing_outbox where idempotency_key = 'price:$D'")" = 0 ] && [ "$(q "select kind from public.billing_outbox where local_id = '$cid'")" = preview ] \
  && ok "Change plan picks the draft and goes straight to Stripe's preview with its Price" || bad "change start: $cid"
q "update public.billing_plan_changes set status = 'applied' where id = '$cid'" > /dev/null
[ "$(q "select effective_from > now() - interval '1 minute' and effective_from <= now() from public.billing_plan_version_requests where plan_id = '$D'")" = t ] \
  && [ "$(q "select (effective_from = 'infinity')::text from public.business_plans where id = '$D'")" = true ] && [ "$(q "select (public.zella_billing_plan_current('$b')).version")" = 2 ] \
  && [ "$(q "select (public.zella_billing_plan_at('$b', now() + interval '1 minute')).version")" = 2 ] \
  && ok "an applied upgrade makes the draft the plan from now (limits from the next period, as every change)" || bad "applied"
# a downgrade to a draft: scheduled from the period end; released: a draft again
q "update public.billing_plan_changes set status = 'cancelled' where id = '$cid'" > /dev/null
# answers one outbox command by its key (stubbed Stripe): sent_key <key> <stripe id> <unit amount>
sent_key() { local id; id=$(q "select id from public.billing_outbox where idempotency_key = '$1'"); q "select id from public.zella_billing_outbox_claim(1, '$id')" > /dev/null
  q "select public.zella_billing_outbox_result('$id', true, '$2', jsonb_build_object('id', '$2', 'livemode', false, 'unit_amount', $3), null, false, false, (select attempts from public.billing_outbox where id = '$id'))"; }
ask "$own" "$b" '{"price_cents": 19900, "minutes": 300}' "$K3" > /dev/null; sent_key "version_price:$K3" price_PV3 19900 > /dev/null
D3=$(q "select id from public.business_plans where business_id = '$b' and version = 3")
dn=$(q "insert into public.billing_plan_changes (business_id, subscription_id, from_plan_id, to_plan_id, direction, status, reason) select '$b', id, '$D', '$D3', 'down', 'preparing', 'Fewer minutes' from public.subscriptions where business_id = '$b' returning id" | head -1)
q "update public.billing_plan_changes set status = 'scheduled' where id = '$dn'" > /dev/null
[ "$(q "select (q.effective_from = s.current_period_end)::text from public.billing_plan_version_requests q, public.subscriptions s where q.plan_id = '$D3' and s.business_id = '$b'")" = true ] \
  && [ "$(q "select (public.zella_billing_plan_at('$b', now())).version || ',' || (public.zella_billing_plan_at('$b', now() + interval '2 days')).version")" = "2,3" ] \
  && [ "$(q "select (public.zella_billing_plan_current('$b')).version")" = 3 ] && ok "a scheduled downgrade makes the draft the plan from the period end" || bad "scheduled"
q "update public.billing_plan_changes set status = 'cancelled' where id = '$dn'" > /dev/null
[ "$(q "select coalesce(effective_from::text, 'none') from public.billing_plan_version_requests where plan_id = '$D3'")" = none ] && [ "$(q "select (public.zella_billing_plan_current('$b')).version")" = 2 ] \
  && ok "a released downgrade makes it a draft again, and the plan stays version 2" || bad "released"
# Stripe refuses the Price: the request fails, nothing saved
ask "$own" "$b" '{"price_cents": 89900}' "$K4" > /dev/null
OF=$(q "select id from public.billing_outbox where idempotency_key = 'version_price:$K4'"); q "select id from public.zella_billing_outbox_claim(1, '$OF')" > /dev/null
q "select public.zella_billing_outbox_result('$OF', false, null, '{\"type\":\"invalid_request_error\"}', 'No such product', false, false, 1)" > /dev/null
[ "$(q "select status from public.billing_plan_version_requests where id = '$K4'")" = failed ] && [ "$(q "select count(*) from public.business_plans where business_id = '$b'")" = 3 ] \
  && [ "$(q "select count(*) from public.audit_logs where action = 'billing.plan_version_stripe_failed' and entity_id = '$K4'")" = 1 ] && ok "a refused Price fails the request, audited, and saves nothing" || bad "failed price"
# rollback: refused while a draft waits (the old current-plan rule would show it as the plan)
# cross-tenant (TEN-7): a Price command filed under another business can't save a version from this business's request
q "select public.zella_billing_outbox_add('$plain', 'version_price', 'version_price:cross', 'POST', '/v1/prices', '{\"unit_amount\": 59900}'::jsonb, 'plan_version_request', '$K2')" > /dev/null
[[ "$(sent_key version_price:cross price_X 59900 2>&1)" == *BINDING* ]] && [ "$(q "select count(*) from public.business_plans where business_id = '$plain'")" = 1 ] \
  && ok "a Price filed under another business for this business's request is refused (BINDING), nothing saved there" || bad "cross tenant"
# plan versions are never updated (zella_business_plans_immutable): the draft row itself stays infinity
[[ "$(q "update public.business_plans set effective_from = now() where id = '$D'" 2>&1)" == *IMMUTABLE* ]] && ok "the draft version itself is never updated (immutable plan versions)" || bad "immutable"
# rollback: refused once drafts exist (the restored readers would treat a draft as a plain version); zf_cycle above
# rolled back and re-applied with none
[[ "$("${P[@]}" -d "$DB" -f "$RB" 2>&1)" == *ROLLBACK_BLOCKED* ]] && [ "$(fn)" = 1 ] && [ "$(q "select (public.zella_billing_plan_current('$b')).version")" = 2 ] \
  && ok "the rollback refuses while drafts exist, changing nothing" || bad "rollback with drafts"
echo "$fails failed"; [ "$fails" = 0 ]
