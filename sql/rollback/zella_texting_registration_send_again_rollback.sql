-- Exact rollback of sql/zella_texting_registration_send_again.sql: drops zella_texting_registration_send_again and
-- zella_texting_registration_fix_request, gives members main's table wide SELECT back, and drops the
-- fix_requested_at, fix_requested_by, fix_requested_for and fix_note columns with their check. Refuses (ROLLBACK_BLOCKED) once a business
-- has asked: those columns are the business's record; roll forward instead. Refuses (ROLLBACK_DRIFT) a function it
-- didn't make. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time"): read committed, then the
-- project's schema change lock, before the version check, so the check reads what any earlier change committed
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- texting_registrations is read when a text is prepared (zella_text_sender): never queue its table lock behind a long
-- transaction (AI-12); a busy table refuses, and the file is run again
set local lock_timeout = '5s';
do $$
declare asked boolean := false;
begin
  if to_regclass('public.texting_registrations') is null then return; end if;
  -- no request can be recorded between this check and the column drop: writers wait until this transaction ends
  lock table public.texting_registrations in access exclusive mode;
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'texting_registrations' and column_name = 'fix_requested_at') then
    execute 'select exists (select 1 from public.texting_registrations where fix_requested_at is not null)' into asked;
  end if;
  if asked then raise exception 'ROLLBACK_BLOCKED: a business has asked to send its registration again; roll forward instead'; end if;
  if to_regprocedure('public.zella_texting_registration_send_again(uuid,text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_texting_registration_send_again(uuid,text)'))) <> 'e6c251927c683826de86a2359d0f1f58' then
    raise exception 'ROLLBACK_DRIFT: public.zella_texting_registration_send_again(uuid,text) is not the version this file made';
  end if;
  if to_regprocedure('public.zella_texting_registration_fix_request(uuid)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_texting_registration_fix_request(uuid)'))) <> '4877bc71be442c7169dcb9d2396460a1' then
    raise exception 'ROLLBACK_DRIFT: public.zella_texting_registration_fix_request(uuid) is not the version this file made';
  end if;
end $$;
drop function if exists public.zella_texting_registration_send_again(uuid, text);
drop function if exists public.zella_texting_registration_fix_request(uuid);
-- members' read back to main's table wide SELECT (a table revoke clears this file's column grants)
do $$ begin
  if to_regclass('public.texting_registrations') is not null then
    -- in sql/zella_texting_registration.sql's order, so the table's grants read exactly as before
    revoke select on public.texting_registrations from authenticated;
    revoke all on public.texting_registrations from service_role;
    grant select on public.texting_registrations to authenticated;
    grant select, insert, update, delete on public.texting_registrations to service_role;
  end if;
end $$;
alter table if exists public.texting_registrations drop constraint if exists texting_registrations_fix_note;
alter table if exists public.texting_registrations drop column if exists fix_note;
alter table if exists public.texting_registrations drop column if exists fix_requested_by;
alter table if exists public.texting_registrations drop column if exists fix_requested_at;
alter table if exists public.texting_registrations drop column if exists fix_requested_for;
commit;
