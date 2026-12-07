-- Fixture (release rehearsal): a kept table with a private column and a note column readable by anon.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrkro_t (id int primary key, secret text, note text);
alter table public.zrrkro_t enable row level security;
revoke all on public.zrrkro_t from anon;
grant select (note) on public.zrrkro_t to anon;
commit;
