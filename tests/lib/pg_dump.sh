#!/usr/bin/env bash
# Sourced by the few checks that use pg_dump. A pg_dump older than the server refuses it and prints nothing, and two empty
# dumps are "equal": so the one that fits the server is used, and no output is a failure.
#   zella_pg_dump <pg_dump arguments>     with ZPG_HOST and ZPG_PORT set
zella_pg_dump() {
  local v b=pg_dump out
  v=$(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qtAXc "select current_setting('server_version_num')::int / 10000") || return 1
  [ "$v" -le 16 ] || b=/opt/zella-pg$v/bin/pg_dump   # tests/lib/pg17/setup.sh
  out=$("$b" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres "$@") && [ -n "$out" ] || { echo "FAIL pg_dump gave nothing for PostgreSQL $v" >&2; return 1; }
  printf '%s\n' "$out"; }
