-- Zella Voice: a customer's own time zone, optional (owner decision 1 Dec 2026: Zella Voice works across time zones,
-- including customers whose time zone differs from the business's; COM-3 "in the recipient's local time zone when
-- known, otherwise the business's"; DB-10).
--   customers.timezone (text, null = unknown). An IANA name (for example America/Chicago), set by the business's
--     members when the customer tells them; nothing infers or fills it (PRV-1: one field, one purpose: when to contact
--     this customer). Checked by the trigger zella_customer_timezone_check: a name Postgres doesn't know is refused
--     (BAD_TIMEZONE, DB-12); blank is stored as null.
--   zella_recipient_timezone(p_customer_id, p_business_id): the zone to use for contact hours: the customer's own when
--     set and the customer belongs to that business, else the business's, else America/New_York (the platform
--     default every other function already uses; also used when the business's stored zone isn't a real one, since
--     businesses.timezone has no check). Server only, called from the reminder functions (security definer).
-- Who: the column follows the customers table's row security and grants as they are (members of the customer's
-- business read it; viewers never write it, zella_viewer_no_update; another business never sees it). The function is
-- not callable by signed-in or signed-out callers (SEC-7).
-- Expand then contract (DB-6): a new nullable column and a new function; no existing row is rewritten (DB-5), nothing
-- existing is replaced, and nothing reads the column until sql/zella_reminder_times.sql. Nothing to contract later.
-- Not built (proposal in docs/admin/TIMEZONE_AUDIT.md): inferring a zone from the phone's area code.
-- Verify: select public.zella_recipient_timezone(<customer>, <business>); an update to 'Mars/Olympus' raises BAD_TIMEZONE.
-- Guard (DB-3): the function and trigger must be absent or exactly this file's version, the column absent or text;
-- otherwise VERSION_MISMATCH and nothing changes. Safe to run twice (DB-2).
-- Needs the owner's approval before it is applied to production. Rollback: sql/rollback/zella_customer_timezone_rollback.sql.
-- Tests: tests/timezones/run.sh.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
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
  if to_regclass('public.customers') is null or to_regclass('public.businesses') is null then
    raise exception 'VERSION_MISMATCH: customers or businesses is missing';
  end if;
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'customers'
              and column_name = 'timezone' and data_type <> 'text') then
    raise exception 'VERSION_MISMATCH: customers.timezone exists with another type';
  end if;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> known ->> s then
      raise exception 'VERSION_MISMATCH: a different % already exists', s;
    end if;
  end loop;
end $$;

alter table public.customers add column if not exists timezone text;
comment on column public.customers.timezone is
  'The customer''s own IANA time zone when known (null = unknown: the business''s is used). Contact hours only (COM-3).';

create or replace function public.zella_customer_timezone_trg() returns trigger
language plpgsql set search_path = public as $$
begin
  new.timezone := nullif(trim(coalesce(new.timezone, '')), '');
  if new.timezone is not null and not exists (select 1 from pg_timezone_names where name = new.timezone) then
    raise exception 'BAD_TIMEZONE';
  end if;
  return new;
end $$;
revoke all on function public.zella_customer_timezone_trg() from public, anon, authenticated;

drop trigger if exists zella_customer_timezone_check on public.customers;
create trigger zella_customer_timezone_check before insert or update of timezone on public.customers
  for each row execute function public.zella_customer_timezone_trg();

create or replace function public.zella_recipient_timezone(p_customer_id uuid, p_business_id uuid) returns text
language plpgsql stable set search_path = public as $$
declare v text;
begin
  select c.timezone into v from public.customers c where c.id = p_customer_id and c.business_id = p_business_id;
  if v is null then select nullif(trim(b.timezone), '') into v from public.businesses b where b.id = p_business_id; end if;
  if v is null then return 'America/New_York'; end if;
  begin
    perform now() at time zone v;   -- a business zone Postgres doesn't know (businesses.timezone has no check)
  exception when others then
    return 'America/New_York';
  end;
  return v;
end $$;
revoke all on function public.zella_recipient_timezone(uuid, uuid) from public, anon, authenticated;

commit;
