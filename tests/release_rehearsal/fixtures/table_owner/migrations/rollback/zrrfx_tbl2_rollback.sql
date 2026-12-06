-- Fixture rollback: drops its own function but also hands zrrfx_t to another existing role (the change to catch)
begin;
drop function if exists public.zrrfx_h();
alter table public.zrrfx_t owner to authenticated;
commit;
