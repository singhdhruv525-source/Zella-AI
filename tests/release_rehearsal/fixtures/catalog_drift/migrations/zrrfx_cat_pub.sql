-- Fixture (release rehearsal): the table added to a publication.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $a$ begin
  if not exists (select 1 from pg_publication_tables where pubname = 'zrrfx_pub' and tablename = 'zrrfx_ct') then
    alter publication zrrfx_pub add table public.zrrfx_ct;
  end if;
end $a$;
commit;
