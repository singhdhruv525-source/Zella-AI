#!/usr/bin/env bash
# Sourced by test scripts before they build or change a database. Proceeds only when the target is the isolated local
# test server: a Unix socket (no network host), a server whose data directory is exactly
# /var/lib/postgresql/zella-sec/data (the throwaway cluster these tests start; fixed here, no setting can widen it),
# and a test database name (z..., lower case).
# A hosted database (Supabase) fails the check: it has a network host and doesn't let a client read data_directory.
# libpq settings that could send a connection somewhere other than the socket named with -h: cleared for the whole
# script that sources this file, so the guard and every later psql call connect the same way.
unset PGHOSTADDR PGSERVICE PGSERVICEFILE PGHOST PGPORT PGDATABASE
zella_require_isolated() {
  local host=$1 port=$2 db=$3 data; local -r want=/var/lib/postgresql/zella-sec/data
  case "$host" in /*) ;; *) echo "REFUSED: $host is not a local socket directory; these tests run only on the isolated test server" >&2; return 1;; esac
  # a plain path and a plain number only: nothing a later command line could split into extra options (e.g. "/sock -h prod")
  [[ "$host" =~ ^/[A-Za-z0-9/._-]+$ ]] || { echo "REFUSED: '$host' is not a plain socket directory path" >&2; return 1; }
  [[ "$port" =~ ^[0-9]{1,5}$ ]] || { echo "REFUSED: '$port' is not a port number" >&2; return 1; }
  [[ "$db" =~ ^z[a-z0-9_]{1,40}$ ]] || { echo "REFUSED: '$db' is not a test database name (z..., lower case)" >&2; return 1; }
  # inet_server_addr() is null only over a Unix socket: a network connection is refused whatever it reports
  data=$(psql -h "$host" -p "$port" -U postgres -d postgres -qtAX -c "select case when inet_server_addr() is null then current_setting('data_directory') end" 2>/dev/null) \
    || { echo "REFUSED: could not confirm the server at $host:$port is the isolated test server" >&2; return 1; }
  [ -n "$data" ] || { echo "REFUSED: the connection to $host:$port is not over a Unix socket" >&2; return 1; }
  [ "$data" = "$want" ] && return 0
  echo "REFUSED: the server at $host:$port keeps its data in '$data', not in the isolated test cluster ($want)" >&2; return 1
}
# A suite never drops or changes the template tests/lib/build_live.sh copies from (ZPG_TEMPLATE, default zlive): other
# suites copy it at the same time. Call it with every database name the suite drops, creates or migrates, before any of
# them is touched.
zella_require_not_template() {
  local tpl=${ZPG_TEMPLATE:-zlive} d
  for d in "$@"; do
    if [ "$d" = "$tpl" ]; then
      echo "REFUSED: '$d' is the template tests/lib/build_live.sh copies from (ZPG_TEMPLATE=$tpl); this suite never drops or changes it" >&2
      return 1
    fi
  done
  return 0
}

# One way for a runner to drop a database of its own before rebuilding it (CodeAnt on #288): refuses a name that is a
# template, whatever this process's ZPG_TEMPLATE says: this process's template, one build_live.sh stamped (a 12 character
# inputs hash), or any database marked as a template. The server refuses DROP DATABASE on a marked template too.
zella_drop_test_db() { # host port db
  local host=$1 port=$2 db=$3 info
  zella_require_isolated "$host" "$port" "$db" || return 1
  zella_require_not_template "$db" || return 1
  info=$(psql -h "$host" -p "$port" -U postgres -d postgres -qtAX -c "select case when datistemplate then 't' else 'f' end || '|' || coalesce(shobj_description(oid, 'pg_database'), '') from pg_database where datname = '$db'") || return 1
  # 't|' or 'f|' (never the boolean's text form, which is 'true'/'false'; CodeAnt P1 on #288), then the comment
  if [[ "$info" == t\|* || "$info" =~ \|[0-9a-f]{12}$ ]]; then
    echo "REFUSED: '$db' is a template other tests copy from; this runner never drops it (choose another database name)" >&2; return 1
  fi
  psql -h "$host" -p "$port" -U postgres -d postgres -qtAX -c "set client_min_messages = warning" -c "drop database if exists \"$db\"" > /dev/null
}

# Who built a template (CodeAnt P2 on #288): ZPG_TEMPLATE is only a name a caller sets, so it proves nothing. When a run
# builds a template (tests/lib/build_live.sh, or a test making one), it records the template's name, its OID and the
# run's owner id (ZPG_RUN_ID, a run-unique id; "unowned" without one) in a small table in the isolated server's postgres
# database. Only a run with that same ZPG_RUN_ID, for that very database (same OID), may drop it.
zella_template_owner_record() { # host port name owner
  local host=$1 port=$2 db=$3 owner=$4
  zella_require_isolated "$host" "$port" "$db" || return 1
  [[ "$owner" =~ ^[A-Za-z0-9:._-]{1,80}$ ]] || { echo "REFUSED: '$owner' is not an owner id" >&2; return 1; }
  psql -h "$host" -p "$port" -U postgres -d postgres -qtAX -v ON_ERROR_STOP=1 -c "set client_min_messages = warning" -c "begin" \
    -c "select pg_advisory_xact_lock(hashtext('zella_test_template_owners'))" \
    -c "create table if not exists public.zella_test_template_owners (name text primary key, db_oid oid not null, owner text not null, recorded_at timestamptz not null default now())" \
    -c "insert into public.zella_test_template_owners (name, db_oid, owner) select datname, oid, '$owner' from pg_database where datname = '$db'
        on conflict (name) do update set db_oid = excluded.db_oid, owner = excluded.owner, recorded_at = now()" \
    -c "commit" > /dev/null
}

# The one way for a run to drop its OWN template on purpose (conduct 39; senior review on #288): build_live.sh marks every
# template it builds as a database template, which the server refuses to drop. This clears that mark and drops the
# template only when it is this process's own by exact name (ZPG_TEMPLATE), never zlive (the shared one), and never while
# another run is building or copying it (build_live.sh's lock for that name, taken here without waiting) or connected.
zella_drop_own_template() { # host port name
  local host=$1 port=$2 db=$3 locks=${ZPG_LOCK_DIR:-/tmp/zella-build-live-locks} fd
  zella_require_isolated "$host" "$port" "$db" || return 1
  [ "$db" != zlive ] || { echo "REFUSED: zlive is the shared template every run copies from; never dropped by a run" >&2; return 1; }
  [ "$db" = "${ZPG_TEMPLATE:-}" ] || { echo "REFUSED: '$db' is not this run's own template (ZPG_TEMPLATE=${ZPG_TEMPLATE:-unset}); a run drops only its own" >&2; return 1; }
  # ownership as recorded when it was built: this run's ZPG_RUN_ID and this very database (CodeAnt P2 on #288)
  local rec cur
  rec=$(psql -h "$host" -p "$port" -U postgres -d postgres -qtAX -c "select case when to_regclass('public.zella_test_template_owners') is null then ''
          else coalesce((select owner || '|' || db_oid from public.zella_test_template_owners where name = '$db'), '') end") || rec=""
  cur=$(psql -h "$host" -p "$port" -U postgres -d postgres -qtAX -c "select oid from pg_database where datname = '$db'") || cur=""
  if [ -z "${ZPG_RUN_ID:-}" ] || [ -z "$cur" ] || [ "$rec" != "${ZPG_RUN_ID}|$cur" ]; then
    echo "REFUSED: '$db' is not recorded as this run's template (built by this run, ZPG_RUN_ID=${ZPG_RUN_ID:-unset}, the same database); a run drops only its own" >&2; return 1
  fi
  mkdir -p "$locks" || return 1
  exec {fd}> "$locks/$db.lock" || return 1
  if ! flock -n "$fd"; then exec {fd}>&-; echo "REFUSED: '$db' is being built or copied by another run (its lock is held)" >&2; return 1; fi
  if [ "$(psql -h "$host" -p "$port" -U postgres -d postgres -qtAX -c "select count(*) from pg_stat_activity where datname = '$db'")" != 0 ]; then
    exec {fd}>&-; echo "REFUSED: '$db' has open connections (another run may be copying it)" >&2; return 1
  fi
  psql -h "$host" -p "$port" -U postgres -d postgres -qtAX -v ON_ERROR_STOP=1 -c "set client_min_messages = warning" \
    -c "alter database \"$db\" is_template false" -c "drop database \"$db\"" > /dev/null; local rc=$?
  [ $rc = 0 ] && psql -h "$host" -p "$port" -U postgres -d postgres -qtAX -c "delete from public.zella_test_template_owners where name = '$db' and db_oid = $cur" > /dev/null
  exec {fd}>&-; return $rc
}

# A run's OWN databases (conduct 19, QA-1; CodeAnt P2 on #288): a run never cleans up by name alone, because another run
# may use the same name at the same time. It gives its databases run-unique names (zella_run_id), refuses to start if
# one already exists, records the OID of every database it makes (zella_own_db_create, or zella_own_db_track for one a
# tool made for it), and at the end drops only a database that still has a recorded OID under that name
# (zella_own_db_cleanup). A database of the same name that is not the one it made survives.
zella_run_id() { printf '%s' "$$:$RANDOM:$(date +%s%N)" | md5sum | cut -c1-8; }
ZELLA_OWN_DBS=${ZELLA_OWN_DBS:-}
zella_own_db_absent() { # host port name...: refuses if any of the names already exists (never dropped to make room)
  local host=$1 port=$2 d; shift 2
  for d in "$@"; do
    zella_require_isolated "$host" "$port" "$d" || return 1
    if [ -n "$(psql -h "$host" -p "$port" -U postgres -d postgres -qtAX -c "select 1 from pg_database where datname = '$d'")" ]; then
      echo "REFUSED: database '$d' already exists; it may be another run's, so this run neither uses nor drops it" >&2; return 1
    fi
  done
}
zella_own_db_track() { # host port name: records the OID the database has now as this run's own
  local host=$1 port=$2 d=$3 oid
  [ -n "$ZELLA_OWN_DBS" ] || ZELLA_OWN_DBS=$(mktemp)
  oid=$(psql -h "$host" -p "$port" -U postgres -d postgres -qtAX -c "select oid from pg_database where datname = '$d'") || return 1
  [ -n "$oid" ] && echo "$d $oid" >> "$ZELLA_OWN_DBS"
}
zella_own_db_create() { # host port name [psql -c commands run on postgres after the create]...
  local host=$1 port=$2 d=$3; shift 3
  zella_own_db_absent "$host" "$port" "$d" || return 1
  psql -h "$host" -p "$port" -U postgres -d postgres -qtAX -v ON_ERROR_STOP=1 -c "create database \"$d\"" > /dev/null || return 1
  zella_own_db_track "$host" "$port" "$d" || return 1
  local c; for c in "$@"; do psql -h "$host" -p "$port" -U postgres -d postgres -qtAX -v ON_ERROR_STOP=1 -c "$c" > /dev/null || return 1; done
}
zella_own_db_cleanup() { # host port: drops each recorded database whose name still has a recorded OID; nothing else
  local host=$1 port=$2 d oid rc=0
  [ -n "$ZELLA_OWN_DBS" ] && [ -f "$ZELLA_OWN_DBS" ] || return 0
  while read -r d; do
    oid=$(psql -h "$host" -p "$port" -U postgres -d postgres -qtAX -c "select oid from pg_database where datname = '$d'")
    [ -n "$oid" ] || continue
    grep -qx "$d $oid" "$ZELLA_OWN_DBS" || { echo "NOTE cleanup: '$d' is not the database this run made (OID $oid); left as it is" >&2; continue; }
    psql -h "$host" -p "$port" -U postgres -d postgres -qtAX -c "set client_min_messages = warning" \
      -c "alter database \"$d\" is_template false" -c "drop database \"$d\" with (force)" > /dev/null 2>&1 \
      || { echo "FAIL cleanup: '$d' could not be dropped; drop it by this exact name" >&2; rc=1; }
    psql -h "$host" -p "$port" -U postgres -d postgres -qtAX -c "delete from public.zella_test_template_owners where to_regclass('public.zella_test_template_owners') is not null and name = '$d' and db_oid = $oid" > /dev/null 2>&1
  done < <(cut -d' ' -f1 "$ZELLA_OWN_DBS" | sort -u)
  rm -f "$ZELLA_OWN_DBS"; return $rc
}
