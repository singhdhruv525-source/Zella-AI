#!/usr/bin/env bash
# Zella Voice release rehearsal (QA-5, DB-2, DB-3, DB-4, DB-14, NN-10): every pending migration applied and rolled back
# on an ISOLATED copy of production, in deploy order, before a release. Never production (QA-1): the isolated guard
# (tests/lib/isolated_guard.sh) checks the server before any database is made, and no Supabase tool is used.
#
#   tests/release_rehearsal/run.sh [--keep-going]
#
# Steps (each reported per file, PASS, FAIL or SKIP, with the error):
#   order     the deploy order (docs/admin/deploy-order.d/, one file per pending migration, assembled by
#             scripts/deploy_order.mjs) lists every pending file exactly once, nothing applied (sql/MANIFEST), nothing
#             from before the baseline (docs/admin/before-baseline.txt), no unknown file, each with its rollback, and
#             every skip and keep with a reason. Pending = sql/*.sql not in either list. Checked before any database
#             exists. Its format: docs/admin/deploy-order.d/README.md.
#   base      a fresh database of this run: sql/baseline plus sql/MANIFEST (tests/lib/build_live.sh), whose fingerprint
#             must equal production's (sql/live/production.fingerprint)
#   apply     each file in order, in its own read committed transaction (psql -X, ON_ERROR_STOP), as production gets it:
#             a file that is not one transaction itself (begin first, commit last) is refused unapplied, and a failed
#             apply must leave nothing behind (else it is reported and nothing more is applied, even with --keep-going)
#   second run   each file again at once: it must succeed and change nothing in the schema or in any table's number of
#             rows (DB-2)
#   security  tests/security/run.sh on copies (ZSEC_FROM) of the base and of the result. The suite is written for
#             sql/baseline plus its own MIGRATIONS list, so some tests fail on production itself: those are listed
#             (NOTE); a test fails the rehearsal when it passes on the base and fails after the pending files; a run that
#             exits without a PASS line ran no test and is no result, a failure of its own
#   sample data  owner decision D-134: two fake businesses (tests/release_rehearsal/sample_data.sql) in this run's own
#             copy only; the seed must load every business, row count and row it names ("-- sample rows:", "-- sample
#             row ids:"); values are read in one fixed form (UTC and fixed styles); after every
#             successful apply, second run, rollback, second rollback run and re-apply every row of theirs must still
#             exist with every value it had; removed with the copy at the end, and on every exit, early ones too, the
#             run fails if anything of it is left
#   settings  production's configuration rows that the migrations alone don't give (set in the admin: the voice
#             settings) are set by the base build itself (tests/lib/build_live.sh, sql/live/production_settings.sql:
#             just before sql/zella_cartesia_only_voices.sql in the MANIFEST replay, or at its end while that file is
#             pending; a value a migration changed is left as it is), so a file that guards on production's exact
#             configuration meets it here as in production; printed as SEED from the build's own log
#   owner admin  the copy has no data, so before the rollbacks one fake owner admin (rehearsal-owner@example.com, role
#             zella_owner; SEC-4) is added to this run's own database only, for a rollback that refuses without one on
#             purpose (sql/zella_partner_equal_owner.sql's); printed as SEED every run. Where sql/zella_rollback_approvals.sql
#             guards a rollback, that admin approves it through the file's own function just before it runs (SEED)
#   rollback  newest first, each sql/rollback/<file>_rollback.sql through sql/rollback/run.sh; afterwards the schema must
#             equal the snapshot taken just before that file's apply (tests/release_rehearsal/schema.sql: functions with
#             their md5, tables, columns, constraints, indexes, policies, triggers, views, grants, scheduled jobs,
#             and every catalog property a rollback could change unseen: partition keys, every type's owner and grants,
#             comments, rules, event triggers, publications, statistics, extensions, settings, internal (foreign key)
#             triggers, aggregates, built-in grants, large objects and more; see its header),
#             except only the tables, columns or indexes (keeps: index <name>, #729) the order file says the rollback keeps on purpose (keeps:, shown as
#             KEPT with the reason), and of those only what the rollback leaves behind: a kept table whose row
#             security, grants or columns changed is still reported, and a kept table or column that existed before
#             the apply must come back exactly as it was before it with only the declared renames applied; a second run of the rollback must succeed and
#             change nothing, in the schema or in any table's number of rows. Data: besides the sample data
#             (D-134), the rehearsal compares schema (functions and relations with their owner) and, for each
#             second run, row counts; each file's own suite also tests that its rollback keeps customer rows (DB-4)
#   whole run the schema after every rollback equals the one before the first apply
#   second apply  every file applied again after the rollback; the result must equal the first apply's (DB-2): its
#             schema and every table's number of rows (CodeAnt on #284). The schema snapshot includes each column's
#             identity mode and generated kind, so a rollback that turns GENERATED ALWAYS into BY DEFAULT is reported.
#             Two differences are accepted, only when exact, and each is printed (EXPLAINED): a table the apply makes
#             as a copy of rows the rollbacks or this run's SEED wrote before the second apply (audit rows copied
#             into zella_partition_monthly_1's partitions), and a time the apply wrote during its own run
#             (published_at = now()); see explained()
# By default the first failing apply stops the applies (later files build on it, as in a real deploy); the files applied
# before it are still rolled back and checked. --keep-going applies the rest too, to list every failing file.
#
# Every database is this run's own: its name starts with the run id printed first (zrr<pid><random>), it must not exist
# before, and on exit (trap) only the databases this run created are dropped, each checked by its oid.
# Settings for this script's own tests (tests/release_rehearsal/test.sh) only; each is reported when used:
#   ZRR_SQL (migrations directory, default sql), ZRR_ORDER (an assembled order file) or ZRR_ORDER_DIR (a folder in
#   docs/admin/deploy-order.d's layout, the default), ZRR_BEFORE_BASELINE, ZRR_MANIFEST (default $ZRR_SQL/MANIFEST),
#   ZRR_BASE=empty (an empty database instead of production's), ZRR_SECURITY=0 (security suite not run; 1, the default,
#   runs it), ZRR_SECURITY_SUITE (another suite). Any other value, or a path that isn't there, stops the run (exit 2).
# ZPG_COLLATION=icu:<locale> (for example icu:und; default C) builds the base with that default collation
# (sql/baseline/restore.sh), as production sorts text, so a check that depends on how text sorts fails here as it would
# there (sql/zella_pricing_v12.sql's VERSION_MISMATCH, 21 Dec 2026). Production base only; printed as NOTE, and the
# base's collation is checked.
set -uo pipefail
export LC_ALL=C   # one sort order for sort, comm and diff
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
. "$REPO/tests/lib/collation.sh"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/isolated_guard.sh"
# every exit prints exactly one RESULT line (the backend specialist on #284, NN-11): until this run has databases to
# clean (finish(), below, replaces this trap), any exit (a wrong switch, an order that is not usable, the isolation guard)
# prints RESULT: FAILED, or the result already reached
FINAL=""; early_exit() { local rc=$?; echo "RESULT: ${FINAL:-FAILED}"; exit $rc; }
trap early_exit EXIT; trap 'exit 130' INT TERM
KEEP_GOING=0
for a in "$@"; do case "$a" in --keep-going) KEEP_GOING=1;; *) echo "usage: $0 [--keep-going]" >&2; exit 2;; esac; done
SQL=${ZRR_SQL:-$REPO/sql}; ORDER=${ZRR_ORDER:-}; ORDER_DIR=${ZRR_ORDER_DIR:-$REPO/docs/admin/deploy-order.d}
BEFORE=${ZRR_BEFORE_BASELINE:-$REPO/docs/admin/before-baseline.txt}; MANIFEST=${ZRR_MANIFEST:-$SQL/MANIFEST}
BASE=${ZRR_BASE:-production}; SECURITY=${ZRR_SECURITY-1}
# every switch takes only what it documents, checked before anything runs: a typo never silently skips a check or
# points the run at nothing (CodeAnt P2 on #284; ZRR_SECURITY=treu used to leave the security suite out and pass)
# sample data (owner decision D-134): production's tables get tests/release_rehearsal/sample_data.sql; another file only
# for this script's own tests; the empty base gets none unless one is named
SAMPLE=${ZRR_SAMPLE:-}; [ -z "$SAMPLE" ] && [ "$BASE" = production ] && SAMPLE="$HERE/sample_data.sql"
[ "$BASE" = production ] || [ "$BASE" = empty ] || { echo "ZRR_BASE must be production or empty" >&2; exit 2; }
[ "$SECURITY" = 0 ] || [ "$SECURITY" = 1 ] || { echo "ZRR_SECURITY must be 0 or 1 (got '$SECURITY')" >&2; exit 2; }
[ -d "$SQL" ] || { echo "ZRR_SQL: $SQL is not a directory" >&2; exit 2; }
for f in ${ORDER:+"$ORDER"} "$BEFORE" "$MANIFEST"; do [ -f "$f" ] || { echo "ZRR_ORDER, ZRR_BEFORE_BASELINE, ZRR_MANIFEST: $f is not a file" >&2; exit 2; }; done
[ -z "$SAMPLE" ] || [ -f "$SAMPLE" ] || { echo "ZRR_SAMPLE: '$SAMPLE' is not a file" >&2; exit 2; }
[ -n "$ORDER" ] || [ -d "$ORDER_DIR" ] || { echo "ZRR_ORDER_DIR: $ORDER_DIR is not a directory" >&2; exit 2; }
COLL=${ZPG_COLLATION:-C}
case "$COLL" in
  C) ;;
  icu:*) [[ "${COLL#icu:}" =~ ^[A-Za-z0-9_-]+$ ]] || { echo "ZPG_COLLATION: '$COLL' is not icu:<locale>" >&2; exit 2; }
         [ "$BASE" = production ] || { echo "ZPG_COLLATION applies to the production base only, not ZRR_BASE=$BASE" >&2; exit 2; };;
  *) echo "ZPG_COLLATION must be C or icu:<locale> (got '$COLL')" >&2; exit 2;;
esac
if [ -n "${ZRR_SECURITY_SUITE+x}" ]; then [ -x "$ZRR_SECURITY_SUITE" ] || { echo "ZRR_SECURITY_SUITE: '$ZRR_SECURITY_SUITE' is not an executable file" >&2; exit 2; }; fi

RID="zrr$$$(printf '%04d' $((RANDOM % 10000)))"
echo "run id: $RID"
FAILS=(); NPASS=0; LOCKF=(); LOCK_APPLY=0; LOCK_RB=0
pass() { echo "PASS $*"; NPASS=$((NPASS + 1)); }
fail() { echo "FAIL $*"; FAILS+=("$*"); }
# a missing shared schema lock (the root check from CodeAnt on #288) is counted and listed apart from every other
# failure (senior review on #284): until the tracked follow-up adds the lock to the pending files there are many, and a
# genuinely new failure must never hide among them. Either kind fails the run.
lockfind() { # file kind(apply|rollback) reason
  echo "LOCK $1: $2: no shared schema lock first ($3)"; LOCKF+=("$1: $2: $3")
  if [ "$2" = apply ]; then LOCK_APPLY=$((LOCK_APPLY + 1)); else LOCK_RB=$((LOCK_RB + 1)); fi
}
result() {
  echo; echo "Summary: ${#PENDING[@]} pending, ${#SKIPPED[@]} skipped, ${#APPLIED[@]} applied, $NPASS checks passed, ${#FAILS[@]} failed, ${#LOCKF[@]} lock findings ($LOCK_APPLY apply, $LOCK_RB rollback)"
  local s; for s in "${SKIPPED[@]}"; do echo "  skipped $s"; done
  # the final RESULT line is printed by finish(), only after this run's databases are dropped and checked (CodeAnt on
  # #284): a cleanup that fails prints FAILED, never a PASSED before it
  if [ ${#FAILS[@]} = 0 ] && [ ${#LOCKF[@]} = 0 ]; then FINAL=PASSED; return 0; fi
  FINAL=FAILED
  [ ${#FAILS[@]} -gt 0 ] && { echo "FAILURES (${#FAILS[@]}):"; for s in "${FAILS[@]}"; do echo "  $s"; done; }
  [ ${#LOCKF[@]} -gt 0 ] && { echo "LOCK FINDINGS (tracked follow-up, ${#LOCKF[@]}):"; for s in "${LOCKF[@]}"; do echo "  $s"; done; }
  return 1
}
PENDING=(); SKIPPED=(); APPLIED=(); FINAL=""

# ---- order: before any database ---------------------------------------------------------------------------------
names_of() { sed -e 's/#.*//' -e 's/[[:space:]]//g' "$1" | grep -v '^$'; }   # a list file: one name per line
# the order's lines: the file given (ZRR_ORDER), else the folder assembled (a cycle, an unknown after: or a name listed
# twice fails the order step here, before any database)
if [ -n "$ORDER" ]; then
  [ -f "$ORDER" ] || { fail "order: $ORDER does not exist"; result; exit 1; }
  ORDER_LINES=$(cat "$ORDER")
elif ! ORDER_LINES=$(node "$REPO/scripts/deploy_order.mjs" --dir "$ORDER_DIR" --manifest "$MANIFEST" 2>&1); then
  fail "order: $ORDER_LINES"; result; exit 1
fi
[ -f "$MANIFEST" ] || { fail "order: $MANIFEST does not exist"; result; exit 1; }
[ -f "$BEFORE" ] || { fail "order: $BEFORE does not exist"; result; exit 1; }
declare -A IN_MANIFEST=() IN_BEFORE=() LISTED=() SKIP_REASON=() KEEPS=() KEEPS_TEXT=() KEEP_REASON=() RENAMES=()
while read -r n; do IN_MANIFEST[$n]=1; done < <(names_of "$MANIFEST")
while read -r n; do
  IN_BEFORE[$n]=1
  [ -f "$SQL/$n.sql" ] || fail "order: $n is in before-baseline.txt but has no file"
  [ -z "${IN_MANIFEST[$n]:-}" ] || fail "order: $n is in both before-baseline.txt and MANIFEST"
done < <(names_of "$BEFORE")
ORDERED=()
lineno=0
while IFS= read -r line || [ -n "$line" ]; do
  lineno=$((lineno + 1))
  line="${line%%#*}"; line="$(echo "$line" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
  [ -z "$line" ] && continue
  if [[ "$line" =~ ^([A-Za-z0-9_]+)$ ]]; then n=${BASH_REMATCH[1]}
  elif [[ "$line" =~ ^([A-Za-z0-9_]+)[[:space:]]+skip:[[:space:]]*(.*)$ ]]; then
    n=${BASH_REMATCH[1]}
    if [ -z "${BASH_REMATCH[2]}" ]; then fail "order: $n: a skip needs a reason (line $lineno)"; else SKIP_REASON[$n]=${BASH_REMATCH[2]}; fi
  elif [[ "$line" =~ ^([A-Za-z0-9_]+)[[:space:]]+keeps:[[:space:]]*([a-z0-9_.,[:space:]]+)(;[[:space:]]*(.*))?$ ]]; then
    # "index <name>" (#729, F6): an index the rollback leaves on purpose, kept as "@<name>"
    n=${BASH_REMATCH[1]}; KEEPS[$n]=$(echo "${BASH_REMATCH[2]}" | sed -E 's/(^|,)[[:space:]]*index[[:space:]]+([a-z0-9_]+)/\1@\2/g' | tr -d '[:space:]')
    KEEP_REASON[$n]=${BASH_REMATCH[4]}
    KEEPS_TEXT[$n]=$(echo "${BASH_REMATCH[2]}" | sed 's/[[:space:]]*$//')
    # a declared column rename (the coordinator's ruling on #284): "rename: <table>.<old> -> <new>[, ...]; <reason>", of a
    # whole table this file keeps. Strict: any other "<word>:" declaration, or a malformed or meaningless rename, fails
    if [[ "${KEEP_REASON[$n]}" =~ ^[A-Za-z_]+: ]]; then
      RP='[a-z0-9_]+\.[a-z0-9_]+[[:space:]]*->[[:space:]]*[a-z0-9_]+'
      if [[ "${KEEP_REASON[$n]}" =~ ^rename:[[:space:]]*(${RP}([[:space:]]*,[[:space:]]*${RP})*)[[:space:]]*\;[[:space:]]*(.*)$ ]]; then
        rlist=${BASH_REMATCH[1]}; KEEP_REASON[$n]=${BASH_REMATCH[3]}
        while IFS= read -r r; do
          r=$(echo "$r" | tr -d '[:space:]'); rt=${r%%.*}; ro=${r#*.}; ro=${ro%%->*}; rn=${r##*->}
          if [[ ",${KEEPS[$n]}," != *",$rt,"* ]]; then fail "order: $n: rename of $rt.$ro, a table this file does not keep whole (line $lineno)"
          elif [ "$ro" = "$rn" ]; then fail "order: $n: rename of $rt.$ro to the same name (line $lineno)"
          else RENAMES[$n]="${RENAMES[$n]:-} $rt.$ro>$rn"; fi
        done < <(echo "$rlist" | tr ',' '\n')
      else fail "order: $n: unknown or malformed declaration (line $lineno; the only one is 'rename: <table>.<old> -> <new>, ...;')"; fi
    fi
    [ -n "${KEEP_REASON[$n]}" ] || fail "order: $n: a keep needs a reason (line $lineno; '<file>  keeps: <table>[.<column>] or index <name>, ...; <reason>')"
  else fail "order: line $lineno is not '<file>', '<file>  skip: <reason>' or '<file>  keeps: <tables>; <reason>': $line"; continue; fi
  LISTED[$n]=$(( ${LISTED[$n]:-0} + 1 ))
  [ "${LISTED[$n]}" = 1 ] && ORDERED+=("$n")
done <<< "$ORDER_LINES"
for n in "${ORDERED[@]}"; do
  [ "${LISTED[$n]}" -gt 1 ] && fail "order: $n is listed ${LISTED[$n]} times"
  if [ ! -f "$SQL/$n.sql" ]; then fail "order: $n is listed but has no file ($SQL/$n.sql)"
  elif [ -n "${IN_MANIFEST[$n]:-}" ]; then fail "order: $n is already applied (in MANIFEST)"
  elif [ -n "${IN_BEFORE[$n]:-}" ]; then fail "order: $n is before the baseline (in before-baseline.txt)"
  elif [ ! -f "$SQL/rollback/${n}_rollback.sql" ]; then fail "order: $n has no rollback ($SQL/rollback/${n}_rollback.sql; NN-10)"
  fi
done
for f in "$SQL"/*.sql; do
  [ -e "$f" ] || continue; n=$(basename "$f" .sql)
  [ -n "${IN_MANIFEST[$n]:-}" ] || [ -n "${IN_BEFORE[$n]:-}" ] || { PENDING+=("$n"); [ -n "${LISTED[$n]:-}" ] || fail "order: $n is pending but missing from the order"; }
done
if [ ${#FAILS[@]} -gt 0 ]; then echo "The order is not usable: no database was created."; result; exit 1; fi
pass "order: ${#PENDING[@]} pending files, each listed once, ${#SKIP_REASON[@]} skipped with a reason"

# ---- databases: this run's own ------------------------------------------------------------------------------------
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -X -q -tA -v ON_ERROR_STOP=1)
# values are read as text in one fixed form (CodeAnt on #695): timestamptz in UTC, intervals, dates and floats in one
# style, whatever the database's or a migration's settings, so a setting that changes how a value is shown is never
# reported as a changed value. Only the reads that compare values use it (data_rows, rows, rowsums); applies run as production does
READ=(env "PGOPTIONS=-c TimeZone=UTC -c IntervalStyle=postgres -c DateStyle=ISO,MDY -c extra_float_digits=1" "${P[@]}")
WORK="${RID}_w"
# the security suite's databases: <prefix><test name>, which the isolation guard allows up to 41 characters (z + 40). The
# run id (up to 14 characters) plus "_s_" left the longest test name over it (CodeAnt P1 on #284), so the prefix is
# short and still this run's own: "zs", 8 characters of the run id's md5, "_" (11 characters)
SPREFIX="zs$(printf '%s' "$RID" | md5sum | cut -c1-8)_"
zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$WORK" || exit 1
# the names of this run's databases still on the server, and the security suite's copies of them (D-134): "." when none
sample_left() { "${P[@]}" -d postgres -c "select coalesce(string_agg(datname, ' '), '') || '.' from pg_database
  where datname = '$RID' or datname like '${RID}\\_%' or datname like '${SPREFIX%_}\\_%'"; }
CREATED=(); declare -A OIDS=(); CLEANUP_BAD=0
dboid() { "${P[@]}" -d postgres -c "select oid from pg_database where datname = '$1'"; }
ours() { # 0: $WORK is the very database this run made; 1: it isn't; 2: its OID could not be read (reported as a failure)
  local o; if ! o=$(dboid "$WORK" 2> "$TMP/oid.err"); then fail "could not read the OID of $WORK ($(head -1 "$TMP/oid.err"))"; return 2; fi
  [ -n "$o" ] && [ "$o" = "${OIDS[$WORK]:-x}" ]
}
# a database this run made is recorded with its OID; one whose OID can't be read is never recorded as this run's or
# taken as gone (CodeAnt P2 on #284): it is a cleanup failure, the run stops, and the database is left for a person
made() {
  local o; o=$(dboid "$1") || o=""
  if ! [[ "$o" =~ ^[0-9]+$ ]]; then
    echo "FAIL cleanup: database $1 was created but its OID could not be read, so this run can't prove it is its own; it is left: drop it by this exact name"
    CLEANUP_BAD=1; exit 1
  fi
  OIDS[$1]=$o; CREATED+=("$1"); echo "created database $1"
}
dropdb_() { # only a database this run created, and only the very one (same oid). A drop that fails, a database still
  # there after it, or one whose OID can't be read is reported and fails the run (CodeAnt P2s on #284): never a PASSED
  # that leaves a database behind, and never "already gone" on a lookup that failed
  local o e rec=${OIDS[$1]:-}
  [[ "$rec" =~ ^[0-9]+$ ]] || { echo "FAIL cleanup: database $1 has no recorded OID; drop it by this exact name if it is this run's"; return 1; }
  if ! o=$(dboid "$1" 2> "$TMP/drop.err"); then
    echo "FAIL cleanup: database $1 could not be checked ($(head -1 "$TMP/drop.err")); drop it by this exact name"; return 1
  fi
  [ -n "$o" ] || return 0                       # gone already: checked, not assumed
  [ "$o" = "$rec" ] || { echo "NOTE cleanup: $1 is not the database this run made (OID $o); left as it is"; return 0; }
  "${P[@]}" -d postgres -c "select pg_terminate_backend(pid) from pg_stat_activity where datname = '$1' and pid <> pg_backend_pid()" > /dev/null 2> "$TMP/drop.err" \
    || echo "NOTE cleanup: the sessions on $1 could not be ended: $(head -1 "$TMP/drop.err")"
  if ! "${P[@]}" -d postgres -c "drop database if exists \"$1\"" > /dev/null 2> "$TMP/drop.err"; then
    e=$(head -1 "$TMP/drop.err"); echo "FAIL cleanup: database $1 could not be dropped${e:+: $e}; drop it by this exact name"; return 1
  fi
  if ! o=$(dboid "$1" 2> "$TMP/drop.err") || [ -n "$o" ]; then
    echo "FAIL cleanup: database $1 could not be confirmed gone; drop it by this exact name"; return 1
  fi
  echo "dropped database $1"
}
finish() {
  local rc=$? d bad=$CLEANUP_BAD left
  for d in "${CREATED[@]}"; do dropdb_ "$d" || bad=1; done
  # the security suite's copies are dropped by the suite itself, each only if it is the very database it made (its own
  # list, on exit too); nothing here drops a database by name pattern, which could be another run's (CodeAnt P2 on #284)
  # a run that loaded sample data checks that nothing of it is left on every exit, the early ones too (CodeAnt on #695):
  # its own databases and the security suite's copies of them (only looked at, never dropped by name here)
  if [ -n "${SAMPLE_LOADED:-}" ] && [ -z "${REMOVAL_CHECKED:-}" ]; then
    left=$(sample_left) || left="unknown (the check failed)."
    if [ "$left" = . ]; then echo "PASS sample data: removed with this run's databases (none left)"
    else echo "FAIL sample data: databases of this run are left: ${left%.}"; rc=1; FINAL=FAILED; fi
  fi
  rm -rf "$TMP"
  # which server this was: production runs 17, so a rehearsal for a release runs on 17 (QA-5)
  local v; v=$("${P[@]}" -d postgres -c "select 'PostgreSQL ' || current_setting('server_version')" 2> /dev/null) && [ -n "$v" ] || v="server version unknown"
  echo "server: $v"
  if [ $bad = 1 ]; then echo "RESULT: FAILED (cleanup: a database this run made is still there)"; exit 1; fi
  echo "RESULT: ${FINAL:-FAILED}"   # exactly one RESULT line on every exit, a refusal before any result too
  exit $rc
}
TMP=$(mktemp -d); trap finish EXIT; trap 'exit 130' INT TERM
w_oid=$(dboid "$WORK") || { echo "REFUSED: could not check whether database $WORK exists; nothing was created" >&2; exit 1; }
[ -z "$w_oid" ] || { echo "REFUSED: database $WORK already exists; this run only uses databases it creates" >&2; exit 1; }

if [ "$BASE" = production ]; then
  unset ZPG_STATE_CACHE   # the rehearsal replays every file itself and reads the build's log, so a kept state won't do
  # build_live.sh builds a template of the given name; with the target equal to it, it builds just that one database
  ZPG_TEMPLATE="$WORK" "$REPO/tests/lib/build_live.sh" "$WORK" > "$TMP/base.log" 2>&1; code=$?
  # whether the build made $WORK, read explicitly (CodeAnt P2 on #284): a lookup that fails is a cleanup failure that
  # stops the run (the database may be there, unrecorded), never a silent skip of made
  if ! w_oid=$(dboid "$WORK" 2> "$TMP/oid.err"); then
    echo "FAIL cleanup: after the base build, whether database $WORK exists could not be read ($(head -1 "$TMP/oid.err")); if it is there, drop it by this exact name"
    CLEANUP_BAD=1; exit 1
  fi
  [ -n "$w_oid" ] && made "$WORK"
  [ $code = 0 ] || { fail "base: the baseline plus MANIFEST does not build: $(grep -m1 -E 'ERROR|failed' "$TMP/base.log")"; result; exit 1; }
  # built in place, so it carries a template's mark; it is this run's own database, and the guard refuses a marked one to every suite
  "${P[@]}" -d postgres -c "comment on database \"$WORK\" is null" > /dev/null || { fail "base: the template mark could not be removed"; result; exit 1; }
  mine=$("${P[@]}" -d "$WORK" -f "$REPO/sql/live/fingerprint.sql" | awk -F'|' '{print $1 " " substr($2, 1, 8)}')
  have=$("${P[@]}" -d "$WORK" -c "select case when datlocprovider = 'i' then 'icu:' || coalesce(to_jsonb(d) ->> 'datlocale', to_jsonb(d) ->> 'daticulocale') else datcollate end from pg_database d where datname = current_database()")
  [ "$COLL" = C ] || echo "NOTE ZPG_COLLATION=$COLL: the base sorts text by that collation, as production does"
  if zella_collation_matches "$COLL" "$have"; then pass "base: collation $COLL"; else fail "base: the collation is '$have', not $COLL"; result; exit 1; fi
  if [ "$mine" = "$(grep -v '^#' "$REPO/sql/live/production.fingerprint")" ]; then pass "base: production's structure (fingerprint matches sql/live/production.fingerprint)"
  else fail "base: the build's fingerprint differs from production's (run tests/lib/live_check.sh)"; result; exit 1; fi
  # production's configuration rows that no migration creates (set in the admin): the base build sets them itself
  # (tests/lib/build_live.sh, sql/live/production_settings.sql; configuration only, never customer data). Its log line
  # is shown here as SEED; a build that couldn't set them has already failed above
  seeded=$(grep -m1 "^build_live: production's configuration rows:" "$TMP/base.log" | sed "s/^build_live: production's configuration rows: //")
  [ -n "$seeded" ] || { fail "base: the build didn't report production's configuration rows (tests/lib/build_live.sh)"; result; exit 1; }
  echo "SEED production's configuration rows in this run's own copy $WORK, set by the base build (sql/live/production_settings.sql; configuration only): $seeded"
else
  echo "NOTE ZRR_BASE=empty: the base is an empty database, not production (this script's own tests only)"
  "${P[@]}" -d postgres -c "create database \"$WORK\"" > /dev/null || { fail "base: cannot create $WORK"; result; exit 1; }
  made "$WORK"
fi

# ---- sample data (owner decision D-134), in this run's own copy only -----------------------------------------------
# Two fake businesses (SEC-4 values) with customers, bookings, messages, consent and opt-outs, loaded into $WORK, the
# database this run created (checked by its oid), never into a template, a shared database or production (QA-1, BIZ-9).
# Every row of those businesses is recorded (every table with id and business_id, and their businesses rows); after
# each apply and each rollback every recorded row must still exist with every value it had: a lost row, a lost column
# or a changed value is a failure (DB-4, DB-5). Removed at the end: the copy is dropped, and the run fails if any of its
# databases is left.
SAMPLE_IDS=""
data_rows() { # out: table, id and the row as JSON, for every row of the sample businesses in the recorded tables
  local q t; q=""
  for t in $(cut -f1 "$TMP/sample_tables"); do
    if [ "$("${P[@]}" -d "$WORK" -c "select to_regclass('$t') is not null")" = t ]; then
      if [ "$t" = public.businesses ]; then w="t.id::text in ($SAMPLE_IDS)"; else w="t.business_id::text in ($SAMPLE_IDS)"; fi
      q="${q:+$q union all }select '$t', t.id::text, to_jsonb(t)::text from $t t where $w"
    fi
  done
  "${READ[@]}" -d "$WORK" -F $'\t' -c "${q:-select null limit 0}" > "$1" 2> "$1.err" \
    || { fail "sample data: could not read it back: $(head -1 "$1.err")"; result; exit 1; }
}
data_check() { # step label: compares the sample rows with the ones recorded at load; prints problems not seen before
  [ -n "$SAMPLE_IDS" ] || return 0
  data_rows "$TMP/data_now"
  python3 -I - "$TMP/data_ref" "$TMP/data_now" > "$TMP/data_problems" <<'PY'
import sys, json
def load(p):
    d = {}
    for line in open(p):
        line = line.rstrip('\n')
        if not line: continue
        t, i, j = line.split('\t', 2); d[(t, i)] = json.loads(j)
    return d
ref, now = load(sys.argv[1]), load(sys.argv[2])
for (t, i), row in sorted(ref.items()):
    cur = now.get((t, i))
    if cur is None: print(f"lost|{t} {i}"); continue
    for k, v in sorted(row.items()):
        if k not in cur: print(f"lost|{t} {i} column {k}")
        elif cur[k] != v: print(f"changed|{t} {i} {k}")
PY
  sort -u "$TMP/data_problems" -o "$TMP/data_problems"
  comm -23 "$TMP/data_problems" "$TMP/data_known" > "$TMP/data_new"
  if [ -s "$TMP/data_new" ]; then
    grep -q '^lost|' "$TMP/data_new" && what=lost || what=changed
    fail "$1 $what sample data ($(wc -l < "$TMP/data_new") items):"; sed -e 's/^[a-z]*|/    /' "$TMP/data_new" | head -8
    sort -u "$TMP/data_known" "$TMP/data_problems" -o "$TMP/data_known"
  elif [ -s "$TMP/data_known" ]; then pass "$1: sample data: nothing more lost or changed (earlier problems are reported above)"
  else pass "$1: sample data kept"; fi
}
: > "$TMP/data_known"
if [ -z "$SAMPLE" ]; then echo "SAMPLE not loaded: the empty base has no business tables (this script's own tests)"
elif [ "$(dboid "$WORK")" != "${OIDS[$WORK]:-x}" ]; then fail "sample data: $WORK is not the database this run created; nothing loaded"; result; exit 1
else
  SAMPLE_IDS=$(sed -n 's/^-- sample businesses: //p' "$SAMPLE" | head -1 | tr -s ' ' '\n' | grep -E '^[0-9a-f-]{36}$' | sed "s/.*/'&'/" | paste -sd,)
  [ -n "$SAMPLE_IDS" ] || { fail "sample data: $SAMPLE names no sample businesses"; result; exit 1; }
  SAMPLE_LOADED=1
  "${P[@]}" -d "$WORK" -f "$SAMPLE" > "$TMP/sample.log" 2>&1 || { fail "sample data: could not load: $(grep -m1 ERROR "$TMP/sample.log")"; result; exit 1; }
  "${P[@]}" -d "$WORK" -F $'\t' -c "select c.table_schema || '.' || c.table_name from information_schema.columns c
      join information_schema.tables x on x.table_schema = c.table_schema and x.table_name = c.table_name and x.table_type = 'BASE TABLE'
     where c.table_schema not in ('pg_catalog', 'information_schema') and c.column_name = 'business_id'
       and exists (select 1 from information_schema.columns i where i.table_schema = c.table_schema and i.table_name = c.table_name and i.column_name = 'id')
     union select 'public.businesses' where to_regclass('public.businesses') is not null order by 1" > "$TMP/sample_tables"
  data_rows "$TMP/data_ref"
  # the seed must have loaded what it names (CodeAnt on #695): every sample business, and at least the rows per table
  # its "-- sample rows:" line promises; otherwise a removed insert would quietly shrink what every later check compares
  short=$(for b in $(echo "$SAMPLE_IDS" | tr -d "'" | tr ',' ' '); do
            grep -qP "^public\.businesses\t$b\t" "$TMP/data_ref" || echo "business $b"; done
          for tn in $(sed -n 's/^-- sample rows: //p' "$SAMPLE" | head -1); do
            t=${tn%%=*}; want=${tn#*=}; got=$(cut -f1 "$TMP/data_ref" | grep -cxF "$t")
            [ "$got" -ge "$want" ] 2> /dev/null || echo "$t: $got of $want rows"; done
          # and every row its "-- sample row ids:" line names, by table and id (CodeAnt on #695): a count alone passes
          # when another row takes the place of a missing one
          for ti in $(sed -n 's/^-- sample row ids: //p' "$SAMPLE" | head -1); do
            t=${ti%%=*}; i=${ti#*=}; [[ "$t" =~ ^[a-z_]+\.[a-z_]+$ && "$i" =~ ^[0-9a-f-]{36}$ ]] || { echo "bad entry $ti"; continue; }
            grep -qP "^\Q$t\E\t$i\t" "$TMP/data_ref" || echo "$t row $i"; done)
  grep -q '^-- sample rows: ' "$SAMPLE" || short="$short no \"-- sample rows:\" line"
  grep -q '^-- sample row ids: ' "$SAMPLE" || short="$short no \"-- sample row ids:\" line"
  [ -z "$short" ] || { fail "sample data: the seed did not load what it names: $(echo $short)"; result; exit 1; }
  echo "SAMPLE loaded: $(echo "$SAMPLE_IDS" | tr ',' '\n' | wc -l) businesses, $(wc -l < "$TMP/data_ref") rows in $(cut -f1 "$TMP/data_ref" | sort -u | wc -l) tables of this run's own copy $WORK (fake values, SEC-4; removed with the copy at the end)"
fi

# ---- helpers -------------------------------------------------------------------------------------------------------
# a migration as production gets it: its own transaction, read committed, stop at the first error, no ~/.psqlrc.
# psql -f wraps nothing in a transaction (and -1 can't wrap a file that has its own begin/commit), so the file must be
# one transaction itself (CodeAnt P2 on #284): one outer begin ... commit, no other transaction statement and no psql
# command, read the way sql/rollback/run.sh reads a rollback (sql/rollback/validate.py, which skips comments, quoted
# text and dollar-quoted bodies; one implementation for both, ARC-7). The loop below refuses any other file unapplied,
# and checks that a failed apply left nothing behind, which catches what no reading can see (a second connection)
one_transaction() { # file: exits 0 when the file is one transaction as above; the refusal goes to stderr
  python3 "$REPO/sql/rollback/validate.py" --migration "$1"
}
apply_file() { # file log
  PGOPTIONS='-c default_transaction_isolation=read\ committed' "${P[@]}" -d "$WORK" -f "$1" > "$2" 2>&1
}
rollback_file() { # file log
  PGOPTIONS='-c default_transaction_isolation=read\ committed' "$REPO/sql/rollback/run.sh" "$1" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$WORK" -q > "$2" 2>&1
}
err() { local e; e=$(grep -m1 -E 'ERROR|FATAL|refused' "$1" | sed -E 's/^psql:[^:]*:([0-9]+): /line \1: /'); echo "${e:-no error text (exit code only)}"; }
# rows() out: one line per table, and per populated materialized view (CodeAnt P2 on #284): its number of rows and an md5 of its rows (CodeAnt P1 on #284: a run that changes
# values, not only one that adds or removes rows, is seen). The rows are read in the order of their text, so the md5
# never depends on how they are stored. Volatile columns are left out, by this allow-list only: identity columns, and
# columns whose default is a clock (now(), current_timestamp, clock_timestamp(), statement_timestamp(),
# transaction_timestamp(), localtimestamp), a random id (gen_random_uuid(), uuid_generate_v1/v4()) or a sequence
# (nextval()): a second apply after the rollback writes new values there by design. One column by name: vault.secrets
# .secret (a migration that makes a secret generates a new random one on every apply, and a secret's value is never
# compared or printed, NN-2). Every other column counts.
# rows out strict: every column, none left out (CodeAnt P2 on #284). Used only to find what a FAILED file left behind:
# a failed file must leave nothing at all, so a change it made only to an updated_at, an identity or a secret is residue
# too. The allow-list above is for the idempotency comparisons only, where a rerun writes new values there by design.
# A secret's value is still never printed: only an md5 over the whole table is.
KEEP_COLS="a.attidentity = ''
                          and (n.nspname, c.relname, a.attname) not in (('vault', 'secrets', 'secret'))
                          and coalesce(pg_get_expr(d.adbin, d.adrelid), '') !~* '(now\(\)|current_timestamp|clock_timestamp|statement_timestamp|transaction_timestamp|localtimestamp|gen_random_uuid|uuid_generate_v[14]|nextval\()'"
tables_cte() { # keep [column expression]: every table and populated materialized view, with the columns the keep
  # condition leaves in (each as the expression, by default its plain name)
  echo "with t as (
      select n.nspname, c.relname, c.oid,
             coalesce((select string_agg(${2:-quote_ident(a.attname)}, ', ' order by a.attnum)
                         from pg_attribute a left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
                        where a.attrelid = c.oid and a.attnum > 0 and not a.attisdropped and $1),
                      'null::text as none') cols
        from pg_class c join pg_namespace n on n.oid = c.relnamespace
       where (c.relkind in ('r', 'p') or (c.relkind = 'm' and c.relispopulated)) and n.nspname !~ '^pg_' and n.nspname <> 'information_schema')"
}
rows() {
  local keep=$KEEP_COLS
  [ "${2:-}" = strict ] && keep=true
  "${READ[@]}" -d "$WORK" -c "$(tables_cte "$keep")
    select nspname || '.' || relname || '|' || (xpath('/row/c/text()', x))[1]::text || '|' || (xpath('/row/m/text()', x))[1]::text
      from t, lateral query_to_xml(format('select count(*) as c, md5(coalesce(string_agg(r::text, chr(10) order by r::text), '''')) as m from (select %s from %I.%I) r', cols, nspname, relname), false, true, '') x
    union all
    -- each sequence's whole state (CodeAnt P2s on #284), read from the sequence itself: its last value and is_called. A
    -- run that takes a value moves it, so a file that uses up a sequence value on every run is not safe to run twice
    -- (DB-2); so is one that changes only is_called (setval(s, 1, true) against setval(s, 1, false)) or the value a not
    -- yet called sequence hands out next (pg_sequences shows null for both while is_called is false). The same line
    -- form as a table's, so the row count comparisons read it too: seq:<name>|<position>|<last value>:<is_called>, the
    -- position being how far it has moved (its last value, less one step while it hasn't handed that value out yet)
    select 'seq:' || s.schemaname || '.' || s.sequencename || '|' || (v.lv - case when v.called then 0 else s.increment_by end)::text || '|' || v.lv || ':' || v.called
      from pg_sequences s,
           lateral (select (xpath('/row/lv/text()', x))[1]::text::bigint as lv, (xpath('/row/called/text()', x))[1]::text::boolean as called
                      from query_to_xml(format('select last_value as lv, is_called as called from %I.%I', s.schemaname, s.sequencename), false, true, '') x) v
     where s.schemaname !~ '^pg_' and s.schemaname <> 'information_schema'
     order by 1" > "$1" 2> "$1.err" \
    || { fail "row counts: the query failed, nothing can be compared: $(head -1 "$1.err")"; result; exit 1; }
}
# rowsums() out [from to]: one line per row of every table, <table>|<md5 of the row>, over the same columns as rows()
# (volatile ones left out), sorted. Used only by explained(), below. Only md5s: no value is ever printed (NN-2). With an
# apply's clock window (from to, read from the server's clock just before and just after that apply), a timestamp value
# inside the window counts as "apply clock": a time the apply itself wrote (published_at = now()), not its value
rowsums() {
  local expr=""
  [ -n "${3:-}" ] && expr="case when a.atttypid in ('timestamptz'::regtype, 'timestamp'::regtype)
      then format('case when %1\$I::timestamptz between %2\$L::timestamptz and %3\$L::timestamptz then ''apply clock'' else %1\$I::text end as %1\$I', a.attname, '$2', '$3')
      else quote_ident(a.attname) end"
  { tables_cte "$KEEP_COLS" "$expr"
    echo "select format('select %L || ''|'' || md5(r::text) from (select %s from %I.%I) r', nspname || '.' || relname, cols, nspname, relname) from t"
    echo '\gexec'; } | "${READ[@]}" -d "$WORK" -f - 2> "$1.err" | sort > "$1"
  [ "${PIPESTATUS[1]}" = 0 ] || { fail "row sums: the query failed, nothing can be compared: $(head -1 "$1.err")"; result; exit 1; }
}
clock() { # var: the server's clock now, into var
  local c; c=$("${P[@]}" -d "$WORK" -c "select clock_timestamp()") && [ -n "$c" ] && { printf -v "$1" '%s' "$c"; return 0; }
  fail "clock: the server's time could not be read, nothing can be compared"; result; exit 1
}
snap() { # out
  "${P[@]}" -d "$WORK" -f "$HERE/schema.sql" > "$1" 2> "$1.err" && [ -s "$1" ] && return 0
  fail "snapshot: the schema query failed, nothing can be compared: $(head -1 "$1.err")"; result; exit 1
}
rowdelta() { # before1 after1 before2 after2: per table, rows the first apply added (after1 - before1) against the second's
  awk -F'|' 'FILENAME == ARGV[1] { b1[$1] = $2; t[$1] = 1; next } FILENAME == ARGV[2] { a1[$1] = $2; t[$1] = 1; next }
             FILENAME == ARGV[3] { b2[$1] = $2; t[$1] = 1; next } { a2[$1] = $2; t[$1] = 1 }
             END { n = 0; for (k in t) { d1 = a1[k] - b1[k]; d2 = a2[k] - b2[k]; if (d1 != d2) { printf "    %s|%+d|%+d\n", k, d1, d2; n++ } }
                   exit (n > 0 ? 0 : 1) }' "$1" "$2" "$3" "$4"
}
valdiff() { # start applied end again: tables the rollbacks restored exactly (same count and md5 at the end as at the
  # start, or absent both times) must hold the very same rows after the second apply as after the first
  awk -F'|' 'FILENAME == ARGV[1] { s[$1] = $2 "|" $3; t[$1] = 1; next } FILENAME == ARGV[2] { a1[$1] = $2 "|" $3; t[$1] = 1; next }
             FILENAME == ARGV[3] { e[$1] = $2 "|" $3; t[$1] = 1; next } { a2[$1] = $2 "|" $3; t[$1] = 1 }
             END { n = 0; for (k in t) if (s[k] == e[k] && a1[k] != a2[k]) { printf "    %s\n", k; n++ }
                   exit (n > 0 ? 0 : 1) }' "$1" "$2" "$3" "$4"
}
# explained() startrows endrows startsums endsums appliedclock againclock findings: the findings of rowdelta and valdiff
# (one "    <table>..." line each) that are explained exactly, one "<table>|<why>|<rows more>|<rows fewer>" line each.
# The second apply does not start from the first's data, nor at the first's time:
# - clock: an apply that writes the time (published_at = now(), on a row the rollback restores) writes another time
#   on the second apply. Explained when the table's rows after the two applies are the same once every timestamp
#   inside that apply's own clock window counts as "apply clock" (appliedclock, againclock: rowsums with each window).
# - copy: the rollbacks (an audited rollback writes its audit row) and this run's SEED rows (the fake owner admin, and
#   its audit rows) are there before the second apply and were not before the first. A table the apply makes by copying
#   another (zella_partition_monthly_1 renames audit_logs to audit_logs_pre_partition and copies its rows into the new
#   monthly partitions) then holds those rows as well. Explained only when the table was absent before the first apply
#   and after the rollbacks (the apply made it and the rollback dropped it, so every row in it is the apply's), every
#   row it holds after the second apply and not after the first is identical (same columns as compared, md5) to a row
#   that appeared between the two starts (in any table), and every row it held after the first apply and not after the
#   second is identical to one that went away between them.
# A sequence's state is never explained. Any other row or value is not explained and still fails
explained() {
  python3 - "$@" <<'PY2'
import sys
from collections import Counter
def tables(p): return {l.split('|', 1)[0] for l in open(p) if l.strip()}
def sums(p):
    d = {}
    for l in open(p):
        l = l.rstrip('\n')
        if l: t, m = l.rsplit('|', 1); d.setdefault(t, Counter())[m] += 1
    return d
st, en = tables(sys.argv[1]), tables(sys.argv[2])
s, e, a1, a2 = (sums(p) for p in sys.argv[3:7])
came, went = Counter(), Counter()
for t in set(s) | set(e):
    came += e.get(t, Counter()) - s.get(t, Counter()); went += s.get(t, Counter()) - e.get(t, Counter())
seen = set()
for l in open(sys.argv[7]):
    t = l.strip().split('|', 1)[0]
    if not t or t.startswith('seq:') or t in seen: continue   # a sequence's state is never explained
    seen.add(t)
    x1, x2 = a1.get(t, Counter()), a2.get(t, Counter())
    more, fewer = x2 - x1, x1 - x2
    if not more and not fewer: print('%s|clock|0|0' % t)
    elif t not in st and t not in en and not (more - came) and not (fewer - went):
        print('%s|copy|%d|%d' % (t, sum(more.values()), sum(fewer.values())))
PY2
}
upto8() { head -8 "$1"; local n; n=$(wc -l < "$1"); [ "$n" -gt 8 ] && echo "    ... $((n - 8)) more"; return 0; }
differs() { # expected actual: prints up to 8 differing items, "-" only in the expected state, "+" only now
  diff "$1" "$2" | grep -E '^[<>] ' | sed -e 's/^< /    - /' -e 's/^> /    + /' | cut -c1-240 > "$TMP/d"
  [ -s "$TMP/d" ] || return 1
  head -20 "$TMP/d"; local n; n=$(wc -l < "$TMP/d"); [ "$n" -gt 20 ] && echo "    ... $((n - 20)) more"
  return 0
}

# ---- security suite on the base ------------------------------------------------------------------------------------
# tests/security/run.sh is written for sql/baseline plus its own MIGRATIONS list, not for production's state, so some of
# its tests can fail on production itself. It runs on the base first; a test fails the rehearsal only when it passes on
# the base and fails once the pending files are applied. Tests that already fail on the base are listed, never hidden.
SUITE=${ZRR_SECURITY_SUITE:-$REPO/tests/security/run.sh}   # another suite only for this script's own tests
security() { # out [where]: the suite on copies of $WORK; the failing test names go to out.failed. A suite that exits
  # with an error and no FAIL line (its isolation guard refused, it could not copy, ...) gave no result: that is a failure
  # of its own, never an empty list that would let the rehearsal pass (out.noresult)
  local rc
  ZSEC_FROM="$WORK" ZSEC_PREFIX="$SPREFIX" "$SUITE" > "$1" 2>&1; rc=$?
  # a test's failure is "FAIL <test>: ..." or "FAIL <test> concurrency"; any other FAIL line is the suite itself failing
  # (its cleanup, a second run of its own migrations, ...): a failure of its own on every run, never a test name to
  # compare with the base, where failing on both runs would read as "already fails on production" (CodeAnt P2 on #284).
  # Copy and restore lines are handled below
  grep -E '^FAIL [a-z0-9_]+(: | concurrency$)' "$1" | grep -vE '^FAIL cleanup: ' | sed -E 's/^FAIL ([a-z0-9_]+).*/\1/' | sort -u > "$1.failed"
  rm -f "$1.noresult"
  local runner
  runner=$(grep -E '^FAIL ' "$1" | grep -vE '^FAIL (restore for |copy [^ ]+ for )' | grep -E '^FAIL cleanup: |^FAIL ' \
           | while IFS= read -r l; do
               if [[ "$l" =~ ^FAIL\ cleanup:\  ]] || ! [[ "$l" =~ ^FAIL\ [a-z0-9_]+(:\ |\ concurrency$) ]]; then echo "$l"; fi
             done)
  printf '%s' "$runner" > "$1.runner"
  while IFS= read -r l; do [ -n "$l" ] && fail "security suite on $2: the suite itself failed: ${l#FAIL }"; done <<< "$runner"
  # a test whose database could not be copied or restored never ran: a harness error that fails the rehearsal with
  # nothing compared (the tenant specialist's advisory on #284), never a name in the failed list (failing on the base
  # too, it would read as "already fails on production"), and never a result
  local nr
  nr=$(grep -E '^FAIL (copy [^ ]+ for |restore for )' "$1" | sed -E 's/^FAIL (restore for |copy [^ ]+ for )([a-z0-9_]+).*/\2/' | sort -u)
  for t in $nr; do fail "security suite on $2: $t did not run (its database copy failed)"; done
  if [ -n "$nr" ]; then
    grep -vxF -f <(printf '%s\n' $nr) "$1.failed" > "$1.failed.tmp"; mv "$1.failed.tmp" "$1.failed"
    echo "no result: the setup of $(echo $nr | sed 's/ /, /g') failed (copy or restore), a harness error; nothing is compared" > "$1.noresult"
    fail "security suite on $2: $(cat "$1.noresult")"
  fi
  # a suite refused part way (its guard, a name, the server) stopped before its last test, even after earlier PASS and
  # FAIL lines: its result is incomplete, a failure of its own, never a list of failures to compare (CodeAnt P1 on #284)
  if [ -f "$1.noresult" ]; then :   # reported above
  elif grep -q '^REFUSED' "$1" && grep -q -E '^(PASS|FAIL) ' "$1"; then
    echo "refused part way: $(grep -m1 '^REFUSED' "$1"); the tests after it never ran" > "$1.noresult"
    fail "security suite on $2: $(cat "$1.noresult")"
  elif [ $rc -ne 0 ] && [ ! -s "$1.failed" ] && [ -z "$nr" ] && [ -z "$runner" ]; then
    echo "no result (exit $rc): $(grep -m1 -E 'REFUSED|ERROR|FATAL|could not' "$1" || head -1 "$1")" > "$1.noresult"
    fail "security suite on $2: $(cat "$1.noresult")"
  fi
  # exit 0 is a result only when at least one test ran and passed (CodeAnt on #284): a suite that ran nothing proves nothing
  if [ $rc -eq 0 ] && ! grep -q '^PASS ' "$1"; then
    echo "no result (exit 0): the suite ran no test" > "$1.noresult"
    fail "security suite on $2: $(cat "$1.noresult")"
  fi
  # a result needs the suite's completion marker, counting every test beside it (CodeAnt P2 on #284): a suite that
  # printed a FAIL and then stopped (no marker), or went through fewer tests than it holds, gave no result to compare
  if [ ! -f "$1.noresult" ]; then
    local want mark
    want=$(ls "$(dirname "$SUITE")"/*_test.sql 2> /dev/null | wc -l)
    mark=$(grep -E '^SECURITY SUITE COMPLETE: ran=[0-9]+ of=[0-9]+$' "$1" | tail -1)
    if [ -z "$mark" ]; then
      echo "no result (exit $rc): the suite printed no completion marker, so it stopped part way" > "$1.noresult"
      fail "security suite on $2: $(cat "$1.noresult")"
    elif [ "$mark" != "SECURITY SUITE COMPLETE: ran=$want of=$want" ]; then
      echo "no result (exit $rc): the suite's completion marker ($mark) does not count its $want tests" > "$1.noresult"
      fail "security suite on $2: $(cat "$1.noresult")"
    fi
  fi
}
[ "$SECURITY" = 1 ] && security "$TMP/security_base" "the base"

# ---- apply, each file twice ---------------------------------------------------------------------------------------
snap "$TMP/start"; rows "$TMP/startrows"; rowsums "$TMP/startsums"
STOPPED=""; clock W1A
for n in "${ORDERED[@]}"; do
  if [ -n "${SKIP_REASON[$n]:-}" ]; then echo "SKIP $n: ${SKIP_REASON[$n]}"; SKIPPED+=("$n: ${SKIP_REASON[$n]}"); continue; fi
  if [ -n "$STOPPED" ]; then echo "NOT RUN $n: apply (stopped after $STOPPED failed$([ -f "$TMP/partial" ] && echo ", leaving changes behind" || echo "; --keep-going applies the rest"))"; continue; fi
  f="$SQL/$n.sql"
  if ! one_transaction "$f" 2> "$TMP/tx.$n"; then
    fail "$n: apply: not one transaction ($(head -1 "$TMP/tx.$n")), so an error part way would leave its earlier statements committed; not applied"
    [ $KEEP_GOING = 1 ] || STOPPED=$n
    continue
  fi
  # one schema change at a time (CodeAnt P2 on #288): the file and its rollback take a shared schema lock right after
  # BEGIN, before anything that reads or changes the schema (sql/rollback/validate.py --lock: the lock statement itself,
  # never a mention of it). A file without it is a named finding; the rehearsal still applies it, so its other results
  # are seen too
  for lf in "$f" "$SQL/rollback/${n}_rollback.sql"; do
    [ -f "$lf" ] || continue
    if ! python3 "$REPO/sql/rollback/validate.py" --lock "$lf" 2> "$TMP/lock.$n" > /dev/null; then
      lockfind "$n" "$([ "$lf" = "$f" ] && echo apply || echo rollback)" "$(head -1 "$TMP/lock.$n" | sed 's/^refused: //' | cut -c1-160)"
    fi
  done
  snap "$TMP/before.$n"; rows "$TMP/beforerows.$n" strict
  if ! apply_file "$f" "$TMP/apply.$n"; then
    fail "$n: apply: $(err "$TMP/apply.$n")"
    # a failed file must leave nothing: anything it left is reported, and nothing more is applied even with --keep-going
    # (the state is no longer production's plus the files). Its items are known, so a file rolled back later is not
    # blamed for them
    snap "$TMP/failed.$n"; rows "$TMP/failedrows.$n" strict
    if differs "$TMP/before.$n" "$TMP/failed.$n" > "$TMP/dd" || differs "$TMP/beforerows.$n" "$TMP/failedrows.$n" >> "$TMP/dd"; then
      fail "$n: the failed apply left changes behind (a statement committed before the error):"; cat "$TMP/dd"
      diff "$TMP/before.$n" "$TMP/failed.$n" | grep -E '^[<>] ' >> "$TMP/partial"
      STOPPED=$n; continue
    fi
    [ $KEEP_GOING = 1 ] || STOPPED=$n
    continue
  fi
  pass "$n: apply"
  APPLIED+=("$n")
  data_check "$n: apply"
  snap "$TMP/after.$n"; rows "$TMP/rows.$n"
  if ! apply_file "$f" "$TMP/apply2.$n"; then fail "$n: second run (DB-2): $(err "$TMP/apply2.$n")"
  else
    snap "$TMP/after2.$n"; rows "$TMP/rows2.$n"
    if differs "$TMP/after.$n" "$TMP/after2.$n" > "$TMP/dd"; then fail "$n: second run (DB-2) changed the schema:"; cat "$TMP/dd"
    elif differs "$TMP/rows.$n" "$TMP/rows2.$n" > "$TMP/dd"; then fail "$n: second run (DB-2) changed the rows:"; cat "$TMP/dd"
    else pass "$n: second run (DB-2)"; fi
    data_check "$n: second run (DB-2)"
  fi
done
clock W1B; snap "$TMP/applied"; rows "$TMP/appliedrows"; rowsums "$TMP/appliedclock" "$W1A" "$W1B"

# ---- security suite on the result ---------------------------------------------------------------------------------
if [ "$SECURITY" != 1 ]; then echo "NOT RUN security suite (ZRR_SECURITY=0)"
elif [ -n "$STOPPED" ]; then echo "NOT RUN security suite on the result (the applies stopped at $STOPPED; --keep-going runs it on what applied)"
elif [ -f "$TMP/security_base.noresult" ]; then echo "NOT RUN security suite on the result (it gave no result on the base)"
else
  security "$TMP/security_after" "the result"
  sec_pass=$(grep -c '^PASS' "$TMP/security_after")
  pre=$(tr '\n' ' ' < "$TMP/security_base.failed")
  [ -n "$pre" ] && echo "NOTE security suite: these tests already fail on production's own state, before any pending file: $pre"
  new=$(comm -13 "$TMP/security_base.failed" "$TMP/security_after.failed")
  for t in $new; do
    fail "security suite: $t passes on production but fails after the pending files: $(grep -m1 -E "^FAIL (restore for |copy [^ ]+ for )?$t" "$TMP/security_after" | sed -E 's/^FAIL [a-z0-9_ ]+: //; s/psql:[^ ]*\/tests\/security\///' | cut -c1-200)"
  done
  fixed=$(comm -23 "$TMP/security_base.failed" "$TMP/security_after.failed" | tr '\n' ' ')
  [ -n "$fixed" ] && echo "NOTE security suite: these tests fail on production and pass after the pending files: $fixed"
  [ -z "$new" ] && [ ! -f "$TMP/security_after.noresult" ] && [ ! -s "$TMP/security_after.runner" ] && pass "security suite on the result: $sec_pass checks passed, no test fails that passes on production"
fi

# ---- one fake owner admin, in this run's own copy only --------------------------------------------------------------
# The copy is schema only, so no admin holds the owner role, and a rollback that refuses without one on purpose (as
# sql/zella_partner_equal_owner.sql's does, ROLLBACK_NO_OWNER_ROLE) could never run. Before the rollbacks the rehearsal
# adds one admin with obviously fake values (SEC-4) to $WORK, the database this run created (checked by its oid), and
# never anywhere else. It says so every run. Data only: the schema snapshots don't see it.
OWNER_ID=00000000-0000-4000-8000-00000000f00d; OWNER_EMAIL=rehearsal-owner@example.com
ours; own=$?
if [ $own = 2 ]; then echo "NOTE owner admin: nothing added (the OID of $WORK could not be read)"
elif [ $own = 1 ]; then fail "owner admin: $WORK is not the database this run created; nothing added"
else
  seeded=$("${P[@]}" -d "$WORK" -c "do \$\$ begin
      if to_regclass('public.platform_admins') is null then raise notice 'ZRR_SEED none'; return; end if;
      if exists (select 1 from public.platform_admins where role = 'zella_owner' and is_active) then raise notice 'ZRR_SEED has'; return; end if;
      if to_regclass('auth.users') is not null then
        -- an invited account that has never signed in, which production accepts as a new admin without a verified
        -- identity (ADMIN_EMAIL_NOT_CONFIRMED, sql/zella_review_sql_fixes.sql); its email confirmed for the older rule
        insert into auth.users (id, email, email_confirmed_at, invited_at, last_sign_in_at)
        values ('$OWNER_ID', '$OWNER_EMAIL', now(), now(), null) on conflict do nothing;
      end if;
      insert into public.platform_admins (user_id, role, is_active) values ('$OWNER_ID', 'zella_owner', true);
      raise notice 'ZRR_SEED added';
    end \$\$" 2>&1)
  case "$seeded" in
    *"ZRR_SEED added"*) echo "SEED one fake owner admin ($OWNER_EMAIL, role zella_owner) in this run's own copy $WORK, so a rollback that needs an owner admin can run (SEC-4: fake values; data only)" ;;
    *"ZRR_SEED none"*) echo "SEED not needed: this run's copy has no platform_admins table" ;;
    *"ZRR_SEED has"*) echo "SEED not needed: this run's copy already has an active owner admin" ;;
    *) fail "owner admin: could not be added to $WORK: $(echo "$seeded" | grep -m1 ERROR)" ;;
  esac
fi

# ---- rollback, newest first ---------------------------------------------------------------------------------------
: > "$TMP/known"   # items a rollback already left behind, so an earlier file is not blamed for them again
[ -f "$TMP/partial" ] && sort -u "$TMP/partial" -o "$TMP/known"   # and what a failed apply left (reported above)
# what a rollback keeps on purpose, declared in the order file ("keeps:", with its reason; DB-4: a rollback never deletes
# data): a table (with its columns, constraints, indexes, policies, its enabled triggers, its foreign keys' enabled
# internal triggers on either table, the comments on it and its parts, and the sequences it owns) or one column (with
# its comment). A kept item the file's apply created is expected exactly as that apply left it; a kept item that existed
# before the apply (a table or column already there) is expected exactly as it was before the apply, except for the
# declared renames and only the lines those renames touch (the coordinator's ruling on #284, after the tenant
# specialist's probe G: keeping a table never lets its rollback leave row security off, a grant, or a policy the apply
# added; QA-5, DB-4, SEC-8). A kept item the rollback changed is reported, public schema. Only those items are left out
# of the plain comparisons, and each is reported (KEPT); everything else must be exact. A file's keeps apply to its own
# rollback's comparison only (CodeAnt P2 on #284: a newer file's keep never hides an older file's leftover); the items
# it did keep then go to the known items, so an older file is not blamed for them, and the whole-run comparison uses
# every file's keeps ($TMP/keep_strip, $TMP/keep_touched)
: > "$TMP/keep_strip"; : > "$TMP/keep_touched"
add_keeps() { # file: its patterns to $TMP/keep_pat.<file>, those of items that existed before its apply also to
  # $TMP/keep_pre.<file>, and what the whole-run comparison leaves out to $TMP/keep_strip
  local o t c pre m; KI_BAD=()
  : > "$TMP/keep_pat.$1"; : > "$TMP/keep_pre.$1"
  for o in ${KEEPS[$1]//,/ }; do
    if [[ "$o" == @* ]]; then   # a declared kept index: only its own definition and comment lines; it must be the apply's
      t=${o#@}; pre=0
      if ! grep -q "^i|public\.$t|" "$TMP/after.$1"; then KI_BAD+=("$1: declared kept index $t was not made by the apply")
      elif grep -q "^i|public\.$t|" "$TMP/before.$1"; then KI_BAD+=("$1: declared kept index $t existed before the apply, so it is not the apply's to keep"); fi
      printf '%s\n' "^> i\|public\.$t\|" "^> m\|index (public\.)?$t\|"
    elif [[ "$o" == *.* ]]; then t=${o%%.*}; c=${o#*.}; grep -q "^c|public\.$t\.$c|" "$TMP/before.$1" && pre=1 || pre=0
      printf '%s\n' "^> c\|public\.$t\.$c\|" "^> m\|column $c of table (public\.)?$t\|"
    else t=$o; grep -q "^r|public\.$t|" "$TMP/before.$1" && pre=1 || pre=0
      printf '%s\n' "^> r\|public\.$t\|" "^> c\|public\.$t\." "^> k\|(public\.)?$t\." \
      "^> i\|.* ON public\.$t USING " "^> p\|public\.$t\." "^> t\|(public\.)?$t\..*\|O$" \
      "^> r\|[^|]*\|S\|.*\|owned_by=(public\.)?$t\.[^|]*$" "^> s\|.*\|owned_by=(public\.)?$t\.[^|]*$" \
      "^> T\|(public\.)?$t\|.*\|O$" "^> T\|[^|]*\|(public\.)?$t\..*\|O$" \
      "^> m\|table (public\.)?$t\|" "^> m\|[a-z]+ .* (of|on) table (public\.)?$t\|"
    fi > "$TMP/kp"
    cat "$TMP/kp" >> "$TMP/keep_pat.$1"; [ $pre = 1 ] && { cat "$TMP/kp" >> "$TMP/keep_pre.$1"; echo "$o"; }
  done > "$TMP/keep_pre_names"
  for m in "${KI_BAD[@]}"; do fail "$m"; RB_OK=0; done
  strip_of "$1" >> "$TMP/keep_strip"
  echo "KEPT $1: ${KEEPS_TEXT[$1]}; ${KEEP_REASON[$1]}"
  [ -s "$TMP/keep_pre_names" ] && echo "KEPT $1: $(paste -sd, "$TMP/keep_pre_names" | sed 's/,/, /g') existed before the apply, so expected as before it (declared renames only)"
  return 0
}
# what a plain diff leaves out for a file's keeps: a kept item the apply created, on both sides ("<" before, ">" after);
# a kept item that existed before, only its ">" lines: its "<" lines (as before the apply) stay in the diff and must be
# there after the rollback, except the exact lines a declared rename touches ($TMP/keep_touched, below). Its ">" lines
# are checked below against what is expected (the before state, renames applied)
strip_of() { grep -v -x -F -f "$TMP/keep_pre.$1" "$TMP/keep_pat.$1" | sed -e 'p' -e 's/^\^> /^< /'; cat "$TMP/keep_pre.$1"; }
touched() { # snapshot renamed patterns 1|2: the lines a declared rename changes (same line, same place in both files),
  # whose unrenamed form matches the patterns; printed as in the first file (1) or as renamed (2), with "> " in front
  python3 - "$@" <<'PY'
import re, sys
a = open(sys.argv[1]).read().splitlines(); b = open(sys.argv[2]).read().splitlines()
pats = [re.compile(p) for p in open(sys.argv[3]).read().splitlines() if p]
for x, y in zip(a, b):
    if x != y and any(p.search('> ' + x) for p in pats): print('> ' + (x if sys.argv[4] == '1' else y))
PY
}
unkept() { grep -v -E -f <(cat "$TMP/keep_strip"; echo '^$NEVER') | grep -v -x -F -f <(cat "$TMP/keep_touched"; echo '<NEVER>'); }
# renamed snapshot "t.old>new ...": the snapshot as the declared renames leave it, on every line kind that can name a
# column (the backend specialist on #284): the column's own line, its comment, the table's other columns' defaults and
# generation expressions, the kept table's index definitions, constraints, policies, triggers and extended statistics
# that name it, the sequence it owns (owned_by), and the foreign keys of any table that reference it. View and rule
# bodies are compared by md5 and can't be rewritten: a view or rule naming the column is still reported. Nothing else
# is changed, so any other difference is still reported
renamed() {
  python3 - "$1" "$2" <<'PY'
import re, sys
lines = open(sys.argv[1]).read().splitlines()
ren = [(r.split('.', 1)[0], r.split('.', 1)[1].split('>')[0], r.split('>')[1]) for r in sys.argv[2].split()]
def word(s, o, n): return re.sub(r'(?<![A-Za-z0-9_"])' + re.escape(o) + r'(?![A-Za-z0-9_"])', n, s)
def group(s, at, o, n):
    end = s.index(')', at); return s[:at] + word(s[at:end], o, n) + s[end:]
out = []
for l in lines:
    for t, o, n in ren:
        tq = r'(public\.)?' + re.escape(t)
        if l.startswith('c|public.%s.' % t):
            if l.startswith('c|public.%s.%s|' % (t, o)): l = 'c|public.%s.%s|' % (t, n) + l[len('c|public.%s.%s|' % (t, o)):]
            m = re.search(r'\|default=(.*?)\|identity=', l)   # another column's default or generation expression
            if m: l = l[:m.start(1)] + word(m.group(1), o, n) + l[m.end(1):]
        elif re.match(r'm\|column ' + re.escape(o) + r' of table ' + tq + r'\|', l): l = l.replace('m|column %s of' % o, 'm|column %s of' % n, 1)
        elif l.startswith('i|') and (' ON public.%s USING ' % t) in l:
            p = l.split('|'); p[2] = word(p[2], o, n); l = '|'.join(p)
        elif re.match(r'k\|' + tq + r'\.', l):
            p = l.split('|', 2)
            p[2] = group(p[2], p[2].index('('), o, n) if p[2].startswith('FOREIGN KEY (') else word(p[2], o, n)
            l = '|'.join(p)
        elif l.startswith('p|public.%s.' % t):
            p = l.split('|'); p[5:] = [word(x, o, n) for x in p[5:]]; l = '|'.join(p)
        elif re.match(r't\|' + tq + r'\.', l):
            p = l.split('|'); p[2] = word(p[2], o, n); l = '|'.join(p)
        elif l.startswith('z|') and re.search(r' FROM ' + tq + r'$', l.split('|')[2]):
            p = l.split('|'); p[2] = word(p[2], o, n); l = '|'.join(p)
        if l.startswith('k|'):
            m = re.search(r'REFERENCES ' + tq + r'\(', l)
            if m: l = group(l, m.end() - 1, o, n)
        l = re.sub(r'(owned_by=' + tq + r'\.)' + re.escape(o) + r'(\||$)', lambda x: x.group(1) + n + x.group(3), l)
    out.append(l)
print('\n'.join(out))
PY
}
RB_OK=1
for (( i = ${#APPLIED[@]} - 1; i >= 0; i-- )); do
  n=${APPLIED[$i]}; rb="$SQL/rollback/${n}_rollback.sql"
  # a rollback guarded by sql/zella_rollback_approvals.sql needs an owner's approval first: the fake owner admin above
  # approves it in this run's own copy, through that file's own function (data only; printed as SEED)
  if ours && [ -n "$("${P[@]}" -d "$WORK" -c "select 1 where to_regprocedure('public.zella_rollback_approve(uuid,text,text)') is not null
       and '$n' in ('zella_admin_mfa_enrollment', 'zella_platform_approvers')")" ]; then
    if "${P[@]}" -d "$WORK" -c "select public.zella_rollback_approve('$OWNER_ID', '$n', 'release rehearsal: approved in this run''s own copy')" > /dev/null 2> "$TMP/ap.$n"; then
      echo "SEED the fake owner admin approves the rollback of $n in this run's own copy (sql/zella_rollback_approvals.sql)"
    else echo "NOTE the fake owner admin could not approve the rollback of $n: $(grep -m1 ERROR "$TMP/ap.$n")"; fi
  fi
  if ! rollback_file "$rb" "$TMP/rb.$n"; then
    fail "$n: rollback: $(err "$TMP/rb.$n")"; RB_OK=0
    [ $KEEP_GOING = 1 ] && continue
    echo "NOT RUN the rollbacks of the files before $n (a rollback failed; --keep-going tries them)"; break
  fi
  snap "$TMP/rolled.$n"; rows "$TMP/rolledrows.$n"
  [ -n "${KEEPS[$n]:-}" ] && add_keeps "$n"
  diff "$TMP/before.$n" "$TMP/rolled.$n" | grep -E '^[<>] ' | sort > "$TMP/now"
  if [ -s "$TMP/keep_pat.$n" ]; then   # this file's own keeps only
    grep -E -f <(strip_of "$n") "$TMP/now" > "$TMP/kept"; grep -v -E -f <(strip_of "$n") "$TMP/now" > "$TMP/now2"; mv "$TMP/now2" "$TMP/now"
    # a kept item the apply created is kept exactly as this file's apply left it, and a kept item that existed before
    # the apply is restored exactly as it was before it (the coordinator's rulings on #284; TEN-5, TEN-8, NN-6, NN-11,
    # DB-4, QA-5, SEC-8): the kept lines after the rollback must equal those expected lines, in both directions. A kept line that differs or is new (a trigger or foreign key check off, row security off, a
    # grant added, a policy loosened) and a kept line that is gone (a column, index, policy or grant dropped) are each
    # reported. A declared rename is checked against the after-apply snapshot first: its old column must be there and
    # its new name must not (a rename onto an existing column would replace it); a rename that fails is reported and
    # not applied, and the expected lines are then the after-apply snapshot with only the valid renames applied
    rn=""
    for r in ${RENAMES[$n]:-}; do
      rt=${r%%.*}; ro=${r#*.}; ro=${ro%%>*}; rnn=${r##*>}
      if ! grep -q "^c|public\.$rt\.$ro|" "$TMP/after.$n"; then
        fail "$n: declared rename $rt.$ro -> $rnn: after the apply $rt has no column $ro"; RB_OK=0
      elif grep -q "^c|public\.$rt\.$rnn|" "$TMP/after.$n"; then
        fail "$n: declared rename $rt.$ro -> $rnn: after the apply $rt already has a column $rnn, which the rename would replace"; RB_OK=0
      else rn="$rn $r"; fi
    done
    if [ -n "$rn" ]; then renamed "$TMP/after.$n" "$rn" > "$TMP/expected.$n"
      echo "RENAMED $n:${rn//>/ -> } (declared; on a kept table that existed before the apply, the only change accepted; on one this file created, the only change to it as applied)"
    else cp "$TMP/after.$n" "$TMP/expected.$n"; fi
    # expected kept lines: an item the apply created, as applied (renames applied); an item that existed before
    # (keep_pre), exactly as before the apply with the declared renames applied, nothing taken from after the apply
    # (the coordinator's ruling on #284 after the tenant specialist's probes H_polren and H_grantren: a policy, grant or
    # index the apply added that names the renamed column is reported). The lines a rename touches, as before the
    # apply, are the only "<" lines of such an item left out of the diff; their renamed form is expected instead
    sed 's/^/> /' "$TMP/expected.$n" | grep -E -f <(grep -v -x -F -f "$TMP/keep_pre.$n" "$TMP/keep_pat.$n"; echo '^$NEVER') > "$TMP/keptE"
    : > "$TMP/keptT"
    if [ -s "$TMP/keep_pre.$n" ]; then
      if [ -n "$rn" ]; then renamed "$TMP/before.$n" "$rn" > "$TMP/beforeR.$n"; else cp "$TMP/before.$n" "$TMP/beforeR.$n"; fi
      touched "$TMP/before.$n" "$TMP/beforeR.$n" "$TMP/keep_pre.$n" 1 | sed 's/^> /< /' > "$TMP/touchedB"
      sed 's/^/> /' "$TMP/before.$n" | grep -E -f "$TMP/keep_pre.$n" | grep -v -x -F -f <(sed 's/^< /> /' "$TMP/touchedB"; echo '<NEVER>') >> "$TMP/keptE"
      touched "$TMP/before.$n" "$TMP/beforeR.$n" "$TMP/keep_pre.$n" 2 > "$TMP/keptT"
      cat "$TMP/keptT" >> "$TMP/keptE"
      grep -x -F -f <(cat "$TMP/touchedB"; echo '<NEVER>') "$TMP/now" >> "$TMP/kept"
      grep -v -x -F -f <(cat "$TMP/touchedB"; echo '<NEVER>') "$TMP/now" > "$TMP/now2"; mv "$TMP/now2" "$TMP/now"
      cat "$TMP/touchedB" >> "$TMP/keep_touched"
    fi
    sort -u "$TMP/keptE" -o "$TMP/keptE"
    sed 's/^/> /' "$TMP/rolled.$n" | grep -E -f "$TMP/keep_pat.$n" | sort -u > "$TMP/keptA"
    comm -13 "$TMP/keptE" "$TMP/keptA" > "$TMP/keptbad"                      # changed or new after the rollback
    # expected, gone after the rollback: a line of an item that existed before is already in the diff as "<" (as before
    # the apply), so only the apply's own expected lines are added here
    comm -23 "$TMP/keptE" "$TMP/keptA" > "$TMP/keptM"
    { grep -E -f <(grep -v -x -F -f "$TMP/keep_pre.$n" "$TMP/keep_pat.$n"; echo '^$NEVER') "$TMP/keptM"
      grep -x -F -f <(cat "$TMP/keptT"; echo '<NEVER>') "$TMP/keptM"; } | sort -u | sed 's/^> /! /' >> "$TMP/keptbad"
    if [ -s "$TMP/keptbad" ]; then
      grep -v -x -F -f "$TMP/keptbad" "$TMP/kept" > "$TMP/kept2"; mv "$TMP/kept2" "$TMP/kept"
      sort "$TMP/now" "$TMP/keptbad" -o "$TMP/now"
    fi
    sort -u "$TMP/known" "$TMP/kept" -o "$TMP/known"
  fi
  comm -23 "$TMP/now" "$TMP/known" | sed -e 's/^< /    - /' -e 's/^> /    + /' -e 's/^! /    missing /' | cut -c1-240 > "$TMP/d"
  if [ -s "$TMP/d" ]; then
    fail "$n: rollback not exact ($(wc -l < "$TMP/d") items; - as before the apply, + as after the rollback, missing: a kept line expected after the rollback (as applied, or for a table that existed before, as before the apply with the renames), gone):"
    head -20 "$TMP/d"; [ "$(wc -l < "$TMP/d")" -gt 20 ] && echo "    ... $(( $(wc -l < "$TMP/d") - 20 )) more"
    sort -u "$TMP/known" "$TMP/now" -o "$TMP/known"; RB_OK=0
  else pass "$n: rollback exact"; fi
  data_check "$n: rollback"
  if ! rollback_file "$rb" "$TMP/rb2.$n"; then fail "$n: second run of the rollback: $(err "$TMP/rb2.$n")"
  else
    snap "$TMP/rolled2.$n"; rows "$TMP/rolledrows2.$n"
    if differs "$TMP/rolled.$n" "$TMP/rolled2.$n" > "$TMP/dd"; then fail "$n: second run of the rollback changed the schema:"; cat "$TMP/dd"
    elif differs "$TMP/rolledrows.$n" "$TMP/rolledrows2.$n" > "$TMP/dd"; then fail "$n: second run of the rollback changed the rows:"; cat "$TMP/dd"
    else pass "$n: second run of the rollback"; fi
    data_check "$n: second run of the rollback"
  fi
done
snap "$TMP/end"; rows "$TMP/endrows"; rowsums "$TMP/endsums"
diff "$TMP/start" "$TMP/end" | grep -E '^[<>] ' | unkept | sed -e 's/^< /    - /' -e 's/^> /    + /' | cut -c1-240 > "$TMP/d"
[ -s "$TMP/keep_pat" ] && kept_note=" (except what the rollbacks keep on purpose, KEPT above)" || kept_note=""
if [ -s "$TMP/d" ]; then
  fail "schema after the rollback differs from the state before the first apply$kept_note:"; RB_OK=0
  head -20 "$TMP/d"; [ "$(wc -l < "$TMP/d")" -gt 20 ] && echo "    ... $(( $(wc -l < "$TMP/d") - 20 )) more"
else pass "schema after the rollback matches the state before the first apply$kept_note"; fi

# ---- apply again after the rollback -------------------------------------------------------------------------------
if [ $RB_OK != 1 ]; then echo "NOT RUN second apply (the rollback did not restore the start exactly)"
elif [ ${#APPLIED[@]} = 0 ]; then echo "NOT RUN second apply (nothing was applied)"
else
  again=1; clock W2A
  for n in "${APPLIED[@]}"; do
    apply_file "$SQL/$n.sql" "$TMP/again.$n" || { fail "$n: second apply (after the rollback): $(err "$TMP/again.$n")"; again=0; break; }
    data_check "$n: second apply (after the rollback)"
  done
  if [ $again = 1 ]; then
    clock W2B; snap "$TMP/again"; rows "$TMP/againrows"; rowsums "$TMP/againclock" "$W2A" "$W2B"
    rowdelta "$TMP/startrows" "$TMP/appliedrows" "$TMP/endrows" "$TMP/againrows" > "$TMP/rd"
    valdiff "$TMP/startrows" "$TMP/appliedrows" "$TMP/endrows" "$TMP/againrows" > "$TMP/vd"
    cat "$TMP/rd" "$TMP/vd" > "$TMP/rdvd"
    explained "$TMP/startrows" "$TMP/endrows" "$TMP/startsums" "$TMP/endsums" "$TMP/appliedclock" "$TMP/againclock" "$TMP/rdvd" > "$TMP/expl" \
      || { fail "second apply: the rows before it could not be compared"; : > "$TMP/expl"; }
    for f in rd vd; do   # the findings left once the explained tables are taken out
      awk -F'|' 'FILENAME == ARGV[1] { x[$1] = 1; next } { k = $1; sub(/^    /, "", k); if (!(k in x)) print }' "$TMP/expl" "$TMP/$f" > "$TMP/$f.left"
    done
    while IFS='|' read -r t why m f; do
      if [ "$why" = clock ]; then
        echo "EXPLAINED second apply: $t differs from the first apply only in times each apply wrote during its own run (its clock); nothing else differs"
      else
        echo "EXPLAINED second apply: $t (made by the apply, dropped by the rollback) holds $m rows more and $f fewer than after the first apply, each identical to a row that the rollbacks or this run's SEED wrote or removed before the second apply (the apply copies it); nothing else differs"
      fi
    done < "$TMP/expl"
    if differs "$TMP/applied" "$TMP/again" > "$TMP/dd"; then fail "second apply (after the rollback) differs from the first:"; cat "$TMP/dd"
    # the rows too, not only the schema (CodeAnt on #284): the apply after the rollback adds or removes, per table, as
    # many rows as the first apply did. Compared as changes, since the rollbacks and this run's own SEED rows (audit,
    # the fake owner admin, kept tables) are there before the second apply and were not before the first. A table the
    # apply makes as a copy of such rows is left out only where explained() shows exactly that (EXPLAINED, above)
    elif [ -s "$TMP/rd.left" ]; then
      fail "second apply (after the rollback) changed other row counts than the first (table|first apply|second apply):"; upto8 "$TMP/rd.left"
    elif [ -s "$TMP/vd.left" ]; then
      fail "second apply (after the rollback) wrote other values than the first, in tables the rollbacks restored exactly:"; upto8 "$TMP/vd.left"
    else pass "second apply (after the rollback) reproduces the first, schema, row counts and values: ${#APPLIED[@]} files"; fi
  fi
fi
# ---- removal (D-134): the copy and the sample data in it are dropped now, and nothing of this run may be left -------
if [ -n "${SAMPLE_LOADED:-}" ]; then
  for d in "${CREATED[@]}"; do dropdb_ "$d" || CLEANUP_BAD=1; done; CREATED=()
  left=$(sample_left) || left="unknown (the check failed)."
  # marked done only now (CodeAnt nitpick on #695): an INT or TERM during the drops leaves the check to finish()
  REMOVAL_CHECKED=1
  [ "$left" = . ] && pass "sample data: removed with this run's databases (none left)" || fail "sample data: databases of this run are left: ${left%.}"
fi
result
