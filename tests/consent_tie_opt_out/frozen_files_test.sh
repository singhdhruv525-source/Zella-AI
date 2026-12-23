#!/usr/bin/env bash
# The files from before the schema baseline that redefine a function #728 edits with a plain `create or replace` and no
# version guard (CodeAnt on #728, thread 4832057769; docs/admin/DEPLOY_ORDER.md, #728's section). Run again after
# #728's files, each would silently restore the older function (recorded_at only), so they must never run again. They are
# applied history (DB-7: never edited), so this pins what keeps them from running: each one is listed in
# docs/admin/before-baseline.txt and in neither sql/MANIFEST nor docs/admin/deploy-order.d, which
# tests/release_rehearsal/run.sh enforces for a release ("order: <file> is before the baseline"). It also checks that
# each still redefines the function named here, so the list stays the true one, and that the list is complete: every
# file before the baseline that redefines a function named in #728's own files (their version lists and the functions
# they create, read here from sql/zella_merge_keeps_opt_out.sql, sql/zella_consent_tie_opt_out.sql,
# sql/zella_consent_tie_callbacks.sql and sql/zella_merge_ledger.sql) is pinned below (the backend review of bba58d3e:
# 13 more). No database is touched.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
pass=0; fail=0; ok() { echo "PASS $*"; pass=$((pass + 1)); }; bad() { echo "FAIL $*"; fail=$((fail + 1)); }
names() { sed -e 's/#.*//' "$1" | awk 'NF {print $1}'; }
defines() { grep -qiE "create( or replace)? function (public\.)?$2\(" "$REPO/sql/$1.sql"; }   # file, function
PINNED=()
# the pending files, from docs/admin/deploy-order.d (one file per change); an empty list would make the check below say nothing
PENDING=$(node "$REPO/scripts/deploy_order.mjs" | grep -oE 'zella_[a-z0-9_]+' | sort -u)
grep -qx zella_consent_tie_opt_out <<< "$PENDING" || grep -qx zella_consent_tie_opt_out <<< "$(names "$REPO/sql/MANIFEST")" || bad "the pending files could not be read from docs/admin/deploy-order.d"
check() { # file, the function of #728's it redefines
  local f=$1 fn=$2
  defines "$f" "$fn" || { bad "$f: no longer redefines $fn (update this list)"; return; }
  grep -qx "$f" <<< "$(names "$REPO/docs/admin/before-baseline.txt")" && ! grep -qx "$f" <<< "$(names "$REPO/sql/MANIFEST")" \
    && ! grep -qx "$f" <<< "$PENDING" \
    && ok "$f (redefines $fn): before the baseline, never pending (not in sql/MANIFEST or docs/admin/deploy-order.d)" \
    || bad "$f (redefines $fn): must stay in docs/admin/before-baseline.txt only; run again after #728 it would undo #728's $fn"
  PINNED+=("$f $fn")
}
check zella_sms_sender zella_update_outbound_sms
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
# the backend review of bba58d3e: the rest of #728's functions
check zella_customer_records zella_merge_customers
check zella_ops_extras zella_erase_customer
check zella_ops_extras zella_set_contact_preferences
check zella_staff_ops zella_move_open_work
check zella_staff_ops zella_offboard_member
check zella_staff_ops zella_recover_orphaned_work
check zella_run_all zella_queue_lead_reactivation
check zella_run_all zella_resolve_duplicate
check zella_workflows zella_queue_lead_reactivation
check zella_workflows zella_resolve_duplicate
check zella_assignment zella_rebalance_assignments
check zella_email_inbound zella_receive_inbound_email
check zella_email_events zella_record_email_event
# complete: every file before the baseline that redefines one of #728's functions is pinned above
# #728's functions: each signature its files name as text (their version lists: 'public.zella_x(uuid,text)') and each
# function they create
FNS=$(grep -ohiE "'public\.zella_[a-z0-9_]+\([a-z0-9 ,_]*\)'|create or replace function public\.zella_[a-z0-9_]+" \
        $(printf "$REPO/sql/%s.sql " zella_merge_keeps_opt_out zella_consent_tie_opt_out zella_consent_tie_callbacks zella_merge_ledger) \
      | grep -oE "zella_[a-z0-9_]+" | sort -u)
n=0; missing=""
for f in $(names "$REPO/docs/admin/before-baseline.txt"); do
  [ -f "$REPO/sql/$f.sql" ] || continue
  for fn in $FNS; do
    defines "$f" "$fn" || continue
    n=$((n + 1)); grep -qx "$f $fn" <<< "$(printf '%s\n' "${PINNED[@]}")" || missing="$missing $f:$fn"
  done
done
[ -z "$missing" ] && [ "$n" = "${#PINNED[@]}" ] && ok "the list is complete: all $n files before the baseline that redefine one of #728's $(echo "$FNS" | wc -l) functions are pinned" \
  || bad "not pinned (add a check line):$missing ($n found, ${#PINNED[@]} pinned)"
echo "$pass passed, $fail failed"; [ "$fail" = 0 ]
