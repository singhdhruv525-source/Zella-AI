-- Fixture (release rehearsal): undoes zrrfx_no_tx.sql.
begin;
drop table if exists public.zrrfx_no_tx;
commit;
