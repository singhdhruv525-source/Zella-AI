#!/bin/bash
# Core, Nova and Apex locked to the price list, Custom priced by the owner, base and pro retired, and plan costs and
# margins for the owner only, after the discount (sql/zella_plan_catalog_lock.sql; owner decisions O3, O4).
# Unit costs and the target below are obviously fake test values (SEC-4); no real cost or margin is in the repository.
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). Nothing calls Stripe.
# Deploy order (docs/admin/deploy-order.txt): sql/zella_stripe_plan_guard.sql comes right after this file and applies on
# its zella_admin_plan_save and zella_admin_plan_get (last section, on a fresh copy).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/isolated_guard.sh"; RID=$(zella_run_id)
DB=${ZT_DB:-zpcatlock_$RID}
# the second database: run-unique always, and short enough whatever ZT_DB's length (CodeAnt on #288): a test name has at
# most 41 characters (zella_require_isolated), so ZT_DB is cut to 29 before "_sg_" and the 8 character run id
DB2=${DB:0:29}_sg_$RID
for n in "$DB" "$DB2"; do
  [[ "$n" =~ ^z[a-z0-9_]{1,40}$ ]] || { echo "REFUSED: '$n' is not a test database name (z, then lower case letters, digits and _, at most 41 characters; set ZT_DB to one)" >&2; exit 1; }
done
zella_require_not_template "$DB" "$DB2" || exit 1   # never the template build_live.sh copies
# its databases are its own (CodeAnt P2 and the tenant specialist on #288; conduct 19, QA-1): run-unique names, each
# recorded by OID when made (build_live.sh records into the exported list, and refuses to build over a database not in
# it) and dropped only while it is that very database (tests/lib/isolated_guard.sh zella_own_db_*); KEEP=1 keeps them
export ZELLA_OWN_DBS; ZELLA_OWN_DBS=$(mktemp); zella_install_cleanup_trap
"$REPO/tests/lib/build_live.sh" $DB || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1"; }
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
for f in zella_admin_plans_page zella_pricing_v11 zella_offers_owner_only zella_plan_discount_rule; do
  "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || { echo "FAIL $f.sql (needed first)"; exit 1; }
done
F="$REPO/sql/zella_plan_catalog_lock.sql"; RB="$REPO/sql/rollback/zella_plan_catalog_lock_rollback.sql"
snap() { q "select md5(string_agg(x, '|' order by x)) from (
    select p.oid::regprocedure::text || md5(pg_get_functiondef(p.oid)) || coalesce(array_to_string(p.proacl, ','), '') as x
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'
    union all select table_name || '.' || column_name || data_type from information_schema.columns where table_schema = 'public' and table_name = 'business_plans'
    union all select indexname from pg_indexes where schemaname = 'public' and tablename = 'business_plans'
    union all select 'archive:' || migration || signature from public.zella_function_archive) s" || echo "snapshot-failed-$RANDOM$RANDOM"; }
# the background transaction holds its lock until the foreground session named $1 is seen waiting on a lock (at most
# 10 s), so the race really is a race; it then prints fg_seen:true or fg_seen:false (the activity view is a snapshot per
# transaction, so it is cleared on each look)
hold() { echo "do \$\$ begin for i in 1..100 loop perform pg_stat_clear_snapshot(); exit when exists (select 1 from pg_stat_activity where application_name = '$1' and wait_event_type = 'Lock'); perform pg_sleep(0.1); end loop; end \$\$;
  select pg_stat_clear_snapshot(); select 'fg_seen:' || exists (select 1 from pg_stat_activity where application_name = '$1' and wait_event_type = 'Lock');"; }
# waits (at most 10 s) until the background session named $1 is inside its transaction, sleeping
bgwait() { local i; for i in $(seq 1 100); do
  [ "$(q "select count(*) from pg_stat_activity where application_name = '$1' and wait_event = 'PgSleep'")" = 1 ] && return 0; sleep 0.1; done; return 1; }

U=c9200000-0000-0000-0000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1','owner@lock.test',now()), ('${U}3','billing@lock.test',now()), ('${U}4','bizowner@lock.test',now()), ('${U}5','reader@lock.test',now())" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner'), ('${U}3','billing_admin'), ('${U}5','read_only_admin')" > /dev/null
q "delete from public.platform_role_permissions where role in ('billing_admin','read_only_admin');
   insert into public.platform_role_permissions (role, permission) values ('billing_admin','billing.view'), ('billing_admin','billing.manage'), ('read_only_admin','billing.view')" > /dev/null
as() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}$1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  set local role authenticated; $2; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
mk() { q "insert into public.businesses (name, onboarding_status) values ('$1', 'active') returning id" | head -1; }
BA=$(mk 'Test Lock Alpha'); BB=$(mk 'Test Lock Beta'); BC=$(mk 'Test Lock Gamma'); BOLD=$(mk 'Test Lock Old')
q "insert into public.business_members (business_id, user_id, role, status) values ('$BA','${U}4','owner','active')" > /dev/null
q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, setup_fee_cents, minutes, texts, emails, team_seats,
   phone_numbers, locations, languages, idempotency_key, values_hash, created_by) values ('$BOLD', 1, 'base', 'monthly', 9900, 500, 300, 200, 200, 3, 2, 1, array['en'], 'lock-old-1', 'h', '${U}1')" > /dev/null
# a base plan saved before this file, whose answer was lost: its retry after the file must still answer duplicate
BR=$(mk 'Test Lock Legacy')
LEG='{"tier": "base", "billing_interval": "monthly", "languages": ["en"], "trial_enabled": false, "price_cents": 9900, "setup_fee_cents": 0, "minutes": 1, "texts": 1, "emails": 1, "team_seats": 1, "phone_numbers": 1, "locations": 1}'
LACK='{"costs_not_configured": "Fake: not set yet", "loss": "Fake: test only", "below_target_margin": "Fake: test only", "overage_below_cost": "Fake: test only", "price_zero": "Fake: test only"}'
LEG0=$(as 3 "select public.zella_admin_plan_save('$BR', '$LEG', '$LACK', 'lock-legacy-r1') ->> 'result'")

BEFORE=$(snap)
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
AFTER=$(snap)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(snap)" = "$AFTER" ] && ok "applies again with no change (DB-2)" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(snap)" = "$BEFORE" ] && ok "rollback restores the four functions, the column and the archive exactly (DB-4)" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(snap)" = "$BEFORE" ] && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(snap)" = "$AFTER" ] && ok "applies again after the rollback, to the same state" || bad "re-apply"
[[ "$BEFORE" =~ ^[0-9a-f]{32}$ && "$AFTER" =~ ^[0-9a-f]{32}$ ]] || bad "snapshot failed: $BEFORE / $AFTER"
# a Custom request committed while the rollback runs waits for it, and then blocks it: never dropped (DB-4)
HO=$(mktemp)
( PGAPPNAME=zt_pcl_rb "${P[@]}" -c "begin; insert into public.custom_plan_requests (business_id, plan_values, idempotency_key, values_hash, requested_by)
    values ('$BA', '{}', 'race-custom-1', 'h', '${U}1'); $(hold zt_fg_rb) commit;" > "$HO" 2>&1 ) & BG=$!
if bgwait zt_pcl_rb; then RACE=$(PGAPPNAME=zt_fg_rb "${P[@]}" -f "$RB" 2>&1 | grep -c ROLLBACK_WOULD_LOSE_DATA); else bad "rollback race setup: the background save never started"; RACE=x; fi
wait $BG; SEEN=$(grep -c fg_seen:true "$HO"); rm -f "$HO"
[ "$SEEN" = 1 ] && [ "$RACE" = 1 ] && [ "$(q "select count(*) from public.custom_plan_requests where idempotency_key = 'race-custom-1'")" = 1 ] \
  && ok "a Custom request committed while the rollback waits on its lock blocks it (seen waiting); the request is kept" || bad "rollback race: blocked=$RACE seen=$SEEN"
q "delete from public.custom_plan_requests where idempotency_key = 'race-custom-1'" > /dev/null
# a save that has read the Custom requests and then writes a plan version, while the rollback runs: the rollback takes
# the locks its drops need before its checks, so it never deadlocks with the save; the plan version then blocks it
BZ=$(mk 'Test Lock Zulu'); LO=$(mktemp)
( PGAPPNAME=zt_pcl_dl "${P[@]}" -c "begin; select count(*) from public.custom_plan_requests; $(hold zt_fg_dl)
    insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, setup_fee_cents, minutes, texts, emails, team_seats,
      phone_numbers, locations, languages, idempotency_key, values_hash, created_by, catalog_version)
    values ('$BZ', 1, 'core', 'monthly', 23900, 19900, 200, 400, 1000, 2, 1, 1, array['en'], 'lock-race-z1', 'h', '${U}1', 'v11'); commit;" > "$LO" 2>&1 ) & BG=$!
if bgwait zt_pcl_dl; then RB_OUT=$(PGAPPNAME=zt_fg_dl "${P[@]}" -f "$RB" 2>&1); else bad "deadlock race setup: the background save never started"; RB_OUT=""; fi
wait $BG
DL=$(cat "$LO" <(echo "$RB_OUT") | grep -c deadlock); SEEN=$(grep -c fg_seen:true "$LO"); rm -f "$LO"
[ "$SEEN" = 1 ] && [ "$DL" = 0 ] && echo "$RB_OUT" | grep -q ROLLBACK_WOULD_LOSE_DATA && [ "$(q "select count(*) from public.business_plans where business_id = '$BZ'")" = 1 ] \
  && ok "a save that read the requests and then writes a plan version: no deadlock; the version is kept and blocks the rollback" || bad "rollback deadlock: deadlocks=$DL $(echo "$RB_OUT" | grep -m1 ERROR)"
q "delete from public.business_plans where business_id = '$BZ'" > /dev/null 2>&1
# a function this file makes that changed after it was applied is never overwritten by a re-run, nor dropped by the rollback
DRIFT=$(mktemp); cat > "$DRIFT" <<'SQL'
do $$ begin execute replace(pg_get_functiondef('public.zella_plan_evaluate_internal(jsonb)'::regprocedure),
  E'AS $function$\n', E'AS $function$\n-- changed after the migration\n'); end $$;
SQL
"${P[@]}" -f "$DRIFT" > /dev/null 2>&1 || bad "drift setup"
DR_APPLY=$("${P[@]}" -f "$F" 2>&1 | grep -c VERSION_MISMATCH); DR_RB=$("${P[@]}" -f "$RB" 2>&1 | grep -c ROLLBACK_DRIFT)
[ "$DR_APPLY" = 1 ] && [ "$DR_RB" = 1 ] && [ "$(q "select position('changed after the migration' in pg_get_functiondef('public.zella_plan_evaluate_internal(jsonb)'::regprocedure)) > 0")" = t ] \
  && ok "a changed internal evaluator: the re-run refuses (VERSION_MISMATCH), the rollback refuses (ROLLBACK_DRIFT), and it is kept" || bad "evaluator drift: apply=$DR_APPLY rollback=$DR_RB"
cat > "$DRIFT" <<'SQL'
do $$ begin execute replace(pg_get_functiondef('public.zella_plan_evaluate_internal(jsonb)'::regprocedure), E'-- changed after the migration\n', ''); end $$;
SQL
"${P[@]}" -f "$DRIFT" > /dev/null 2>&1; rm -f "$DRIFT"
[ "$(snap)" = "$AFTER" ] && ok "(the drifted evaluator put back)" || bad "drift restore"

# fake unit costs and a fake target so margins exist (SEC-4: obviously fake)
q "insert into public.voice_pricing (provider, unit_cost, effective_from) values ('other', 0.05, now() - interval '1 day')" > /dev/null
q "insert into public.platform_settings (key, value) values ('billing_rules', '{\"unit_costs\": {\"sms_part\": 1, \"email\": 0, \"phone_number_month\": 100, \"texting_registration_month\": 100}}')
   on conflict (key) do update set value = excluded.value" > /dev/null
base='"billing_interval": "monthly", "languages": ["en", "es"], "trial_enabled": false'
save() { as "$1" "select public.zella_admin_plan_save('$2', '{\"tier\": \"$3\", $base $4}'::jsonb, '${6:-{\}}'::jsonb, 'lock-key-$5') ->> '${7:-result}'"; }
row() { q "select tier || ':' || price_cents || ':' || setup_fee_cents || ':' || minutes || ':' || texts || ':' || emails || ':' || team_seats || ':' || phone_numbers || ':' || locations || ':' || coalesce(overage_cents_per_minute::text, '-') || ':' || coalesce(catalog_version, '-') from public.business_plans where business_id = '$1' order by version desc limit 1"; }

# ---- O4: Core, Nova, Apex from the price list
[ "$(save 3 "$BA" core "" a1)" = saved ] && [ "$(row "$BA")" = "core:23900:19900:200:400:1000:2:1:1:40:v11" ] \
  && ok "Core is filled from the price list (23900, 200 minutes, 2 users, 40 cents a minute) and records v11" || bad "core: $(row "$BA")"
[ "$(save 3 "$BB" apex "" b1)" = saved ] && [ "$(row "$BB")" = "apex:109900:79900:1750:1750:5000:1000:3:3:40:v11" ] \
  && ok "Apex: 1,750 minutes (P5), unlimited users saved as the column's maximum" || bad "apex: $(row "$BB")"
[ "$(as 3 "select public.zella_admin_plan_save('$BC', '{\"tier\": \"nova\", \"billing_interval\": \"yearly\", \"languages\": [\"en\"], \"trial_enabled\": false}', '{}', 'lock-key-c1') ->> 'result'")" = saved ] \
  && [ "$(row "$BC" | cut -d: -f2)" = 499000 ] && ok "Nova yearly takes the yearly list price" || bad "nova yearly: $(row "$BC")"
[ "$(save 3 "$BA" core ', "price_cents": 19900' a2)" = PRICE_LOCKED ] && ok "a lower Core price is refused (PRICE_LOCKED)" || bad "price edit"
[ "$(save 3 "$BA" core ', "minutes": 300' a3)" = PRICE_LOCKED ] && ok "more Core minutes are refused (PRICE_LOCKED)" || bad "minutes edit"
[ "$(save 1 "$BA" core ', "setup_fee_cents": 0' a4)" = PRICE_LOCKED ] && ok "even the owner can't edit a locked tier: the discount or an offer is the only way lower" || bad "owner edit"
[ "$(save 3 "$BA" core ', "price_cents": 23900, "minutes": 200' a5)" = saved ] && ok "sending the list's own values is fine" || bad "same values"
[ "$(save 3 "$BA" base ', "price_cents": 9900, "setup_fee_cents": 0, "minutes": 1, "texts": 1, "emails": 1, "team_seats": 1, "phone_numbers": 1, "locations": 1' a6)" = TIER_RETIRED ] \
  && [ "$(save 3 "$BA" pro ', "price_cents": 9900' a7)" = TIER_RETIRED ] && ok "base and pro can no longer be chosen (TIER_RETIRED)" || bad "retired tiers"
[ "$(as 3 "select public.zella_plan_evaluate('{\"tier\": \"base\", $base}') -> 'errors' ? 'tier'")" = t ] && ok "evaluate says the old tier isn't allowed" || bad "evaluate base"
[ "$LEG0" = saved ] && [ "$(as 3 "select public.zella_admin_plan_save('$BR', '$LEG', '$LACK', 'lock-legacy-r1') ->> 'result'")" = duplicate ] \
  && ok "a base save made before this file and retried after it answers duplicate, not TIER_RETIRED (BE-4)" || bad "legacy retry: $LEG0 $(as 3 "select public.zella_admin_plan_save('$BR', '$LEG', '$LACK', 'lock-legacy-r1')")"
[ "$(as 3 "select public.zella_admin_plan_save('$BR', '$(echo "$LEG" | sed 's/9900/9800/')', '$LACK', 'lock-legacy-r1')")" = IDEMPOTENCY_CONFLICT ] \
  && ok "the same old key with different values still conflicts" || bad "legacy conflict"
[ "$(as 3 "select public.zella_admin_plan_get('$BOLD') #>> '{plan,tier}'")" = base ] && ok "an old base plan still reads (history kept)" || bad "old plan read"

# ---- O4: Custom, by the owner, never below its from prices
cust() { save "$1" "$2" custom ", \"price_cents\": $3, \"setup_fee_cents\": $4, \"minutes\": 4000, \"texts\": 3500, \"emails\": 10000, \"team_seats\": 20, \"phone_numbers\": 5, \"locations\": 5" "$5" '{"minutes_high": "Fake reason five"}'; }
[ "$(cust 3 "$BC" 300000 199900 c2)" = pending_approval ] && [ "$(row "$BC" | cut -d: -f1)" = nova ] && ok "R1: a billing admin's Custom price is a request; the plan in force is unchanged" || bad "custom by billing"
[ "$(cust 1 "$BC" 249899 199900 c3)" = BELOW_FROM_PRICE ] && ok "Custom below its from price is refused (BELOW_FROM_PRICE)" || bad "below from"
[ "$(cust 1 "$BC" 249900 199899 c4)" = BELOW_FROM_PRICE ] && ok "and below its from setup fee" || bad "setup below from"
REQ=$(q "select id from public.custom_plan_requests where business_id = '$BC' and status = 'pending'")
[ "$(as 3 "select public.zella_admin_custom_plan_decide('$REQ', 'approve', null)")" = APPROVER_ONLY ] && ok "R1: a plain admin can't approve a Custom price" || bad "plain approve"
[ "$(as 5 "select public.zella_admin_approvals_page('{}') #>> '{rows,0,kind}'")" = custom_plan ] && [ "$(as 5 "select public.zella_admin_approvals_page('{}') #>> '{rows,0,detail,estimate}'")" = "" ] \
  && ok "the approvals queue lists it, with no cost for a non-owner" || bad "queue"
[ "$(as 1 "select public.zella_admin_custom_plan_decide('$REQ', 'approve', 'Fake: agreed') ->> 'status'")" = approved ] && [ "$(row "$BC" | cut -d: -f1,2,11)" = custom:300000:v11 ] \
  && [ "$(q "select created_by from public.business_plans where business_id = '$BC' order by version desc limit 1")" = "${U}3" ] \
  && ok "R1: the owner approves the billing admin's Custom price; the plan is saved, made by the requester" || bad "custom approve: $(row "$BC")"
[ "$(q "select count(*) from public.audit_logs where action = 'billing.custom_plan_decided' and entity_id = '$REQ' and user_id = '${U}1'")" = 1 ] \
  && [ "$(q "select new_data ->> 'approved_by' from public.audit_logs where action = 'billing.plan_saved' and business_id = '$BC' order by created_at desc limit 1")" = "${U}1" ] \
  && ok "the decision and the saved plan are audited with who asked and who approved" || bad "custom audit"
[ "$(cust 1 "$BC" 260000 199900 c6)" = pending_approval ] && REQ2=$(q "select id from public.custom_plan_requests where business_id = '$BC' and status = 'pending'") \
  && [ "$(as 1 "select public.zella_admin_custom_plan_decide('$REQ2', 'approve', null)")" = SECOND_PERSON_REQUIRED ] && ok "R1: the owner can't approve the owner's own Custom price" || bad "owner self custom"
[ "$(as 1 "select public.zella_admin_custom_plan_decide('$REQ', 'decline', null)")" = NOT_PENDING ] && ok "a decided request can't be decided again" || bad "re-decide"
# a Custom price waiting is shown by the plan step's read; a new one replaces it only when the admin confirmed that request
PGR=$(as 3 "select (public.zella_admin_plan_get('$BC') -> 'pending_request')::text")
[ -n "$REQ2" ] && [ "$(echo "$PGR" | jq -r '.id + ":" + (.values.price_cents|tostring) + ":" + .requested_by.email' 2>/dev/null)" = "$REQ2:260000:owner@lock.test" ] \
  && [ "$(echo "$PGR" | jq -r 'has("estimate")' 2>/dev/null)" = false ] && ok "the plan step's read shows the Custom price waiting: who asked, the price, no cost" || bad "pending request read: $PGR"
[ "$(cust 3 "$BC" 265000 199900 c6b)" = PENDING_REQUEST_EXISTS ] && [ "$(q "select status from public.custom_plan_requests where id = '$REQ2'")" = pending ] \
  && ok "a new Custom price while one waits is refused unless the admin confirms replacing it (PENDING_REQUEST_EXISTS); nothing is withdrawn" || bad "silent replace"
custr() { save "$1" "$2" custom ", \"price_cents\": $3, \"setup_fee_cents\": $4, \"minutes\": 4000, \"texts\": 3500, \"emails\": 10000, \"team_seats\": 20, \"phone_numbers\": 5, \"locations\": 5" "$5" "{\"minutes_high\": \"Fake reason five\", \"replace_pending_request\": \"$6\"}"; }
[ "$(custr 3 "$BC" 265000 199900 c6c 00000000-0000-0000-0000-000000000000)" = PENDING_REQUEST_EXISTS ] && ok "confirming a different request doesn't replace the one waiting" || bad "wrong confirm"
# lock order: a decision waits for the business's plan lock before it locks the request, as a save does, so a save that
# withdraws the request meanwhile never deadlocks with it
[ "$(custr 3 "$BC" 270000 199900 c7 "$REQ2")" = pending_approval ] && [ "$(q "select status from public.custom_plan_requests where id = '$REQ2'")" = withdrawn ] \
  && [ "$(q "select count(*) from public.audit_logs where action = 'billing.custom_plan_withdrawn' and entity_id = '$REQ2' and new_data ->> 'why' = 'replaced'")" = 1 ] \
  && ok "confirmed: the new Custom price replaces the one waiting, which is withdrawn with an audit row" || bad "confirmed replace"
REQ3=$(q "select id from public.custom_plan_requests where business_id = '$BC' and status = 'pending'")
LO=$(mktemp)
( PGAPPNAME=zt_pcl_dec "${P[@]}" -c "begin; select pg_advisory_xact_lock(hashtextextended('zella_business_plan:' || '$BC', 0)); $(hold zt_fg_dec)
    update public.custom_plan_requests set status = 'withdrawn', note = 'A newer Custom price was asked for' where id = '$REQ3'; commit;" > "$LO" 2>&1 ) & BG=$!
if bgwait zt_pcl_dec; then DEC=$(PGAPPNAME=zt_fg_dec as 1 "select public.zella_admin_custom_plan_decide('$REQ3', 'approve', 'Fake: agreed') ->> 'status'"); else bad "lock order setup: the background save never started"; DEC=x; fi
wait $BG
DL=$(grep -c deadlock "$LO"); SEEN=$(grep -c fg_seen:true "$LO"); rm -f "$LO"
[ "$SEEN" = 1 ] && [ "$DL" = 0 ] && [ "$DEC" = NOT_PENDING ] && [ "$(q "select status from public.custom_plan_requests where id = '$REQ3'")" = withdrawn ] \
  && ok "a decision waits for a save holding the plan lock, then sees the request withdrawn (NOT_PENDING); no deadlock" || bad "lock order: deadlocks=$DL decide=$DEC"

# a standard tier saved while a Custom price waits withdraws that request (audited), so it can never replace the newer plan
BW=$(mk 'Test Lock Whiskey')
[ "$(cust 3 "$BW" 300000 199900 w1)" = pending_approval ] && RW=$(q "select id from public.custom_plan_requests where business_id = '$BW' and status = 'pending'")
[ -n "$RW" ] && [ "$(save 3 "$BW" core "" w2 "" withdrawn_request_id)" = "$RW" ] && [ "$(q "select status from public.custom_plan_requests where id = '$RW'")" = withdrawn ] \
  && [ "$(q "select count(*) from public.audit_logs where action = 'billing.custom_plan_withdrawn' and entity_id = '$RW' and new_data ->> 'why' = 'standard_plan_saved'")" = 1 ] \
  && [ "$(as 1 "select public.zella_admin_custom_plan_decide('$RW', 'approve', null)")" = NOT_PENDING ] \
  && ok "saving Core while a Custom price waits withdraws it (audited); it can't be approved afterwards" || bad "standard save withdraw: $RW"

# ---- O3: costs and margins for the owner only, after the discount
EV="{\"tier\": \"core\", $base}"
[ "$(as 3 "select (public.zella_plan_evaluate('$EV') -> 'estimate') ? 'margin_percent'")" = f ] && [ "$(as 3 "select public.zella_plan_evaluate('$EV') ->> 'costs_visible'")" = false ] \
  && [ "$(as 3 "select (public.zella_plan_evaluate('$EV') -> 'estimate') ? 'monthly_cost_cents'")" = f ] && ok "a billing admin's estimate has no cost or margin" || bad "billing admin sees costs"
[ "$(as 5 "select (public.zella_plan_evaluate('$EV') -> 'estimate') ->> 'monthly_revenue_cents'")" = 23900 ] && ok "a billing.view admin still sees the price" || bad "reader price"
VOICE="(select sum(unit_cost) * 100 from (select distinct on (provider) unit_cost from public.voice_pricing where component = 'per_minute' and currency = 'USD'
         and effective_from <= now() order by provider, effective_from desc) x)"
# Core: 23900 a month; 200 minutes, 400 texts at 1, 1000 emails at 0, 1 number at 100, 1 location's registration at 100
EXPM=$(q "select round((23900 - ($VOICE * 200 + 400 * 1 + 1000 * 0 + 1 * 100 + 1 * 100)) * 100 / 23900, 1)")
GOTM=$(as 1 "select jsonb_typeof(public.zella_plan_evaluate('$EV') #> '{estimate,margin_percent}') || ':' || (public.zella_plan_evaluate('$EV') #>> '{estimate,margin_percent}')")
[ -n "$EXPM" ] && [ "$GOTM" = "number:$EXPM" ] && ok "the owner sees cost and margin: the margin is the number the seeded costs give ($EXPM%)" || bad "owner estimate: $GOTM vs $EXPM"
[ "$(as 1 "select public.zella_plan_evaluate('{\"tier\": \"core\", $base, \"discount_bp\": 1000}') #>> '{estimate,monthly_revenue_cents}'")" = 21510 ] \
  && ok "the margin is worked out after the discount (10%: revenue 21510)" || bad "after discount"
[ "$(as 1 "select public.zella_plan_evaluate('$EV') #>> '{estimate,target_margin_percent}'")" = "" ] && ok "with no target set by the owner there is no default target" || bad "target default"
q "update public.platform_settings set value = value || '{\"target_margin_percent\": 42}' where key = 'billing_rules'" > /dev/null
[ "$(as 1 "select public.zella_plan_evaluate('$EV') #>> '{estimate,target_margin_percent}'")" = 42 ] && ok "the target is the owner's platform setting" || bad "target setting"
[ "$(as 3 "select (public.zella_admin_plan_get('$BA') -> 'settings') ? 'target_margin_percent'")" = f ] && [ "$(as 3 "select public.zella_admin_plan_get('$BA') #>> '{plan,estimate}'")" = "" ] \
  && ok "the plan step's read gives a billing admin no target or estimate" || bad "plan_get billing"
EXPC=$(q "select round($VOICE * b.minutes + b.texts * 1 + b.emails * 0 + b.phone_numbers * 100 + b.locations * 100) from public.business_plans b where b.business_id = '$BA' order by version desc limit 1")
GOT=$(as 1 "select jsonb_typeof(public.zella_admin_plan_get('$BA') #> '{plan,estimate,monthly_cost_cents}') || ':' || (public.zella_admin_plan_get('$BA') #>> '{plan,estimate,monthly_cost_cents}')")
[ -n "$EXPC" ] && [ "$GOT" = "number:$EXPC" ] && ok "the owner gets the estimate: a number, the seeded costs ($EXPC cents)" || bad "plan_get owner: $GOT vs $EXPC"
# unit costs: a missing, text or negative cost is left out of the estimate and marks it incomplete; a valid 0 counts
q "update public.platform_settings set value = jsonb_set(value, '{unit_costs}', '{\"sms_part\": \"abc\", \"email\": -1, \"phone_number_month\": 0}') where key = 'billing_rules'" > /dev/null
UC=$(as 1 "select public.zella_plan_evaluate('$EV')")
EXPV=$(q "select round($VOICE * 200)")
[ "$(echo "$UC" | jq -c '[.estimate.monthly_cost_cents, .estimate.costs_complete, ([.warnings[] | select(.code == "costs_not_configured") | .detail[]] | sort)]')" = "[$EXPV,false,[\"email\",\"sms_part\",\"texting_registration_month\"]]" ] \
  && ok "unit costs: missing, text or negative ones are left out (no error, no null total) and listed as not configured" || bad "unit costs: $(echo "$UC" | jq -c '[.estimate, .warnings]')"
q "update public.platform_settings set value = jsonb_set(value, '{unit_costs}', '{\"sms_part\": 1, \"email\": 0, \"phone_number_month\": 100, \"texting_registration_month\": 100}') where key = 'billing_rules'" > /dev/null
as 3 "select public.zella_admin_plan_discount_set('$BA', 1000, 'lock-disc-a1')" > /dev/null
[ "$(as 1 "select public.zella_admin_plan_get('$BA') #>> '{plan,margin_after_discount,monthly_revenue_cents}'")" = 21510 ] \
  && ok "the owner's margin uses the fee after the discount in force" || bad "margin after discount: $(as 1 "select public.zella_admin_plan_get('$BA') -> 'plan'")"
[ "$(as 3 "select public.zella_admin_plan_save('$BB', '{\"tier\": \"nova\", $base}', '{}', 'lock-key-b2') ? 'estimate'")" = t ] \
  && [ "$(as 3 "select public.zella_admin_plan_save('$BB', '{\"tier\": \"nova\", $base}', '{}', 'lock-key-b3') ->> 'estimate'")" = "" ] && ok "the save answer carries no estimate for a billing admin" || bad "save answer"
[ "$(q "select count(*) from public.audit_logs where action = 'billing.plan_saved' and business_id = '$BB' and (new_data ? 'estimate' or coalesce(old_data, '{}') ? 'estimate')")" = 0 ] \
  && ok "the audit row keeps the plan, never its cost or margin" || bad "audit estimate"

# ---- roles and cross-business
[ "$(save 4 "$BA" core "" x1)" = NOT_ALLOWED ] && ok "a business's own owner can't save a plan" || bad "member save"
[ "$(as 4 "select public.zella_plan_evaluate_internal('$EV')")" = permission ] && ok "the full evaluate is server only" || bad "internal grant"
[ "$(as 4 "select public.zella_admin_plan_get('$BB')")" = NOT_ALLOWED ] && ok "cross-business: a member can't read another business's plan" || bad "member read"

# ---- a retry after a new price list is current: the same request answers duplicate, a different one still conflicts (BE-4)
V12=$(mktemp); cat > "$V12" <<'SQL'
begin;
insert into public.pricing_catalog_versions select (jsonb_populate_record(null::public.pricing_catalog_versions, to_jsonb(v) || '{"version": "v99", "is_current": false}')).*
  from public.pricing_catalog_versions v where version = 'v11';
do $$ declare t text; begin
  insert into public.pricing_plans select (jsonb_populate_record(null::public.pricing_plans, to_jsonb(x) || jsonb_build_object('catalog_version', 'v99')
      || case when x.tier = 'core' then jsonb_build_object('monthly_price_cents', x.monthly_price_cents + 2000) else '{}'::jsonb end)).*
    from public.pricing_plans x where catalog_version = 'v11';
  foreach t in array array['pricing_plan_limits', 'pricing_overage', 'pricing_addons', 'pricing_addon_plans', 'pricing_automation_packs',
                           'pricing_automation_pack_plans', 'pricing_automations'] loop
    if to_regclass('public.' || t) is not null then
      execute format('insert into public.%1$I select (jsonb_populate_record(null::public.%1$I, to_jsonb(x) || %2$L::jsonb)).* from public.%1$I x where catalog_version = %3$L',
                     t, '{"catalog_version": "v99"}', 'v11');
    end if;
  end loop;
end $$;
update public.pricing_catalog_versions set is_current = false where version = 'v11';
update public.pricing_catalog_versions set is_current = true where version = 'v99';
commit;
SQL
"${P[@]}" -f "$V12" > /dev/null 2>&1 || bad "a test price list v99 could not be made current: $("${P[@]}" -f "$V12" 2>&1 | grep -m1 ERROR)"
rm -f "$V12"
[ "$(save 3 "$BA" core "" a1)" = duplicate ] && ok "a Core retry with the same request after a new price list: duplicate, not a conflict" || bad "retry a1: $(save 3 "$BA" core "" a1)"
[ "$(save 3 "$BA" core ', "price_cents": 23900, "minutes": 200' a5)" = duplicate ] && ok "a retry that sent the old list price: duplicate, not PRICE_LOCKED" || bad "retry a5: $(save 3 "$BA" core ', "price_cents": 23900, "minutes": 200' a5)"
[ "$(q "select monthly_price_cents from public.pricing_plans p join public.pricing_catalog_versions v on v.version = p.catalog_version and v.is_current where tier = 'core'")" = 25900 ] \
  && [ "$(save 3 "$BA" core ', "minutes": 200' a1)" = IDEMPOTENCY_CONFLICT ] && ok "the same key with a different request still conflicts" || bad "retry conflict"
[ "$(cust 3 "$BC" 300000 199900 c2)" = duplicate ] && ok "a Custom retry after a new price list: duplicate" || bad "custom retry: $(cust 3 "$BC" 300000 199900 c2)"
q "begin; update public.pricing_catalog_versions set is_current = false where version = 'v99';
   update public.pricing_catalog_versions set is_current = true where version = 'v11'; commit;" > /dev/null 2>&1 || bad "v11 could not be made current again"

out=$("${P[@]}" -f "$RB" 2>&1); echo "$out" | grep -q ROLLBACK_WOULD_LOSE_DATA && [ "$(row "$BA" | cut -d: -f11)" = v11 ] \
  && ok "the rollback refuses while plan versions record their price list version" || bad "rollback with data: $out"

# ---- deploy order: sql/zella_stripe_plan_guard.sql after this file, on a fresh copy
"$REPO/tests/lib/build_live.sh" $DB2 > /dev/null || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB2)
for f in zella_admin_plans_page zella_pricing_v11 zella_offers_owner_only zella_plan_discount_rule zella_plan_catalog_lock; do
  "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || bad "stripe guard setup: $f.sql"
done
SG="$REPO/sql/zella_stripe_plan_guard.sql"; SGRB="$REPO/sql/rollback/zella_stripe_plan_guard_rollback.sql"
bodies() { q "select string_agg(proname || ':' || md5(prosrc), ',' order by proname) from pg_proc where proname in ('zella_admin_plan_get', 'zella_admin_plan_save')"; }
CL_BODIES=$(bodies)
[ "$CL_BODIES" = "zella_admin_plan_get:4999f3e4fc3b69ac3a7a0d07917057c0,zella_admin_plan_save:a29651904dab66ada3b4aa757db60955" ] || bad "stripe guard setup: not this file's versions ($CL_BODIES)"
for i in 1 2; do out=$("${P[@]}" -f "$SG" 2>&1) || bad "stripe guard apply $i on this file's versions: $(echo "$out" | grep -m1 ERROR)"; done
[ "$(bodies)" = "zella_admin_plan_get:d5afbad0c2fabbafc8a0e133b5b1d27d,zella_admin_plan_save:acb07242a7ac9bbe057479e3b91a0fe2" ] \
  && ok "the Stripe plan guard applies twice on this file's two functions (deploy order)" || bad "stripe guard version: $(bodies)"
q "insert into auth.users (id, email, invited_at) values ('${U}3','billing@lock.test',now());
   insert into public.platform_admins (user_id, role) values ('${U}3','billing_admin');
   delete from public.platform_role_permissions where role = 'billing_admin';
   insert into public.platform_role_permissions (role, permission) values ('billing_admin','billing.view'), ('billing_admin','billing.manage')" > /dev/null
BS=$(mk 'Test Lock Stripe'); BN=$(mk 'Test Lock Local')
SPL=$(q "insert into public.plans (name, slug, limits) values ('Test stripe plan', 'test-lock-stripe', '{}') returning id" | head -1)
q "insert into public.subscriptions (business_id, plan_id, status, provider, current_period_start, current_period_end)
   values ('$BS', '$SPL', 'active', 'stripe', now() - interval '1 day', now() + interval '29 days')" > /dev/null || bad "stripe guard: test subscription"
[ "$(as 3 "select public.zella_admin_plan_get('$BS') ->> 'stripe_managed'")/$(as 3 "select public.zella_admin_plan_get('$BN') ->> 'stripe_managed'")" = true/false ] \
  && ok "the plan step says stripe_managed for a business paying through Stripe only" || bad "stripe_managed: $(as 3 "select public.zella_admin_plan_get('$BS')")"
NOVA='{"tier": "nova", "billing_interval": "yearly", "languages": ["en"], "trial_enabled": false}'
[ "$(as 3 "select public.zella_admin_plan_save('$BS', '$NOVA', '{}', 'lock-key-sg1') ->> 'result'")" = STRIPE_PLAN_MANAGED ] \
  && [ "$(q "select count(*) from public.business_plans where business_id = '$BS'")" = 0 ] \
  && ok "a catalog plan save for a Stripe business is refused (STRIPE_PLAN_MANAGED), nothing saved" || bad "stripe refusal: $(as 3 "select public.zella_admin_plan_save('$BS', '$NOVA', '{}', 'lock-key-sg2')")"
[ "$(as 3 "select public.zella_admin_plan_save('$BN', '$NOVA', '{}', 'lock-key-sg3') ->> 'result'")" = saved ] \
  && ok "a business not paying through Stripe still saves a catalog plan" || bad "local save: $(as 3 "select public.zella_admin_plan_save('$BN', '$NOVA', '{}', 'lock-key-sg4')")"
for i in 1 2; do out=$("${P[@]}" -f "$SGRB" 2>&1) || bad "stripe guard rollback $i: $(echo "$out" | grep -m1 ERROR)"; done
[ "$(bodies)" = "$CL_BODIES" ] && ok "its rollback (twice) gives this file's two functions back exactly" || bad "stripe guard rollback: $(bodies)"

echo "$passes passed, $fails failed"
[ "$fails" = 0 ]
