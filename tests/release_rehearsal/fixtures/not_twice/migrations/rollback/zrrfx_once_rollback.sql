-- Fixture (release rehearsal): undoes zrrfx_once.sql.
begin;
drop table if exists public.zrrfx_once;
commit;
