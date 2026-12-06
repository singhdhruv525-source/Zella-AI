-- Fixture (release rehearsal): NOT safe to run twice on purpose (no "if not exists").
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table public.zrrfx_once (id int primary key);
commit;
