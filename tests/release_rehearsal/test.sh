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
  left=$(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "select string_agg(datname, ' ') from pg_database where datname like '${rid}\_%' or datname = '$rid'")
  [ -z "$left" ] && ok "$1: every database of run $rid was dropped" || bad "$1: databases left behind: $left"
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

# 6. the guard: a network host is refused before anything is created
ZPG_HOST=127.0.0.1 rehearse clean
if [ "$CODE" = 1 ] && has "REFUSED" && ! grep -q "^created database " "$OUT"; then ok "guard: a network host is refused, nothing created"
else bad "guard did not refuse a network host (exit $CODE)"; show guard; fi

echo; echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
