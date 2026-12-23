-- Fixture (release rehearsal): the lock with no read committed check before it.
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrfx_ni (id int);
commit;
