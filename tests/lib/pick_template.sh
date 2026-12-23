#!/usr/bin/env bash
# Sourced by tests that copy a template database. Needs P (the psql command array, without -d), REPO, ZPG_HOST, ZPG_PORT.
#   zella_pick_template    sets TEMPLATE: TEMPLATE (default zprod3, the isolated copy of production) when it exists,
#                          else the schema baseline zbase (restored from sql/baseline when missing); checks it with the
#                          isolated guard and prints "template: <name>". Exits the calling script on a problem.
zella_pick_template() {
  TEMPLATE=${TEMPLATE:-zprod3}
  if [ "$("${P[@]}" -d postgres -c "select count(*) from pg_database where datname = '$TEMPLATE'")" != 1 ]; then
    TEMPLATE=zbase
    [ "$("${P[@]}" -d postgres -c "select count(*) from pg_database where datname = 'zbase'")" = 1 ] \
      || "$REPO/sql/baseline/restore.sh" zbase > /dev/null 2>&1 || { echo "could not restore sql/baseline into zbase"; exit 1; }
  fi
  zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$TEMPLATE" || exit 1
  echo "template: $TEMPLATE"
}
