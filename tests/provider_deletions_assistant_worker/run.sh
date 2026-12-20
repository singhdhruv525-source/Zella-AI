#!/usr/bin/env bash
# provider-deletions learns assistants (D-276 spec §3.5): the edge function's runOnce against the real deletion queue on
# an ISOLATED copy of production's structure (never production; QA-1), with a fake Vapi in memory. Applies the
# dedicated receptionist SQL files first (built, not applied). Nothing is sent anywhere.
# Run-unique names, claimed for the whole run (tests/lib/name_claim.sh); ZPG_TEMPLATE=<existing template> skips the
# template build (use a production-equal one). Never a shared template.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
ZSFX="$$_$RANDOM"; DB=${DB:-zdrd_$ZSFX}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zdrd_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
zclaim_build > /dev/null || { echo "FAIL build"; ZCLAIM_STATUS=1; exit 1; }
# production has files applied that the records still list as pending: the suite runs on what production really is
"$REPO/tests/lib/applied_unrecorded.sh" "$DB" > /dev/null || { echo "FAIL build: production's applied, unrecorded files"; ZCLAIM_STATUS=1; exit 1; }
for f in sql/zella_provider_deletions_assistant.sql sql/zella_dedicated_receptionist.sql sql/zella_assistant_sync_queue.sql \
         sql/zella_assistant_sync_worker.sql tests/tenant_isolation/suite/fixture.sql; do
  "${P[@]}" -d "$DB" -f "$REPO/$f" > /dev/null 2>&1 || { echo "FAIL setup $f"; ZCLAIM_STATUS=1; exit 1; }
done
fails=0
DENO=${DENO:-deno}
if out=$(cd "$REPO/web/supabase/functions/provider-deletions" && ZDB="$DB" NO_COLOR=1 "$DENO" test --no-lock --allow-run=psql --allow-env --allow-read "$HERE/e2e_test.ts" 2>&1); then
  echo "PASS provider-deletions against the real queue: a closed business's assistant deleted and marked deleted; one whose metadata names another business never deleted (not_ours, urgent alert); one already gone is not_found without a delete"
else echo "FAIL e2e: $(echo "$out" | grep -E "FAILED|=>|Error|error" | head -12)"; fails=1; fi
echo; [ $fails = 0 ] && echo "ALL PASSED" || echo "$fails FAILED"
ZCLAIM_STATUS=$fails; exit $fails
