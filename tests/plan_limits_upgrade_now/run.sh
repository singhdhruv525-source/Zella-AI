#!/usr/bin/env bash
# sql/zella_plan_limits_upgrade_now.sql on an ISOLATED copy of production's schema (never production). Test data only.
# Owner decision (13 Dec 2026, D-290, CodeAnt thread 4905926826): once a paid upgrade takes effect, the seat, phone
# number and location limits are the new plan's at once; downgrades keep their period-end timing. Before the file: the
# old plan's limits stay until renewal. Then: apply cycle; after a paid Nova to Apex upgrade the three limits are Apex's;
# before payment, for a downgrade and for a cancelled change they are unchanged; another business is unaffected; the
# answer keeps its exact shape.
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
. "$REPO/tests/lib/own_state.sh" zella_plan_limits_upgrade_now   # applied (sql/MANIFEST): the state before it, then production now
. "$HERE/../owner_plan_change/lib.sh"
OPC_DB=${OPC_DB:-zopc_t_limits_$$}
opc_build "$OPC_DB"
q "update public.platform_settings set value = 'true' where key = 'payments_live'" > /dev/null
lim() { q "select (l ->> 'team_members') || ',' || (l ->> 'phone_numbers') || ',' || (l ->> 'locations') from public.zella_plan_limits('$1') l"; }
keys() { q "select string_agg(k, ',' order by k) from jsonb_object_keys(public.zella_plan_limits('$1')) k"; }
apexv() { q "select (x ->> 'team_seats') || ',' || (x ->> 'phone_numbers') || ',' || (x ->> 'locations') from (select public.zella_plan_evaluate_internal(jsonb_build_object('tier', 'apex', 'billing_interval', 'monthly', 'languages', '[\"en\"]'::jsonb, 'contact_limits', '{}'::jsonb, 'catalog_version', (select version from public.pricing_catalog_versions where is_current))) -> 'values' x) t"; }
# a paid upgrade: start, the change's Price, Stripe's preview, the owner confirms, invoice.paid at the preview
paid_up() { # business n owner -> change id
  local c; c=$(q "select public.zella_plan_change_begin('$1', 'apex', 'owner', 'Owner chose it in Settings', '$3') ->> 'change_id'")
  zf_sent "$1" "price_$2A" "{\"unit_amount\":$(opc_price apex)}" > /dev/null; zf_sent "$1" "upcoming_$2" '{"total":36774}' > /dev/null
  as_user "$3" aal2 "select public.zella_owner_plan_change_confirm('$1', '$c')" > /dev/null
  zf_apply "evt_$2" invoice.paid "$(opc_inv "in_$2" 36774 "$2" "price_$2A")" > /dev/null
  q "select pg_sleep(1.1)" > /dev/null   # the new plan's version starts on a whole second, up to one second from now
  echo "$c"
}
A=$(apexv)

# ---- before the file: the old plan's limits stay after a paid upgrade (the reported gap) ----------------------------
read -r b0 v0 <<< "$(opc_biz "Limits Before" LB)"; u0=$(owner_of "$b0"); n0=$(lim "$b0"); shape=$(keys "$b0")
c0=$(paid_up "$b0" LB "$u0")
if ! zown_now; then
[ "$(q "select status from public.billing_plan_changes where id = '$c0'")" = "applied" ] && [ "$(lim "$b0")" = "$n0" ] \
  && ok "before: a paid upgrade leaves seats, numbers and locations on the old plan until renewal ($n0)" || bad "before: $(lim "$b0") vs $n0"

zf_cycle zella_plan_limits_upgrade_now zella_plan_limits_upgrade_now_rollback 'public.zella_plan_limits(uuid)'
fi

# ---- after: a paid upgrade raises them at once ------------------------------------------------------------------------
[ "$(lim "$b0")" = "$A" ] && ok "after a paid Nova to Apex upgrade: seats, numbers and locations are Apex's ($A)" || bad "after paid: $(lim "$b0") vs $A"
[ "$(keys "$b0")" = "$shape" ] && ok "the answer keeps its exact shape (same keys)" || bad "shape: $(keys "$b0")"
[ "$(q "select (l ->> 'voice_minutes') from public.zella_plan_limits('$b0') l")" = "$(q "select minutes from public.business_plans where id = '$v0'")" ] \
  && ok "minutes stay the period's (the upgrade's extra minutes are granted as prorated allowance)" || bad "minutes"
# not paid yet: unchanged
read -r b1 v1 <<< "$(opc_biz "Limits Waiting" LW)"; u1=$(owner_of "$b1"); n1=$(lim "$b1")
c1=$(q "select public.zella_plan_change_begin('$b1', 'apex', 'owner', 'Owner chose it in Settings', '$u1') ->> 'change_id'")
zf_sent "$b1" price_LWA "{\"unit_amount\":$(opc_price apex)}" > /dev/null; zf_sent "$b1" upcoming_LW '{"total":36774}' > /dev/null
as_user "$u1" aal2 "select public.zella_owner_plan_change_confirm('$b1', '$c1')" > /dev/null
[ "$(lim "$b1")" = "$n1" ] && ok "confirmed but not paid: unchanged ($n1)" || bad "unpaid: $(lim "$b1")"
# cancelled: unchanged
read -r b2 v2 <<< "$(opc_biz "Limits Cancelled" LC)"; u2=$(owner_of "$b2"); n2=$(lim "$b2")
c2=$(q "select public.zella_plan_change_begin('$b2', 'apex', 'owner', 'Owner chose it in Settings', '$u2') ->> 'change_id'")
q "select public.zella_plan_change_cancel_preparing('$c2', '$u2', 'owner', null)" > /dev/null
[ "$(lim "$b2")" = "$n2" ] && ok "a cancelled change: unchanged" || bad "cancelled: $(lim "$b2")"
# downgrade scheduled: unchanged until the period end
read -r b3 v3 <<< "$(opc_biz "Limits Down" LD)"; u3=$(owner_of "$b3"); n3=$(lim "$b3")
c3=$(q "select public.zella_plan_change_begin('$b3', 'core', 'owner', 'Owner chose it in Settings', '$u3') ->> 'change_id'")
zf_sent "$b3" price_LDC "{\"unit_amount\":$(opc_price core)}" > /dev/null; zf_sent "$b3" sub_sched_LD "$(opc_sched price_LD)" > /dev/null; zf_sent "$b3" sub_sched_LD > /dev/null
[ "$(q "select status from public.billing_plan_changes where id = '$c3'")" = "scheduled" ] && [ "$(lim "$b3")" = "$n3" ] \
  && ok "a scheduled downgrade: unchanged now; it keeps its period-end timing" || bad "downgrade: $(lim "$b3") $(q "select status from public.billing_plan_changes where id = '$c3'")"
# another business: unaffected by this one's upgrade
read -r b4 v4 <<< "$(opc_biz "Limits Other" LO)"; u4=$(owner_of "$b4"); n4=$(lim "$b4")
paid_up "$b1" LW2 "$u1" > /dev/null 2>&1 || true
[ "$(lim "$b4")" = "$n4" ] && ok "another business is unaffected" || bad "other business: $(lim "$b4")"
# a version saved by an admin (no Stripe change) keeps the period-start rule
read -r b5 v5 <<< "$(opc_biz "Limits Admin Saved" LA)"; n5=$(lim "$b5")
q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, setup_fee_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, idempotency_key, values_hash)
   values ('$b5', 2, 'apex', 'monthly', $(opc_price apex), 0, 1750, 1750, 5000, 1000, 3, 3, array['en'], 'limits-admin-2', 'x')" > /dev/null
[ "$(lim "$b5")" = "$n5" ] && ok "a version saved without a paid upgrade keeps the period-start rule" || bad "admin saved: $(lim "$b5")"
if ! zown_now; then
out=$("${P[@]}" -d "$DB" -f "$ZF_REPO/sql/rollback/zella_plan_change_on_effect_rollback.sql" 2>&1)
[[ "$out" == *ROLLBACK_ORDER* ]] && [ "$(lim "$b0")" = "$A" ] && ok "the plan change rollback refuses while this file is applied (order kept)" || bad "order: $(echo "$out" | grep -m1 ERROR)"
out=$("${P[@]}" -d "$DB" -f "$ZF_REPO/sql/rollback/zella_plan_limits_upgrade_now_rollback.sql" 2>&1)
[ -z "$(echo "$out" | grep ERROR)" ] && [ "$(lim "$b0")" = "$n0" ] && ok "the rollback (no data of its own) restores the period-start rule" || bad "rollback with data: $(echo "$out" | grep -m1 ERROR)"
fi

echo "$fails failed"; [ "$fails" = 0 ]
