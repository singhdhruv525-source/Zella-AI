-- Fixture (release rehearsal): undoes zrrfx_seq.sql.
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
drop sequence if exists public.zrrfx_seq;
commit;
