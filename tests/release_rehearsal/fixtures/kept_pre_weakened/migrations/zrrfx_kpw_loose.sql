-- Fixture (release rehearsal): loosens a table that existed before: row security off, select granted to anon.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
alter table public.zrrkpw_t disable row level security;
grant select on public.zrrkpw_t to anon;
commit;
