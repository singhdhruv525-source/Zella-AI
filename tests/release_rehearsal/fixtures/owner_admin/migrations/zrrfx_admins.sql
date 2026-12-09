-- Fixture: the platform admins table as production has it (the columns the rehearsal fills), its accounts tables, and
-- production's rule for a new admin (sql/zella_review_sql_fixes.sql, ADMIN_EMAIL_NOT_CONFIRMED): a verified email
-- identity, or an invited account that has not signed in yet
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create schema if not exists auth;
create table if not exists auth.users (id uuid primary key, email text, email_confirmed_at timestamptz,
  invited_at timestamptz, last_sign_in_at timestamptz default now());
create table if not exists auth.identities (user_id uuid not null, identity_data jsonb not null default '{}');
create table if not exists public.platform_admins (user_id uuid not null references auth.users (id),
  role text default 'super_admin' not null, is_active boolean default true not null);
create or replace function public.zrrfx_admin_confirmed() returns trigger language plpgsql as $$
declare u record;
begin
  select email, invited_at, last_sign_in_at into u from auth.users where id = new.user_id;
  if not exists (select 1 from auth.identities i where i.user_id = new.user_id and lower(i.identity_data ->> 'email') = lower(u.email)
                   and i.identity_data -> 'email_verified' = 'true'::jsonb)
     and not (u.invited_at is not null and u.last_sign_in_at is null) then
    raise exception 'ADMIN_EMAIL_NOT_CONFIRMED';
  end if;
  return new;
end $$;
drop trigger if exists zrrfx_admin_confirmed on public.platform_admins;
create trigger zrrfx_admin_confirmed before insert or update on public.platform_admins
  for each row execute function public.zrrfx_admin_confirmed();
commit;
