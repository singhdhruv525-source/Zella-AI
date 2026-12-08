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
# every psql call of this script, its own records and checks included, goes to the installation's own psql, never a
# stand-in on the caller's PATH (the backend specialist on #288): it never loses track of a database it made. That
# covers the shared helpers it calls (zella_own_db_absent, zella_own_db_track, zella_template_owner_record,
# zella_drop_own_template), which run "psql": in this script that name is the installation's own
ZTPSQL=$(zella_trusted_psql); [ -x "$ZTPSQL" ] || { echo "build_live: no psql found" >&2; exit 1; }
psql() { "$ZTPSQL" "$@"; }
P=("$ZTPSQL" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
TPL=${ZPG_TEMPLATE:-zlive}; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$TPL" || exit 1
# a caller that keeps a list (ZELLA_OWN_DBS) must have its exit handler running, so whatever is built here is dropped
# when the caller ends (the coordinator's ruling on #288): refused before anything is made otherwise. A caller with no
# list is refused later if its database already exists (see drop below), never dropped by name
if [ -n "${ZELLA_OWN_DBS:-}" ]; then zella_own_guard || { echo "build_live: refused before building anything (see above)" >&2; exit 1; }; fi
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
# a name a running test has claimed (a session advisory lock on 'zella_test_db:<name>', tests/lib/name_claim.sh) is
# never dropped or built here, unless this build is that test's own: it passes the names it holds in ZELLA_NAME_CLAIMED
# (space separated), its claim session's server process in ZELLA_NAME_CLAIM_PID and that session's run-unique
# application_name in ZELLA_NAME_CLAIM_APP, and that live session, matched by both, must really hold each such name
# (the variables alone prove nothing: a claim session that has died has let the name go, another run may own it now,
# and its process ID may be reused; CodeAnt and the backend review on #740). A claimed name, the template included, is
# refused at once here; before #740 a build naming another build's template waited on its lock file instead. Checked after the file locks above; a name nobody claimed is built as
# before. A check that can't run refuses.
. "$REPO/tests/lib/name_claim.sh"
for n in $(printf '%s\n' "$DB" "$TPL" | sort -u); do
  case " ${ZELLA_NAME_CLAIMED:-} " in *" $n "*)
    [[ "${ZELLA_NAME_CLAIM_PID:-}" =~ ^[0-9]+$ && "${ZELLA_NAME_CLAIM_APP:-}" =~ ^zclaim_[0-9_]+$ ]] || { echo "build_live: $n is listed in ZELLA_NAME_CLAIMED without a claim session (ZELLA_NAME_CLAIM_PID and ZELLA_NAME_CLAIM_APP); use tests/lib/name_claim.sh" >&2; exit 1; }
    held=$("${P[@]}" -d postgres -c "select count(*) from ($(zclaim_held_sql "$ZELLA_NAME_CLAIM_PID" "$ZELLA_NAME_CLAIM_APP" "'$n'")) h") \
      || { echo "build_live: could not check this run's claim on $n" >&2; exit 1; }
    [ "$held" = 1 ] || { echo "build_live: this run's claim on $n is not held by a live session (process $ZELLA_NAME_CLAIM_PID); nothing is built" >&2; exit 1; }
    continue;; esac
  free=$("${P[@]}" -d postgres -c "select case when pg_try_advisory_lock(k) then pg_advisory_unlock(k) else false end from (select hashtextextended('zella_test_db:' || '$n', 0) as k) x") \
    || { echo "build_live: could not check whether a running test claimed $n" >&2; exit 1; }
  [ "$free" = t ] || { echo "build_live: $n is claimed by a running test; choose another name" >&2; exit 1; }
done
# zrec <db>: a claimed database this build has just made goes to the claiming run's OID record at once
# (ZELLA_NAME_CLAIM_OIDS, tests/lib/name_claim.sh), so the run drops it even if this build, or the run, stops right
# after (CodeAnt on #740). Only names in ZELLA_NAME_CLAIMED; nothing to do for a build that isn't a claiming run's.
# zrec <db> <oid>: the OID this build already read for it (its OID file, #288), else it is looked up now
zrec() {
  [ -n "${ZELLA_NAME_CLAIM_OIDS:-}" ] || return 0
  case " ${ZELLA_NAME_CLAIMED:-} " in *" $1 "*) ;; *) return 0;; esac
  local o=${2:-}
  [ -n "$o" ] || o=$("${P[@]}" -d postgres -c "select oid from pg_database where datname = '$1'") \
    || { echo "build_live: could not read the OID of $1, just made; drop it by this exact name if it is there" >&2; return 1; }
  [ -z "$o" ] || echo "$1 $o" >> "$ZELLA_NAME_CLAIM_OIDS" \
    || { echo "build_live: could not record the OID of $1 ($o), just made; drop it by this exact name" >&2; return 1; }
}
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
# the target (never a template, checked above) is built only where no database is, or over one the caller proves it
# made: its name and OID recorded in the caller's own list (ZELLA_OWN_DBS, exported; tests/lib/isolated_guard.sh
# zella_own_db_*). Any other database under that name is refused, never dropped (CodeAnt and the tenant specialist on
# #288; conduct 19, QA-1). A target this script makes is recorded in that list when the caller keeps one
drop() { # target
  local cur; cur=$("${P[@]}" -d postgres -c "select oid from pg_database where datname = '$1'") \
    || { echo "build_live: could not check whether $1 exists; nothing was dropped" >&2; exit 1; }
  [ -n "$cur" ] || return 0
  if [ -z "${ZELLA_OWN_DBS:-}" ] || [ ! -f "$ZELLA_OWN_DBS" ] || ! grep -qx "$1 $cur" "$ZELLA_OWN_DBS"; then
    echo "build_live: refused: database $1 already exists and is not recorded as the caller's own (ZELLA_OWN_DBS); it is left as it is." >&2
    echo "  To clear it safely: if it is a leftover of your own earlier run and no run uses it now (this gives 0:" >&2
    echo "  psql -h $ZPG_HOST -p $ZPG_PORT -U postgres -d postgres -tAc \"select count(*) from pg_stat_activity where datname = '$1'\")," >&2
    echo "  drop it by this exact name: psql -h $ZPG_HOST -p $ZPG_PORT -U postgres -d postgres -c 'drop database \"$1\"'." >&2
    echo "  Otherwise run the suite under another database name. (Suites that keep a list and install the exit handler of" >&2
    echo "  tests/lib/isolated_guard.sh never leave one behind; tests/README.md, \"Test databases\".)" >&2
    exit 1
  fi
  "${P[@]}" -d postgres -c "set client_min_messages = warning" -c "drop database \"$1\" with (force)" > /dev/null \
    || { echo "build_live: could not drop the caller's own $1" >&2; exit 1; }; }
dbid() { "${P[@]}" -d postgres -c "select oid from pg_database where datname = '$1'"; }
dropown() { # name oid: one of this run's own swap databases, dropped only while it is the very database this run made
  # (its OID, recorded when it was made or moved aside; CodeAnt P2 on #288, conduct 19): a template through
  # zella_drop_own_template, recorded first as this build's own; a plain database directly. Anything else is left
  local cur; cur=$(dbid "$1") || { echo "build_live: could not check $1; left as it is" >&2; return 1; }
  [ -n "$cur" ] || return 0
  [ -n "${2:-}" ] && [ "$cur" = "$2" ] || { echo "build_live: $1 is not the database this run made (OID $cur); left as it is" >&2; return 1; }
  if [ "$("${P[@]}" -d postgres -c "select datistemplate from pg_database where oid = $cur")" = t ]; then
    # recorded as this build's own (its OID checked above; an old template's stamp may be anything), then dropped
    "${P[@]}" -d postgres -c "comment on database \"$1\" is '000000000000 owner=build-$BRID oid=$cur'" > /dev/null \
      && ( ZPG_RUN_ID="build-$BRID" ZPG_TEMPLATE="$1" zella_drop_own_template "$ZPG_HOST" "$ZPG_PORT" "$1" )
  else
    "${P[@]}" -d postgres -c "set client_min_messages = warning" -c "drop database \"$1\" with (force)" > /dev/null
  fi; }

OIDF=$(mktemp) || exit 1   # "<name> <oid>" of the target, written the moment it is created (restore.sh, or the copy below)
trap 'rm -f "$OIDF"' EXIT
# the target recorded in the caller's list at exit (the EXIT trap from the moment before it is created), so a build
# stopped part way, even between the create and the record, leaves nothing the caller can't drop (the specialists on
# #288). Recorded through the guarded path (zella_own_db_record): only into a list a running handler owns
until_record() { local rc=$? o; o=$(sed -n "s/^$DB //p" "$OIDF" | tail -1)
  if [ -n "$o" ] && [ -n "${ZELLA_OWN_DBS:-}" ] && [ -f "$ZELLA_OWN_DBS" ] && [ "$(dbid "$DB")" = "$o" ]; then
    zella_own_db_record "$DB" "$o" || { echo "build_live: could not record $DB as the caller's (see above); drop it by this exact name" >&2; [ $rc = 0 ] && rc=1; }
  fi
  # and in a claiming run's OID record (tests/lib/name_claim.sh, #740) by the same OID, if the build stopped before zrec
  if [ -n "$o" ] && [ "$(dbid "$DB")" = "$o" ]; then zrec "$DB" "$o" || { [ $rc = 0 ] && rc=1; }; fi
  rm -f "$OIDF"; exit $rc; }
if [ -n "$UNTIL" ]; then   # a past state is built fresh each time
  drop "$DB"
  trap until_record EXIT; trap 'exit 143' TERM INT HUP
  ZRESTORE_OID_FILE=$OIDF "$REPO/sql/baseline/restore.sh" "$DB" > /dev/null 2>&1; rcr=$?
  [ $rcr = 0 ] || { zrec "$DB"; echo "build_live: restore failed" >&2; exit 1; }
  zrec "$DB" || exit 1
  apply_files "$DB" || exit 1
  exit 0
fi

# the md5 of the baseline, sql/MANIFEST and every file it lists (tests/lib/name_claim.sh's zclaim_inputs, one rule)
inputs=$(zclaim_inputs) || { echo "build_live: cannot hash the inputs" >&2; exit 1; }
# a fingerprint that can't be read refuses (#740); the stamp is the part before any owner record (#288)
have=$("${P[@]}" -d postgres -c "select shobj_description(oid, 'pg_database') from pg_database where datname = '$TPL'") \
  || { echo "build_live: could not read the fingerprint of $TPL" >&2; exit 1; }
have=${have%% *}
if [ "$have" != "$inputs" ]; then
  # a template the claiming run was given and must keep (it existed before the run) is never rebuilt (CodeAnt on #740)
  if [ "${ZELLA_NAME_KEEP_TEMPLATE:-}" = "$TPL" ]; then
    echo "build_live: the template $TPL is stale (fingerprint '$have', the inputs are $inputs); it was passed in to be kept, so it is never rebuilt here: choose a new template name" >&2; exit 1
  fi
  # rebuilt under a name of this run's own, then swapped in by rename (CodeAnt P2 on #288): the live name is never an
  # unmarked template, so a runner's direct DROP DATABASE (which never takes this script's lock) can't remove it at any
  # moment. The old template keeps its mark until it no longer has the live name; only then is it unmarked and dropped.
  # the swap names carry a run-unique id, never the shell's pid (CodeAnt P2 on #288; conduct 19, QA-1): a name that
  # already exists (an interrupted build's leftover, another run's) is refused before anything is made, and only a
  # database whose OID this run recorded is ever dropped. ZBL_RUN_ID sets the id (8 hex; this script's own tests)
  BRID=${ZBL_RUN_ID:-$(zella_run_id)}
  [[ "$BRID" =~ ^[0-9a-f]{8}$ ]] || { echo "build_live: ZBL_RUN_ID must be 8 hex characters" >&2; exit 1; }
  h=$(printf '%s' "$TPL" | md5sum | cut -c1-8); NEWT="zb${h}_n${BRID}"; OLDT="zb${h}_o${BRID}"
  zella_own_db_absent "$ZPG_HOST" "$ZPG_PORT" "$NEWT" "$OLDT" || { echo "build_live: refused: a swap name already exists; nothing was made or dropped" >&2; exit 1; }
  # on any exit (an error, a signal), this build's working databases go by their recorded OIDs (the backend specialist
  # on #288): the new one is dropped; an old template moved aside is put back under its name if the swap didn't finish,
  # else dropped. A cleanup that fails is reported and fails the build
  NEWT_OID=""; OLDT_OID=""
  swap_cleanup() {
    local rc=$? bad=0 cur
    # killed while restore.sh was still loading it: its OID was written the moment it was created
    [ -n "$NEWT_OID" ] || NEWT_OID=$(sed -n "s/^$NEWT //p" "$OIDF" 2> /dev/null | tail -1)
    rm -f "$OIDF"
    if [ -n "$NEWT_OID" ] && [ "$(dbid "$NEWT")" = "$NEWT_OID" ]; then dropown "$NEWT" "$NEWT_OID" || bad=1; fi
    if [ -n "$OLDT_OID" ] && [ "$(dbid "$OLDT")" = "$OLDT_OID" ]; then
      if [ -z "$(dbid "$TPL")" ]; then
        "${P[@]}" -d postgres -c "alter database \"$OLDT\" rename to \"$TPL\"" > /dev/null && echo "build_live: the old $TPL was put back" >&2 || bad=1
      else dropown "$OLDT" "$OLDT_OID" || bad=1; fi
    fi
    [ $bad = 0 ] || { echo "build_live: FAIL cleanup: a working database of this build is left (see above); drop it with zella_drop_own_template" >&2; [ $rc = 0 ] && rc=1; }
    exit $rc
  }
  trap swap_cleanup EXIT; trap 'exit 143' TERM INT HUP
  ZRESTORE_OID_FILE=$OIDF "$REPO/sql/baseline/restore.sh" "$NEWT" > /dev/null 2>&1; rcr=$?
  NEWT_OID=$(sed -n "s/^$NEWT //p" "$OIDF" | tail -1)
  [[ "$NEWT_OID" =~ ^[0-9]+$ ]] || NEWT_OID=""
  [ $rcr = 0 ] && [[ "$NEWT_OID" =~ ^[0-9]+$ ]] || { [[ "$NEWT_OID" =~ ^[0-9]+$ ]] && dropown "$NEWT" "$NEWT_OID"; echo "build_live: restore failed" >&2; exit 1; }
  apply_files "$NEWT" || { dropown "$NEWT" "$NEWT_OID"; exit 1; }
  "${P[@]}" -d postgres -c "comment on database \"$NEWT\" is '$inputs'" -c "alter database \"$NEWT\" is_template true" > /dev/null \
    || { dropown "$NEWT" "$NEWT_OID"; echo "build_live: could not stamp $NEWT" >&2; exit 1; }
  if [ -n "$("${P[@]}" -d postgres -c "select 1 from pg_database where datname = '$TPL'")" ]; then
    OLDT_OID=$(dbid "$TPL") || OLDT_OID=""
    "${P[@]}" -d postgres -c "select pg_terminate_backend(pid) from pg_stat_activity where datname = '$TPL' and pid <> pg_backend_pid()" > /dev/null
    "${P[@]}" -d postgres -c "alter database \"$TPL\" rename to \"$OLDT\"" > /dev/null \
      || { dropown "$NEWT" "$NEWT_OID"; echo "build_live: could not move the old $TPL aside (still in use); it is kept as it was" >&2; exit 1; }
  fi
  if ! "${P[@]}" -d postgres -c "alter database \"$NEWT\" rename to \"$TPL\"" > /dev/null; then
    [ -n "$OLDT_OID" ] && [ "$(dbid "$OLDT")" = "$OLDT_OID" ] && "${P[@]}" -d postgres -c "alter database \"$OLDT\" rename to \"$TPL\"" > /dev/null
    dropown "$NEWT" "$NEWT_OID"; echo "build_live: could not put the new $TPL in place; the old one is back" >&2; exit 1
  fi
  # the new template has its name: a claimed one goes to the claiming run's OID record at once (#740; the rename keeps
  # the OID this build recorded when restore.sh made it)
  zrec "$TPL" "$NEWT_OID" || exit 1
  [ -z "$OLDT_OID" ] || dropown "$OLDT" "$OLDT_OID" || echo "build_live: the old template was kept as $OLDT (see above); drop it with zella_drop_own_template once no run uses it" >&2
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
trap until_record EXIT; trap 'exit 143' TERM INT HUP
# the create and its OID in one session, written to the OID file at once; recorded at exit by until_record
"${P[@]}" -d postgres -c "create database \"$DB\" template $TPL" -c "select '$DB ' || oid from pg_database where datname = '$DB'" >> "$OIDF" \
  || { echo "build_live: copy failed" >&2; exit 1; }
zrec "$DB" "$(sed -n "s/^$DB //p" "$OIDF" | tail -1)" || exit 1
