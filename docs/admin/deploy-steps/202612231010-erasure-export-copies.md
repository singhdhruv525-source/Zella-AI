# Customer erasure, follow-up 2: copies in business exports

`sql/zella_erase_customer_export_copies.sql` (#692, D-139, D-230), with the owner's approval (NN-4), at read committed. Order: after
`zella_erase_customer_call_metadata.sql` (follow-up 1), and after `sql/zella_export_list.sql` (tenant isolation, D-185), which accepts only
production's `zella_export_rows`. Then redeploy `business-export`, so it reports an ended export as such.

- For exports made after the customer existed: a ready export ends now, also one whose 7 days ran out but isn't marked expired yet. One
  being made that has copied a table finishes, and is ended the moment it finishes instead of becoming ready. Both are audited, without
  personal data. One that has copied nothing yet finishes as usual: it copies the customer already erased.
- The file list offers a record file only while its row is ready (it passed its content check): never one that is removed, refused by
  the check, not checked yet, or missing.
- The stored files of an ended export stay until `sql/zella_export_file_purge.sql` (#700) is applied and its switch is on.
- **Links to an ended export.** The link emailed to the owner (#269, not applied yet) is checked on our server at each use, works for 24
  hours, and stops at once when this ends its export (D-368); file addresses handed out just before last up to 5 minutes. A storage address the
  old admin download signed (removed by #258) can't be ended: it would work until #700's purge deletes the files or the export's 7 days
  end. None exist: production had no exports on 23 Dec 2026. Check again before applying:
  `select count(*) from public.business_export_jobs where status = 'ready';`
- Check: the md5 of `pg_get_functiondef` is `f5575f4fa9f8b20cbc0442d0d0318687` for `zella_erase_customer_records`, and for
  `zella_export_rows` `b70d20cf0b4e69e054c6c666cede5abe`, or `312e5f24eccdeed2ddf58b03dfff7133` after `zella_export_list.sql`.

Rollback: `sql/rollback/zella_erase_customer_export_copies_rollback.sql`, before follow-up 1's and `zella_export_list`'s. It refuses
(`ROLLBACK_BLOCKED`, nothing changed) while an export an erasure marked is still being made: wait for it to finish, then run it again.
It refuses the same way while a record file that was removed (an erased customer's) or refused by the content check is still stored:
the file list it puts back is production's, which offers every stored object. Let the clean up (`zella_record_file_cleanup`) delete
them, then run it again. To see how many wait:
`select count(*) from public.crm_record_files f where f.status in ('removed', 'rejected') and exists (select 1 from storage.objects o where o.bucket_id = 'record-files' and o.name = f.path);`
