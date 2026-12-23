#!/bin/bash
# The owner edits the price list (sql/zella_pricing_versions.sql; owner decision O5): a draft copied from the current
# version, edits audited before and after, a review of every change and the businesses per plan, publish for new
# businesses only (default) or move everyone with a 30 day notice record after the 12 month hold (records only), a
# scheduled publish run by the offers job, rollback as a new forward publish, history, and roles.
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). Fake data only (SEC-4); nothing calls Stripe
# and nothing is sent.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZT_DB:-zpobe_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "${ZPG_HOST:-/var/lib/postgresql/zella-sec}" "${ZPG_PORT:-55433}" "$DB" || exit 1   # its own database: never another server's, never the shared template
. "$REPO/tests/lib/own_state.sh" zella_pricing_versions   # applied (sql/MANIFEST): the state before it, then production now
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" $DB ${zown_until:+--until "$zown_until"} || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1"; }
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_pricing_versions.sql"; RB="$REPO/sql/rollback/zella_pricing_versions_rollback.sql"
snap() { q "select md5(string_agg(x, '|' order by x)) from (
    select p.oid::regprocedure::text || md5(pg_get_functiondef(p.oid)) || coalesce(array_to_string(p.proacl, ','), '') as x
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'
    union all select table_name || '.' || column_name from information_schema.columns where table_schema = 'public' and table_name like 'pric%'
    union all select conname from pg_constraint where conrelid = 'public.pricing_catalog_versions'::regclass
    union all select 'archive:' || migration || signature from public.zella_function_archive) s"; }
BEFORE=$(snap)
if ! zown_now; then
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
AFTER=$(snap)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(snap)" = "$AFTER" ] && ok "applies again with no change (DB-2)" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(snap)" = "$BEFORE" ] && ok "rollback restores both functions, the columns and the table exactly (DB-4)" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(snap)" = "$BEFORE" ] && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(snap)" = "$AFTER" ] && ok "applies again after the rollback, to the same state" || bad "re-apply"
fi
# the versions this suite walks through: v11 is current before the file; production now is on v12, so each is one later
if zown_now; then V11=v12 V12=v13 V13=v14 V14=v15 V15=v16 FIRST=v11:superseded, FIRSTH=v11:superseded:-, BASED=v11; else V11=v11 V12=v12 V13=v13 V14=v14 V15=v15 FIRST="" FIRSTH="" BASED=-; fi
[ "$(q "select status || ':' || is_current from public.pricing_catalog_versions where version = '$V11'")" = "published:true" ] && ok "$V11 reads as the published, current version" || bad "$V11 status"
U=c9500000-0000-0000-0000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1','owner@ver.test',now()), ('${U}3','billing@ver.test',now()), ('${U}4','bizowner@ver.test',now()), ('${U}5','reader@ver.test',now())" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner'), ('${U}3','billing_admin'), ('${U}5','read_only_admin')" > /dev/null
q "delete from public.platform_role_permissions where role in ('billing_admin','read_only_admin');
   insert into public.platform_role_permissions (role, permission) values ('billing_admin','billing.view'), ('billing_admin','billing.manage'), ('read_only_admin','billing.view')" > /dev/null
as() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}$1', 'role', 'authenticated', 'aal', '${AAL:-aal2}')::text, true);
  set local role authenticated; $2; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
mk() { q "insert into public.businesses (name, onboarding_status) values ('$1', 'active') returning id" | head -1; }
save() { as 3 "select public.zella_admin_plan_save('$1', '{\"tier\": \"$2\", \"billing_interval\": \"monthly\", \"languages\": [\"en\"], \"trial_enabled\": false}', '{}', 'ver-key-$1-$3') ->> 'result'"; }
BA=$(mk 'Test Ver Alpha'); BB=$(mk 'Test Ver Beta'); BC=$(mk 'Test Ver Gamma')
save "$BA" core 1 > /dev/null; save "$BB" nova 1 > /dev/null; save "$BC" core 1 > /dev/null
q "insert into public.business_members (business_id, user_id, role, status) values ('$BA','${U}4','owner','active')" > /dev/null

# ---- draft
[ "$(as 3 "select public.zella_admin_pricing_draft_create(null)")" = OWNER_ONLY ] && ok "wrong role: a billing admin can't open a draft" || bad "billing draft"
[ "$(AAL=aal1 as 1 "select public.zella_admin_pricing_draft_create(null)")" = MFA_REQUIRED ] && ok "the owner needs a two step sign in" || bad "mfa"
[ "$(as 1 "select public.zella_admin_pricing_draft_create('Fake: spring prices') ->> 'version'")" = ${V12} ] && ok "the owner opens draft ${V12}, copied from ${V11}" || bad "draft create"
[ "$(q "select (select count(*) from public.pricing_plan_limits where catalog_version = '${V12}') = (select count(*) from public.pricing_plan_limits where catalog_version = '${V11}')
          and (select count(*) from public.pricing_addons where catalog_version = '${V12}') = (select count(*) from public.pricing_addons where catalog_version = '${V11}')")" = t ] \
  && ok "every catalog row is copied" || bad "copy"
[ "$(as 1 "select public.zella_admin_pricing_draft_create(null)")" = DRAFT_EXISTS ] && ok "one draft at a time" || bad "two drafts"
[ "$(as 1 "select public.zella_admin_pricing_draft_save('${V12}', '{\"plans\": {\"plan_core\": {\"monthly_price_cents\": 24900, \"limits\": {\"minutes\": 250}}}}') ->> 'changed'")" = 2 ] \
  && ok "the owner changes Core's fee and minutes in the draft" || bad "draft save"
[ "$(q "select old_data ->> 'plan_core.monthly_price_cents' || '>' || (new_data ->> 'plan_core.monthly_price_cents') || ',' || (old_data ->> 'plan_core.minutes') || '>' || (new_data ->> 'plan_core.minutes') || ':' || user_id
          from public.audit_logs where action = 'pricing.draft_changed'")" = "23900>24900,200>250:${U}1" ] && ok "the edit is audited with the person, before and after" || bad "draft audit"
[ "$(as 1 "select public.zella_admin_pricing_draft_save('${V12}', '{\"plans\": {\"plan_core\": {\"monthly_price_cents\": -1}}}')")" = INVALID_INPUT ] \
  && [ "$(as 1 "select public.zella_admin_pricing_draft_save('${V12}', '{\"plans\": {\"plan_core\": {\"limits\": {\"not_a_limit\": 1}}}}')")" = INVALID_INPUT ] && ok "bad values and unknown limits are refused" || bad "draft input"
[ "$(as 1 "select public.zella_admin_pricing_draft_save('${V11}', '{\"plans\": {\"plan_core\": {\"monthly_price_cents\": 1}}}')")" = NOT_DRAFT ] && ok "a published version can't be edited" || bad "edit ${V11}"
[ "$(q "update public.pricing_plans set monthly_price_cents = 1 where catalog_version = '${V11}'" 2>&1 | grep -o IMMUTABLE | head -1)" = IMMUTABLE ] && ok "${V11}'s rows stay frozen even for the server" || bad "${V11} frozen"
[ "$(q "update public.business_plan_discounts set percent_bp = 1 where false" 2>&1; q "select 1")" = 1 ] && ok "(discounts keep their own guard)" || bad "discount guard"

# ---- review
RV=$(as 5 "select public.zella_admin_pricing_review('${V12}')")
echo "$RV" | python3 -c "
import json,sys; r=json.load(sys.stdin)
ch={(c['plan_code'],c['field']):(c['old'],c['new']) for c in r['changes']}
assert ch[('plan_core','monthly_price_cents')]==(23900,24900) and ch[('plan_core','minutes')]==(200,250) and len(ch)==2, ch
assert r['businesses_by_plan']=={'core':2,'nova':1}, r['businesses_by_plan']
assert all(v==0 for v in r['other_rows_changed'].values())
" 2>/dev/null && ok "review: every change old to new, and the businesses on each plan" || bad "review: $RV"
# publication is bound to what was reviewed (owner decision, 4 Dec 2026): the review gives a hash of the draft's contents
RH=$(echo "$RV" | jq -r .review_hash 2>/dev/null)
[[ "$RH" =~ ^[0-9a-f]{32}$ ]] && ok "the review carries a hash of the reviewed draft" || bad "review hash: $RH"
[ "$(as 1 "select public.zella_admin_pricing_publish('${V12}', 'new_only', null, '${V12}', null)")" = REVIEW_STALE ] && ok "publishing without a review is refused (REVIEW_STALE)" || bad "no review"
as 1 "select public.zella_admin_pricing_draft_save('${V12}', '{\"plans\": {\"plan_core\": {\"monthly_price_cents\": 24950}}}')" > /dev/null
[ "$(as 1 "select public.zella_admin_pricing_publish('${V12}', 'new_only', null, '${V12}', '$RH')")" = REVIEW_STALE ] \
  && [ "$(q "select status from public.pricing_catalog_versions where version = '${V12}'")" = draft ] \
  && ok "an edit after the review: the old review can't publish it (REVIEW_STALE); nothing changed" || bad "edit after review published"
[ "$(as 5 "select public.zella_admin_pricing_review('${V12}') ->> 'review_hash'")" != "$RH" ] && ok "a new review of the edited draft has a new hash" || bad "hash unchanged after edit"
as 1 "select public.zella_admin_pricing_draft_save('${V12}', '{\"plans\": {\"plan_core\": {\"monthly_price_cents\": 24900}}}')" > /dev/null
RH=$(as 5 "select public.zella_admin_pricing_review('${V12}') ->> 'review_hash'")

# ---- publish
[ "$(as 1 "select public.zella_admin_pricing_publish('${V12}', 'new_only', null, '${V11}', '$RH')")" = CONFIRM_MISMATCH ] && ok "publishing needs the version typed again (SEC-18)" || bad "confirm"
[ "$(as 3 "select public.zella_admin_pricing_publish('${V12}', 'new_only', null, '${V12}', '$RH')")" = OWNER_ONLY ] && ok "only the owner publishes" || bad "billing publish"
[ "$(as 1 "select public.zella_admin_pricing_publish('${V12}', null, null, '${V12}', '$RH') ->> 'status'")" = published ] && ok "published for new businesses only (the default)" || bad "publish"
[ "$(q "select string_agg(version || ':' || status, ',' order by version) from public.pricing_catalog_versions")" = "$FIRST${V11}:superseded,${V12}:published" ] && ok "${V11} superseded, ${V12} current" || bad "statuses"
[ "$(q "select count(*) from public.price_change_notices")" = 0 ] && [ "$(q "select price_cents from public.business_plans where business_id = '$BA' order by version desc limit 1")" = 23900 ] \
  && ok "existing businesses keep their price; no notice" || bad "new only kept"
BN=$(mk 'Test Ver New'); save "$BN" core 1 > /dev/null
[ "$(q "select price_cents || ':' || minutes || ':' || catalog_version from public.business_plans where business_id = '$BN'")" = "24900:250:${V12}" ] && ok "a new business gets the new price at once" || bad "new business price"
[ "$(as 5 "select public.zella_admin_business_pricing_page('{\"search\": \"test ver alpha\"}') #> '{rows,0,differences}'")" = '["older_price_list", "price", "limits"]' ] \
  && ok "the business on the old price shows as differing from the price list, with why" || bad "differs after publish"
[ "$(q "select count(*) from public.audit_logs where action = 'pricing.version_published' and user_id = '${U}1' and new_data ->> 'current_version' = '${V12}' and old_data ->> 'current_version' = '${V11}'")" = 1 ] \
  && ok "the publish is audited with the person, before and after" || bad "publish audit"

# ---- move everyone, on a schedule
as 1 "select public.zella_admin_pricing_draft_create(null)" > /dev/null
as 1 "select public.zella_admin_pricing_draft_save('${V13}', '{\"plans\": {\"plan_nova\": {\"monthly_price_cents\": 51900}}}')" > /dev/null
RH13=$(as 1 "select public.zella_admin_pricing_review('${V13}') ->> 'review_hash'")
[ "$(as 1 "select public.zella_admin_pricing_publish('${V13}', 'move_all', now() + interval '2 days', '${V13}', '$RH13') ->> 'status'")" = scheduled ] && ok "a publish can be scheduled" || bad "schedule"
q "select public.zella_offers_tick('manual')" > /dev/null
[ "$(q "select status from public.pricing_catalog_versions where version = '${V13}'")" = scheduled ] && ok "not before its date" || bad "early publish"
q "set zella.pricing_lifecycle = 'on'; update public.pricing_catalog_versions set scheduled_for = now() - interval '1 minute' where version = '${V13}'" > /dev/null
q "select public.zella_offers_tick('manual')" > /dev/null
[ "$(q "select status from public.pricing_catalog_versions where version = '${V13}'")" = published ] && ok "the offers job publishes it when due" || bad "due publish"
NT=$(q "select tier || ':' || old_price_minor || '>' || new_price_minor || ':' || (effective_at >= notice_recorded_at + interval '30 days') || ':' || (hold_until > now() + interval '11 months') || ':' || status
        from public.price_change_notices where business_id = '$BB'")
[ "$NT" = "nova:49900>51900:true:true:scheduled" ] && ok "move everyone: a notice per business whose price changes, 30 days or more, after the 12 month hold" || bad "notice: $NT"
[ "$(q "select count(*) from public.price_change_notices")" = 3 ] && [ "$(q "select count(*) from public.price_change_notices where business_id = '$BN'")" = 0 ] \
  && ok "every business whose price differs from ${V13} gets one (the two Core businesses on ${V11} too); the one already on ${V13}'s price doesn't" || bad "notice count"
[ "$(q "select price_cents from public.business_plans where business_id = '$BB' order by version desc limit 1")" = 49900 ] && ok "notices are records only: no plan is changed now and nothing is sent (NN-3)" || bad "moved now"

# ---- roll back as a forward publish
[ "$(as 1 "select public.zella_admin_pricing_restore('${V12}', '${V12}') ->> 'notices_cancelled'")" = 3 ] && ok "restoring ${V12} cancels ${V13}'s scheduled notices" || bad "restore"
[ "$(q "select string_agg(version || ':' || status || ':' || coalesce(based_on, '-'), ',' order by substr(version, 2)::int) from public.pricing_catalog_versions")" = "$FIRSTH${V11}:superseded:$BASED,${V12}:superseded:${V11},${V13}:superseded:${V12},${V14}:published:${V12}" ] \
  && ok "a rollback is a new version (${V14}, from ${V12}), published forward; history kept" || bad "restore versions: $(q "select string_agg(version || ':' || status || ':' || coalesce(based_on, '-'), ',' order by substr(version, 2)::int) from public.pricing_catalog_versions")"
[ "$(q "select monthly_price_cents from public.pricing_plans where catalog_version = '${V14}' and plan_code = 'plan_nova'")" = 49900 ] && ok "${V14} has ${V12}'s prices" || bad "${V14} prices"
HS=$(as 5 "select public.zella_admin_pricing_history()")
echo "$HS" | python3 -c "
import json,sys; r=json.load(sys.stdin)['versions']
assert [v['version'] for v in r][:4]==['${V14}','${V13}','${V12}','${V11}'] and r[1]['scope']=='move_all' and r[1]['notices']['cancelled']==3 and r[0]['published_by']['email']=='owner@ver.test'
" && ok "history: each version, who published it, its scope and notices" || bad "history: $HS"
as 1 "select public.zella_admin_pricing_draft_create(null)" > /dev/null
[ "$(as 1 "select public.zella_admin_pricing_draft_discard('${V15}') ->> 'discarded'")" = true ] && [ "$(q "select count(*) from public.pricing_plans where catalog_version = '${V15}'")" = 0 ] \
  && [ "$(q "select count(*) from public.audit_logs where action = 'pricing.draft_discarded'")" = 1 ] && ok "a draft can be discarded (audited)" || bad "discard"
[ "$(as 4 "select public.zella_admin_pricing_history()")" = NOT_ALLOWED ] && ok "a business owner can't read the price list history" || bad "member"

# a draft save racing a publish waits for it (the version row lock) and then refuses: never a fee written into a
# published version
VR=$(as 1 "select public.zella_admin_pricing_draft_create(null) ->> 'version'")
RHR=$(as 1 "select public.zella_admin_pricing_review('$VR') ->> 'review_hash'")
# the publish holds the version row until the save is seen waiting on a lock (at most 10 s), so the race really happens;
# the activity view is a snapshot per transaction, so it is cleared on each look; the watch runs as the test's own role
# (a signed-in role can't see other sessions' waits)
HO=$(mktemp)
( PGAPPNAME=zt_pv_pub "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  set local role authenticated; select public.zella_admin_pricing_publish('$VR', 'new_only', null, '$VR', '$RHR');
  reset role; do \$\$ begin for i in 1..100 loop perform pg_stat_clear_snapshot(); exit when exists (select 1 from pg_stat_activity where application_name = 'zt_fg_save' and wait_event_type = 'Lock'); perform pg_sleep(0.1); end loop; end \$\$;
  select pg_stat_clear_snapshot(); select 'fg_seen:' || exists (select 1 from pg_stat_activity where application_name = 'zt_fg_save' and wait_event_type = 'Lock'); commit;" > "$HO" 2>&1 ) & BG=$!
# the save starts only once the publish holds the version row (its session sleeps inside the transaction), at most 10 s;
# after a setup failure it doesn't start at all
UP=0; for i in $(seq 1 100); do [ "$(q "select count(*) from pg_stat_activity where application_name = 'zt_pv_pub' and wait_event = 'PgSleep'")" = 1 ] && { UP=1; break; }; sleep 0.1; done
if [ "$UP" = 1 ]; then RS=$(PGAPPNAME=zt_fg_save as 1 "select public.zella_admin_pricing_draft_save('$VR', '{\"plans\": {\"plan_core\": {\"monthly_price_cents\": 1}}}')"); else bad "race setup: the publish never held its lock"; RS=x; fi
wait $BG; SEEN=$(grep -c fg_seen:true "$HO"); rm -f "$HO"
[ -n "$VR" ] && [ "$SEEN" = 1 ] && [ "$RS" = NOT_DRAFT ] && [ "$(q "select status from public.pricing_catalog_versions where version = '$VR'")" = published ] \
  && [ "$(q "select monthly_price_cents from public.pricing_plans where catalog_version = '$VR' and plan_code = 'plan_core'")" != 1 ] \
  && ok "a draft save seen waiting on a publish refuses (NOT_DRAFT); the published price stays as published" || bad "draft save race: $VR $RS seen=$SEEN"

if ! zown_now; then
out=$("${P[@]}" -f "$RB" 2>&1); grep -q ROLLBACK_WOULD_LOSE_DATA <<< "$out" && ok "the rollback refuses once versions or notices exist" || bad "rollback with data: $out"
fi
echo "$passes passed, $fails failed"
[ "$fails" = 0 ]
