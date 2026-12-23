-- Fixture (release rehearsal): undoes zrrfx_part_base.sql.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
drop table if exists public.zrrfx_child;
drop table if exists public.zrrfx_parent;
commit;
