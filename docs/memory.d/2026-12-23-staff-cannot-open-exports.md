# 23 Dec 2026: Zella Voice staff can't open a business's export

- Until #258 is deployed, `owner-provision-business` still signs export links for the admin who asked or a Zella Voice owner, against D-84 and
  D-88. #258 removes that action and the Download button. The database never gave staff a way in (`tests/export_staff_access`).
- An error the export worker reports never carries a file's path or a web address: it goes to the audit log, which staff can read (PRV-7). The exports list uses the same rule
  (`_shared/path_free_error.ts`), so an older error is shown without one too.
