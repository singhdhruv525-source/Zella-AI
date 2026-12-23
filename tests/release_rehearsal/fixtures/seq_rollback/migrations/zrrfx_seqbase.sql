-- Fixture (release rehearsal): a table with two serial columns, so two sequences, kept by its rollback.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrfx_seqhost (id serial primary key, n serial);
commit;
