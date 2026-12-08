#!/usr/bin/env bash
# Sourced by the libraries whose isolated copy is zcar_main (the copy of production's schema that
# tests/cartesia_voices/lib.sh builds) with sql/zella_cartesia_voices.sql applied (tests/admin_languages/lib.sh,
# tests/silence_timeout/lib.sh). Needs P (the psql command array, without -d), REPO, ZPG_HOST, ZPG_PORT, SOURCE (zcar_main)
# and TEMPLATE (the suite's own template name). Never production (QA-1).
#   ensure_template   rebuilds TEMPLATE whenever SOURCE or the Cartesia file changes; exits the script on a problem
ensure_template() {
  zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$TEMPLATE" || exit 1
  local src want
  src=$("${P[@]}" -d postgres -c "select coalesce(shobj_description(oid, 'pg_database'), 'none') from pg_database where datname = '$SOURCE'")
  # no copy of production's schema yet: tests/cartesia_voices/run.sh builds it
  [ -n "$src" ] || { echo "$SOURCE is missing: run tests/cartesia_voices/run.sh once to build it"; exit 1; }
  want=$({ echo "$src"; cat "$REPO/sql/zella_cartesia_voices.sql"; } | md5sum | cut -c1-32)
  if [ "$("${P[@]}" -d postgres -c "select shobj_description(oid, 'pg_database') from pg_database where datname = '$TEMPLATE'")" = "$want" ]; then return 0; fi
  "${P[@]}" -d postgres -c "set client_min_messages = warning" -c "drop database if exists $TEMPLATE" -c "drop database if exists ${TEMPLATE}_build" -c "create database ${TEMPLATE}_build template $SOURCE" > /dev/null || exit 1
  "${P[@]}" -d "${TEMPLATE}_build" -f "$REPO/sql/zella_cartesia_voices.sql" > /dev/null 2>&1 || { echo "template build failed at zella_cartesia_voices"; exit 1; }
  "${P[@]}" -d postgres -c "alter database ${TEMPLATE}_build rename to $TEMPLATE" -c "comment on database $TEMPLATE is '$want'" > /dev/null || exit 1
}
