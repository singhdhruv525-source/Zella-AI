# Card 727-0b: apply sql/zella_contact_key.sql (#727, merged)

Needs: 727-0a done (secret check true).
File (main f9031dc3): md5 6f1882a93ed7faaffcc42bdb91db611a; rollback sql/rollback/zella_contact_key_rollback.sql md5
b227911c68181076350c9bfe7a19c0e8. Escape scan: no backslashes at all, no non-ASCII, in either file.
What changes: one server-only function zella_contact_key (keyed HMAC of business and detail; callable only by the
database owner). No table, no row. Who: nobody yet; 727-1 uses it.
Read-only pre-check (done 18:37 UTC, re-run right before): zella_contact_key absent; 0 archive rows; the secret count 1
(after 727-0a); extensions.hmac exists.
Risk: none to live traffic; no table lock. Rehearsal 35 ms.
Backup: nothing to back up (new function); the file records in the archive that it created it.
Command: apply_migration, name zella_contact_key, exact file text.
Verify: md5 of zella_contact_key = 1672d9ff20360aff0a7a7c11d1418cfd; grants {postgres=X/postgres} only;
  select public.zella_contact_key(gen_random_uuid(), '1') is not null;  returns true (only true is printed).
Rollback: sql/rollback/zella_contact_key_rollback.sql via execute_sql (rehearsed twice, exact). It refuses
  HELPER_IN_USE while 727-1 (or #726) uses it. The Supabase server may ask the owner to confirm a drop.
