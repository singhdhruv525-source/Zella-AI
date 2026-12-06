#!/usr/bin/env bash
# Tests for the release rehearsal (tests/release_rehearsal/run.sh) with throwaway fixtures (tests/release_rehearsal/
# fixtures; never sql/). Each case runs the rehearsal on an empty isolated database (ZRR_BASE=empty) without the
# security suite (ZRR_SECURITY=0), and checks what it reports, its exit code, and that it dropped every database it
# created. Isolated server only (tests/lib/isolated_guard.sh); never production (QA-1).
#   tests/release_rehearsal/test.sh        Exits 1 on any failure.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" zrrtest || exit 1
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
OUT=$(mktemp); trap 'rm -f "$OUT"' EXIT

rehearse() { # case, then extra arguments; leaves the output in $OUT and the exit code in $CODE
  local fx="$HERE/fixtures/$1"; shift
  ZRR_SQL="$fx/migrations" ZRR_ORDER="$fx/order.txt" ZRR_BEFORE_BASELINE="$fx/before-baseline.txt" ZRR_BASE=empty ZRR_SECURITY=0 \
    "$HERE/run.sh" "$@" > "$OUT" 2>&1
  CODE=$?
}
has() { grep -Fq -- "$1" "$OUT"; }
# every database this run named (its run id is printed first) is gone afterwards
cleaned() {
  local rid left; rid=$(sed -n 's/^run id: \(zrr[a-z0-9]*\)$/\1/p' "$OUT" | head -1)
  [ -n "$rid" ] || { bad "$1: the run printed no run id"; return; }
  left=$(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "select coalesce(string_agg(datname, ' '), '') || '.' from pg_database where datname like '${rid}\_%' or datname = '$rid'") \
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
   && has "FAIL order: zrrfx_one: a keep needs a reason"; then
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

# 17. sample data (owner decision D-134): two businesses' rows in the run's own copy; an apply that deletes one and a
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

# 18. sample data is checked after every successful run of a file, its second run and the re-apply too (CodeAnt on #695)
ZRR_SAMPLE="$HERE/fixtures/sample_loss/sample.sql" rehearse sample_rerun
if [ "$CODE" = 1 ] && has "FAIL zrrfx_rerun: second run (DB-2) changed sample data" && has "name"; then
  ok "sample data: a second run that changes a sample value fails the run"
else bad "sample data: a change made by a second run passed (exit $CODE)"; show sample_rerun; fi
cleaned "sample data, second run"

# 19. the seed must load what it promises (CodeAnt on #695): a business or rows missing from it stop the run, and the
# check that nothing of the run is left runs on that early exit too
ZRR_SAMPLE="$HERE/fixtures/sample_short/sample.sql" rehearse clean
if [ "$CODE" = 1 ] && has "FAIL sample data: the seed did not load what it names" && has "5a5a0000-0000-4000-8000-00000000000b" && has "public.customers" \
   && has "PASS sample data: removed with this run's databases"; then
  ok "sample data: a seed missing a business or rows is refused, and the early exit still checks nothing is left"
else bad "sample data: a short seed was accepted, or its early exit left no removal check (exit $CODE)"; show sample_short; fi
cleaned "sample data, short seed"

# 6. the guard: a network host is refused before anything is created
ZPG_HOST=127.0.0.1 rehearse clean
if [ "$CODE" = 1 ] && has "REFUSED" && ! grep -q "^created database " "$OUT"; then ok "guard: a network host is refused, nothing created"
else bad "guard did not refuse a network host (exit $CODE)"; show guard; fi

echo; echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
