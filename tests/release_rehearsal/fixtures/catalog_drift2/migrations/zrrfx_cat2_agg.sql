-- Fixture (release rehearsal): an aggregate.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create or replace aggregate public.zrrfx_sum(int) (sfunc = int4pl, stype = int);
commit;
