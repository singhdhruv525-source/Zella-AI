-- Fixture (release rehearsal): "undoes" zrrfx_setchg.sql but leaves its settings.
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select 1;
commit;
