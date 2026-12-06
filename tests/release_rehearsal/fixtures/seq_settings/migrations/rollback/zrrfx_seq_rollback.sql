-- Fixture (release rehearsal): undoes zrrfx_seq.sql.
begin;
drop sequence if exists public.zrrfx_seq;
commit;
