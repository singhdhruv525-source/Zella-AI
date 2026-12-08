-- Undoes sql/zella_customer_timezone.sql: drops the trigger zella_customer_timezone_check and the functions
-- zella_customer_timezone_trg and zella_recipient_timezone, only if both functions are exactly that file's version
-- (otherwise ROLLBACK_DRIFT and nothing changes). Roll back sql/zella_reminder_times.sql first: it calls
-- zella_recipient_timezone (DEPENDENT_FIRST otherwise). The column customers.timezone is dropped only while every row
-- holds null; once a business has stored a customer's time zone the column is kept, with its values, and a notice says
-- so (DB-4: a rollback never deletes data). Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- customers carries the voice and call path: wait at most 2 seconds for a lock on it, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';
do $$
declare s text; known constant jsonb := '{
  "public.zella_recipient_timezone(uuid,uuid)": "44cc2f0fae485d11e5dca2f5a9f11aca",
  "public.zella_customer_timezone_trg()": "3453f5ff8c85f8caab2ebed5fd5f6642"
}';
begin
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> known ->> s then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', s;
    end if;
  end loop;
  if to_regprocedure('public.zella_schedule_reminders(uuid,jsonb,text)') is not null then
    raise exception 'DEPENDENT_FIRST: roll back sql/zella_reminder_times.sql first';
  end if;
  drop trigger if exists zella_customer_timezone_check on public.customers;
  drop function if exists public.zella_customer_timezone_trg();
  drop function if exists public.zella_recipient_timezone(uuid, uuid);
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'customers' and column_name = 'timezone') then
    if exists (select 1 from public.customers where timezone is not null) then
      raise notice 'customers.timezone holds stored time zones, so it is kept';
    else
      alter table public.customers drop column timezone;
    end if;
  end if;
end $$;
commit;
