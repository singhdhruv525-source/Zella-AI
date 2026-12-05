=== #721
2026-12-05T19:03:50Z

- **[P2] Limit the uncharged-call path to the “stop” choice** — `docs/ARCHITECTURE.md:2731`  
  The diagram branches from the 100% threshold to the in-progress-call check independently of the owner’s choice, and says extra minutes are not charged. That is only true when calls stop: under pay-as-you-go, extra minutes are billed, and auto-reload uses a purchased pack (REQ-BIL-32). Connect the uncharged-minute outcome specifically to the stop choice so the diagram doesn’t imply that usage is free under every policy.

- **[P2] Show delivery failures after provider acceptance** — `docs/ARCHITECTURE.md:1163`  
  The status diagram only shows an accepted message progressing to Delivered. But the status table defines Failed to include provider failures, and §9.1 lists email bounces and failures after acceptance. Add a transition from accepted to Failed for a provider-reported delivery failure or bounce; otherwise the diagram leaves that outcome unrepresented.


=== #722
2026-12-05T19:03:38Z

- **[P3] Synchronize the race test on the first counter lock** — `tests/resend_lock_order/run.sh:29`  
  The fixed 700 ms sleep does not confirm that session 1 has acquired the hour-limit row before session 2 starts. If session 1 is delayed, session 2 may finish first, so the pre-fix test fails to produce the deadlock it expects. Use an explicit readiness signal after the hour-limit call succeeds before starting session 2. The SQL lock-order change itself looks correct.


=== #705
2026-12-05T19:10:33Z

- **[P2] Fail closed when the payment-stop result is unreadable** — `sql/zella_admin_staff_invite.sql:107` and `sql/zella_admin_staff_invite_manage.sql:87`  
  Both checks coalesce a missing or null `enforced` value to `false`. If `zella_payment_stop_note` exists but returns `NULL` or a JSON object without a boolean `enforced` field, an invite can be saved—or an invitation reopened—even though the payment status could not be established. That conflicts with the D-150 gate. Validate the result shape and raise an error when `enforced` is absent or not boolean, rather than treating it as “not stopped.”

- **[P2] Verify the existing index before skipping duplicate checks** — `sql/zella_admin_staff_invite.sql:80-84, 207-208`  
  The duplicate preflight runs only when no relation has this name, and `CREATE UNIQUE INDEX IF NOT EXISTS` silently skips creation if an index with the same name already exists—even if it is non-unique or has the wrong predicate. The migration can therefore report success without enforcing the one-open-invitation guarantee. Check the existing index definition and fail on a mismatch; only skip the duplicate scan when the exact intended index is present.


=== #709
2026-12-05T19:09:21Z

- **[P1] Guard the lock-test cleanup before it runs** — `tests/tenant_isolation/run_lock_test.sh:12`  
  This script installs a cleanup trap that drops `$DB`, but unlike `run.sh`, it never calls `zella_require_isolated` or validates `ZTI_LOCK_DB`. If `ZPG_HOST` points at a production host and `ZTI_LOCK_DB` names a production database, the child runs will refuse the connection, but the parent’s EXIT trap will still connect to that host and drop the database. Please apply the isolation guard and database-name validation in this script before any `psql` call or trap registration; also clear the libpq override variables in the parent process.

- **[P2] Require the replacement SMS path to work before passing this check** — `tests/tenant_isolation/proof_test.sql:143`  
  The exception handler accepts any stable tenant refusal even when `v_safe` is false. Thus, if the old keyword handler is changed to raise `TENANT_MISMATCH` but the replacement inbound path is missing or fails its binding checks, this F-07 check still reports `PASS`. Gate the refusal result on `v_safe` as well, so the check only passes when both the refusal and the replacement path are verified.


=== #699
2026-12-05T19:03:08Z

- [P2] Don’t present retired D5 as “Always sent” — `web/supabase/functions/_shared/businessEmails.js:775`  
  D5 is explicitly retired and never queued, but its catalogue entry still uses `M` (`mandatory: true`). The admin email page uses that flag to label and filter entries, so it will show D5 as “Always sent,” contradicting the retirement and the docs’ “none (retired)” status. Give retired entries a distinct non-sendable status in the catalogue/admin UI, or otherwise exclude D5 from the active-email view.

- [P3] Make the D4 SMS description conditional on G-42 — `docs/BILLING_EMAILS.md:150`  
  This section says D4 SMS copies “are also sent,” while the new D4 description says it is not queued by anything yet and its producer (including SMS) is G-42. Until G-42 is built, describe the SMS as future behavior rather than as an active send.


=== #671
2026-12-05T19:17:50Z

- **[P2] Mark or remove the stop record when payment is resolved** — `sql/zella_payment_stop.sql:100`  
  When a subscription becomes active, `zella_payment_stop_note` returns immediately without updating `payment_stop_events`. The previous row therefore remains with `mode = 'stopped'` or `'dry_run'` and its old reason and counts, even though the business is no longer stopped. Since the table is described as holding the record for the *current* stop and has no resolved state, this can mislead anyone inspecting it. Clear the row on recovery, or preserve it with an explicit resolved marker; add a test that checks the record after payment.


=== #689
2026-12-05T19:17:54Z

- **[P2] Suppress emails for zero-dollar renewals even when the early bill is unpaid** — `docs/BILLING_EMAILS.md:69`  
  A7.2 says the credit makes the renewal invoice $0 whether or not the early bill was paid, and says not to send an invoice or paid email for that renewal. But this exception applies only when the early bill was paid. If it was unpaid, the `invoice.finalized` and `invoice.paid` events could still trigger C1/C3, sending a “Paid” email while the plan bill remains unpaid and service stops. Apply the suppression to every linked $0 renewal invoice; use C9 for payment of the early bill and C10 for an unpaid bill.


