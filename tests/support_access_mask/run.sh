#!/bin/bash
# Inside support access a customer's phone number shows only its last 4 digits (sql/zella_support_access_mask.sql;
# owner, 20 Dec 2026: "Mask numbers there too"). Isolated server only (tests/lib/build_live.sh); never production (QA-1).
# Fake data only (SEC-4); nothing is sent.
#   BEFORE=1 tests/support_access_mask/run.sh   the behavior checks without the file (they fail)
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZT_DB:-zt_access_mask_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zt_access_mask_tpl_$$_$RANDOM}
. "$REPO/tests/lib/own_state.sh" zella_support_access_mask   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"; export ZPG_TEMPLATE
zclaim_build ${zown_until:+--until "$zown_until"} || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1"; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_support_access_mask.sql"; RB="$REPO/sql/rollback/zella_support_access_mask_rollback.sql"
SIG="public.zella_support_access_read(uuid,text,integer,integer)"
md() { q "select md5(pg_get_functiondef('$SIG'::regprocedure))"; }
ORIG=5cbb085c944643888cf14931070fd6c0; NEW=779b9cf0be6dae75f560882d8bbfe276
if zown_now; then BEFORE=skip   # production now: the behavior checks only, nothing applied or rolled back
  [ "$(md)" = $NEW ] && ok "production has this file's version" || bad "production has another version: $(md)"
else
[ "$(md)" = $ORIG ] && ok "starts from production's version" || { bad "not production's version: $(md)"; echo "$fails failed"; exit 1; }
fi

# people: 1 a Zella Voice owner (support.manage), 2 another one; a business, a ticket, an open grant opened by 1
U=c8a00000-0000-0000-0000-00000000000; B=0cc0a5c0-0000-0000-0000-0000000000b1; T=0cc0a5c0-0000-0000-0000-0000000000c1; G=0cc0a5c0-0000-0000-0000-0000000000d1
q "insert into auth.users (id, email, invited_at) values ('${U}1','o1@mask.test',now()), ('${U}2','o2@mask.test',now())" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner'), ('${U}2','zella_owner')" > /dev/null
q "alter table public.businesses disable trigger user; insert into public.businesses (id, name) values ('$B', 'Fake Mask Co'); alter table public.businesses enable trigger user" > /dev/null
q "insert into public.support_tickets (id, business_id, subject) values ('$T', '$B', 'Fake ticket')" > /dev/null
q "insert into public.customers (business_id, first_name, last_name, phone, email) values
     ('$B', 'Ada', 'Fake', '+15550100123', 'ada@mask.test'), ('$B', 'Bo', null, '+1 (555) 010-0456', null), ('$B', null, null, null, 'cy@mask.test')" > /dev/null
q "insert into public.calls (business_id, transcript, summary) values ('$B', 'Caller: hello', 'A fake call')" > /dev/null 2>&1 || true
q "insert into public.support_access_grants (id, business_id, ticket_id, areas, reason, opened_by, opened_at, expires_at)
     values ('$G', '$B', '$T', array['contact_details','transcripts'], 'Fake reason for the test', '${U}1', now(), now() + interval '2 hours')" > /dev/null
as() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}$1', 'role', 'authenticated', 'aal', '$2')::text, true);
  set local role authenticated; $3; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
read_cd() { as 1 aal2 "select r->>'name' || '|' || coalesce(r->>'phone', '') || '|' || coalesce(r->>'email', '') from jsonb_array_elements((public.zella_support_access_read('$G', 'contact_details', 50, 0))->'rows') r where r->>'name' = '$1'"; }

if [ -z "${BEFORE:-}" ]; then
  "${P[@]}" -f "$F" > /dev/null && [ "$(md)" = $NEW ] && ok "applies ($ORIG -> $NEW)" || { bad "apply"; echo "$fails failed"; exit 1; }
  "${P[@]}" -f "$F" > /dev/null && [ "$(md)" = $NEW ] && ok "applies again (no change)" || bad "second apply"
  [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_support_access_mask' and definition_md5 = '$ORIG'")" = 1 ] && ok "the replaced version is archived" || bad "archive"
  [ "$(q "select has_function_privilege('authenticated', '$SIG', 'execute')::text || has_function_privilege('anon', '$SIG', 'execute')::text")" = truefalse ] && ok "grants unchanged" || bad "grants"
fi

# behavior: the phone shows only its last 4 digits; names and emails as recorded; no number, no phone
[ "$(read_cd "Ada Fake")" = "Ada Fake|…0123|ada@mask.test" ] && ok "a phone shows only its last 4 digits, the name and email as recorded" || bad "masked phone: $(read_cd "Ada Fake")"
[ "$(read_cd Bo)" = "Bo|…0456|" ] && ok "a formatted phone is masked to its last 4 digits too" || bad "formatted phone: $(read_cd Bo)"
FULL=$(as 1 aal2 "select count(*) from jsonb_array_elements((public.zella_support_access_read('$G', 'contact_details', 50, 0))->'rows') r where r->>'phone' ~ '[0-9]{5,}' or r->>'phone' like '%555%'")
[ "$FULL" = 0 ] && ok "no full phone number is returned" || bad "full numbers returned: $FULL"

# the rules around it stay: another admin, one step sign in, an ended grant; every view audited
[ "$(as 2 aal2 "select public.zella_support_access_read('$G', 'contact_details', 50, 0)")" = NOT_ALLOWED ] && ok "another admin is refused" || bad "other admin"
[ "$(as 1 aal1 "select public.zella_support_access_read('$G', 'contact_details', 50, 0)")" = MFA_REQUIRED ] && ok "one step sign in is refused" || bad "mfa"
views() { q "select count(*) from public.audit_logs where entity_id = '$G' and action = 'support.access_viewed'"; }
V0=$(views); as 1 aal2 "select public.zella_support_access_read('$G', 'contact_details', 50, 0)" > /dev/null; V1=$(views)
[ "$V1" = $((V0 + 1)) ] && ok "each view is audited" || bad "audit ($V0 -> $V1)"

if [ -z "${BEFORE:-}" ]; then
  "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q > /dev/null \
    && "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q > /dev/null \
    && [ "$(md)" = $ORIG ] && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_support_access_mask'")" = 0 ] \
    && ok "rollback twice restores production's version exactly and clears the archive" || bad "rollback"
  "${P[@]}" -f "$F" > /dev/null && [ "$(md)" = $NEW ] && ok "applies again after the rollback" || bad "reapply"
  q "update public.zella_function_archive set definition = definition || ' ' where migration = 'zella_support_access_mask'" > /dev/null
  [ "$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1 | grep -o 'ROLLBACK_ARCHIVE_CHANGED' | head -1)" = ROLLBACK_ARCHIVE_CHANGED ] && [ "$(md)" = $NEW ] \
    && ok "a changed archive is refused (ROLLBACK_ARCHIVE_CHANGED), nothing undone" || bad "archive changed"
  q "create or replace function public.zella_support_access_read(p_grant uuid, p_area text, p_limit integer default 20, p_offset integer default 0) returns jsonb language sql as \$\$ select '{}'::jsonb \$\$" > /dev/null
  [ "$("${P[@]}" -f "$F" 2>&1 | grep -o VERSION_MISMATCH | head -1)" = VERSION_MISMATCH ] && ok "another version is refused (VERSION_MISMATCH)" || bad "drift apply"
  [ "$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1 | grep -o ROLLBACK_DRIFT | head -1)" = ROLLBACK_DRIFT ] && ok "the rollback refuses a changed function (ROLLBACK_DRIFT)" || bad "drift rollback"
fi
[ $fails = 0 ] && echo "all checks passed" || echo "$fails failed"
rc=$((fails > 0))
[ -n "${BEFORE:-}" ] || zown_again || rc=1
ZCLAIM_STATUS=$rc; exit $rc
