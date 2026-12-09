-- Fixture (release rehearsal): the table clustered on its primary key index.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
alter table public.zrrfx_ct cluster on zrrfx_ct_pkey;
commit;
