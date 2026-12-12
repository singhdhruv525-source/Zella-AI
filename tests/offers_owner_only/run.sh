#!/bin/bash
# Offers follow BIL-1 and BIZ-7 (sql/zella_offers_owner_only.sql): only a Zella Voice owner creates, edits, submits,
# approves, sends back, resumes or applies an offer or discount. Any billing.manage admin can still stop one (pause, end
# now, archive). REQ-BIL-27: a business holds at most one discount a year, across offers (one_per_year).
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). Fake data only (SEC-4); nothing calls Stripe.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# a run-unique database by default, dropped when the run ends; one named in ZT_DB is the caller's and is kept
# (a fixed default name let two runs drop each other's database: CodeAnt on #776, the 7 Dec zella_fixc lesson)
DROP_DB_AT_END=""   # never inherited: only a name this run makes up is dropped (CodeAnt on #776)
if [ -n "${ZT_DB:-}" ]; then DB=$ZT_DB; else
  DB=zt_offers_owner_$$_$RANDOM
  DROP_DB_AT_END=1
fi
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
# dropped at the end only once the guard has confirmed the isolated test server, and only a name this run made up
# ... and only the very database this run built: its OID is recorded after each build (DB_OID), and one that
# no longer has it is left alone (CodeAnt on #776)
zdb_oid() { psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "select oid from pg_database where datname = '$DB'" 2> /dev/null; }
zdrop_own() { local o; o=$(zdb_oid); { [ -n "$o" ] && [ "$o" = "${DB_OID:-}" ]; } || return 0
  psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists \"$DB\" with (force)" > /dev/null 2>&1 \
    || { echo "FAIL cleanup: $DB could not be dropped; drop it by this exact name"; return 1; }; }
DB_OID=""
[ -n "${DROP_DB_AT_END:-}" ] && trap 'rc=$?; zdrop_own || rc=1; exit $rc' EXIT   # a failed drop fails the run
"$REPO/tests/lib/build_live.sh" $DB --until zella_offers_owner_only || exit 1   # applied 9 Dec (sql/MANIFEST): the state just before it
DB_OID=$(zdb_oid)
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1"; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_offers_owner_only.sql"; RB="$REPO/sql/rollback/zella_offers_owner_only_rollback.sql"
SIGS="'public.zella_offer_save(uuid,jsonb)','public.zella_offer_transition(uuid,text,text)','public.zella_offer_apply_admin(uuid,uuid,text,text)','public.zella_offer_redeem_core(uuid,uuid,text,text,text)','public.zella_offer_reason_text(text)'"
fp() { q "select md5(string_agg(md5(pg_get_functiondef(s::regprocedure)), ',' order by s)) from unnest(array[$SIGS]) s"; }
ORIG=$(fp)
"${P[@]}" -f "$F" > /dev/null && [ "$(fp)" != "$ORIG" ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
NEW=$(fp)
"${P[@]}" -f "$F" > /dev/null && [ "$(fp)" = "$NEW" ] && ok "applies again (no change)" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null && [ "$(fp)" = "$ORIG" ] && ok "rollback restores all five functions exactly" || bad "rollback"
"${P[@]}" -f "$RB" > /dev/null && [ "$(fp)" = "$ORIG" ] && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null && [ "$(fp)" = "$NEW" ] && ok "applies again after the rollback" || bad "re-apply"

# people: 1 a Zella Voice owner, 2 a second Zella Voice owner, 3 a billing admin (billing.manage), 4 a business owner
U=c8000000-0000-0000-0000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1','o1@offers.test',now()), ('${U}2','o2@offers.test',now()), ('${U}3','billing@offers.test',now()), ('${U}4','biz@offers.test',now())" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner'), ('${U}2','zella_owner'), ('${U}3','billing_admin')" > /dev/null
q "delete from public.platform_role_permissions where role = 'billing_admin';
   insert into public.platform_role_permissions (role, permission) values ('billing_admin','billing.view'), ('billing_admin','billing.manage')" > /dev/null
as() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}$1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  set local role authenticated; $2; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
mk() { q "insert into public.businesses (name, onboarding_status) values ('$1', 'active') returning id" | head -1; }
BA=$(mk 'Offer Alpha'); BB=$(mk 'Offer Beta'); BC=$(mk 'Offer Gamma')
q "insert into public.business_members (business_id, user_id, role, status) values ('$BA','${U}4','owner','active')" > /dev/null
off() { q "insert into public.offers (name, status, discount_kind, percent_off_bp, starts_at, ends_at, channels, max_per_business)
            values ('$1', '$2', 'percent', 1000, now() - interval '1 day', now() + interval '30 days', array['dashboard','sales'], 1) returning id" | head -1; }
O1=$(off 'Fake ten off one' active); O2=$(off 'Fake ten off two' active); OP=$(off 'Fake paused' paused); OD=$(off 'Fake draft' draft)
tr() { as "$1" "select public.zella_offer_transition('$2', '$3', 'Fake note for the test')"; }

# ---- create and change: owner only
[ "$(as 3 "select public.zella_offer_save(null, '{\"name\":\"Fake new\"}'::jsonb) is not null")" = OWNER_ONLY ] && ok "a billing admin can't create an offer (OWNER_ONLY)" || bad "billing admin create: $(as 3 "select public.zella_offer_save(null, '{\"name\":\"Fake new\"}'::jsonb)")"
[ "$(as 3 "select public.zella_offer_save('$OD', '{\"name\":\"Fake renamed\"}'::jsonb) is not null")" = OWNER_ONLY ] && ok "a billing admin can't change an offer" || bad "billing admin edit"
[ "$(q "select name from public.offers where id = '$OD'")" = "Fake draft" ] && [ "$(q "select count(*) from public.offers where name = 'Fake new'")" = 0 ] && ok "the refusals changed nothing" || bad "refusal wrote"
[ "$(as 4 "select public.zella_offer_save(null, '{\"name\":\"Fake biz\"}'::jsonb) is not null")" = NOT_ALLOWED ] && ok "a business owner can't create one (NOT_ALLOWED, unchanged)" || bad "business owner create"
[ "$(as 1 "select public.zella_offer_save(null, '{\"name\":\"Fake by owner\"}'::jsonb) is not null")" = t ] && ok "a Zella Voice owner creates one" || bad "owner create: $(as 1 "select public.zella_offer_save(null, '{\"name\":\"Fake by owner\"}'::jsonb)")"
[ "$(as 1 "select public.zella_offer_save('$OD', '{\"name\":\"Fake draft edited\"}'::jsonb) is not null")" = t ] && ok "and changes one" || bad "owner edit"
for a in submit approve reject resume back_to_draft; do
  [ "$(tr 3 "$OP" $a)" = OWNER_ONLY ] && ok "a billing admin can't $a (OWNER_ONLY)" || bad "billing admin $a: $(tr 3 "$OP" $a)"
done
[ "$(tr 3 "$OP" archive | jq -r .status)" = archived ] && ok "a billing admin can still archive a paused offer" || bad "archive"
[ "$(tr 3 "$O2" pause | jq -r .status)" = paused ] && ok "a billing admin can still pause an offer (stop is never owner only)" || bad "pause"
[ "$(tr 3 "$O2" resume)" = OWNER_ONLY ] && ok "but can't switch it back on" || bad "resume"
[ "$(tr 1 "$O2" resume | jq -r .status)" = active ] && ok "the owner switches it back on" || bad "owner resume: $(tr 1 "$O2" resume)"
[ "$(as 3 "select public.zella_offer_apply_admin('$O1', '$BA', 'Fake note', 'fake-key-0001')")" = OWNER_ONLY ] && ok "a billing admin can't give a business a discount" || bad "billing admin apply"

# ---- REQ-BIL-27: one discount a year per business, across offers
ap() { as 1 "select public.zella_offer_apply_admin('$1', '$2', 'Fake note', '$3')"; }
[ "$(ap "$O1" "$BA" fake-key-0002 | jq -r .ok)" = true ] && ok "Alpha gets its first discount" || bad "first discount: $(ap "$O1" "$BA" fake-key-0002)"
R=$(ap "$O2" "$BA" fake-key-0003)
[ "$(echo "$R" | jq -r '(.ok|tostring) + "/" + .reason')" = false/one_per_year ] && ok "a second discount for Alpha within a year is refused (one_per_year)" || bad "second discount: $R"
[ "$(echo "$R" | jq -r .message)" = "Your business has already used a discount in the last 12 months. Only one discount a year can be used." ] && ok "the refusal says why, in words" || bad "message: $(echo "$R" | jq -r .message)"
[ "$(ap "$O2" "$BB" fake-key-0004 | jq -r .ok)" = true ] && ok "cross-tenant: Beta's own first discount isn't blocked by Alpha's" || bad "beta discount"
q "insert into public.offer_redemptions (offer_id, business_id, status, source, idempotency_key, created_at) values ('$O1', '$BC', 'confirmed', 'admin', 'fake-key-old1', now() - interval '400 days'),
   ('$O1', '$BC', 'cancelled', 'admin', 'fake-key-old2', now() - interval '10 days')" > /dev/null
[ "$(ap "$O2" "$BC" fake-key-0005 | jq -r .ok)" = true ] && ok "a discount over a year old, or a cancelled one, doesn't count" || bad "gamma: $(ap "$O2" "$BC" fake-key-0005)"
[ "$(ap "$O1" "$BA" fake-key-0002 | jq -r .repeat)" = true ] && ok "a retry with the same key still answers the first result (BE-4)" || bad "retry"
[ "$(q "select count(*) from public.offer_redemptions where business_id = '$BA' and status in ('pending','confirmed')")" = 1 ] && ok "Alpha holds exactly one" || bad "alpha count"

# ---- drift
q "create or replace function public.zella_offer_reason_text(p_reason text) returns text language sql immutable as \$\$ select 'x' \$\$" > /dev/null
[ "$("${P[@]}" -f "$F" 2>&1 | grep -c VERSION_MISMATCH)" -ge 1 ] && ok "apply refuses a changed function (VERSION_MISMATCH)" || bad "apply drift"
[ "$("${P[@]}" -f "$RB" 2>&1 | grep -c ROLLBACK_DRIFT)" -ge 1 ] && ok "rollback refuses a changed function (ROLLBACK_DRIFT)" || bad "rollback drift"
echo "$fails failed"; [ $fails -eq 0 ]
