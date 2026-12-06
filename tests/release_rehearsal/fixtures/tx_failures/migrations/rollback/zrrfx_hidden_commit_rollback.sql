-- Fixture (release rehearsal): undoes zrrfx_hidden_commit.sql.
begin;
drop table if exists public.zrrfx_hidden;
commit;
