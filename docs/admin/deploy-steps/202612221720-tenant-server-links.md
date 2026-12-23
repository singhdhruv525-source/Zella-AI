# The last links without the business in their key (audit F-10; 22 Dec 2026): deploy steps

Built, not applied: `sql/zella_tenant_server_links.sql` (rollback `sql/rollback/zella_tenant_server_links_rollback.sql`). It needs the
owner's approval of that exact step (NN-4). It switches nothing on and sends nothing.

1. **Rehearse** with `tests/release_rehearsal/run.sh --keep-going`, then **apply the file**, after `zella_tenant_link_arrays`, outside busy
   hours: it locks its tables against writes, never reads, for a moment, and gives up after 3 seconds if one is busy (nothing
   changed; run it again). It stops with `REVIEW_NEEDED` when a row names another business's record or one that is gone;
   production had 0 on 22 Dec 2026 (read only).
2. **Check after applying** (read only): `select count(*) from pg_constraint where convalidated and conname in
   ('email_events_email_message_id_fkey_same_biz', 'signup_provision_jobs_application_id_fkey_same_biz')` (2).
3. **Rollback** (only if needed), with `sql/rollback/run.sh`: exact.

**Optional clean up, not part of this:** 141 older keys on the id alone sit beside a key like these. Dropping them (`DB-6`) would save
a little work on each write; nothing needs it.
