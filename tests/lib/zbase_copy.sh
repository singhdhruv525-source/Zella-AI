#!/usr/bin/env bash
# Sourced by tests that run on a copy of the schema baseline (tests/lib/zbase_template.sh: restored from sql/baseline, again when it changes). Needs P
# (the psql command array, without -d), REPO, DB, ZPG_HOST, ZPG_PORT, the guard already run for DB, and RB (the rollback
# file) before rollback is called. Never production (QA-1). Test people only.
#   zella_zbase_copy                 (re)creates DB from zbase; exits the calling script on a problem
#   q <sql>, apply <file>            run on DB (warnings hidden); apply prints psql's output
#   rollback                         runs RB through sql/rollback/run.sh
#   md5of <regprocedure>             md5 of that function's definition
#   j <key...>                       reads a JSON object on stdin and prints those keys
#   as <user> <expression>           the expression's value as that signed in person (ERR:<message> on an error)
. "$REPO/tests/lib/zbase_template.sh"   # the template is named by the baseline it was built from, so it is never a stale one
zella_zbase_copy() {
  local tpl; tpl=$(zella_zbase_template) || { echo "could not build the baseline's template"; exit 1; }
  "${P[@]}" -d postgres -c "set client_min_messages = warning" -c "drop database if exists $DB" -c "create database $DB template $tpl" > /dev/null || exit 1
}
q() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "$1"; }
apply() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -f "$1" 2>&1; }
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1; }
md5of() { q "select md5(pg_get_functiondef('$1'::regprocedure))"; }
j() { python3 -c 'import json,sys; d=json.load(sys.stdin); print(" ".join(str(d.get(k)) for k in sys.argv[1:]))' "$@"; }
as() { q "do \$\$ declare r text; begin perform set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', '$1', true); set local role authenticated; begin r := $2; exception when others then r := 'ERR:' || sqlerrm; end; reset role;
  raise warning 'R=%', r; end \$\$" 2>&1 | sed -n 's/.*R=//p' | head -1; }
