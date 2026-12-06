#!/usr/bin/env bash
# Zella Voice release rehearsal (QA-5, DB-2, DB-3, DB-4, DB-14, NN-10): every pending migration applied and rolled back
# on an ISOLATED copy of production, in deploy order, before a release. Never production (QA-1): the isolated guard
# (tests/lib/isolated_guard.sh) checks the server before any database is made, and no Supabase tool is used.
#
#   tests/release_rehearsal/run.sh [--keep-going]
#
# Steps (each reported per file, PASS, FAIL or SKIP, with the error):
#   order     docs/admin/deploy-order.txt lists every pending file exactly once, nothing applied (sql/MANIFEST), nothing
#             from before the baseline (docs/admin/before-baseline.txt), no unknown file, each with its rollback, and
#             every skip and keep with a reason. Pending = sql/*.sql not in either list. Checked before any database
#             exists. Its format: docs/admin/deploy-order.txt's header.
#   base      a fresh database of this run: sql/baseline plus sql/MANIFEST (tests/lib/build_live.sh), whose fingerprint
#             must equal production's (sql/live/production.fingerprint)
#   apply     each file in order, in its own read committed transaction (psql -X, ON_ERROR_STOP), as production gets it
#   second run   each file again at once: it must succeed and change nothing in the schema or in any table's number of
#             rows (DB-2)
#   security  tests/security/run.sh on copies (ZSEC_FROM) of the base and of the result. The suite is written for
#             sql/baseline plus its own MIGRATIONS list, so some tests fail on production itself: those are listed
#             (NOTE); a test fails the rehearsal when it passes on the base and fails after the pending files; a run that
#             exits without a PASS line ran no test and is no result, a failure of its own
#   sample data  owner decision D-134: two fake businesses (tests/release_rehearsal/sample_data.sql) in this run's own
#             copy only; the seed must load every business and row count it names ("-- sample rows:"); after every
#             successful apply, second run, rollback, second rollback run and re-apply every row of theirs must still
#             exist with every value it had; removed with the copy at the end, and on every exit, early ones too, the
#             run fails if anything of it is left
#   owner admin  the copy has no data, so before the rollbacks one fake owner admin (rehearsal-owner@example.com, role
#             zella_owner; SEC-4) is added to this run's own database only, for a rollback that refuses without one on
#             purpose (sql/zella_partner_equal_owner.sql's); printed as SEED every run
#   rollback  newest first, each sql/rollback/<file>_rollback.sql through sql/rollback/run.sh; afterwards the schema must
#             equal the snapshot taken just before that file's apply (tests/release_rehearsal/schema.sql: functions with
#             their md5, tables, columns, constraints, indexes, policies, triggers, views, grants, scheduled jobs),
#             except only the tables or columns the order file says the rollback keeps on purpose (keeps:, shown as
#             KEPT with the reason), and of those only what the rollback leaves behind: a kept table whose row
#             security, grants or columns changed is still reported; a second run of the rollback must succeed and
#             change nothing, in the schema or in any table's number of rows. Data: besides the sample data
#             (D-134), the rehearsal compares schema (functions and relations with their owner) and, for each
#             second run, row counts; each file's own suite also tests that its rollback keeps customer rows (DB-4)
#   whole run the schema after every rollback equals the one before the first apply
#   second apply  every file applied again after the rollback; the result must equal the first apply's (DB-2)
# By default the first failing apply stops the applies (later files build on it, as in a real deploy); the files applied
# before it are still rolled back and checked. --keep-going applies the rest too, to list every failing file.
#
# Every database is this run's own: its name starts with the run id printed first (zrr<pid><random>), it must not exist
# before, and on exit (trap) only the databases this run created are dropped, each checked by its oid.
# Settings for this script's own tests (tests/release_rehearsal/test.sh) only; each is reported when used:
#   ZRR_SQL (migrations directory, default sql), ZRR_ORDER, ZRR_BEFORE_BASELINE, ZRR_MANIFEST (default $ZRR_SQL/MANIFEST),
#   ZRR_BASE=empty (an empty database instead of production's), ZRR_SECURITY=0 (security suite not run).
set -uo pipefail
export LC_ALL=C   # one sort order for sort, comm and diff
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/isolated_guard.sh"
KEEP_GOING=0
for a in "$@"; do case "$a" in --keep-going) KEEP_GOING=1;; *) echo "usage: $0 [--keep-going]" >&2; exit 2;; esac; done
SQL=${ZRR_SQL:-$REPO/sql}; ORDER=${ZRR_ORDER:-$REPO/docs/admin/deploy-order.txt}
BEFORE=${ZRR_BEFORE_BASELINE:-$REPO/docs/admin/before-baseline.txt}; MANIFEST=${ZRR_MANIFEST:-$SQL/MANIFEST}
BASE=${ZRR_BASE:-production}; SECURITY=${ZRR_SECURITY:-1}
# sample data (owner decision D-134): production's tables get tests/release_rehearsal/sample_data.sql; another file only
# for this script's own tests; the empty base gets none unless one is named
SAMPLE=${ZRR_SAMPLE:-}; [ -z "$SAMPLE" ] && [ "$BASE" = production ] && SAMPLE="$HERE/sample_data.sql"
[ "$BASE" = production ] || [ "$BASE" = empty ] || { echo "ZRR_BASE must be production or empty" >&2; exit 2; }

RID="zrr$$$(printf '%04d' $((RANDOM % 10000)))"
echo "run id: $RID"
FAILS=(); NPASS=0
pass() { echo "PASS $*"; NPASS=$((NPASS + 1)); }
fail() { echo "FAIL $*"; FAILS+=("$*"); }
result() {
  echo; echo "Summary: ${#PENDING[@]} pending, ${#SKIPPED[@]} skipped, ${#APPLIED[@]} applied, $NPASS checks passed, ${#FAILS[@]} failed"
  local s; for s in "${SKIPPED[@]}"; do echo "  skipped $s"; done
  if [ ${#FAILS[@]} = 0 ]; then echo "RESULT: PASSED"; return 0; fi
  echo "RESULT: FAILED"; for s in "${FAILS[@]}"; do echo "  $s"; done; return 1
}
PENDING=(); SKIPPED=(); APPLIED=()

# ---- order: before any database ---------------------------------------------------------------------------------
names_of() { sed -e 's/#.*//' -e 's/[[:space:]]//g' "$1" | grep -v '^$'; }   # a list file: one name per line
[ -f "$ORDER" ] || { fail "order: $ORDER does not exist"; result; exit 1; }
[ -f "$MANIFEST" ] || { fail "order: $MANIFEST does not exist"; result; exit 1; }
[ -f "$BEFORE" ] || { fail "order: $BEFORE does not exist"; result; exit 1; }
declare -A IN_MANIFEST=() IN_BEFORE=() LISTED=() SKIP_REASON=() KEEPS=() KEEPS_TEXT=() KEEP_REASON=()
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
    n=${BASH_REMATCH[1]}; KEEPS[$n]=$(echo "${BASH_REMATCH[2]}" | tr -d '[:space:]'); KEEP_REASON[$n]=${BASH_REMATCH[4]}
    KEEPS_TEXT[$n]=$(echo "${BASH_REMATCH[2]}" | sed 's/[[:space:]]*$//')
    [ -n "${KEEP_REASON[$n]}" ] || fail "order: $n: a keep needs a reason (line $lineno; '<file>  keeps: <table>[.<column>], ...; <reason>')"
  else fail "order: line $lineno is not '<file>', '<file>  skip: <reason>' or '<file>  keeps: <tables>; <reason>': $line"; continue; fi
  LISTED[$n]=$(( ${LISTED[$n]:-0} + 1 ))
  [ "${LISTED[$n]}" = 1 ] && ORDERED+=("$n")
done < "$ORDER"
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
WORK="${RID}_w"
zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$WORK" || exit 1
CREATED=(); declare -A OIDS=()
dboid() { "${P[@]}" -d postgres -c "select oid from pg_database where datname = '$1'"; }
made() { OIDS[$1]=$(dboid "$1"); CREATED+=("$1"); echo "created database $1"; }
dropdb_() { # only a database this run created, and only the very one (same oid)
  local o; o=$(dboid "$1")
  if [ -n "$o" ] && [ "$o" = "${OIDS[$1]:-x}" ]; then
    "${P[@]}" -d postgres -c "select pg_terminate_backend(pid) from pg_stat_activity where datname = '$1' and pid <> pg_backend_pid()" > /dev/null
    "${P[@]}" -d postgres -c "drop database if exists \"$1\"" > /dev/null 2>&1 && echo "dropped database $1"
  fi
}
finish() {
  local d rc=$? left
  for d in "${CREATED[@]}"; do dropdb_ "$d"; done
  # a run that loaded sample data checks that nothing of it is left on every exit, the early ones too (CodeAnt on #695)
  if [ -n "${SAMPLE_LOADED:-}" ] && [ -z "${REMOVAL_CHECKED:-}" ]; then
    left=$("${P[@]}" -d postgres -c "select coalesce(string_agg(datname, ' '), '') || '.' from pg_database where datname = '$RID' or datname like '${RID}\_%'") \
      || left="unknown (the check failed)."
    if [ "$left" = . ]; then echo "PASS sample data: removed with this run's databases (none left)"
    else echo "FAIL sample data: databases of this run are left: ${left%.}"; rc=1; fi
  fi
  # the security suite's copies carry this run's prefix (${RID}_s_) and drop themselves; any left by an interrupted test
  # is this run's own by name
  for d in $("${P[@]}" -d postgres -c "select datname from pg_database where datname like '${RID}\_s\_%'"); do
    zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$d" 2> /dev/null || continue
    "${P[@]}" -d postgres -c "drop database if exists \"$d\"" > /dev/null 2>&1 && echo "dropped database $d"
  done
  rm -rf "$TMP"
  exit $rc
}
TMP=$(mktemp -d); trap finish EXIT; trap 'exit 130' INT TERM
[ -z "$(dboid "$WORK")" ] || { echo "REFUSED: database $WORK already exists; this run only uses databases it creates" >&2; exit 1; }

if [ "$BASE" = production ]; then
  # build_live.sh builds a template of the given name; with the target equal to it, it builds just that one database
  ZPG_TEMPLATE="$WORK" "$REPO/tests/lib/build_live.sh" "$WORK" > "$TMP/base.log" 2>&1; code=$?
  [ -n "$(dboid "$WORK")" ] && made "$WORK"
  [ $code = 0 ] || { fail "base: the baseline plus MANIFEST does not build: $(grep -m1 -E 'ERROR|failed' "$TMP/base.log")"; result; exit 1; }
  mine=$("${P[@]}" -d "$WORK" -f "$REPO/sql/live/fingerprint.sql" | awk -F'|' '{print $1 " " substr($2, 1, 8)}')
  if [ "$mine" = "$(grep -v '^#' "$REPO/sql/live/production.fingerprint")" ]; then pass "base: production's structure (fingerprint matches sql/live/production.fingerprint)"
  else fail "base: the build's fingerprint differs from production's (run tests/lib/live_check.sh)"; result; exit 1; fi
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
  "${P[@]}" -d "$WORK" -F $'\t' -c "${q:-select null limit 0}" > "$1" 2> "$1.err" \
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
            [ "$got" -ge "$want" ] 2> /dev/null || echo "$t: $got of $want rows"; done)
  grep -q '^-- sample rows: ' "$SAMPLE" || short="$short no \"-- sample rows:\" line"
  [ -z "$short" ] || { fail "sample data: the seed did not load what it names: $(echo $short)"; result; exit 1; }
  echo "SAMPLE loaded: $(echo "$SAMPLE_IDS" | tr ',' '\n' | wc -l) businesses, $(wc -l < "$TMP/data_ref") rows in $(cut -f1 "$TMP/data_ref" | sort -u | wc -l) tables of this run's own copy $WORK (fake values, SEC-4; removed with the copy at the end)"
fi

# ---- helpers -------------------------------------------------------------------------------------------------------
# a migration as production gets it: its own transaction, read committed, stop at the first error, no ~/.psqlrc
apply_file() { # file log
  PGOPTIONS='-c default_transaction_isolation=read\ committed' "${P[@]}" -d "$WORK" -f "$1" > "$2" 2>&1
}
rollback_file() { # file log
  PGOPTIONS='-c default_transaction_isolation=read\ committed' "$REPO/sql/rollback/run.sh" "$1" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$WORK" -q > "$2" 2>&1
}
err() { local e; e=$(grep -m1 -E 'ERROR|FATAL|refused' "$1" | sed -E 's/^psql:[^:]*:([0-9]+): /line \1: /'); echo "${e:-no error text (exit code only)}"; }
rows() { # out: one line per table, its number of rows (DB-2: a second run must not add or remove any)
  "${P[@]}" -d "$WORK" -c "select n.nspname || '.' || c.relname || '|' || (xpath('/row/c/text()', query_to_xml(format('select count(*) as c from %I.%I', n.nspname, c.relname), false, true, '')))[1]::text
    from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where c.relkind in ('r', 'p') and n.nspname !~ '^pg_' and n.nspname <> 'information_schema' order by 1" > "$1" 2> "$1.err" \
    || { fail "row counts: the query failed, nothing can be compared: $(head -1 "$1.err")"; result; exit 1; }
}
snap() { # out
  "${P[@]}" -d "$WORK" -f "$HERE/schema.sql" > "$1" 2> "$1.err" && [ -s "$1" ] && return 0
  fail "snapshot: the schema query failed, nothing can be compared: $(head -1 "$1.err")"; result; exit 1
}
differs() { # expected actual: prints up to 8 differing items, "-" only in the expected state, "+" only now
  diff "$1" "$2" | grep -E '^[<>] ' | sed -e 's/^< /    - /' -e 's/^> /    + /' | cut -c1-240 > "$TMP/d"
  [ -s "$TMP/d" ] || return 1
  head -8 "$TMP/d"; local n; n=$(wc -l < "$TMP/d"); [ "$n" -gt 8 ] && echo "    ... $((n - 8)) more"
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
  ZSEC_FROM="$WORK" ZSEC_PREFIX="${RID}_s_" "$SUITE" > "$1" 2>&1; rc=$?
  grep -E '^FAIL ' "$1" | sed -E 's/^FAIL (restore for |copy [^ ]+ for )?([a-z0-9_]+).*/\2/' | sort -u > "$1.failed"
  rm -f "$1.noresult"
  # a test whose database could not be copied or restored never ran: a failure of its own on every run, never a name in
  # the failed list (failing on the base too, it would read as "already fails on production" and be ignored)
  local nr
  nr=$(grep -E '^FAIL (copy [^ ]+ for |restore for )' "$1" | sed -E 's/^FAIL (restore for |copy [^ ]+ for )([a-z0-9_]+).*/\2/' | sort -u)
  for t in $nr; do fail "security suite on $2: $t did not run (its database copy failed)"; done
  if [ -n "$nr" ]; then grep -vxF -f <(printf '%s\n' $nr) "$1.failed" > "$1.failed.tmp"; mv "$1.failed.tmp" "$1.failed"; fi
  if [ $rc -ne 0 ] && [ ! -s "$1.failed" ] && [ -z "$nr" ]; then
    echo "no result (exit $rc): $(grep -m1 -E 'REFUSED|ERROR|FATAL|could not' "$1" || head -1 "$1")" > "$1.noresult"
    fail "security suite on $2: $(cat "$1.noresult")"
  fi
  # exit 0 is a result only when at least one test ran and passed (CodeAnt on #284): a suite that ran nothing proves nothing
  if [ $rc -eq 0 ] && ! grep -q '^PASS ' "$1"; then
    echo "no result (exit 0): the suite ran no test" > "$1.noresult"
    fail "security suite on $2: $(cat "$1.noresult")"
  fi
}
[ "$SECURITY" = 1 ] && security "$TMP/security_base" "the base"

# ---- apply, each file twice ---------------------------------------------------------------------------------------
snap "$TMP/start"
STOPPED=""
for n in "${ORDERED[@]}"; do
  if [ -n "${SKIP_REASON[$n]:-}" ]; then echo "SKIP $n: ${SKIP_REASON[$n]}"; SKIPPED+=("$n: ${SKIP_REASON[$n]}"); continue; fi
  if [ -n "$STOPPED" ]; then echo "NOT RUN $n: apply (stopped after $STOPPED failed; --keep-going applies the rest)"; continue; fi
  f="$SQL/$n.sql"
  snap "$TMP/before.$n"
  if ! apply_file "$f" "$TMP/apply.$n"; then
    fail "$n: apply: $(err "$TMP/apply.$n")"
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
snap "$TMP/applied"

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
  [ -z "$new" ] && [ ! -f "$TMP/security_after.noresult" ] && pass "security suite on the result: $sec_pass checks passed, no test fails that passes on production"
fi

# ---- one fake owner admin, in this run's own copy only --------------------------------------------------------------
# The copy is schema only, so no admin holds the owner role, and a rollback that refuses without one on purpose (as
# sql/zella_partner_equal_owner.sql's does, ROLLBACK_NO_OWNER_ROLE) could never run. Before the rollbacks the rehearsal
# adds one admin with obviously fake values (SEC-4) to $WORK, the database this run created (checked by its oid), and
# never anywhere else. It says so every run. Data only: the schema snapshots don't see it.
OWNER_ID=00000000-0000-4000-8000-00000000f00d; OWNER_EMAIL=rehearsal-owner@example.com
if [ "$(dboid "$WORK")" != "${OIDS[$WORK]:-x}" ]; then fail "owner admin: $WORK is not the database this run created; nothing added"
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
# what a rollback keeps on purpose, declared in the order file ("keeps:", with its reason; DB-4: a rollback never deletes
# data): a table (with its columns, constraints, indexes, policies, triggers and the sequences it owns) or one column,
# public schema. Only those items are left out of the comparisons, and each is reported (KEPT); everything else must be
# exact.
: > "$TMP/keep_pat"
add_keeps() { # file
  local o t c
  for o in ${KEEPS[$1]//,/ }; do
    if [[ "$o" == *.* ]]; then t=${o%%.*}; c=${o#*.}; echo "^> c\|public\.$t\.$c\|"
    else t=$o; printf '%s\n' "^> r\|public\.$t\|" "^> c\|public\.$t\." "^> k\|(public\.)?$t\." \
      "^> i\|.* ON public\.$t USING " "^> p\|public\.$t\." "^> t\|(public\.)?$t\." \
      "^> r\|[^|]*\|S\|.*\|owned_by=(public\.)?$t\.[^|]*$"
    fi
  done >> "$TMP/keep_pat"
  echo "KEPT $1: ${KEEPS_TEXT[$1]}; ${KEEP_REASON[$1]}"
}
unkept() { if [ -s "$TMP/keep_pat" ]; then grep -v -E -f "$TMP/keep_pat"; else cat; fi; }
RB_OK=1
for (( i = ${#APPLIED[@]} - 1; i >= 0; i-- )); do
  n=${APPLIED[$i]}; rb="$SQL/rollback/${n}_rollback.sql"
  if ! rollback_file "$rb" "$TMP/rb.$n"; then
    fail "$n: rollback: $(err "$TMP/rb.$n")"; RB_OK=0
    [ $KEEP_GOING = 1 ] && continue
    echo "NOT RUN the rollbacks of the files before $n (a rollback failed; --keep-going tries them)"; break
  fi
  snap "$TMP/rolled.$n"; rows "$TMP/rolledrows.$n"
  [ -n "${KEEPS[$n]:-}" ] && add_keeps "$n"
  diff "$TMP/before.$n" "$TMP/rolled.$n" | grep -E '^[<>] ' | unkept | sort > "$TMP/now"
  comm -23 "$TMP/now" "$TMP/known" | sed -e 's/^< /    - /' -e 's/^> /    + /' | cut -c1-240 > "$TMP/d"
  if [ -s "$TMP/d" ]; then
    fail "$n: rollback not exact ($(wc -l < "$TMP/d") items; - as before the apply, + as after the rollback):"
    head -8 "$TMP/d"; [ "$(wc -l < "$TMP/d")" -gt 8 ] && echo "    ... $(( $(wc -l < "$TMP/d") - 8 )) more"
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
snap "$TMP/end"
diff "$TMP/start" "$TMP/end" | grep -E '^[<>] ' | unkept | sed -e 's/^< /    - /' -e 's/^> /    + /' | cut -c1-240 > "$TMP/d"
[ -s "$TMP/keep_pat" ] && kept_note=" (except what the rollbacks keep on purpose, KEPT above)" || kept_note=""
if [ -s "$TMP/d" ]; then
  fail "schema after the rollback differs from the state before the first apply$kept_note:"; RB_OK=0
  head -8 "$TMP/d"; [ "$(wc -l < "$TMP/d")" -gt 8 ] && echo "    ... $(( $(wc -l < "$TMP/d") - 8 )) more"
else pass "schema after the rollback matches the state before the first apply$kept_note"; fi

# ---- apply again after the rollback -------------------------------------------------------------------------------
if [ $RB_OK != 1 ]; then echo "NOT RUN second apply (the rollback did not restore the start exactly)"
elif [ ${#APPLIED[@]} = 0 ]; then echo "NOT RUN second apply (nothing was applied)"
else
  again=1
  for n in "${APPLIED[@]}"; do
    apply_file "$SQL/$n.sql" "$TMP/again.$n" || { fail "$n: second apply (after the rollback): $(err "$TMP/again.$n")"; again=0; break; }
    data_check "$n: second apply (after the rollback)"
  done
  if [ $again = 1 ]; then
    snap "$TMP/again"
    if differs "$TMP/applied" "$TMP/again" > "$TMP/dd"; then fail "second apply (after the rollback) differs from the first:"; cat "$TMP/dd"
    else pass "second apply (after the rollback) reproduces the first: ${#APPLIED[@]} files"; fi
  fi
fi
# ---- removal (D-134): the copy and the sample data in it are dropped now, and nothing of this run may be left -------
if [ -n "${SAMPLE_LOADED:-}" ]; then
  REMOVAL_CHECKED=1
  for d in "${CREATED[@]}"; do dropdb_ "$d"; done
  left=$("${P[@]}" -d postgres -c "select coalesce(string_agg(datname, ' '), '') || '.' from pg_database where datname = '$RID' or datname like '${RID}\_%'") \
    || left="unknown (the check failed)."
  [ "$left" = . ] && pass "sample data: removed with this run's databases (none left)" || fail "sample data: databases of this run are left: ${left%.}"
fi
result
