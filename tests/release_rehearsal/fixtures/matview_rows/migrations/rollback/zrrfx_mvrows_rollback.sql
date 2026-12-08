-- Fixture (release rehearsal): drops the view and the table (exact).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
drop materialized view if exists public.zrrfx_mvrows;
drop table if exists public.zrrfx_mvsrc;
commit;
