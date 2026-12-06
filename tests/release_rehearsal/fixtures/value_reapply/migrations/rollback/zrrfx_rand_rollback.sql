-- Fixture (release rehearsal): undoes zrrfx_rand.sql.
begin;
drop table if exists public.zrrfx_rand;
commit;
