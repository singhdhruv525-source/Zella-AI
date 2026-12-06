-- Fixture (release rehearsal): undoes zrrfx_last.sql.
begin;
drop table if exists public.zrrfx_last;
commit;
