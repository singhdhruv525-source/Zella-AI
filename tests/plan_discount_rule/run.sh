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
DB=${ZT_DB:-zpobe_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "${ZPG_HOST:-/var/lib/postgresql/zella-sec}" "${ZPG_PORT:-55433}" "$DB" || exit 1   # its own database: never another server's, never the shared template
. "$REPO/tests/lib/own_state.sh" zella_plan_discount_rule   # applied (sql/MANIFEST): the state before it, then production now
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" $DB ${zown_until:+--until "$zown_until"} || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1"; }
CV=$(q "select version from public.pricing_catalog_versions where is_current" | tail -1)   # the current price list: v11 when the file was applied, production's own today
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_plan_discount_rule.sql"; RB="$REPO/sql/rollback/zella_plan_discount_rule_rollback.sql"
snap() { q "select md5(string_agg(x, '|' order by x)) from (
    select p.oid::regprocedure::text || md5(pg_get_functiondef(p.oid)) || coalesce(array_to_string(p.proacl, ','), '') as x
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'
    union all select relname from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and relkind = 'r'
    union all select 'archive:' || migration || signature from public.zella_function_archive) s" || echo "snapshot-failed-$RANDOM$RANDOM"; }
# a failed snapshot never compares equal to anything (the random tail), and the baseline ones must be digests
digest() { [[ "$1" =~ ^[0-9a-f]{32}$ ]]; }
# waits (at most 10 s) until the background session named $1 is inside its transaction, sleeping
bgwait() { local i; for i in $(seq 1 100); do
  [ "$(q "select count(*) from pg_stat_activity where application_name = '$1' and wait_event = 'PgSleep'")" = 1 ] && return 0; sleep 0.1; done; return 1; }

BEFORE=$(snap)
if ! zown_now; then
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
AFTER=$(snap)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(snap)" = "$AFTER" ] && ok "applies again with no change (DB-2)" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(snap)" = "$BEFORE" ] && ok "rollback restores everything exactly: functions, grants, tables, archive (DB-4)" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(snap)" = "$BEFORE" ] && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(snap)" = "$AFTER" ] && ok "applies again after the rollback, to the same state" || bad "re-apply"
digest "$BEFORE" && digest "$AFTER" && [ "$BEFORE" != "$AFTER" ] && ok "the schema snapshots are real digests" || bad "snapshot failed: $BEFORE / $AFTER"
# a function this file owns that changed after it was applied is never overwritten by a re-run, nor dropped by the rollback
DRIFT=$(mktemp); cat > "$DRIFT" <<'SQL'
do $$ begin execute replace(pg_get_functiondef('public.zella_admin_discount_decide(uuid,text,text)'::regprocedure),
  E'AS $function$\n', E'AS $function$\n-- changed after the migration\n'); end $$;
SQL
"${P[@]}" -f "$DRIFT" > /dev/null 2>&1 || bad "drift setup"
DR_APPLY=$("${P[@]}" -f "$F" 2>&1 | grep -c VERSION_MISMATCH); DR_RB=$("${P[@]}" -f "$RB" 2>&1 | grep -c ROLLBACK_DRIFT)
[ "$DR_APPLY" = 1 ] && [ "$DR_RB" = 1 ] && [ "$(q "select position('changed after the migration' in pg_get_functiondef('public.zella_admin_discount_decide(uuid,text,text)'::regprocedure)) > 0")" = t ] \
  && ok "a changed owned function: the re-run refuses (VERSION_MISMATCH), the rollback refuses (ROLLBACK_DRIFT), and it is kept" || bad "owned drift: apply=$DR_APPLY rollback=$DR_RB"
cat > "$DRIFT" <<'SQL'
do $$ begin execute replace(pg_get_functiondef('public.zella_admin_discount_decide(uuid,text,text)'::regprocedure), E'-- changed after the migration\n', ''); end $$;
SQL
"${P[@]}" -f "$DRIFT" > /dev/null 2>&1; rm -f "$DRIFT"
[ "$(snap)" = "$AFTER" ] && ok "(the drifted function put back)" || bad "drift restore"
# the rollback locks the approval and grant tables before it checks them: a grant committed while it runs blocks it (DB-4)
q "insert into auth.users (id, email, invited_at) values ('c9100000-0000-0000-0000-000000000009', 'race@disc.test', now());
   insert into public.platform_admins (user_id, role) values ('c9100000-0000-0000-0000-000000000009', 'billing_admin')" > /dev/null
( PGAPPNAME=zt_pdr_rb "${P[@]}" -c "begin; insert into public.platform_admin_grants (user_id, grant_key, granted_by)
    values ('c9100000-0000-0000-0000-000000000009', 'approvals.decide', 'c9100000-0000-0000-0000-000000000009'); select pg_sleep(3); commit;" > /dev/null 2>&1 ) & BG=$!
bgwait zt_pdr_rb || bad "rollback race setup: the background save never started"
RACE=$("${P[@]}" -f "$RB" 2>&1 | grep -c ROLLBACK_WOULD_LOSE_DATA); wait $BG
[ "$RACE" = 1 ] && [ "$(q "select count(*) from public.platform_admin_grants where user_id = 'c9100000-0000-0000-0000-000000000009'")" = 1 ] \
  && ok "a grant committed while the rollback runs blocks it (table lock); the grant is kept" || bad "rollback race: blocked=$RACE"
fi
q "delete from public.platform_admins where user_id = 'c9100000-0000-0000-0000-000000000009'" > /dev/null

# people: 1 Zella Voice owner, 3 billing admin (view + manage), 4 owner of business A, 5 read only admin (billing.view),
# 6 support admin (no billing)
U=c9100000-0000-0000-0000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1','owner@disc.test',now()), ('${U}3','billing@disc.test',now()),
   ('${U}4','bizowner@disc.test',now()), ('${U}5','reader@disc.test',now()), ('${U}6','support@disc.test',now()), ('${U}7','approver@disc.test',now())" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner'), ('${U}3','billing_admin'), ('${U}5','read_only_admin'), ('${U}6','support_admin'), ('${U}7','billing_admin')" > /dev/null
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

# today a discount of any size waits for the owner or partner first (approval_above_bp 0, sql/zella_plan_step_guard.sql): on production now
# first_waits <business> <price now> says so and approves it, as the owner; before that file there is nothing waiting
first_waits() { zown_now || return 0
  [ -n "$(appr "$1")" ] && [ "$(eff "$1" amount_minor)" = "$2" ] && ok "production now: ${3:-10%} waits for approval too, the price stays $2" || bad "production now: ${3:-10%} didn't wait: $(eff "$1" amount_minor)"
  [ "$(as 1 "select public.zella_admin_discount_decide('$(appr "$1")', 'approve', null) ->> 'status'")" = approved ] || bad "approving ${3:-10%}"; }

# ---- rounding and the setup discount up to 10% applies at once (P3, O2)
S1=$(set_disc 3 "$BA" 1000 a1); first_waits "$BA" 49900
[ "$S1" = saved ] && [ "$(eff "$BA" amount_minor)" = 44910 ] && [ "$(eff "$BA" discount_minor)" = 4990 ] \
  && ok "10% entered by a billing admin applies$(zown_now && echo " once approved" || echo " at once"): 49900 -> 44910" || bad "10%: $(eff "$BA" amount_minor)"
[ "$(eff "$BA" applied)" = setup ] && [ "$(eff "$BA" applies_to)" = plan_fee ] && [ "$(eff "$BA" setup_fee,amount_minor)" = 34900 ] \
  && [ "$(eff "$BA" charged_by_stripe)" = false ] && ok "plan fee only: the setup fee is never discounted, and nothing reaches Stripe" || bad "breakdown"
[ "$(q "select public.zella_plan_fee_after_discount(49900, 3333)")" = 33268 ] && ok "one rounding rule: 33.33% of 49900 leaves 33268 (half up, whole cents)" || bad "rounding"

# ---- above 10%: waits for the owner (O2)
[ "$(set_disc 3 "$BB" 1500 b1)" = saved ] && [ "$(eff "$BB" amount_minor)" = 49900 ] && [ "$(eff "$BB" pending_setup_discount,percent_bp)" = 1500 ] \
  && ok "15% entered by a billing admin waits: the price stays 49900 until approved" || bad "15% pending: $(eff "$BB" amount_minor)"
[ "$(as 3 "select public.zella_admin_plan_pricing('$BB') #>> '{discount}'")" = "" ] && ok "P3's own read doesn't show the waiting discount as in force" || bad "plan_pricing shows the pending discount"
[ "$(q "select count(*) from public.audit_logs where action = 'billing.discount_approval_requested' and business_id = '$BB' and new_data ->> 'status' = 'pending'")" = 1 ] \
  && ok "the request is audited" || bad "request audit"
[ "$(q "select count(*) from public.platform_alerts where business_id = '$BB' and kind = 'discount_approval_needed'")" -ge 1 ] && ok "the owner is alerted" || bad "alert"
AP=$(appr "$BB")
[ "$(as 3 "select public.zella_admin_discount_decide('$AP', 'approve', null)")" = APPROVER_ONLY ] && ok "a plain admin can't approve (APPROVER_ONLY)" || bad "billing admin approved"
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
# R1: approvers the owner grants; nobody approves their own request, not even the owner
[ "$(as 3 "select public.zella_admin_approver_grant('${U}7', true, null)")" = OWNER_ONLY ] && ok "R1: only the owner grants approvals.decide" || bad "billing grant"
[ "$(as 1 "select public.zella_admin_approver_grant('${U}7', true, 'Fake: finance lead') ->> 'result'")" = saved ] \
  && [ "$(q "select count(*) from public.audit_logs where action = 'admins.approver_granted' and entity_id = '${U}7' and user_id = '${U}1' and old_data ->> 'approver' = 'false'")" = 1 ] \
  && ok "R1: the owner grants an admin the right to approve, audited before and after" || bad "grant"
APS() { q "select string_agg(x ->> 'user_id' || '=' || (x ->> 'approver') || ':' || coalesce(x ->> 'via', '-'), ',' order by x ->> 'user_id')
           from jsonb_array_elements(public.zella_admin_approver_status() -> 'admins') x"; }
[ "$(APS)" = "${U}1=true:owner,${U}3=false:-,${U}5=false:-,${U}6=false:-,${U}7=true:grant" ] \
  && ok "R1: the approver status per admin comes from the rule the decisions use (owner, or a grant)" || bad "approver status: $(APS)"
[ "$(as 1 "select public.zella_admin_approver_status()")" = permission ] && ok "the approver status read is server only (the edge's admins list reads it)" || bad "status grant"
[ "$(set_disc 1 "$BC" 2000 c1)" = saved ] && [ "$(eff "$BC" amount_minor)" = 49900 ] && ok "20% entered by the owner waits too: the owner doesn't approve their own request" || bad "owner entry: $(eff "$BC" amount_minor)"
APC=$(appr "$BC")
[ "$(as 1 "select public.zella_admin_discount_decide('$APC', 'approve', null)")" = SECOND_PERSON_REQUIRED ] && ok "R1: the owner can't approve the owner's own request (SECOND_PERSON_REQUIRED)" || bad "owner self approve"
[ "$(as 7 "select public.zella_admin_discount_decide('$APC', 'approve', null) ->> 'status'")" = approved ] && [ "$(eff "$BC" amount_minor)" = 39920 ] \
  && ok "R1: an approver approves someone else's request (the owner's), and it applies" || bad "approver approve: $(eff "$BC" amount_minor)"
BAP=$(mk 'Test Disc Approver Own'); plan "$BAP"
[ "$(set_disc 7 "$BAP" 1500 ap1)" = saved ] && [ "$(as 7 "select public.zella_admin_discount_decide('$(appr "$BAP")', 'approve', null)")" = SECOND_PERSON_REQUIRED ] \
  && ok "R1: an approver can't approve their own request" || bad "approver self"
[ "$(as 1 "select public.zella_admin_discount_decide('$(appr "$BAP")', 'approve', null) ->> 'status'")" = approved ] && ok "R1: the owner approves the approver's request" || bad "owner approves approver"
as 1 "select public.zella_admin_approver_grant('${U}7', false, null)" > /dev/null
BAR=$(mk 'Test Disc Revoked'); plan "$BAR"; set_disc 3 "$BAR" 1500 ar1 > /dev/null
[ "$(as 7 "select public.zella_admin_discount_decide('$(appr "$BAR")', 'approve', null)")" = APPROVER_ONLY ] \
  && [ "$(q "select count(*) from public.audit_logs where action = 'admins.approver_revoked' and entity_id = '${U}7'")" = 1 ] && ok "R1: once revoked (audited), the admin can't approve" || bad "revoke"
[ "$(APS | tr ',' '\n' | grep "^${U}7=")" = "${U}7=false:-" ] && ok "R1: after the revoke the status says not an approver" || bad "status after revoke: $(APS)"
# a newer entry withdraws a waiting one
set_disc 3 "$BE" 3000 e1 > /dev/null; set_disc 3 "$BE" 500 e2 > /dev/null; first_waits "$BE" 49900 5%
[ "$(q "select string_agg(status, ',' order by requested_at) from public.discount_approvals where business_id = '$BE'")" = "withdrawn$(zown_now && echo ,approved)" ] && [ "$(eff "$BE" amount_minor)" = 47405 ] \
  && ok "a newer setup discount withdraws the one waiting, and applies (5%)" || bad "withdraw: $(eff "$BE" amount_minor)"

# a decision waits for the business lock a save holds before it locks the request, so a save that withdraws the request
# meanwhile never deadlocks with it: the decision then sees it withdrawn (NOT_PENDING)
BK=$(mk 'Test Disc Kilo'); plan "$BK"; set_disc 7 "$BK" 1500 k1 > /dev/null; APK=$(appr "$BK"); LO=$(mktemp)
( PGAPPNAME=zt_pdr_dec "${P[@]}" -c "begin; select pg_advisory_xact_lock(hashtextextended('zella_offer_business:' || '$BK', 0)); select pg_sleep(2);
    update public.discount_approvals set status = 'withdrawn', note = 'A newer discount was entered' where id = '$APK'; commit;" > "$LO" 2>&1 ) & BG=$!
bgwait zt_pdr_dec || bad "lock order setup: the background save never started"
DEC=$(as 1 "select public.zella_admin_discount_decide('$APK', 'approve', null) ->> 'status'"); wait $BG
DL=$(grep -c deadlock "$LO"); rm -f "$LO"
[ -n "$APK" ] && [ "$DL" = 0 ] && [ "$DEC" = NOT_PENDING ] && [ "$(q "select status from public.discount_approvals where id = '$APK'")" = withdrawn ] \
  && ok "a decision waits for a save holding the business lock, then sees the request withdrawn (NOT_PENDING); no deadlock" || bad "lock order: deadlocks=$DL decide=$DEC"
# past its deadline a request can't be approved; it stays pending for the sweep to expire
BN=$(mk 'Test Disc November'); plan "$BN"; set_disc 7 "$BN" 1500 n1 > /dev/null; APN=$(appr "$BN")
q "update public.discount_approvals set expires_at = now() - interval '1 minute' where id = '$APN'" > /dev/null
[ -n "$APN" ] && [ "$(as 1 "select public.zella_admin_discount_decide('$APN', 'approve', null)")" = APPROVAL_EXPIRED ] \
  && [ "$(q "select status from public.discount_approvals where id = '$APN'")" = pending ] && [ "$(eff "$BN" amount_minor)" = 49900 ] \
  && ok "approving after the request's deadline is refused (APPROVAL_EXPIRED); the price stays 49900" || bad "approve after deadline: $APN"
# a decision that starts before the deadline but waits for the business lock past it is refused: the deadline is checked
# against the clock after the locks, never the transaction's start time
BO=$(mk 'Test Disc Oscar'); plan "$BO"; set_disc 7 "$BO" 1500 o1 > /dev/null; APO=$(appr "$BO")
q "update public.discount_approvals set expires_at = clock_timestamp() + interval '2 seconds' where id = '$APO'" > /dev/null
( PGAPPNAME=zt_pdr_dl "${P[@]}" -c "begin; select pg_advisory_xact_lock(hashtextextended('zella_offer_business:' || '$BO', 0)); select pg_sleep(4); commit;" > /dev/null 2>&1 ) & BG=$!
bgwait zt_pdr_dl || bad "deadline race setup: the background session never held the lock"
DLD=$(as 1 "select public.zella_admin_discount_decide('$APO', 'approve', null) ->> 'status'"); wait $BG
[ -n "$APO" ] && [ "$DLD" = APPROVAL_EXPIRED ] && [ "$(q "select status from public.discount_approvals where id = '$APO'")" = pending ] \
  && ok "a decision whose lock wait crosses the deadline is refused (APPROVAL_EXPIRED); the request stays pending" || bad "deadline crossed in a lock wait: $DLD"
# the same percent asked again after a decline: a new request, not "unchanged"; the same key still answers duplicate
BS=$(mk 'Test Disc Sierra'); plan "$BS"; set_disc 7 "$BS" 2000 s1 > /dev/null
as 1 "select public.zella_admin_discount_decide('$(appr "$BS")', 'decline', null)" > /dev/null
[ "$(set_disc 7 "$BS" 2000 s2)" = saved ] && [ -n "$(appr "$BS")" ] && [ "$(q "select count(*) from public.discount_approvals where business_id = '$BS'")" = 2 ] \
  && ok "after a decline, the same percent with a new key asks again (saved, a new pending request)" || bad "same percent after decline: $(q "select string_agg(status, ',') from public.discount_approvals where business_id = '$BS'")"
[ "$(set_disc 7 "$BS" 2000 s2)" = duplicate ] && ok "the same key still answers duplicate" || bad "same key replay"
[ "$(set_disc 7 "$BS" 2000 s3)" = unchanged ] && [ "$(q "select count(*) from public.discount_approvals where business_id = '$BS'")" = 2 ] \
  && ok "while it waits, the same percent with a new key is unchanged (no second request)" || bad "same percent while pending"

# ---- O1: offers and the setup discount
off() { q "insert into public.offers (name, status, discount_kind, percent_off_bp, amount_off_cents, starts_at, ends_at, channels, max_per_business, duration)
           values ('$1', 'active', '$2', $3, $4, now() - interval '1 day', now() + interval '30 days', array['dashboard','sales'], 1, '${5:-once}') returning id" | head -1; }
O5=$(off 'Fake five off' percent 500 null); O20=$(off 'Fake twenty off' percent 2000 null repeating); OFX=$(off 'Fake fixed big' fixed null 900000)
q "update public.offers set duration_months = 3 where id = '$O20'" > /dev/null
claim() { as 4 "select public.zella_offer_claim('$1', '$2', null, 'claim-key-$3') ->> '${4:-reason}'"; }
[ "$(claim "$BA" "$O5" a1)" = has_setup_discount ] && ok "O1: a business with a setup discount can't claim an offer" || bad "claim with setup: $(claim "$BA" "$O5" a1b)"
[ "$(as 1 "select public.zella_offer_apply_admin('$O5', '$BC', 'Fake note', 'apply-key-c1') ->> 'reason'")" = has_setup_discount ] && ok "O1: nor can the owner apply one to it" || bad "apply with setup"
C1=$(claim "$BD" "$O5" d1 ok); first_waits "$BD" 49900 "a 5% offer"
[ "$C1" = true ] && [ "$(eff "$BD" amount_minor)" = 47405 ] && [ "$(eff "$BD" applied)" = offer ] \
  && ok "an offer of 5% applies$(zown_now && echo " once approved" || echo " at once") to a business without a setup discount: 49900 -> 47405" || bad "offer 5%: $(eff "$BD" amount_minor)"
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
C4=$(claim "$BA" "$O5" a4 ok); first_waits "$BA" 44910 "a 5% offer beside a setup discount"
[ "$C4" = true ] && [ "$(eff "$BA" amount_minor)" = 44910 ] && [ "$(eff "$BA" steps,1,reason)" = setup_discount_wins ] \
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
# a setup discount waiting for approval when the first plan invoice is paid at list price can't be approved after it
BL=$(mk 'Test Disc Lima'); plan "$BL"
[ "$(set_disc 3 "$BL" 1500 l1)" = saved ] || bad "lock setup"
AL=$(appr "$BL")
q "insert into public.payments (business_id, amount, amount_minor, currency, status, provider, external_payment_id, paid_at, metadata)
   values ('$BL', 499, 49900, 'usd', 'succeeded', 'stripe', 'pi_test_plan_l', now(), '{\"billing_reason\": \"subscription_create\", \"bound\": true}')" > /dev/null
[ -n "$AL" ] && [ "$(as 1 "select public.zella_admin_discount_decide('$AL', 'approve', 'Agreed before the invoice')")" = DISCOUNT_LOCKED ] \
  && [ "$(q "select status from public.discount_approvals where id = '$AL'")" = pending ] && [ "$(eff "$BL" amount_minor)" = 49900 ] \
  && ok "approving a setup discount after the first paid plan invoice: DISCOUNT_LOCKED; the price stays the list price" || bad "approve after lock: $AL"
[ "$(as 1 "select public.zella_admin_discount_decide('$AL', 'decline', 'Invoice already paid') ->> 'status'")" = declined ] \
  && ok "declining it still works" || bad "decline after lock"

# ---- who can read; cross-business
[ "$(as 5 "select public.zella_admin_effective_plan_price('$BA') ->> 'amount_minor'")" = 44910 ] && ok "billing.view reads the effective price" || bad "reader"
[ "$(as 6 "select public.zella_admin_effective_plan_price('$BA')")" = NOT_ALLOWED ] && ok "wrong role: an admin without billing.view can't" || bad "support read"
[ "$(as 4 "select public.zella_admin_effective_plan_price('$BA')")" = NOT_ALLOWED ] && ok "a business's own owner can't use the admin read" || bad "member read"
[ "$(as 4 "select public.zella_plan_effective_price('$BB')")" = permission ] && ok "the combined price is server only (no grant to signed-in users)" || bad "grant"
[ "$(as 4 "select public.zella_offer_claim('$BB', '$O5', null, 'claim-key-x1')")" = OWNER_ONLY ] && ok "cross-business: an owner can't claim for another business" || bad "cross claim"
[ "$(as 3 "select public.zella_admin_discount_policy() ->> 'can_change'")" = false ] && [ "$(as 1 "select public.zella_admin_discount_policy() ->> 'can_change'")" = true ] \
  && ok "the rules read says who may change them" || bad "policy read"

# ---- the owner review's controls, as settings (sections 4, 9.2, 9.3)
# an offer a Zella Voice owner made needs no approval per claim (offer_approval_at_offer)
OOW=$(q "insert into public.offers (name, status, discount_kind, percent_off_bp, starts_at, ends_at, channels, max_per_business, created_by)
         values ('Fake owner twenty', 'active', 'percent', 2000, now() - interval '1 day', now() + interval '30 days', array['dashboard','sales'], 1, '${U}1') returning id" | head -1)
BH=$(mk 'Test Disc Hotel'); plan "$BH"; q "insert into public.business_members (business_id, user_id, role, status) values ('$BH','${U}4','owner','active')" > /dev/null
[ "$(claim "$BH" "$OOW" h1 approval)" = "" ] && [ "$(eff "$BH" amount_minor)" = 39920 ] && ok "an offer the owner made applies at once: approving the offer approves its claims" || bad "owner offer: $(eff "$BH" amount_minor)"
# yearly plans: an offer not made for them is refused; one made for them works
BY=$(mk 'Test Disc Yearly'); q "insert into public.business_members (business_id, user_id, role, status) values ('$BY','${U}4','owner','active')" > /dev/null
q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, setup_fee_cents, minutes, texts, emails, team_seats,
   phone_numbers, locations, languages, idempotency_key, values_hash, created_by) values ('$BY', 1, 'nova', 'yearly', 499000, 34900, 600, 800, 2500, 5, 1, 1, array['en'], 'disc-plan-y', 'h', '${U}1')" > /dev/null
OY=$(q "insert into public.offers (name, status, discount_kind, percent_off_bp, starts_at, ends_at, channels, max_per_business, eligibility)
        values ('Fake yearly five', 'active', 'percent', 500, now() - interval '1 day', now() + interval '30 days', array['dashboard','sales'], 1,
                '{\"match\": \"all\", \"rules\": [{\"field\": \"billing_interval\", \"values\": [\"yearly\"]}]}') returning id" | head -1)
[ "$(claim "$BY" "$O5" y1)" = not_on_yearly_plans ] && ok "yearly plans: an offer not made for them is refused (no discount on top of yearly)" || bad "yearly refuse: $(claim "$BY" "$O5" y1b)"
[ "$(claim "$BY" "$OY" y2 ok)" = false ] && ok "(the yearly offer's own eligibility reads the subscription; none here, so it isn't eligible)" || bad "yearly offer"
as 1 "select public.zella_admin_discount_policy_save('{\"yearly_offer_rule\": \"first_month_equivalent\"}')" > /dev/null
q "insert into public.offer_redemptions (offer_id, business_id, status, source, idempotency_key, terms) select '$O5', '$BY', 'pending', 'admin', 'disc-y-direct', public.zella_offer_terms(o) from public.offers o where o.id = '$O5'" > /dev/null
[ "$(eff "$BY" discount_minor)" = 2079 ] && ok "with the other rule, a 5% offer on a yearly plan takes one month's worth (24950 / 12 = 2079)" || bad "first month: $(eff "$BY" discount_minor)"
as 1 "select public.zella_admin_discount_policy_save('{\"yearly_offer_rule\": \"refuse\"}')" > /dev/null
[ "$(eff "$BY" amount_minor)" = 499000 ] && [ "$(eff "$BY" steps,0,reason)" = not_on_yearly_plans ] && ok "and back under the refuse rule the price is the full yearly fee, with the reason" || bad "yearly back"
# 100% must end; forever is refused unless the owner allows it
[ "$(q "insert into public.offers (name, discount_kind, percent_off_bp, duration) values ('Fake all off', 'percent', 10000, 'once')" 2>&1 | grep -o END_REQUIRED)" = END_REQUIRED ] \
  && ok "a 100% offer must have an end (END_REQUIRED)" || bad "100%"
[ "$(q "insert into public.offers (name, discount_kind, percent_off_bp, duration) values ('Fake forever', 'percent', 500, 'forever')" 2>&1 | grep -o FOREVER_NOT_ALLOWED)" = FOREVER_NOT_ALLOWED ] \
  && ok "a forever offer is refused while the owner doesn't allow it" || bad "forever"
q "update public.offers set status = 'paused' where id = '$O20'" > /dev/null && ok "pausing an existing offer is never blocked by the terms guard" || bad "pause blocked"
# the per-admin daily limit
as 1 "select public.zella_admin_discount_policy_save('{\"admin_daily_discount_limit\": 2}')" > /dev/null
q "delete from public.business_plan_discounts where false" > /dev/null
N=$(q "select count(*) from public.business_plan_discounts where entered_by = '${U}3' and percent_bp > 0 and entered_at > now() - interval '24 hours'")
BL=$(mk 'Test Disc Limit'); plan "$BL"
[ "$N" -ge 2 ] && [ "$(as 3 "select public.zella_admin_plan_discount_set('$BL', 500, 'disc-key-l1')")" = DAILY_LIMIT_REACHED ] && ok "an admin past the daily limit is refused (DAILY_LIMIT_REACHED)" || bad "daily limit ($N)"
[ "$(set_disc 1 "$BL" 500 l2)" = saved ] && ok "the owner isn't held to the admin limit" || bad "owner limit"
# the limit counts across businesses even when two saves by one admin overlap: the second waits and sees the first
N7=$(q "select count(*) from public.business_plan_discounts where entered_by = '${U}7' and percent_bp > 0 and entered_at > now() - interval '24 hours'")
as 1 "select public.zella_admin_discount_policy_save('{\"admin_daily_discount_limit\": $((N7 + 1))}')" > /dev/null
BP1=$(mk 'Test Disc Papa One'); BP2=$(mk 'Test Disc Papa Two')
( PGAPPNAME=zt_pdr_lim as 7 "select public.zella_admin_plan_discount_set('$BP1', 500, 'disc-key-p1'); select pg_sleep(2)" > /dev/null 2>&1 ) & BG=$!
bgwait zt_pdr_lim || bad "limit race setup: the background save never started"
LIM=$(as 7 "select public.zella_admin_plan_discount_set('$BP2', 500, 'disc-key-p2') ->> 'result'"); wait $BG
[ "$LIM" = DAILY_LIMIT_REACHED ] && [ "$(q "select count(*) from public.business_plan_discounts where entered_by = '${U}7' and percent_bp > 0 and entered_at > now() - interval '24 hours'")" = $((N7 + 1)) ] \
  && ok "two overlapping saves by one admin for different businesses can't pass the daily limit together" || bad "limit race: $LIM"
as 1 "select public.zella_admin_discount_policy_save('{\"admin_daily_discount_limit\": 10}')" > /dev/null
# expiry and reminders
BX=$(mk 'Test Disc Expire'); plan "$BX"; set_disc 3 "$BX" 1500 x1 > /dev/null
q "update public.discount_approvals set expires_at = now() - interval '1 minute' where business_id = '$BX'" > /dev/null
[ "$(q "select public.zella_discount_approvals_sweep() ->> 'expired'")" -ge 1 ] && [ "$(q "select status from public.discount_approvals where business_id = '$BX'")" = expired ] \
  && [ "$(eff "$BX" amount_minor)" = 49900 ] && ok "a request not approved in time expires; the discount never comes into force" || bad "expiry"
[ "$(q "select count(*) from public.audit_logs where action = 'billing.discount_approval_expired' and business_id = '$BX'")" = 1 ] && ok "the expiry is audited" || bad "expiry audit"
[ "$(q "select status from public.discount_approvals where id = '$APN'")" = expired ] && ok "the overdue request refused above is expired by the sweep" || bad "overdue not expired"
[ "$(set_disc 7 "$BX" 1500 x2)" = saved ] && [ -n "$(appr "$BX")" ] && ok "after an expiry, the same percent with a new key asks again" || bad "same percent after expiry"
BW=$(mk 'Test Disc Waiting'); plan "$BW"; set_disc 3 "$BW" 1500 w1 > /dev/null
[ "$(q "select (public.zella_discount_approvals_sweep() ->> 'waiting')::int > 0")" = t ] && [ "$(q "select count(*) from public.platform_alerts where kind = 'discount_approvals_waiting'")" = 1 ] \
  && ok "while anything waits, a daily reminder record is kept (an alert, no message)" || bad "reminder"
[ "$(q "select (public.zella_discount_daily_digest() ->> 'setup_discounts')::int >= 1")" = t ] && [ "$(q "select count(*) from public.platform_alerts where kind = 'discount_digest'")" = 1 ] \
  && ok "the owner's daily digest records every discount granted" || bad "digest"
[ "$(q "select count(*) from public.discount_approvals where decided_by = requested_by")" = 0 ] && ok "R1: no request was ever decided by the person who asked" || bad "self decided"
[ "$(as 1 "select public.zella_admin_discount_policy_save('{\"approval_expire_days\": 0}')")" = INVALID_INPUT ] && ok "settings are checked (expiry 1 to 90 days)" || bad "bad setting"
[ "$(q "select count(*) from public.audit_logs where action = 'billing.discount_policy_saved' and new_data ? 'yearly_offer_rule'")" -ge 1 ] && ok "every rule change is audited with all values" || bad "policy audit"

# ---- the rollback never loses an approval record
if ! zown_now; then
out=$("${P[@]}" -f "$RB" 2>&1); grep -q ROLLBACK_WOULD_LOSE_DATA <<< "$out" && [ "$(q "select count(*) from public.discount_approvals")" -ge 1 ] \
  && ok "the rollback refuses while approval records exist, and changes nothing" || bad "rollback with data: $out"
fi

echo "$passes passed, $fails failed"
[ "$fails" = 0 ]
