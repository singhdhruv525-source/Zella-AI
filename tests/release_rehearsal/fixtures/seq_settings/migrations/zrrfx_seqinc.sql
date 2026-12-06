-- Fixture (release rehearsal): changes the sequence's increment and cache.
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
alter sequence public.zrrfx_seq increment by 5 cache 10;
commit;
