-- Fixture: a function whose rollback needs an owner admin
begin;
create or replace function public.zrrfx_owner_rule() returns boolean language sql as $$ select true $$;
commit;
