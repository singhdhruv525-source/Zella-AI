-- Fixture
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create or replace function public.zrrfx_j() returns int language sql as $f$ select 4 $f$;
commit;
