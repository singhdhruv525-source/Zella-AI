#!/usr/bin/env bash
# Zella Voice: applies, to an ISOLATED database that already holds the recorded production state (tests/lib/build_live.sh,
# the baseline plus sql/MANIFEST), the files production has applied but the records still list as pending
# (docs/admin/deploy-order.d/). Read only against production on 20 Dec 2026 (docs/memory.d/2026-12-20-dr-assistant-rebuild.md):
# every new object of these files is there, and after them every public function, constraint and column of the isolated
# copy has production's definition. Without them a suite tests a state production no longer has.
# A file that has since moved to sql/MANIFEST (recorded) is skipped: build_live.sh already applied it, so this list
# empties itself as the records catch up. Never production (QA-1): the database must be one a test made.
#   tests/lib/applied_unrecorded.sh <db>      exit 1 (and the error) when a file fails
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
DB=${1:?database}
ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec}; ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtA -v ON_ERROR_STOP=1 -d "$DB")
# in deploy order (node scripts/deploy_order.mjs)
FILES="zella_call_attempts_cap zella_export_no_model zella_continue_plan_link zella_plan_change_on_effect
  zella_owner_plan_change zella_plan_limits_upgrade_now zella_call_answered zella_call_answered_readers
  zella_retention_30_days zella_vapi_recording_30_days zella_admin_no_caller_numbers zella_call_costs
  zella_recording_per_plan zella_business_ai_model zella_industry_owner_controls"
for f in $FILES; do
  grep -qE "^$f([[:space:]]|$)" "$REPO/sql/MANIFEST" && continue
  out=$("${P[@]}" -f "$REPO/sql/$f.sql" 2>&1) || { echo "applied_unrecorded: sql/$f.sql failed: $(grep -m2 ERROR <<< "$out")" >&2; exit 1; }
done
