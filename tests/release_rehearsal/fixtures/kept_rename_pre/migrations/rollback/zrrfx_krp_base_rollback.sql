-- Fixture (release rehearsal): drops both tables, whatever their columns are called (exact).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
drop table if exists public.zrrkrp_a;
drop table if exists public.zrrkrp_b;
commit;
