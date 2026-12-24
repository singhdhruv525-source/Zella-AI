#!/usr/bin/env bash
# The Stripe journeys end to end through the fake Stripe (tests/stripe_fake; never Stripe, never production, QA-1): signed events,
# the real billing-api, billing-webhook and billing worker code under Deno, on isolated copies through tests/stripe_pipeline/flow.sh.
# One after the other, since they share a database name and a port. Nothing ran them before 24 Dec 2026, and three were red unseen.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; FLOW="$HERE/../stripe_pipeline/flow.sh"; rc=0
command -v deno > /dev/null || { echo "FAIL deno isn't installed"; exit 1; }
LOG=$(mktemp); trap 'rm -f "$LOG"' EXIT
run() { # name, then flow.sh's arguments
  local name=$1; shift
  if NO_COLOR=1 "$FLOW" "$@" > "$LOG" 2>&1; then echo "PASS $name"; else echo "FAIL $name"; tail -40 "$LOG"; rc=1; fi; }
run "events in any order, the worker and the ledger" "$HERE/../stripe_pipeline/flow_test.ts"
run "checkout to the go live gate" "$HERE/../stripe_checkout/flow_test.ts" --production
run "upgrade and downgrade by the owner" "$HERE/../stripe_plan_change/flow_test.ts" --production
run "the whole journey: checkout, renewal, failed payment, pack, refund, reconciliation" "$HERE/journey_test.ts" --production
exit $rc
