-- Fixture (release rehearsal): a kept table.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrfx_kwgrant (id int primary key, note text);
revoke all on public.zrrfx_kwgrant from anon;
commit;
