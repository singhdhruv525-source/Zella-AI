-- Fixture (release rehearsal): a kept table with a user trigger.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrfx_kwtrg (id int primary key);
drop trigger if exists zrrfx_kw_t on public.zrrfx_kwtrg;
create trigger zrrfx_kw_t before update on public.zrrfx_kwtrg for each row execute function suppress_redundant_updates_trigger();
alter table public.zrrfx_kwtrg enable trigger zrrfx_kw_t;
commit;
