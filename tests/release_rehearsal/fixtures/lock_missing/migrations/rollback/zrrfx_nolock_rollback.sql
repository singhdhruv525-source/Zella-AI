-- Fixture (release rehearsal): undoes zrrfx_nolock.sql without any lock.
begin;
drop table if exists public.zrrfx_nl;
commit;
