#!/usr/bin/env bash
# sql/zella_spend_cap_owner.sql (owner decision D-277, 9 Dec 2026): the business owner raises their own monthly spend
# cap, with no maximum. On an ISOLATED copy of production's structure (tests/lib/build_live.sh, which has the price list
# v11 and sql/zella_auto_reload_cap_max.sql), never production, with the pending files before it applied
# (tests/lib/pending_until.sh). Checks:
#   - before the migration the behavior checks fail (only a Zella Voice owner raises it, at most $100,000);
#   - the migration refuses any isolation level but read committed, applies, and applies again with no change;
#   - the behavior checks pass (behavior.sql): the owner raises without limit, audited with who, old and new; admin,
#     manager, staff, viewer, a removed owner and another business's owner are refused; a Zella Voice owner keeps
#     their ability; no platform maximum on auto reload or the pay as you go limit;
#   - the rollback, run twice through sql/rollback/run.sh, restores the functions, their grants, the table checks and
#     production's structure exactly, and the behavior checks fail again; it refuses while a business owner's cap is
#     saved (OWNER_CAPS_SET) or a value is outside the old bounds (OUT_OF_OLD_BOUNDS), changing nothing;
#   - the migration (VERSION_MISMATCH) and the rollback (ROLLBACK_DRIFT) refuse a function that drifted;
#   - both files take the billing chain and schema change locks after the read committed check;
#   - the file applies again after the rollback;
#   - a suspension that commits while the owner's save waits for the business's lock is seen (BUSINESS_NOT_AVAILABLE).
# BASE=<database> (optional) copies an existing database (for example one built to production's 9 Dec 2026 state)
# instead of building one; the copy is this run's own and is dropped at the end.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
ZSFX="$$_$RANDOM"; DB=${DB:-zv12c_$ZSFX}
. "$REPO/tests/lib/own_state.sh" zella_spend_cap_owner   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zv12c_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
F="$REPO/sql/zella_spend_cap_owner.sql"; RB="$REPO/sql/rollback/zella_spend_cap_owner_rollback.sql"; T="$HERE/behavior.sql"
if [ -n "${BASE:-}" ]; then
  psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "create database $DB template $BASE" > /dev/null || { echo "FAIL copy $BASE"; exit 1; }
  zclaim_record   # the copy is this run's: tests/lib/name_claim.sh drops it at the end, by its OID
else
  zclaim_build ${zown_until:+--until "$zown_until"} || { echo "FAIL build"; exit 1; }
  # production has the price list v11 and sql/zella_auto_reload_cap_max.sql applied (sql/MANIFEST); the pending files
  # that come before this one in the deploy order are applied on top, as a deploy would meet them
fi
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -c "$1"; }
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1; }
FP=$(grep -v '^--' "$REPO/sql/live/fingerprint.sql" | tr -d ';')
# the structure, the four functions' bodies, owners and grants, the two tables' checks and columns, the archive rows
snap() { local o; o=$(q "select md5(string_agg(x, '|' order by x)) from (
    select grp || hash || items as x from ($FP) f
    union all select p.oid::regprocedure::text || md5(pg_get_functiondef(p.oid)) || coalesce(p.proacl::text, '') || p.proowner::regrole::text
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'
    union all select conrelid::regclass::text || conname || pg_get_constraintdef(oid) from pg_constraint
     where conrelid in ('public.auto_reload_cap_overrides'::regclass, 'public.business_usage_preferences'::regclass)
    union all select 'col:' || table_name || '.' || column_name || coalesce(column_default, '') || is_nullable from information_schema.columns
     where table_schema = 'public' and table_name in ('auto_reload_cap_overrides', 'business_usage_preferences')
    union all select 'acl:' || relname || coalesce(relacl::text, '') from pg_class where oid in ('public.auto_reload_cap_overrides'::regclass, 'public.business_usage_preferences'::regclass)
    union all select 'archive:' || migration || signature || definition_md5 from public.zella_function_archive) s") \
    && [[ $o =~ ^[0-9a-f]{32}$ ]] || { zclaim_fail "the snapshot could not be read"; o="unreadable_$RANDOM$RANDOM"; }; echo "$o"; }
SAVE="'public.zella_auto_reload_save(uuid,text,boolean,integer,text,bigint)'::regprocedure"
drift() { q "do \$\$ begin execute regexp_replace(pg_get_functiondef($SAVE), 'begin', 'begin perform 1;'); end \$\$" > /dev/null; }
saved() { q "select pg_get_functiondef($SAVE)"; }

if ! zown_now; then
# ---- red first
"${P[@]}" -f "$T" > /dev/null 2>&1 && bad "the behavior checks passed without the migration" || ok "before: the behavior checks fail (only a Zella Voice owner raises the cap, at most \$100,000)"
r=$(q "begin; insert into public.businesses (id, name, timezone) values ('5c000000-0000-0000-0000-0000000000e0', 'Plain', 'UTC');
  select public.zella_auto_reload_cap_max_for('5c000000-0000-0000-0000-0000000000e0') ->> 'max_cents'; rollback;" | grep -E '^[0-9]+$')
[ "$r" = 10000000 ] && ok "before: a business without a plan default is held to the \$100,000 platform maximum" || bad "before platform max: $r"
before=$(snap)
out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -f "$F" 2>&1); [[ "$out" == *ISOLATION_REQUIRED* ]] && [ "$(snap)" = "$before" ] && ok "refuses outside read committed, nothing changed" || bad "isolation: $out"
"${P[@]}" -f "$F" > /dev/null 2>&1 && after=$(snap) && [ "$after" != "$before" ] && ok "applies" || bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(snap)" = "$after" ] && ok "applies again with no change (DB-2)" || bad "second apply"
fi
out=$("${P[@]}" -f "$T" 2>&1) && echo "$out" | grep -o 'PASS .*' || bad "behavior: $(echo "$out" | grep -m3 -i 'error\|assert')"
[ "$(q "select string_agg(p.oid::regprocedure::text || ' ' || coalesce(p.proacl::text, ''), ' | ' order by 1) from pg_proc p where proname = 'zella_owner_spend_cap_set'")" \
  = "zella_owner_spend_cap_set(uuid,bigint) {postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres}" ] && ok "the new function: authenticated and service_role only (no anon, no public)" || bad "grants: $(q "select proacl from pg_proc where proname = 'zella_owner_spend_cap_set'")"

# ---- a suspension that commits while the owner's save waits for the business's lock is seen (CodeAnt on #758): the
# save checks again under the lock and refuses (BUSINESS_NOT_AVAILABLE), saving nothing. Session A suspends the business
# and holds the row until session B is waiting on it, then commits.
RU=5c000000-0000-0000-0000-0000000000f1; RBZ=5c000000-0000-0000-0000-0000000000f2; RACE=zv_cap_race_$ZSFX
q "insert into auth.users (id, email, email_confirmed_at) values ('$RU', 'owner-race@spendcap.test', now());
   insert into public.profiles (id) values ('$RU') on conflict do nothing;
   insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('$RBZ', 'Race shop', 'UTC', true, 'active');
   insert into public.business_members (business_id, user_id, role, status) values ('$RBZ', '$RU', 'owner', 'active')" > /dev/null
PGAPPNAME=${RACE}_a "${P[@]}" -c "begin" -c "update public.businesses set suspended_at = now() where id = '$RBZ'" \
  -c "do \$\$ begin for i in 1..400 loop perform pg_stat_clear_snapshot();
        exit when exists (select 1 from pg_stat_activity where application_name = '${RACE}_b' and wait_event_type = 'Lock'); perform pg_sleep(0.05); end loop; end \$\$" \
  -c "commit" > /dev/null 2>&1 & apid=$!
for _ in $(seq 1 200); do
  [ "$(q "select count(*) from pg_locks l join pg_stat_activity a on a.pid = l.pid where a.application_name = '${RACE}_a' and l.locktype = 'transactionid' and l.mode = 'ExclusiveLock'")" = 1 ] && break; sleep 0.05
done
out=$(PGAPPNAME=${RACE}_b "${P[@]}" -c "set role authenticated" -c "select set_config('request.jwt.claims', '{\"sub\": \"$RU\", \"role\": \"authenticated\", \"aal\": \"aal1\"}', false)" \
  -c "select public.zella_owner_spend_cap_set('$RBZ', 99999)" 2>&1); wait $apid
[[ "$out" == *BUSINESS_NOT_AVAILABLE* ]] && [ "$(q "select count(*) from public.auto_reload_cap_overrides where business_id = '$RBZ'")" = 0 ] \
  && ok "a suspension that commits while the save waits for the lock is seen: refused (BUSINESS_NOT_AVAILABLE), nothing saved" || bad "suspended while waiting: $out"
q "delete from public.auto_reload_cap_overrides where business_id = '$RBZ'" > /dev/null
q "delete from public.business_members where business_id = '$RBZ'; delete from public.businesses where id = '$RBZ';
   delete from public.profiles where id = '$RU'; delete from auth.users where id = '$RU'" > /dev/null

if ! zown_now; then
# ---- rollback
q "insert into public.businesses (id, name, timezone) values ('5c000000-0000-0000-0000-0000000000e1', 'Raised', 'UTC');
   insert into public.auto_reload_cap_overrides (business_id, max_cap_cents, reason, set_by, set_by_kind) values ('5c000000-0000-0000-0000-0000000000e1', 50000, 'test', gen_random_uuid(), 'business_owner')" > /dev/null
s1=$(snap); out=$(rollback); [[ "$out" == *OWNER_CAPS_SET* ]] && [ "$(snap)" = "$s1" ] && ok "the rollback refuses while a business owner's cap is saved (OWNER_CAPS_SET), nothing changed" || bad "owner caps: $out"
q "update public.auto_reload_cap_overrides set set_by_kind = 'zella_voice', max_cap_cents = 20000000 where business_id = '5c000000-0000-0000-0000-0000000000e1'" > /dev/null
s1=$(snap); out=$(rollback); [[ "$out" == *OUT_OF_OLD_BOUNDS* ]] && [ "$(snap)" = "$s1" ] && ok "the rollback refuses a cap above the old \$100,000 (OUT_OF_OLD_BOUNDS), nothing changed" || bad "bounds: $out"
q "delete from public.auto_reload_cap_overrides where business_id = '5c000000-0000-0000-0000-0000000000e1';
   insert into public.business_usage_preferences (business_id, overage_mode, spend_limit_cents) values ('5c000000-0000-0000-0000-0000000000e1', 'auto_top_up', 100000001)" > /dev/null
out=$(rollback); [[ "$out" == *OUT_OF_OLD_BOUNDS* ]] && ok "the rollback refuses a pay as you go limit above the old \$1,000,000 (OUT_OF_OLD_BOUNDS)" || bad "pref bounds: $out"
# CodeAnt on #758 (rollback:43): a plan with no default lets auto reload save above the old $100,000; the rollback
# refuses that too, instead of leaving a limit the old save would refuse
q "delete from public.business_usage_preferences where business_id = '5c000000-0000-0000-0000-0000000000e1';
   insert into public.auto_reload_settings (business_id, resource, enabled, threshold, pack_code, monthly_cap_cents) values ('5c000000-0000-0000-0000-0000000000e1', 'minutes', true, 10, 'minutes_100', 10000001)" > /dev/null
s1=$(snap); out=$(rollback); [[ "$out" == *OUT_OF_OLD_BOUNDS* ]] && [ "$(snap)" = "$s1" ] && ok "the rollback refuses an auto reload limit above the old \$100,000 (OUT_OF_OLD_BOUNDS), nothing changed" || bad "reload bounds: $out"
q "delete from public.auto_reload_settings where business_id = '5c000000-0000-0000-0000-0000000000e1'; delete from public.businesses where id = '5c000000-0000-0000-0000-0000000000e1'" > /dev/null
[ "$(snap)" = "$after" ] || bad "the refusal fixtures were not cleaned up"
out=$(PGOPTIONS='-c default_transaction_isolation=serializable' rollback); [[ "$out" == *ISOLATION_REQUIRED* ]] && [ "$(snap)" = "$after" ] && ok "the rollback refuses outside read committed" || bad "rollback isolation: $out"
rollback > /dev/null && rollback > /dev/null && ok "the rollback runs twice" || bad "rollback: $(rollback)"
[ "$(snap)" = "$before" ] && ok "the rollback restores the functions, their grants, the checks and production's structure exactly" || bad "not exact after the rollback"
"${P[@]}" -f "$T" > /dev/null 2>&1 && bad "the behavior checks still pass after the rollback" || ok "after the rollback the behavior checks fail again"

# ---- drift
def=$(saved); drift
out=$("${P[@]}" -f "$F" 2>&1); [[ "$out" == *VERSION_MISMATCH* ]] && ok "the migration refuses a drifted zella_auto_reload_save (VERSION_MISMATCH)" || bad "migration drift: $out"
printf '%s;\n' "$def" | "${P[@]}" -f - > /dev/null
[ "$(snap)" = "$before" ] || bad "the drift fixture was not undone"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(snap)" = "$after" ] && ok "applies again after the rollback, to the same state" || bad "reapply"
def=$(saved); drift
out=$(rollback); [[ "$out" == *ROLLBACK_DRIFT* ]] && ok "the rollback refuses a drifted function (ROLLBACK_DRIFT)" || bad "rollback drift: $out"
printf '%s;\n' "$def" | "${P[@]}" -f - > /dev/null
[ "$(snap)" = "$after" ] && ok "the refused rollback changed nothing" || bad "the refused rollback changed something"
for f in "$F" "$RB"; do
  grep -qF "select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));" "$f" && grep -qF "select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));" "$f" \
    || bad "$(basename "$f") does not take the billing chain and schema change locks"
done
python3 "$REPO/sql/rollback/validate.py" --lock "$F" && python3 "$REPO/sql/rollback/validate.py" --lock "$RB" && ok "both files take the read committed check and the locks first" || bad "lock shape"
fi
echo; [ $fails = 0 ] && { ZCLAIM_STATUS=0; echo "ALL PASSED"; } || { echo "$fails FAILED"; exit 1; }
