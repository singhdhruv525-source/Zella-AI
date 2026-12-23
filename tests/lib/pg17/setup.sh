#!/usr/bin/env bash
# The second isolated test server: PostgreSQL 17.6, the version production runs (QA-5; 16 stays at zella-sec). Installs it,
# makes its cluster and starts it. Safe to run again: what is there is kept, and it only starts the server if it is stopped,
# so this is also how to start it after the machine restarts.
#   tests/lib/pg17/setup.sh            then: export ZPG_HOST=/var/lib/postgresql/zella-sec17 ZPG_PORT=55434
#   tests/lib/pg17/setup.sh --stop     stops this server, and no other
# Source: conda-forge, because its build has ICU, pgcrypto and uuid-ossp and needs no root package or apt repository. Every
# file's checksum is fixed (packages.txt, and the installer's below); a file that differs is refused.
# Paths are fixed, never settings: tests/lib/isolated_guard.sh accepts exactly this data directory. Isolated only (QA-1).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
VERSION=17.6 HOME17=/opt/zella-pg17 DIR=/var/lib/postgresql/zella-sec17 PORT=55434 MAX_LOCKS=256
MM=https://conda.anaconda.org/conda-forge/linux-64/micromamba-2.3.3-0.tar.bz2
MM_SHA=e7274528ceb9c20d048a428d6c22d7e02e268f8ffb762c4c365422347c8b8ba2
[ "$(id -u)" = 0 ] || { echo "run it as root: the server runs as the postgres user" >&2; exit 1; }
id postgres > /dev/null 2>&1 || { echo "no postgres user on this machine" >&2; exit 1; }
as_pg() { (cd / && setpriv --reuid=postgres --regid=postgres --init-groups env -u LD_LIBRARY_PATH HOME="$DIR" "$@"); }
running() { as_pg "$HOME17/bin/pg_ctl" -D "$DIR/data" status > /dev/null 2>&1; }

if [ "${1:-}" = --stop ]; then
  [ -x "$HOME17/bin/pg_ctl" ] && running || { echo "it isn't running"; exit 0; }
  as_pg "$HOME17/bin/pg_ctl" -D "$DIR/data" -m fast -w stop; exit
fi
if [ "$("$HOME17/bin/postgres" --version 2> /dev/null || true)" != "postgres (PostgreSQL) $VERSION" ]; then
  [ ! -e "$HOME17" ] || { echo "$HOME17 is there but isn't PostgreSQL $VERSION: look at it, then move it away" >&2; exit 1; }
  T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; mkdir "$T/pkgs" "$T/mm"
  get() { curl -sSfL --retry 3 -m 300 -o "$3" "$2" && echo "$1  $3" | sha256sum -c --quiet - || { echo "download failed or checksum differs: $2" >&2; exit 1; }; }
  get "$MM_SHA" "$MM" "$T/mm.tar.bz2"; tar xjf "$T/mm.tar.bz2" -C "$T/mm" bin/micromamba
  echo "@EXPLICIT" > "$T/list"
  while read -r sha url; do get "$sha" "$url" "$T/pkgs/${url##*/}"; echo "file://$T/pkgs/${url##*/}" >> "$T/list"; done < <(grep -vE '^#|^$' "$HERE/packages.txt")
  MAMBA_ROOT_PREFIX="$T/root" "$T/mm/bin/micromamba" create -y -q --no-rc --offline -p "$HOME17" --file "$T/list" > "$T/log" 2>&1 || { tail -5 "$T/log" >&2; exit 1; }
  chmod -R go+rX "$HOME17"
fi
[ "$("$HOME17/bin/postgres" --version)" = "postgres (PostgreSQL) $VERSION" ] || { echo "not PostgreSQL $VERSION" >&2; exit 1; }
if [ ! -f "$DIR/data/PG_VERSION" ]; then
  mkdir -p "$DIR"; chown postgres:postgres "$DIR"
  as_pg "$HOME17/bin/initdb" -D "$DIR/data" -U postgres --auth=trust --locale=C.UTF-8 --encoding=UTF8 > /dev/null
  # object numbers start at 10 million, so they keep 8 digits: where they gain a digit, some foreign keys fire in the wrong order
  # and deletes fail at random (tests/lib/fk_firing_order.sql says why; it is a fault of the schema, not of the tests)
  as_pg "$HOME17/bin/pg_resetwal" -o 10000000 -D "$DIR/data" > /dev/null
  # local socket only: nothing listens on the network. Speed over safety: test data, rebuilt from the repository
  printf '%s\n' "listen_addresses = ''" "port = $PORT" "unix_socket_directories = '$DIR'" "timezone = 'Etc/UTC'" "log_timezone = 'Etc/UTC'" \
    "fsync = off" "full_page_writes = off" "synchronous_commit = off" "max_wal_size = 2GB" | as_pg tee -a "$DIR/data/postgresql.conf" > /dev/null
fi
# room for several builds at once: each takes hundreds of locks in one transaction, and with the default (64) they ran out of shared memory
# together (23 Dec 2026). It costs 9 MB (143 to 152). An existing cluster gets it here too, and uses it from its next start
grep -q "^max_locks_per_transaction = $MAX_LOCKS\$" "$DIR/data/postgresql.conf" || echo "max_locks_per_transaction = $MAX_LOCKS" | as_pg tee -a "$DIR/data/postgresql.conf" > /dev/null
running || as_pg "$HOME17/bin/pg_ctl" -D "$DIR/data" -l "$DIR/log.txt" -w -t 240 start > /dev/null || { tail -5 "$DIR/log.txt" >&2; exit 1; }
v=$(psql -X -h "$DIR" -p "$PORT" -U postgres -d postgres -qtAXc "select current_setting('server_version') || ' ' || current_setting('data_directory')")
[ "$v" = "$VERSION $DIR/data" ] || { echo "unexpected server: $v" >&2; exit 1; }
n=$(psql -X -h "$DIR" -p "$PORT" -U postgres -d postgres -qtAXc "select count(*) from pg_available_extensions where name in ('pgcrypto', 'uuid-ossp')" -c "select count(*) from pg_collation where collname = 'und-x-icu'" | tr '\n' ' ')
[ "$n" = "2 1 " ] || { echo "pgcrypto, uuid-ossp or ICU is missing ($n)" >&2; exit 1; }
[ "$(psql -X -h "$DIR" -p "$PORT" -U postgres -d postgres -qtAXc "show max_locks_per_transaction")" = "$MAX_LOCKS" ] \
  || echo "NOTE: max_locks_per_transaction = $MAX_LOCKS counts from the next start: when nobody uses this server, run this with --stop and then again"
echo "PostgreSQL $v is running. Use it with: export ZPG_HOST=$DIR ZPG_PORT=$PORT"
