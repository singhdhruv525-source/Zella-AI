-- Fixture: a function whose rollback needs an owner admin
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create or replace function public.zrrfx_owner_rule() returns boolean language sql as $$ select true $$;
commit;
