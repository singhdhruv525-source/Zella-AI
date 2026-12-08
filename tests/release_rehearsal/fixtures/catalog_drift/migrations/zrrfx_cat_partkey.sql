-- Fixture (release rehearsal): the partitioned table rebuilt with another partition key and strategy (list, not range).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
drop table if exists public.zrrfx_pk;
create table public.zrrfx_pk (id int not null) partition by list (id);
commit;
