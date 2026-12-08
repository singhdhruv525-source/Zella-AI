#!/usr/bin/env bash
# The files from before the schema baseline that redefine a function #728 edits with a plain `create or replace` and no
# version guard (CodeAnt on #728, thread 4832057769; docs/admin/DEPLOY_ORDER.md, #728's section). Run again after
# #728's files, each would silently restore the older function (recorded_at only), so they must never run again. They are
# applied history (DB-7: never edited), so this pins what keeps them from running: each one is listed in
# docs/admin/before-baseline.txt and in neither sql/MANIFEST nor docs/admin/deploy-order.txt, which
# tests/release_rehearsal/run.sh enforces for a release ("order: <file> is before the baseline"). It also checks that
# each still redefines the function named here, so the list stays the true one. No database is touched.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
pass=0; fail=0; ok() { echo "PASS $*"; pass=$((pass + 1)); }; bad() { echo "FAIL $*"; fail=$((fail + 1)); }
names() { sed -e 's/#.*//' "$1" | awk 'NF {print $1}'; }
check() { # file, the function of #728's it redefines
  local f=$1 fn=$2
  grep -qE "create or replace function public\.$fn\(" "$REPO/sql/$f.sql" || { bad "$f: no longer redefines $fn (update this list)"; return; }
  names "$REPO/docs/admin/before-baseline.txt" | grep -qx "$f" && ! names "$REPO/sql/MANIFEST" | grep -qx "$f" \
    && ! names "$REPO/docs/admin/deploy-order.txt" | grep -qx "$f" \
    && ok "$f (redefines $fn): before the baseline, never pending (not in sql/MANIFEST or docs/admin/deploy-order.txt)" \
    || bad "$f (redefines $fn): must stay in docs/admin/before-baseline.txt only; run again after #728 it would undo #728's $fn"
}
check zella_automation_foundation zella_can_contact
check zella_automation_foundation zella_record_consent
check zella_automation_foundation zella_handle_inbound_sms_keyword
check zella_automation_foundation_fix1 zella_can_contact
check zella_messaging_extras zella_unsubscribe_email
check zella_run_all zella_claim_callbacks
check zella_workflows zella_claim_callbacks
check zella_inbound_replies zella_handle_inbound_sms_keyword
check zella_reply_actions zella_handle_inbound_sms_keyword
check zella_reschedule zella_handle_inbound_sms_keyword
echo "$pass passed, $fail failed"; [ "$fail" = 0 ]
