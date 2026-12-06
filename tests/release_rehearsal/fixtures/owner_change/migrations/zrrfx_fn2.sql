-- Fixture
begin;
create or replace function public.zrrfx_g() returns int language sql as $f$ select 2 $f$;
commit;
