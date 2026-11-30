-- Rollback of sql/zella_business_staff_notes.sql: removes the three admin functions. The business_staff_notes table and
-- every note in it are kept (a rollback never deletes data). The export exclusion stays in place to keep those notes
-- private, and the table still has no grants to signed in people. Re-applying the file brings the notes back on the page.
begin;
drop function if exists public.zella_admin_business_notes(uuid, integer);
drop function if exists public.zella_admin_business_note_add(uuid, text);
drop function if exists public.zella_admin_business_note_remove(uuid, text);
commit;
