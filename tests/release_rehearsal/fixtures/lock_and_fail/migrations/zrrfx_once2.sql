-- Fixture (release rehearsal): locked, but NOT safe to run twice on purpose (a real failure).
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table public.zrrfx_once2 (id int primary key);
commit;
