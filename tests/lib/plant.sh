#!/usr/bin/env bash
# Shows that a suite's checks on production now can fail: plants a fault in what the suite's own file guards, on the
# isolated copy only (ZLIVE_PLANT, tests/lib/build_live.sh), and runs the suite's production now part, which must fail.
#   tests/lib/plant.sh <suite> [<fault> ...]     tries the faults in this order until the suite catches one:
#     undone     the file's functions go back to the versions they replaced (zella_function_archive)
#     refusals   the file's functions stop refusing: every "raise exception" in them only writes a debug line nobody sees
#     triggers   the triggers the file makes are dropped
#     open       everyone may call the file's functions, signed in or not
#     missing    the file's functions answer nothing but an error
#   tests/lib/plant.sh <suite> <file.sql>        a fault written by hand; tests/<suite>/plant.sql is used when there is one
# Prints CAUGHT with the first check that failed, or MISSED. Needs a suite on tests/lib/own_state.sh. Never production
# (QA-1): the fault is written to a copy the suite builds and drops.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; SUITE=${1:?usage: plant.sh <suite> [<fault> ...]}; shift
RUN=$REPO/tests/$SUITE/run.sh; [ -f "$RUN" ] || { echo "there is no tests/$SUITE/run.sh"; exit 1; }
FILE=$(cat "$REPO/tests/$SUITE/"*.sh | sed -nE 's/^[^#]*own_state\.sh"? +"?(zella_[a-z0-9_]+).*/\1/p' | head -1)
# a fault kept beside the suite comes first; a suite about no single file of its own has only that
[ $# -gt 0 ] || [ ! -f "$REPO/tests/$SUITE/plant.sql" ] || set -- "$REPO/tests/$SUITE/plant.sql"
[[ "${1:-}" == *.sql ]] || { [ -n "$FILE" ] && [ -f "$REPO/sql/$FILE.sql" ]; } || { echo "$SUITE doesn't name its own file (tests/lib/own_state.sh)"; exit 1; }
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
names() { [ -n "$FILE" ] || return 0; grep -oiE "$1" "$REPO/sql/$FILE.sql" | sed -E 's/.*[ .]//' | tr 'A-Z' 'a-z' | sort -u | sed "s/.*/'&'/" | paste -sd, -; }
FNS=$(names 'create (or replace )?function (public\.)?[a-z0-9_]+'); TRG=$(names 'create (or replace )?(constraint )?trigger [a-z0-9_]+')
# functions a file edits in place rather than writes out (pg_get_functiondef and replace) are known from the archive
MINE="p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and (p.proname in (${FNS:-''}) or p.oid in (select to_regprocedure(signature)::oid from public.zella_function_archive where migration = '$FILE'))"
plant() {   # the fault's SQL; it stops with NOTHING_TO_PLANT when the copy has nothing to change
  case $1 in
    undone)   echo "do \$p\$ declare r record; n int := 0; begin for r in select definition from public.zella_function_archive where migration = '$FILE' loop
                 begin execute r.definition; n := n + 1; exception when others then null; end; end loop; if n = 0 then raise exception 'NOTHING_TO_PLANT'; end if; end \$p\$;";;
    refusals) echo "do \$p\$ declare r record; n int := 0; begin for r in select pg_get_functiondef(p.oid) d from pg_proc p where $MINE and p.prosrc ~* 'raise exception ''' loop
                 begin execute regexp_replace(r.d, 'raise exception ''', 'raise debug ''', 'gi'); n := n + 1; exception when others then null; end; end loop; if n = 0 then raise exception 'NOTHING_TO_PLANT'; end if; end \$p\$;";;
    triggers) echo "do \$p\$ declare r record; n int := 0; begin for r in select tgname, tgrelid::regclass t from pg_trigger where not tgisinternal and tgname in (${TRG:-''}) loop
                 execute format('drop trigger %I on %s', r.tgname, r.t); n := n + 1; end loop; if n = 0 then raise exception 'NOTHING_TO_PLANT'; end if; end \$p\$;";;
    open)     echo "do \$p\$ declare r record; n int := 0; begin for r in select p.oid::regprocedure f from pg_proc p where $MINE and p.prorettype <> 'trigger'::regtype loop
                 execute format('grant execute on function %s to public, anon, authenticated, service_role', r.f); n := n + 1; end loop; if n = 0 then raise exception 'NOTHING_TO_PLANT'; end if; end \$p\$;";;
    missing)  echo "do \$p\$ declare r record; n int := 0; begin for r in select p.oid::regprocedure f, pg_get_functiondef(p.oid) d from pg_proc p where $MINE and p.prolang = (select oid from pg_language where lanname = 'plpgsql') loop
                 begin execute regexp_replace(r.d, 'AS \\\$function\\\$.*', 'AS \$function\$ begin raise exception ''PLANTED''; end \$function\$', 'n'); n := n + 1; exception when others then
                   begin execute split_part(r.d, 'AS \$function\$', 1) || 'AS \$function\$ begin raise exception ''PLANTED''; end \$function\$'; n := n + 1; exception when others then null; end; end; end loop;
               if n = 0 then raise exception 'NOTHING_TO_PLANT'; end if; end \$p\$;";;
    *.sql)    cat "$1";;
    *) echo "unknown fault $1" >&2; return 1;;
  esac; }
[ $# -gt 0 ] || set -- undone refusals triggers open missing
for fault in "$@"; do
  plant "$fault" > "$W/fault.sql" || exit 1
  [ -z "${SHOW:-}" ] || cat "$W/fault.sql"
  ZLIVE_PLANT=$W/fault.sql NOW=1 timeout "${LIMIT:-1200}" bash "$RUN" > "$W/log" 2>&1 < /dev/null; rc=$?
  [ -z "${SHOW:-}" ] || cat "$W/log"
  if grep -q NOTHING_TO_PLANT "$W/log"; then echo "       $SUITE: $fault: nothing of that kind in sql/$FILE.sql"; continue; fi
  line=$(grep -aE '^ *FAIL' "$W/log" | grep -vE 'own_state:|build' | head -1 | cut -c1-200)
  if [ "$rc" != 0 ] && [ -n "$line" ]; then echo "CAUGHT $SUITE (${fault##*/tests/}): $(grep -acE '^ *FAIL' "$W/log") checks fail, first:${line#*FAIL}"; exit 0; fi
  echo "MISSED $SUITE (${fault##*/tests/}): rc $rc $(grep -a -m1 -E 'ERROR|FAIL' "$W/log" | cut -c1-160)"
done
exit 1
