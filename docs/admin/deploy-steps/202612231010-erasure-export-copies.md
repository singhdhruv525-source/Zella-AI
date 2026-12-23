# Customer erasure, follow-up 2: copies in business exports

`sql/zella_erase_customer_export_copies.sql` (#692, D-139, D-230), with the owner's approval (NN-4), at read committed. Order: after
`zella_erase_customer_call_metadata.sql` (follow-up 1), and after `sql/zella_export_list.sql` (tenant isolation, D-185), which accepts only
production's `zella_export_rows`. Then redeploy `business-export`, so it reports an ended export as such.

- For exports made after the customer existed: a ready export ends now, also one whose 7 days ran out but isn't marked expired yet. One
  being made that has copied a table finishes, and is ended the moment it finishes instead of becoming ready. Both are audited, without
  personal data. One that has copied nothing yet finishes as usual: it copies the customer already erased.
- The file list never offers a record file whose row is removed or missing.
- The stored files of an ended export stay until `sql/zella_export_file_purge.sql` (#700) is applied and its switch is on.
- Check: the md5 of `pg_get_functiondef` is `a212e45aabb4b3e7b50ed4c1dae9a4f1` for `zella_erase_customer_records`, and for
  `zella_export_rows` `b70d20cf0b4e69e054c6c666cede5abe`, or `312e5f24eccdeed2ddf58b03dfff7133` after `zella_export_list.sql`.

Rollback: `sql/rollback/zella_erase_customer_export_copies_rollback.sql`, before follow-up 1's and `zella_export_list`'s. It refuses
(`ROLLBACK_BLOCKED`, nothing changed) while an export an erasure marked is still being made: wait for it to finish, then run it again.
