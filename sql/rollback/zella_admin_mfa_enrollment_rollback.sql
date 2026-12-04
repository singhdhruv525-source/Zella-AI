-- Reverses zella_admin_mfa_enrollment.sql. Roll back the application first if reverting this control.
begin;
drop trigger if exists zella_admin_mfa_remove on auth.mfa_factors;
drop trigger if exists zella_admin_mfa_verify on auth.mfa_factors;
drop function if exists zella_mfa_private.guard_admin_mfa();
drop function if exists public.zella_authorize_admin_mfa_add(uuid, uuid, timestamptz);
drop table if exists zella_mfa_private.permits;
drop schema if exists zella_mfa_private;
commit;
