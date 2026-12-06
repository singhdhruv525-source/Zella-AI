-- Fixture (release rehearsal): undoes zrrfx_no_tx.sql.
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
drop table if exists public.zrrfx_no_tx;
commit;
