-- Fixture rollback: the fixture's own tables, function and schema go (throwaway fixture data only)
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
drop table if exists public.platform_admins;
drop function if exists public.zrrfx_admin_confirmed();
drop table if exists auth.identities;
drop table if exists auth.users;
drop schema if exists auth;
commit;
