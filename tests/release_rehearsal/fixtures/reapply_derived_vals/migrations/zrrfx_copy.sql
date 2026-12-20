-- Fixture: a count of the log (safe to run twice)
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrfx_backup (label text, n bigint);
insert into public.zrrfx_backup select * from (select 'log rows', count(*) from public.zrrfx_audit) c where not exists (select 1 from public.zrrfx_backup);
commit;
