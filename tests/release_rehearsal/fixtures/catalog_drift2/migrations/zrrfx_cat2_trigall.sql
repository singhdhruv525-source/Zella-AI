-- Fixture (release rehearsal): all triggers of the table disabled, the foreign key checks included (TEN-5, NN-6).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
alter table public.zrrfx_child2 disable trigger all;
commit;
