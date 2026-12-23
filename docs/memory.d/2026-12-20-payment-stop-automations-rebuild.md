# 20 Dec 2026: #682 (payment stop pauses automations and sends) rebuilt on production's state

- The owner agreed to rebuild the launch-critical old pull requests on today's production (relayed by the PR session).
  #682 is rebuilt on `claude/payment-stop-automations-v2` from main.
- Production (read only) has exactly the six function versions #682 was written against, so no guard changed:
  `zella_message_only` 176ea134…, the two live switch controls 91450769… and b824d2db…, `zella_meta_claim_outbox`
  bcf30b46…, `zella_review_claim_posts` 80818e86…, `zella_retry_failed` 40a628f3…. Its prerequisites (R12a,
  live switches, platform approvers) are applied; R12b (`zella_payment_stop_writes`) is still pending, and the sends
  file waits for it in `docs/admin/deploy-order.d`.
- Each suite gained `BEFORE=1`, which runs the same checks against a file that changes nothing, so a rebuild shows the
  tests fail first.
- Still open (as on #682): a message prepared just before the stop may still go out within seconds; the log step
  recheck is a follow-up once the pending chains that replace the log functions are applied.
