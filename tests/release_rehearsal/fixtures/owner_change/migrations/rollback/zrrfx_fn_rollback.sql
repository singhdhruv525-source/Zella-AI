-- Fixture rollback
begin;
drop function if exists public.zrrfx_f();
commit;
