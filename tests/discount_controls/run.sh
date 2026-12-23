#!/bin/bash
# Offers and discounts at scale (sql/zella_discount_controls.sql): claims survive past the 14 day hold while payments are
# off, offer edits audited with before and after, generated codes, one code turned off without ending its offer (still
# ignoring case, still 10 wrong tries an hour), who used it, the discount report labeled "not charged", the plan change
# preview carrying the discount and the setup fee difference, and support's audited read with no costs.
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). Fake data only (SEC-4); nothing calls Stripe.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZT_DB:-zpobe_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "${ZPG_HOST:-/var/lib/postgresql/zella-sec}" "${ZPG_PORT:-55433}" "$DB" || exit 1   # its own database: never another server's, never the shared template
. "$REPO/tests/lib/own_state.sh" zella_discount_controls   # applied (sql/MANIFEST): the state before it, then production now
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" $DB ${zown_until:+--until "$zown_until"} || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1"; }
CV=$(q "select version from public.pricing_catalog_versions where is_current" | tail -1)   # the current price list: v11 when the file was applied, production's own today
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_discount_controls.sql"; RB="$REPO/sql/rollback/zella_discount_controls_rollback.sql"
snap() { q "select md5(string_agg(x, '|' order by x)) from (
    select p.oid::regprocedure::text || md5(pg_get_functiondef(p.oid)) || coalesce(array_to_string(p.proacl, ','), '') as x
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'
    union all select column_name from information_schema.columns where table_schema = 'public' and table_name = 'offers'
    union all select tgname from pg_trigger where tgrelid = 'public.offers'::regclass
    union all select 'archive:' || migration || signature from public.zella_function_archive) s"; }

# ---- before the file: a claim past its hold lapses even with payments off (the defect)
U=c9400000-0000-0000-0000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1','owner@ctl.test',now()), ('${U}3','billing@ctl.test',now()), ('${U}4','bizowner@ctl.test',now()),
   ('${U}5','reader@ctl.test',now()), ('${U}6','support@ctl.test',now())" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner'), ('${U}3','billing_admin'), ('${U}5','read_only_admin'), ('${U}6','support_admin')" > /dev/null
q "delete from public.platform_role_permissions where role in ('billing_admin','read_only_admin','support_admin');
   insert into public.platform_role_permissions (role, permission) values ('billing_admin','billing.view'), ('billing_admin','billing.manage'),
     ('read_only_admin','billing.view'), ('support_admin','businesses.view')" > /dev/null
as() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}$1', 'role', 'authenticated', 'aal', '${AAL:-aal2}')::text, true);
  set local role authenticated; $2; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
mk() { q "insert into public.businesses (name, onboarding_status) values ('$1', 'active') returning id" | head -1; }
save() { as 3 "select public.zella_admin_plan_save('$1', '{\"tier\": \"$2\", \"billing_interval\": \"${3:-monthly}\", \"languages\": [\"en\"], \"trial_enabled\": false}', '{}', 'ctl-key-$1-$2') ->> 'result'" > /dev/null; }
BA=$(mk 'Test Ctl Alpha'); BB=$(mk 'Test Ctl Beta'); BC=$(mk 'Test Ctl Gamma'); BD=$(mk 'Test Ctl Delta')
for b in "$BA" "$BB" "$BC" "$BD"; do save "$b" core; done
q "insert into public.business_members (business_id, user_id, role, status) values ('$BA','${U}4','owner','active'), ('$BB','${U}4','owner','active')" > /dev/null
OF=$(q "insert into public.offers (name, status, discount_kind, percent_off_bp, starts_at, ends_at, channels, max_per_business, code)
        values ('Fake spring', 'active', 'percent', 1000, now() - interval '1 day', now() + interval '30 days', array['dashboard','sales'], 1, 'SPRING10') returning id" | head -1)
claim() { as 4 "select public.zella_offer_claim('$1', null, '$2', 'ctl-claim-$3') ->> '${4:-ok}'"; }
R0=$(claim "$BA" spring10 a0 redemption_id)
q "update public.offer_redemptions set hold_until = now() - interval '1 day', created_at = now() - interval '15 days' where id = '$R0'" > /dev/null
q "select public.zella_offers_tick('manual')" > /dev/null
if ! zown_now; then
[ "$(q "select status from public.offer_redemptions where id = '$R0'")" = lapsed ] && ok "before the file a claim lapses after 14 days with payments off (the defect)" || bad "defect not reproduced"
fi
q "delete from public.offer_events where detail ->> 'redemption_id' = '$R0'; delete from public.offer_redemptions where id = '$R0'" > /dev/null

BEFORE=$(snap)
if ! zown_now; then
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
AFTER=$(snap)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(snap)" = "$AFTER" ] && ok "applies again with no change (DB-2)" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(snap)" = "$BEFORE" ] && ok "rollback restores both functions, the columns and the trigger exactly (DB-4)" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(snap)" = "$BEFORE" ] && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(snap)" = "$AFTER" ] && ok "applies again after the rollback, to the same state" || bad "re-apply"
fi

# today every discount waits for the owner's or partner's answer (approval_above_bp 0, sql/zella_plan_step_guard.sql):
# approve <business> answers the ones waiting, as the owner
approve() { local id; for id in $(q "select id from public.discount_approvals where business_id = '$1' and status = 'pending'"); do
  [ "$(as 1 "select public.zella_admin_discount_decide('$id', 'approve', 'Fake approval') ->> 'status'")" = approved ] || bad "approving $id"; done; }
waiting() { q "select count(*) from public.discount_approvals where business_id = '$1' and status = 'pending'"; }

# ---- 1. claims survive while payments are off
R1=$(claim "$BA" SPRING10 a1 redemption_id)
zown_now && approve "$BA"   # an unapproved claim is cancelled when its approval request runs out; an approved one is kept
q "update public.offer_redemptions set hold_until = now() - interval '1 day', created_at = now() - interval '20 days' where id = '$R1'" > /dev/null
q "select public.zella_offers_tick('manual')" > /dev/null
[ "$(q "select status from public.offer_redemptions where id = '$R1'")" = pending ] && ok "payments off: a claim 20 days old is still pending (no quiet expiry)" || bad "lapsed with payments off"
q "insert into public.platform_settings (key, value) values ('payments_live', 'true') on conflict (key) do update set value = 'true'" > /dev/null
q "select public.zella_offers_tick('manual')" > /dev/null
[ "$(q "select status from public.offer_redemptions where id = '$R1'")" = pending ] && ok "payments on but no plan invoice since the claim: still pending" || bad "lapsed without an invoice"
q "insert into public.payments (business_id, amount, amount_minor, currency, status, provider, external_payment_id, paid_at, metadata)
   values ('$BA', 10, 1000, 'usd', 'succeeded', 'stripe', 'pi_test_ctl_a', now() - interval '1 day', '{\"billing_reason\": \"subscription_cycle\"}')" > /dev/null
q "select public.zella_offers_tick('manual')" > /dev/null
[ "$(q "select status from public.offer_redemptions where id = '$R1'")" = lapsed ] && ok "a plan invoice paid without it during the hold: then it lapses" || bad "no lapse after invoice"
q "update public.platform_settings set value = 'false' where key = 'payments_live'" > /dev/null
[ "$(q "select count(*) from public.offer_job_runs where status in ('succeeded','partial')")" -ge 3 ] && ok "the job still runs and records each run" || bad "job runs"

# ---- 2. offer edits audited with before and after
q "update public.offers set ends_at = ends_at + interval '7 days', max_redemptions = 500 where id = '$OF'" > /dev/null
[ "$(q "select (old_data ? 'ends_at') and (new_data ? 'ends_at') and old_data ->> 'max_redemptions' is null and new_data ->> 'max_redemptions' = '500'
          from public.audit_logs where action = 'offer.terms_changed' and entity_id = '$OF' order by created_at desc limit 1")" = t ] \
  && ok "an offer edit is audited with every changed term, before and after" || bad "terms audit"
q "update public.offers set updated_at = now() where id = '$OF'" > /dev/null
[ "$(q "select count(*) from public.audit_logs where action = 'offer.terms_changed' and entity_id = '$OF'")" = 1 ] && ok "a change that touches no term writes nothing" || bad "noise audit"

# ---- 3. coupon codes
OD=$(q "insert into public.offers (name, status, discount_kind, percent_off_bp, channels) values ('Fake draft code', 'draft', 'percent', 500, array['dashboard']) returning id" | head -1)
[ "$(as 3 "select public.zella_admin_offer_code_generate('$OD')")" = OWNER_ONLY ] && ok "only the owner generates a code" || bad "billing generate"
CODE=$(as 1 "select public.zella_admin_offer_code_generate('$OD') ->> 'code'")
grep -qE '^[ABCDEFGHJKMNPQRSTUVWXYZ2-9]{10}$' <<< "$CODE" && ok "a generated code: 10 readable characters, no look-alikes ($CODE)" || bad "code: $CODE"
[ "$(as 1 "select public.zella_admin_offer_code_generate('$OF')")" = NOT_DRAFT ] && ok "a live offer's code isn't replaced" || bad "live generate"
[ "$(q "select count(distinct public.zella_offer_code_new()) from generate_series(1, 300)")" = 300 ] && ok "300 generated codes, all different" || bad "uniqueness"
[ "$(as 3 "select public.zella_admin_offer_code_switch('$OF', false, 'no')")" = NOTE_REQUIRED ] && ok "turning a code off needs a reason" || bad "note"
[ "$(as 3 "select public.zella_admin_offer_code_switch('$OF', false, 'Fake: shared on a forum') ->> 'code_enabled'")" = false ] && ok "a billing admin turns a leaked code off" || bad "disable"
[ "$(q "select status from public.offers where id = '$OF'")" = active ] && ok "the offer itself stays active" || bad "offer ended"
CE() { as 5 "select (public.zella_offer_detail('$OF') #>> '{offer,code_enabled}') || ':' || (select o ->> 'code_enabled' from jsonb_array_elements(public.zella_offers_list() -> 'offers') o where o ->> 'id' = '$OF')"; }
[ "$(CE)" = "false:false" ] && ok "the offer list and the offer detail both say the code is off (code_enabled false)" || bad "code_enabled off: $(CE)"
[ "$(claim "$BB" spring10 b1 reason)" = not_found ] && ok "the code turned off answers 'not valid', like an unknown code" || bad "disabled code claim"
[ "$(q "select count(*) from public.audit_logs where action = 'offer.code_disabled' and entity_id = '$OF'")" = 1 ] && ok "turning it off is audited" || bad "disable audit"
[ "$(as 3 "select public.zella_admin_offer_code_switch('$OF', true, null)")" = OWNER_ONLY ] && ok "only the owner turns it back on" || bad "billing enable"
as 1 "select public.zella_admin_offer_code_switch('$OF', true, null)" > /dev/null
[ "$(claim "$BB" sPrInG10 b2)" = true ] && ok "back on, the code still matches ignoring case" || bad "case"
[ "$(CE)" = "true:true" ] && ok "back on, both reads say code_enabled true" || bad "code_enabled on: $(CE)"
for i in $(seq 1 10); do as 4 "select public.zella_offer_check_code('$BB', 'WRONG$i')" > /dev/null; done
[ "$(as 4 "select public.zella_offer_check_code('$BB', 'SPRING10') ->> 'reason'")" = too_many_attempts ] && ok "still 10 wrong tries an hour" || bad "tries"
PG=$(as 5 "select public.zella_admin_offer_claims_page('{\"offer_id\": \"$OF\"}')")
echo "$PG" | python3 -c "
import json,sys; r=json.load(sys.stdin)
assert r['total']==2 and r['totals']['lapsed']==1 and r['totals']['pending']==1 and r['totals']['by_code']==2, r['totals']
row=[x for x in r['rows'] if x['status']=='pending'][0]
assert row['business_name']=='Test Ctl Beta' and row['claimed_by']['email']=='bizowner@ctl.test' and row['charged'] is False and row['source']=='code'
" && ok "who used it: business, who claimed, by code, not charged; totals by state" || bad "claims page: $PG"
[ "$(as 5 "select public.zella_admin_offer_claims_page('{\"offer_id\": \"$OF\", \"size\": 25, \"page\": 7}') ->> 'page'")" = 0 ] && ok "claims page: a page past the end is the last" || bad "claims paging"
[ "$(as 6 "select public.zella_admin_offer_claims_page('{\"offer_id\": \"$OF\"}')")" = NOT_ALLOWED ] && ok "wrong role: no billing.view, no claims list" || bad "support claims"

if zown_now; then
  [ "$(waiting "$BB")" = 1 ] && ok "today a claimed offer waits for approval first" || bad "claim not waiting"
  approve "$BB"
fi

# ---- 4. the discount report
as 3 "select public.zella_admin_plan_discount_set('$BC', 1000, 'ctl-disc-c')" > /dev/null
as 3 "select public.zella_admin_plan_discount_set('$BD', 2000, 'ctl-disc-d')" > /dev/null
if zown_now; then
  [ "$(waiting "$BC")" = 1 ] && ok "today a 10% setup discount waits for approval too" || bad "10% not waiting"
  approve "$BC"
fi
RP=$(as 5 "select public.zella_admin_discount_report()")
echo "$RP" | python3 -c "
import json,sys; r=json.load(sys.stdin)
assert r['businesses_with_discount']==2 and r['setup_discounts']==1 and r['offers']==1 and r['waiting_for_approval']==1, r
assert r['monthly_value_at_list']['amount_minor']==2390+2390 and r['charged'] is False and r['payments']=='off' and 'Not charged' in r['label'], r
" && ok "report: 2 businesses with a discount (1 setup, 1 offer), 1 waiting, 4780 a month at list price, labeled not charged" || bad "report: $RP"

# ---- 5. plan change preview carries the discount; setup fee difference
PV=$(as 5 "select public.zella_admin_plan_change_preview('$BC', 'nova', 'monthly')")
echo "$PV" | python3 -c "
import json,sys; r=json.load(sys.stdin)
assert r['direction']=='upgrade' and r['new']['list_minor']==49900 and r['new']['discount_minor']==4990 and r['new']['amount_minor']==44910 and r['new']['discount_source']=='setup', r
assert r['setup_fee_difference']['amount_minor']==34900-19900 and r['setup_fee_difference']['discounted'] is False and r['charged_by_stripe'] is False, r
" && ok "upgrade Core to Nova keeps the 10% setup discount (49900 -> 44910) and shows the setup fee difference (15000, never discounted)" || bad "preview: $PV"
[ "$(as 5 "select public.zella_admin_plan_change_preview('$BB', 'apex', 'monthly') #>> '{new,discount_source}'")" = offer ] \
  && [ "$(as 5 "select public.zella_admin_plan_change_preview('$BB', 'apex', 'monthly') #>> '{new,amount_minor}'")" = 98910 ] && ok "a running 10% offer carries to the new plan (109900 -> 98910)" || bad "offer carry"
[ "$(as 5 "select public.zella_admin_plan_change_preview('$BB', 'nova', 'yearly') #>> '{new,discount_not_carried}'")" = not_on_yearly_plans ] && ok "moving to yearly: the offer isn't carried (the yearly rule)" || bad "yearly carry"
[ "$(as 5 "select public.zella_admin_plan_change_preview('$BC', 'core', 'monthly') #>> '{setup_fee_difference,amount_minor}'")" = 0 ] && ok "no setup fee difference on the same or a lower plan" || bad "no difference"
[ "$(as 5 "select public.zella_admin_plan_change_preview('$BC', 'custom', 'monthly')")" = CUSTOM_IS_QUOTED ] && ok "Custom is quoted, not previewed" || bad "custom"
[ "$(as 5 "select public.zella_admin_plan_change_preview('$BD', 'nova', 'monthly') #>> '{new,discount_minor}'")" = 0 ] && ok "a setup discount still waiting for approval isn't carried as if approved" || bad "waiting carry"
[ "$(as 4 "select public.zella_admin_plan_change_preview('$BA', 'nova', 'monthly')")" = NOT_ALLOWED ] && ok "cross-business: a business owner can't preview" || bad "member preview"

# ---- 6. support's read-only view
SV=$(as 6 "select public.zella_admin_business_billing_view('$BB')")
echo "$SV" | python3 -c "
import json,sys; r=json.load(sys.stdin)
s=json.dumps(r)
assert 'margin' not in s and 'cost' not in s and 'estimate' not in s, 'cost leaked'
assert r['plan']['tier']=='core' and r['plan']['catalog_version']=='$CV' and r['price']['amount_minor']==21510
assert r['claims'][0]['status']=='pending' and 'Payments are off' in r['claims'][0]['in_words'] and len(r['price_history'])==1
" && ok "support sees plan, price list version, the fee after the discount, claims in words and history; no cost or margin" || bad "support view: $SV"
[ "$(q "select count(*) from public.audit_logs where action = 'support.billing_viewed' and business_id = '$BB' and user_id = '${U}6'")" = 1 ] && ok "every support read is audited" || bad "support audit"
# claims in words come from payment evidence, not the status alone: a claim confirmed by a payment that didn't carry it (or
# by none) and one that lapsed with no plan invoice in its hold are shown as recorded, never as taken off or skipped
BH=$(mk 'Test Ctl History'); RHE=$(q "select gen_random_uuid()")
PK=$(q "insert into public.payments (business_id, amount, amount_minor, currency, status, provider, external_payment_id, paid_at, metadata)
        values ('$BH', 10, 1000, 'usd', 'succeeded', 'stripe', 'pi_test_ctl_pack', now() - interval '2 days', '{\"kind\": \"pack\"}') returning id" | head -1)
q "insert into public.offer_redemptions (id, offer_id, business_id, status, source, idempotency_key, terms, payment_id, discount_cents, confirmed_at, ended_at, created_at) values
   (gen_random_uuid(), '$OF', '$BH', 'confirmed', 'admin', 'ctl-hist-pack', '{}', '$PK', null, now() - interval '2 days', null, now() - interval '3 days'),
   (gen_random_uuid(), '$OF', '$BH', 'lapsed', 'admin', 'ctl-hist-lapsed', '{}', null, null, null, now() - interval '20 days', now() - interval '40 days'),
   ('$RHE', '$OF', '$BH', 'confirmed', 'admin', 'ctl-hist-carried', '{}', null, 2390, now() - interval '1 day', null, now() - interval '2 days')" > /dev/null
PE=$(q "insert into public.payments (business_id, amount, amount_minor, currency, status, provider, external_payment_id, paid_at, metadata)
        values ('$BH', 215, 21510, 'usd', 'succeeded', 'stripe', 'pi_test_ctl_plan', now() - interval '1 day',
                '{\"billing_reason\": \"subscription_cycle\", \"stripe_invoice\": \"in_test_ctl\", \"offer_redemption_id\": \"$RHE\", \"discount_minor\": 2390}') returning id" | head -1)
q "update public.offer_redemptions set payment_id = '$PE' where id = '$RHE'" > /dev/null
HV=$(as 6 "select public.zella_admin_business_billing_view('$BH')")
WPACK=$(echo "$HV" | jq -r '[.claims[] | select(.status == "confirmed")] | sort_by(.claimed_at) | .[0].in_words' 2>/dev/null)
WCARRIED=$(echo "$HV" | jq -r '[.claims[] | select(.status == "confirmed")] | sort_by(.claimed_at) | .[1].in_words' 2>/dev/null)
WLAPSED=$(echo "$HV" | jq -r '.claims[] | select(.status == "lapsed") | .in_words' 2>/dev/null)
[ "$WCARRIED" = "Taken off a plan invoice." ] && [ "$WPACK" = "Marked as used. No plan invoice on record shows it taken off." ] \
  && ok "a confirmed claim is 'taken off a plan invoice' only when that invoice carried it; otherwise it is shown as recorded" || bad "confirmed words: $WCARRIED / $WPACK"
[ "$WLAPSED" = "Ended: its hold ran out." ] && ok "a claim that lapsed with no plan invoice paid in its hold isn't said to have been skipped by one" || bad "lapsed words: $WLAPSED"
# a plan invoice paid after the hold ended (before the claim was marked lapsed) didn't skip it: still "its hold ran out"
BH2=$(mk 'Test Ctl History Two')
q "insert into public.offer_redemptions (offer_id, business_id, status, source, idempotency_key, terms, hold_until, ended_at, created_at) values
   ('$OF', '$BH2', 'lapsed', 'admin', 'ctl-hist-late', '{}', now() - interval '20 days', now() - interval '5 days', now() - interval '34 days')" > /dev/null
q "insert into public.payments (business_id, amount, amount_minor, currency, status, provider, external_payment_id, paid_at, metadata)
   values ('$BH2', 239, 23900, 'usd', 'succeeded', 'stripe', 'pi_test_ctl_late', now() - interval '10 days', '{\"billing_reason\": \"subscription_cycle\"}')" > /dev/null
WLATE=$(as 6 "select public.zella_admin_business_billing_view('$BH2')" | jq -r '.claims[] | select(.status == "lapsed") | .in_words' 2>/dev/null)
[ "$WLATE" = "Ended: its hold ran out." ] && ok "a plan invoice paid after the hold ended isn't said to have been paid during it" || bad "late invoice words: $WLATE"
[ "$(as 4 "select public.zella_admin_business_billing_view('$BB')")" = NOT_ALLOWED ] && ok "a business's own owner can't use support's read" || bad "member support"
[ "$(AAL=aal1 as 6 "select public.zella_admin_business_billing_view('$BB')")" = MFA_REQUIRED ] && ok "support needs a two step sign in" || bad "support mfa"

# ---- the version guard checks every function this file makes: a changed one is refused before any write (DB-3)
KEEP=$(mktemp); q "select pg_get_functiondef('public.zella_admin_offer_code_switch(uuid,boolean,text)'::regprocedure) || ';'" > "$KEEP"
q "create or replace function public.zella_admin_offer_code_switch(p_offer_id uuid, p_enabled boolean, p_note text default null) returns jsonb language sql as \$\$ select '{}'::jsonb \$\$" > /dev/null
G1=$(snap)
if ! zown_now; then
out=$("${P[@]}" -f "$F" 2>&1); grep -q VERSION_MISMATCH <<< "$out" && [ "$(snap)" = "$G1" ] && [[ "$G1" =~ ^[0-9a-f]{32}$ ]] \
  && ok "a re-run refuses a changed zella_admin_offer_code_switch (VERSION_MISMATCH) and changes nothing" || bad "owned guard: $(echo "$out" | grep -m1 ERROR)"
out=$("${P[@]}" -f "$RB" 2>&1); grep -q ROLLBACK_DRIFT <<< "$out" && [ "$(snap)" = "$G1" ] && ok "the rollback refuses it too (ROLLBACK_DRIFT)" || bad "owned rollback guard: $(echo "$out" | grep -m1 ERROR)"
"${P[@]}" -f "$KEEP" > /dev/null && rm -f "$KEEP"   # this file's own definition again, for the checks below
# ---- the rollback keeps a turned-off code's record
as 3 "select public.zella_admin_offer_code_switch('$OF', false, 'Fake: leaked again')" > /dev/null
out=$("${P[@]}" -f "$RB" 2>&1); grep -q ROLLBACK_WOULD_LOSE_DATA <<< "$out" && ok "the rollback refuses while a code is turned off" || bad "rollback with data: $out"
fi

echo "$passes passed, $fails failed"
[ "$fails" = 0 ]
