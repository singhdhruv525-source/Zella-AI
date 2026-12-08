-- Fixture (release rehearsal): a rule on the table.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create or replace rule zrrfx_rule as on insert to public.zrrfx_ct do also notify zrrfx;
commit;
