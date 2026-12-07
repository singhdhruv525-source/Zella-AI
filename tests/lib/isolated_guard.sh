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
ZELLA_CLEANUP_PID=${ZELLA_CLEANUP_PID:-}; export -n ZELLA_CLEANUP_PID ZELLA_CLEANUP_EXTRA 2> /dev/null   # this process's only
# The runtime guard (the coordinator's ruling on #288): nothing is made or recorded as a run's own unless the run's exit
# handler is in place to drop it. In the process that installed zella_install_cleanup_trap, its handler must still be
# the EXIT trap and ZELLA_OWN_DBS the list it owns; in another process the run started (a tool such as build_live.sh,
# or restore.sh writing to the list), the list's owner file must name a process that is still running. Refuses (1)
# otherwise, saying so.
# for a tool given a file to record into (restore.sh's ZRESTORE_OID_FILE): when that file is the run's list, the guard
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
  zella_own_guard || return 1
  oid=$(psql -h "$host" -p "$port" -U postgres -d postgres -qtAX -c "select oid from pg_database where datname = '$d'") || return 1
  [ -n "$oid" ] && zella_own_db_record "$d" "$oid"
}
zella_own_db_create() { # host port name [psql -c commands run on postgres after the create]...
  local host=$1 port=$2 d=$3; shift 3
  zella_own_db_absent "$host" "$port" "$d" || return 1
  zella_own_guard || return 1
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
  zella_own_guard || return 1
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
# The one way a script that tracks its own databases handles its exit (the coordinator's rulings on #288). Call it
# once, after sourcing this file and before the first database is made; zella_own_db_create, zella_own_db_copy and
# every record refuse until it is in place (zella_own_guard). It owns this process's list: ZELLA_OWN_DBS, made here
# when there is none or when it belongs to another process, its owner file holding this process's PID; the handler
# cleans only that list. It refuses (FAIL, exit 1) over an EXIT trap set by something else, unless its extra is that
# very trap's command (then chained), and a second install with another extra. At exit the handler runs with set +e +u:
# the extra (a shell command) first, in a subshell with the script's own -e and -u; then, unless KEEP=1 (which names
# the databases it keeps), zella_own_db_cleanup by recorded OID. A failed extra or cleanup prints FAIL and exits 1;
# otherwise the script's own exit status is kept. Scripts never set a trap of their own (tests/lib/helpers_test.sh).

# The exit handler, the cleanup, the guard, the record and the install are defined once and made readonly (the
# specialists on #288): unset -f or a redefinition (eval included) is refused by the shell, so the handler that drops
# the run's databases can't be removed or replaced after it is installed. Sourcing this file again (some suites do)
# keeps them as they are.
if [[ "$(declare -F -p zella_on_exit_cleanup 2> /dev/null)" != "declare -fr "* ]]; then
# Inside these functions no tool can be replaced by a function the script defines (the backend specialist on #288):
# psql is called by the path of the installation's own psql (pg_config --bindir), fixed when the handler is installed
# (ZELLA_PSQL_PATH, made readonly then; a value already in the environment is ignored); the other tools go through
# command or builtin, and nothing is made while a function named builtin or command exists (zella_own_guard).
zella_psql_path() {
  if [[ "$(declare -p ZELLA_PSQL_PATH 2> /dev/null)" == "declare -r"* ]]; then builtin printf '%s' "$ZELLA_PSQL_PATH"; return 0; fi
  local b; b=$(command pg_config --bindir 2> /dev/null)
  if [ -n "$b" ] && [ -x "$b/psql" ]; then builtin printf '%s' "$b/psql"; else builtin type -P psql; fi
}
zella_proc_start() { local s; s=$(command cat "/proc/$1/stat" 2> /dev/null) || return 1; s=${s##*) }; builtin set -- $s; builtin printf '%s' "${20}"; }   # field 22
zella_own_guard() {
  local o
  if declare -F builtin > /dev/null 2>&1 || declare -F command > /dev/null 2>&1; then
    echo "REFUSED: a function named builtin or command would take over this run's exit handler; nothing is made or recorded" >&2; return 1
  fi
  if [ "${ZELLA_CLEANUP_PID:-}" = "$$" ]; then
    [ "$(builtin trap -p EXIT)" = "trap -- 'zella_on_exit_cleanup' EXIT" ] \
      || { builtin echo "REFUSED: this run's exit handler (zella_install_cleanup_trap) is no longer the EXIT trap; nothing is made or recorded" >&2; return 1; }
    [ -n "${ZELLA_OWN_DBS:-}" ] && [ "$(command cut -d' ' -f1 "$ZELLA_OWN_DBS.owner" 2> /dev/null)" = "$$" ] \
      || { builtin echo "REFUSED: ZELLA_OWN_DBS is not the list this run's exit handler cleans; nothing is made or recorded" >&2; return 1; }
    return 0
  fi
  o=$(command cat "${ZELLA_OWN_DBS:-/nonexistent}.owner" 2> /dev/null)
  # the owner is a PID and that process's start time (/proc/<pid>/stat field 22): a reused PID owns nothing
  [[ "$o" =~ ^[0-9]+\ [0-9]+$ ]] && builtin kill -0 "${o%% *}" 2> /dev/null && [ "$(zella_proc_start "${o%% *}")" = "${o#* }" ] && return 0
  builtin echo "REFUSED: no running exit handler owns this run's list (ZELLA_OWN_DBS); call zella_install_cleanup_trap (tests/lib/isolated_guard.sh) before making or recording a database" >&2
  return 1
}
zella_own_guard_for_file() { [ -n "${1:-}" ] && [ "$1" = "${ZELLA_OWN_DBS:-}" ] || return 0; zella_own_guard; }
zella_own_db_record() { # name oid: records them in this run's list (the guard first)
  zella_own_guard || return 1
  [[ "${2:-}" =~ ^[0-9]+$ ]] || { builtin echo "REFUSED: '${2:-}' is not an OID" >&2; return 1; }
  builtin echo "$1 $2" >> "$ZELLA_OWN_DBS"
}
zella_own_db_cleanup() { # host port: drops each recorded database whose name still has a recorded OID; nothing else
  local host=$1 port=$2 d row oid tpl rc=0 keep=0 ps
  [ -n "$ZELLA_OWN_DBS" ] && [ -f "$ZELLA_OWN_DBS" ] || return 0
  ps=$(zella_psql_path)
  while builtin read -r d; do
    # a failed lookup is not "gone" (CodeAnt P2 on #288): the cleanup fails and keeps its list, so nothing is forgotten
    if ! row=$("$ps" -h "$host" -p "$port" -U postgres -d postgres -qtAX -c "select oid || '|' || case when datistemplate then 't' else 'f' end from pg_database where datname = '$d'"); then
      builtin echo "FAIL cleanup: whether '$d' exists could not be read; the list $ZELLA_OWN_DBS is kept" >&2; rc=1; keep=1; continue
    fi
    [ -n "$row" ] || continue
    oid=${row%%|*}; tpl=${row#*|}
    command grep -qx "$d $oid" "$ZELLA_OWN_DBS" || { builtin echo "NOTE cleanup: '$d' is not the database this run made (OID $oid); left as it is" >&2; continue; }
    if [ "$tpl" != f ]; then
      ( ZPG_TEMPLATE=$d zella_drop_own_template "$host" "$port" "$d" ) \
        || { builtin echo "FAIL cleanup: '$d' is a template and was kept, still marked (see above); drop it with zella_drop_own_template once no run uses it" >&2; rc=1; keep=1; }
      continue
    fi
    "$ps" -h "$host" -p "$port" -U postgres -d postgres -qtAX -c "set client_min_messages = warning" \
      -c "drop database \"$d\" with (force)" > /dev/null 2>&1 \
      || { builtin echo "FAIL cleanup: '$d' could not be dropped; drop it by this exact name" >&2; rc=1; keep=1; }
  done < <(command cut -d' ' -f1 "$ZELLA_OWN_DBS" | command sort -u)
  # the list goes only when every entry was handled (dropped, gone, or not this run's); any failure keeps it
  # (CodeAnt P2 on #288), so nothing this run made is forgotten
  [ $keep = 1 ] || command rm -f "$ZELLA_OWN_DBS" "$ZELLA_OWN_DBS.owner"; return $rc
}
zella_install_cleanup_trap() { # [extra cleanup command]
  local extra=${1:-} cur mine
  cur=$(builtin trap -p EXIT)
  if [ "${ZELLA_CLEANUP_PID:-}" = "$$" ]; then
    [ "$cur" = "trap -- 'zella_on_exit_cleanup' EXIT" ] || { builtin echo "FAIL cleanup: this run's exit handler was replaced by: $cur" >&2; builtin exit 1; }
    [ "$extra" = "${ZELLA_CLEANUP_EXTRA:-}" ] \
      || { builtin echo "FAIL cleanup: zella_install_cleanup_trap is already installed with another extra cleanup; pass the same one (\${ZELLA_CLEANUP_EXTRA:-})" >&2; builtin exit 1; }
    return 0
  fi
  if [ -n "$cur" ]; then
    mine=""; if [ -n "$extra" ]; then builtin trap -- "$extra" EXIT; mine=$(builtin trap -p EXIT); fi
    if [ "$mine" != "$cur" ]; then
      builtin eval "$cur"
      builtin echo "FAIL cleanup: an EXIT trap is already set ($cur); pass its command as zella_install_cleanup_trap's extra so both run" >&2; builtin exit 1
    fi
  fi
  if [[ "$(declare -p ZELLA_PSQL_PATH 2> /dev/null)" != "declare -r"* ]]; then
    ZELLA_PSQL_PATH=$(zella_psql_path) && [ -n "$ZELLA_PSQL_PATH" ] || { builtin echo "FAIL cleanup: psql not found" >&2; builtin exit 1; }
    builtin readonly ZELLA_PSQL_PATH
  fi
  if [ -z "${ZELLA_OWN_DBS:-}" ] || [ ! -f "$ZELLA_OWN_DBS" ] || [ -e "$ZELLA_OWN_DBS.owner" ]; then
    ZELLA_OWN_DBS=$(command mktemp) || { builtin echo "FAIL cleanup: could not make this run's list" >&2; builtin exit 1; }
  fi
  builtin echo "$$ $(zella_proc_start $$)" > "$ZELLA_OWN_DBS.owner" || { builtin echo "FAIL cleanup: could not record this run as its list's owner" >&2; builtin exit 1; }
  builtin export ZELLA_OWN_DBS
  ZELLA_CLEANUP_EXTRA=$extra; ZELLA_CLEANUP_PID=$$
  builtin trap zella_on_exit_cleanup EXIT
}
zella_on_exit_cleanup() {
  local rc=$? opts=$- bad=0 j left w
  # a function named builtin or command (defined after the last create, so the guard never saw it) would take over
  # every call below: stop at once, loudly (its databases are left behind; tests/README.md, known limits)
  if declare -F builtin > /dev/null 2>&1 || declare -F command > /dev/null 2>&1; then
    echo "FAIL cleanup: a function named builtin or command was defined; this run's databases were not dropped (list $ZELLA_OWN_DBS)"; exit 1
  fi
  builtin set +e +u
  if [ -n "${ZELLA_CLEANUP_EXTRA:-}" ]; then
    ( case $opts in *e*) builtin set -e ;; esac; case $opts in *u*) builtin set -u ;; esac; builtin eval "$ZELLA_CLEANUP_EXTRA" ) \
      || { builtin echo "FAIL cleanup: the script's own cleanup failed (it ran: $ZELLA_CLEANUP_EXTRA)"; bad=1; }
  fi
  # the run's own background jobs end first, so a database one is recording as the run ends is on the list (the
  # specialists on #288); but never for more than ZELLA_JOB_WAIT seconds (30 by default, at most 30): the jobs still
  # running then are stopped (TERM), named in a FAIL line, and the cleanup still runs
  w=${ZELLA_JOB_WAIT:-30}; [[ "$w" =~ ^[0-9]+$ ]] && [ "$w" -le 30 ] || w=30
  local until=$(( $(command date +%s) + w ))
  while :; do
    left=""; for j in $(builtin jobs -p); do builtin kill -0 "$j" 2> /dev/null && left="$left $j"; done
    [ -n "$left" ] && [ "$(command date +%s)" -lt "$until" ] || break
    command sleep 0.2
  done
  if [ -n "$left" ]; then
    builtin kill -TERM $left 2> /dev/null; for j in $left; do builtin wait "$j" 2> /dev/null; done
    builtin echo "FAIL cleanup: background jobs still running after ${w} s were stopped (PIDs:$left)"; bad=1
  fi
  for j in $(builtin jobs -p); do builtin wait "$j" 2> /dev/null; done
  if [ "${KEEP:-}" = 1 ]; then
    builtin echo "KEEP=1: this run's databases are kept: $( [ -f "${ZELLA_OWN_DBS:-}" ] && command cut -d' ' -f1 "$ZELLA_OWN_DBS" | command sort -u | command tr '\n' ' ')(list $ZELLA_OWN_DBS)"
  elif [ "$(command cut -d' ' -f1 "${ZELLA_OWN_DBS:-/nonexistent}.owner" 2> /dev/null)" != "$$" ]; then
    builtin echo "FAIL cleanup: ZELLA_OWN_DBS ($ZELLA_OWN_DBS) is not the list this process's handler owns; nothing was dropped"; bad=1
  elif ! zella_own_db_cleanup "$ZPG_HOST" "$ZPG_PORT"; then
    builtin echo "FAIL cleanup: a database this run made is still there (see above)"; bad=1
  fi
  [ $bad = 0 ] || builtin exit 1
  builtin exit "$rc"
}
readonly -f zella_psql_path zella_proc_start zella_own_guard zella_own_guard_for_file zella_own_db_record zella_own_db_cleanup zella_install_cleanup_trap zella_on_exit_cleanup
fi
