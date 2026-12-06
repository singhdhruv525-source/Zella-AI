-- Fixture rollback: drops its own function but also hands zrrfx_t to another existing role (the change to catch)
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
drop function if exists public.zrrfx_h();
alter table public.zrrfx_t owner to authenticated;
commit;
