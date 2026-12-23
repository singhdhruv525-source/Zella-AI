#!/usr/bin/env bash
# Sourced by test scripts before they build or change a database. Proceeds only when the target is the isolated local
# test server: a Unix socket (no network host), a server whose data directory is exactly one of the two throwaway clusters'
# (/var/lib/postgresql/zella-sec/data, PostgreSQL 16; /var/lib/postgresql/zella-sec17/data, PostgreSQL 17, the version
# production runs, tests/lib/pg17/setup.sh; both fixed here, no setting can widen them), and a test database name
# (z..., lower case).
# A hosted database (Supabase) fails the check: it has a network host and doesn't let a client read data_directory.
# libpq settings that could send a connection somewhere other than the socket named with -h: cleared for the whole
# script that sources this file, so the guard and every later psql call connect the same way.
unset PGHOSTADDR PGSERVICE PGSERVICEFILE PGHOST PGPORT PGDATABASE
zella_require_isolated() {
  # a shared template (build_live.sh's default names) is refused here for every script: most drop their database at the end.
  # A 4th argument, "template", is for the few that build or copy one and never drop it
  if [ "${4:-}" != template ] && { [ "$3" = zlive ] || [[ "$3" == zlive_icu_* ]]; }; then echo "REFUSED: $3 is the template other tests copy; choose another database name" >&2; return 1; fi
  local host=$1 port=$2 db=$3 data; local -r want=/var/lib/postgresql/zella-sec/data want17=/var/lib/postgresql/zella-sec17/data
  case "$host" in /*) ;; *) echo "REFUSED: $host is not a local socket directory; these tests run only on the isolated test server" >&2; return 1;; esac
  # a plain path and a plain number only: nothing a later command line could split into extra options (e.g. "/sock -h prod")
  [[ "$host" =~ ^/[A-Za-z0-9/._-]+$ ]] || { echo "REFUSED: '$host' is not a plain socket directory path" >&2; return 1; }
  [[ "$port" =~ ^[0-9]{1,5}$ ]] || { echo "REFUSED: '$port' is not a port number" >&2; return 1; }
  [[ "$db" =~ ^z[a-z0-9_]{1,40}$ ]] || { echo "REFUSED: '$db' is not a test database name (z..., lower case)" >&2; return 1; }
  # inet_server_addr() is null only over a Unix socket: a network connection is refused whatever it reports
  data=$(psql -h "$host" -p "$port" -U postgres -d postgres -qtAX -c "select case when inet_server_addr() is null then current_setting('data_directory') end" 2>/dev/null) \
    || { echo "REFUSED: could not confirm the server at $host:$port is the isolated test server" >&2; return 1; }
  [ -n "$data" ] || { echo "REFUSED: the connection to $host:$port is not over a Unix socket" >&2; return 1; }
  if [ "$data" = "$want" ] || [ "$data" = "$want17" ]; then
    # any database carrying a template's fingerprint, whatever its name (zbill_live, zloc_live ...), unless asked for as one
    [ "${4:-}" = template ] || zella_refuse_template "$host" "$port" "$db" || return 1
    return 0
  fi
  echo "REFUSED: the server at $host:$port keeps its data in '$data', not in an isolated test cluster ($want or $want17)" >&2; return 1
}
# zella_refuse_template <host> <port> <db>: for a script that drops its database at the end. False when <db> is a template
# other tests copy: the one build_live.sh uses (ZPG_TEMPLATE, or its default name when that isn't set), any of its default
# names, or a database carrying a template's fingerprint. Comparing with an unset ZPG_TEMPLATE alone let DB=zlive through,
# and the script's exit then dropped the shared template (CodeAnt on #962)
zella_refuse_template() {
  local mark
  if [ "$3" = "${ZPG_TEMPLATE:-zlive}" ] || [ "$3" = zlive ] || [[ "$3" == zlive_icu_* ]]; then echo "FAIL DB must not be the build template ($3)"; return 1; fi
  mark=$(psql -X -h "$1" -p "$2" -U postgres -d postgres -qtAX -c "select shobj_description(oid, 'pg_database') from pg_database where datname = '$3'") || { echo "FAIL could not check whether $3 is a template"; return 1; }
  [[ "$mark" =~ ^[0-9a-f]{12}$ ]] && { echo "FAIL $3 is a template of other tests; choose another name"; return 1; }
  return 0
}
# zella_lock_dir <host> <port>: the folder of lock files for that server's databases. Names and roles belong to one server, so
# each has its own (16 keeps the folder it always had). ZPG_LOCK_DIR replaces it, for a test of the locks
zella_lock_dir() {
  # the server is proved to be the isolated one before anything is asked of it or a folder is made for it (CodeAnt on #985)
  zella_require_isolated "$1" "$2" "zlockdir_$$" >&2 || return 1
  local v; [ -z "${ZPG_LOCK_DIR:-}" ] || { echo "$ZPG_LOCK_DIR"; return 0; }
  v=$(psql -X -h "$1" -p "$2" -U postgres -d postgres -qtAX -c "select current_setting('server_version_num')::int / 10000") && [ -n "$v" ] || { echo "REFUSED: could not read the server's version" >&2; return 1; }
  if [ "$v" = 16 ]; then echo /tmp/zella-build-live-locks; else echo "/tmp/zella-build-live-locks-$v"; fi
}
