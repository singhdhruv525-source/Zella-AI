-- Fixture (release rehearsal): drops both tables (exact).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
drop table if exists public.zrrkpw_t;
drop table if exists public.zrrkpw_p;
commit;
