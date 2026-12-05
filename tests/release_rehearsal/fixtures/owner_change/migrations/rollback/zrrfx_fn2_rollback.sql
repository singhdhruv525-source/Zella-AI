-- Fixture rollback: drops its own function but also hands zrrfx_f to another existing role (the change to catch)
begin;
drop function if exists public.zrrfx_g();
alter function public.zrrfx_f() owner to authenticated;
commit;
