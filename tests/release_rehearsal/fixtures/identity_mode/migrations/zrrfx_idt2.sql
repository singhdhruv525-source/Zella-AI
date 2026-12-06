-- Fixture
begin;
create or replace function public.zrrfx_j() returns int language sql as $f$ select 4 $f$;
commit;
