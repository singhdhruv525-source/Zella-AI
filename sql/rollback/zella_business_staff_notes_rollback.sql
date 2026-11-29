-- Rollback of sql/zella_business_staff_notes.sql: removes the three admin functions. The business_staff_notes table and
-- every note in it are kept (a rollback never deletes data); with the functions gone nothing can read or write it,
-- because the table has no grants to signed in people. Re-applying the file brings the notes back on the page.
begin;
drop function if exists public.zella_admin_business_notes(uuid, integer);
drop function if exists public.zella_admin_business_note_add(uuid, text);
drop function if exists public.zella_admin_business_note_remove(uuid, text);
commit;
