-- Fixture (release rehearsal): "undoes" zrrfx_types.sql but leaves its types behind.
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select 1;
commit;
