-- Fixture (release rehearsal): never run (skipped in the order with a reason).
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select 1;
commit;
