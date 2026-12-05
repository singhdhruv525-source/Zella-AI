-- Fixture (release rehearsal): removes the function; zrrfx_log and zrrfx_items.checked_at are kept with their rows on
-- purpose (a rollback never deletes data, DB-4), as the order file declares.
begin;
drop function if exists public.zrrfx_log_count();
commit;
