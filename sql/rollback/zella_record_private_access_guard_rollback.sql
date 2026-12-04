-- Remove only the guard added by zella_record_private_access_guard.sql. This reopens
-- the private access gap; use only as part of an approved rollback.
begin;
drop trigger if exists zella_guard_record_private_access on public.crm_records;
drop function if exists public.zella_guard_record_private_access();
commit;
