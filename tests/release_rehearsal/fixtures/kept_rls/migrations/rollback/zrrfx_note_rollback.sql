-- Fixture rollback: keeps the column and its rows, but also turns row security on (the change to catch)
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
alter table public.zrrfx_notes enable row level security;
commit;
