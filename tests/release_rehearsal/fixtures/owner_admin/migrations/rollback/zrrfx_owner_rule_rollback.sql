-- Fixture rollback: refuses, as the two owners rollback does, while no active admin holds the owner role
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$ begin
  if to_regprocedure('public.zrrfx_owner_rule()') is null then return; end if;   -- already rolled back
  if not exists (select 1 from public.platform_admins where role = 'zella_owner' and is_active) then
    raise exception 'ROLLBACK_NO_OWNER_ROLE: no active admin holds the owner role';
  end if;
  drop function public.zrrfx_owner_rule();
end $$;
commit;
