-- Fixture
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create or replace function public.zrrfx_g() returns int language sql as $f$ select 2 $f$;
commit;
