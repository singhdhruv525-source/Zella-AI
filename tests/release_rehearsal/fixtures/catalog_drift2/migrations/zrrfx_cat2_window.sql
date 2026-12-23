-- Fixture (release rehearsal): changes a window function's definition.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create or replace function public.zrrfx_win() returns bigint language internal window immutable as 'window_rank';
commit;
