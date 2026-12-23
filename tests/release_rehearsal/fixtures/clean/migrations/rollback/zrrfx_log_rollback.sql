-- Fixture (release rehearsal): removes the function; zrrfx_log and zrrfx_items.checked_at are kept with their rows on
-- purpose (a rollback never deletes data, DB-4), as the order file declares.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
drop function if exists public.zrrfx_log_count();
commit;
