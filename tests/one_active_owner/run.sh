#!/bin/bash
# One active owner per business (sql/zella_one_active_owner.sql; owner, 20 Dec 2026: "Only one owner"). Isolated server
# only (tests/lib/build_live.sh: production's structure); never production (QA-1). Fake people and businesses only (SEC-4).
#   BEFORE=1 tests/one_active_owner/run.sh   the behavior checks without the file (the refusals fail)
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZT_DB:-zt_one_owner_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zt_one_owner_tpl_$$_$RANDOM}
. "$REPO/tests/lib/own_state.sh" zella_one_active_owner   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"; export ZPG_TEMPLATE
zclaim_build ${zown_until:+--until "$zown_until"} || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1"; }
# the first error word of a statement, or "ok"
try() { local out; out=$("${P[@]}" -c "$1" 2>&1) && echo ok || echo "$out" | sed -nE 's/^ERROR: +([A-Z_]+).*/\1/p' | head -1; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_one_active_owner.sql"; RB="$REPO/sql/rollback/zella_one_active_owner_rollback.sql"
FN="public.zella_one_active_owner_check()"
state() { q "select coalesce((select md5(pg_get_functiondef(to_regprocedure('$FN')))), 'none') || ' ' || (select count(*) from pg_trigger where tgrelid = 'public.business_members'::regclass and tgname like 'zella_one_active_owner_%')"; }

U=d1000000-0000-0000-0000-00000000000; B=d1000000-0000-0000-0000-0000000000b
q "insert into auth.users (id, email) select ('${U}' || i)::uuid, 'person' || i || '@one-owner.test' from generate_series(1, 8) i" > /dev/null
# businesses: 1 one owner; 2 already two active owners (like the one production has); 3 an owner moving by transfer;
# 4 no owner yet (an owner invitation accepted)
q "insert into public.businesses (id, name, timezone, is_active, onboarding_status) select ('${B}' || i)::uuid, 'Fake business ' || i, 'UTC', true, 'active' from generate_series(1, 4) i" > /dev/null
q "insert into public.business_members (business_id, user_id, role, status) values
     ('${B}1', '${U}1', 'owner', 'active'), ('${B}1', '${U}2', 'manager', 'active'), ('${B}1', '${U}6', 'owner', 'suspended'),
     ('${B}2', '${U}3', 'owner', 'active'),
     ('${B}3', '${U}5', 'owner', 'active'), ('${B}3', '${U}7', 'manager', 'active')" > /dev/null
# a second owner from before the rule: written past the rule's triggers, as production could have held one
q "set session_replication_role = replica; insert into public.business_members (business_id, user_id, role, status) values ('${B}2', '${U}4', 'owner', 'active')" > /dev/null

if ! zown_now; then
if [ -z "${BEFORE:-}" ]; then
  ORIG=$(state)
  out=$({ echo "set default_transaction_isolation = 'repeatable read';"; cat "$F"; } | "${P[@]}" -f - 2>&1)
  [[ "$out" == *ISOLATION_REQUIRED* ]] && [ "$(state)" = "$ORIG" ] && ok "refuses repeatable read, nothing changed" || bad "isolation: $out"
  out=$("${P[@]}" -f "$F" 2>&1) && ok "applies over a business that already has two active owners" || { bad "apply: $out"; echo "$fails failed"; exit 1; }
  echo "$out" | grep -q "1 business(es) already have more than one active owner" && ok "it says how many businesses already have two (1)" || bad "warning: $out"
  NEW=$(state)
  [ "${NEW#* }" = 2 ] && ok "two triggers" || bad "triggers: $NEW"
  "${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "$NEW" ] && ok "applies again (no change)" || bad "second apply"
  [ "$(q "select count(*) from public.business_members where business_id = '${B}2' and role = 'owner' and status = 'active'")" = 2 ] && ok "existing rows are not rewritten (DB-5)" || bad "rows changed"
  [ "$(q "select has_function_privilege('authenticated', '$FN', 'execute') or has_function_privilege('anon', '$FN', 'execute')")" = f ] && ok "nobody signed in can call the check" || bad "grants"
  [ "$(q "select string_agg(tgdeferrable::text || tginitdeferred::text, ',') from pg_trigger where tgrelid = 'public.business_members'::regclass and tgname like 'zella_one_active_owner_%'")" = "truetrue,truetrue" ] \
    && ok "both triggers are checked at commit (deferred)" || bad "deferred"
fi
fi

# ---- behavior
[ "$(try "insert into public.business_members (business_id, user_id, role, status) values ('${B}1', '${U}8', 'owner', 'active')")" = ONE_OWNER_ONLY ] \
  && ok "a second active owner can't be added (ONE_OWNER_ONLY)" || bad "insert second owner"
[ "$(try "update public.business_members set role = 'owner' where business_id = '${B}1' and user_id = '${U}2'")" = ONE_OWNER_ONLY ] \
  && ok "a manager can't be made a second owner" || bad "promote"
[ "$(try "update public.business_members set status = 'active' where business_id = '${B}1' and user_id = '${U}6'")" = ONE_OWNER_ONLY ] \
  && ok "a suspended owner can't come back while there is an active owner" || bad "reactivate owner"
[ "$(try "update public.business_members set business_id = '${B}1' where business_id = '${B}3' and user_id = '${U}5'")" = ONE_OWNER_ONLY ] \
  && ok "an owner's membership can't be moved into a business that has an owner" || bad "move"
[ "$(q "select count(*) from public.business_members where business_id = '${B}1' and role = 'owner' and status = 'active'")" = 1 ] && ok "and each refusal kept nothing" || bad "kept"
[ "$(try "insert into public.business_members (business_id, user_id, role, status) values ('${B}2', '${U}8', 'owner', 'active')")" = ONE_OWNER_ONLY ] \
  && ok "a business that already has two owners can't get a third" || bad "third owner"
[ "$(try "update public.business_members set role = 'admin' where business_id = '${B}2' and user_id = '${U}4'")" = ok ] \
  && ok "it can go down to one owner" || bad "go down"
# the ownership transfer (zella_ownership_transfer_complete_due): the new owner, then the old owner made an admin, in one transaction
q "insert into public.ownership_transfers (business_id, from_user, to_user, status, hold_until, requested_at, accepted_at, confirmed_at)
     values ('${B}3', '${U}5', '${U}7', 'waiting', now() - interval '1 minute', now() - interval '3 days', now() - interval '2 days', now() - interval '3 days')" > /dev/null
out=$(q "select public.zella_ownership_transfer_complete_due(10)" 2>&1)
[ "$(q "select string_agg(user_id::text || ':' || role, ',' order by role) from public.business_members where business_id = '${B}3'")" = "${U}5:admin,${U}7:owner" ] \
  && ok "an ownership transfer still moves the owner" || bad "transfer: $out / $(q "select string_agg(user_id::text || ':' || role, ',') from public.business_members where business_id = '${B}3'")"
# the same two updates in the other order fail only at commit if they leave two owners; in one transaction they pass
[ "$(try "begin; update public.business_members set role = 'owner' where business_id = '${B}3' and user_id = '${U}5'; update public.business_members set role = 'admin' where business_id = '${B}3' and user_id = '${U}7'; commit;")" = ok ] \
  && ok "two owners for a moment inside one transaction are fine when it ends with one" || bad "swap"
# an owner invitation accepted by a business with no owner
q "insert into public.business_members (business_id, user_id, role, status) values ('${B}4', '${U}8', 'owner', 'invited')" > /dev/null
[ "$(try "update public.business_members set status = 'active' where business_id = '${B}4' and user_id = '${U}8'")" = ok ] \
  && ok "the first owner of a business is accepted" || bad "first owner"
[ "$(try "insert into public.business_members (business_id, user_id, role, status) values ('${B}4', '${U}1', 'owner', 'invited')")" = ok ] \
  && ok "an invited (not yet active) owner row is not refused" || bad "invited"
[ "$(try "update public.business_members set status = 'active' where business_id = '${B}4' and user_id = '${U}1'")" = ONE_OWNER_ONLY ] \
  && ok "but accepting it while the business has an owner is refused" || bad "accept second"

if ! zown_now; then
if [ -z "${BEFORE:-}" ]; then
  "${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(state)" = "none 0" ] && ok "rollback removes the function and both triggers" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
  [ "$(try "insert into public.business_members (business_id, user_id, role, status) values ('${B}1', '${U}8', 'owner', 'active')")" = ok ] \
    && ok "after the rollback a second owner is no longer refused" || bad "after rollback"
  q "delete from public.business_members where business_id = '${B}1' and user_id = '${U}8'" > /dev/null
  "${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(state)" = "none 0" ] && ok "rollback runs twice" || bad "second rollback"
  "${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "$NEW" ] && ok "applies again after the rollback" || bad "re-apply"
  q "create or replace function public.zella_one_active_owner_check() returns trigger language plpgsql as \$\$ begin return null; end \$\$" > /dev/null
  [ "$("${P[@]}" -f "$F" 2>&1 | grep -c VERSION_MISMATCH)" -ge 1 ] && ok "apply refuses a changed function (VERSION_MISMATCH)" || bad "apply drift"
  [ "$("${P[@]}" -f "$RB" 2>&1 | grep -c ROLLBACK_DRIFT)" -ge 1 ] && ok "rollback refuses a changed function (ROLLBACK_DRIFT)" || bad "rollback drift"
fi
fi
echo "$fails failed"; [ $fails -eq 0 ]; ZCLAIM_STATUS=$?; exit "$ZCLAIM_STATUS"
