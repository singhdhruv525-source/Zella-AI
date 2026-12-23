# Deploy steps: unsubscribe links work a year (`sql/zella_unsubscribe_link_expiry.sql`)

Each step needs the owner's approval for that step (NN-4). Nothing here sends an email.

1. **Order:** if #728's files (`zella_consent_tie_opt_out`, `zella_merge_keeps_opt_out`) are to be applied, they go first: they
   accept only production's `zella_unsubscribe_email`. This file accepts it before and after them.
2. **Web app first:** ship the version that opens 64 character links and knows "too old". The one before it shows a new link as
   incomplete. The new one works with the database as it is too.
3. **Check first (read only):** `select count(*) = 1 from vault.secrets where name = 'zella_contact_hash_key'` is true (only that it
   exists, never its value). Without it no marketing email goes out after this file. Note
   `select count(*) from public.email_unsubscribe_tokens` (0 on 23 Dec 2026): with 0 the rollback stays possible.
4. **Apply** `sql/zella_unsubscribe_link_expiry.sql` at read committed. It locks one small table for a moment, at most 3 seconds waiting.
5. **Check after (read only):** `email_unsubscribe_tokens` has `token_hash` and `expires_at` and no `token`; the job
   `zella_unsubscribe_link_sweep` is in `cron.job`; the four functions have the versions the file names.

**An email tried again** stays the same email only with `sql/zella_email_same_key.sql`, which keeps the first request. It is pending on its own; the two
files don't depend on each other.

**Rollback:** `sql/rollback/zella_unsubscribe_link_expiry_rollback.sql` is exact, and refuses (`UNSUBSCRIBE_LINKS_EXIST`) once a link exists,
because a hash can't be turned back into the link a customer has. From then on, fix forward. Roll it back before #728's files.
