-- Fixture (release rehearsal): "undoes" zrrfx_seqinc.sql but leaves the increment as it is.
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select 1;
commit;
