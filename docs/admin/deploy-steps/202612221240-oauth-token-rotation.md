# Deploy steps: keep a provider's new sign in (`sql/zella_oauth_token_rotation.sql`)

Built, not applied. Each step needs the owner's approval of that step (NN-3, NN-4).

1. Rehearse: `tests/release_rehearsal/run.sh --keep-going`.
2. Apply the file at read committed (two new functions; nothing existing changes).
3. Only then publish the regenerated Calendar Sync, Email Sender and Follow-up Emails workflows, the last two for the first
   time: they also call functions of `sql/zella_email_same_key.sql`. Their Resend box ships with no credential.
4. Any Outlook mailbox or calendar connected before step 3 keeps its first sign in until it is next used, then is kept
   fresh. One unused for 90 days must be connected again.
5. With a real Outlook account of our own, approved separately: connect, let one sync run, and check that the kept secret's
   `updated_at` in Vault moved (never read the secret itself).

Rollback: the workflows first, then `sql/rollback/zella_oauth_token_rotation_rollback.sql` (exact).
