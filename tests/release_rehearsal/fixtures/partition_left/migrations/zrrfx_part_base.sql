-- Fixture (release rehearsal): a partitioned table and a plain table that fits it.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrfx_parent (id int not null) partition by range (id);
create table if not exists public.zrrfx_child (id int not null);
commit;
