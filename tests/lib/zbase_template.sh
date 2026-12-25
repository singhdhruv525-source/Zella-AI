#!/usr/bin/env bash
# Sourced. zella_zbase_template prints the name of this server's template of the schema baseline (sql/baseline) and builds
# it first when it is missing. Needs REPO, ZPG_HOST and ZPG_PORT. Never production (QA-1): the guard and restore.sh check.
# The name carries a fingerprint of what the template is built from (every file of sql/baseline and the collation asked
# for), so a changed baseline gets a new template. Until 25 Dec 2026 the suites on the baseline shared one database,
# "zbase", restored once and then kept for good: they went on testing whichever baseline the server saw first, so a change
# to the stand-in for Supabase's own schemas never reached them (docs/memory.d/2026-12-25-vault-signature.md).
# One builder at a time (a lock file). It is built under another name and renamed when complete, so nobody copies a half
# built one. An old template is left alone: another branch's tests may be copying it.
zella_zbase_template() {
  local fp tpl locks
  fp=$( { cat "$REPO"/sql/baseline/*.sql "$REPO/sql/baseline/restore.sh" && echo "collation=${ZPG_COLLATION:-C}"; } | md5sum | cut -c1-12) || return 1
  [[ "$fp" =~ ^[0-9a-f]{12}$ ]] || { echo "zbase: could not fingerprint sql/baseline" >&2; return 1; }
  tpl="zbase_$fp"
  declare -F zella_lock_dir > /dev/null || . "$REPO/tests/lib/isolated_guard.sh"
  locks=$(zella_lock_dir "$ZPG_HOST" "$ZPG_PORT") || return 1
  mkdir -p "$locks" || return 1
  (
    flock 9 || exit 1
    have=$(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qtAX -c "select count(*) from pg_database where datname = '$tpl'") || exit 1
    if [ "$have" != 1 ]; then
      "$REPO/sql/baseline/restore.sh" "${tpl}_new" > /dev/null 2>&1 || { echo "could not restore sql/baseline into ${tpl}_new" >&2; exit 1; }
      psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qtAX -v ON_ERROR_STOP=1 -c "alter database \"${tpl}_new\" rename to \"$tpl\"" > /dev/null || exit 1
    fi
  ) 9> "$locks/zbase.lock" || return 1
  echo "$tpl"
}
