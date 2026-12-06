-- Fixture (release rehearsal): never applied (the order check refuses first).
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select 1;
commit;
