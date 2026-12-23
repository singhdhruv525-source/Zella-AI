#!/usr/bin/env bash
# sql/zella_owner_identity_upload_limit.sql on an ISOLATED copy of production (tests/lib/build_live.sh), never production (QA-1). Made up
# people only (SEC-4). An owner gets 10 upload links a day for each business and the 11th is refused; a refused request isn't counted;
# another business and another owner have their own ten; confirming still works at the limit; the next day starts again; fifteen
# requests at once get exactly ten; who may call it; guards, applying twice, exact rollback.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"; N=zella_owner_identity_upload_limit
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/own_state.sh" $N   # just before the file, then production now with nothing applied
DB=zidup_$$; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zidup_tpl_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" && zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$ZPG_TEMPLATE" template || exit 1
PG=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtA -v ON_ERROR_STOP=1); P=("${PG[@]}" -d "$DB")
trap '"${PG[@]}" -d postgres -c "drop database if exists $DB with (force)" > /dev/null 2>&1; [ "$ZPG_TEMPLATE" != "zidup_tpl_$$" ] || "${PG[@]}" -d postgres -c "drop database if exists $ZPG_TEMPLATE" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; exit 1; }
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
is() { [ "$2" = "$3" ] && ok "$1" || bad "$1: got '$2', expected '$3'"; }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1" 2>&1; }
code() { grep -m1 'ERROR:' | sed -E 's/^.*ERROR: +([A-Z_]+).*$/\1/'; }
F="$REPO/sql/$N.sql"; RB="$REPO/sql/rollback/${N}_rollback.sql"
fp() { "${P[@]}" -f "$REPO/sql/live/fingerprint.sql" | md5sum; q "select md5(string_agg(oid::regprocedure::text || md5(pg_get_functiondef(oid)) || coalesce(proacl::text, ''), ',' order by oid::regprocedure::text collate \"C\")) from pg_proc where pronamespace = 'public'::regnamespace and prokind = 'f'"; }
if ! zown_now; then
before=$(fp)
is "refuses another isolation level" "$( { echo 'begin isolation level repeatable read;'; sed 's/^begin;$//' "$F"; } | "${P[@]}" 2>&1 | code)" ISOLATION_REQUIRED
q "alter function public.zella_owner_identity_upload_check(uuid, text) volatile" > /dev/null
is "another version of the check stops it" "$("${P[@]}" -f "$F" 2>&1 | code)" VERSION_MISMATCH
q "alter function public.zella_owner_identity_upload_check(uuid, text) stable" > /dev/null; is "and nothing changed" "$(fp)" "$before"
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "it applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; exit 1; }
after=$(fp); "${P[@]}" -f "$F" > /dev/null 2>&1 && ok "it applies again" || bad "second apply"; is "and changes nothing" "$(fp)" "$after"
fi

O=a1f40000-0000-4000-8000-000000000001; O2=a1f40000-0000-4000-8000-000000000002; S=a1f40000-0000-4000-8000-000000000003; M=a1f40000-0000-4000-8000-000000000004
B1=a1f41000-0000-4000-8000-000000000001; B2=a1f41000-0000-4000-8000-000000000002; B3=a1f41000-0000-4000-8000-000000000003
fx=$(q "insert into auth.users (id, email, email_confirmed_at) select v::uuid, 'u' || n || '@upload.test', now() from unnest(array['$O', '$O2', '$S', '$M']) with ordinality x(v, n);
 insert into public.businesses (id, name, industry_id, timezone) select v::uuid, 'Upload Test ' || n, (select id from public.industries order by slug limit 1), 'America/Chicago' from unnest(array['$B1', '$B2', '$B3']) with ordinality x(v, n);
 insert into public.business_members (business_id, user_id, role, status) values ('$B1', '$O', 'owner', 'active'), ('$B2', '$O', 'owner', 'active'), 
   ('$B3', '$O2', 'owner', 'active'), ('$B1', '$S', 'staff', 'active'), ('$B1', '$M', 'manager', 'active');
 insert into public.owner_onboarding (business_id, current_step) values ('$B1', 'identity'), ('$B2', 'identity'), ('$B3', 'details')
   on conflict (business_id) do update set current_step = excluded.current_step;" | grep ERROR); [ -z "$fx" ] || { echo "FAIL fixture: $fx"; exit 1; }
# as <user or anon> <aal> <function> <business> <kind>: ok, or the refusal
as() { local role=authenticated claims="{\"sub\":\"$1\",\"role\":\"authenticated\",\"aal\":\"$2\"}"; [ "$1" = anon ] && { role=anon; claims='{"role":"anon"}'; }
  local r; r=$("${P[@]}" -c "set role $role" -c "select set_config('request.jwt.claims', '$claims', false)" -c "select 'user=' || (public.$3('$4', '$5') ->> 'user_id')" 2>&1)
  case "$r" in *"user=$1"*) echo ok;; *"permission denied"*) echo DENIED;; *) code <<< "$r";; esac; }
START=zella_owner_identity_upload_start; CHECK=zella_owner_identity_upload_check
hits() { q "select coalesce(sum(hits), 0) from public.rate_limits where key like 'onboarding:idup:%'"; }
# with the day's window fixed, a run over midnight UTC can't change the answer: wait it out
[ "$(q "select extract(epoch from date_trunc('day', now() at time zone 'utc') + interval '1 day' - now() at time zone 'utc') < 90")" = f ] || sleep 95

is "staff" "$(as $S aal2 $START $B1 owner_identity)" NOT_ALLOWED; is "a manager" "$(as $M aal2 $START $B1 owner_identity)" NOT_ALLOWED
is "another business's owner" "$(as $O aal2 $START $B3 owner_identity)" NOT_ALLOWED; is "nobody signed in" "$(as anon aal1 $START $B1 owner_identity)" DENIED
is "without the code" "$(as $O aal1 $START $B1 owner_identity)" MFA_REQUIRED; is "another kind" "$(as $O aal2 $START $B1 passport)" INVALID_INPUT
is "another step" "$(as $O2 aal2 $START $B3 owner_identity)" STEP_LOCKED; is "no refused request is counted" "$(hits)" 0
r=""; for _ in 1 2 3 4 5 6 7 8 9 10; do r+="$(as $O aal2 $START $B1 owner_identity) "; done; is "ten uploads in a day" "$r" "ok ok ok ok ok ok ok ok ok ok "
is "the 11th is refused" "$(as $O aal2 $START $B1 owner_identity)" UPLOAD_LIMIT; is "and so is the 12th" "$(as $O aal2 $START $B1 owner_identity)" UPLOAD_LIMIT
is "the tenth file can still be confirmed" "$(as $O aal2 $CHECK $B1 owner_identity)" ok
is "the same owner's other business has its own ten" "$(as $O aal2 $START $B2 owner_identity)" ok
q "update public.owner_onboarding set current_step = 'identity' where business_id = '$B3'" > /dev/null
is "and so has another owner" "$(as $O2 aal2 $START $B3 owner_identity)" ok
q "update public.rate_limits set window_start = window_start - interval '1 day' where key like 'onboarding:idup:%'" > /dev/null
is "the next day it works again" "$(as $O aal2 $START $B1 owner_identity)" ok
q "delete from public.rate_limits where key like 'onboarding:idup:%'" > /dev/null
r=$(for _ in $(seq 15); do as $O aal2 $START $B1 owner_identity & done; wait); is "fifteen at once: exactly ten" "$(grep -c '^ok$' <<< "$r")/$(grep -c UPLOAD_LIMIT <<< "$r")" 10/5
is "only signed in people may call it" "$(q "select string_agg(r, ',') from unnest(array['anon', 'authenticated', 'service_role']) r where has_function_privilege(r, 'public.$START(uuid,text)', 'execute')")" authenticated

if ! zown_now; then
q "alter function public.$START(uuid, text) stable" > /dev/null; is "the rollback refuses a later version" "$("${P[@]}" -f "$RB" 2>&1 | code)" VERSION_MISMATCH; q "alter function public.$START(uuid, text) volatile" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1 && "${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "the rollback runs twice" || bad "rollback"; is "and restores exactly what was there" "$(fp)" "$before"
"${P[@]}" -f "$F" > /dev/null 2>&1; is "and it applies again" "$(fp)" "$after"
fi
echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
