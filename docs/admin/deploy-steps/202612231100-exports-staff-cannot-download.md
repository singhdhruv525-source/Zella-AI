# Business exports: Zella Voice staff can't download (#258)

Owner decision, 4 Dec 2026: a business's export is its own; Zella Voice staff never open or download it. No database
change: the database already gives staff no way in (`tests/export_staff_access/run.sh`). The change is in the edge
functions (steps 1 and 4, both with `_shared/path_free_error.ts`) and the admin web app. Each step needs the owner's
approval on its own (`NN-4`, `DEC-1`):

1. Deploy `owner-provision-business` first (removes `export_download`; `export_status` returns named fields only), so
   no new staff link can be signed from this moment. Verify with a harmless request: `export_download` answers
   "Unknown action" (400). Record the time that answer came back as the cutoff, in the psql session used for step 2:
   `\set cutoff '<that time, with its time zone>'`.
2. Read only, right after step 1: links the old `export_download` signed before step 1 stay usable until their export
   expires (at most 7 days); removing the action doesn't revoke them. This returns how many exports could still have
   such a link and when the last of them ends, and changes nothing. Only exports already finished at the cutoff can
   have such a link (one that becomes ready later never can, since step 1 closed the signing), so the count stops
   there:
   `select count(*), max(expires_at) from public.business_export_jobs where status = 'ready' and expires_at > now() and finished_at <= :'cutoff'::timestamptz;`
   Record both in the deploy notes: that is the remaining window. Ending those links sooner means deleting those exports' files, which deletes a business's data: only as
   its own owner approval (`NN-4`, `DEC-1`), never a deploy step (`sql/zella_export_file_purge.sql`, PR #700, deletes
   them when they expire once its switch is on).
3. Deploy the web app (the Whole business export card has no Download button and says Zella Voice can't open it).
   Deploy step 1 first: the button's absence alone doesn't stop the old server from answering a download request.
4. Deploy `business-export` (its own approval): an error it reports no longer carries a stored file's address. It can go before or after step 1;
   the exports list removes the address from errors recorded earlier. Error texts already in the audit log are not
   changed (audit rows are never edited).
5. Rollback: redeploy the previous `owner-provision-business` and web app. That brings the staff download back, which
   undoes the owner's decision, so it is its own owner approval, named as such, and only to undo a broken deploy;
   fixing forward is preferred. Rolling back the web app alone is safe: its Download button gets "Unknown action".

Until the owner's own delivery (D-88, #269) is deployed, nobody can download an export: a ready one expires unopened after 7 days.
