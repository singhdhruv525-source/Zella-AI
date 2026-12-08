-- Fixture (release rehearsal): the table's TOAST options.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
alter table public.zrrfx_child2 set (toast.autovacuum_enabled = false);
commit;
