-- Fixture rollback: keeps the table, but writes a new row on every run (the change to catch on its second run)
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
insert into public.zrrfx_log (id, label) select coalesce(max(id), 0) + 1, 'rolled back' from public.zrrfx_log;
commit;
