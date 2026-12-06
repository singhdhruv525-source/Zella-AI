-- Fixture (release rehearsal): settings that change behaviour without changing a definition's text.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
alter view public.zrrfx_sv set (security_invoker = true);
alter table public.zrrfx_st replica identity full;
drop view public.zrrfx_sv;
alter table public.zrrfx_st alter column name type text collate "C";
create or replace view public.zrrfx_sv with (security_invoker = true) as select id, name from public.zrrfx_st;
commit;
