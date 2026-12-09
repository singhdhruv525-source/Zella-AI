#!/usr/bin/env bash
# sql/zella_workspace_identity.sql (industry themes step 2, owner 9 Dec 2026) on an ISOLATED copy of production's
# structure (tests/lib/build_live.sh --until zella_industry_identity) with sql/zella_industry_identity.sql then applied,
# as production has it since 9 Dec 2026.
# Never production (QA-1). Made up people and businesses only (SEC-4). Checks:
#   - the file refuses while industries.identity is missing (step 1 not applied), changing nothing;
#   - before the file the behavior check fails: the workspace rows have no industry_identity (red);
#   - the copy runs production's zella_my_workspaces() (9e59bccd); the file refuses any isolation level but read
#     committed, applies (2b914dcb) and applies again; owner and grants unchanged, signed out callers can't run it;
#   - after the file: each workspace row has industry_identity = its industry's identity; null for a business with no
#     industry; every other key of every row is exactly as before; a person sees only their own active workspaces
#     (another business, a suspended membership and a signed out caller see nothing more than before);
#   - the migration (VERSION_MISMATCH) and the rollback (ROLLBACK_DRIFT) refuse a drifted function, changing nothing;
#   - the archived original: a re-run with it missing or altered stops (VERSION_MISMATCH); the rollback with it missing
#     stops with ROLLBACK_ARCHIVE_MISSING, altered (even with a matching stored md5) with ROLLBACK_DRIFT;
#   - the rollback, run twice through sql/rollback/run.sh, restores 9e59bccd exactly (same owner and grants, archive row
#     gone, the same answers as before); the behavior check fails again; the file applies again after it.
# Test databases (handoff rule 8): run-unique names (the database and the template build_live keeps, never the shared
# zlive), claimed for the whole run by tests/lib/name_claim.sh (#740); only what this run made is dropped, by its OID.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
ZSFX="$$_$RANDOM"; DB=${DB:-zwsid_$ZSFX}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zwsid_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
MIG="$REPO/sql/zella_workspace_identity.sql"; RB="$REPO/sql/rollback/zella_workspace_identity_rollback.sql"
STEP1="$REPO/sql/zella_industry_identity.sql"
# the state just before step 1 (sql/zella_industry_identity.sql, applied 9 Dec 2026): production now while sql/MANIFEST does
# not list step 1 yet, and the state before it once it does; this suite applies step 1 itself
zclaim_build --until zella_industry_identity || { echo "FAIL build"; exit 1; }
[ -n "$ZCLAIM_DB_OID" ] || { echo "FAIL the database's OID was not recorded"; exit 1; }
# a template this run made must have its OID recorded; once sql/MANIFEST lists step 1, --until builds the past state
# fresh and makes no template at all (tests/lib/build_live.sh), which is checked by a lookup that itself must succeed
if [ "$ZCLAIM_TPL_NEW" = 1 ] && [ -z "$ZCLAIM_TPL_OID" ]; then
  o=$(zclaim_oid "$ZPG_TEMPLATE") || { echo "FAIL could not check whether the template $ZPG_TEMPLATE exists"; exit 1; }
  [ -z "$o" ] || { echo "FAIL the template's OID was not recorded; $ZPG_TEMPLATE is kept (drop it by hand)"; exit 1; }
fi
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d "$DB" -c "$1"; }
OLD=9e59bccd03d0b2fb2898022dff298152; NEW=2b914dcbd1d2380e396c09d68cf771dd
S="'public.zella_my_workspaces()'::regprocedure"
# the function's md5, owner and grants, and the file's archive rows, as one fingerprint; unreadable fails the run
fp() { local o; o=$(q "select md5(pg_get_functiondef($S)) || ' ' || p.proowner::regrole || ' ' || coalesce(p.proacl::text, '') || ' archive:' ||
         (select count(*) from public.zella_function_archive where migration = 'zella_workspace_identity') from pg_proc p where p.oid = $S") && [ -n "$o" ] \
  || { zclaim_fail "the function's fingerprint could not be read"; o="unreadable_$RANDOM$RANDOM"; }; echo "$o"; }
md5now() { q "select md5(pg_get_functiondef($S))"; }
apply() { "${P[@]}" -d "$DB" -f "$1" 2>&1; }
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1; }
# zella_my_workspaces() as a signed in person ($1: a user id, or "" for a signed out caller), compact JSON
ws() { local claims="null"; [ -n "$1" ] && claims="json_build_object('sub', '$1', 'role', 'authenticated')::text"
  "${P[@]}" -d "$DB" -c "begin; select set_config('request.jwt.claims', $claims, true) is null; set local role authenticated; select public.zella_my_workspaces()::text; commit;" 2>&1 | grep -v '^[tf]$'; }

# people and businesses (made up): A owns Alpha (an industry with its own identity) and Bravo (no industry), and is
# a suspended member of Delta; B owns Charlie (same industry as Alpha)
UA=c3000000-0000-0000-0000-000000000001; UB=c3000000-0000-0000-0000-000000000002
BA=c3000000-0000-0000-0000-0000000000a1; BB=c3000000-0000-0000-0000-0000000000b1
BC=c3000000-0000-0000-0000-0000000000c1; BD=c3000000-0000-0000-0000-0000000000d1
IND=c3000000-0000-0000-0000-0000000000e1
IDENT='{"art": "dental", "ink": "#1F4E42", "deep": "#8CC9B8", "tint": "#E3F2EE"}'
q "insert into auth.users (id, email) values ('$UA', 'a@workspace-identity.test'), ('$UB', 'b@workspace-identity.test');
   insert into public.industries (id, name, slug) values ('$IND', 'Workspace identity test', 'zwsid-test');
   insert into public.businesses (id, name, timezone, is_active, onboarding_status, industry_id) values
     ('$BA', 'Alpha', 'UTC', true, 'active', '$IND'), ('$BB', 'Bravo', 'UTC', true, 'active', null),
     ('$BC', 'Charlie', 'UTC', true, 'active', '$IND'), ('$BD', 'Delta', 'UTC', true, 'active', '$IND');
   insert into public.business_members (business_id, user_id, role, status) values
     ('$BA', '$UA', 'owner', 'active'), ('$BB', '$UA', 'owner', 'active'), ('$BC', '$UB', 'owner', 'active'),
     ('$BD', '$UA', 'staff', 'suspended')" > /dev/null || { echo "FAIL fixture"; exit 1; }
# the behavior check: A's rows carry their industry's identity (Alpha) and null (Bravo); prints why it fails
behavior() { local j; j=$(ws "$UA")
  q "select case
       when not (r->0) ? 'industry_identity' or not (r->1) ? 'industry_identity' then 'FAILED: the workspace rows have no industry_identity'
       when (r->0)->'industry_identity' is distinct from (select identity from public.industries where id = '$IND') then 'FAILED: Alpha''s identity is not its industry''s'
       when (r->1)->'industry_identity' <> 'null'::jsonb then 'FAILED: Bravo (no industry) has an identity'
       else 'OK' end from (select '$j'::jsonb as r) x"; }

# step 1 missing: the file refuses
before=$(fp)
[ "$before" = "$OLD postgres {postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres} archive:0" ] && ok "the copy runs production's zella_my_workspaces() ($OLD), grants as production" || bad "unexpected start: $before"
out=$(apply "$MIG"); [[ "$out" == *VERSION_MISMATCH*industries.identity* ]] && [ "$(fp)" = "$before" ] && ok "refuses before step 1 (industries.identity missing: VERSION_MISMATCH), nothing changed" || bad "without step 1: $out"
out=$(apply "$STEP1"); [ $? -eq 0 ] || { bad "step 1 (sql/zella_industry_identity.sql) did not apply: $(echo "$out" | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
q "update public.industries set identity = '$IDENT'::jsonb where id = '$IND'" > /dev/null
[ "$(q "select count(*) from public.industries where id = '$IND' and identity = '$IDENT'::jsonb")" = 1 ] && ok "step 1 applied; the test industry has its own identity" || bad "test industry identity"

# red: before the file
A0=$(ws "$UA"); B0=$(ws "$UB"); N0=$(ws "")
[ "$(behavior)" = "FAILED: the workspace rows have no industry_identity" ] && ok "before: the workspace rows have no industry_identity (the finding)" || bad "before: behavior did not fail as expected: $(behavior)"
[ "$(q "select string_agg(e->>'name', ',' order by e->>'name') from jsonb_array_elements('$A0'::jsonb) e")" = "Alpha,Bravo" ] && [ "$N0" = "[]" ] && ok "before: A sees Alpha and Bravo; signed out sees []" || bad "before: A $A0, signed out $N0"

# apply
out=$({ echo "set default_transaction_isolation = 'repeatable read';"; cat "$MIG"; } | "${P[@]}" -d "$DB" -f - 2>&1)
[[ "$out" == *ISOLATION_REQUIRED* ]] && [ "$(fp)" = "$before" ] && ok "refuses repeatable read (ISOLATION_REQUIRED), nothing changed" || bad "isolation check: $out"
out=$(apply "$MIG"); [ $? -eq 0 ] && [ "$(md5now)" = "$NEW" ] && ok "applies ($NEW)" || { bad "apply: $(echo "$out" | grep -m1 ERROR) $(md5now)"; echo "$fails failed"; exit 1; }
after=$(fp)
rest=${before#"$OLD "}; rest=${rest%" archive:0"}
[ "$after" = "$NEW $rest archive:1" ] && ok "owner and grants unchanged; the original is archived (one row)" || bad "after apply: $after (before $before)"
[ "$(q "select a.definition_md5 = '$OLD' and md5(a.definition) = '$OLD' from public.zella_function_archive a where migration = 'zella_workspace_identity'")" = t ] && ok "the archived original is whole and is $OLD" || bad "archive content"
out=$(apply "$MIG"); [ $? -eq 0 ] && [ "$(fp)" = "$after" ] && ok "applies again, nothing changes" || bad "second apply: $out"
[ "$(q "select has_function_privilege('anon', $S, 'execute')")" = f ] && [ "$(q "select has_function_privilege('authenticated', $S, 'execute')")" = t ] && ok "signed out callers can't run it; signed in people can" || bad "grants"

# green
[ "$(behavior)" = OK ] && ok "after: Alpha has its industry's identity, Bravo (no industry) has null" || bad "after: $(behavior)"
A1=$(ws "$UA"); B1=$(ws "$UB"); N1=$(ws "")
[ "$(q "select (select jsonb_agg(e - 'industry_identity') from jsonb_array_elements('$A1'::jsonb) e) = '$A0'::jsonb and (select jsonb_agg(e - 'industry_identity') from jsonb_array_elements('$B1'::jsonb) e) = '$B0'::jsonb")" = t ] && ok "every other key of every row is exactly as before (A and B)" || bad "other keys changed: $A1 vs $A0"
[ "$(q "select string_agg(e->>'name', ',' order by e->>'name') from jsonb_array_elements('$A1'::jsonb) e")" = "Alpha,Bravo" ] && ok "A still sees only Alpha and Bravo (not B's Charlie, not Delta where A is suspended)" || bad "A sees: $A1"
[ "$(q "select jsonb_array_length(r)::text || ' ' || (r->0->>'name') || ' ' || (r->0->'industry_identity' = '$IDENT'::jsonb)::text from (select '$B1'::jsonb as r) x")" = "1 Charlie true" ] && ok "B sees only Charlie, with the industry's identity" || bad "B sees: $B1"
[ "$N1" = "[]" ] && ok "a signed out caller still gets []" || bad "signed out: $N1"
q "update public.industries set identity = '{\"art\": \"vet\", \"ink\": \"#385C1F\", \"deep\": \"#A8D08B\", \"tint\": \"#ECF7E3\"}'::jsonb where id = '$IND'" > /dev/null
[ "$(q "select ('$(ws "$UA")'::jsonb->0->'industry_identity'->>'art')")" = vet ] && ok "an identity saved later shows at the next read (read live, nothing copied)" || bad "identity not live"
q "update public.industries set identity = '$IDENT'::jsonb where id = '$IND'" > /dev/null

# the archived original, tampered with
q "update public.zella_function_archive set definition = definition || ' ' where migration = 'zella_workspace_identity'" > /dev/null
held=$(fp); out=$(apply "$MIG"); [[ "$out" == *VERSION_MISMATCH*archived* ]] && [ "$(fp)" = "$held" ] && ok "a re-run with an altered archive stops (VERSION_MISMATCH)" || bad "re-run altered archive: $out"
out=$(rollback); [[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(fp)" = "$held" ] && ok "the rollback with an altered archive (stored md5 still $OLD) stops (ROLLBACK_DRIFT), nothing changed" || bad "rollback altered archive: $out"
q "update public.zella_function_archive set definition = left(definition, length(definition) - 1) where migration = 'zella_workspace_identity'" > /dev/null
q "create table public.zwsid_keep as select * from public.zella_function_archive where migration = 'zella_workspace_identity'; delete from public.zella_function_archive where migration = 'zella_workspace_identity'" > /dev/null
held=$(fp); out=$(apply "$MIG"); [[ "$out" == *VERSION_MISMATCH*archived* ]] && [ "$(fp)" = "$held" ] && ok "a re-run with the archive missing stops (VERSION_MISMATCH)" || bad "re-run missing archive: $out"
out=$(rollback); [[ "$out" == *ROLLBACK_ARCHIVE_MISSING* ]] && [ "$(fp)" = "$held" ] && ok "the rollback with the archive missing stops (ROLLBACK_ARCHIVE_MISSING), nothing changed" || bad "rollback missing archive: $out"
q "insert into public.zella_function_archive select * from public.zwsid_keep; drop table public.zwsid_keep" > /dev/null
[ "$(fp)" = "$after" ] || bad "archive not put back: $(fp)"

# drift
q "create or replace function public.zella_my_workspaces() returns jsonb language sql stable security definer set search_path = public as \$\$ select '[]'::jsonb \$\$" > /dev/null
drift=$(fp)
out=$(apply "$MIG"); [[ "$out" == *VERSION_MISMATCH* ]] && [ "$(fp)" = "$drift" ] && ok "the migration refuses a drifted function (VERSION_MISMATCH), nothing changed" || bad "migration drift: $out"
out=$(rollback); [[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(fp)" = "$drift" ] && ok "the rollback refuses a drifted function (ROLLBACK_DRIFT), nothing changed" || bad "rollback drift: $out"
# put this file's version back exactly (its text from the file), so the rollback can run
awk '/^create or replace function public.zella_my_workspaces/,/^\$\$;/' "$MIG" | "${P[@]}" -d "$DB" -f - > /dev/null
[ "$(fp)" = "$after" ] || bad "could not restore this file's version: $(fp)"

# rollback, twice
out=$(rollback); r1=$?; out2=$(rollback); r2=$?
[ $r1 -eq 0 ] && [ $r2 -eq 0 ] && ok "the rollback runs twice" || bad "rollback: $out $out2"
[ "$(fp)" = "$before" ] && ok "the rollback restores $OLD exactly, same owner and grants, archive row gone" || bad "after rollback: $(fp) (before $before)"
[ "$(ws "$UA")" = "$A0" ] && [ "$(ws "$UB")" = "$B0" ] && [ "$(ws "")" = "$N0" ] && ok "after the rollback every answer is exactly as before the file" || bad "answers after rollback differ"
[ "$(behavior)" = "FAILED: the workspace rows have no industry_identity" ] && ok "after the rollback the finding is back (behavior fails)" || bad "after rollback: $(behavior)"
out=$(apply "$MIG"); [ $? -eq 0 ] && [ "$(fp)" = "$after" ] && [ "$(behavior)" = OK ] && ok "applies again after the rollback" || bad "reapply: $out"

# the files' shape (the release rehearsal's checks)
python3 "$REPO/sql/rollback/validate.py" --migration "$MIG" && python3 "$REPO/sql/rollback/validate.py" --lock "$MIG" \
  && python3 "$REPO/sql/rollback/validate.py" "$RB" && python3 "$REPO/sql/rollback/validate.py" --lock "$RB" \
  && ok "validate.py: one transaction, read committed check and schema lock first (both files)" || bad "validate.py"
grep -q "^set local lock_timeout = '2s';" "$MIG" && grep -q "^set local lock_timeout = '2s';" "$RB" && ok "both files wait at most 2 seconds for a lock" || bad "lock_timeout"

echo; echo "$passes passed, $fails failed"
ZCLAIM_STATUS=$([ $fails = 0 ] && echo 0 || echo 1)
[ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
