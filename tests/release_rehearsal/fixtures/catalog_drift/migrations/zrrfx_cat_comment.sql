-- Fixture (release rehearsal): a comment on the table.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
comment on table public.zrrfx_ct is 'changed by a fixture';
commit;
