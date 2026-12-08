-- Fixture (release rehearsal): keeps its tables; a declared rename, and a grant to anon too.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $a$ begin
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'zrrkrb_child' and column_name = 'owner_id') then
    alter table public.zrrkrb_child rename column owner_id to archived_owner_id;
    alter table public.zrrkrb_child rename column seq_no to archived_seq_no;
  end if;
end $a$;
grant select on public.zrrkrb_child to anon;
commit;
