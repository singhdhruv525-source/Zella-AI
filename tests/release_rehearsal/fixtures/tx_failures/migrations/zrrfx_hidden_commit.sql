-- Fixture (release rehearsal): begin first and commit last, but a commit hidden on a shared line splits it in two.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrfx_hidden (id int); commit; begin;
select 1 / 0;
commit;
