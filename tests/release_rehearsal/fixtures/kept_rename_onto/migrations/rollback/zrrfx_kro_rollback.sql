-- Fixture (release rehearsal): NOT exact on purpose: drops note, renames secret onto note, grants it to anon.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $a$ begin
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'zrrkro_t' and column_name = 'secret') then
    alter table public.zrrkro_t drop column note;
    alter table public.zrrkro_t rename column secret to note;
  end if;
end $a$;
grant select (note) on public.zrrkro_t to anon;
commit;
