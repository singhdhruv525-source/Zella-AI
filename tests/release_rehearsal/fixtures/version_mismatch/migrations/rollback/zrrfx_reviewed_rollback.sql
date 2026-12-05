-- Fixture (release rehearsal): undoes zrrfx_reviewed.sql.
begin;
drop function if exists public.zrrfx_greeting();
commit;
