#!/usr/bin/env bash
# sql/zella_service_role_default_grants.sql on an ISOLATED copy of production's structure (tests/lib/build_live.sh),
# never production. Production's default privileges give service_role EXECUTE on new public functions and every
# privilege on new public tables; the isolated copy has no such default, so the fixture grants them first, as
# production has them after the 8 Dec 2026 deploy (cards 08 and 09). Checks:
#   - the fixture is production's state: the three functions' md5s, {postgres=X,service_role=X}, and service_role
#     holding every table privilege on auto_reload_cap_overrides; service_role can call the functions and write the table;
#   - the migration and the rollback refuse anything but read committed, and wait for the schema change lock;
#   - the migration refuses (VERSION_MISMATCH, nothing changed) a drifted function, an extra grantee and a table grant
#     that is neither production's nor its own result;
#   - it applies, and applies again changing nothing; afterwards each function is {postgres=X/postgres} and the table
#     gives service_role select only; the md5s are unchanged; service_role can no longer call the functions or write the
#     table but still reads it, and the sms_messages and email_messages guard still runs for service_role's inserts;
#   - the rollback, run twice through sql/rollback/run.sh, restores the fixture's grants exactly (ACL text compared);
#     it refuses (ROLLBACK_DRIFT, nothing changed) drifted grants and a drifted function;
#   - with nothing to revoke (no default privileges) the migration and the rollback change and record nothing;
#   - the migration applies again after the rollback;
#   - SELECT held WITH GRANT OPTION (with every right, or alone) keeps SELECT and loses the option, so service_role can't
#     pass reads on; recorded and given back exactly; granted again, refused both ways (CodeAnt round 3).
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
ZSFX="$$_$RANDOM"; DB=${DB:-zsrg_$ZSFX}
# the template build_live keeps: run-unique by default (never the shared zlive); names, isolation check, claim, OIDs
# and cleanup are tests/lib/name_claim.sh's (#740): only what this run made is dropped
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zsrg_tpl_$ZSFX}
. "$REPO/tests/lib/own_state.sh" zella_service_role_default_grants   # applied (sql/MANIFEST): the state before it
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -v ON_ERROR_ROLLBACK=off)
MIG="$REPO/sql/zella_service_role_default_grants.sql"; RB="$REPO/sql/rollback/zella_service_role_default_grants_rollback.sql"
zclaim_build ${zown_until:+--until "$zown_until"} || { echo "FAIL build"; exit 1; }
[ -n "$ZCLAIM_DB_OID" ] || { echo "FAIL the database's OID was not recorded"; exit 1; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d "$DB" -c "$1"; }
mig() { "${P[@]}" -d "$DB" -f "$MIG" 2>&1; }
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1; }
FNS="'public.zella_sms_destination(text)'::regprocedure, 'public.zella_dispatch_destination_ok(uuid,uuid,text,text)'::regprocedure, 'public.zella_dispatch_destination_guard()'::regprocedure"
md5s() { q "select string_agg(md5(pg_get_functiondef(f)), ' ' order by f::text) from unnest(array[$FNS]) f"; }
# every grant on the three functions and the table, as stored (ACL text, so order and grantor count)
acl() { q "set search_path = pg_catalog; select string_agg(p.oid::regprocedure || ' ' || pg_get_userbyid(p.proowner) || ' ' || coalesce(p.proacl::text, '-'), ' | ' order by p.oid::regprocedure::text) from pg_proc p where p.oid in ($FNS)" \
        && q "select 'table ' || pg_get_userbyid(relowner) || ' ' || coalesce(relacl::text, '-') from pg_class where oid = 'public.auto_reload_cap_overrides'::regclass"; }
# what service_role may do: call each function, and each table privilege
can() { q "select string_agg(has_function_privilege('service_role', f, 'EXECUTE')::text, ' ' order by f::text) from unnest(array[$FNS]) f" \
        && q "select string_agg(p || '=' || has_table_privilege('service_role', 'public.auto_reload_cap_overrides', p)::text, ' ') from unnest(array['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER']) p"; }
rec() { q "select coalesce((select value::text from public.zella_migration_values where migration = 'zella_service_role_default_grants' and key = 'revoked'), 'none')"; }
WANT_MD5="4f212ddbbd84ed4cf6c923a84843f47e 7cbefabbb16b2faf013b3413bd3d7ef9 0b8f40ab34fb826c9e231c59169c18f1"

# the two files the migration fixes are in the state it is built from (sql/MANIFEST, before this file)
[ "$(q "select to_regprocedure('public.zella_dispatch_destination_guard()') is not null and to_regclass('public.auto_reload_cap_overrides') is not null")" = t ] \
  || bad "fixture: zella_dispatch_destination or zella_auto_reload_cap_max is not in the state before this file"
if ! zown_now; then
# without production's default privileges (the isolated copy as built) there is nothing to revoke: no change, no record
plain_acl=$(acl)
out=$(mig) && [ "$(acl)" = "$plain_acl" ] && [ "$(rec)" = none ] && ok "with nothing to revoke it changes and records nothing" || bad "no-op apply: $out $(acl) $(rec)"
out=$(rollback) && [ "$(acl)" = "$plain_acl" ] && ok "with no record the rollback changes nothing" || bad "no-op rollback: $out $(acl)"
# production's default privileges, as production has them (deploy record, cards 08 and 09)
q "grant execute on function public.zella_sms_destination(text), public.zella_dispatch_destination_ok(uuid,uuid,text,text), public.zella_dispatch_destination_guard() to service_role;
   grant all on table public.auto_reload_cap_overrides to service_role" > /dev/null || bad "fixture grants"

[ "$(md5s)" = "$WANT_MD5" ] && ok "the copy has production's three functions (md5)" || bad "unexpected md5s: $(md5s)"
before_acl=$(acl)
want_fn='public.zella_dispatch_destination_guard() postgres {postgres=X/postgres,service_role=X/postgres} | public.zella_dispatch_destination_ok(uuid,uuid,text,text) postgres {postgres=X/postgres,service_role=X/postgres} | public.zella_sms_destination(text) postgres {postgres=X/postgres,service_role=X/postgres}'
[ "$(echo "$before_acl" | head -1)" = "$want_fn" ] && ok "fixture: each function is {postgres=X,service_role=X}, as production" || bad "fixture function grants: $before_acl"
grep -Eq '^table postgres \{postgres=arwdDxtm?/postgres,service_role=arwdDxtm?/postgres\}$' <<< "$(tail -1 <<< "$before_acl")" \
  && ok "fixture: service_role holds every privilege on auto_reload_cap_overrides, as production" || bad "fixture table grants: $before_acl"
before_can=$(can)
[ "$before_can" = "$(printf 'true true true\nSELECT=true INSERT=true UPDATE=true DELETE=true TRUNCATE=true REFERENCES=true TRIGGER=true')" ] \
  && ok "before: service_role can call the three functions and write the table" || bad "before: $before_can"
q "set role service_role; select public.zella_sms_destination('+15550100123') is not null" > /dev/null 2>&1 \
  && ok "before: service_role calls zella_sms_destination" || bad "before: service_role could not call zella_sms_destination"

# isolation and lock
for f in "$MIG" "$RB"; do
  out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -d "$DB" -f "$f" 2>&1)
  [ $? -ne 0 ] && grep -q ISOLATION_REQUIRED <<< "$out" && [ "$(acl)" = "$before_acl" ] \
    && ok "$(basename "$f") refuses repeatable read (ISOLATION_REQUIRED), nothing changed" || bad "$(basename "$f") at repeatable read: $out"
  "${P[@]}" -d "$DB" -c "select pg_advisory_lock(hashtextextended('zella_schema_change', 0)), pg_sleep(4)" > /dev/null 2>&1 &
  holder=$!; sleep 1
  out=$(PGOPTIONS='-c lock_timeout=1000' "${P[@]}" -d "$DB" -f "$f" 2>&1)
  [ $? -ne 0 ] && grep -q 'lock timeout' <<< "$out" && [ "$(acl)" = "$before_acl" ] \
    && ok "$(basename "$f") waits for the schema change lock, nothing changed" || bad "$(basename "$f") did not wait for the schema change lock: $out"
  wait $holder
done

# version guard: a drifted function, an extra grantee, a table grant that is neither state
def=$(q "select pg_get_functiondef('public.zella_sms_destination(text)'::regprocedure)")
q "$(echo "$def" | sed 's/^AS \$function\$/AS $function$ -- drift/')" > /dev/null
out=$(mig); [ $? -ne 0 ] && grep -q 'VERSION_MISMATCH: public.zella_sms_destination(text) is not the version' <<< "$out" && [ "$(acl)" = "$before_acl" ] \
  && ok "refuses a drifted function (VERSION_MISMATCH), nothing changed" || bad "drifted function: $out"
q "$def" > /dev/null; [ "$(md5s)" = "$WANT_MD5" ] || bad "could not put the function back"
q "grant execute on function public.zella_dispatch_destination_ok(uuid,uuid,text,text) to authenticated" > /dev/null
out=$(mig); [ $? -ne 0 ] && grep -q 'VERSION_MISMATCH: public.zella_dispatch_destination_ok.* has grants' <<< "$out" \
  && ok "refuses an extra grantee on a function (VERSION_MISMATCH)" || bad "extra grantee: $out"
q "revoke execute on function public.zella_dispatch_destination_ok(uuid,uuid,text,text) from authenticated" > /dev/null
q "revoke update on public.auto_reload_cap_overrides from service_role" > /dev/null
out=$(mig); [ $? -ne 0 ] && grep -q 'VERSION_MISMATCH: public.auto_reload_cap_overrides has grants' <<< "$out" \
  && ok "refuses a table grant that is neither production's nor its result (VERSION_MISMATCH)" || bad "table drift: $out"
q "grant update on public.auto_reload_cap_overrides to service_role" > /dev/null
q "grant update (reason) on public.auto_reload_cap_overrides to service_role" > /dev/null
out=$(mig); [ $? -ne 0 ] && grep -q 'VERSION_MISMATCH: public.auto_reload_cap_overrides has column grants' <<< "$out" \
  && ok "refuses a column grant on the table (VERSION_MISMATCH; CodeAnt on #744)" || bad "column grant: $out"
q "revoke update (reason) on public.auto_reload_cap_overrides from service_role" > /dev/null
# a changed owner (CodeAnt round 4 on #744): the guards leave the owner out of the other-grantee count, so the owner
# must be the one the file was written for, postgres. A function, then the table, owned by another role (authenticated
# here: changing the owner there and back keeps the ACL exactly) is refused, nothing changed
q "alter function public.zella_dispatch_destination_guard() owner to authenticated" > /dev/null
out=$(mig); [ $? -ne 0 ] && grep -q 'VERSION_MISMATCH: public.zella_dispatch_destination_guard() is not owned by postgres' <<< "$out" \
  && ok "refuses a function owned by another role (VERSION_MISMATCH)" || bad "function owner: $out"
q "alter function public.zella_dispatch_destination_guard() owner to postgres" > /dev/null
q "alter table public.auto_reload_cap_overrides owner to authenticated" > /dev/null
out=$(mig); [ $? -ne 0 ] && grep -q 'VERSION_MISMATCH: public.auto_reload_cap_overrides is not owned by postgres' <<< "$out" \
  && ok "refuses the table owned by another role (VERSION_MISMATCH)" || bad "table owner: $out"
q "alter table public.auto_reload_cap_overrides owner to postgres" > /dev/null
# a grant to service_role made by another grantor (CodeAnt round 5 on #744): the file revokes as postgres, so only
# postgres's grants are its to revoke, and the rollback gives back postgres's grants. Without another grantee such a
# grant can only be service_role's own, made with a grant option postgres gave it; refused by name, nothing changed
q "grant execute on function public.zella_sms_destination(text) to service_role with grant option" > /dev/null
q "set role service_role; grant execute on function public.zella_sms_destination(text) to service_role" > /dev/null || bad "fixture: service_role's own grant"
out=$(mig); [ $? -ne 0 ] && grep -q 'VERSION_MISMATCH: public.zella_sms_destination(text) has a grant to service_role made by service_role, not postgres' <<< "$out" \
  && grep -q 'service_role=X/service_role' <<< "$(head -1 <<< "$(acl)")" \
  && ok "refuses a function grant to service_role made by another grantor (VERSION_MISMATCH, named), nothing changed" || bad "function grantor: $out"
q "revoke grant option for execute on function public.zella_sms_destination(text) from service_role cascade" > /dev/null
q "grant select on table public.auto_reload_cap_overrides to service_role with grant option" > /dev/null
q "set role service_role; grant select on table public.auto_reload_cap_overrides to service_role" > /dev/null || bad "fixture: service_role's own table grant"
out=$(mig); [ $? -ne 0 ] && grep -q 'VERSION_MISMATCH: public.auto_reload_cap_overrides has a grant to service_role made by service_role, not postgres' <<< "$out" \
  && grep -q 'service_role=r/service_role' <<< "$(tail -1 <<< "$(acl)")" \
  && ok "refuses a table grant to service_role made by another grantor (VERSION_MISMATCH, named), nothing changed" || bad "table grantor: $out"
q "revoke grant option for select on table public.auto_reload_cap_overrides from service_role cascade" > /dev/null
[ "$(acl)" = "$before_acl" ] && ok "the refusals changed nothing (grants as before)" || bad "grants changed by a refusal: $(acl)"

# apply, twice
out=$(mig) && ok "applies" || bad "apply: $out"
# the table rights depend on the server: MAINTAIN exists from PostgreSQL 17, and the file revokes it there too
# (CodeAnt nitpick on #744: a fixed list fails on 17)
maint=$([ "$(q "select current_setting('server_version_num')::int >= 170000")" = t ] && echo ', "MAINTAIN"')
[ "$(rec)" = "{\"table\": [\"DELETE\", \"INSERT\", \"REFERENCES\", \"TRIGGER\", \"TRUNCATE\", \"UPDATE\"$maint], \"grantor\": \"postgres\", \"functions\": [\"public.zella_sms_destination(text)\", \"public.zella_dispatch_destination_ok(uuid,uuid,text,text)\", \"public.zella_dispatch_destination_guard()\"], \"table_grantable\": [], \"functions_grantable\": []}" ] \
  && ok "it records exactly what it revoked, and that postgres granted it" || bad "record: $(rec)"
fi
# production now, too, from here to the second apply. The isolated copy has none of production's default privileges, so
# there this shows that no file applied since gives service_role any of it back, not what production's catalog holds
after_acl=$(acl)
want_after='public.zella_dispatch_destination_guard() postgres {postgres=X/postgres} | public.zella_dispatch_destination_ok(uuid,uuid,text,text) postgres {postgres=X/postgres} | public.zella_sms_destination(text) postgres {postgres=X/postgres}'
[ "$(echo "$after_acl" | head -1)" = "$want_after" ] && ok "after: each function is {postgres=X/postgres}" || bad "after function grants: $after_acl"
grep -Eq '^table postgres \{postgres=arwdDxtm?/postgres,service_role=r/postgres\}$' <<< "$(tail -1 <<< "$after_acl")" \
  && ok "after: service_role keeps select only on auto_reload_cap_overrides" || bad "after table grants: $after_acl"
[ "$(md5s)" = "$WANT_MD5" ] && ok "after: no function body changed" || bad "md5s after: $(md5s)"
[ "$(can)" = "$(printf 'false false false\nSELECT=true INSERT=false UPDATE=false DELETE=false TRUNCATE=false REFERENCES=false TRIGGER=false')" ] \
  && ok "after: service_role can't call the functions or write the table, and still reads it" || bad "after: $(can)"
out=$(q "set role service_role; select public.zella_sms_destination('+15550100123')" 2>&1)
grep -q 'permission denied for function zella_sms_destination' <<< "$out" && ok "after: service_role's call is refused" || bad "after call: $out"
q "set role service_role; select count(*) from public.auto_reload_cap_overrides" > /dev/null 2>&1 && ok "after: service_role reads the table" || bad "after: service_role can't read the table"
for t in sms_messages:to_number:+15550100123 email_messages:to_email:someone@example.com; do
  IFS=: read -r tbl col val <<< "$t"
  out=$(q "set role service_role; insert into public.$tbl (business_id, direction, $col) values (gen_random_uuid(), 'outbound', '$val')" 2>&1)
  grep -q 'DESTINATION_MISMATCH' <<< "$out" && ! grep -q 'permission denied' <<< "$out" \
    && ok "after: the guard on $tbl still runs for service_role (DESTINATION_MISMATCH, no permission error)" || bad "after: insert into $tbl: $out"
done
if zown_now; then echo; [ $fails = 0 ] && echo "ALL PASSED" || echo "$fails FAILED"; exit $((fails > 0)); fi
out=$(mig) && [ "$(acl)" = "$after_acl" ] && ok "applies again, changing nothing" || bad "second apply: $out $(acl)"

# rollback, twice, exact; drift refused
# the rollback grants as postgres, so it gives back only a record of postgres's grants (CodeAnt round 5 on #744)
q "update public.zella_migration_values set value = value || '{\"grantor\": \"service_role\"}' where migration = 'zella_service_role_default_grants'" > /dev/null
out=$(rollback); [ $? -ne 0 ] && grep -q 'ROLLBACK_DRIFT: the record names grantor service_role' <<< "$out" && [ "$(acl)" = "$after_acl" ] \
  && ok "the rollback refuses a record of grants made by another grantor (ROLLBACK_DRIFT), nothing changed" || bad "rollback grantor record: $out"
q "update public.zella_migration_values set value = value || '{\"grantor\": \"postgres\"}' where migration = 'zella_service_role_default_grants'" > /dev/null
out=$(rollback) && [ "$(acl)" = "$before_acl" ] && ok "the rollback restores production's grants exactly" || bad "rollback: $out $(acl)"
[ "$(rec)" = none ] && ok "the rollback removes the record" || bad "record after rollback: $(rec)"
out=$(rollback) && [ "$(acl)" = "$before_acl" ] && ok "the rollback runs again, changing nothing" || bad "second rollback: $out $(acl)"
[ "$(can)" = "$before_can" ] && [ "$(md5s)" = "$WANT_MD5" ] && ok "after the rollback service_role may do exactly what it could before; bodies unchanged" || bad "after rollback: $(can) $(md5s)"
out=$(mig) && [ "$(acl)" = "$after_acl" ] && ok "applies again after the rollback" || bad "reapply: $out"
q "grant insert on public.auto_reload_cap_overrides to service_role" > /dev/null
out=$(rollback); [ $? -ne 0 ] && grep -q ROLLBACK_DRIFT <<< "$out" && grep -q 'service_role=ar/postgres' <<< "$(tail -1 <<< "$(acl)")" \
  && ok "the rollback refuses drifted table grants (ROLLBACK_DRIFT), nothing changed" || bad "rollback over table drift: $out"
q "revoke insert on public.auto_reload_cap_overrides from service_role; grant execute on function public.zella_sms_destination(text) to service_role" > /dev/null
out=$(rollback); [ $? -ne 0 ] && grep -q 'ROLLBACK_DRIFT: public.zella_sms_destination(text) has grants the file did not leave' <<< "$out" \
  && ok "the rollback refuses a function granted again by hand (ROLLBACK_DRIFT)" || bad "rollback over a regranted function: $out"
out=$(mig); [ $? -ne 0 ] && grep -q 'VERSION_MISMATCH: service_role was granted again after this file ran' <<< "$out" \
  && ok "a second apply refuses grants made again after it ran (VERSION_MISMATCH)" || bad "apply over a regrant: $out"
q "revoke execute on function public.zella_sms_destination(text) from service_role" > /dev/null
q "$(echo "$def" | sed 's/^AS \$function\$/AS $function$ -- drift/')" > /dev/null
out=$(rollback); [ $? -ne 0 ] && grep -q 'ROLLBACK_DRIFT: public.zella_sms_destination(text) is not the version' <<< "$out" && [ "$(acl)" = "$after_acl" ] \
  && ok "the rollback refuses a drifted function (ROLLBACK_DRIFT), nothing changed" || bad "rollback over a drifted function: $out"
q "$def" > /dev/null
q "grant update (reason) on public.auto_reload_cap_overrides to service_role" > /dev/null
out=$(rollback); [ $? -ne 0 ] && grep -q 'ROLLBACK_DRIFT: public.auto_reload_cap_overrides has column grants' <<< "$out" \
  && ok "the rollback refuses a column grant on the table (ROLLBACK_DRIFT)" || bad "rollback over a column grant: $out"
q "revoke update (reason) on public.auto_reload_cap_overrides from service_role" > /dev/null
q "alter function public.zella_sms_destination(text) owner to authenticated" > /dev/null
out=$(rollback); [ $? -ne 0 ] && grep -q 'ROLLBACK_DRIFT: public.zella_sms_destination(text) is not owned by postgres' <<< "$out" \
  && ok "the rollback refuses a function owned by another role (ROLLBACK_DRIFT; CodeAnt round 4)" || bad "rollback function owner: $out"
q "alter function public.zella_sms_destination(text) owner to postgres" > /dev/null
q "alter table public.auto_reload_cap_overrides owner to authenticated" > /dev/null
out=$(rollback); [ $? -ne 0 ] && grep -q 'ROLLBACK_DRIFT: public.auto_reload_cap_overrides is not owned by postgres' <<< "$out" \
  && ok "the rollback refuses the table owned by another role (ROLLBACK_DRIFT)" || bad "rollback table owner: $out"
q "alter table public.auto_reload_cap_overrides owner to postgres" > /dev/null
[ "$(acl)" = "$after_acl" ] && ok "the owner refusals changed nothing" || bad "owner refusals changed grants: $(acl)"
out=$(rollback) && [ "$(acl)" = "$before_acl" ] && ok "with the drift undone the rollback restores production's grants" || bad "final rollback: $out"
# CodeAnt nitpick on #744: a right service_role held WITH GRANT OPTION comes back with it. One function's EXECUTE and
# the table's DELETE are held with the option; the file records them, and the rollback gives back exactly that ACL
q "grant execute on function public.zella_sms_destination(text) to service_role with grant option;
   grant delete on table public.auto_reload_cap_overrides to service_role with grant option" > /dev/null || bad "grant option fixture"
go_acl=$(acl)
grep -q 'zella_sms_destination(text) postgres {postgres=X/postgres,service_role=X\*/postgres}' <<< "$go_acl" && grep -q 'service_role=[a-zA-Z]*d\*' <<< "$(tail -1 <<< "$go_acl")" \
  || bad "grant option fixture: $go_acl"
out=$(mig) && [ "$(acl)" = "$after_acl" ] && grep -q '"table_grantable": \["DELETE"\], "functions_grantable": \["public.zella_sms_destination(text)"\]' <<< "$(rec)" \
  && ok "with grant options held, it revokes as before and records which rights had them" || bad "apply with grant options: $out $(rec)"
out=$(rollback) && [ "$(acl)" = "$go_acl" ] && ok "the rollback gives the rights back WITH GRANT OPTION where they had it (ACL exact)" || bad "rollback with grant options: $out $(acl)"
# CodeAnt round 3 on #744: service_role keeps SELECT, but never WITH GRANT OPTION, or it could pass reads of the table on
# to any role. Every right held with the option (SELECT too): the file leaves select alone, without the option
q "grant all on table public.auto_reload_cap_overrides to service_role with grant option" > /dev/null || bad "select grant option fixture"
sel_acl=$(acl)
grep -q 'service_role=[a-zA-Z*]*r\*' <<< "$(tail -1 <<< "$sel_acl")" || bad "select grant option fixture: $sel_acl"
out=$(mig) && [ "$(acl)" = "$after_acl" ] && grep -q '"select_grantable": true' <<< "$(rec)" \
  && ok "SELECT held WITH GRANT OPTION: the option is revoked (select only, as after), and recorded" || bad "apply with select grant option: $out $(acl) $(rec)"
out=$(q "set role service_role; grant select on public.auto_reload_cap_overrides to authenticated" 2>&1)
! grep -q t <<< "$(q "select has_table_privilege('authenticated', 'public.auto_reload_cap_overrides', 'SELECT')")" \
  && ok "after: service_role can't pass reads of the table on to another role" || bad "service_role delegated select: $out"
out=$(rollback) && [ "$(acl)" = "$sel_acl" ] && ok "the rollback gives SELECT's grant option back (ACL exact)" || bad "rollback with select grant option: $out $(acl)"
# the file's own result, but delegable: select only, held WITH GRANT OPTION, and no function grant
q "revoke all on table public.auto_reload_cap_overrides from service_role cascade;
   grant select on table public.auto_reload_cap_overrides to service_role with grant option;
   revoke execute on function public.zella_sms_destination(text), public.zella_dispatch_destination_ok(uuid,uuid,text,text), public.zella_dispatch_destination_guard() from service_role cascade" > /dev/null || bad "select only fixture"
so_acl=$(acl)
out=$(mig) && [ "$(acl)" = "$after_acl" ] && [ "$(rec)" = '{"table": [], "grantor": "postgres", "functions": [], "table_grantable": [], "select_grantable": true, "functions_grantable": []}' ] \
  && ok "select only WITH GRANT OPTION: the option is revoked and recorded (nothing else)" || bad "apply select only with option: $out $(acl) $(rec)"
out=$(mig) && [ "$(acl)" = "$after_acl" ] && ok "applies again, changing nothing" || bad "second apply, select only: $out"
q "grant select on table public.auto_reload_cap_overrides to service_role with grant option" > /dev/null
out=$(mig); [ $? -ne 0 ] && grep -q 'VERSION_MISMATCH: service_role was granted again after this file ran' <<< "$out" \
  && ok "a second apply refuses SELECT's grant option given again after it ran (VERSION_MISMATCH)" || bad "apply over a regranted option: $out"
out=$(rollback); [ $? -ne 0 ] && grep -q ROLLBACK_DRIFT <<< "$out" && [ "$(acl)" = "$so_acl" ] \
  && ok "the rollback refuses a grant option it did not leave (ROLLBACK_DRIFT), nothing changed" || bad "rollback over a regranted option: $out $(acl)"
q "revoke grant option for select on table public.auto_reload_cap_overrides from service_role cascade" > /dev/null
out=$(rollback) && [ "$(acl)" = "$so_acl" ] && ok "the rollback gives back select WITH GRANT OPTION (ACL exact)" || bad "rollback select only with option: $out $(acl)"

echo; [ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
