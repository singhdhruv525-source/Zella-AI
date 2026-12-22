-- Undoes sql/zella_fk_indexes_2.sql: drops only the indexes it made, known by the comment it put on each. An index that was there
-- before has no such comment and stays. No data is touched. Read committed, zella_schema_change lock, safe to run twice. It locks
-- each table for a moment and waits at most 3 seconds for that (then nothing has changed). With the owner's approval (NN-4).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $do$
declare r record;
begin
  for r in select c.relname from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'i'
             and obj_description(c.oid, 'pg_class') = 'created by sql/zella_fk_indexes_2.sql' order by 1 loop
    execute format('drop index public.%I', r.relname);
  end loop;
end $do$;
commit;
