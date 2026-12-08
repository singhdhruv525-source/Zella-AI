-- Fixture (release rehearsal): a function EXECUTE grant.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
grant execute on function public.zrrfx_fn() to anon;
commit;
