-- Undoes sql/zella_texting_details.sql: drops the decision function, the save and the details table. Refuses
-- (DETAILS_KEPT, nothing undone) while any business has texting details saved, so no customer data is deleted (DB-4),
-- and first (EIN_CONFIRMATION_KEPT) while any holds a confirmed tax ID. It also drops irs_ein_prefixes.
-- No other function or row changes. Safe to run twice.
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $$ begin
  if to_regclass('public.texting_registration_details') is not null then
    lock table public.texting_registration_details in access exclusive mode;
    -- a tax ID confirmed as the business's own EIN (D-304) is never dropped by a rollback
    if exists (select 1 from public.texting_registration_details where ein_confirmed_at is not null) then
      raise exception 'EIN_CONFIRMATION_KEPT: a confirmed tax ID is saved for % business(es); nothing was undone',
        (select count(*) from public.texting_registration_details where ein_confirmed_at is not null);
    end if;
    if exists (select 1 from public.texting_registration_details) then
      raise exception 'DETAILS_KEPT: texting registration details are saved for % business(es); nothing was undone',
        (select count(*) from public.texting_registration_details);
    end if;
  end if;
end $$;
drop function if exists public.zella_admin_texting_request_decide(uuid, boolean, text);
drop function if exists public.zella_setup_save_texting(uuid, uuid, jsonb, jsonb);
drop table if exists public.texting_registration_details;
drop table if exists public.irs_ein_prefixes;
commit;
