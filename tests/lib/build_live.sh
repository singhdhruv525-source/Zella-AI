#!/usr/bin/env bash
# Builds an ISOLATED database with exactly production's structure: the schema baseline (sql/baseline) and then every
# file of sql/MANIFEST in order. tests/lib/live_check.sh proves it matches production. Never point this at production.
#   tests/lib/build_live.sh <db>                    the current production state (kept as template "zlive", rebuilt
#                                                   when the baseline, the manifest or any file it lists changes)
#   tests/lib/build_live.sh <db> --until <name>     the state just before sql/<name>.sql was applied, for a test that
#                                                   applies and rolls back that one migration
#   ZPG_TEMPLATE=<name> (default zlive) keeps the template under another test name, so parallel work on different
#   branches never rebuilds or drops another branch's template.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
DB="${1:?usage: build_live.sh <db> [--until <migration>]}"; UNTIL=""
[ "${2:-}" = "--until" ] && UNTIL="${3:?--until needs a migration name}"
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
TPL=${ZPG_TEMPLATE:-zlive}; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$TPL" || exit 1
# one run at a time per database: a lock file per name (held until this script ends) around every check, drop and
# build, so a template still being rebuilt (stamped only at the end) is waited for, never dropped as a plain target.
# Taken in name order, so two runs never wait on each other.
LOCKS=${ZPG_LOCK_DIR:-/tmp/zella-build-live-locks}; mkdir -p "$LOCKS" || exit 1
for n in $(printf '%s\n' "$DB" "$TPL" | sort -u); do
  exec {fd}> "$LOCKS/$n.lock" && flock "$fd" || { echo "build_live: could not lock $n" >&2; exit 1; }
done
# a target is dropped before it is built: never one that is another test's template (marked with its inputs below)
if [ "$DB" != "$TPL" ] && [[ "$("${P[@]}" -d postgres -c "select shobj_description(oid, 'pg_database') from pg_database where datname = '$DB'")" =~ ^[0-9a-f]{12}$ ]]; then
  echo "build_live: $DB is a template of other tests; choose another target database" >&2; exit 1
fi

mapfile -t FILES < <(sed -e 's/#.*//' -e 's/[[:space:]]//g' "$REPO/sql/MANIFEST" | grep -v '^$')
if [ -n "$UNTIL" ]; then
  printf '%s\n' "${FILES[@]}" | grep -qx "$UNTIL" || { echo "build_live: $UNTIL is not in sql/MANIFEST" >&2; exit 1; }
fi
for f in "${FILES[@]}"; do [ -f "$REPO/sql/$f.sql" ] || { echo "build_live: sql/$f.sql is listed in sql/MANIFEST but missing" >&2; exit 1; }; done

apply_files() { # db, then files in order until $UNTIL
  local db=$1 f out
  for f in "${FILES[@]}"; do
    [ "$f" = "$UNTIL" ] && return 0
    out=$("${P[@]}" -d "$db" -f "$REPO/sql/$f.sql" 2>&1) || { echo "build_live: $f failed: $(echo "$out" | grep -m1 ERROR)" >&2; return 1; }
  done
}
drop() { "${P[@]}" -d postgres -c "select pg_terminate_backend(pid) from pg_stat_activity where datname = '$1' and pid <> pg_backend_pid()" > /dev/null; "${P[@]}" -d postgres -c "drop database if exists \"$1\"" > /dev/null 2>&1; }

if [ -n "$UNTIL" ]; then   # a past state is built fresh each time
  drop "$DB"
  "$REPO/sql/baseline/restore.sh" "$DB" > /dev/null 2>&1 || { echo "build_live: restore failed" >&2; exit 1; }
  apply_files "$DB" || exit 1
  exit 0
fi

inputs=$(cat "$REPO"/sql/baseline/*.sql "$REPO/sql/MANIFEST" $(for f in "${FILES[@]}"; do echo "$REPO/sql/$f.sql"; done) | md5sum | cut -c1-12)
have=$("${P[@]}" -d postgres -c "select shobj_description(oid, 'pg_database') from pg_database where datname = '$TPL'")
if [ "$have" != "$inputs" ]; then
  drop $TPL
  "$REPO/sql/baseline/restore.sh" $TPL > /dev/null 2>&1 || { echo "build_live: restore failed" >&2; exit 1; }
  apply_files $TPL || { drop $TPL; exit 1; }
  "${P[@]}" -d postgres -c "comment on database \"$TPL\" is '$inputs'" > /dev/null
fi
[ "$DB" = $TPL ] && exit 0
"${P[@]}" -d postgres -c "select pg_terminate_backend(pid) from pg_stat_activity where datname = '$TPL' and pid <> pg_backend_pid()" > /dev/null
drop "$DB"
"${P[@]}" -d postgres -c "create database \"$DB\" template $TPL" > /dev/null || { echo "build_live: copy failed" >&2; exit 1; }
