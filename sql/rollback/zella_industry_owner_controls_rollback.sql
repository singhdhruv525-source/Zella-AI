-- Rollback of sql/zella_industry_owner_controls.sql: drops its three functions. Changes no data (DB-4): launch states
-- and safety lines set through them stay as they are, and their audit rows stay. Safe to run twice.
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
drop function if exists public.zella_admin_industry_status_set(uuid,uuid,text,text,text,boolean);
drop function if exists public.zella_admin_industry_safety_lines(uuid,uuid);
drop function if exists public.zella_admin_industry_safety_lines_save(uuid,uuid,text,text,text,boolean);
commit;
