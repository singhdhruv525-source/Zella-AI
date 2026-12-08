-- Fixture (release rehearsal): drops the three tables (exact).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
drop table if exists public.zrrkrl_p;
drop table if exists public.zrrkrl_g;
drop table if exists public.zrrkrl_i;
commit;
