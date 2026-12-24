#!/usr/bin/env bash
# Builds an ISOLATED database with exactly production's structure: the schema baseline (sql/baseline) and then every
# file of sql/MANIFEST in order. tests/lib/live_check.sh proves it matches production. Never point this at production.
#   tests/lib/build_live.sh <db>                    the current production state (kept as template "zlive", rebuilt
#                                                   when the baseline, the manifest or any file it lists changes)
#   tests/lib/build_live.sh <db> --until <name>     the state just before sql/<name>.sql was applied, for a test that
#                                                   applies and rolls back that one migration. For a built file that
#                                                   is not in sql/MANIFEST yet (not applied), that state is production
#                                                   now: the full manifest, as without --until
#   Production's configuration rows that no migration made (sql/live/production_settings.sql) are set just before the
#   file that changed them in production (sql/zella_cartesia_only_voices.sql), or at the end while it isn't applied.
#   ZPG_TEMPLATE=<name> (default zlive) keeps the template under another test name, so parallel work on different
#   branches never rebuilds or drops another branch's template.
#   ZPG_STATE_CACHE=<prefix> (off by default; tests/run_all.sh uses it): keeps each state it builds as a database
#                   <prefix>_<files applied>_<fingerprint>, and starts the next build from the latest one that is an exact
#                   start of it (same baseline, collation and files, by content), so many suites in one run don't each
#                   apply 400 files again. Whoever set it drops them: tests/lib/build_live.sh --drop-states <prefix>
#   ZLIVE_BUSINESSES=1: <db> itself, never a template, gets tests/lib/live_businesses.sql, so a test's businesses go live as a
#                   real one does, with a fallback number (tests/lib/own_state.sh sets it for its part on production now)
#   ZLIVE_PENDING="<name> ..." (a suite that found a gap on production now, while its fix waits in docs/admin/deploy-order.d): each named
#                   file that isn't in sql/MANIFEST yet is applied to the finished copy of production now, never to the template or a past
#                   state, and named on stderr, so nobody reads the result as production's own. Applied and in the manifest: nothing to do.
#   ZLIVE_PLANT=<file.sql> (a planted fault, tests/lib/plant.sh): run on the finished copy of production now, never on
#                   the template or a past state, to show that a suite's checks on production now can fail.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
# why <output> [<exit code>]: the reason in what a failed command printed, on one line, never empty. The server's own line first: a
# session that ends for want of memory, or is ended, says FATAL and not ERROR (an empty reason, 23 Dec 2026). Without one, its last line
why() {
  local r; r=$(grep -m1 -E 'ERROR:|FATAL:|PANIC:|server closed the connection' <<< "$1" || grep -v '^[[:space:]]*$' <<< "$1" | tail -1)
  [[ "$1" != *"out of shared memory"* ]] || r="out of shared memory (too many locks on this server at once; max_locks_per_transaction, tests/README.md): ${r}"
  echo "${r:-it printed nothing${2:+ (exit $2)}}"; }
if [ "${1:-}" = --drop-states ]; then   # only databases with this prefix, a number and a fingerprint, that nobody is using
  [[ "${2:-}" =~ ^z[a-z0-9]{3,20}$ ]] || { echo "usage: build_live.sh --drop-states <prefix> (z, then 3 to 20 lower case letters and digits)" >&2; exit 1; }
  . "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$2" || exit 1
  LOCKS=$(zella_lock_dir "$ZPG_HOST" "$ZPG_PORT") || exit 1; mkdir -p "$LOCKS" || exit 1
  # a state another run is making or copying holds its lock (state() below): it is left alone and named, never waited for. One
  # somebody is connected to is refused by the server itself (no force here)
  rc=0; for n in $("${P[@]}" -d postgres -c "select datname from pg_database where datname ~ '^$2_[0-9]+_[0-9a-f]{12}(_b)?\$'"); do
    ( flock -n 9 || { echo "build_live: $n is in use, left alone"; exit 1; }; "${P[@]}" -d postgres -c "drop database \"$n\"" > /dev/null ) 9> "$LOCKS/${n%_b}.lock" || rc=1
  done; exit $rc
fi
DB="${1:?usage: build_live.sh <db> [--until <migration>]}"; UNTIL=""
[ "${2:-}" = "--until" ] && UNTIL="${3:?--until needs a migration name}"
[[ "${ZLIVE_PENDING:-}" =~ ^[[:space:]]*(zella_[a-z0-9_]+([[:space:]]+|$))*$ ]] || { echo "build_live: ZLIVE_PENDING takes names of files in sql/ (zella_ and small letters, digits, _), not '$ZLIVE_PENDING'" >&2; exit 1; }
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" template || exit 1   # it may build a template in place
#   ZPG_COLLATION=icu:<locale> (sql/baseline/restore.sh; default C) builds with that default collation, as production
#   sorts text; its default template is then zlive_icu_<locale>, and the collation is part of the template's fingerprint.
ZCOLL=${ZPG_COLLATION:-C}; ZTPL_DEFAULT=zlive
[ "$ZCOLL" = C ] || ZTPL_DEFAULT="zlive_$(printf '%s' "$ZCOLL" | tr -c 'A-Za-z0-9' '_' | tr 'A-Z' 'a-z')"
TPL=${ZPG_TEMPLATE:-$ZTPL_DEFAULT}; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$TPL" template || exit 1
# one run at a time per database: a lock file per name (held until this script ends) around every check, drop and
# build, so a template still being rebuilt (stamped only at the end) is waited for, never dropped as a plain target.
# Taken in name order, so two runs never wait on each other.
LOCKS=$(zella_lock_dir "$ZPG_HOST" "$ZPG_PORT") || exit 1; mkdir -p "$LOCKS" || exit 1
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
# after (CodeAnt on #740). Only names in ZELLA_NAME_CLAIMED; nothing to do for a build that isn't a claiming run's
zrec() {
  [ -n "${ZELLA_NAME_CLAIM_OIDS:-}" ] || return 0
  case " ${ZELLA_NAME_CLAIMED:-} " in *" $1 "*) ;; *) return 0;; esac
  local o; o=$("${P[@]}" -d postgres -c "select oid from pg_database where datname = '$1'") \
    || { echo "build_live: could not read the OID of $1, just made; drop it by this exact name if it is there" >&2; return 1; }
  [ -z "$o" ] || echo "$1 $o" >> "$ZELLA_NAME_CLAIM_OIDS" \
    || { echo "build_live: could not record the OID of $1 ($o), just made; drop it by this exact name" >&2; return 1; }
}
# a target is dropped before it is built: never one that is another test's template (marked with its inputs below)
if [ "$DB" != "$TPL" ] && [[ "$("${P[@]}" -d postgres -c "select shobj_description(oid, 'pg_database') from pg_database where datname = '$DB'")" =~ ^[0-9a-f]{12}$ ]]; then
  echo "build_live: $DB is a template of other tests; choose another target database" >&2; exit 1
fi

mapfile -t FILES < <(sed -e 's/#.*//' -e 's/[[:space:]]//g' "$REPO/sql/MANIFEST" | grep -v '^$')
if [ -n "$UNTIL" ]; then
  # a plain file name of sql/, checked before the manifest lookup, which compares it literally (never as a pattern)
  [[ "$UNTIL" =~ ^[A-Za-z0-9_]+$ ]] && [ -f "$REPO/sql/$UNTIL.sql" ] || { echo "build_live: sql/$UNTIL.sql does not exist" >&2; exit 1; }
  # a here-string, never a pipe: with pipefail, grep -q leaving at its first match could end the writer with SIGPIPE, and
  # an applied file then read as "not applied yet", building production now without a word (seen under load, 22 Dec 2026)
  if ! grep -Fqx -- "$UNTIL" <<< "$(printf '%s\n' "${FILES[@]}")"; then
    UNTIL=""   # not applied yet: it comes after every file production has, so the state before it is production now
  fi
fi
for f in "${FILES[@]}"; do [ -f "$REPO/sql/$f.sql" ] || { echo "build_live: sql/$f.sql is listed in sql/MANIFEST but missing" >&2; exit 1; }; done

# the functions sql/live/production_text.sql swaps to production's text: only a file that names one can put it back to
# the repository's version, so only after such a file is that script run again (CodeAnt on #844: once per file was a
# new session and the whole script about 300 times a build)
mapfile -t PT_NAMES < <(grep -oE "to_regprocedure\('public\.[a-z_0-9]+" "$REPO/sql/live/production_text.sql" | sed 's/.*public\.//' | sort -u)
[ "${#PT_NAMES[@]}" -gt 0 ] || { echo "build_live: no function names found in sql/live/production_text.sql" >&2; exit 1; }

# production's configuration rows that no migration made (set in the admin; sql/live/production_settings.sql):
# set just before the file that changed them in production, so it meets production's values as it did there; while
# that file isn't in sql/MANIFEST yet, at the end of the replay (production now). A key a migration already changed
# is left as it is (printed as kept); a build --until an earlier file doesn't get them.
SETTINGS_BEFORE=zella_cartesia_only_voices
apply_settings() { # db
  local out
  out=$("${P[@]}" -d "$1" -f "$REPO/sql/live/production_settings.sql" 2>&1) \
    || { echo "build_live: production_settings failed: $(why "$out" $?)" >&2; return 1; }
  echo "build_live: production's configuration rows: $(echo "$out" | grep -oE 'ZRR_SETTINGS (set [0-9]+|has|none|kept [a-z_]+)' | sed 's/ZRR_SETTINGS //' | tr '\n' ' ')"
}
apply_files() { # db, files already applied (a kept state), then the rest in order until $UNTIL
  local db=$1 f out seeded="" i=0 from=${2:-0}
  for f in "${FILES[@]}"; do
    i=$((i + 1)); if [ "$i" -le "$from" ]; then [ "$f" = "$SETTINGS_BEFORE" ] && seeded=1; continue; fi
    if [ "$f" = "$SETTINGS_BEFORE" ]; then apply_settings "$db" || return 1; seeded=1; fi
    [ "$f" = "$UNTIL" ] && return 0
    out=$("${P[@]}" -d "$db" -f "$REPO/sql/$f.sql" 2>&1) || { echo "build_live: $f failed: $(why "$out" $?)" >&2; return 1; }
    # production's exact text after each file that names one of its functions (each block acts only on the
    # repository's exact version, once), so a later file's md5 version guard sees what production had when it was
    # applied (zella_business_clock, 15 Dec 2026)
    grep -qwF "${PT_NAMES[@]/#/-e}" "$REPO/sql/$f.sql" || continue
    out=$("${P[@]}" -d "$db" -f "$REPO/sql/live/production_text.sql" 2>&1) || { echo "build_live: production_text after $f failed: $(why "$out" $?)" >&2; return 1; }
  done
  [ -n "$seeded" ] || apply_settings "$db"
}
drop() { "${P[@]}" -d postgres -c "select pg_terminate_backend(pid) from pg_stat_activity where datname = '$1' and pid <> pg_backend_pid()" > /dev/null; "${P[@]}" -d postgres -c "drop database if exists \"$1\"" > /dev/null 2>&1; }

# state <db>: <db> made afresh as the baseline and every file before $UNTIL (all of them when it is empty)
# its name carries what it was built from: the baseline, production's own rows, the scripts that build, the files before it
state_key() { { cat "$REPO"/sql/baseline/*.sql "$REPO"/sql/live/production_*.sql; zclaim_scripts; echo "${ZPG_COLLATION:-C}"; [ "$1" = 0 ] || (cd "$REPO/sql" && cat $(printf "%s.sql " "${FILES[@]:0:$1}") | md5sum); } | md5sum | cut -c1-12; }
state() {
  local db=$1 n=0 f from=0 best="" c i keep="" out
  if [ -n "${ZPG_STATE_CACHE:-}" ]; then
    [[ "$ZPG_STATE_CACHE" =~ ^z[a-z0-9]{3,20}$ ]] || { echo "build_live: ZPG_STATE_CACHE is not a plain test prefix" >&2; return 1; }
    for f in "${FILES[@]}"; do [ "$f" = "$UNTIL" ] && break; n=$((n + 1)); done
    keep="${ZPG_STATE_CACHE}_${n}_$(state_key "$n")"
    exec {sfd}> "$LOCKS/$keep.lock" && flock "$sfd" || { echo "build_live: could not lock $keep" >&2; return 1; }   # the same state once
    for c in $("${P[@]}" -d postgres -c "select datname from pg_database where datname ~ '^${ZPG_STATE_CACHE}_[0-9]+_[0-9a-f]{12}\$' and split_part(datname, '_', 2)::int <= $n order by split_part(datname, '_', 2)::int desc"); do
      i=${c#*_}; i=${i%_*}; [ "$c" = "${ZPG_STATE_CACHE}_${i}_$(state_key "$i")" ] && { best=$c; from=$i; break; }
    done
  fi
  drop "$db"
  if [ -n "$best" ]; then out=$("${P[@]}" -d postgres -c "create database \"$db\" template \"$best\"" 2>&1) || { echo "build_live: copy of $best failed: $(why "$out" $?)" >&2; return 1; }; zrec "$db" || return 1
  else
    # one restore at a time on this server: it grants the server's shared roles, and two at once fail ("tuple concurrently updated")
    out=$(ZELLA_RESTORE_TEMPLATE=1 flock "$LOCKS/restore.lock" "$REPO/sql/baseline/restore.sh" "$db" 2>&1) || { out=$(why "$out" $?); zrec "$db"; echo "build_live: restore failed: $out" >&2; return 1; }
    zrec "$db" || return 1
  fi
  [ "$best" = "$keep" ] && [ -n "$keep" ] && return 0
  apply_files "$db" "$from" || return 1
  if [ -n "$keep" ]; then   # kept under a building name first: a state is only ever seen whole
    drop "${keep}_b"; out=$("${P[@]}" -d postgres -c "create database \"${keep}_b\" template \"$db\"" -c "alter database \"${keep}_b\" rename to \"$keep\"" 2>&1) || { echo "build_live: could not keep $keep: $(why "$out" $?)" >&2; return 1; }
  fi
}
live_businesses() {
  [ "${ZLIVE_BUSINESSES:-0}" = 1 ] || return 0
  local out; out=$("${P[@]}" -d "$DB" -c "set client_min_messages = warning" -f "$REPO/tests/lib/live_businesses.sql" 2>&1) || { echo "build_live: live_businesses failed: $(why "$out" $?)" >&2; return 1; }
}
if [ -n "$UNTIL" ]; then   # a past state is built fresh each time
  state "$DB" || exit 1
  live_businesses; exit $?
fi

# the md5 of the baseline, sql/MANIFEST and every file it lists (tests/lib/name_claim.sh's zclaim_inputs, one rule)
inputs=$(zclaim_inputs) || { echo "build_live: cannot hash the inputs" >&2; exit 1; }
have=$("${P[@]}" -d postgres -c "select shobj_description(oid, 'pg_database') from pg_database where datname = '$TPL'") \
  || { echo "build_live: could not read the fingerprint of $TPL" >&2; exit 1; }
if [ "$have" != "$inputs" ]; then
  # a template the claiming run was given and must keep (it existed before the run) is never rebuilt (CodeAnt on #740)
  if [ "${ZELLA_NAME_KEEP_TEMPLATE:-}" = "$TPL" ]; then
    echo "build_live: the template $TPL is stale (fingerprint '$have', the inputs are $inputs); it was passed in to be kept, so it is never rebuilt here: choose a new template name" >&2; exit 1
  fi
  drop $TPL
  state $TPL || { drop $TPL; exit 1; }
  # production's three backup tables (owner decision S1), protected as production's were (a full build only: suites
  # that need other backup fixtures build a past state)
  out=$("${P[@]}" -d $TPL -f "$REPO/sql/live/production_backups.sql" 2>&1) \
    || { echo "build_live: production_backups failed: $(why "$out" $?)" >&2; drop $TPL; exit 1; }
  "${P[@]}" -d postgres -c "comment on database \"$TPL\" is '$inputs'" > /dev/null
fi
[ "$DB" = $TPL ] && exit 0
"${P[@]}" -d postgres -c "select pg_terminate_backend(pid) from pg_stat_activity where datname = '$TPL' and pid <> pg_backend_pid()" > /dev/null
drop "$DB"
out=$("${P[@]}" -d postgres -c "create database \"$DB\" template $TPL" 2>&1) || { echo "build_live: copy failed: $(why "$out" $?)" >&2; exit 1; }
zrec "$DB" || exit 1
for n in ${ZLIVE_PENDING:-}; do
  awk -v n="$n" '$1 == n { found = 1 } END { exit !found }' "$REPO/sql/MANIFEST" && continue
  out=$("${P[@]}" -d "$DB" -f "$REPO/sql/$n.sql" 2>&1) || { echo "build_live: the pending $n did not apply: $(why "$out" $?)" >&2; exit 1; }
  "$REPO/tests/lib/pending_note.sh" "$n" >&2
done
live_businesses || exit 1
if [ -n "${ZLIVE_PLANT:-}" ]; then
  out=$("${P[@]}" -d "$DB" -f "$ZLIVE_PLANT" 2>&1) || { echo "build_live: the planted fault did not apply: $(why "$out" $?)" >&2; exit 1; }
  echo "build_live: PLANTED FAULT on $DB: $(head -1 "$ZLIVE_PLANT")"
fi
exit 0
