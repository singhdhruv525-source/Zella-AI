-- Fixture (release rehearsal): undoes zrrfx_alpha.sql exactly.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
drop function if exists public.zrrfx_item_label(int);
drop table if exists public.zrrfx_items;
commit;
