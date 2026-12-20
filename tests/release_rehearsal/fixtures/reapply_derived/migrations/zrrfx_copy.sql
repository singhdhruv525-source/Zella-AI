-- Fixture: a copy of the log plus a derived row per log row (safe to run twice)
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrfx_backup (id int, action text);
insert into public.zrrfx_backup select id, action from public.zrrfx_audit where not exists (select 1 from public.zrrfx_backup);
insert into public.zrrfx_backup select id, 'seen ' || action from public.zrrfx_audit where not exists (select 1 from public.zrrfx_backup where action like 'seen %');
commit;
