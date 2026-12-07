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
  if [[ "$info" == t\|* || "$info" =~ \|[0-9a-f]{12}( |$) ]]; then
    echo "REFUSED: '$db' is a template other tests copy from; this runner never drops it (choose another database name)" >&2; return 1
  fi
  psql -h "$host" -p "$port" -U postgres -d postgres -qtAX -c "set client_min_messages = warning" -c "drop database if exists \"$db\"" > /dev/null
}

# Who built a template (CodeAnt P2 on #288): ZPG_TEMPLATE is only a name a caller sets, so it proves nothing. When a run
# builds a template with a run id (ZPG_RUN_ID), the template's own database comment records it next to the build stamp:
# "<12 character stamp> owner=<run id> oid=<its OID>". Nothing is kept outside the template (senior review on #288). A
# template built without a run id carries only its stamp and can't be dropped with zella_drop_own_template; "unowned"
# is never a run id.
zella_run_id_ok() { [[ "${1:-}" =~ ^[A-Za-z0-9:._-]{1,80}$ ]] && [ "$1" != unowned ]; }
zella_template_owner_record() { # host port name owner
  local host=$1 port=$2 db=$3 owner=$4 row oid stamp
  zella_require_isolated "$host" "$port" "$db" || return 1
  zella_run_id_ok "$owner" || { echo "REFUSED: '$owner' is not a run id (letters, digits, : . _ -; never 'unowned')" >&2; return 1; }
  row=$(psql -h "$host" -p "$port" -U postgres -d postgres -qtAX -c "select oid || '|' || coalesce(shobj_description(oid, 'pg_database'), '') from pg_database where datname = '$db'") || return 1
  oid=${row%%|*}; stamp=${row#*|}; stamp=${stamp%% *}
  [[ "$oid" =~ ^[0-9]+$ && "$stamp" =~ ^[0-9a-f]{12}$ ]] || { echo "REFUSED: '$db' is not a stamped template" >&2; return 1; }
  psql -h "$host" -p "$port" -U postgres -d postgres -qtAX -v ON_ERROR_STOP=1 -c "comment on database \"$db\" is '$stamp owner=$owner oid=$oid'" > /dev/null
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
  # ownership as recorded when it was built, in its own comment: this run's id and this very database (CodeAnt P2 on
  # #288); a template with no owner recorded, or a run id of "unowned", is refused
  local row cur com
  zella_run_id_ok "${ZPG_RUN_ID:-}" || { echo "REFUSED: '$db' is not recorded as this run's template (ZPG_RUN_ID=${ZPG_RUN_ID:-unset} is not a run id)" >&2; return 1; }
  row=$(psql -h "$host" -p "$port" -U postgres -d postgres -qtAX -c "select oid || '|' || coalesce(shobj_description(oid, 'pg_database'), '') from pg_database where datname = '$db'") || row=""
  cur=${row%%|*}; com=${row#*|}
  # compared as text, never as a pattern: a run id's "." matches only "." (senior review on #288)
  if ! [[ "$cur" =~ ^[0-9]+$ ]] || ! [[ "${com%% *}" =~ ^[0-9a-f]{12}$ ]] || [ "${com#* }" != "owner=${ZPG_RUN_ID} oid=${cur}" ]; then
    echo "REFUSED: '$db' is not recorded as this run's template (built by this run, ZPG_RUN_ID=${ZPG_RUN_ID:-unset}, the same database); a run drops only its own" >&2; return 1
  fi
  mkdir -p "$locks" || return 1
  exec {fd}> "$locks/$db.lock" || return 1
  if ! flock -n "$fd"; then exec {fd}>&-; echo "REFUSED: '$db' is being built or copied by another run (its lock is held)" >&2; return 1; fi
  # the same database, owner and stamp, read again now that the lock is held (CodeAnt P2 on #288): a template replaced
  # or re-stamped between the first check and the lock is refused, never unmarked or dropped
  local row2
  row2=$(psql -h "$host" -p "$port" -U postgres -d postgres -qtAX -c "select oid || '|' || coalesce(shobj_description(oid, 'pg_database'), '') from pg_database where datname = '$db'") || row2=""
  if [ "$row2" != "$row" ]; then exec {fd}>&-; echo "REFUSED: '$db' changed while its lock was taken (OID or owner now '${row2:-unreadable}'); left as it is" >&2; return 1; fi
  # only client sessions count (a background worker, such as autovacuum, never blocks the drop), and one that is closing
  # is waited for briefly: up to 5 checks, 200 ms apart (the coordinator on #288)
  local tries=0 conns
  while :; do
    conns=$(psql -h "$host" -p "$port" -U postgres -d postgres -qtAX -c "select count(*) from pg_stat_activity where datname = '$db' and backend_type = 'client backend'") || conns=unknown
    [ "$conns" = 0 ] && break
    tries=$((tries + 1))
    if [ $tries -ge 5 ]; then exec {fd}>&-; echo "REFUSED: '$db' has open connections (another run may be copying it)" >&2; return 1; fi
    sleep 0.2
  done
  psql -h "$host" -p "$port" -U postgres -d postgres -qtAX -v ON_ERROR_STOP=1 -c "set client_min_messages = warning" \
    -c "alter database \"$db\" is_template false" -c "drop database \"$db\"" > /dev/null; local rc=$?
  # a drop that failed after the mark was cleared (a connection that arrived in between) never leaves the template
  # unmarked (CodeAnt P2 on #288): it is marked again, still under the build lock
  if [ $rc -ne 0 ] && [ -n "$(psql -h "$host" -p "$port" -U postgres -d postgres -qtAX -c "select 1 from pg_database where datname = '$db'")" ]; then
    psql -h "$host" -p "$port" -U postgres -d postgres -qtAX -c "alter database \"$db\" is_template true" > /dev/null \
      || echo "FAIL '$db' could not be marked as a template again; mark it with: alter database \"$db\" is_template true" >&2
  fi
  exec {fd}>&-; return $rc
}

# A run's OWN databases (conduct 19, QA-1; CodeAnt P2 on #288): a run never cleans up by name alone, because another run
# may use the same name at the same time. It gives its databases run-unique names (zella_run_id), refuses to start if
# one already exists, records the OID of every database it makes (zella_own_db_create, or zella_own_db_track for one a
# tool made for it), and at the end drops only a database that still has a recorded OID under that name
# (zella_own_db_cleanup). A database of the same name that is not the one it made survives.
# the installation's own psql (pg_config --bindir), never a stand-in first on the caller's PATH: what a script uses to
# record and check the databases it makes, so a caller's shim can't make it lose track of them (the backend specialist
# on #288). Falls back to the psql on PATH only where pg_config is missing
zella_trusted_psql() { local b; b=$(pg_config --bindir 2> /dev/null); if [ -n "$b" ] && [ -x "$b/psql" ]; then printf '%s' "$b/psql"; else command -v psql; fi; }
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
# A database marked as a template is never unmarked or force-dropped here (CodeAnt P2 on #288, the coordinator's
# ruling): it goes to zella_drop_own_template (this run's recorded ownership, the build lock, no open connections), and
# one it refuses (another run copying it, say) is kept, still marked, and reported. Only plain databases are dropped here.
zella_own_db_copy() { # host port name template: a new database of this run's own, copied from the template; refused if
  # the name already exists (never dropped to make room), its OID recorded (CodeAnt P2 on #288; conduct 19, QA-1)
  local host=$1 port=$2 d=$3 t=$4
  zella_own_db_absent "$host" "$port" "$d" || return 1
  psql -h "$host" -p "$port" -U postgres -d postgres -qtAX -v ON_ERROR_STOP=1 -c "create database \"$d\" template \"$t\"" > /dev/null || return 1
  zella_own_db_track "$host" "$port" "$d"
}
zella_own_db_drop() { # host port name: drops it only while it is the very database this run recorded (its OID)
  local host=$1 port=$2 d=$3 oid
  zella_require_isolated "$host" "$port" "$d" || return 1
  oid=$(psql -h "$host" -p "$port" -U postgres -d postgres -qtAX -c "select oid from pg_database where datname = '$d'") || return 1
  [ -n "$oid" ] || return 0
  [ -n "$ZELLA_OWN_DBS" ] && [ -f "$ZELLA_OWN_DBS" ] && grep -qx "$d $oid" "$ZELLA_OWN_DBS" \
    || { echo "REFUSED: '$d' is not a database this run made (OID $oid); left as it is" >&2; return 1; }
  psql -h "$host" -p "$port" -U postgres -d postgres -qtAX -c "set client_min_messages = warning" -c "drop database \"$d\" with (force)" > /dev/null
}
zella_own_db_cleanup() { # host port: drops each recorded database whose name still has a recorded OID; nothing else
  local host=$1 port=$2 d row oid tpl rc=0 keep=0
  [ -n "$ZELLA_OWN_DBS" ] && [ -f "$ZELLA_OWN_DBS" ] || return 0
  while read -r d; do
    # a failed lookup is not "gone" (CodeAnt P2 on #288): the cleanup fails and keeps its list, so nothing is forgotten
    if ! row=$(psql -h "$host" -p "$port" -U postgres -d postgres -qtAX -c "select oid || '|' || case when datistemplate then 't' else 'f' end from pg_database where datname = '$d'"); then
      echo "FAIL cleanup: whether '$d' exists could not be read; the list $ZELLA_OWN_DBS is kept" >&2; rc=1; keep=1; continue
    fi
    [ -n "$row" ] || continue
    oid=${row%%|*}; tpl=${row#*|}
    grep -qx "$d $oid" "$ZELLA_OWN_DBS" || { echo "NOTE cleanup: '$d' is not the database this run made (OID $oid); left as it is" >&2; continue; }
    if [ "$tpl" != f ]; then
      ( ZPG_TEMPLATE=$d zella_drop_own_template "$host" "$port" "$d" ) \
        || { echo "FAIL cleanup: '$d' is a template and was kept, still marked (see above); drop it with zella_drop_own_template once no run uses it" >&2; rc=1; keep=1; }
      continue
    fi
    psql -h "$host" -p "$port" -U postgres -d postgres -qtAX -c "set client_min_messages = warning" \
      -c "drop database \"$d\" with (force)" > /dev/null 2>&1 \
      || { echo "FAIL cleanup: '$d' could not be dropped; drop it by this exact name" >&2; rc=1; keep=1; }
  done < <(cut -d' ' -f1 "$ZELLA_OWN_DBS" | sort -u)
  # the list goes only when every entry was handled (dropped, gone, or not this run's); any failure keeps it
  # (CodeAnt P2 on #288), so nothing this run made is forgotten
  [ $keep = 1 ] || rm -f "$ZELLA_OWN_DBS"; return $rc
}
# The one way a script that tracks its own databases handles its exit (the coordinator's ruling on #288): call this
# once, after sourcing this file and before the first database is made. At exit it runs the script's extra cleanup
# first (a shell command, optional, e.g. ending its own sessions), then drops the run's recorded databases by OID
# (zella_own_db_cleanup; KEEP=1 keeps them). A failed cleanup prints FAIL and exits 1; otherwise the script's own exit
# status is kept. Scripts never set an EXIT trap of their own (tests/lib/helpers_test.sh refuses the word in them).
zella_install_cleanup_trap() { # [extra cleanup command]
  ZELLA_CLEANUP_EXTRA=${1:-}
  trap zella_on_exit_cleanup EXIT
}
zella_on_exit_cleanup() {
  local rc=$?
  [ -z "${ZELLA_CLEANUP_EXTRA:-}" ] || eval "$ZELLA_CLEANUP_EXTRA"
  if [ -z "${KEEP:-}" ] && ! zella_own_db_cleanup "$ZPG_HOST" "$ZPG_PORT"; then
    echo "FAIL cleanup: a database this run made is still there (see above)"; exit 1
  fi
  exit "$rc"
}
