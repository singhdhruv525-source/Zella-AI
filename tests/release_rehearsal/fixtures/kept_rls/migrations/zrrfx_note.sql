-- Fixture
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
alter table public.zrrfx_notes add column if not exists body text;
commit;
