# A business's export goes only to its owner

`sql/zella_export_owner_delivery.sql` (#269, D-88, D-92, D-175), each step with the owner's approval (NN-4). Wait for the owner's screens
(asking with a code, the list, the notice that it was mailed, and the page the email's link opens): without them nobody can ask for an
export. Until then nothing here needs deploying except step 4's admin list, which can go with #258.

1. After `zella_export_list.sql`: apply `sql/zella_export_owner_delivery.sql` at read committed.
2. Deploy `export-link` with no sign in check (config.toml sets it), then `business-export` and `platform-emails`. `platform-emails` makes the
   link's code from the server key, so changing that key while an export email is waiting for a retry changes its link.
3. Check: `zella_export_request` answers `OWNER_ONLY`; `export-link` answers 400 to an empty request.
4. Deploy `owner-provision-business` and the web app: no admin action asks for or approves an export.

Emails stay a dry run until `email_live` is on, its own approval (NN-3). The export worker's timed call is the owner's to create.

Rollback: `sql/rollback/zella_export_owner_delivery_rollback.sql` (exact), then the earlier functions. The table of link hashes and the two
columns stay once they hold a record.
