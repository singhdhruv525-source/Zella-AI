#!/usr/bin/env bash
# Tests for the release rehearsal (tests/release_rehearsal/run.sh) with throwaway fixtures (tests/release_rehearsal/
# fixtures; never sql/). Each case runs the rehearsal on an empty isolated database (ZRR_BASE=empty) without the
# security suite (ZRR_SECURITY=0), and checks what it reports, its exit code, and that it dropped every database it
# created. Isolated server only (tests/lib/isolated_guard.sh); never production (QA-1).
#   tests/release_rehearsal/test.sh        Exits 1 on any failure.
set -uo pipefail
unset ZPG_COLLATION   # tests/run_all.sh sets it for the suites; the empty base these cases use refuses it (its own cases set it)
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" zrrtest || exit 1
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
OUT=$(mktemp); OWNED=$(mktemp); trap 'rm -f "$OUT" "$OWNED"' EXIT
# this run's own scratch databases (the tenant specialist on #288; conduct 19, QA-1): run-unique names, refused if they
# already exist, recorded by OID when made, and dropped only while they are that very database
TID=$(printf '%s' "$$:$RANDOM:$(date +%s%N)" | md5sum | cut -c1-8)
own_make() { # name: made here, never over an existing database
  local P0=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres)
  [ -z "$("${P0[@]}" -c "select 1 from pg_database where datname = '$1'")" ] || { echo "REFUSED: $1 already exists; this test never uses or drops it" >&2; return 1; }
  "${P0[@]}" -c "create database \"$1\"" > /dev/null || return 1
  echo "$1 $("${P0[@]}" -c "select oid from pg_database where datname = '$1'")" >> "$OWNED"; }
own_drop() { # name: only the very database own_make recorded
  local P0=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres) o
  o=$("${P0[@]}" -c "select oid from pg_database where datname = '$1'"); [ -n "$o" ] || return 0
  grep -qx "$1 $o" "$OWNED" || { echo "NOTE $1 is not this run's (OID $o); left as it is"; return 0; }
  "${P0[@]}" -c "drop database \"$1\" with (force)" > /dev/null; }

rehearse() { # case, then extra arguments; leaves the output in $OUT and the exit code in $CODE
  local fx="$HERE/fixtures/$1" fxcase=$1; shift
  ZRR_SQL="$fx/migrations" ZRR_ORDER="$fx/order.txt" ZRR_BEFORE_BASELINE="$fx/before-baseline.txt" ZRR_BASE=empty ZRR_SECURITY=0 \
    "$HERE/run.sh" "$@" > "$OUT" 2>&1
  CODE=$?
  one_result "the $fxcase case"
}
# every exit path of run.sh prints exactly one RESULT line (the backend specialist on #284, NN-11, QA-3): checked after
# every rehearse case and on the early exits below; a run with none or two is reported by name
RCASES=0; RMISS=0
one_result() { # what: $OUT must hold exactly one RESULT line
  local nres; nres=$(grep -c '^RESULT: ' "$OUT"); RCASES=$((RCASES + 1))
  [ "$nres" = 1 ] || { RMISS=$((RMISS + 1)); bad "result line: $1 printed $nres RESULT lines, not exactly one (exit $CODE)"; }
}
has() { grep -Fq -- "$1" "$OUT"; }
# every database this run named (its run id is printed first) is gone afterwards
cleaned() {
  local rid left; rid=$(sed -n 's/^run id: \(zrr[a-z0-9]*\)$/\1/p' "$OUT" | head -1)
  [ -n "$rid" ] || { bad "$1: the run printed no run id"; return; }
  local sp; sp="zs$(printf '%s' "$rid" | md5sum | cut -c1-8)"   # the security suite's prefix for this run (run.sh SPREFIX)
  left=$(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "select coalesce(string_agg(datname, ' '), '') || '.' from pg_database where datname like '${rid}\_%' or datname = '$rid' or datname like '${sp}\_%'") \
    || { bad "$1: could not check for databases left behind"; return; }
  [ "$left" = . ] && ok "$1: every database of run $rid was dropped" || bad "$1: databases left behind: ${left%.}"
}
show() { echo "---- output of the $1 case"; sed 's/^/    /' "$OUT"; echo "----"; }

# 1. PR #277: a file whose md5 guard expects an older (draft) version of a function fails at its apply
rehearse version_mismatch
if [ "$CODE" = 1 ] && has "FAIL zrrfx_built_on_draft: apply" && has "VERSION_MISMATCH" && has "PASS zrrfx_reviewed: apply"; then
  ok "version mismatch: the file built on the draft fails at its apply with VERSION_MISMATCH"
else bad "version mismatch not reported (exit $CODE)"; show version_mismatch; fi
has "PASS zrrfx_reviewed: rollback exact" && ok "version mismatch: the file applied before it is still rolled back exactly" \
  || { bad "version mismatch: the earlier file was not rolled back"; show version_mismatch; }
cleaned "version mismatch"

# 2. a rollback that leaves something behind
rehearse inexact_rollback
if [ "$CODE" = 1 ] && has "FAIL zrrfx_notes: rollback not exact" && has "r|public.zrrfx_notes"; then
  ok "inexact rollback: detected, naming the table it left behind (a keep declared for another table hides nothing)"
else bad "inexact rollback not detected (exit $CODE)"; show inexact_rollback; fi
has "FAIL schema after the rollback differs from the state before the first apply" \
  && ok "inexact rollback: the whole-run comparison fails too" || { bad "inexact rollback: whole-run comparison passed"; show inexact_rollback; }
cleaned "inexact rollback"

# 3. a file that is not safe to run twice (DB-2)
rehearse not_twice
if [ "$CODE" = 1 ] && has "FAIL zrrfx_once: second run (DB-2)" && has "already exists"; then
  ok "not safe to run twice: detected at its second run, with the error"
else bad "second run failure not detected (exit $CODE)"; show not_twice; fi
cleaned "not safe to run twice"

# 4. the order file: every pending file exactly once, nothing applied, nothing unknown, every skip with a reason
rehearse order_problems
if [ "$CODE" = 1 ] \
   && has "FAIL order: zrrfx_two is pending but missing from the order" \
   && has "FAIL order: zrrfx_one is listed 2 times" \
   && has "FAIL order: zrrfx_done is already applied (in MANIFEST)" \
   && has "FAIL order: zrrfx_ghost is listed but has no file" \
   && has "FAIL order: zrrfx_old is before the baseline (in before-baseline.txt)" \
   && has "FAIL order: zrrfx_three: a skip needs a reason" \
   && has "FAIL order: zrrfx_one: a keep needs a reason" && [ "$(grep -c '^RESULT: ' "$OUT")" = 1 ] && has "RESULT: FAILED"; then
  ok "order check: missing, duplicate, applied, unknown, before-baseline, reasonless skip and keep each reported"
else bad "order problems not all reported (exit $CODE)"; show order_problems; fi
if grep -q "^created database " "$OUT"; then bad "order check: a database was created before the order was checked"; show order_problems
else ok "order check: refused before any database was created"; fi

# 5. a clean pass, one file skipped with its reason shown
rehearse clean
if [ "$CODE" = 0 ] && has "SKIP zrrfx_gamma: needs a provider number that a fixture cannot have" \
   && has "PASS zrrfx_alpha: apply" && has "PASS zrrfx_beta: second run (DB-2)" && has "PASS zrrfx_beta: rollback exact" \
   && has "PASS zrrfx_alpha: rollback exact" && has "PASS schema after the rollback matches the state before the first apply" \
   && has "PASS second apply (after the rollback) reproduces the first" && has "RESULT: PASSED"; then
  ok "clean pass: applied, run twice, rolled back exactly, applied again; the skip and its reason shown"
else bad "clean pass did not pass (exit $CODE)"; show clean; fi
if has "KEPT zrrfx_log: zrrfx_log, zrrfx_items.checked_at; a rollback never deletes data (DB-4)" && has "PASS zrrfx_log: rollback exact" \
   && has "PASS zrrfx_alpha: rollback exact"; then
  ok "clean pass: what a rollback keeps on purpose is declared and shown, and only that is left out of the comparison"
else bad "clean pass: the declared keep was not shown or not honoured"; show clean; fi
has "NOT RUN security suite (ZRR_SECURITY=0)" && ok "clean pass: the security suite not running is said, not hidden" \
  || { bad "clean pass: the skipped security suite is not reported"; show clean; }
cleaned "clean pass"
# the order read from a folder (docs/admin/deploy-order.d's layout, scripts/deploy_order.mjs), as the rehearsal reads
# the repository's: the same fixture, the same result
ZRR_SQL="$HERE/fixtures/clean/migrations" ZRR_ORDER_DIR="$HERE/fixtures/clean/order.d" ZRR_BEFORE_BASELINE="$HERE/fixtures/clean/before-baseline.txt" \
  ZRR_BASE=empty ZRR_SECURITY=0 "$HERE/run.sh" > "$OUT" 2>&1; CODE=$?; one_result "the clean folder case"
if [ "$CODE" = 0 ] && has "SKIP zrrfx_gamma: needs a provider number that a fixture cannot have" && has "PASS zrrfx_beta: rollback exact" \
   && has "KEPT" && has "RESULT: PASSED"; then ok "order folder: the assembled order rehearses as the order file did"
else bad "order folder: the clean fixture as a folder did not pass (exit $CODE)"; show clean; fi
cleaned "clean folder"
# a folder whose after: lines make a cycle stops the order step before any database, naming the files
cyc=$(mktemp -d); cp "$HERE"/fixtures/clean/order.d/*.txt "$cyc"/; printf 'after: zrrfx_beta\n' >> "$cyc/202612090001-zrrfx_alpha.txt"
ZRR_SQL="$HERE/fixtures/clean/migrations" ZRR_ORDER_DIR="$cyc" ZRR_BEFORE_BASELINE="$HERE/fixtures/clean/before-baseline.txt" \
  ZRR_BASE=empty ZRR_SECURITY=0 "$HERE/run.sh" > "$OUT" 2>&1; CODE=$?; rm -rf "$cyc"; one_result "the folder cycle case"
if [ "$CODE" = 1 ] && has "FAIL order: deploy order: a cycle of after: lines among: zrrfx_alpha, zrrfx_beta" && ! has "PASS zrrfx_alpha: apply"; then
  ok "order folder: a cycle of after: lines stops the rehearsal before any apply, naming the files"
else bad "order folder: a cycle was not refused (exit $CODE)"; show clean; fi

# 7. a rollback that needs an active owner admin (as sql/zella_partner_equal_owner.sql's does) on a copy with no data:
# the rehearsal adds one fake owner admin to its own copy before the rollbacks, says so, and the rollback runs
rehearse owner_admin
if [ "$CODE" = 0 ] && has "SEED one fake owner admin (rehearsal-owner@example.com, role zella_owner) in this run's own copy" \
   && has "PASS zrrfx_owner_rule: rollback exact" && has "PASS zrrfx_owner_rule: second run of the rollback" && has "RESULT: PASSED"; then
  ok "owner admin: a fake owner admin is added to the run's own copy before the rollbacks, said every run, and the rollback runs"
else bad "owner admin: not seeded, not said, or the rollback still refused (exit $CODE)"; show owner_admin; fi
cleaned "owner admin"
rehearse clean
has "SEED not needed: this run's copy has no platform_admins table" && ok "owner admin: a copy without the table gets nothing, and says so" \
  || { bad "owner admin: the clean fixture did not say why nothing was seeded"; show clean; }
cleaned "owner admin, no table"

# 8. DB-2 covers the data too: a second run that adds its rows again fails
rehearse twice_rows
if [ "$CODE" = 1 ] && has "FAIL zrrfx_rows: second run (DB-2) changed the rows" && has "public.zrrfx_rows|1" && has "public.zrrfx_rows|2"; then
  ok "rows: a second run that inserts its rows again fails (DB-2), with the counts"
else bad "rows: a second run that adds rows passed (exit $CODE)"; show twice_rows; fi
cleaned "rows"

# 9. a kept table still can't change: its rollback turning row security on is reported, though the table is kept
rehearse kept_rls
if [ "$CODE" = 1 ] && has "FAIL zrrfx_note: rollback not exact" && has "rls=false"; then
  ok "keeps: a kept table's row security changed by its rollback is reported (only what the rollback adds is kept)"
else bad "keeps: a changed row security on a kept table was hidden (exit $CODE)"; show kept_rls; fi
cleaned "keeps"

# 10. a rollback that gives a function another owner is not exact
rehearse owner_change
if [ "$CODE" = 1 ] && has "FAIL zrrfx_fn2: rollback not exact" && has "owner=authenticated"; then
  ok "owners: a rollback that changes a function's owner is reported"
else bad "owners: a changed function owner passed (exit $CODE)"; show owner_change; fi
cleaned "owners"

# 11. a security suite that stops without running (no FAIL line) is a failure, never an empty pass
fx="$HERE/fixtures/clean"
ZRR_SQL="$fx/migrations" ZRR_ORDER="$fx/order.txt" ZRR_BEFORE_BASELINE="$fx/before-baseline.txt" ZRR_BASE=empty ZRR_SECURITY=1 \
  ZRR_SECURITY_SUITE="$HERE/fixtures/security_refused/suite.sh" "$HERE/run.sh" > "$OUT" 2>&1; CODE=$?
if [ "$CODE" = 1 ] && has "FAIL security suite on the base: no result (exit 1): REFUSED: the fixture suite stops before any test"; then
  ok "security: a suite that stops before any test fails the rehearsal, with its first line"
else bad "security: a suite with no result was not reported (exit $CODE)"; show security_refused; fi
cleaned "security"
# a failure of the suite itself (its cleanup, a second run of its own migrations) always fails the rehearsal, even when
# it happens on the base and the result alike: it is never a test name compared as "already fails on production"
# (CodeAnt P2 on #284)
ZRR_SQL="$fx/migrations" ZRR_ORDER="$fx/order.txt" ZRR_BEFORE_BASELINE="$fx/before-baseline.txt" ZRR_BASE=empty ZRR_SECURITY=1 \
  ZRR_SECURITY_SUITE="$HERE/fixtures/security_cleanup_failed/suite.sh" "$HERE/run.sh" > "$OUT" 2>&1; CODE=$?
if [ "$CODE" = 1 ] && has "FAIL security suite on the base: the suite itself failed: cleanup: zsfixture_left could not be dropped" \
   && has "FAIL security suite on the result: the suite itself failed: cleanup: zsfixture_left could not be dropped" \
   && has "FAIL security suite on the base: the suite itself failed: second run of zz_fixture.sql" && ! has "already fail on production's own state, before any pending file: cleanup"; then
  ok "security: the suite's own failures (cleanup, a second run) fail the rehearsal on every run, never read as already failing"
else bad "security: a runner failure was not reported, or was read as a test (exit $CODE)"; show security_cleanup_failed; fi
cleaned "security runner"

# 12. a test whose database copy fails runs neither on the base nor after: never read as "already fails on production"
ZRR_SQL="$fx/migrations" ZRR_ORDER="$fx/order.txt" ZRR_BEFORE_BASELINE="$fx/before-baseline.txt" ZRR_BASE=empty ZRR_SECURITY=1 \
  ZRR_SECURITY_SUITE="$HERE/fixtures/security_copy_failed/suite.sh" "$HERE/run.sh" > "$OUT" 2>&1; CODE=$?
if [ "$CODE" = 1 ] && has "FAIL security suite on the base: fixture_never_ran did not run (its database copy failed)"; then
  ok "security: a test whose copy fails is a failure of its own, never hidden as failing on production"
else bad "security: a test that never ran was hidden (exit $CODE)"; show security_copy_failed; fi
cleaned "security copy"

# 13. tests/security/run.sh copying from a database needs its own prefix: with the shared default (zsec_), its "drop
# database if exists" before each copy could drop another run's copy of the same test
OUT2=$(ZSEC_FROM=zrr_never_created "$REPO/tests/security/run.sh" 2>&1); CODE=$?
if [ "$CODE" != 0 ] && grep -q "REFUSED: ZSEC_FROM needs its own ZSEC_PREFIX" <<< "$OUT2" && ! grep -q "^PASS\|^FAIL" <<< "$OUT2"; then
  ok "security suite: copying without its own prefix is refused before any database is dropped or copied"
else bad "security suite: ZSEC_FROM ran with the shared prefix (exit $CODE)"; echo "$OUT2" | head -5; fi

# 14. a rollback that gives a table another owner is not exact (CodeAnt on #284: relation ownership)
rehearse table_owner
if [ "$CODE" = 1 ] && has "FAIL zrrfx_tbl2: rollback not exact" && has "owner=authenticated"; then
  ok "owners: a rollback that changes a table's owner is reported"
else bad "owners: a changed table owner passed (exit $CODE)"; show table_owner; fi
cleaned "table owner"

# 15. a second run of a rollback must change nothing, the rows too (CodeAnt on #284)
rehearse rollback_rows
if [ "$CODE" = 1 ] && has "FAIL zrrfx_log: second run of the rollback changed the rows" && has "public.zrrfx_log|2" && has "public.zrrfx_log|3"; then
  ok "rows: a rollback whose second run adds a row fails, with the counts"
else bad "rows: a rollback whose second run adds rows passed (exit $CODE)"; show rollback_rows; fi
cleaned "rollback rows"

# 16. a security suite that exits 0 without running any test is no result, never a pass (CodeAnt on #284)
ZRR_SQL="$fx/migrations" ZRR_ORDER="$fx/order.txt" ZRR_BEFORE_BASELINE="$fx/before-baseline.txt" ZRR_BASE=empty ZRR_SECURITY=1 \
  ZRR_SECURITY_SUITE="$HERE/fixtures/security_empty/suite.sh" "$HERE/run.sh" > "$OUT" 2>&1; CODE=$?
if [ "$CODE" = 1 ] && has "FAIL security suite on the base: no result (exit 0): the suite ran no test"; then
  ok "security: a suite that exits 0 without running any test fails the rehearsal"
else bad "security: a suite that ran no test passed (exit $CODE)"; show security_empty; fi
cleaned "security empty"

# 17. a rollback that turns GENERATED ALWAYS AS IDENTITY into BY DEFAULT is not exact (CodeAnt on #284: identity mode)
rehearse identity_mode
if [ "$CODE" = 1 ] && has "FAIL zrrfx_idt2: rollback not exact" && has "identity=a" && has "identity=d"; then
  ok "identity: a rollback that changes a column's identity mode is reported"
else bad "identity: a changed identity mode passed (exit $CODE)"; show identity_mode; fi
cleaned "identity mode"

# 18. the apply after the rollback must give the rows of the first apply too, not only its schema (CodeAnt on #284)
rehearse reapply_rows
if [ "$CODE" = 1 ] && has "FAIL second apply (after the rollback) changed other row counts than the first" && has "public.zrrfx_a|+1|+0"; then
  ok "rows: an apply after the rollback that leaves other row counts fails, with the counts"
else bad "rows: an apply after the rollback with other row counts passed (exit $CODE)"; show reapply_rows; fi
cleaned "reapply rows"

# 19. each migration is one transaction (CodeAnt P2 on #284): psql -f commits every statement of a file without its own
# begin/commit on its own, so a later error would leave the earlier ones behind. A file that is not one transaction
# (one outer begin ... commit, read by sql/rollback/validate.py --migration) is refused before it is applied; a file that is one and fails after an
# earlier statement leaves nothing, and --keep-going goes on
rehearse tx_failures --keep-going
if [ "$CODE" = 1 ] && has "FAIL zrrfx_no_tx: apply: not one transaction" && ! has "PASS zrrfx_no_tx: apply" \
   && has "FAIL zrrfx_hidden_commit: apply: not one transaction" && ! has "PASS zrrfx_hidden_commit: apply" \
   && has "FAIL zrrfx_err_after: apply: line 10: ERROR:  division by zero" && ! has "left changes behind" \
   && has "PASS zrrfx_body: apply" && has "PASS zrrfx_last: apply"; then
  ok "one transaction: a file without its own, or with a commit on a shared line, is refused unapplied; one failing after an earlier statement is reported; quoted text never counts"
else bad "one transaction: not reported as expected (exit $CODE)"; show tx_failures; fi
if has "PASS schema after the rollback matches the state before the first apply" && has "PASS zrrfx_first: rollback exact" && has "PASS zrrfx_body: rollback exact" && has "PASS zrrfx_last: rollback exact"; then
  ok "one transaction: neither failed file left anything (the start is restored exactly)"
else bad "one transaction: a failed file left something behind"; show tx_failures; fi
cleaned "transaction failures"
# a file that still commits part of itself before failing (here through a second connection) is caught by what it
# left: reported with the items, and the rehearsal stops applying even with --keep-going (the state is no longer
# production's plus the files); the files before it are still rolled back, and not blamed for what it left
rehearse partial_commit --keep-going
if [ "$CODE" = 1 ] && has "FAIL zrrfx_half: apply: line 14: ERROR:  division by zero" && has "FAIL zrrfx_half: the failed apply left changes behind" \
   && has "r|public.zrrfx_half" && has "NOT RUN zrrfx_last: apply" && has "PASS zrrfx_first: rollback exact"; then
  ok "partial commit: what a failed file left is reported, the rest is not applied, the earlier file is rolled back exactly"
else bad "partial commit: not reported (exit $CODE)"; show partial_commit; fi
cleaned "partial commit"
# what a failed file left is found in every column (CodeAnt P2 on #284): the idempotency comparisons leave out columns
# whose default is a clock, but the residue check doesn't, so a failed file whose only change is an updated_at is caught
rehearse stamp_residue
if [ "$CODE" = 1 ] && has "FAIL zrrfx_touch: the failed apply left changes behind" && has "public.zrrfx_stamp" \
   && has "PASS zrrfx_stamp: rollback exact"; then
  ok "residue in a clock column: a failed file that changed only updated_at is reported as leaving changes behind"
else bad "residue in a clock column: not reported (exit $CODE)"; show stamp_residue; fi
cleaned "residue in a clock column"

# 20. CodeAnt P1 on #284: a security suite refused part way (here after one PASS and one FAIL) gave an incomplete result:
# a failure of the rehearsal, never a list of failures that would read as already failing on production
ZRR_SQL="$HERE/fixtures/clean/migrations" ZRR_ORDER="$HERE/fixtures/clean/order.txt" ZRR_BEFORE_BASELINE="$HERE/fixtures/clean/before-baseline.txt" ZRR_BASE=empty \
  ZRR_SECURITY_SUITE="$HERE/fixtures/security_refused_late/suite.sh" "$HERE/run.sh" > "$OUT" 2>&1; CODE=$?
if [ "$CODE" = 1 ] && has "FAIL security suite on the base: refused part way" && has "owner_invitation_acceptance"; then
  ok "security: a suite refused part way, after earlier results, fails the rehearsal as incomplete"
else bad "security: a suite refused part way was taken as a result (exit $CODE)"; show security_refused_late; fi
cleaned "security refused late"
# the prefix the rehearsal gives the suite fits every security test's database name (the guard's z + 40 characters)
ZRR_SQL="$HERE/fixtures/clean/migrations" ZRR_ORDER="$HERE/fixtures/clean/order.txt" ZRR_BEFORE_BASELINE="$HERE/fixtures/clean/before-baseline.txt" ZRR_BASE=empty \
  ZRR_TEST_PREFIX_FILE="$OUT.prefix" ZRR_SECURITY_SUITE="$HERE/fixtures/security_prefix/suite.sh" "$HERE/run.sh" > "$OUT" 2>&1; CODE=$?
prefix=$(cat "$OUT.prefix" 2> /dev/null); rm -f "$OUT.prefix"; long=""
for t in "$REPO"/tests/security/*_test.sql; do n=$(basename "$t" _test.sql); [[ "$prefix$n" =~ ^z[a-z0-9_]{1,40}$ ]] || long="$long $prefix$n"; done
[ -n "$prefix" ] && [ -z "$long" ] && ok "security: the rehearsal's prefix ($prefix) fits every security test's database name" \
  || { bad "security: names the guard refuses:${long:- (no prefix seen)}"; show security_prefix; }
cleaned "security prefix"
# and the suite itself checks every name before it runs any test, so a prefix too long is refused, never half run
out2=$(ZSEC_FROM=zrrtest_none ZSEC_PREFIX=zrr123456781234_s_ "$REPO/tests/security/run.sh" 2>&1); c2=$?
if [ "$c2" != 0 ] && grep -q "REFUSED: .*owner_invitation_acceptance" <<< "$out2" && ! grep -q "^PASS\|^FAIL" <<< "$out2"; then
  ok "security suite: a prefix too long for a test's name is refused before any test runs"
else bad "security suite: a prefix too long was half run (exit $c2): $(head -3 <<< "$out2")"; fi

# 21. CodeAnt P2 on #284: a file's keeps hide only its own rollback's items: a newer file that declares it keeps a table
# never hides an older file's rollback that leaves that table behind
rehearse keep_scope
if [ "$CODE" = 1 ] && has "FAIL zrrfx_old: rollback not exact" && has "r|public.zrrfx_old_t" && has "PASS zrrfx_new: rollback exact"; then
  ok "keeps: a newer file's keep never hides an older file's inexact rollback"
else bad "keeps: an older file's leftover was hidden by a newer file's keep (exit $CODE)"; show keep_scope; fi
cleaned "keep scope"

# 22. CodeAnt P2 on #284: every switch takes only the values it documents; anything else stops the run before any
# database is made (a typo never silently skips a check, e.g. ZRR_SECURITY=treu leaving the security suite out)
# (ZPG_COLLATION=icu:und is refused here only because these cases use the empty base: it is for production's base)
for bad_env in "ZRR_SECURITY=treu" "ZRR_SECURITY=" "ZRR_BASE=Empty" "ZRR_SQL=$HERE/fixtures/no_such_dir" "ZRR_ORDER=$HERE/fixtures/no_such_order.txt" \
               "ZRR_BEFORE_BASELINE=$HERE/fixtures/no_such_before.txt" "ZRR_MANIFEST=$HERE/fixtures/no_such_manifest" "ZRR_SECURITY_SUITE=$HERE/fixtures/no_such_suite.sh" \
               "ZPG_COLLATION=icu" "ZPG_COLLATION=en_US" "ZPG_COLLATION=icu:und;drop" "ZPG_COLLATION=icu:und"; do
  out3=$(env ZRR_SQL="$HERE/fixtures/clean/migrations" ZRR_ORDER="$HERE/fixtures/clean/order.txt" ZRR_BEFORE_BASELINE="$HERE/fixtures/clean/before-baseline.txt" \
             ZRR_BASE=empty ZRR_SECURITY=0 "$bad_env" "$HERE/run.sh" 2>&1); c3=$?
  if [ "$c3" = 2 ] && ! grep -q "^run id:\|^created database\|RESULT: PASSED" <<< "$out3" && [ "$(grep -c '^RESULT: FAILED$' <<< "$out3")" = 1 ] \
     && [ "$(grep -c '^RESULT: ' <<< "$out3")" = 1 ]; then ok "switches: $bad_env is refused before anything runs, with one RESULT: FAILED"
  else bad "switches: $bad_env was accepted (exit $c3): $(head -2 <<< "$out3")"; fi
done
# the security suite never drops a database it didn't make: a copy target that already exists (another run's, a reused
# prefix) is refused before any test, and is left as it was
PS=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres)
first=$(basename "$(ls "$REPO"/tests/security/*_test.sql | head -1)" _test.sql)
sfrom="zrrtest_sf$TID"; spre="zt${TID}_"   # this run's own names, created here, never dropped first
own_make $sfrom && own_make "$spre$first" || bad "security suite: could not create this test's databases"
"${PS[@]}" -d "$spre$first" -c "create table zrrtest_other_run (x int)" > /dev/null
out4=$(ZSEC_FROM=$sfrom ZSEC_PREFIX=$spre "$REPO/tests/security/run.sh" 2>&1); c4=$?
if [ "$c4" != 0 ] && grep -q "REFUSED: $spre$first already exists" <<< "$out4" && ! grep -q "^PASS\|^FAIL" <<< "$out4" \
   && [ "$("${PS[@]}" -d "$spre$first" -c "select count(*) from pg_tables where tablename = 'zrrtest_other_run'")" = 1 ]; then
  ok "security suite: a copy target that already exists is refused, never dropped"
else bad "security suite: an existing copy target was not refused or was dropped (exit $c4): $(head -3 <<< "$out4")"; fi
own_drop $sfrom; own_drop "$spre$first"

# 23. CodeAnt P1 on #284: rows are compared by their values too, not only their number (DB-2)
rehearse value_rerun
if [ "$CODE" = 1 ] && has "FAIL zrrfx_bump: second run (DB-2) changed the rows"; then ok "rows: a second run that changes values (same number of rows) fails"
else bad "rows: a second run that changes values passed (exit $CODE)"; show value_rerun; fi
cleaned "value rerun"
rehearse value_reapply
if [ "$CODE" = 1 ] && has "FAIL second apply (after the rollback) wrote other values than the first" && has "public.zrrfx_rand"; then
  ok "rows: an apply after the rollback that writes other values (same number of rows) fails, naming the table"
else bad "rows: an apply after the rollback with other values passed (exit $CODE)"; show value_reapply; fi
cleaned "value reapply"
# 23b. a table the apply makes as a copy of a table the rollbacks write to (zella_partition_monthly_1 copies audit_logs,
# and the rollbacks and the fake owner admin add audit rows, 20 Dec 2026): the apply after the rollback copies those
# rows too. Only rows identical to rows that appeared between the state before the first apply and the state before the
# second are accepted, each table named (EXPLAINED); any other row or value still fails
rehearse reapply_copy
if [ "$CODE" = 0 ] && has "EXPLAINED second apply: public.zrrfx_backup" && has "PASS second apply (after the rollback) reproduces the first"; then
  ok "rows: a table the apply copies from a log the rollbacks wrote to passes, the copied rows named as explained"
else bad "rows: a copy of a log the rollbacks wrote to failed the second apply (exit $CODE)"; show reapply_copy; fi
cleaned "reapply copy"
rehearse reapply_derived
if [ "$CODE" = 1 ] && has "FAIL second apply (after the rollback) changed other row counts than the first" && has "public.zrrfx_backup|+0|+2"; then
  ok "rows: a copy that also gains a row nothing before the second apply explains still fails, with the counts"
else bad "rows: a copy with an unexplained extra row passed (exit $CODE)"; show reapply_derived; fi
cleaned "reapply derived"
rehearse reapply_derived_vals
if [ "$CODE" = 1 ] && has "FAIL second apply (after the rollback) wrote other values than the first" && has "public.zrrfx_backup"; then
  ok "rows: a table the apply fills with a value that the rollbacks changed (same number of rows) still fails"
else bad "rows: a derived value that changed passed (exit $CODE)"; show reapply_derived_vals; fi
cleaned "reapply derived values"
# 23c. an apply that writes the time it ran (zella_pricing_v12: published_at = now(), on rows its rollback restores)
# writes another time on the apply after the rollback. Only a time inside each apply's own run is accepted (EXPLAINED);
# any other value still fails
rehearse reapply_clock
if [ "$CODE" = 0 ] && has "EXPLAINED second apply: public.zrrfx_list differs from the first apply only in times each apply wrote" \
   && has "PASS second apply (after the rollback) reproduces the first"; then
  ok "rows: an apply that writes the time it ran passes the apply after the rollback, named as explained"
else bad "rows: an apply that writes the time it ran failed the apply after the rollback (exit $CODE)"; show reapply_clock; fi
cleaned "reapply clock"
rehearse reapply_clock_other
if [ "$CODE" = 1 ] && has "FAIL second apply (after the rollback) wrote other values than the first" && has "public.zrrfx_list" && ! has "EXPLAINED"; then
  ok "rows: a time that is not the apply's own (another value) still fails the apply after the rollback"
else bad "rows: a time outside the apply's run passed (exit $CODE)"; show reapply_clock_other; fi
cleaned "reapply clock other"

# 24. CodeAnt P2 on #284: settings that change behaviour are in the snapshot: a sequence's increment and cache, a view's
# options (security_invoker), a table's replica identity, a column's collation
rehearse seq_settings
if [ "$CODE" = 1 ] && has "FAIL zrrfx_seqinc: rollback not exact" && has "s|public.zrrfx_seq|"; then ok "snapshot: a rollback that leaves a sequence's increment changed is reported"
else bad "snapshot: a changed sequence increment passed (exit $CODE)"; show seq_settings; fi
cleaned "sequence settings"
rehearse settings_drift
if [ "$CODE" = 1 ] && has "FAIL zrrfx_setchg: rollback not exact" && has "security_invoker=true" && has "replident=f" && has "collation=\"C\""; then
  ok "snapshot: view options, replica identity and a column's collation left changed by a rollback are reported"
else bad "snapshot: changed settings passed (exit $CODE)"; show settings_drift; fi
cleaned "settings drift"

# 25. CodeAnt P2 on #284: every user-defined type is in the snapshot (a domain with its base type, not null, default and
# checks; a composite type's attributes; a range's subtype), not only enum labels
rehearse type_leftover
if [ "$CODE" = 1 ] && has "FAIL zrrfx_types: rollback not exact" && has "y|public.zrrfx_dom|domain" && has "y|public.zrrfx_pair|composite"; then
  ok "snapshot: user-defined types left behind by a rollback are reported (a domain and a composite type among them)"
else bad "snapshot: leftover types passed (exit $CODE)"; show type_leftover; fi
cleaned "type leftover"
# the snapshot's line for each kind, read on a scratch database of this run's own: what a definition change would alter
tdb="zrrtest_ty$TID"; own_make $tdb
psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d "$tdb" -c "create domain public.zd as text not null default 'x' check (value <> ''); create type public.zp as (a int, b text); create type public.zr as range (subtype = int4)" > /dev/null
ty=$(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d "$tdb" -f "$HERE/schema.sql" | grep '^y|')
own_drop $tdb
if grep -q "^y|public.zd|domain|owner=postgres|acl=|base=text|notnull=true|default='x'::text|" <<< "$ty" && grep -q "^y|public.zp|composite|owner=postgres|acl=|attributes=a integer,b text$" <<< "$ty" \
   && grep -q "^y|public.zr|range|owner=postgres|acl=|subtype=integer|" <<< "$ty" && grep -q "^y|public.zr_multirange|multirange|.*|range=zr$" <<< "$ty"; then
  ok "snapshot: domain (base, not null, default), composite (attributes), range (subtype) and multirange lines"
else bad "snapshot: type lines missing or incomplete: $ty"; fi

# 26. CodeAnt P2 on #284: a database this run made that can't be dropped at the end is reported and fails the run (here a
# psql shim refuses the drop of the rehearsal's own work database); the security suite's cleanup the same way
REALPSQL=$(command -v psql)
out5=$(PATH="$HERE/fixtures/drop_shim:$PATH" ZRR_TEST_REAL_PSQL="$REALPSQL" ZRR_TEST_FAILDROP='_w"' \
       ZRR_SQL="$HERE/fixtures/clean/migrations" ZRR_ORDER="$HERE/fixtures/clean/order.txt" ZRR_BEFORE_BASELINE="$HERE/fixtures/clean/before-baseline.txt" \
       ZRR_BASE=empty ZRR_SECURITY=0 "$HERE/run.sh" 2>&1); c5=$?
rid5=$(sed -n 's/^run id: \(zrr[a-z0-9]*\)$/\1/p' <<< "$out5" | head -1)
if [ "$c5" != 0 ] && grep -q "FAIL cleanup: database ${rid5}_w could not be dropped" <<< "$out5" && ! grep -q "RESULT: PASSED" <<< "$out5" \
   && [ "$(grep -c '^RESULT:' <<< "$out5")" = 1 ] && grep -q '^RESULT: FAILED' <<< "$out5"; then ok "cleanup: a database the run made that can't be dropped fails the run, by name, and no PASSED is printed"
else bad "cleanup: a failed drop was ignored (exit $c5): $(grep -E 'RESULT|cleanup' <<< "$out5" | head -3)"; fi
[ -n "$rid5" ] && "$REALPSQL" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists ${rid5}_w" > /dev/null
PS=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres)
sfrom="zrrtest_sg$TID"; spre="zu${TID}_"; first=$(basename "$(ls "$REPO"/tests/security/*_test.sql | head -1)" _test.sql)
own_make $sfrom
out6=$(PATH="$HERE/fixtures/drop_shim:$PATH" ZRR_TEST_REAL_PSQL="$REALPSQL" ZRR_TEST_FAILDROP="\"$spre$first\"" ZSEC_FROM=$sfrom ZSEC_PREFIX=$spre "$REPO/tests/security/run.sh" 2>&1); c6=$?
if [ "$c6" != 0 ] && grep -q "FAIL cleanup: $spre$first could not be dropped" <<< "$out6"; then ok "security suite: a copy it made that can't be dropped is reported and fails the suite"
else bad "security suite: a failed drop of its copy was ignored (exit $c6): $(grep -E 'cleanup|PASSED|FAILED' <<< "$out6" | head -3)"; fi
# the copies the suite made under this run's unique prefix (none existed before: the prefix is this run's own id); the
# suite left the one its stand-in refused to drop
for t in "$REPO"/tests/security/*_test.sql; do d=$spre$(basename "$t" _test.sql)
  [ -n "$("${PS[@]}" -c "select 1 from pg_database where datname = '$d'")" ] && "${PS[@]}" -c "drop database \"$d\" with (force)" > /dev/null; done
own_drop $sfrom

# 27. CodeAnt P2 on #288 (the coordinator's root check): each pending file and its rollback take a shared schema lock first
# (the lock statement itself, not a mention of it); a missing one is a named finding, and the file is still applied
rehearse lock_missing
if [ "$CODE" = 1 ] && has "LOCK zrrfx_nolock: apply: no shared schema lock first" && has "LOCK zrrfx_nolock: rollback: no shared schema lock first" \
   && has "PASS zrrfx_nolock: apply" && ! has "LOCK zrrfx_locked:" && has "PASS zrrfx_locked: apply" && has ", 0 failed, 2 lock findings (1 apply, 1 rollback)"; then
  ok "lock: a file or rollback without the shared schema lock first is named; one with it (after the read committed check, or in a DO block) passes"
else bad "lock: not reported as expected (exit $CODE)"; show lock_missing; fi
cleaned "lock missing"
rehearse clean
! has "no shared schema lock" && has ", 0 lock findings" && ok "lock: the clean fixture (every file locked) has no lock finding" || { bad "lock: a locked fixture was flagged"; show clean; }
# senior review on #284: lock findings are counted and listed apart from the other failures, so a real failure never
# hides among them: here one of each
rehearse lock_and_fail
if [ "$CODE" = 1 ] && has ", 1 failed, 2 lock findings (1 apply, 1 rollback)" && has "FAIL zrrfx_once2: second run (DB-2)" && has "LOCK FINDINGS (tracked follow-up, 2):" \
   && ! grep -q "^FAIL zrrfx_nolock" "$OUT"; then ok "lock: lock findings are counted and listed apart from the real failure"
else bad "lock: lock findings and failures not kept apart (exit $CODE)"; show lock_and_fail; fi
cleaned "lock and fail"
cleaned "clean, lock"

# 28. CodeAnt P2 on #284: before the lock, only the read committed check in its exact form (one that also reads the catalog
# is flagged), and the lock always after it (a lock with no read committed check before it is flagged: under
# repeatable read the snapshot would predate the lock wait)
rehearse lock_iso
if [ "$CODE" = 1 ] && has "LOCK zrrfx_isocat: apply: no shared schema lock first" && has "LOCK zrrfx_noiso: apply: no shared schema lock first" \
   && ! has "LOCK zrrfx_isocat: rollback" && ! has "LOCK zrrfx_noiso: rollback"; then
  ok "lock: a read committed check that also reads the catalog, and a lock with no check before it, are flagged; the exact form passes"
else bad "lock: the read committed check was not held to its exact form (exit $CODE)"; show lock_iso; fi
cleaned "lock iso"
# CodeAnt P2 on #284: a DO block whose first statement is the lock may declare variables, but none with an initializer
# (:=, = or DEFAULT): an initializer runs before the lock. The finding's example is refused; plain declarations pass
VT=$(mktemp -d)
hdr="begin;
do \$\$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end \$\$;"
printf '%s\n%s\n' "$hdr" "do \$\$ declare seen boolean := to_regclass('public.zz') is not null; begin perform pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0)); end \$\$;
commit;" > "$VT/init.sql"
printf '%s\n%s\n' "$hdr" "do \$\$ declare n int default (select count(*) from pg_class); begin perform pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0)); end \$\$;
commit;" > "$VT/default.sql"
printf '%s\n%s\n' "$hdr" "do \$\$ declare seen boolean; d text; begin perform pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0)); seen := true; end \$\$;
commit;" > "$VT/plain.sql"
r1=$(python3 "$REPO/sql/rollback/validate.py" --lock "$VT/init.sql" 2>&1); c1=$?
r2=$(python3 "$REPO/sql/rollback/validate.py" --lock "$VT/default.sql" 2>&1); c2=$?
r3=$(python3 "$REPO/sql/rollback/validate.py" --lock "$VT/plain.sql" 2>&1); c3=$?
[ $c1 -ne 0 ] && [ $c2 -ne 0 ] && [ $c3 -eq 0 ] \
  && ok "lock: a declaration with an initializer (:= or DEFAULT) before the lock is refused; plain declarations pass" \
  || bad "lock: initializers before the lock (exit $c1 $c2 $c3: $r1 | $r2 | $r3)"
rm -rf "$VT"

# 29. CodeAnt P2 on #284: a sequence's state is compared too: a file that takes a sequence value on every run is not safe to
# run twice (DB-2)
rehearse seq_burn
if [ "$CODE" = 1 ] && has "FAIL zrrfx_burn: second run (DB-2) changed the rows" && has "seq:public.zrrfx_burn"; then
  ok "rows: a second run that takes a sequence value is reported, naming the sequence"
else bad "rows: a sequence moved by a second run passed (exit $CODE)"; show seq_burn; fi
cleaned "sequence burn"
# the sequence's whole state (CodeAnt P2 on #284): is_called, and the value a not yet called sequence hands out next
# (pg_sequences shows null for both while is_called is false). A file flipping setval(s, 1, true) and setval(s, 1, false),
# and one moving setval(s, n + 1, false), are each reported by their second run
rehearse seq_called --keep-going
if [ "$CODE" = 1 ] && has "FAIL zrrfx_seq_toggle: second run (DB-2) changed the rows" && has "FAIL zrrfx_seq_pending: second run (DB-2) changed the rows" \
   && has "seq:public.zrrfx_seq_pending"; then
  ok "rows: a second run that changes only a sequence's is_called, or its next value while not called, is reported"
else bad "rows: a sequence's is_called or pending value change passed (exit $CODE)"; show seq_called; fi
cleaned "sequence is_called"
# default privileges by role (CodeAnt P2 on #284): two roles' empty default ACLs read the same without the role; a rollback
# that moves one from anon to authenticated is reported
rehearse dacl_role --keep-going
if [ "$CODE" = 1 ] && has "FAIL zrrfx_dacl_swap: rollback not exact" && has "d|*|r|role=authenticated"; then
  ok "schema: a rollback that moves a default privilege to another role is reported, naming the role"
else bad "schema: a default privilege moved to another role passed (exit $CODE)"; show dacl_role; fi
cleaned "default privileges by role"
# partitions (CodeAnt P2 on #284): a rollback that leaves a table attached as a partition is reported, with its bound
rehearse partition_left --keep-going
if [ "$CODE" = 1 ] && has "FAIL zrrfx_part_attach: rollback not exact" && has "i|public.zrrfx_child|public.zrrfx_parent|FOR VALUES FROM (1) TO (100)"; then
  ok "schema: a partition left attached by a rollback is reported, with its parent and bound"
else bad "schema: a partition left attached passed (exit $CODE)"; show partition_left; fi
cleaned "partition left"
# catalog properties a rollback could change unseen (CodeAnt P2s on #284 and the coordinator's audit): a partition key
# and strategy, an enum's owner and grants, a domain's grants, a comment, a column's storage and statistics target, a
# rule, a publication's tables, an event trigger's state, an extended statistics object, a collation, the index a table
# is clustered on and a database setting. Each file's rollback does nothing, so each must fail the exact comparison
rehearse catalog_drift --keep-going
cat_missed=""
for n in zrrfx_cat_partkey zrrfx_cat_enum_owner zrrfx_cat_enum_grant zrrfx_cat_domain_grant zrrfx_cat_comment zrrfx_cat_column \
         zrrfx_cat_rule zrrfx_cat_pub zrrfx_cat_evt zrrfx_cat_stat zrrfx_cat_coll zrrfx_cat_cluster zrrfx_cat_dbset; do
  has "FAIL $n: rollback not exact" || cat_missed="$cat_missed $n"
done
if [ "$CODE" = 1 ] && [ -z "$cat_missed" ] && has "partkey=LIST (id)" && has "e|zrrfx_mood|owner=anon|"; then
  ok "schema: 13 catalog changes a rollback leaves (partition key, enum owner and grant, domain grant and more) are each reported"
else bad "schema: catalog changes left by a rollback passed unseen (exit $CODE):$cat_missed"; show catalog_drift; fi
cleaned "catalog drift"
# the next round (the coordinator, after the backend specialist's review of #284): all triggers disabled (the
# foreign key checks too), an aggregate, an unnamed scheduled job moved to another user and database, a materialized
# view populated, a grant on a built-in function, TOAST options, a comment on the run's own database, a large object
# grant, foreign data wrapper, server and foreign table options; and the tenant specialist's negative cases: a policy
# loosened, a table grant, a column grant, a function EXECUTE grant. Every change stays inside the run's own database
rehearse catalog_drift2 --keep-going
cat_missed=""
for n in zrrfx_cat2_trigall zrrfx_cat2_agg zrrfx_cat2_cron zrrfx_cat2_mv zrrfx_cat2_catacl zrrfx_cat2_toast zrrfx_cat2_dbcomment \
         zrrfx_cat2_lo zrrfx_cat2_fdwopts zrrfx_cat2_policy zrrfx_cat2_tgrant zrrfx_cat2_cgrant zrrfx_cat2_fgrant; do
  has "FAIL $n: rollback not exact" || cat_missed="$cat_missed $n"
done
if [ "$CODE" = 1 ] && [ -z "$cat_missed" ] && has "zrrfx_child2_parent_id_fkey" && has "A|zrrfx_sum(integer)|owner=postgres|" && has "j|id:1|"; then
  ok "schema: 13 more changes a rollback leaves (disabled foreign key triggers, an aggregate, a job, grants and options) are each reported"
else bad "schema: changes left by a rollback passed unseen (exit $CODE):$cat_missed"; show catalog_drift2; fi
# one fixture per property (the coordinator's checklist on #284), each alone in its file, so no other read can report it:
# a window function's definition; a scheduled job's user alone, its database alone, and a job with no name (named by its
# id); a large object's owner; a wrapper's, a server's and a foreign table's options, each alone; the run's own
# database marked as a template
cat_missed=""
for n in zrrfx_cat2_window zrrfx_cat2_cron_user zrrfx_cat2_cron_db zrrfx_cat2_cron_noname zrrfx_cat2_loowner \
         zrrfx_cat2_fdwopt zrrfx_cat2_srvopt zrrfx_cat2_ftopt zrrfx_cat2_dbtemplate; do
  has "FAIL $n: rollback not exact" || cat_missed="$cat_missed $n"
done
if [ "$CODE" = 1 ] && [ -z "$cat_missed" ] && has "f|zrrfx_win()|" && has "j|zrrfx_named|" && has "|user=anon|" && has "|database=zrrother" \
   && has "j|id:1|5 * * * *|" && has "L|4242424|owner=anon|" && has "options=zrr_w2=1,zrr_w=1" && has "template=true"; then
  ok "schema: 9 single-property changes a rollback leaves (a window function, a job's user, database and unnamed schedule, a large object's owner, each kind of foreign option, the template flag) are each reported"
else bad "schema: single-property changes left by a rollback passed unseen (exit $CODE):$cat_missed"; show catalog_drift2; fi
cleaned "catalog drift 2"
# allowed connections (datallowconn, on the D line): Postgres refuses to turn them off for the database a session is
# connected to, so a file applied to the run's own database can't leave them off; the apply fails and is reported
rehearse db_noconn --keep-going
if [ "$CODE" = 1 ] && has "FAIL zrrfx_noconn: apply" && has "cannot disallow connections for current database" && ! has "RESULT: PASSED"; then
  ok "schema: a file that tries to turn off connections to its own database fails at its apply (Postgres refuses it)"
else bad "schema: turning off connections to the run's database was not reported (exit $CODE)"; show db_noconn; fi
cleaned "database without connections"
# a sequence's last value and its is_called left changed by rollbacks that do nothing: the schema is the same, so the
# second apply's row comparison (seq: lines) reports each sequence the first apply moved and the second did not
rehearse seq_rollback --keep-going
if [ "$CODE" = 1 ] && has "PASS zrrfx_seq_moved: rollback exact" && has "FAIL second apply (after the rollback) changed other row counts than the first" \
   && has "seq:public.zrrfx_seqhost_id_seq|+500|+0" && has "seq:public.zrrfx_seqhost_n_seq|+1|+0"; then
  ok "rows: rollbacks that leave a sequence's last value or is_called changed are reported at the second apply, naming each sequence"
else bad "rows: a sequence left changed by its rollback passed (exit $CODE)"; show seq_rollback; fi
cleaned "sequence rollback"
# a table a rollback keeps on purpose keeps its foreign key's internal triggers (on its own table and on the one it
# references) and the comments on it, its column and its constraint: found on the full rehearsal of #288, where ten
# kept tables were reported as inexact rollbacks for exactly these lines
rehearse kept_fk
if [ "$CODE" = 0 ] && has "KEPT zrrfx_kept_fk:" && has "PASS zrrfx_kept_fk: rollback exact" && has "PASS schema after the rollback matches"; then
  ok "keeps: a kept table's foreign key triggers and comments are kept with it, and the rollback is exact"
else bad "keeps: a kept table's foreign key triggers or comments were reported (exit $CODE)"; show kept_fk; fi
cleaned "kept foreign key"

# a declared kept index (#729, the backend specialist's F6): "keeps: index <name>" on a file whose rollback leaves an
# index on purpose (sql/zella_form_lead_match.sql's three, for a separate DROP INDEX CONCURRENTLY step). The index must
# exist after the apply; the rollback comparison leaves out exactly its lines; the second apply runs. An undeclared
# leftover index is still reported, and a declared index the apply never made fails
rehearse kept_index
if [ "$CODE" = 0 ] && has "KEPT zrrfx_ki_file: index zrrki_k_idx" && has "PASS zrrfx_ki_file: rollback exact" && has "PASS schema after the rollback matches" \
   && has "PASS second apply (after the rollback) reproduces the first"; then
  ok "keeps: a declared kept index is left out of the rollback comparison only, and the second apply runs"
else bad "keeps: a declared kept index was reported, or the second apply did not run (exit $CODE)"; show kept_index; fi
cleaned "kept index"
rehearse kept_index_undeclared
if [ "$CODE" = 1 ] && has "FAIL zrrfx_ki_file: rollback not exact" && has "public.zrrki_k_idx" && has "NOT RUN second apply"; then
  ok "keeps: an index a rollback leaves without a declaration is still reported"
else bad "keeps: an undeclared leftover index passed (exit $CODE)"; show kept_index_undeclared; fi
cleaned "undeclared kept index"
rehearse kept_index_never
if [ "$CODE" = 1 ] && has "FAIL zrrfx_ki_file: declared kept index zrrki_never_idx was not made by the apply"; then
  ok "keeps: a declared kept index the apply never made fails"
else bad "keeps: a declared kept index the apply never made passed (exit $CODE)"; show kept_index_never; fi
cleaned "kept index never made"
# a kept table is kept exactly as the apply left it (the coordinator's ruling on #284; TEN-5, NN-6, NN-11): a rollback
# that turns its foreign key checks off (on the kept child and its parent), leaves its user trigger disabled, turns row
# security off, grants it to anon or loosens its policy is reported, even where the apply turns them on again on every
# run; kept_fk above stays exact
rehearse kept_weakened --keep-going
kw_missed=""
for n in zrrfx_kw_fk zrrfx_kw_trg zrrfx_kw_rls zrrfx_kw_grant zrrfx_kw_policy; do has "FAIL $n: rollback not exact" || kw_missed="$kw_missed $n"; done
if [ "$CODE" = 1 ] && [ -z "$kw_missed" ] && has '"RI_FKey_check_ins"|type=5|D' && has '"RI_FKey_noaction_del"|type=9|D' && has "suppress_redundant_updates_trigger()|D" \
   && has "r|public.zrrfx_kwrls|r|owner=postgres|rls=false|" && has "anon=r/postgres" && has "zrrfx_kw_own|PERMISSIVE|authenticated|SELECT|true|"; then
  ok "keeps: a kept table weakened by its rollback (foreign key checks or a trigger off, row security off, a grant, a policy) is reported, 5 of 5"
else bad "keeps: a weakened kept table passed (exit $CODE):$kw_missed"; show kept_weakened; fi
cleaned "kept table weakened"
# a declared column rename on a kept table (the coordinator's ruling on #284): "keeps: ...; rename: t.old -> new; <reason>".
# Done exactly, the rollback is exact; with an extra grant, or not declared, it is reported; a malformed, unknown or
# meaningless declaration fails the order check before any database is made
rehearse kept_rename --keep-going
if [ "$CODE" = 1 ] && has "PASS zrrfx_kr_ok: rollback exact" && has "RENAMED zrrfx_kr_ok:" && has "FAIL zrrfx_kr_extra: rollback not exact (" \
   && has "anon=r/postgres" && has "FAIL zrrfx_kr_undeclared: rollback not exact" && has "k|zrrkrc_grand.zrrkrc_grand_c_owner_fkey|FOREIGN KEY (c_owner) REFERENCES zrrkrc_child(archived_owner_id)"; then
  ok "keeps: a declared rename done exactly is exact (named by indexes, constraints, foreign keys, a policy, a trigger, a generated column, a sequence); with an extra grant, or undeclared, it is reported"
else bad "keeps: a declared or undeclared rename was not judged as ruled (exit $CODE)"; show kept_rename; fi
cleaned "kept rename"
rehearse kept_rename_bad
if [ "$CODE" = 1 ] && has "FAIL order: zrrfx_krb_a: unknown or malformed declaration" && has "FAIL order: zrrfx_krb_b: rename of zrrkrx_other.a, a table this file does not keep whole" \
   && has "FAIL order: zrrfx_krb_c: rename of zrrkrx_t.a, a table this file does not keep whole" && has "FAIL order: zrrfx_krb_d: rename of zrrkrx_t.a to the same name" \
   && has "FAIL order: zrrfx_krb_e: unknown or malformed declaration" && ! grep -q "^created database " "$OUT"; then
  ok "keeps: malformed, unknown or meaningless rename declarations fail the order check, nothing created (5 of 5)"
else bad "keeps: a bad rename declaration was accepted (exit $CODE)"; show kept_rename_bad; fi
# the tenant specialist's probe R1 on #284: a declared rename onto a column that exists after the apply (here after
# the rollback dropped it), or of a column that isn't there, is refused against the after-apply snapshot; the dropped
# kept column is reported as missing. And kept lines gone after a rollback (a policy, an index, a grant) are reported
rehearse kept_rename_onto --keep-going
if [ "$CODE" = 1 ] && has "FAIL zrrfx_kro: declared rename zrrkro_t.secret -> note: after the apply zrrkro_t already has a column note" \
   && has "FAIL zrrfx_krm: declared rename zrrkrm_t.nothere -> other: after the apply zrrkrm_t has no column nothere" \
   && has "FAIL zrrfx_kro: rollback not exact" && has "    missing c|public.zrrkro_t.secret|" && ! has "RENAMED zrrfx_kro:"; then
  ok "keeps: a rename onto an existing column, or of a missing one, is refused; the dropped kept column is reported"
else bad "keeps: a rename onto an existing column passed (exit $CODE)"; show kept_rename_onto; fi
cleaned "kept rename onto a column"
rehearse kept_dropped --keep-going
if [ "$CODE" = 1 ] && has "FAIL zrrfx_kd: rollback not exact" && has "    missing p|public.zrrkd_t.zrrkd_own|" && has "    missing i|public.zrrkd_t_owner_idx|" \
   && has "    missing r|public.zrrkd_t|"; then
  ok "keeps: a kept table's policy, index and grant dropped by its rollback are each reported as missing"
else bad "keeps: kept lines dropped by a rollback passed (exit $CODE)"; show kept_dropped; fi
cleaned "kept lines dropped"
# the backend specialist's kfx variant on #284: a kept table whose apply adds its foreign key and policy behind an
# existence guard, and whose rollback drops both: the key, its internal triggers and the policy are reported missing
rehearse kept_dropped_fk --keep-going
if [ "$CODE" = 1 ] && has "FAIL zrrfx_kdf_b: rollback not exact" && has "    missing k|zrrkdf_child.zrrkdf_child_parent_fkey|" \
   && has '    missing T|zrrkdf_parent|zrrkdf_child.zrrkdf_child_parent_fkey|"RI_FKey_noaction_del"' && has "    missing p|public.zrrkdf_child.zrrkdf_own|"; then
  ok "keeps: a kept table's foreign key and policy dropped by its rollback are reported, even when the apply re-adds them behind a guard"
else bad "keeps: a dropped kept foreign key or policy passed (exit $CODE)"; show kept_dropped_fk; fi
cleaned "kept foreign key dropped"
# the security suite's completion marker (CodeAnt P2 on #284): a suite that prints one FAIL and stops early, or whose
# marker counts fewer tests than it holds, is no result and fails the rehearsal
for c in security_aborted security_short; do
  ZRR_SQL="$HERE/fixtures/clean/migrations" ZRR_ORDER="$HERE/fixtures/clean/order.txt" ZRR_BEFORE_BASELINE="$HERE/fixtures/clean/before-baseline.txt" ZRR_BASE=empty \
    ZRR_SECURITY_SUITE="$HERE/fixtures/$c/suite.sh" "$HERE/run.sh" > "$OUT" 2>&1; CODE=$?
  want="printed no completion marker"; [ $c = security_short ] && want="does not count its 2 tests"
  if [ "$CODE" = 1 ] && has "FAIL security suite on the base: no result" && has "$want" && ! has "RESULT: PASSED"; then
    ok "security: $c (a suite that stops part way, or miscounts its tests) fails the rehearsal as no result"
  else bad "security: $c was taken as a result (exit $CODE)"; show $c; fi
  cleaned "$c"
done
# a test whose setup (its database copy or restore) fails, on the base and the result alike, is a harness error that
# fails the rehearsal with nothing compared, never a test that "already fails on production" (the tenant specialist's
# advisory on #284)
ZRR_SQL="$HERE/fixtures/clean/migrations" ZRR_ORDER="$HERE/fixtures/clean/order.txt" ZRR_BEFORE_BASELINE="$HERE/fixtures/clean/before-baseline.txt" ZRR_BASE=empty \
  ZRR_SECURITY_SUITE="$HERE/fixtures/security_setup_failed/suite.sh" "$HERE/run.sh" > "$OUT" 2>&1; CODE=$?
if [ "$CODE" = 1 ] && has "FAIL security suite on the base: no result: the setup of fixture_setup failed (copy or restore)" \
   && ! has "PASS security suite" && ! has "NOTE security suite"; then
  ok "security: a test whose setup copy fails on both sides fails the rehearsal as a harness error, nothing compared"
else bad "security: a test whose setup failed was compared or passed (exit $CODE)"; show security_setup_failed; fi
cleaned "security setup failed"
# the real suite ends with the marker (read without running it: its last lines)
grep -q 'echo "SECURITY SUITE COMPLETE: ran=$SEC_RAN of=$SEC_TOTAL"' "$REPO/tests/security/run.sh" \
  && ok "security: tests/security/run.sh prints its completion marker after its last test" || bad "security: tests/security/run.sh has no completion marker"
# materialized views' rows are compared (CodeAnt P2 on #284): a second run that changes only a view's contents is reported
rehearse matview_rows --keep-going
if [ "$CODE" = 1 ] && has "FAIL zrrfx_mvrows: second run (DB-2) changed the rows:" && has "public.zrrfx_mvrows|1|"; then
  ok "rows: a second run that changes only a materialized view's contents is reported"
else bad "rows: a materialized view's changed contents passed (exit $CODE)"; show matview_rows; fi
cleaned "materialized view rows"
# a declared rename of a column on a table that existed before the file (CodeAnt on #284): the old column's line is
# expected to go, so the correct rollback (which drops the index its file added) passes; the index left and an extra
# grant on that table are reported
rehearse kept_rename_pre --keep-going
if [ "$CODE" = 1 ] && has "PASS zrrfx_krp_ok: rollback exact" && has "FAIL zrrfx_krp_extra: rollback not exact" && has "anon=r/postgres" && has "+ i|public.zrrkrp_b_owner_idx"; then
  ok "keeps: a declared rename on a table that existed before passes (the index its file added dropped); the index left and an extra grant are reported"
else bad "keeps: a declared rename on a pre-existing table was misjudged (exit $CODE)"; show kept_rename_pre; fi
cleaned "kept rename on a pre-existing table"
# a table that existed before the file and is declared kept must come back as it was before the apply, not as the apply
# left it (the tenant specialist's probe G on #284; QA-5, DB-4, SEC-8): row security turned off with a grant to anon, and
# an allow-everything policy the file adds, are each reported though the table is kept
rehearse kept_pre_weakened --keep-going
if [ "$CODE" = 1 ] && has "FAIL zrrfx_kpw_loose: rollback not exact" && has "rls=false" && has "anon=r/postgres" \
   && has "FAIL zrrfx_kpw_pol: rollback not exact" && has "zrrkpw_all" && ! has "RESULT: PASSED"; then
  ok "keeps: a kept table that existed before must be restored as before the apply (row security, grant, new policy reported)"
else bad "keeps: a loosened pre-existing kept table passed as exact (exit $CODE)"; show kept_pre_weakened; fi
cleaned "kept pre-existing table loosened"
# the same, from the backend specialist's probe on #284: the apply drops the pre-existing kept table's policy, turns its
# row security off and adds an index; each is reported (the policy as before the apply, gone after the rollback)
rehearse kept_pre_policy_dropped
if [ "$CODE" = 1 ] && has "FAIL zrrfx_kpd_weak: rollback not exact" && has "- p|public.zrrkpd_t.zrrkpd_p|" && has "rls=false" \
   && has "zrrkpd_i" && ! has "RESULT: PASSED"; then
  ok "keeps: a pre-existing kept table whose policy is dropped, row security turned off and index added is reported"
else bad "keeps: a pre-existing kept table that lost its policy passed as exact (exit $CODE)"; show kept_pre_policy_dropped; fi
cleaned "kept pre-existing table lost its policy"
# a declared rename on a table that existed before the file never takes anything from after the apply (the tenant
# specialist's probes H_polren and H_grantren on #284; QA-5, SEC-8): an anon policy, an anon column grant and an index the
# apply added on the renamed column, each left by a rollback that only renames, are each reported
rehearse kept_rename_pre_loose --keep-going
if [ "$CODE" = 1 ] && has "FAIL zrrfx_krl_pol: rollback not exact" && has "zrrkrl_p_loose|PERMISSIVE|anon" \
   && has "FAIL zrrfx_krl_grant: rollback not exact" && has "anon=r/" && has "FAIL zrrfx_krl_idx: rollback not exact" && has "zrrkrl_i_owner_idx" \
   && has "PASS zrrfx_krl_base: rollback exact" && ! has "RESULT: PASSED"; then
  ok "keeps: on a pre-existing table with a declared rename, a policy, a column grant or an index the apply added is reported"
else bad "keeps: something the apply added on a renamed pre-existing column passed (exit $CODE)"; show kept_rename_pre_loose; fi
cleaned "kept rename on a pre-existing table, leftovers"
# the Supabase roles' comments (a lines): never changed by a test (they are server wide, conduct 19), so the read is
# checked read only: each role's line carries the md5 of its comment, or nothing when it has none
ROLEC=$(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -f "$HERE/schema.sql" 2>/dev/null | grep -E '^a\|[a-z_]+\|super=' | sed -E 's/^a\|([a-z_]+)\|.*\|comment=([0-9a-f]*)$/\1=\2/' | LC_ALL=C sort | tr '\n' ' ')
WANTC=$(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "select string_agg(rolname || '=' || coalesce(md5(shobj_description(oid, 'pg_authid')), ''), ' ' order by rolname) || ' '
  from pg_roles where rolname in ('anon', 'authenticated', 'service_role', 'authenticator', 'supabase_auth_admin')")
[ -n "$WANTC" ] && [ "$ROLEC" = "$WANTC" ] && ok "schema: each Supabase role's line carries its comment (read only: $(echo "$WANTC" | wc -w) roles)" \
  || bad "schema: the role comment read [$ROLEC] is not [$WANTC]"
# a database whose OID can't be read is never taken as gone or as this run's (CodeAnt P2 on #284): a lookup that fails
# when the run records its database, or when it cleans up, is a cleanup failure that fails the run, and the database is
# left for a person to drop by its exact name. Here a stand-in psql fails those lookups
REALP=$(command -v psql); CNT=$(mktemp)
oidrun() { echo 0 > "$CNT"; PATH="$HERE/fixtures/psql_oid_fail:$PATH" ZRR_REAL_PSQL=$REALP ZRR_OID_COUNT=$CNT ZRR_OID_FAIL_FROM=$1 rehearse clean; }
leftover() { local rid; rid=$(sed -n 's/^run id: \(zrr[a-z0-9]*\)$/\1/p' "$OUT" | head -1)
  [ -n "$rid" ] && psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "alter database \"${rid}_w\" is_template false" -c "drop database if exists \"${rid}_w\" with (force)" > /dev/null 2>&1; }
oidrun 2
if [ "$CODE" = 1 ] && has "FAIL cleanup: database" && has "its OID could not be read" && has "RESULT: FAILED"; then
  ok "cleanup: a database whose OID can't be read when it is made fails the run, never recorded as this run's"
else bad "cleanup: an unreadable OID at creation passed (exit $CODE)"; show oid_at_create; fi
leftover
oidrun 999999; total=$(cat "$CNT")
oidrun $((total - 1))
if [ "$CODE" = 1 ] && has "FAIL cleanup: database" && has "could not be checked" && has "RESULT: FAILED"; then
  ok "cleanup: a database that can't be checked at cleanup fails the run, never taken as already gone"
else bad "cleanup: an unverifiable database at cleanup passed (exit $CODE)"; show oid_at_cleanup; fi
leftover
# and on the production build path (CodeAnt P2 on #284): the base is built, then the lookup of its OID fails; that is
# a cleanup failure that stops the run, never a silent skip that leaves the base unrecorded
fxc="$HERE/fixtures/clean"; echo 0 > "$CNT"
PATH="$HERE/fixtures/psql_oid_fail:$PATH" ZRR_REAL_PSQL=$REALP ZRR_OID_COUNT=$CNT ZRR_OID_FAIL_FROM=2 \
  ZRR_SQL="$fxc/migrations" ZRR_ORDER="$fxc/order.txt" ZRR_BEFORE_BASELINE="$fxc/before-baseline.txt" ZRR_SECURITY=0 "$HERE/run.sh" > "$OUT" 2>&1; CODE=$?
if [ "$CODE" = 1 ] && has "FAIL cleanup: after the base build, whether database" && ! has "RESULT: PASSED"; then
  ok "cleanup: on the production build path, a failed OID lookup after the build stops the run as a cleanup failure"
else bad "cleanup: a failed OID lookup after the production build was skipped (exit $CODE)"; show oid_after_build; fi
# and nothing the build made for itself is left behind (the backend specialist on #288): no working database of its
# template (build_live names them zb<md5 of the template name>_n.. or _o..), whatever psql its caller put first
rid=$(sed -n 's/^run id: \(zrr[a-z0-9]*\)$/\1/p' "$OUT" | head -1); wh=$(printf '%s' "${rid}_w" | md5sum | cut -c1-8)
wleft=$(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "select coalesce(string_agg(datname, ' '), '') from pg_database where datname ~ '^zb${wh}_[no]'")
[ -n "$rid" ] && [ -z "$wleft" ] && ok "cleanup: the production build path leaves no working database of the build's own" \
  || bad "cleanup: the build left its working databases: ${wleft:-no run id}"
leftover
# the same in the security suite itself (tests/security/run.sh): a copy whose OID can't be read when it is made is a
# cleanup failure that stops the suite, never recorded as its own. Run-unique names (conduct 19); this test drops the
# copy it caused by its exact name
SID="zrrsec${TID:0:6}"; SFROM="${SID}_from"
# nothing under this run's prefix may exist before: the copies matched below are then provably this run's
[ -z "$(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "select 1 from pg_database where datname like '${SID}\_%' limit 1")" ] \
  || { bad "security suite: databases under this run's prefix ${SID}_ already exist; left as they are"; echo; echo "$passes passed, $fails failed"; exit 1; }
own_make "$SFROM"
NT=$(ls "$HERE"/../security/*_test.sql | wc -l); echo 0 > "$CNT"
PATH="$HERE/fixtures/psql_oid_fail:$PATH" ZRR_REAL_PSQL=$REALP ZRR_OID_COUNT=$CNT ZRR_OID_FAIL_FROM=$((NT + 2)) \
  ZSEC_FROM="$SFROM" ZSEC_PREFIX="${SID}_" "$HERE/../security/run.sh" > "$OUT" 2>&1; CODE=$?
if [ "$CODE" = 1 ] && has "FAIL cleanup: ${SID}_" && has "its OID could not be read"; then
  ok "security suite: a copy whose OID can't be read stops the suite as a cleanup failure, never recorded as its own"
else bad "security suite: an unreadable OID passed (exit $CODE)"; show security_oid; fi
for d in $(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "select datname from pg_database where datname like '${SID}\_%'"); do
  psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database \"$d\" with (force)" > /dev/null; done
rm -f "$CNT"
# 30. sample data (owner decision D-134): two businesses' rows in the run's own copy; an apply that deletes one and a
# rollback that changes one are failures; the data goes with the copy at the end, and the run checks nothing is left
fx="$HERE/fixtures/sample_loss"
ZRR_SQL="$fx/migrations" ZRR_ORDER="$fx/order.txt" ZRR_BEFORE_BASELINE="$fx/before-baseline.txt" ZRR_BASE=empty ZRR_SECURITY=0 \
  ZRR_SAMPLE="$fx/sample.sql" "$HERE/run.sh" > "$OUT" 2>&1; CODE=$?
if [ "$CODE" = 1 ] && has "SAMPLE loaded" && has "FAIL zrrfx_trim: apply lost sample data" && has "public.customers 5a5a0000-0000-4000-8000-0000000000b1" \
   && has "FAIL zrrfx_rename: rollback changed sample data" && has "name" \
   && has "PASS sample data: removed with this run's databases"; then
  ok "sample data: a lost row at an apply and a changed value at a rollback fail the run; the data is removed with the copy"
else bad "sample data: loss not reported or not removed (exit $CODE)"; show sample_loss; fi
cleaned "sample data"
ZRR_SAMPLE="$HERE/fixtures/sample_loss/sample.sql" rehearse clean
if [ "$CODE" = 0 ] && has "SAMPLE loaded" && has "PASS zrrfx_alpha: apply: sample data kept" && has "PASS zrrfx_alpha: rollback: sample data kept" && has "PASS sample data: removed with this run's databases"; then
  ok "sample data: files that keep every sample row pass"
else bad "sample data: a clean run with sample data did not pass (exit $CODE)"; show clean_sample; fi
cleaned "sample data, clean"

# 31. sample data is checked after every successful run of a file, its second run and the re-apply too (CodeAnt on #695)
ZRR_SAMPLE="$HERE/fixtures/sample_loss/sample.sql" rehearse sample_rerun
if [ "$CODE" = 1 ] && has "FAIL zrrfx_rerun: second run (DB-2) changed sample data" && has "name"; then
  ok "sample data: a second run that changes a sample value fails the run"
else bad "sample data: a change made by a second run passed (exit $CODE)"; show sample_rerun; fi
cleaned "sample data, second run"

# 32. the seed must load what it promises (CodeAnt on #695): a business or rows missing from it stop the run, and the
# check that nothing of the run is left runs on that early exit too
ZRR_SAMPLE="$HERE/fixtures/sample_short/sample.sql" rehearse clean
if [ "$CODE" = 1 ] && has "FAIL sample data: the seed did not load what it names" && has "5a5a0000-0000-4000-8000-00000000000b" && has "public.customers" \
   && has "PASS sample data: removed with this run's databases"; then
  ok "sample data: a seed missing a business or rows is refused, and the early exit still checks nothing is left"
else bad "sample data: a short seed was accepted, or its early exit left no removal check (exit $CODE)"; show sample_short; fi
cleaned "sample data, short seed"

# 33. the seed is checked row by row (CodeAnt on #695): a seed that loads as many rows as it promises, but not the rows
# its "-- sample row ids:" line names, is refused
ZRR_SAMPLE="$HERE/fixtures/sample_wrongid/sample.sql" rehearse clean
if [ "$CODE" = 1 ] && has "FAIL sample data: the seed did not load what it names" && has "public.customers row 5a5a0000-0000-4000-8000-0000000000b1" \
   && has "PASS sample data: removed with this run's databases"; then
  ok "sample data: a seed missing a named row is refused even when the counts are met"
else bad "sample data: a seed missing a named row was accepted (exit $CODE)"; show sample_wrongid; fi
cleaned "sample data, wrong row"

# 34. sample values are read in one fixed form (CodeAnt on #695): a file that only changes the database's time zone
# setting (and a rollback that resets it) changes no sample value
ZRR_SAMPLE="$HERE/fixtures/sample_tz/sample.sql" rehearse sample_tz
if [ "$CODE" = 0 ] && has "PASS zrrfx_tz: apply: sample data kept" && has "PASS zrrfx_tz: rollback: sample data kept"; then
  ok "sample data: a time zone setting change is not reported as changed values"
else bad "sample data: a time zone setting change was reported as changed sample data (exit $CODE)"; show sample_tz; fi
cleaned "sample data, time zone"

# 35. the end of run removal check is marked done only once it has run (CodeAnt nitpick on #695): an INT or TERM during
# the drops leaves it to finish(), which then checks that nothing is left
blk=$(sed -n '/^# ---- removal (D-134)/,/^result$/p' "$HERE/run.sh")
if [ -n "$blk" ] && [ "$(printf '%s\n' "$blk" | grep -n 'REMOVAL_CHECKED=1' | cut -d: -f1)" -gt "$(printf '%s\n' "$blk" | grep -n 'left=$(sample_left)' | cut -d: -f1)" ] 2> /dev/null; then
  ok "sample data: the removal check is marked done only after it ran, so an interrupted removal is checked on exit"
else bad "sample data: the removal check is marked done before the drops (an interrupted removal goes unchecked)"; fi

# 5b. the column stamp of newer Postgres minors (pg_attver, 16.16): its number differs each time a column is made, so it is
# not a difference; a real column option still is. This server may not stamp, so the test writes the catalog itself
SDB=zrrst_$TID; own_make "$SDB" || exit 1
S=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$SDB")
"${S[@]}" -c "create table public.zst (a int, b int)" > /dev/null
snap() { "${S[@]}" -c "set allow_system_table_mods = on" -c "update pg_attribute set attoptions = '$1' where attrelid = 'public.zst'::regclass and attname = 'a'" > /dev/null && "${S[@]}" -f "$HERE/schema.sql" | md5sum; }
one=$(snap '{pg_attver=19330601352}'); two=$(snap '{pg_attver=19330601999}'); opt=$(snap '{pg_attver=19330601999,n_distinct=5}'); opt2=$(snap '{n_distinct=6,pg_attver=7}'); none=$(snap '{}')
if [ -n "$one" ] && [ "$one" = "$two" ]; then ok "column stamp: a column made again, with another stamp, is no difference"; else bad "column stamp: another number reads as a difference"; fi
if [ "$opt" != "$two" ] && [ "$opt" != "$opt2" ] && [ "$none" != "$one" ]; then ok "column stamp: a real column option, its value, and a missing stamp are still differences"; else bad "column stamp: a real option is missed"; fi
own_drop "$SDB"

# 6. the guard: a network host is refused before anything is created
ZPG_HOST=127.0.0.1 rehearse clean
if [ "$CODE" = 1 ] && has "REFUSED" && ! grep -q "^created database " "$OUT"; then ok "guard: a network host is refused, nothing created"
else bad "guard did not refuse a network host (exit $CODE)"; show guard; fi

[ "$RMISS" = 0 ] && ok "result line: each of the $RCASES rehearse runs printed exactly one RESULT line"
echo; echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
