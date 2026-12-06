-- Fixture (release rehearsal): undoes zrrfx_new.sql exactly.
begin;
drop table if exists public.zrrfx_new_t;
commit;
