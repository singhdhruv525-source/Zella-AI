-- Fixture (release rehearsal): undoes zrrfx_err_after.sql.
begin;
drop table if exists public.zrrfx_err_after;
commit;
