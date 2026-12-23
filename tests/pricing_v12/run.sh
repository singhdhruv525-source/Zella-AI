#!/usr/bin/env bash
# sql/zella_pricing_v12.sql (owner decisions D-277, 9 Dec 2026, and D-313, 15 Dec 2026): the price list v12 is v11 with
# no monthly limit on pack minutes for Nova and Apex, and the two way AI texting add-on (ai_texting: $19 a month, at most
# one, on Core and Nova; included on Apex; per business in the Custom plan). On ISOLATED copies of production's structure
# (tests/lib/build_live.sh, then tests/lib/pending_until.sh for the pending files before it), never production.
# Checks:
#   - before the migration the behavior checks fail (Nova and Apex are capped at 1,500 and 3,000 pack minutes; there
#     is no ai_texting add-on, so choosing it is refused, UNKNOWN_ADDON);
#   - the migration refuses any isolation level but read committed, applies, and applies again with no change;
#   - v12 is current and published, based on v11, which is superseded; every v12 row is v11's except the two limits;
#   - the add-on rules (zella_addons_check, sql/zella_business_addons.sql) let Nova and Apex add any number of minute
#     packs, while Core keeps 2 packs a month and 500 pack minutes (PACK_LIMIT);
#   - ai_texting: Core and Nova may choose one at $19 a month, a second is refused (QUANTITY_LIMIT), Apex has it
#     included (INCLUDED_IN_PLAN) and Custom prices it in its contract (CONTRACT_PRICED);
#   - one audit row (pricing.catalog_published) names the three changes;
#   - the rollback, run twice through sql/rollback/run.sh, restores the catalog, the version rows, the triggers and the
#     structure exactly; it refuses (ROLLBACK_BLOCKED) while a later version points at v12; an add-on chosen while it
#     runs never deadlocks with it; the file applies again;
#   - the migration refuses while a draft exists or when the current version isn't v11 (VERSION_MISMATCH);
#   - on a database with v11 only (production's state just before sql/zella_pricing_versions.sql, built with
#     tests/lib/build_live.sh --until), it applies and rolls back exactly too.
# ZPG_COLLATION=icu:und (optional, sql/baseline/restore.sh) builds both copies with ICU's root collation, as production
# sorts text: the file's content md5s must not depend on the database's collation (production refused the file with
# VERSION_MISMATCH on 21 Dec 2026 when its rows sorted differently there). Each run checks and prints the collation.
# BASE=<database> (optional) copies an existing database (for example one built to production's state with the pending
# files before this one) instead of building one; the copy is this run's own and is dropped at the end.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
. "$REPO/tests/lib/collation.sh"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
ZSFX="$$_$RANDOM"; DB=${DB:-zv12p_$ZSFX}; DB2=${DB}_v11only
. "$REPO/tests/lib/own_state.sh" zella_pricing_v12   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zv12p_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
zclaim_on_exit() { "${P[@]}" -d postgres -c "drop database if exists $DB2" > /dev/null 2>&1; }
F="$REPO/sql/zella_pricing_v12.sql"; RB="$REPO/sql/rollback/zella_pricing_v12_rollback.sql"
# production has v11, the price list versions and the add-on rules applied (sql/MANIFEST); the pending files that come
# before this one in the deploy order are applied on top, as a deploy would meet them
if [ -n "${BASE:-}" ]; then
  "${P[@]}" -d postgres -c "create database $DB template $BASE" > /dev/null || { echo "FAIL copy $BASE"; exit 1; }
  zclaim_record   # the copy is this run's: tests/lib/name_claim.sh drops it at the end, by its OID
else
  zclaim_build ${zown_until:+--until "$zown_until"} || { echo "FAIL build"; exit 1; }
fi
# the v11-only copy: production just before sql/zella_pricing_versions.sql (v11 published, no lifecycle columns)
"$REPO/tests/lib/build_live.sh" "$DB2" --until zella_pricing_versions > /dev/null || { echo "FAIL build $DB2 (until zella_pricing_versions)"; exit 1; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
# both copies have the collation asked for (ZPG_COLLATION, default C): a run never claims ICU it didn't have
for d in "$DB" "$DB2"; do
  coll=$("${P[@]}" -d "$d" -c "select case when datlocprovider = 'i' then 'icu:' || coalesce(to_jsonb(d) ->> 'datlocale', to_jsonb(d) ->> 'daticulocale') else datcollate end from pg_database d where datname = current_database()")
  zella_collation_matches "${ZPG_COLLATION:-C}" "$coll" && ok "$d has the collation ${ZPG_COLLATION:-C}" || bad "$d has the collation '$coll', not ${ZPG_COLLATION:-C}"
done
q() { "${P[@]}" -d "${QDB:-$DB}" -c "$1"; }
apply() { "${P[@]}" -d "${QDB:-$DB}" -f "$F" 2>&1; }
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "${QDB:-$DB}" -q 2>&1; }
FP=$(grep -v '^--' "$REPO/sql/live/fingerprint.sql" | tr -d ';')
# the structure, every catalog row with its version, the version rows (lifecycle columns; of the times, only whether
# superseded_at is set),
# the catalog triggers' enabled state, function bodies and grants
snap() { local o; o=$(q "select md5(string_agg(x, '|' order by x)) from (
    select grp || hash || items as x from ($FP) f
    union all select 'v:' || (to_jsonb(v) - 'published_at' - 'created_at' - 'superseded_at')::text || (to_jsonb(v) ->> 'superseded_at' is null)::text from public.pricing_catalog_versions v
    union all select 'l:' || to_jsonb(l)::text from public.pricing_plan_limits l
    union all select 'p:' || to_jsonb(x)::text from public.pricing_plans x
    union all select 'a:' || to_jsonb(x)::text from public.pricing_addons x
    union all select 'ap:' || to_jsonb(x)::text from public.pricing_addon_plans x
    union all select 'o:' || to_jsonb(x)::text from public.pricing_overage x
    union all select 'k:' || to_jsonb(x)::text from public.pricing_automation_packs x
    union all select 'kp:' || to_jsonb(x)::text from public.pricing_automation_pack_plans x
    union all select 'au:' || to_jsonb(x)::text from public.pricing_automations x
    union all select 't:' || tgname || tgrelid::regclass::text || tgenabled::text from pg_trigger where not tgisinternal
    union all select md5(pg_get_functiondef(p.oid)) || coalesce(p.proacl::text, '') from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public') s") \
    && [[ $o =~ ^[0-9a-f]{32}$ ]] || { zclaim_fail "the snapshot could not be read"; o="unreadable_$RANDOM$RANDOM"; }; echo "$o"; }
lim() { q "select l.plan_code || '=' || coalesce(l.value::text, 'unlimited') from public.pricing_plan_limits l join public.pricing_catalog_versions v on v.version = l.catalog_version and v.is_current
            where l.limit_key = '$1' order by 1" | paste -sd,; }
# the add-on rules as the server runs them, on the current price list: ok, or the refusal and its detail
check() { q "do \$\$ declare v text; m text; d text; begin select version into v from public.pricing_catalog_versions where is_current;
    perform public.zella_addons_check(v, '$1', '$2'::jsonb, array(select jsonb_object_keys('$2'::jsonb)), true);
    raise notice 'ok';
    exception when others then get stacked diagnostics m = message_text, d = pg_exception_detail; raise notice '%:%', m, d; end \$\$" 2>&1 | sed -n 's/.*NOTICE:  //p' | head -1; }
# the ai_texting add-on on the current price list: its catalog row, then each plan's availability, price and most
texting() { q "select coalesce((select a.kind || ':' || a.name || ':' || a.price_cents || ':' || a.billing || ':' || a.popular from public.pricing_addons a
                  join public.pricing_catalog_versions v on v.version = a.catalog_version and v.is_current where a.addon_code = 'ai_texting'), 'none') || '|' ||
               coalesce((select string_agg(ap.plan_code || '=' || ap.availability || ':' || coalesce(ap.price_cents::text, '-') || ':' || coalesce(ap.max_quantity::text, '-'), ',' order by ap.plan_code)
                  from public.pricing_addon_plans ap join public.pricing_catalog_versions v on v.version = ap.catalog_version and v.is_current where ap.addon_code = 'ai_texting'), 'none')"; }
TEXTING='service:Two way AI texting:1900:monthly:false|plan_apex=included:-:-,plan_core=price:1900:1,plan_custom=contract:-:-,plan_nova=price:1900:1'
behavior() {
  [ "$(texting)" = "$TEXTING" ] || return 1
  [ "$(lim pack_minutes_per_month_max)" = "plan_apex=unlimited,plan_core=500,plan_nova=unlimited" ] || return 1
  [ "$(lim minute_packs_per_month_max)" = "plan_apex=unlimited,plan_core=2,plan_nova=unlimited" ] || return 1
  [ "$(check plan_nova '{"minutes_1000": 5}')" = ok ] && [ "$(check plan_apex '{"minutes_1000": 10, "minutes_500": 3}')" = ok ]
}

if ! zown_now; then
# ---- red first: before the migration
behavior && bad "the behavior checks passed without the migration" || ok "before: Nova and Apex are capped ($(lim pack_minutes_per_month_max))"
[ "$(check plan_nova '{"minutes_1000": 2}')" = "PACK_LIMIT:pack_minutes_per_month_max" ] && ok "before: Nova adding 2,000 pack minutes is refused (PACK_LIMIT)" || bad "before nova: $(check plan_nova '{"minutes_1000": 2}')"
[ "$(texting)" = "none|none" ] && [ "$(check plan_core '{"ai_texting": 1}')" = "UNKNOWN_ADDON:ai_texting" ] \
  && ok "before: there is no two way AI texting add-on; Core choosing it is refused (UNKNOWN_ADDON)" || bad "before ai_texting: $(texting) / $(check plan_core '{"ai_texting": 1}')"
before=$(snap)
out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' apply); [[ "$out" == *ISOLATION_REQUIRED* ]] && [ "$(snap)" = "$before" ] && ok "refuses outside read committed, nothing changed" || bad "isolation: $out"
# a draft the owner is working on: refused, nothing changed
q "insert into public.pricing_catalog_versions (version, currency, is_current, status, based_on) values ('v12', 'USD', false, 'draft', 'v11')" > /dev/null
d1=$(snap); out=$(apply); [[ "$out" == *VERSION_MISMATCH* ]] && [ "$(snap)" = "$d1" ] && ok "refuses while a draft exists (VERSION_MISMATCH)" || bad "draft: $out"
q "begin; select set_config('zella.pricing_lifecycle', 'on', true); delete from public.pricing_catalog_versions where version = 'v12'; commit;" > /dev/null
[ "$(snap)" = "$before" ] || bad "the test draft was not removed"

# ---- apply
out=$(apply) && after=$(snap) && [ "$after" != "$before" ] && ok "applies" || bad "apply: $out"
apply > /dev/null && [ "$(snap)" = "$after" ] && ok "applies again with no change (DB-2)" || bad "second apply changed something"
fi
behavior && ok "Nova and Apex: no limit on pack minutes; Core keeps 500 pack minutes and 2 packs" || bad "behavior: $(lim pack_minutes_per_month_max) / $(lim minute_packs_per_month_max)"
[ "$(check plan_nova '{"minutes_1000": 5}')" = ok ] && [ "$(check plan_apex '{"minutes_1000": 10, "minutes_500": 3}')" = ok ] \
  && ok "the add-on rules let Nova add 5,000 and Apex 11,500 pack minutes in a month" || bad "nova/apex check: $(check plan_nova '{"minutes_1000": 5}') $(check plan_apex '{"minutes_1000": 10, "minutes_500": 3}')"
[ "$(check plan_core '{"minutes_100": 3}')" = "PACK_LIMIT:minute_packs_per_month_max" ] && ok "Core: a third minute pack is refused (PACK_LIMIT)" || bad "core 3 packs: $(check plan_core '{"minutes_100": 3}')"
[ "$(check plan_core '{"minutes_1000": 1}')" = "PACK_LIMIT:pack_minutes_per_month_max" ] && ok "Core: 1,000 pack minutes is refused above 500 (PACK_LIMIT)" || bad "core 1000: $(check plan_core '{"minutes_1000": 1}')"
[ "$(check plan_core '{"minutes_250": 2}')" = ok ] && ok "Core: 2 packs of 250 minutes are allowed" || bad "core 2x250: $(check plan_core '{"minutes_250": 2}')"
# two way AI texting (D-313)
[ "$(texting)" = "$TEXTING" ] && ok "ai_texting: a \$19 a month service; Core and Nova \$19, at most 1; Apex included; Custom in its contract" || bad "ai_texting rows: $(texting)"
[ "$(check plan_core '{"ai_texting": 1}')" = ok ] && [ "$(check plan_nova '{"ai_texting": 1}')" = ok ] && ok "ai_texting: Core and Nova may choose one" || bad "ai_texting 1: $(check plan_core '{"ai_texting": 1}') $(check plan_nova '{"ai_texting": 1}')"
[ "$(check plan_core '{"ai_texting": 2}')" = "QUANTITY_LIMIT:ai_texting" ] && [ "$(check plan_nova '{"ai_texting": 2}')" = "QUANTITY_LIMIT:ai_texting" ] \
  && ok "ai_texting: a second one is refused on Core and Nova (QUANTITY_LIMIT)" || bad "ai_texting 2: $(check plan_core '{"ai_texting": 2}') $(check plan_nova '{"ai_texting": 2}')"
[ "$(check plan_apex '{"ai_texting": 1}')" = "INCLUDED_IN_PLAN:ai_texting" ] && ok "ai_texting: Apex has it included (INCLUDED_IN_PLAN)" || bad "ai_texting apex: $(check plan_apex '{"ai_texting": 1}')"
[ "$(check plan_custom '{"ai_texting": 1}')" = "CONTRACT_PRICED:ai_texting" ] && ok "ai_texting: Custom decides it in its own plan (CONTRACT_PRICED)" || bad "ai_texting custom: $(check plan_custom '{"ai_texting": 1}')"
[ "$(q "select (select max(sort_order) from public.pricing_addons where catalog_version = 'v11') + 1 = sort_order from public.pricing_addons where catalog_version = 'v12' and addon_code = 'ai_texting'")" = t ] \
  && ok "ai_texting: listed after v11's last add-on" || bad "ai_texting sort order"
[ "$(q "select string_agg(version || ':' || status || ':' || is_current || ':' || coalesce(based_on, '-') || ':' || coalesce(publish_scope, '-') || ':' || (superseded_at is not null), ',' order by version) from public.pricing_catalog_versions")" \
  = "v11:superseded:false:-:-:true,v12:published:true:v11:new_only:false" ] && ok "v12 is published and current, based on v11; v11 is superseded" || bad "versions: $(q "select string_agg(version || ':' || status || ':' || is_current, ',') from public.pricing_catalog_versions")"
# every v12 row is v11's, except the two limits
diffs=""
for t in pricing_plans pricing_plan_limits pricing_addons pricing_addon_plans pricing_overage pricing_automation_packs pricing_automation_pack_plans pricing_automations; do
  n=$(q "select count(*) from ((select to_jsonb(x) - 'catalog_version' from public.$t x where catalog_version = 'v11' except all select to_jsonb(x) - 'catalog_version' from public.$t x where catalog_version = 'v12')
                               union all (select to_jsonb(x) - 'catalog_version' from public.$t x where catalog_version = 'v12' except all select to_jsonb(x) - 'catalog_version' from public.$t x where catalog_version = 'v11')) d")
  [ "$n" = 0 ] || diffs="$diffs $t:$n"
done
[ "$diffs" = " pricing_plan_limits:4 pricing_addons:1 pricing_addon_plans:4" ] && ok "every v12 row is v11's except Nova's and Apex's pack minutes and the new ai_texting rows (Apex \$1,099, 1,750 minutes, rollover 40/120/350, Custom threshold, text allowances and overage unchanged)" || bad "differences:$diffs"
[ "$(q "select string_agg(plan_code || ':' || limit_key || ':' || coalesce(value::text, 'null') || ':' || unlimited, ',' order by plan_code) from public.pricing_plan_limits where catalog_version = 'v12' and limit_key = 'pack_minutes_per_month_max'")" \
  = "plan_apex:pack_minutes_per_month_max:null:true,plan_core:pack_minutes_per_month_max:500:false,plan_nova:pack_minutes_per_month_max:null:true" ] && ok "the two limits are written as unlimited (value null)" || bad "limit rows"
[ "$(q "select count(*) || ':' || (new_data -> 'changes')::text from public.audit_logs where action = 'pricing.catalog_published' and new_data ->> 'version' = 'v12' group by new_data")" \
  = '1:[{"new": "unlimited", "old": 1500, "plan": "plan_nova", "limit": "pack_minutes_per_month_max"}, {"new": "unlimited", "old": 3000, "plan": "plan_apex", "limit": "pack_minutes_per_month_max"}, {"new": {"billing": "monthly", "plan_apex": "included", "plan_core": "price, at most 1", "plan_nova": "price, at most 1", "plan_custom": "contract", "price_cents": 1900}, "addon": "ai_texting"}]' ] \
  && ok "one audit row (pricing.catalog_published) names the three changes" || bad "audit row: $(q "select new_data from public.audit_logs where action = 'pricing.catalog_published' and new_data ->> 'version' = 'v12'")"
# the catalog is still frozen after the publish
out=$(q "update public.pricing_plan_limits set value = 1 where catalog_version = 'v12' and plan_code = 'plan_core' and limit_key = 'pack_minutes_per_month_max'" 2>&1); [[ "$out" == *IMMUTABLE* ]] && ok "v12's rows are frozen like every published version (IMMUTABLE)" || bad "immutable: $out"

# ---- rollback
q "insert into public.pricing_catalog_versions (version, currency, is_current, status, based_on) values ('v13', 'USD', false, 'draft', 'v12')" > /dev/null
if ! zown_now; then
d2=$(snap); out=$(rollback); [[ "$out" == *ROLLBACK_BLOCKED* ]] && [ "$(snap)" = "$d2" ] && ok "the rollback refuses while a later version is based on v12 (ROLLBACK_BLOCKED), nothing changed" || bad "blocked: $out"
q "begin; select set_config('zella.pricing_lifecycle', 'on', true); delete from public.pricing_catalog_versions where version = 'v13'; commit;" > /dev/null
out=$(PGOPTIONS='-c default_transaction_isolation=serializable' rollback); [[ "$out" == *ISOLATION_REQUIRED* ]] && [ "$(snap)" = "$after" ] && ok "the rollback refuses outside read committed" || bad "rollback isolation: $out"
# without the price list table at all (CodeAnt on #758): the rollback says it has nothing to do, never "relation does
# not exist". Its body runs in a transaction that hides the table and is rolled back, so nothing changes
out=$(printf 'begin;\nalter table public.pricing_catalog_versions rename to zv12_pcv_hidden;\n%s\nrollback;\n' "$(sed -e '/^begin;$/d' -e '/^commit;$/d' "$RB")" \
  | "${P[@]}" -d "$DB" -f - 2>&1)
[[ "$out" == *"already rolled back, nothing to do"* && "$out" != *ERROR* ]] && [ "$(snap)" = "$after" ] \
  && ok "the rollback with no price list table: already rolled back, nothing to do (no error)" || bad "no table: $out"
# CodeAnt on #758 (rollback:55): an add-on chosen while the rollback runs never deadlocks with it. The insert holds
# business_addons and then needs pricing_addons for its foreign key; the rollback held the catalog and then waited on
# business_addons. A third session holds business_plans, so the rollback stops after the catalog (the old order) until
# the insert waits too; then it lets go. The add-on is on v12, so once it commits the rollback refuses, nothing changed
DLB=e7120000-0000-4000-8000-0000000000b1; DL=zv12_dl_$ZSFX
q "insert into public.businesses (id, name, industry_id, onboarding_status, timezone) values ('$DLB', 'Rollback Race Salon', (select id from public.industries i order by coalesce(to_jsonb(i) ->> 'launch_state', 'launched') = 'launched' desc, i.name limit 1), 'active', 'America/Chicago')" > /dev/null
( "${P[@]}" -d "$DB" -c "set application_name = '${DL}_h'" -c "begin" -c "lock table public.business_plans in row exclusive mode" \
    -c "do \$\$ begin for i in 1..150 loop perform pg_stat_clear_snapshot();
          exit when (select count(*) from pg_stat_activity where application_name in ('${DL}_r', '${DL}_x') and wait_event_type = 'Lock') = 2; perform pg_sleep(0.02); end loop; end \$\$" \
    -c "commit" > /dev/null 2>&1 ) &
DH=$!
sleep 0.3
( PGAPPNAME=${DL}_r rollback > "$HERE/.dlr_$ZSFX.log" 2>&1 ) & DR=$!
sleep 0.5
( "${P[@]}" -d "$DB" -c "set application_name = '${DL}_x'" -c "begin" \
    -c "insert into public.business_addons (business_id, catalog_version, addon_code, quantity, status) values ('$DLB', 'v12', 'ai_texting', 1, 'chosen')" \
    -c "select pg_sleep(0.5)" -c "commit" > "$HERE/.dlx_$ZSFX.log" 2>&1 ) & DX=$!
wait "$DR" "$DX" "$DH"
dr=$(cat "$HERE/.dlr_$ZSFX.log"); dx=$(cat "$HERE/.dlx_$ZSFX.log"); rm -f "$HERE/.dlr_$ZSFX.log" "$HERE/.dlx_$ZSFX.log"
[[ "$dr$dx" != *deadlock* && "$dx" != *ERROR* && "$dr" == *"ROLLBACK_BLOCKED: a business has an add-on chosen on v12"* ]] \
  && [ "$(q "select count(*) from public.business_addons where business_id = '$DLB'")" = 1 ] && [ "$(snap)" = "$after" ] \
  && ok "an add-on chosen while the rollback runs: no deadlock; it is kept and the rollback refuses (ROLLBACK_BLOCKED)" || bad "add-on during the rollback: [$dr] [$dx] addons=$(q "select count(*) from public.business_addons where business_id = '$DLB'") v12=$(q "select count(*) from public.pricing_catalog_versions where version = 'v12'")"
q "delete from public.business_addons where business_id = '$DLB'; delete from public.businesses where id = '$DLB'" > /dev/null
rollback > /dev/null && rollback > /dev/null && ok "the rollback runs twice" || bad "rollback: $(rollback)"
[ "$(snap)" = "$before" ] && ok "the rollback restores the catalog, the version rows, the triggers and the structure exactly" || bad "not exact after the rollback"
behavior && bad "the behavior checks still pass after the rollback" || ok "after the rollback Nova and Apex are capped again"
[ "$(q "select count(*) from public.audit_logs where action = 'pricing.catalog_withdrawn' and new_data ->> 'version' = 'v12'")" = 1 ] && ok "the rollback adds one pricing.catalog_withdrawn audit row and keeps the publish row" || bad "rollback audit"
apply > /dev/null && [ "$(snap)" = "$after" ] && ok "applies again after the rollback, to the same state" || bad "reapply after rollback"

# ---- v11 only (sql/zella_pricing_versions.sql not applied): only is_current moves
QDB=$DB2
b2=$(snap); behavior && bad "v11 only: the behavior checks passed without the migration" || ok "v11 only: capped before"
out=$(apply) && [ "$(lim pack_minutes_per_month_max)" = "plan_apex=unlimited,plan_core=500,plan_nova=unlimited" ] \
  && [ "$(q "select string_agg(version || ':' || is_current, ',' order by version) from public.pricing_catalog_versions")" = "v11:false,v12:true" ] && ok "v11 only: applies, v12 current" || bad "v11 only apply: $out"
a2=$(snap); apply > /dev/null && [ "$(snap)" = "$a2" ] && ok "v11 only: applies again with no change" || bad "v11 only second apply"
rollback > /dev/null && rollback > /dev/null && [ "$(snap)" = "$b2" ] && ok "v11 only: the rollback (twice) is exact" || bad "v11 only rollback: $(rollback)"
QDB=$DB
for f in "$F" "$RB"; do
  grep -qF "select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));" "$f" && grep -qF "select pg_advisory_xact_lock(hashtextextended('zella_pricing_versions', 0));" "$f" \
    || bad "$(basename "$f") does not take the schema change and price list versions locks"
done
python3 "$REPO/sql/rollback/validate.py" --lock "$F" && python3 "$REPO/sql/rollback/validate.py" --lock "$RB" && ok "both files take the read committed check and the locks first" || bad "lock shape"
fi
echo; [ $fails = 0 ] && { ZCLAIM_STATUS=0; echo "ALL PASSED"; } || { echo "$fails FAILED"; exit 1; }
