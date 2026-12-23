-- Fixture (release rehearsal): NOT exact on purpose: only the declared rename; what the apply added on the column stays.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $a$ begin
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'zrrkrl_g' and column_name = 'owner_id') then
    alter table public.zrrkrl_g rename column owner_id to archived_owner_id;
  end if;
end $a$;
commit;
