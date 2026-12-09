-- Fixture: the table is created once, but the row is inserted on every run
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrfx_rows (id serial primary key, label text);
insert into public.zrrfx_rows (label) values ('seeded');
commit;
