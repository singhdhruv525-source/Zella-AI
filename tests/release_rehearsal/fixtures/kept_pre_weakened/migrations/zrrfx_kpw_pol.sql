-- Fixture (release rehearsal): adds an allow-everything policy to a table that existed before.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $a$ begin
  if not exists (select 1 from pg_policies where tablename = 'zrrkpw_p' and policyname = 'zrrkpw_all') then
    create policy zrrkpw_all on public.zrrkpw_p for select to anon using (true);
  end if;
end $a$;
commit;
