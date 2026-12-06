-- Fixture
begin;
create or replace function public.zrrfx_f() returns int language sql as $f$ select 1 $f$;
commit;
