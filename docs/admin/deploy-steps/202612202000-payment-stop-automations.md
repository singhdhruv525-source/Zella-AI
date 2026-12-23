# Deploy steps: the failed payment stop pauses automations and customer facing sends (`sql/zella_payment_stop_automations.sql`, `sql/zella_payment_stop_sends.sql`)

#682 rebuilt on production's state, 20 Dec 2026 (owner agreed the rebuild). Nothing here changes what any business gets
while `payment_stop_live` is off: every check is only counted as a dry run (D-125). Each step needs the owner's approval
for that step (NN-4). Nothing here sends a message.

1. **Check first (read only):** `payment_stop_live` is `false` (`select value from public.platform_settings where key = 'payment_stop_live';`).
   The guarded functions are still production's versions: `zella_message_only` `176ea134ef1067b01619d89c5ff4decd`,
   `zella_live_switch_ask_stop` `914507697240b38311ce36d79dff7266`, `zella_live_switch_request_on`
   `b824d2db878752c0b21849b62680cb49`, `zella_meta_claim_outbox` `bcf30b4611a6c8d6ce487d96f44c5105`,
   `zella_review_claim_posts` `80818e861c1ade88bfd03d448946d2bd`, `zella_retry_failed` `40a628f33e7d8ba50a66170625b6e7fb`.
   Stop if not.
2. **Apply** `sql/zella_payment_stop_automations.sql` (no earlier pending file needed). Verify `zella_message_only` is
   `273deb7f67247660b9fc309cf9191673` and `zella_payment_stop_state(uuid)` exists (`c4312b3fd449bd6b1407155d0d26083d`).
3. **Apply** `sql/zella_payment_stop_sends.sql`, only after `sql/zella_payment_stop_writes.sql` (its own approval).
   Verify the three md5s in its status row.
4. **Web app:** the CRM's callbacks and a person's timeline say "Paused: plan payment needed" for items skipped during
   the stop; nothing shows while the switch is off.

**Turning the stop on** (`payment_stop_live`) is a separate live switch with its own approval; these files only make it
pause automations and sends once it is on.

**Rollback:** `sql/rollback/zella_payment_stop_sends_rollback.sql`, then
`sql/rollback/zella_payment_stop_automations_rollback.sql`. Both restore production's versions exactly from the archive
and refuse while `payment_stop_live` is on or a request to turn it on waits.
