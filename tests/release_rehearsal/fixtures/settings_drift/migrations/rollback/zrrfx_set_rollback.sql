-- Fixture (release rehearsal): undoes zrrfx_set.sql.
begin;
drop view if exists public.zrrfx_sv;
drop table if exists public.zrrfx_st;
commit;
