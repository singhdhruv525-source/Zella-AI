-- Fixture
begin;
create or replace function public.zrrfx_h() returns int language sql as $f$ select 3 $f$;
commit;
