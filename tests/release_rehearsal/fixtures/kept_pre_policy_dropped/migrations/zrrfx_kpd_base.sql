-- Fixture (release rehearsal): a table with row security and a business policy, before the file below.
begin;
do $$ begin if current_setting('transaction_isolation') <> 'read committed' then raise exception 'ISOLATION_REQUIRED'; end if; end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrkpd_t (id int primary key, business_id int);
alter table public.zrrkpd_t enable row level security;
do $p$ begin if not exists (select 1 from pg_policies where tablename = 'zrrkpd_t') then create policy zrrkpd_p on public.zrrkpd_t for select using (business_id = 1); end if; end $p$;
commit;
