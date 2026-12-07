-- Fixture (release rehearsal): keeps the table and its index, and renames the column on purpose (declared).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $a$ begin
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'zrrkrp_a' and column_name = 'owner_id') then
    alter table public.zrrkrp_a rename column owner_id to archived_owner_id;
  end if;
end $a$;
commit;
