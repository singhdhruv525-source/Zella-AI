#!/usr/bin/env bash
# Builds an ISOLATED database with exactly production's structure: the schema baseline (sql/baseline) and then every
# file of sql/MANIFEST in order. tests/lib/live_check.sh proves it matches production. Never point this at production.
#   tests/lib/build_live.sh <db>                    the current production state (kept as template "zlive", rebuilt
#                                                   when the baseline, the manifest or any file it lists changes)
#   tests/lib/build_live.sh <db> --until <name>     the state just before sql/<name>.sql was applied, for a test that
#                                                   applies and rolls back that one migration. For a built file that
#                                                   is not in sql/MANIFEST yet (not applied), that state is production
#                                                   now: the full manifest, as without --until
#   ZPG_TEMPLATE=<name> (default zlive) keeps the template under another test name, so parallel work on different
#   branches never rebuilds or drops another branch's template.
#   The template is marked as a database template (datistemplate): the server refuses DROP DATABASE on it from any script,
#   so no runner that drops its own target first can drop it (CodeAnt on #288). A stale template is rebuilt under a name
#   of this run's own and swapped in by rename, so the live name is never an unmarked template; only the old one, once
#   it no longer has the live name, is unmarked and dropped; a runner that built a template itself (the release rehearsal) clears it before its drop.
#   To drop your own template (a ZPG_TEMPLATE of your run, never zlive) use zella_drop_own_template host port name from
#   tests/lib/isolated_guard.sh, with ZPG_TEMPLATE set to that name and ZPG_RUN_ID set to the run id it was built under
#   (recorded in the template's own comment when it is built; CodeAnt on #288): it refuses zlive, another run's template, and a template
#   being built or copied (its lock held, or connected), then clears the mark and drops it (conduct 39).
#   A target equal to the template is refused (a suite would then change the template every other test copies from;
#   CodeAnt on #288) unless ZPG_BUILD_TEMPLATE=1 says that building the template itself is the point (live_check.sh,
#   the release rehearsal, billing_migration_order).
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
DB="${1:?usage: build_live.sh <db> [--until <migration>]}"; UNTIL=""
[ "${2:-}" = "--until" ] && UNTIL="${3:?--until needs a migration name}"
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
TPL=${ZPG_TEMPLATE:-zlive}; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$TPL" || exit 1
# the way through is never silent: a shell that left it exported shows it in every build's log (senior review on #288)
if [ "${ZPG_BUILD_TEMPLATE:-}" = 1 ]; then echo "build_live: WARNING ZPG_BUILD_TEMPLATE=1: building the template itself on purpose ($TPL)" >&2
else zella_require_not_template "$DB" || exit 1; fi
# one run at a time per database: a lock file per name (held until this script ends) around every check, drop and
# build, so a template still being rebuilt (stamped only at the end) is waited for, never dropped as a plain target.
# Taken in name order, so two runs never wait on each other.
LOCKS=${ZPG_LOCK_DIR:-/tmp/zella-build-live-locks}; mkdir -p "$LOCKS" || exit 1
for n in $(printf '%s\n' "$DB" "$TPL" | sort -u); do
  exec {fd}> "$LOCKS/$n.lock" && flock "$fd" || { echo "build_live: could not lock $n" >&2; exit 1; }
done
# a target is dropped before it is built: never one that is another test's template (marked with its inputs below)
if [ "$DB" != "$TPL" ] && [[ "$("${P[@]}" -d postgres -c "select shobj_description(oid, 'pg_database') from pg_database where datname = '$DB'")" =~ ^[0-9a-f]{12}( |$) \
     || "$("${P[@]}" -d postgres -c "select datistemplate from pg_database where datname = '$DB'")" = t ]]; then
  echo "build_live: $DB is a template of other tests; choose another target database" >&2; exit 1
fi

mapfile -t FILES < <(sed -e 's/#.*//' -e 's/[[:space:]]//g' "$REPO/sql/MANIFEST" | grep -v '^$')
if [ -n "$UNTIL" ]; then
  # a plain file name of sql/, checked before the manifest lookup, which compares it literally (never as a pattern)
  [[ "$UNTIL" =~ ^[A-Za-z0-9_]+$ ]] && [ -f "$REPO/sql/$UNTIL.sql" ] || { echo "build_live: sql/$UNTIL.sql does not exist" >&2; exit 1; }
  if ! printf '%s\n' "${FILES[@]}" | grep -Fqx -- "$UNTIL"; then
    UNTIL=""   # not applied yet: it comes after every file production has, so the state before it is production now
  fi
fi
for f in "${FILES[@]}"; do [ -f "$REPO/sql/$f.sql" ] || { echo "build_live: sql/$f.sql is listed in sql/MANIFEST but missing" >&2; exit 1; }; done

apply_files() { # db, then files in order until $UNTIL
  local db=$1 f out
  for f in "${FILES[@]}"; do
    [ "$f" = "$UNTIL" ] && return 0
    out=$("${P[@]}" -d "$db" -f "$REPO/sql/$f.sql" 2>&1) || { echo "build_live: $f failed: $(echo "$out" | grep -m1 ERROR)" >&2; return 1; }
  done
}
drop() { # a target checked above (never a template)
  "${P[@]}" -d postgres -c "select pg_terminate_backend(pid) from pg_stat_activity where datname = '$1' and pid <> pg_backend_pid()" > /dev/null
  "${P[@]}" -d postgres -c "drop database if exists \"$1\"" > /dev/null 2>&1; }
dropown() { # one of this run's own working names below (they carry its pid): the template mark is cleared, then dropped
  "${P[@]}" -d postgres -c "select pg_terminate_backend(pid) from pg_stat_activity where datname = '$1' and pid <> pg_backend_pid()" > /dev/null
  [ -n "$("${P[@]}" -d postgres -c "select 1 from pg_database where datname = '$1'")" ] && "${P[@]}" -d postgres -c "alter database \"$1\" is_template false" > /dev/null
  "${P[@]}" -d postgres -c "drop database if exists \"$1\"" > /dev/null 2>&1; }

if [ -n "$UNTIL" ]; then   # a past state is built fresh each time
  drop "$DB"
  "$REPO/sql/baseline/restore.sh" "$DB" > /dev/null 2>&1 || { echo "build_live: restore failed" >&2; exit 1; }
  apply_files "$DB" || exit 1
  exit 0
fi

INPUT_FILES=("$REPO"/sql/baseline/*.sql "$REPO/sql/MANIFEST")
for f in "${FILES[@]}"; do INPUT_FILES+=("$REPO/sql/$f.sql"); done
inputs=$(cat "${INPUT_FILES[@]}" | md5sum | cut -c1-12) || { echo "build_live: cannot hash the inputs" >&2; exit 1; }
have=$("${P[@]}" -d postgres -c "select shobj_description(oid, 'pg_database') from pg_database where datname = '$TPL'"); have=${have%% *}   # the stamp, before any owner
if [ "$have" != "$inputs" ]; then
  # rebuilt under a name of this run's own, then swapped in by rename (CodeAnt P2 on #288): the live name is never an
  # unmarked template, so a runner's direct DROP DATABASE (which never takes this script's lock) can't remove it at any
  # moment. The old template keeps its mark until it no longer has the live name; only then is it unmarked and dropped.
  h=$(printf '%s' "$TPL" | md5sum | cut -c1-8); NEWT="zb${h}_n$$"; OLDT="zb${h}_o$$"
  dropown "$NEWT"; dropown "$OLDT"
  "$REPO/sql/baseline/restore.sh" "$NEWT" > /dev/null 2>&1 || { dropown "$NEWT"; echo "build_live: restore failed" >&2; exit 1; }
  apply_files "$NEWT" || { dropown "$NEWT"; exit 1; }
  "${P[@]}" -d postgres -c "comment on database \"$NEWT\" is '$inputs'" -c "alter database \"$NEWT\" is_template true" > /dev/null \
    || { dropown "$NEWT"; echo "build_live: could not stamp $NEWT" >&2; exit 1; }
  if [ -n "$("${P[@]}" -d postgres -c "select 1 from pg_database where datname = '$TPL'")" ]; then
    "${P[@]}" -d postgres -c "select pg_terminate_backend(pid) from pg_stat_activity where datname = '$TPL' and pid <> pg_backend_pid()" > /dev/null
    "${P[@]}" -d postgres -c "alter database \"$TPL\" rename to \"$OLDT\"" > /dev/null \
      || { dropown "$NEWT"; echo "build_live: could not move the old $TPL aside (still in use); it is kept as it was" >&2; exit 1; }
  fi
  if ! "${P[@]}" -d postgres -c "alter database \"$NEWT\" rename to \"$TPL\"" > /dev/null; then
    [ -n "$("${P[@]}" -d postgres -c "select 1 from pg_database where datname = '$OLDT'")" ] && "${P[@]}" -d postgres -c "alter database \"$OLDT\" rename to \"$TPL\"" > /dev/null
    dropown "$NEWT"; echo "build_live: could not put the new $TPL in place; the old one is back" >&2; exit 1
  fi
  dropown "$OLDT"
  # who built it, in its own comment (CodeAnt P2 on #288): only a run with this ZPG_RUN_ID may drop it with
  # zella_drop_own_template. Built without a run id, it carries only its stamp and is never dropped that way
  if [ -n "${ZPG_RUN_ID:-}" ]; then
    zella_template_owner_record "$ZPG_HOST" "$ZPG_PORT" "$TPL" "$ZPG_RUN_ID" || { echo "build_live: could not record who built $TPL" >&2; exit 1; }
  fi
fi
# marked (again) as a database template: no runner's direct DROP DATABASE can remove it
"${P[@]}" -d postgres -c "alter database \"$TPL\" is_template true" > /dev/null || { echo "build_live: could not mark $TPL as a template" >&2; exit 1; }
[ "$DB" = $TPL ] && exit 0
"${P[@]}" -d postgres -c "select pg_terminate_backend(pid) from pg_stat_activity where datname = '$TPL' and pid <> pg_backend_pid()" > /dev/null
drop "$DB"
"${P[@]}" -d postgres -c "create database \"$DB\" template $TPL" > /dev/null || { echo "build_live: copy failed" >&2; exit 1; }
